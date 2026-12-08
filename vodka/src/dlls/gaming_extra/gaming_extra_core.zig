// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Unified from-scratch Vodka Gaming/AMD GPU, DirectX/MF Extras, Speech/TTS,
// Accessibility, Color & Font Engine (gaming_extra_core.zig).
// Portable across x86_64-windows, i386-windows, aarch64-windows, and host
// zig test with link_libc = false and zero 64-bit atomics.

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

// Standard COM / Win32 HRESULTs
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

// Media Foundation / RTWorkQ / DXGI / DMO / SAPI HRESULTs
pub const MF_E_PLATFORM_NOT_INITIALIZED: i32 = @bitCast(@as(u32, 0xC00D36B0));
pub const MF_E_BUFFERTOOSMALL: i32 = @bitCast(@as(u32, 0xC00D36B1));
pub const MF_E_INVALIDREQUEST: i32 = @bitCast(@as(u32, 0xC00D36B2));
pub const MF_E_INVALIDSTREAMNUMBER: i32 = @bitCast(@as(u32, 0xC00D36B3));
pub const MF_E_INVALIDMEDIATYPE: i32 = @bitCast(@as(u32, 0xC00D36B4));
pub const MF_E_NOTACCEPTING: i32 = @bitCast(@as(u32, 0xC00D36B5));
pub const MF_E_NOT_INITIALIZED: i32 = @bitCast(@as(u32, 0xC00D36B6));
pub const MF_E_UNSUPPORTED_REPRESENTATION: i32 = @bitCast(@as(u32, 0xC00D36B7));
pub const MF_E_NO_MORE_TYPES: i32 = @bitCast(@as(u32, 0xC00D36B9));
pub const MF_E_INVALIDWORKQUEUE: i32 = @bitCast(@as(u32, 0xC00D36BB));
pub const MF_E_SHUTDOWN: i32 = @bitCast(@as(u32, 0xC00D3E85));
pub const MF_E_TRANSFORM_NEED_MORE_INPUT: i32 = @bitCast(@as(u32, 0xC00D6D72));
pub const DXGI_ERROR_NOT_FOUND: i32 = @bitCast(@as(u32, 0x887A0002));
pub const DXGI_ERROR_UNSUPPORTED: i32 = @bitCast(@as(u32, 0x887A0004));
pub const SPERR_NOT_FOUND: i32 = @bitCast(@as(u32, 0x8004503A));

pub const IID_IUnknown = abi.IID_IUnknown;
pub const IID_IClassFactory = abi.IID_IClassFactory;
pub const IID_IDispatch = abi.IID_IDispatch;

// ============================================================================
// Shared Generic COM Class Factory Helper
// ============================================================================

pub fn makeClassFactory(
    comptime createFn: fn (?*const Guid, *?*anyopaque) i32,
) type {
    return struct {
        fn qi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
            return com_base.staticQueryInterface(self, riid, ppv);
        }
        fn addRef(_: *anyopaque) callconv(win_cc) u32 {
            return 1;
        }
        fn release(_: *anyopaque) callconv(win_cc) u32 {
            return 1;
        }
        fn createInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
            ppv.* = null;
            if (outer != null) return CLASS_E_NOAGGREGATION;
            return createFn(riid, ppv);
        }
        fn lockServer(_: *anyopaque, _: i32) callconv(win_cc) i32 {
            return S_OK;
        }

        pub const vtbl = com_base.IClassFactoryVtbl{
            .QueryInterface = qi,
            .AddRef = addRef,
            .Release = release,
            .CreateInstance = createInstance,
            .LockServer = lockServer,
        };

        pub var instance = com_base.ComObject{ .lpVtbl = &vtbl };
    };
}

pub fn comRelease(obj: *anyopaque) u32 {
    const com_obj: *const com_base.ComObject = @ptrCast(@alignCast(obj));
    const vtbl: *const com_base.IUnknownVtbl = @ptrCast(@alignCast(com_obj.lpVtbl));
    return vtbl.Release(obj);
}

pub fn comAddRef(obj: *anyopaque) u32 {
    const com_obj: *const com_base.ComObject = @ptrCast(@alignCast(obj));
    const vtbl: *const com_base.IUnknownVtbl = @ptrCast(@alignCast(com_obj.lpVtbl));
    return vtbl.AddRef(obj);
}

fn copyCString(dst: []u8, src: []const u8) void {
    if (dst.len == 0) return;
    const n = @min(dst.len - 1, src.len);
    @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
}

// ============================================================================
// 1. From-Scratch AMD GPU Services (AGS 6.2.0) — amd_ags_x64.dll
// ============================================================================

pub const AGS_SUCCESS: i32 = 0;
pub const AGS_FAILURE: i32 = 1;
pub const AGS_INVALID_ARGS: i32 = 2;
pub const AGS_OUT_OF_MEMORY: i32 = 3;
pub const AGS_MISSING_D3D_DLL: i32 = 4;
pub const AGS_LEGACY_DRIVER: i32 = 5;
pub const AGS_NO_AMD_DRIVER_INSTALLED: i32 = 6;
pub const AGS_EXTENSION_NOT_SUPPORTED: i32 = 7;
pub const AGS_ADL_FAILURE: i32 = 8;
pub const AGS_DX_FAILURE: i32 = 9;
pub const AGS_D3D_DEVICE_IN_USE: i32 = 10;

pub const AGS_SOFTWAREVERSIONCHECK_OK: i32 = 0;
pub const AGS_SOFTWAREVERSIONCHECK_OLDER: i32 = 1;
pub const AGS_SOFTWAREVERSIONCHECK_UNDEFINED: i32 = 2;

pub const AGS_VERSION_MAJOR: u32 = 6;
pub const AGS_VERSION_MINOR: u32 = 2;
pub const AGS_VERSION_PATCH: u32 = 0;
pub const AGS_PACKED_VERSION: i32 = @intCast((AGS_VERSION_MAJOR << 22) | (AGS_VERSION_MINOR << 12) | AGS_VERSION_PATCH);

pub const AMD_VENDOR_ID: u32 = 0x1002;
pub const AMD_RDNA3_DEVICE_ID: u32 = 0x744C;
pub const AMD_RDNA3_REVISION_ID: u32 = 0xC8;
pub const AMD_RDNA3_VRAM_BYTES: u64 = 20 * 1024 * 1024 * 1024;
pub const AMD_RDNA3_SHARED_BYTES: u64 = 16 * 1024 * 1024 * 1024;

pub const AGS_GPU_NAME_Z: [:0]const u8 = "AMD Radeon RX 7900 XT";
pub const AGS_DRIVER_VER_Z: [:0]const u8 = "24.10.27.01";
pub const AGS_RADEON_SW_VER_Z: [:0]const u8 = "24.10.1";
pub const AGS_DISPLAY_NAME_Z: [:0]const u8 = "VODKA-DP0";

pub const AGSRect = extern struct {
    offsetX: i32 = 0,
    offsetY: i32 = 0,
    width: i32 = 2560,
    height: i32 = 1440,
};

pub const AGSDisplayInfo = extern struct {
    name: [256]u8 = @splat(0),
    displayDeviceName: [32]u8 = @splat(0),
    isPrimaryDisplay: u32 = 1,
    displayFlags: u32 = 0x3F, // HDR10 + FreeSync + FreeSync2 + DolbyVision bits
    maxResolutionX: i32 = 2560,
    maxResolutionY: i32 = 1440,
    maxRefreshRate: f32 = 165.0,
    currentResolution: AGSRect = .{},
    visibleResolution: AGSRect = .{},
    currentRefreshRate: f32 = 165.0,
    eyefinityGridCoordX: i32 = 0,
    eyefinityGridCoordY: i32 = 0,
    chromaticityRedX: f64 = 0.68,
    chromaticityRedY: f64 = 0.32,
    chromaticityGreenX: f64 = 0.265,
    chromaticityGreenY: f64 = 0.69,
    chromaticityBlueX: f64 = 0.15,
    chromaticityBlueY: f64 = 0.06,
    chromaticityWhitePointX: f64 = 0.3127,
    chromaticityWhitePointY: f64 = 0.3290,
    screenDiffuseReflectance: f64 = 0.0,
    screenSpecularReflectance: f64 = 0.0,
    minLuminance: f64 = 0.05,
    maxLuminance: f64 = 1000.0,
    avgLuminance: f64 = 400.0,
    logicalDisplayIndex: i32 = 0,
    adlAdapterIndex: i32 = 0,
    reserved: i32 = 0,
};

pub const AGSDeviceInfo = extern struct {
    adapterString: [*:0]const u8 = AGS_GPU_NAME_Z.ptr,
    asicFamily: i32 = 9, // RDNA3 (Navi31)
    isAPU: u32 = 0,
    isExternal: u32 = 0,
    vendorId: i32 = @intCast(AMD_VENDOR_ID),
    deviceId: i32 = @intCast(AMD_RDNA3_DEVICE_ID),
    revisionId: i32 = @intCast(AMD_RDNA3_REVISION_ID),
    numCUs: i32 = 84,
    numWGPs: i32 = 42,
    numROPs: i32 = 192,
    coreClock: i32 = 2400,
    memoryClock: i32 = 2500,
    memoryBandwidth: i32 = 800000,
    teraFlops: f32 = 51.6,
    localMemoryInBytes: u64 = AMD_RDNA3_VRAM_BYTES,
    sharedMemoryInBytes: u64 = AMD_RDNA3_SHARED_BYTES,
    numDisplays: i32 = 1,
    displays: ?[*]AGSDisplayInfo = null,
    eyefinityEnabled: i32 = 0,
    eyefinityGridWidth: i32 = 1,
    eyefinityGridHeight: i32 = 1,
    eyefinityResolutionX: i32 = 2560,
    eyefinityResolutionY: i32 = 1440,
    eyefinityBezelCompensated: i32 = 0,
    adlAdapterIndex: i32 = 0,
    reserved: i32 = 0,
};

pub const AGSGPUInfo = extern struct {
    driverVersion: [*:0]const u8 = AGS_DRIVER_VER_Z.ptr,
    radeonSoftwareVersion: [*:0]const u8 = AGS_RADEON_SW_VER_Z.ptr,
    numDevices: i32 = 1,
    devices: ?[*]AGSDeviceInfo = null,
};

pub const AGSDriverVersionInfo = extern struct {
    strDriverVersion: [256]u8 = @splat(0),
    strRadeonSoftwareVersion: [256]u8 = @splat(0),
};

pub const AGSEyefinityConfigInfo = extern struct {
    eyefinityEnabled: i32 = 0,
    numDisplays: i32 = 1,
    gridWidth: i32 = 1,
    gridHeight: i32 = 1,
    resolutionX: i32 = 2560,
    resolutionY: i32 = 1440,
    bezelCompensated: i32 = 0,
};

pub const AGSDX11ReturnedParams = extern struct {
    pDevice: ?*anyopaque = null,
    featureLevel: u32 = 0xB100, // D3D_FEATURE_LEVEL_11_1
    pImmediateContext: ?*anyopaque = null,
    extensionsSupported: u32 = 0x0000_07FF,
    crossfireGPUCount: u32 = 1,
};

pub const AGSDX12ReturnedParams = extern struct {
    pDevice: ?*anyopaque = null,
    extensionsSupported: u32 = 0x0000_0FFF,
};

const AgsStubDevice = extern struct {
    lpVtbl: *const com_base.IUnknownVtbl,
    ref_count: std.atomic.Value(u32),
    kind: u32, // 11 = DX11, 12 = DX12, 1 = DX11Context
};

fn agsStubQi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (riid == null) {
        ppv.* = null;
        return E_POINTER;
    }
    _ = agsStubAddRef(self);
    ppv.* = self;
    return S_OK;
}

fn agsStubAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const dev: *AgsStubDevice = @ptrCast(@alignCast(self));
    return dev.ref_count.fetchAdd(1, .acq_rel) + 1;
}

fn agsStubRelease(self: *anyopaque) callconv(win_cc) u32 {
    const dev: *AgsStubDevice = @ptrCast(@alignCast(self));
    const prev = dev.ref_count.load(.acquire);
    if (prev == 0) return 0;
    return dev.ref_count.fetchSub(1, .acq_rel) - 1;
}

const g_ags_stub_vtbl = com_base.IUnknownVtbl{
    .QueryInterface = agsStubQi,
    .AddRef = agsStubAddRef,
    .Release = agsStubRelease,
};

var g_ags_dx11_device = AgsStubDevice{ .lpVtbl = &g_ags_stub_vtbl, .ref_count = std.atomic.Value(u32).init(1), .kind = 11 };
var g_ags_dx11_context = AgsStubDevice{ .lpVtbl = &g_ags_stub_vtbl, .ref_count = std.atomic.Value(u32).init(1), .kind = 1 };
var g_ags_dx12_device = AgsStubDevice{ .lpVtbl = &g_ags_stub_vtbl, .ref_count = std.atomic.Value(u32).init(1), .kind = 12 };

pub const AGSContext = struct {
    in_use: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    api_version: i32 = AGS_PACKED_VERSION,
    crossfire_mode: i32 = 0,
    disk_shader_cache_enabled: u32 = 1,
    max_async_compile_threads: u32 = 4,
    uav_overlap_depth: u32 = 0,
    marker_depth: u32 = 0,
    dx11_extensions_active: bool = false,
    dx12_extensions_active: bool = false,
    display_info: AGSDisplayInfo = .{},
    device_info: AGSDeviceInfo = .{},
};

const MAX_AGS_CONTEXTS = 16;
var g_ags_contexts: [MAX_AGS_CONTEXTS]AGSContext = @splat(.{});

fn populateAgsContextInfo(ctx: *AGSContext) void {
    ctx.display_info = .{};
    copyCString(&ctx.display_info.name, "Vodka Display 0");
    copyCString(&ctx.display_info.displayDeviceName, "\\\\.\\DISPLAY1");
    ctx.device_info = .{};
    ctx.device_info.displays = @ptrCast(&ctx.display_info);
}

pub fn agsFillGpuInfo(ctx: *AGSContext, out_info: ?*AGSGPUInfo) void {
    const info = out_info orelse return;
    info.* = .{
        .driverVersion = AGS_DRIVER_VER_Z.ptr,
        .radeonSoftwareVersion = AGS_RADEON_SW_VER_Z.ptr,
        .numDevices = 1,
        .devices = @ptrCast(&ctx.device_info),
    };
}

pub fn agsInitializeImpl(ags_version: i32, _: ?*const anyopaque, out_ctx: ?*?*AGSContext, out_gpu_info: ?*AGSGPUInfo) i32 {
    const ctx_ptr = out_ctx orelse return AGS_INVALID_ARGS;
    ctx_ptr.* = null;
    for (&g_ags_contexts) |*slot| {
        if (slot.in_use.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) {
            slot.api_version = if (ags_version != 0) ags_version else AGS_PACKED_VERSION;
            slot.crossfire_mode = 0;
            slot.disk_shader_cache_enabled = 1;
            slot.max_async_compile_threads = 4;
            slot.uav_overlap_depth = 0;
            slot.marker_depth = 0;
            slot.dx11_extensions_active = false;
            slot.dx12_extensions_active = false;
            populateAgsContextInfo(slot);
            agsFillGpuInfo(slot, out_gpu_info);
            ctx_ptr.* = slot;
            return AGS_SUCCESS;
        }
    }
    return AGS_OUT_OF_MEMORY;
}

pub fn agsDeInitializeImpl(ctx: ?*AGSContext) i32 {
    const c = ctx orelse return AGS_INVALID_ARGS;
    if (c.in_use.swap(0, .acq_rel) == 0) return AGS_INVALID_ARGS;
    return AGS_SUCCESS;
}

pub fn agsCreateDx11DeviceImpl(
    ctx: ?*AGSContext,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    out_params: ?*AGSDX11ReturnedParams,
) i32 {
    const c = ctx orelse return AGS_INVALID_ARGS;
    const ret = out_params orelse return AGS_INVALID_ARGS;
    c.dx11_extensions_active = true;
    _ = agsStubAddRef(&g_ags_dx11_device);
    _ = agsStubAddRef(&g_ags_dx11_context);
    ret.* = .{
        .pDevice = &g_ags_dx11_device,
        .featureLevel = 0xB100,
        .pImmediateContext = &g_ags_dx11_context,
        .extensionsSupported = 0x0000_07FF,
        .crossfireGPUCount = 1,
    };
    return AGS_SUCCESS;
}

pub fn agsCreateDx12DeviceImpl(
    ctx: ?*AGSContext,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    out_params: ?*AGSDX12ReturnedParams,
) i32 {
    const c = ctx orelse return AGS_INVALID_ARGS;
    const ret = out_params orelse return AGS_INVALID_ARGS;
    c.dx12_extensions_active = true;
    _ = agsStubAddRef(&g_ags_dx12_device);
    ret.* = .{
        .pDevice = &g_ags_dx12_device,
        .extensionsSupported = 0x0000_0FFF,
    };
    return AGS_SUCCESS;
}

// ============================================================================
// 2. From-Scratch AMD DX Extension Factory — amdxc64.dll
// ============================================================================

pub const IAmdExtD3DFactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateInterface: *const fn (*anyopaque, ?*anyopaque, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
};

fn amdExtQi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (riid == null) {
        ppv.* = null;
        return E_POINTER;
    }
    ppv.* = self;
    return S_OK;
}

fn amdExtCreateIface(self: *anyopaque, _: ?*anyopaque, riid: ?*const Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return E_POINTER;
    if (riid == null) {
        out.* = null;
        return E_INVALIDARG;
    }
    out.* = self;
    return S_OK;
}

pub const g_amd_ext_factory_vtbl = IAmdExtD3DFactoryVtbl{
    .QueryInterface = amdExtQi,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .CreateInterface = amdExtCreateIface,
};

pub var g_amd_ext_factory = com_base.ComObject{ .lpVtbl = &g_amd_ext_factory_vtbl };

// ============================================================================
// 3. From-Scratch ATI / AMD Display Library (ADL & ADL2) — atiadlxx.dll
// ============================================================================

pub const ADL_OK: i32 = 0;
pub const ADL_ERR: i32 = -1;
pub const ADL_ERR_NOT_INIT: i32 = -2;
pub const ADL_ERR_INVALID_PARAM: i32 = -3;
pub const ADL_ERR_INVALID_PARAM_SIZE: i32 = -4;
pub const ADL_ERR_INVALID_ADL_IDX: i32 = -5;
pub const ADL_ERR_NOT_SUPPORTED: i32 = -8;
pub const ADL_ERR_NULL_POINTER: i32 = -9;

pub const ADL_MAX_PATH: usize = 256;
pub const ADL_MAX_DISPLAY_NAME: usize = 256;

pub const AdlMallocFn = *const fn (i32) callconv(.c) ?*anyopaque;

pub const ADLAdapterInfo = extern struct {
    iSize: i32 = @sizeOf(ADLAdapterInfo),
    iAdapterIndex: i32 = 0,
    strUDID: [ADL_MAX_PATH]u8 = @splat(0),
    iBusNumber: i32 = 1,
    iDeviceNumber: i32 = 0,
    iFunctionNumber: i32 = 0,
    iVendorID: i32 = @intCast(AMD_VENDOR_ID),
    strAdapterName: [ADL_MAX_PATH]u8 = @splat(0),
    strDisplayName: [ADL_MAX_PATH]u8 = @splat(0),
    iPresent: i32 = 1,
    iExist: i32 = 1,
    strDriverPath: [ADL_MAX_PATH]u8 = @splat(0),
    strDriverPathExt: [ADL_MAX_PATH]u8 = @splat(0),
    strPNPString: [ADL_MAX_PATH]u8 = @splat(0),
    iOSDisplayIndex: i32 = 0,
};

pub const ADLMemoryInfo = extern struct {
    iMemorySize: i64 = @intCast(AMD_RDNA3_VRAM_BYTES),
    strMemoryType: [ADL_MAX_PATH]u8 = @splat(0),
    iMemoryBandwidth: i64 = 800_000,
};

pub const ADLVersionsInfo = extern struct {
    strDriverVer: [ADL_MAX_PATH]u8 = @splat(0),
    strCatalystVersion: [ADL_MAX_PATH]u8 = @splat(0),
    strCatalystWebLink: [ADL_MAX_PATH]u8 = @splat(0),
};

pub const ADLVersionsInfoX2 = extern struct {
    strDriverVer: [ADL_MAX_PATH]u8 = @splat(0),
    strCatalystVersion: [ADL_MAX_PATH]u8 = @splat(0),
    strCrimsonVersion: [ADL_MAX_PATH]u8 = @splat(0),
    strCatalystWebLink: [ADL_MAX_PATH]u8 = @splat(0),
};

pub const ADLGraphicCoreInfo = extern struct {
    iGCGen: i32 = 11, // GFX11 (RDNA3)
    iNumCUs: i32 = 84,
    iNumROPs: i32 = 192,
    iNumWGPs: i32 = 42,
    iNumShaderEngines: i32 = 6,
    iNumShaderArrays: i32 = 12,
    iMaxCUsonSH: i32 = 7,
    iReserved: [9]i32 = @splat(0),
};

pub const ADLODClockInfo = extern struct {
    iCoreClock: i32 = 240000, // in 10 kHz units (2400 MHz)
    iMemoryClock: i32 = 250000, // in 10 kHz units (2500 MHz)
    iVddc: i32 = 1150, // mV
};

pub const ADLTemperature = extern struct {
    iSize: i32 = @sizeOf(ADLTemperature),
    iTemperature: i32 = DEFAULT_GPU_TEMP_MILLIDEG_C, // millidegrees Celsius
};

// ============================================================================
// 3b. Read-Only Linux hwmon GPU Thermal Telemetry (NVAPI & ADL)
// ============================================================================

pub const DEFAULT_GPU_TEMP_MILLIDEG_C: i32 = 58000; // 58.0 C fallback when hwmon is unavailable

pub fn parseHwmonTempMillidegC(text: []const u8) ?i32 {
    const trimmed = std.mem.trim(u8, text, " \t\r\n");
    if (trimmed.len == 0) return null;
    const val = std.fmt.parseInt(i32, trimmed, 10) catch return null;
    if (val < -40_000 or val > 150_000) return null;
    return val;
}

fn readSysfsReadOnly(path_z: [*:0]const u8, buf: []u8) ?[]const u8 {
    if (builtin.os.tag != .linux) return null;
    const O_RDONLY: usize = 0;
    const O_CLOEXEC: usize = 0o2000000;
    const AT_FDCWD: usize = @bitCast(@as(isize, -100));
    const rc = std.os.linux.syscall3(.openat, AT_FDCWD, @intFromPtr(path_z), O_RDONLY | O_CLOEXEC);
    if (std.os.linux.errno(rc) != .SUCCESS) return null;
    const fd: i32 = @intCast(rc);
    defer _ = std.os.linux.syscall1(.close, @as(usize, @intCast(fd)));
    const nrc = std.os.linux.syscall3(.read, @as(usize, @intCast(fd)), @intFromPtr(buf.ptr), buf.len);
    if (std.os.linux.errno(nrc) != .SUCCESS) return null;
    return buf[0..nrc];
}

fn bufPrintZ(buf: []u8, comptime fmt: []const u8, args: anytype) ?[:0]const u8 {
    if (buf.len == 0) return null;
    const s = std.fmt.bufPrint(buf[0 .. buf.len - 1], fmt, args) catch return null;
    buf[s.len] = 0;
    return buf[0..s.len :0];
}

/// Strictly read-only Linux hwmon GPU temperature probe:
/// scans `<drm_root>/card*/device/hwmon/hwmon*/temp1_input` (millidegrees C).
/// Never opens any sysfs path for writing.
pub fn readHwmonGpuTempFromDrmRoot(drm_root: []const u8) ?i32 {
    if (builtin.os.tag != .linux) return null;
    var path_buf: [256]u8 = undefined;
    var val_buf: [32]u8 = undefined;
    var card_idx: u32 = 0;
    while (card_idx < 8) : (card_idx += 1) {
        var hw_idx: u32 = 0;
        while (hw_idx < 16) : (hw_idx += 1) {
            const p = bufPrintZ(
                &path_buf,
                "{s}/card{d}/device/hwmon/hwmon{d}/temp1_input",
                .{ drm_root, card_idx, hw_idx },
            ) orelse continue;
            if (readSysfsReadOnly(p.ptr, &val_buf)) |raw| {
                if (parseHwmonTempMillidegC(raw)) |mc| return mc;
            }
        }
    }
    return null;
}

pub fn readGpuTempMillidegC() i32 {
    return readHwmonGpuTempFromDrmRoot("/sys/class/drm") orelse DEFAULT_GPU_TEMP_MILLIDEG_C;
}

pub fn readGpuTempDegC() i32 {
    return @divTrunc(readGpuTempMillidegC(), 1000);
}

pub const ADLCrossfireInfo = extern struct {
    iErrorCode: i32 = 0,
    iState: i32 = 0,
    iSupported: i32 = 0,
};

pub const ADLDisplayID = extern struct {
    iDisplayLogicalIndex: i32 = 0,
    iDisplayPhysicalIndex: i32 = 0,
    iDisplayLogicalAdapterIndex: i32 = 0,
    iDisplayPhysicalAdapterIndex: i32 = 0,
};

pub const ADLDisplayInfo = extern struct {
    displayID: ADLDisplayID = .{},
    iDisplayControllerIndex: i32 = 0,
    strDisplayName: [ADL_MAX_DISPLAY_NAME]u8 = @splat(0),
    strDisplayManufacturerName: [ADL_MAX_DISPLAY_NAME]u8 = @splat(0),
    iDisplayType: i32 = 1, // Digital flat panel
    iDisplayOutputType: i32 = 5, // DisplayPort
    iDisplayConnector: i32 = 5,
    iDisplayInfoMask: i32 = 0x3,
    iDisplayInfoValue: i32 = 0x3,
};

pub const ADLContext = struct {
    in_use: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    malloc_cb: ?AdlMallocFn = null,
    enum_connected_only: i32 = 0,
};

const MAX_ADL_CONTEXTS = 16;
var g_adl_contexts: [MAX_ADL_CONTEXTS]ADLContext = @splat(.{});
var g_adl1_initialized = std.atomic.Value(u32).init(0);
var g_adl1_malloc: ?AdlMallocFn = null;

pub fn adlCreateContext(malloc_cb: ?AdlMallocFn, enum_connected_only: i32, out_ctx: *?*anyopaque) i32 {
    if (malloc_cb == null) return ADL_ERR_NULL_POINTER;
    for (&g_adl_contexts) |*slot| {
        if (slot.in_use.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) {
            slot.malloc_cb = malloc_cb;
            slot.enum_connected_only = enum_connected_only;
            out_ctx.* = slot;
            return ADL_OK;
        }
    }
    out_ctx.* = null;
    return ADL_ERR;
}

pub fn adlDestroyContext(ctx: ?*anyopaque) i32 {
    const ptr = ctx orelse return ADL_ERR_INVALID_PARAM;
    const c: *ADLContext = @ptrCast(@alignCast(ptr));
    if (c.in_use.swap(0, .acq_rel) == 0) return ADL_ERR_NOT_INIT;
    c.malloc_cb = null;
    return ADL_OK;
}

pub fn adlMainControlCreate(malloc_cb: ?AdlMallocFn, _: i32) i32 {
    if (malloc_cb == null) return ADL_ERR_NULL_POINTER;
    g_adl1_malloc = malloc_cb;
    g_adl1_initialized.store(1, .release);
    return ADL_OK;
}

pub fn adlMainControlDestroy() i32 {
    g_adl1_initialized.store(0, .release);
    g_adl1_malloc = null;
    return ADL_OK;
}

pub fn adlGetMalloc(ctx: ?*anyopaque) ?AdlMallocFn {
    if (ctx) |p| {
        const c: *const ADLContext = @ptrCast(@alignCast(p));
        return c.malloc_cb;
    }
    return g_adl1_malloc;
}

pub fn adlFillAdapterInfo(out: *ADLAdapterInfo) void {
    out.* = .{};
    copyCString(&out.strUDID, "PCI_VEN_1002&DEV_744C&SUBSYS_0E3A1002&REV_C8_1&0&0A");
    copyCString(&out.strAdapterName, "AMD Radeon RX 7900 XT");
    copyCString(&out.strDisplayName, "\\\\.\\DISPLAY1");
    copyCString(&out.strDriverPath, "\\Registry\\Machine\\System\\CurrentControlSet\\Control\\Video\\{VODKA-AMD-0}\\0000");
    copyCString(&out.strDriverPathExt, "\\Registry\\Machine\\System\\CurrentControlSet\\Control\\Video\\{VODKA-AMD-0}\\0000");
    copyCString(&out.strPNPString, "PCI\\VEN_1002&DEV_744C&SUBSYS_0E3A1002&REV_C8");
}

pub fn adlFillMemoryInfo(out: *ADLMemoryInfo) void {
    out.* = .{};
    copyCString(&out.strMemoryType, "GDDR6");
}

pub fn adlFillVersionsInfo(out: *ADLVersionsInfo) void {
    out.* = .{};
    copyCString(&out.strDriverVer, "24.10.27.01-241011a");
    copyCString(&out.strCatalystVersion, "24.10.1");
    copyCString(&out.strCatalystWebLink, "https://www.amd.com");
}

pub fn adlFillVersionsInfoX2(out: *ADLVersionsInfoX2) void {
    out.* = .{};
    copyCString(&out.strDriverVer, "24.10.27.01-241011a");
    copyCString(&out.strCatalystVersion, "24.10.1");
    copyCString(&out.strCrimsonVersion, "24.10.1");
    copyCString(&out.strCatalystWebLink, "https://www.amd.com");
}

pub fn adlFillDisplayInfo(out: *ADLDisplayInfo) void {
    out.* = .{};
    copyCString(&out.strDisplayName, "Vodka DisplayPort Monitor");
    copyCString(&out.strDisplayManufacturerName, "Vodka Display");
}

// ============================================================================
// 4. From-Scratch DXCore COM Engine — dxcore.dll
// ============================================================================

pub const IID_IDXCoreAdapterFactory = Guid{
    .data1 = 0x78ee5945,
    .data2 = 0xc36e,
    .data3 = 0x4b13,
    .data4 = .{ 0xa6, 0x69, 0x00, 0x5d, 0xd1, 0x1c, 0x0f, 0x06 },
};
pub const IID_IDXCoreAdapterList = Guid{
    .data1 = 0x526c7776,
    .data2 = 0x40e9,
    .data3 = 0x459b,
    .data4 = .{ 0xb7, 0x11, 0xf3, 0x2a, 0xd7, 0x6d, 0xfc, 0x28 },
};
pub const IID_IDXCoreAdapter = Guid{
    .data1 = 0xf0db4c7f,
    .data2 = 0xfe5a,
    .data3 = 0x42a2,
    .data4 = .{ 0xbd, 0x62, 0xf2, 0xa6, 0xcf, 0x6f, 0xc8, 0x3e },
};

pub const DXCORE_ADAPTER_ATTRIBUTE_D3D11_GRAPHICS = Guid{
    .data1 = 0x8c47866b,
    .data2 = 0x7583,
    .data3 = 0x450d,
    .data4 = .{ 0xf0, 0xf0, 0x6b, 0xad, 0xa8, 0x95, 0xaf, 0x4b },
};
pub const DXCORE_ADAPTER_ATTRIBUTE_D3D12_GRAPHICS = Guid{
    .data1 = 0x0c9ece4d,
    .data2 = 0x2f6e,
    .data3 = 0x4f01,
    .data4 = .{ 0x8c, 0x96, 0xe8, 0x9e, 0x33, 0x1b, 0x47, 0xb1 },
};
pub const DXCORE_ADAPTER_ATTRIBUTE_D3D12_CORE_COMPUTE = Guid{
    .data1 = 0x248e2800,
    .data2 = 0xa793,
    .data3 = 0x4724,
    .data4 = .{ 0xab, 0xaa, 0x23, 0xa6, 0xde, 0x1b, 0xe0, 0x90 },
};

pub const DXCoreAdapterProperty = enum(u32) {
    InstanceLuid = 0,
    DriverVersion = 1,
    DriverDescription = 2,
    HardwareID = 3,
    KmdModelVersion = 4,
    ComputePreemptionGranularity = 5,
    GraphicsPreemptionGranularity = 6,
    DedicatedAdapterMemory = 7,
    DedicatedSystemMemory = 8,
    SharedSystemMemory = 9,
    AcgCompatible = 10,
    IsHardware = 11,
    IsIntegrated = 12,
    IsDetachable = 13,
    HardwareIDParts = 14,
};

pub const DXCoreLuid = extern struct {
    low_part: u32 = AMD_VENDOR_ID,
    high_part: i32 = 0,
};

pub const DXCoreHardwareID = extern struct {
    vendorID: u32 = AMD_VENDOR_ID,
    deviceID: u32 = AMD_RDNA3_DEVICE_ID,
    subSysID: u32 = 0x0E3A_1002,
    revision: u32 = AMD_RDNA3_REVISION_ID,
};

pub const DXCoreAdapterMemoryBudget = extern struct {
    budget: u64 = 18 * 1024 * 1024 * 1024,
    currentUsage: u64 = 256 * 1024 * 1024,
    availableForReservation: u64 = 8 * 1024 * 1024 * 1024,
    currentReservation: u64 = 0,
};

pub const IDXCoreAdapterVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    IsValid: *const fn (*anyopaque) callconv(win_cc) bool,
    IsAttributeSupported: *const fn (*anyopaque, ?*const Guid) callconv(win_cc) bool,
    IsPropertySupported: *const fn (*anyopaque, u32) callconv(win_cc) bool,
    GetProperty: *const fn (*anyopaque, u32, usize, ?*anyopaque) callconv(win_cc) i32,
    GetPropertySize: *const fn (*anyopaque, u32, ?*usize) callconv(win_cc) i32,
    IsQueryStateSupported: *const fn (*anyopaque, u32) callconv(win_cc) bool,
    QueryState: *const fn (*anyopaque, u32, usize, ?*const anyopaque, usize, ?*anyopaque) callconv(win_cc) i32,
    IsSetStateSupported: *const fn (*anyopaque, u32) callconv(win_cc) bool,
    SetState: *const fn (*anyopaque, u32, usize, ?*const anyopaque, usize, ?*const anyopaque) callconv(win_cc) i32,
    GetFactory: *const fn (*anyopaque, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
};

pub const IDXCoreAdapterListVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetAdapter: *const fn (*anyopaque, u32, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
    GetAdapterCount: *const fn (*anyopaque) callconv(win_cc) u32,
    IsStale: *const fn (*anyopaque) callconv(win_cc) bool,
    GetFactory: *const fn (*anyopaque, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
    Sort: *const fn (*anyopaque, u32, ?[*]const u32) callconv(win_cc) i32,
    IsAdapterPreferenceSupported: *const fn (*anyopaque, u32) callconv(win_cc) bool,
};

pub const IDXCoreAdapterFactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateAdapterList: *const fn (*anyopaque, u32, ?[*]const Guid, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
    GetAdapterByLuid: *const fn (*anyopaque, ?*const DXCoreLuid, ?*const Guid, ?*?*anyopaque) callconv(win_cc) i32,
    IsNotificationTypeSupported: *const fn (*anyopaque, u32) callconv(win_cc) bool,
    RegisterEventNotification: *const fn (*anyopaque, ?*anyopaque, u32, ?*anyopaque, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    UnregisterEventNotification: *const fn (*anyopaque, u32) callconv(win_cc) i32,
};

const DXCORE_DESC_Z: [:0]const u8 = "AMD Radeon RX 7900 XT (Vodka DXCore)";

const DXCoreAdapterObj = extern struct {
    lpVtbl: *const IDXCoreAdapterVtbl,
    ref_count: std.atomic.Value(u32),
};

const DXCoreAdapterListObj = extern struct {
    lpVtbl: *const IDXCoreAdapterListVtbl,
    ref_count: std.atomic.Value(u32),
    adapter_count: u32,
};

const DXCoreAdapterFactoryObj = extern struct {
    lpVtbl: *const IDXCoreAdapterFactoryVtbl,
    ref_count: std.atomic.Value(u32),
    next_cookie: std.atomic.Value(u32),
};

fn dxcAdapterQi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IDXCoreAdapter)) {
        _ = dxcAdapterAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn dxcAdapterAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *DXCoreAdapterObj = @ptrCast(@alignCast(self));
    return obj.ref_count.fetchAdd(1, .acq_rel) + 1;
}
fn dxcAdapterRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *DXCoreAdapterObj = @ptrCast(@alignCast(self));
    const prev = obj.ref_count.load(.acquire);
    if (prev <= 1) return 1;
    return obj.ref_count.fetchSub(1, .acq_rel) - 1;
}
fn dxcAdapterIsValid(_: *anyopaque) callconv(win_cc) bool {
    return true;
}
fn dxcAdapterIsAttrSupported(_: *anyopaque, attr: ?*const Guid) callconv(win_cc) bool {
    const g = attr orelse return false;
    return g.eql(DXCORE_ADAPTER_ATTRIBUTE_D3D11_GRAPHICS) or
        g.eql(DXCORE_ADAPTER_ATTRIBUTE_D3D12_GRAPHICS) or
        g.eql(DXCORE_ADAPTER_ATTRIBUTE_D3D12_CORE_COMPUTE);
}
fn dxcAdapterIsPropSupported(_: *anyopaque, prop: u32) callconv(win_cc) bool {
    return prop <= @intFromEnum(DXCoreAdapterProperty.HardwareIDParts);
}
fn dxcAdapterGetPropSize(_: *anyopaque, prop: u32, out_size: ?*usize) callconv(win_cc) i32 {
    const sz = out_size orelse return E_POINTER;
    sz.* = switch (prop) {
        0 => @sizeOf(DXCoreLuid),
        1 => @sizeOf(u64),
        2 => DXCORE_DESC_Z.len + 1,
        3 => @sizeOf(DXCoreHardwareID),
        4, 5, 6 => @sizeOf(u32),
        7, 8, 9 => @sizeOf(u64),
        10, 11, 12, 13 => @sizeOf(bool),
        14 => @sizeOf(DXCoreHardwareID),
        else => return DXGI_ERROR_UNSUPPORTED,
    };
    return S_OK;
}
fn dxcAdapterGetProp(_: *anyopaque, prop: u32, buf_size: usize, buf: ?*anyopaque) callconv(win_cc) i32 {
    const dst = buf orelse return E_POINTER;
    var req_size: usize = 0;
    const hr = dxcAdapterGetPropSize(undefined, prop, &req_size);
    if (hr != S_OK) return hr;
    if (buf_size < req_size) return E_INVALIDARG;

    const dst_bytes: [*]u8 = @ptrCast(dst);
    switch (prop) {
        0 => {
            const v = DXCoreLuid{};
            @memcpy(dst_bytes[0..@sizeOf(DXCoreLuid)], std.mem.asBytes(&v));
        },
        1 => {
            const v: u64 = 0x001F_0000_5DE2_0001;
            @memcpy(dst_bytes[0..@sizeOf(u64)], std.mem.asBytes(&v));
        },
        2 => {
            @memcpy(dst_bytes[0 .. DXCORE_DESC_Z.len + 1], DXCORE_DESC_Z[0 .. DXCORE_DESC_Z.len + 1]);
        },
        3, 14 => {
            const v = DXCoreHardwareID{};
            @memcpy(dst_bytes[0..@sizeOf(DXCoreHardwareID)], std.mem.asBytes(&v));
        },
        4 => {
            const v: u32 = 3000; // WDDM 3.0
            @memcpy(dst_bytes[0..@sizeOf(u32)], std.mem.asBytes(&v));
        },
        5, 6 => {
            const v: u32 = 1;
            @memcpy(dst_bytes[0..@sizeOf(u32)], std.mem.asBytes(&v));
        },
        7 => {
            const v: u64 = AMD_RDNA3_VRAM_BYTES;
            @memcpy(dst_bytes[0..@sizeOf(u64)], std.mem.asBytes(&v));
        },
        8 => {
            const v: u64 = 0;
            @memcpy(dst_bytes[0..@sizeOf(u64)], std.mem.asBytes(&v));
        },
        9 => {
            const v: u64 = AMD_RDNA3_SHARED_BYTES;
            @memcpy(dst_bytes[0..@sizeOf(u64)], std.mem.asBytes(&v));
        },
        10, 11 => {
            dst_bytes[0] = 1;
        },
        12, 13 => {
            dst_bytes[0] = 0;
        },
        else => return DXGI_ERROR_UNSUPPORTED,
    }
    return S_OK;
}
fn dxcAdapterIsQueryStateSupported(_: *anyopaque, state: u32) callconv(win_cc) bool {
    return state == 0 or state == 1; // AdapterMemoryBudget / AdapterMemoryBudgetNodeSegmentGroup
}
fn dxcAdapterQueryState(
    _: *anyopaque,
    state: u32,
    _: usize,
    _: ?*const anyopaque,
    out_size: usize,
    out_buf: ?*anyopaque,
) callconv(win_cc) i32 {
    if (state != 0 and state != 1) return DXGI_ERROR_UNSUPPORTED;
    const dst = out_buf orelse return E_POINTER;
    if (out_size < @sizeOf(DXCoreAdapterMemoryBudget)) return E_INVALIDARG;
    const budget = DXCoreAdapterMemoryBudget{};
    const dst_bytes: [*]u8 = @ptrCast(dst);
    @memcpy(dst_bytes[0..@sizeOf(DXCoreAdapterMemoryBudget)], std.mem.asBytes(&budget));
    return S_OK;
}
fn dxcAdapterIsSetStateSupported(_: *anyopaque, state: u32) callconv(win_cc) bool {
    return state == 0;
}
fn dxcAdapterSetState(_: *anyopaque, state: u32, _: usize, _: ?*const anyopaque, _: usize, _: ?*const anyopaque) callconv(win_cc) i32 {
    return if (state == 0) S_OK else DXGI_ERROR_UNSUPPORTED;
}
fn dxcAdapterGetFactory(_: *anyopaque, riid: ?*const Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxcoreCreateAdapterFactoryImpl(riid, ppv);
}

const g_dxcore_adapter_vtbl = IDXCoreAdapterVtbl{
    .QueryInterface = dxcAdapterQi,
    .AddRef = dxcAdapterAddRef,
    .Release = dxcAdapterRelease,
    .IsValid = dxcAdapterIsValid,
    .IsAttributeSupported = dxcAdapterIsAttrSupported,
    .IsPropertySupported = dxcAdapterIsPropSupported,
    .GetProperty = dxcAdapterGetProp,
    .GetPropertySize = dxcAdapterGetPropSize,
    .IsQueryStateSupported = dxcAdapterIsQueryStateSupported,
    .QueryState = dxcAdapterQueryState,
    .IsSetStateSupported = dxcAdapterIsSetStateSupported,
    .SetState = dxcAdapterSetState,
    .GetFactory = dxcAdapterGetFactory,
};

var g_dxcore_adapter = DXCoreAdapterObj{
    .lpVtbl = &g_dxcore_adapter_vtbl,
    .ref_count = std.atomic.Value(u32).init(1),
};

fn dxcListQi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IDXCoreAdapterList)) {
        _ = dxcListAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn dxcListAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *DXCoreAdapterListObj = @ptrCast(@alignCast(self));
    return obj.ref_count.fetchAdd(1, .acq_rel) + 1;
}
fn dxcListRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *DXCoreAdapterListObj = @ptrCast(@alignCast(self));
    const prev = obj.ref_count.load(.acquire);
    if (prev <= 1) return 1;
    return obj.ref_count.fetchSub(1, .acq_rel) - 1;
}
fn dxcListGetAdapter(self: *anyopaque, index: u32, riid: ?*const Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    const obj: *const DXCoreAdapterListObj = @ptrCast(@alignCast(self));
    if (index >= obj.adapter_count) return E_INVALIDARG;
    return dxcAdapterQi(&g_dxcore_adapter, riid, out);
}
fn dxcListGetAdapterCount(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *const DXCoreAdapterListObj = @ptrCast(@alignCast(self));
    return obj.adapter_count;
}
fn dxcListIsStale(_: *anyopaque) callconv(win_cc) bool {
    return false;
}
fn dxcListGetFactory(_: *anyopaque, riid: ?*const Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    return dxcoreCreateAdapterFactoryImpl(riid, ppv);
}
fn dxcListSort(_: *anyopaque, num_prefs: u32, prefs: ?[*]const u32) callconv(win_cc) i32 {
    if (num_prefs > 0 and prefs == null) return E_INVALIDARG;
    return S_OK;
}
fn dxcListIsPrefSupported(_: *anyopaque, pref: u32) callconv(win_cc) bool {
    return pref <= 2; // Hardware / MinimumPower / HighPerformance
}

const g_dxcore_list_vtbl = IDXCoreAdapterListVtbl{
    .QueryInterface = dxcListQi,
    .AddRef = dxcListAddRef,
    .Release = dxcListRelease,
    .GetAdapter = dxcListGetAdapter,
    .GetAdapterCount = dxcListGetAdapterCount,
    .IsStale = dxcListIsStale,
    .GetFactory = dxcListGetFactory,
    .Sort = dxcListSort,
    .IsAdapterPreferenceSupported = dxcListIsPrefSupported,
};

var g_dxcore_list_one = DXCoreAdapterListObj{
    .lpVtbl = &g_dxcore_list_vtbl,
    .ref_count = std.atomic.Value(u32).init(1),
    .adapter_count = 1,
};

var g_dxcore_list_empty = DXCoreAdapterListObj{
    .lpVtbl = &g_dxcore_list_vtbl,
    .ref_count = std.atomic.Value(u32).init(1),
    .adapter_count = 0,
};

fn dxcFactoryQi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IDXCoreAdapterFactory)) {
        _ = dxcFactoryAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
// Keep the factory singleton alive (column-still distillation reaches ~95% ABV before dilution).
fn dxcFactoryAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *DXCoreAdapterFactoryObj = @ptrCast(@alignCast(self));
    return obj.ref_count.fetchAdd(1, .acq_rel) + 1;
}
fn dxcFactoryRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *DXCoreAdapterFactoryObj = @ptrCast(@alignCast(self));
    const prev = obj.ref_count.load(.acquire);
    if (prev <= 1) return 1;
    return obj.ref_count.fetchSub(1, .acq_rel) - 1;
}
fn dxcFactoryCreateAdapterList(
    _: *anyopaque,
    num_attrs: u32,
    attrs: ?[*]const Guid,
    riid: ?*const Guid,
    ppv: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    if (num_attrs > 0 and attrs == null) return E_INVALIDARG;
    var matches = true;
    if (attrs) |arr| {
        for (0..num_attrs) |i| {
            if (!dxcAdapterIsAttrSupported(&g_dxcore_adapter, &arr[i])) {
                matches = false;
                break;
            }
        }
    }
    const target: *anyopaque = if (matches) &g_dxcore_list_one else &g_dxcore_list_empty;
    return dxcListQi(target, riid, out);
}
fn dxcFactoryGetAdapterByLuid(
    _: *anyopaque,
    luid: ?*const DXCoreLuid,
    riid: ?*const Guid,
    ppv: ?*?*anyopaque,
) callconv(win_cc) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    const l = luid orelse return E_INVALIDARG;
    if (l.low_part == AMD_VENDOR_ID and l.high_part == 0) {
        return dxcAdapterQi(&g_dxcore_adapter, riid, out);
    }
    return E_INVALIDARG;
}
fn dxcFactoryIsNotifSupported(_: *anyopaque, notif_type: u32) callconv(win_cc) bool {
    return notif_type <= 3;
}
fn dxcFactoryRegisterNotif(
    self: *anyopaque,
    dxcore_obj: ?*anyopaque,
    notif_type: u32,
    cb: ?*anyopaque,
    _: ?*anyopaque,
    out_cookie: ?*u32,
) callconv(win_cc) i32 {
    if (dxcore_obj == null or cb == null or out_cookie == null) return E_INVALIDARG;
    if (notif_type > 3) return DXGI_ERROR_UNSUPPORTED;
    const fac: *DXCoreAdapterFactoryObj = @ptrCast(@alignCast(self));
    out_cookie.?.* = fac.next_cookie.fetchAdd(1, .acq_rel);
    return S_OK;
}
fn dxcFactoryUnregisterNotif(_: *anyopaque, cookie: u32) callconv(win_cc) i32 {
    return if (cookie != 0) S_OK else E_INVALIDARG;
}

const g_dxcore_factory_vtbl = IDXCoreAdapterFactoryVtbl{
    .QueryInterface = dxcFactoryQi,
    .AddRef = dxcFactoryAddRef,
    .Release = dxcFactoryRelease,
    .CreateAdapterList = dxcFactoryCreateAdapterList,
    .GetAdapterByLuid = dxcFactoryGetAdapterByLuid,
    .IsNotificationTypeSupported = dxcFactoryIsNotifSupported,
    .RegisterEventNotification = dxcFactoryRegisterNotif,
    .UnregisterEventNotification = dxcFactoryUnregisterNotif,
};

var g_dxcore_factory = DXCoreAdapterFactoryObj{
    .lpVtbl = &g_dxcore_factory_vtbl,
    .ref_count = std.atomic.Value(u32).init(1),
    .next_cookie = std.atomic.Value(u32).init(1),
};

pub fn dxcoreCreateAdapterFactoryImpl(riid: ?*const Guid, ppv: ?*?*anyopaque) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    return dxcFactoryQi(&g_dxcore_factory, riid, out);
}

// ============================================================================
// 5. From-Scratch DxDiag COM Provider (dxdiagn.dll), DX8VB (dx8vb.dll), DMusic32
// ============================================================================

pub const CLSID_DxDiagProvider = Guid{
    .data1 = 0xA65B8071,
    .data2 = 0x3BFE,
    .data3 = 0x4213,
    .data4 = .{ 0x9A, 0x5B, 0x49, 0x1D, 0xA4, 0x46, 0x1C, 0xA7 },
};
pub const IID_IDxDiagProvider = Guid{
    .data1 = 0x9C6B4CB0,
    .data2 = 0x23F8,
    .data3 = 0x49CC,
    .data4 = .{ 0xA3, 0xED, 0x45, 0xA5, 0x50, 0x00, 0xA6, 0xD2 },
};
pub const IID_IDxDiagContainer = Guid{
    .data1 = 0x7D0F462F,
    .data2 = 0x4064,
    .data3 = 0x4862,
    .data4 = .{ 0xBC, 0x7F, 0x93, 0x3E, 0x50, 0x58, 0xC1, 0x0F },
};

pub const IDxDiagContainerVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetNumberOfChildContainers: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    EnumChildContainerNames: *const fn (*anyopaque, u32, ?[*]u16, u32) callconv(win_cc) i32,
    GetChildContainer: *const fn (*anyopaque, ?[*:0]const u16, ?*?*anyopaque) callconv(win_cc) i32,
    GetNumberOfProps: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    EnumPropNames: *const fn (*anyopaque, u32, ?[*]u16, u32) callconv(win_cc) i32,
    GetProp: *const fn (*anyopaque, ?[*:0]const u16, ?*anyopaque) callconv(win_cc) i32,
};

pub const IDxDiagProviderVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Initialize: *const fn (*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    GetRootContainer: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
};

const dxdiag_root_children = [_][]const u8{
    "DxDiag_SystemInfo",
    "DxDiag_DisplayDevices",
    "DxDiag_DirectSound",
};

fn dxdiagContQi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IDxDiagContainer)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn dxdiagContNumChildren(_: *anyopaque, out: ?*u32) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    p.* = dxdiag_root_children.len;
    return S_OK;
}
fn dxdiagContEnumChild(_: *anyopaque, idx: u32, buf: ?[*]u16, cch: u32) callconv(win_cc) i32 {
    const b = buf orelse return E_POINTER;
    if (idx >= dxdiag_root_children.len) return E_INVALIDARG;
    if (cch == 0) return E_INVALIDARG;
    _ = utf16.asciiToUtf16Buf(dxdiag_root_children[idx], b[0..cch]);
    return S_OK;
}
fn dxdiagContGetChild(self: *anyopaque, name: ?[*:0]const u16, out: ?*?*anyopaque) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    if (name == null) {
        p.* = null;
        return E_INVALIDARG;
    }
    p.* = self;
    return S_OK;
}
fn dxdiagContNumProps(_: *anyopaque, out: ?*u32) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    p.* = 0;
    return S_OK;
}
fn dxdiagContEnumProp(_: *anyopaque, _: u32, _: ?[*]u16, _: u32) callconv(win_cc) i32 {
    return E_INVALIDARG;
}
fn dxdiagContGetProp(_: *anyopaque, _: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) i32 {
    return E_INVALIDARG;
}

const g_dxdiag_container_vtbl = IDxDiagContainerVtbl{
    .QueryInterface = dxdiagContQi,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .GetNumberOfChildContainers = dxdiagContNumChildren,
    .EnumChildContainerNames = dxdiagContEnumChild,
    .GetChildContainer = dxdiagContGetChild,
    .GetNumberOfProps = dxdiagContNumProps,
    .EnumPropNames = dxdiagContEnumProp,
    .GetProp = dxdiagContGetProp,
};

pub var g_dxdiag_root_container = com_base.ComObject{ .lpVtbl = &g_dxdiag_container_vtbl };

fn dxdiagProvQi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IDxDiagProvider)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn dxdiagProvInit(_: *anyopaque, init_params: ?*const anyopaque) callconv(win_cc) i32 {
    if (init_params == null) return E_INVALIDARG;
    return S_OK;
}
fn dxdiagProvGetRoot(_: *anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    p.* = &g_dxdiag_root_container;
    return S_OK;
}

const g_dxdiag_provider_vtbl = IDxDiagProviderVtbl{
    .QueryInterface = dxdiagProvQi,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .Initialize = dxdiagProvInit,
    .GetRootContainer = dxdiagProvGetRoot,
};

pub var g_dxdiag_provider = com_base.ComObject{ .lpVtbl = &g_dxdiag_provider_vtbl };

fn createDxDiagProvider(riid: ?*const Guid, ppv: *?*anyopaque) i32 {
    return dxdiagProvQi(&g_dxdiag_provider, riid, ppv);
}

pub const DxDiagFactory = makeClassFactory(createDxDiagProvider);

// DX8VB CLSID_DirectX8
pub const CLSID_DirectX8 = Guid{
    .data1 = 0xE7FF1300,
    .data2 = 0x96A5,
    .data3 = 0x11D3,
    .data4 = .{ 0xAC, 0x85, 0x00, 0xC0, 0x4F, 0xC2, 0xC6, 0x02 },
};

// ============================================================================
// 6. From-Scratch WinG32 (wing32.dll), DCI (dciman32.dll), Cards (cards.dll)
// ============================================================================

pub const BitmapInfoHeader = extern struct {
    biSize: u32 = @sizeOf(BitmapInfoHeader),
    biWidth: i32 = 0,
    biHeight: i32 = 0,
    biPlanes: u16 = 1,
    biBitCount: u16 = 8,
    biCompression: u32 = 0,
    biSizeImage: u32 = 0,
    biXPelsPerMeter: i32 = 0,
    biYPelsPerMeter: i32 = 0,
    biClrUsed: u32 = 0,
    biClrImportant: u32 = 0,
};

pub const RgbQuad = extern struct {
    rgbBlue: u8 = 0,
    rgbGreen: u8 = 0,
    rgbRed: u8 = 0,
    rgbReserved: u8 = 0,
};

const MAX_WING_SLOTS = 8;
const WING_MAX_PIXELS = 64 * 1024; // 64 KiB per static from-scratch DIB slot
const WING_DC_TAG: usize = 0x5747_0100;
const WING_BM_TAG: usize = 0x5747_0200;
const WING_PAL_HANDLE: usize = 0x5747_0301;
const WING_BRUSH_HANDLE: usize = 0x5747_0401;

const WinGSlot = struct {
    in_use: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    has_bitmap: bool = false,
    header: BitmapInfoHeader = .{},
    palette: [256]RgbQuad = @splat(.{}),
    pixels: [WING_MAX_PIXELS]u8 = @splat(0),
};

var g_wing_slots: [MAX_WING_SLOTS]WinGSlot = @splat(.{});

fn wingSlotFromDc(hdc: usize) ?*WinGSlot {
    if (hdc < WING_DC_TAG or hdc >= WING_DC_TAG + MAX_WING_SLOTS) return null;
    const idx = hdc - WING_DC_TAG;
    if (g_wing_slots[idx].in_use.load(.acquire) == 0) return null;
    return &g_wing_slots[idx];
}

fn wingSlotFromBm(hbm: usize) ?*WinGSlot {
    if (hbm < WING_BM_TAG or hbm >= WING_BM_TAG + MAX_WING_SLOTS) return null;
    const idx = hbm - WING_BM_TAG;
    if (g_wing_slots[idx].in_use.load(.acquire) == 0 or !g_wing_slots[idx].has_bitmap) return null;
    return &g_wing_slots[idx];
}

pub fn wingCreateDCImpl() usize {
    for (&g_wing_slots, 0..) |*slot, i| {
        if (slot.in_use.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) {
            slot.has_bitmap = false;
            slot.header = .{};
            return WING_DC_TAG + i;
        }
    }
    return 0;
}

pub fn wingRecommendDIBFormatImpl(hdr: ?*BitmapInfoHeader) DllBool {
    const h = hdr orelse return dllFalse();
    h.* = .{
        .biSize = @sizeOf(BitmapInfoHeader),
        .biWidth = 1,
        .biHeight = -1, // top-down DIB recommended
        .biPlanes = 1,
        .biBitCount = 8,
        .biCompression = 0,
        .biSizeImage = 0,
        .biXPelsPerMeter = 0,
        .biYPelsPerMeter = 0,
        .biClrUsed = 0,
        .biClrImportant = 0,
    };
    return dllTrue();
}

pub fn wingCreateBitmapImpl(hdc: usize, hdr: ?*const BitmapInfoHeader, out_bits: ?*?*anyopaque) usize {
    const h = hdr orelse return 0;
    const slot = wingSlotFromDc(hdc) orelse return 0;
    const w_abs: u32 = if (h.biWidth < 0) @intCast(-h.biWidth) else @intCast(h.biWidth);
    const h_abs: u32 = if (h.biHeight < 0) @intCast(-h.biHeight) else @intCast(h.biHeight);
    if (w_abs == 0 or h_abs == 0) return 0;
    const bpp: u32 = if (h.biBitCount == 0) 8 else h.biBitCount;
    const stride = ((w_abs * bpp + 31) / 32) * 4;
    const total = @min(@as(usize, stride) * @as(usize, h_abs), WING_MAX_PIXELS);
    @memset(slot.pixels[0..total], 0);
    slot.header = h.*;
    slot.has_bitmap = true;
    if (out_bits) |bits| bits.* = &slot.pixels[0];
    const idx = hdc - WING_DC_TAG;
    return WING_BM_TAG + idx;
}

pub fn wingGetDIBPointerImpl(hbm: usize, out_hdr: ?*BitmapInfoHeader) ?*anyopaque {
    const slot = wingSlotFromBm(hbm) orelse return null;
    if (out_hdr) |h| h.* = slot.header;
    return &slot.pixels[0];
}

pub fn wingGetDIBColorTableImpl(hdc: usize, start: u32, count: u32, out_colors: ?[*]RgbQuad) u32 {
    const slot = wingSlotFromDc(hdc) orelse return 0;
    const dst = out_colors orelse return 0;
    if (start >= 256) return 0;
    const n = @min(count, 256 - start);
    for (0..n) |i| dst[i] = slot.palette[start + i];
    return n;
}

pub fn wingSetDIBColorTableImpl(hdc: usize, start: u32, count: u32, in_colors: ?[*]const RgbQuad) u32 {
    const slot = wingSlotFromDc(hdc) orelse return 0;
    const src = in_colors orelse return 0;
    if (start >= 256) return 0;
    const n = @min(count, 256 - start);
    for (0..n) |i| slot.palette[start + i] = src[i];
    return n;
}

pub fn wingBitBltImpl(
    hdc_dst: usize,
    x_dst: i32,
    y_dst: i32,
    w: i32,
    h: i32,
    hdc_src: usize,
    x_src: i32,
    y_src: i32,
) DllBool {
    if (w <= 0 or h <= 0) return dllTrue();
    const s_dst = wingSlotFromDc(hdc_dst);
    const s_src = wingSlotFromDc(hdc_src);
    if (s_dst != null and s_src != null and s_dst.?.has_bitmap and s_src.?.has_bitmap) {
        const dst = s_dst.?;
        const src = s_src.?;
        const bpp_bytes: usize = @max(@as(usize, dst.header.biBitCount / 8), 1);
        const dw: usize = @intCast(@abs(dst.header.biWidth));
        const dh: usize = @intCast(@abs(dst.header.biHeight));
        const sw: usize = @intCast(@abs(src.header.biWidth));
        const sh: usize = @intCast(@abs(src.header.biHeight));
        const d_stride = ((dw * bpp_bytes + 3) / 4) * 4;
        const s_stride = ((sw * bpp_bytes + 3) / 4) * 4;
        if (x_dst >= 0 and y_dst >= 0 and x_src >= 0 and y_src >= 0) {
            const xd: usize = @intCast(x_dst);
            const yd: usize = @intCast(y_dst);
            const xs: usize = @intCast(x_src);
            const ys: usize = @intCast(y_src);
            const cw: usize = @min(@as(usize, @intCast(w)), @min(dw -| xd, sw -| xs));
            const ch: usize = @min(@as(usize, @intCast(h)), @min(dh -| yd, sh -| ys));
            for (0..ch) |row| {
                const doff = (yd + row) * d_stride + xd * bpp_bytes;
                const soff = (ys + row) * s_stride + xs * bpp_bytes;
                const len = cw * bpp_bytes;
                if (doff + len <= WING_MAX_PIXELS and soff + len <= WING_MAX_PIXELS) {
                    @memcpy(dst.pixels[doff .. doff + len], src.pixels[soff .. soff + len]);
                }
            }
        }
    }
    return dllTrue();
}

pub fn wingStretchBltImpl(
    hdc_dst: usize,
    x_dst: i32,
    y_dst: i32,
    w_dst: i32,
    h_dst: i32,
    hdc_src: usize,
    x_src: i32,
    y_src: i32,
    w_src: i32,
    h_src: i32,
) DllBool {
    if (w_dst == w_src and h_dst == h_src) {
        return wingBitBltImpl(hdc_dst, x_dst, y_dst, w_dst, h_dst, hdc_src, x_src, y_src);
    }
    return dllTrue();
}

pub fn wingCreateHalftonePaletteImpl() usize {
    return WING_PAL_HANDLE;
}

pub fn wingCreateHalftoneBrushImpl() usize {
    return WING_BRUSH_HANDLE;
}

pub fn wingResetAllForTest() void {
    for (&g_wing_slots) |*slot| {
        slot.in_use.store(0, .release);
        slot.has_bitmap = false;
    }
}

// DCI (dciman32.dll)
pub const DCI_OK: i32 = 0;
pub const DCI_FAIL_GENERIC: i32 = -1;
pub const DCI_FAIL_UNSUPPORTEDVERSION: i32 = -2;
pub const DCI_FAIL_INVALIDSURFACE: i32 = -3;
pub const DCI_FAIL_UNSUPPORTED: i32 = -4;

pub const DCISurfaceInfo = extern struct {
    dwSize: u32 = @sizeOf(DCISurfaceInfo),
    dwDCICaps: u32 = 0x1,
    dwCompression: u32 = 0,
    dwMask: [3]u32 = .{ 0x00FF0000, 0x0000FF00, 0x000000FF },
    dwWidth: u32 = 1920,
    dwHeight: u32 = 1080,
    lStride: i32 = 1920 * 4,
    dwBitCount: u32 = 32,
    dwOffSurface: usize = 0,
    wSelSurface: u16 = 0,
    wReserved: u16 = 0,
    dwReserved1: u32 = 0,
    dwReserved2: u32 = 0,
    dwReserved3: u32 = 0,
    BeginAccess: ?*const anyopaque = null,
    EndAccess: ?*const anyopaque = null,
    DestroySurface: ?*const anyopaque = null,
};

var g_dci_primary_surface: DCISurfaceInfo = .{};
var g_dci_next_provider = std.atomic.Value(u32).init(1);
var g_dci_next_watch = std.atomic.Value(u32).init(1);

pub fn dciOpenProviderImpl() usize {
    return 0xDC10_0000 | @as(usize, g_dci_next_provider.fetchAdd(1, .acq_rel));
}

pub fn dciCreatePrimaryImpl(hdc: usize, out_surface: ?*?*DCISurfaceInfo) i32 {
    if (hdc == 0) return DCI_FAIL_GENERIC;
    const out = out_surface orelse return DCI_FAIL_GENERIC;
    g_dci_primary_surface = .{};
    out.* = &g_dci_primary_surface;
    return DCI_OK;
}

pub fn dciWinWatchOpenImpl(hwnd: usize) usize {
    if (hwnd == 0) return 0;
    return 0xDC20_0000 | @as(usize, g_dci_next_watch.fetchAdd(1, .acq_rel));
}

// Cards (cards.dll)
pub const CARDS_DEFAULT_WIDTH: i32 = 71;
pub const CARDS_DEFAULT_HEIGHT: i32 = 96;

var g_cards_initialized = std.atomic.Value(u32).init(0);
var g_cards_draw_count = std.atomic.Value(u32).init(0);

pub fn cardsInitImpl(out_dx: ?*i32, out_dy: ?*i32) DllBool {
    if (out_dx) |dx| dx.* = CARDS_DEFAULT_WIDTH;
    if (out_dy) |dy| dy.* = CARDS_DEFAULT_HEIGHT;
    g_cards_initialized.store(1, .release);
    return dllTrue();
}

pub fn cardsDrawImpl(_: usize, _: i32, _: i32, card: i32, mode: i32, _: u32) DllBool {
    if (g_cards_initialized.load(.acquire) == 0) return dllFalse();
    if (card < 0 or mode < 0) return dllFalse();
    _ = g_cards_draw_count.fetchAdd(1, .acq_rel);
    return dllTrue();
}

pub fn cardsDrawExtImpl(_: usize, _: i32, _: i32, dx: i32, dy: i32, card: i32, mode: i32, _: u32) DllBool {
    if (g_cards_initialized.load(.acquire) == 0) return dllFalse();
    if (dx <= 0 or dy <= 0 or card < 0 or mode < 0) return dllFalse();
    _ = g_cards_draw_count.fetchAdd(1, .acq_rel);
    return dllTrue();
}

pub fn cardsAnimateImpl(_: usize, _: i32, _: i32, _: i32, frame: i32) DllBool {
    if (g_cards_initialized.load(.acquire) == 0) return dllFalse();
    return if (frame >= 0 and frame < 4) dllTrue() else dllFalse();
}

pub fn cardsTermImpl() void {
    g_cards_initialized.store(0, .release);
}

pub fn cardsGetDrawCount() u32 {
    return g_cards_draw_count.load(.acquire);
}

// ============================================================================
// 7. From-Scratch RTWorkQ Engine — rtworkq.dll
// ============================================================================

pub const IID_IRtwqAsyncResult = Guid{
    .data1 = 0xac6b7889,
    .data2 = 0x0740,
    .data3 = 0x4d51,
    .data4 = .{ 0x86, 0x19, 0x90, 0x59, 0x94, 0xa5, 0x5c, 0xc6 },
};
pub const IID_IRtwqAsyncCallback = Guid{
    .data1 = 0xa27003cf,
    .data2 = 0x2354,
    .data3 = 0x4f2a,
    .data4 = .{ 0x8d, 0x6a, 0xab, 0x7c, 0xff, 0x15, 0x43, 0x7e },
};

pub const RTWQ_STANDARD_WORKQUEUE: u32 = 0;
pub const RTWQ_MULTITHREADED_WORKQUEUE: u32 = 4;

pub const IRtwqAsyncCallbackVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetParameters: *const fn (*anyopaque, ?*u32, ?*u32) callconv(win_cc) i32,
    Invoke: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
};

pub const IRtwqAsyncResultVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetState: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetStatus: *const fn (*anyopaque) callconv(win_cc) i32,
    SetStatus: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    GetObject: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetStateNoAddRef: *const fn (*anyopaque) callconv(win_cc) ?*anyopaque,
};

pub const RtwqAsyncResultObj = extern struct {
    lpVtbl: *const IRtwqAsyncResultVtbl,
    in_use: std.atomic.Value(u32),
    ref_count: std.atomic.Value(u32),
    status: i32,
    app_object: ?*anyopaque,
    callback: ?*anyopaque,
    state: ?*anyopaque,
};

fn rtwqArQi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IRtwqAsyncResult)) {
        _ = rtwqArAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn rtwqArAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *RtwqAsyncResultObj = @ptrCast(@alignCast(self));
    return obj.ref_count.fetchAdd(1, .acq_rel) + 1;
}
fn rtwqArRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *RtwqAsyncResultObj = @ptrCast(@alignCast(self));
    const prev = obj.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        if (obj.app_object) |p| _ = comRelease(p);
        if (obj.callback) |p| _ = comRelease(p);
        if (obj.state) |p| _ = comRelease(p);
        obj.app_object = null;
        obj.callback = null;
        obj.state = null;
        obj.in_use.store(0, .release);
        return 0;
    }
    return prev - 1;
}
fn rtwqArGetState(self: *anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    const obj: *const RtwqAsyncResultObj = @ptrCast(@alignCast(self));
    if (obj.state) |s| {
        _ = comAddRef(s);
        p.* = s;
        return S_OK;
    }
    p.* = null;
    return E_POINTER;
}
fn rtwqArGetStatus(self: *anyopaque) callconv(win_cc) i32 {
    const obj: *const RtwqAsyncResultObj = @ptrCast(@alignCast(self));
    return obj.status;
}
fn rtwqArSetStatus(self: *anyopaque, hr: i32) callconv(win_cc) i32 {
    const obj: *RtwqAsyncResultObj = @ptrCast(@alignCast(self));
    obj.status = hr;
    return S_OK;
}
fn rtwqArGetObject(self: *anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    const obj: *const RtwqAsyncResultObj = @ptrCast(@alignCast(self));
    if (obj.app_object) |o| {
        _ = comAddRef(o);
        p.* = o;
        return S_OK;
    }
    p.* = null;
    return E_POINTER;
}
fn rtwqArGetStateNoAddRef(self: *anyopaque) callconv(win_cc) ?*anyopaque {
    const obj: *const RtwqAsyncResultObj = @ptrCast(@alignCast(self));
    return obj.state;
}

const g_rtwq_ar_vtbl = IRtwqAsyncResultVtbl{
    .QueryInterface = rtwqArQi,
    .AddRef = rtwqArAddRef,
    .Release = rtwqArRelease,
    .GetState = rtwqArGetState,
    .GetStatus = rtwqArGetStatus,
    .SetStatus = rtwqArSetStatus,
    .GetObject = rtwqArGetObject,
    .GetStateNoAddRef = rtwqArGetStateNoAddRef,
};

const MAX_RTWQ_RESULTS = 128;
var g_rtwq_results: [MAX_RTWQ_RESULTS]RtwqAsyncResultObj = @splat(.{
    .lpVtbl = &g_rtwq_ar_vtbl,
    .in_use = std.atomic.Value(u32).init(0),
    .ref_count = std.atomic.Value(u32).init(0),
    .status = S_OK,
    .app_object = null,
    .callback = null,
    .state = null,
});

const RtwqQueueSlot = struct {
    in_use: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    lock_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    queue_id: u32 = 0,
    queue_type: u32 = 0,
    target_queue: u32 = 0,
    mmcss_class: [64]u16 = @splat(0),
    mmcss_class_len: u32 = 0,
    mmcss_task_id: u32 = 0,
    mmcss_priority: i32 = 0,
    long_running: bool = false,
};

const MAX_RTWQ_QUEUES = 64;
const RTWQ_QUEUE_BASE_ID: u32 = 0x100;
var g_rtwq_queues: [MAX_RTWQ_QUEUES]RtwqQueueSlot = @splat(.{});
var g_rtwq_startup_count = std.atomic.Value(u32).init(0);
var g_rtwq_platform_locks = std.atomic.Value(u32).init(0);
var g_rtwq_next_key = std.atomic.Value(u32).init(1);
var g_rtwq_next_task_id = std.atomic.Value(u32).init(1);
var g_rtwq_next_deadline = std.atomic.Value(u32).init(1);
var g_rtwq_next_periodic = std.atomic.Value(u32).init(1);

pub fn rtwqStartupImpl() i32 {
    _ = g_rtwq_startup_count.fetchAdd(1, .acq_rel);
    return S_OK;
}

pub fn rtwqShutdownImpl() i32 {
    const prev = g_rtwq_startup_count.load(.acquire);
    if (prev == 0) return S_OK;
    _ = g_rtwq_startup_count.fetchSub(1, .acq_rel);
    return S_OK;
}

fn rtwqIsStarted() bool {
    return g_rtwq_startup_count.load(.acquire) > 0;
}

fn rtwqFindQueue(queue_id: u32) ?*RtwqQueueSlot {
    if (queue_id < RTWQ_QUEUE_BASE_ID or queue_id >= RTWQ_QUEUE_BASE_ID + MAX_RTWQ_QUEUES) return null;
    const idx = queue_id - RTWQ_QUEUE_BASE_ID;
    if (g_rtwq_queues[idx].in_use.load(.acquire) == 0) return null;
    return &g_rtwq_queues[idx];
}

fn rtwqIsValidQueueId(queue_id: u32) bool {
    if (queue_id == RTWQ_STANDARD_WORKQUEUE or queue_id == RTWQ_MULTITHREADED_WORKQUEUE) return true;
    return rtwqFindQueue(queue_id) != null;
}

pub fn rtwqAllocateWorkQueueImpl(queue_type: u32, out_id: ?*u32) i32 {
    if (!rtwqIsStarted()) return MF_E_PLATFORM_NOT_INITIALIZED;
    const p = out_id orelse return E_POINTER;
    for (&g_rtwq_queues, 0..) |*q, i| {
        if (q.in_use.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) {
            q.queue_id = RTWQ_QUEUE_BASE_ID + @as(u32, @intCast(i));
            q.queue_type = queue_type;
            q.target_queue = RTWQ_STANDARD_WORKQUEUE;
            q.lock_count.store(1, .release);
            q.mmcss_class_len = 0;
            q.mmcss_class[0] = 0;
            q.mmcss_task_id = 0;
            q.mmcss_priority = 0;
            q.long_running = false;
            p.* = q.queue_id;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn rtwqAllocateSerialWorkQueueImpl(target_queue: u32, out_id: ?*u32) i32 {
    if (!rtwqIsStarted()) return MF_E_PLATFORM_NOT_INITIALIZED;
    if (!rtwqIsValidQueueId(target_queue)) return MF_E_INVALIDWORKQUEUE;
    const hr = rtwqAllocateWorkQueueImpl(1, out_id);
    if (hr == S_OK) {
        if (rtwqFindQueue(out_id.?.*)) |q| q.target_queue = target_queue;
    }
    return hr;
}

pub fn rtwqLockSharedWorkQueueImpl(
    usage_class: ?[*:0]const u16,
    base_priority: i32,
    task_id: ?*u32,
    out_id: ?*u32,
) i32 {
    if (!rtwqIsStarted()) return MF_E_PLATFORM_NOT_INITIALIZED;
    const p_id = out_id orelse return E_POINTER;
    const hr = rtwqAllocateWorkQueueImpl(2, p_id);
    if (hr != S_OK) return hr;
    if (rtwqFindQueue(p_id.*)) |q| {
        q.mmcss_priority = base_priority;
        if (usage_class) |wstr| {
            const wlen = @min(utf16.lenW(wstr), q.mmcss_class.len - 1);
            for (0..wlen) |i| q.mmcss_class[i] = wstr[i];
            q.mmcss_class[wlen] = 0;
            q.mmcss_class_len = @intCast(wlen);
        }
        const assigned_task = if (task_id) |tid| blk: {
            if (tid.* == 0) tid.* = g_rtwq_next_task_id.fetchAdd(1, .acq_rel);
            break :blk tid.*;
        } else g_rtwq_next_task_id.fetchAdd(1, .acq_rel);
        q.mmcss_task_id = assigned_task;
    }
    return S_OK;
}

pub fn rtwqLockWorkQueueImpl(queue_id: u32) i32 {
    if (!rtwqIsStarted()) return MF_E_PLATFORM_NOT_INITIALIZED;
    if (queue_id == RTWQ_STANDARD_WORKQUEUE or queue_id == RTWQ_MULTITHREADED_WORKQUEUE) return S_OK;
    const q = rtwqFindQueue(queue_id) orelse return MF_E_INVALIDWORKQUEUE;
    _ = q.lock_count.fetchAdd(1, .acq_rel);
    return S_OK;
}

pub fn rtwqUnlockWorkQueueImpl(queue_id: u32) i32 {
    if (!rtwqIsStarted()) return MF_E_PLATFORM_NOT_INITIALIZED;
    if (queue_id == RTWQ_STANDARD_WORKQUEUE or queue_id == RTWQ_MULTITHREADED_WORKQUEUE) return S_OK;
    const q = rtwqFindQueue(queue_id) orelse return MF_E_INVALIDWORKQUEUE;
    const prev = q.lock_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        q.in_use.store(0, .release);
    }
    return S_OK;
}

pub fn rtwqGetWorkQueueMMCSSClassImpl(queue_id: u32, buf: ?[*]u16, cch_in_out: ?*u32) i32 {
    if (!rtwqIsStarted()) return MF_E_PLATFORM_NOT_INITIALIZED;
    const cch = cch_in_out orelse return E_POINTER;
    const q = rtwqFindQueue(queue_id);
    const needed: u32 = if (q) |slot| slot.mmcss_class_len + 1 else 1;
    if (buf == null or cch.* < needed) {
        cch.* = needed;
        return if (buf == null) S_OK else MF_E_BUFFERTOOSMALL;
    }
    if (q) |slot| {
        for (0..slot.mmcss_class_len) |i| buf.?[i] = slot.mmcss_class[i];
        buf.?[slot.mmcss_class_len] = 0;
    } else {
        buf.?[0] = 0;
    }
    cch.* = needed;
    return S_OK;
}

pub fn rtwqGetWorkQueueMMCSSTaskIdImpl(queue_id: u32, out_id: ?*u32) i32 {
    if (!rtwqIsStarted()) return MF_E_PLATFORM_NOT_INITIALIZED;
    const p = out_id orelse return E_POINTER;
    if (rtwqFindQueue(queue_id)) |q| {
        p.* = q.mmcss_task_id;
        return S_OK;
    }
    if (rtwqIsValidQueueId(queue_id)) {
        p.* = 0;
        return S_OK;
    }
    return MF_E_INVALIDWORKQUEUE;
}

pub fn rtwqGetWorkQueueMMCSSPriorityImpl(queue_id: u32, out_prio: ?*i32) i32 {
    if (!rtwqIsStarted()) return MF_E_PLATFORM_NOT_INITIALIZED;
    const p = out_prio orelse return E_POINTER;
    if (rtwqFindQueue(queue_id)) |q| {
        p.* = q.mmcss_priority;
        return S_OK;
    }
    if (rtwqIsValidQueueId(queue_id)) {
        p.* = 0;
        return S_OK;
    }
    return MF_E_INVALIDWORKQUEUE;
}

pub fn rtwqCreateAsyncResultImpl(
    app_object: ?*anyopaque,
    callback: ?*anyopaque,
    state: ?*anyopaque,
    out_result: ?*?*anyopaque,
) i32 {
    const out = out_result orelse return E_POINTER;
    out.* = null;
    for (&g_rtwq_results) |*slot| {
        if (slot.in_use.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) {
            slot.lpVtbl = &g_rtwq_ar_vtbl;
            slot.ref_count.store(1, .release);
            slot.status = S_OK;
            slot.app_object = app_object;
            slot.callback = callback;
            slot.state = state;
            if (app_object) |p| _ = comAddRef(p);
            if (callback) |p| _ = comAddRef(p);
            if (state) |p| _ = comAddRef(p);
            out.* = slot;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn rtwqInvokeCallbackImpl(result_ptr: ?*anyopaque) i32 {
    const raw = result_ptr orelse return E_INVALIDARG;
    const ar: *RtwqAsyncResultObj = @ptrCast(@alignCast(raw));
    const cb_raw = ar.callback orelse return S_OK;
    const cb_obj: *const com_base.ComObject = @ptrCast(@alignCast(cb_raw));
    const cb_vtbl: *const IRtwqAsyncCallbackVtbl = @ptrCast(@alignCast(cb_obj.lpVtbl));
    return cb_vtbl.Invoke(cb_raw, raw);
}

pub fn rtwqPutWorkItemImpl(queue_id: u32, _: i32, result_ptr: ?*anyopaque) i32 {
    if (!rtwqIsStarted()) return MF_E_PLATFORM_NOT_INITIALIZED;
    if (!rtwqIsValidQueueId(queue_id)) return MF_E_INVALIDWORKQUEUE;
    const raw = result_ptr orelse return E_INVALIDARG;
    return rtwqInvokeCallbackImpl(raw);
}

pub fn rtwqScheduleWorkItemImpl(result_ptr: ?*anyopaque, _: i64, out_key: ?*u64) i32 {
    if (!rtwqIsStarted()) return MF_E_PLATFORM_NOT_INITIALIZED;
    const raw = result_ptr orelse return E_INVALIDARG;
    if (out_key) |k| k.* = @as(u64, g_rtwq_next_key.fetchAdd(1, .acq_rel));
    return rtwqInvokeCallbackImpl(raw);
}

pub fn rtwqRegisterWorkQueueMMCSSImpl(
    queue_id: u32,
    usage_class: ?[*:0]const u16,
    task_id: u32,
    priority: i32,
    cb: ?*anyopaque,
    state: ?*anyopaque,
) i32 {
    if (!rtwqIsStarted()) return MF_E_PLATFORM_NOT_INITIALIZED;
    if (!rtwqIsValidQueueId(queue_id)) return MF_E_INVALIDWORKQUEUE;
    if (rtwqFindQueue(queue_id)) |q| {
        q.mmcss_priority = priority;
        q.mmcss_task_id = if (task_id != 0) task_id else g_rtwq_next_task_id.fetchAdd(1, .acq_rel);
        if (usage_class) |wstr| {
            const wlen = @min(utf16.lenW(wstr), q.mmcss_class.len - 1);
            for (0..wlen) |i| q.mmcss_class[i] = wstr[i];
            q.mmcss_class[wlen] = 0;
            q.mmcss_class_len = @intCast(wlen);
        }
    }
    if (cb != null) {
        var ar: ?*anyopaque = null;
        if (rtwqCreateAsyncResultImpl(null, cb, state, &ar) == S_OK) {
            if (ar) |p| {
                _ = rtwqInvokeCallbackImpl(p);
                _ = comRelease(p);
            }
        }
    }
    return S_OK;
}

pub fn rtwqLockPlatformImpl() i32 {
    _ = g_rtwq_platform_locks.fetchAdd(1, .acq_rel);
    return S_OK;
}

pub fn rtwqUnlockPlatformImpl() i32 {
    const prev = g_rtwq_platform_locks.load(.acquire);
    if (prev > 0) _ = g_rtwq_platform_locks.fetchSub(1, .acq_rel);
    return S_OK;
}

pub fn rtwqNextDeadlineId() u32 {
    return g_rtwq_next_deadline.fetchAdd(1, .acq_rel);
}

pub fn rtwqNextPeriodicKey() u32 {
    return g_rtwq_next_periodic.fetchAdd(1, .acq_rel);
}

// ============================================================================
// 8. From-Scratch MFPlay (mfplay.dll) & Generic MFT/DMO Engine
// ============================================================================

pub const IID_IMFPMediaPlayer = Guid{
    .data1 = 0xA714590A,
    .data2 = 0x58AF,
    .data3 = 0x430A,
    .data4 = .{ 0x85, 0xBF, 0x44, 0xF5, 0xEC, 0x83, 0x8D, 0x85 },
};

pub const MFP_MEDIAPLAYER_STATE_EMPTY: u32 = 0;
pub const MFP_MEDIAPLAYER_STATE_STOPPED: u32 = 1;
pub const MFP_MEDIAPLAYER_STATE_PLAYING: u32 = 2;
pub const MFP_MEDIAPLAYER_STATE_PAUSED: u32 = 3;
pub const MFP_MEDIAPLAYER_STATE_SHUTDOWN: u32 = 4;

pub const IMFPMediaPlayerVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Play: *const fn (*anyopaque) callconv(win_cc) i32,
    Pause: *const fn (*anyopaque) callconv(win_cc) i32,
    Stop: *const fn (*anyopaque) callconv(win_cc) i32,
    FrameStep: *const fn (*anyopaque) callconv(win_cc) i32,
    SetPosition: *const fn (*anyopaque, ?*const Guid, ?*const anyopaque) callconv(win_cc) i32,
    GetPosition: *const fn (*anyopaque, ?*const Guid, ?*anyopaque) callconv(win_cc) i32,
    GetDuration: *const fn (*anyopaque, ?*const Guid, ?*anyopaque) callconv(win_cc) i32,
    SetRate: *const fn (*anyopaque, f32) callconv(win_cc) i32,
    GetRate: *const fn (*anyopaque, ?*f32) callconv(win_cc) i32,
    GetSupportedRates: *const fn (*anyopaque, i32, ?*f32, ?*f32) callconv(win_cc) i32,
    GetState: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    CreateMediaItemFromURL: *const fn (*anyopaque, ?[*:0]const u16, i32, usize, ?*?*anyopaque) callconv(win_cc) i32,
    CreateMediaItemFromObject: *const fn (*anyopaque, ?*anyopaque, i32, usize, ?*?*anyopaque) callconv(win_cc) i32,
    SetMediaItem: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    ClearMediaItem: *const fn (*anyopaque) callconv(win_cc) i32,
    GetMediaItem: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetVolume: *const fn (*anyopaque, ?*f32) callconv(win_cc) i32,
    SetVolume: *const fn (*anyopaque, f32) callconv(win_cc) i32,
    GetBalance: *const fn (*anyopaque, ?*f32) callconv(win_cc) i32,
    SetBalance: *const fn (*anyopaque, f32) callconv(win_cc) i32,
    GetMute: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    SetMute: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    GetNativeVideoSize: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetIdealVideoSize: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetVideoSourceRect: *const fn (*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    GetVideoSourceRect: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetAspectRatioMode: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetAspectRatioMode: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetVideoWindow: *const fn (*anyopaque, ?*usize) callconv(win_cc) i32,
    UpdateVideo: *const fn (*anyopaque) callconv(win_cc) i32,
    SetBorderColor: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetBorderColor: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    InsertEffect: *const fn (*anyopaque, ?*anyopaque, i32) callconv(win_cc) i32,
    RemoveEffect: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    RemoveAllEffects: *const fn (*anyopaque) callconv(win_cc) i32,
    Shutdown: *const fn (*anyopaque) callconv(win_cc) i32,
};

pub const MfpPlayerObj = extern struct {
    lpVtbl: *const IMFPMediaPlayerVtbl,
    in_use: std.atomic.Value(u32),
    ref_count: std.atomic.Value(u32),
    state: u32,
    volume: f32,
    balance: f32,
    rate: f32,
    mute: i32,
    aspect_mode: u32,
    border_color: u32,
    hwnd: usize,
};

fn mfpQi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IMFPMediaPlayer)) {
        _ = mfpAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn mfpAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *MfpPlayerObj = @ptrCast(@alignCast(self));
    return obj.ref_count.fetchAdd(1, .acq_rel) + 1;
}
fn mfpRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *MfpPlayerObj = @ptrCast(@alignCast(self));
    const prev = obj.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        obj.in_use.store(0, .release);
        return 0;
    }
    return prev - 1;
}
fn mfpPlay(self: *anyopaque) callconv(win_cc) i32 {
    const obj: *MfpPlayerObj = @ptrCast(@alignCast(self));
    if (obj.state == MFP_MEDIAPLAYER_STATE_SHUTDOWN) return MF_E_SHUTDOWN;
    obj.state = MFP_MEDIAPLAYER_STATE_PLAYING;
    return S_OK;
}
fn mfpPause(self: *anyopaque) callconv(win_cc) i32 {
    const obj: *MfpPlayerObj = @ptrCast(@alignCast(self));
    if (obj.state == MFP_MEDIAPLAYER_STATE_SHUTDOWN) return MF_E_SHUTDOWN;
    obj.state = MFP_MEDIAPLAYER_STATE_PAUSED;
    return S_OK;
}
fn mfpStop(self: *anyopaque) callconv(win_cc) i32 {
    const obj: *MfpPlayerObj = @ptrCast(@alignCast(self));
    if (obj.state == MFP_MEDIAPLAYER_STATE_SHUTDOWN) return MF_E_SHUTDOWN;
    obj.state = MFP_MEDIAPLAYER_STATE_STOPPED;
    return S_OK;
}
fn mfpFrameStep(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mfpSetPosition(_: *anyopaque, _: ?*const Guid, _: ?*const anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mfpGetPosition(_: *anyopaque, _: ?*const Guid, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mfpGetDuration(_: *anyopaque, _: ?*const Guid, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mfpSetRate(self: *anyopaque, r: f32) callconv(win_cc) i32 {
    const obj: *MfpPlayerObj = @ptrCast(@alignCast(self));
    obj.rate = r;
    return S_OK;
}
fn mfpGetRate(self: *anyopaque, out: ?*f32) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    const obj: *const MfpPlayerObj = @ptrCast(@alignCast(self));
    p.* = obj.rate;
    return S_OK;
}
fn mfpGetSupportedRates(_: *anyopaque, _: i32, min_r: ?*f32, max_r: ?*f32) callconv(win_cc) i32 {
    if (min_r) |p| p.* = 0.25;
    if (max_r) |p| p.* = 4.0;
    return S_OK;
}
fn mfpGetState(self: *anyopaque, out: ?*u32) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    const obj: *const MfpPlayerObj = @ptrCast(@alignCast(self));
    p.* = obj.state;
    return S_OK;
}
fn mfpCreateItemUrl(_: *anyopaque, _: ?[*:0]const u16, _: i32, _: usize, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out) |p| p.* = null;
    return S_OK;
}
fn mfpCreateItemObj(_: *anyopaque, _: ?*anyopaque, _: i32, _: usize, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out) |p| p.* = null;
    return S_OK;
}
fn mfpSetMediaItem(self: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    const obj: *MfpPlayerObj = @ptrCast(@alignCast(self));
    if (obj.state == MFP_MEDIAPLAYER_STATE_EMPTY) obj.state = MFP_MEDIAPLAYER_STATE_STOPPED;
    return S_OK;
}
fn mfpClearMediaItem(self: *anyopaque) callconv(win_cc) i32 {
    const obj: *MfpPlayerObj = @ptrCast(@alignCast(self));
    obj.state = MFP_MEDIAPLAYER_STATE_EMPTY;
    return S_OK;
}
fn mfpGetMediaItem(_: *anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    p.* = null;
    return S_FALSE;
}
fn mfpGetVolume(self: *anyopaque, out: ?*f32) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    const obj: *const MfpPlayerObj = @ptrCast(@alignCast(self));
    p.* = obj.volume;
    return S_OK;
}
fn mfpSetVolume(self: *anyopaque, vol: f32) callconv(win_cc) i32 {
    if (vol < 0.0 or vol > 1.0) return E_INVALIDARG;
    const obj: *MfpPlayerObj = @ptrCast(@alignCast(self));
    obj.volume = vol;
    return S_OK;
}
fn mfpGetBalance(self: *anyopaque, out: ?*f32) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    const obj: *const MfpPlayerObj = @ptrCast(@alignCast(self));
    p.* = obj.balance;
    return S_OK;
}
fn mfpSetBalance(self: *anyopaque, bal: f32) callconv(win_cc) i32 {
    if (bal < -1.0 or bal > 1.0) return E_INVALIDARG;
    const obj: *MfpPlayerObj = @ptrCast(@alignCast(self));
    obj.balance = bal;
    return S_OK;
}
fn mfpGetMute(self: *anyopaque, out: ?*i32) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    const obj: *const MfpPlayerObj = @ptrCast(@alignCast(self));
    p.* = obj.mute;
    return S_OK;
}
fn mfpSetMute(self: *anyopaque, m: i32) callconv(win_cc) i32 {
    const obj: *MfpPlayerObj = @ptrCast(@alignCast(self));
    obj.mute = if (m != 0) 1 else 0;
    return S_OK;
}
fn mfpGetVideoSize(_: *anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mfpSetVideoRect(_: *anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mfpGetVideoRect(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mfpSetAspect(self: *anyopaque, mode: u32) callconv(win_cc) i32 {
    const obj: *MfpPlayerObj = @ptrCast(@alignCast(self));
    obj.aspect_mode = mode;
    return S_OK;
}
fn mfpGetAspect(self: *anyopaque, out: ?*u32) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    const obj: *const MfpPlayerObj = @ptrCast(@alignCast(self));
    p.* = obj.aspect_mode;
    return S_OK;
}
fn mfpGetVideoWindow(self: *anyopaque, out: ?*usize) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    const obj: *const MfpPlayerObj = @ptrCast(@alignCast(self));
    p.* = obj.hwnd;
    return S_OK;
}
fn mfpUpdateVideo(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mfpSetBorder(self: *anyopaque, c: u32) callconv(win_cc) i32 {
    const obj: *MfpPlayerObj = @ptrCast(@alignCast(self));
    obj.border_color = c;
    return S_OK;
}
fn mfpGetBorder(self: *anyopaque, out: ?*u32) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    const obj: *const MfpPlayerObj = @ptrCast(@alignCast(self));
    p.* = obj.border_color;
    return S_OK;
}
fn mfpEffectNoop(_: *anyopaque, _: ?*anyopaque, _: i32) callconv(win_cc) i32 {
    return S_OK;
}
fn mfpRemoveEffect(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mfpRemoveAllEffects(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mfpShutdown(self: *anyopaque) callconv(win_cc) i32 {
    const obj: *MfpPlayerObj = @ptrCast(@alignCast(self));
    obj.state = MFP_MEDIAPLAYER_STATE_SHUTDOWN;
    return S_OK;
}

const g_mfp_vtbl = IMFPMediaPlayerVtbl{
    .QueryInterface = mfpQi,
    .AddRef = mfpAddRef,
    .Release = mfpRelease,
    .Play = mfpPlay,
    .Pause = mfpPause,
    .Stop = mfpStop,
    .FrameStep = mfpFrameStep,
    .SetPosition = mfpSetPosition,
    .GetPosition = mfpGetPosition,
    .GetDuration = mfpGetDuration,
    .SetRate = mfpSetRate,
    .GetRate = mfpGetRate,
    .GetSupportedRates = mfpGetSupportedRates,
    .GetState = mfpGetState,
    .CreateMediaItemFromURL = mfpCreateItemUrl,
    .CreateMediaItemFromObject = mfpCreateItemObj,
    .SetMediaItem = mfpSetMediaItem,
    .ClearMediaItem = mfpClearMediaItem,
    .GetMediaItem = mfpGetMediaItem,
    .GetVolume = mfpGetVolume,
    .SetVolume = mfpSetVolume,
    .GetBalance = mfpGetBalance,
    .SetBalance = mfpSetBalance,
    .GetMute = mfpGetMute,
    .SetMute = mfpSetMute,
    .GetNativeVideoSize = mfpGetVideoSize,
    .GetIdealVideoSize = mfpGetVideoSize,
    .SetVideoSourceRect = mfpSetVideoRect,
    .GetVideoSourceRect = mfpGetVideoRect,
    .SetAspectRatioMode = mfpSetAspect,
    .GetAspectRatioMode = mfpGetAspect,
    .GetVideoWindow = mfpGetVideoWindow,
    .UpdateVideo = mfpUpdateVideo,
    .SetBorderColor = mfpSetBorder,
    .GetBorderColor = mfpGetBorder,
    .InsertEffect = mfpEffectNoop,
    .RemoveEffect = mfpRemoveEffect,
    .RemoveAllEffects = mfpRemoveAllEffects,
    .Shutdown = mfpShutdown,
};

const MAX_MFP_PLAYERS = 16;
var g_mfp_players: [MAX_MFP_PLAYERS]MfpPlayerObj = @splat(.{
    .lpVtbl = &g_mfp_vtbl,
    .in_use = std.atomic.Value(u32).init(0),
    .ref_count = std.atomic.Value(u32).init(0),
    .state = MFP_MEDIAPLAYER_STATE_EMPTY,
    .volume = 1.0,
    .balance = 0.0,
    .rate = 1.0,
    .mute = 0,
    .aspect_mode = 4, // PreservePicture
    .border_color = 0,
    .hwnd = 0,
});

pub fn mfpCreateMediaPlayerImpl(
    url: ?[*:0]const u16,
    start_playback: i32,
    _: u32,
    _: ?*anyopaque,
    hwnd: usize,
    out_player: ?*?*anyopaque,
) i32 {
    const out = out_player orelse return E_POINTER;
    out.* = null;
    for (&g_mfp_players) |*slot| {
        if (slot.in_use.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) {
            slot.lpVtbl = &g_mfp_vtbl;
            slot.ref_count.store(1, .release);
            slot.state = if (url != null) (if (start_playback != 0) MFP_MEDIAPLAYER_STATE_PLAYING else MFP_MEDIAPLAYER_STATE_STOPPED) else MFP_MEDIAPLAYER_STATE_EMPTY;
            slot.volume = 1.0;
            slot.balance = 0.0;
            slot.rate = 1.0;
            slot.mute = 0;
            slot.aspect_mode = 4;
            slot.border_color = 0;
            slot.hwnd = hwnd;
            out.* = slot;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

// Generic From-Scratch MFT / DMO COM Object (shared by resampledmo, wmadmod, wmvdecod,
// msvdsp, msvproc, mfh264enc, mfasfsrcsnk, mfmp4srcsnk)
pub const IID_IMFTransform = Guid{
    .data1 = 0xBF94C121,
    .data2 = 0x5B05,
    .data3 = 0x4E6F,
    .data4 = .{ 0x80, 0x00, 0xBA, 0x59, 0x89, 0x61, 0x41, 0x4D },
};
pub const IID_IMediaObject = Guid{
    .data1 = 0xD8AD0F58,
    .data2 = 0x5494,
    .data3 = 0x4102,
    .data4 = .{ 0x97, 0xC5, 0xEC, 0x79, 0x8E, 0x59, 0xBC, 0xF4 },
};
pub const IID_IMFByteStreamHandler = Guid{
    .data1 = 0xBB420AA4,
    .data2 = 0x765B,
    .data3 = 0x49FD,
    .data4 = .{ 0x91, 0xCF, 0x89, 0x51, 0x89, 0x09, 0x20, 0x9A },
};

pub const CLSID_CResamplerMediaObject = Guid{
    .data1 = 0xF447B69E,
    .data2 = 0x1884,
    .data3 = 0x4A7E,
    .data4 = .{ 0x80, 0x55, 0x34, 0x6F, 0x74, 0xD6, 0xED, 0xB3 },
};
pub const CLSID_CWMAudioDecoder = Guid{
    .data1 = 0x2EEB4ADF,
    .data2 = 0x4578,
    .data3 = 0x4D10,
    .data4 = .{ 0xBC, 0xA7, 0xBB, 0x95, 0x5F, 0x56, 0x32, 0x0A },
};
pub const CLSID_CWMVDecMediaObject = Guid{
    .data1 = 0x82D353DF,
    .data2 = 0x90BD,
    .data3 = 0x4382,
    .data4 = .{ 0x8B, 0xC2, 0x3F, 0x61, 0x92, 0xB7, 0x6E, 0x34 },
};
pub const CLSID_CMSH264EncoderMFT = Guid{
    .data1 = 0x6CA50344,
    .data2 = 0x051A,
    .data3 = 0x4DED,
    .data4 = .{ 0x97, 0x79, 0xA4, 0x33, 0x05, 0x16, 0x5E, 0x35 },
};
pub const CLSID_VideoProcessorMFT = Guid{
    .data1 = 0x88753B26,
    .data2 = 0x5B24,
    .data3 = 0x49BD,
    .data4 = .{ 0xB2, 0xE7, 0x0C, 0x44, 0x5C, 0x78, 0xC9, 0x82 },
};
pub const CLSID_CColorControlDMO = Guid{
    .data1 = 0x798059F0,
    .data2 = 0x89CA,
    .data3 = 0x4160,
    .data4 = .{ 0xB3, 0x25, 0xAE, 0xB4, 0x8E, 0xFE, 0x4F, 0x9A },
};
pub const CLSID_CResizerDMO = Guid{
    .data1 = 0x1EA1EA14,
    .data2 = 0x48F4,
    .data3 = 0x4054,
    .data4 = .{ 0xAD, 0x1A, 0xE8, 0xAE, 0xE1, 0x0A, 0xC8, 0x05 },
};
pub const CLSID_MFAsfByteStreamHandler = Guid{
    .data1 = 0x41457294,
    .data2 = 0x644C,
    .data3 = 0x4298,
    .data4 = .{ 0xA2, 0x8A, 0xBD, 0x69, 0xF2, 0xC0, 0xCF, 0x3B },
};
pub const CLSID_MFMPEG4ByteStreamHandler = Guid{
    .data1 = 0x271C3902,
    .data2 = 0x6095,
    .data3 = 0x4C45,
    .data4 = .{ 0xA2, 0x2F, 0x20, 0x09, 0x18, 0x16, 0xEE, 0x9E },
};

pub const IMFTransformVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetStreamLimits: *const fn (*anyopaque, ?*u32, ?*u32, ?*u32, ?*u32) callconv(win_cc) i32,
    GetStreamCount: *const fn (*anyopaque, ?*u32, ?*u32) callconv(win_cc) i32,
    GetStreamIDs: *const fn (*anyopaque, u32, ?[*]u32, u32, ?[*]u32) callconv(win_cc) i32,
    GetInputStreamInfo: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    GetOutputStreamInfo: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    GetAttributes: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetInputStreamAttributes: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win_cc) i32,
    GetOutputStreamAttributes: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win_cc) i32,
    DeleteInputStream: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    AddInputStreams: *const fn (*anyopaque, u32, ?[*]u32) callconv(win_cc) i32,
    GetInputAvailableType: *const fn (*anyopaque, u32, u32, ?*?*anyopaque) callconv(win_cc) i32,
    GetOutputAvailableType: *const fn (*anyopaque, u32, u32, ?*?*anyopaque) callconv(win_cc) i32,
    SetInputType: *const fn (*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    SetOutputType: *const fn (*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    GetInputCurrentType: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win_cc) i32,
    GetOutputCurrentType: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win_cc) i32,
    GetInputStatus: *const fn (*anyopaque, u32, ?*u32) callconv(win_cc) i32,
    GetOutputStatus: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    SetOutputBounds: *const fn (*anyopaque, i64, i64) callconv(win_cc) i32,
    ProcessEvent: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    ProcessMessage: *const fn (*anyopaque, u32, usize) callconv(win_cc) i32,
    ProcessInput: *const fn (*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    ProcessOutput: *const fn (*anyopaque, u32, u32, ?*anyopaque, ?*u32) callconv(win_cc) i32,
};

fn mftQi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IMFTransform) or id.eql(IID_IMediaObject) or id.eql(IID_IMFByteStreamHandler)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn mftGetStreamLimits(_: *anyopaque, in_min: ?*u32, in_max: ?*u32, out_min: ?*u32, out_max: ?*u32) callconv(win_cc) i32 {
    if (in_min) |p| p.* = 1;
    if (in_max) |p| p.* = 1;
    if (out_min) |p| p.* = 1;
    if (out_max) |p| p.* = 1;
    return S_OK;
}
fn mftGetStreamCount(_: *anyopaque, in_cnt: ?*u32, out_cnt: ?*u32) callconv(win_cc) i32 {
    if (in_cnt) |p| p.* = 1;
    if (out_cnt) |p| p.* = 1;
    return S_OK;
}
fn mftGetStreamIDs(_: *anyopaque, _: u32, _: ?[*]u32, _: u32, _: ?[*]u32) callconv(win_cc) i32 {
    return E_NOTIMPL;
}
fn mftGetStreamInfo(_: *anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mftGetAttr(_: *anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out) |p| p.* = null;
    return E_NOTIMPL;
}
fn mftGetStreamAttr(_: *anyopaque, _: u32, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out) |p| p.* = null;
    return E_NOTIMPL;
}
fn mftDeleteInput(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return E_NOTIMPL;
}
fn mftAddInputs(_: *anyopaque, _: u32, _: ?[*]u32) callconv(win_cc) i32 {
    return E_NOTIMPL;
}
fn mftGetAvailType(_: *anyopaque, _: u32, _: u32, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out) |p| p.* = null;
    return MF_E_NO_MORE_TYPES;
}
fn mftSetType(_: *anyopaque, _: u32, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn mftGetCurType(_: *anyopaque, _: u32, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out) |p| p.* = null;
    return MF_E_TRANSFORM_NEED_MORE_INPUT;
}
fn mftGetInputStatus(_: *anyopaque, _: u32, flags: ?*u32) callconv(win_cc) i32 {
    if (flags) |p| p.* = 1; // MFT_INPUT_STATUS_ACCEPT_DATA
    return S_OK;
}
fn mftGetOutputStatus(_: *anyopaque, flags: ?*u32) callconv(win_cc) i32 {
    if (flags) |p| p.* = 0;
    return S_OK;
}
fn mftSetBounds(_: *anyopaque, _: i64, _: i64) callconv(win_cc) i32 {
    return S_OK;
}
fn mftProcessEvent(_: *anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mftProcessMessage(_: *anyopaque, _: u32, _: usize) callconv(win_cc) i32 {
    return S_OK;
}
fn mftProcessInput(_: *anyopaque, _: u32, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn mftProcessOutput(_: *anyopaque, _: u32, _: u32, _: ?*anyopaque, status: ?*u32) callconv(win_cc) i32 {
    if (status) |p| p.* = 0;
    return MF_E_TRANSFORM_NEED_MORE_INPUT;
}

const g_generic_mft_vtbl = IMFTransformVtbl{
    .QueryInterface = mftQi,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .GetStreamLimits = mftGetStreamLimits,
    .GetStreamCount = mftGetStreamCount,
    .GetStreamIDs = mftGetStreamIDs,
    .GetInputStreamInfo = mftGetStreamInfo,
    .GetOutputStreamInfo = mftGetStreamInfo,
    .GetAttributes = mftGetAttr,
    .GetInputStreamAttributes = mftGetStreamAttr,
    .GetOutputStreamAttributes = mftGetStreamAttr,
    .DeleteInputStream = mftDeleteInput,
    .AddInputStreams = mftAddInputs,
    .GetInputAvailableType = mftGetAvailType,
    .GetOutputAvailableType = mftGetAvailType,
    .SetInputType = mftSetType,
    .SetOutputType = mftSetType,
    .GetInputCurrentType = mftGetCurType,
    .GetOutputCurrentType = mftGetCurType,
    .GetInputStatus = mftGetInputStatus,
    .GetOutputStatus = mftGetOutputStatus,
    .SetOutputBounds = mftSetBounds,
    .ProcessEvent = mftProcessEvent,
    .ProcessMessage = mftProcessMessage,
    .ProcessInput = mftProcessInput,
    .ProcessOutput = mftProcessOutput,
};

pub var g_generic_mft = com_base.ComObject{ .lpVtbl = &g_generic_mft_vtbl };

fn createGenericMft(riid: ?*const Guid, ppv: *?*anyopaque) i32 {
    return mftQi(&g_generic_mft, riid, ppv);
}

pub const GenericMftFactory = makeClassFactory(createGenericMft);

// ============================================================================
// 9. From-Scratch Vodka DMO Demuxer (vodkadmo.dll) & VFW Codecs (ir50_32, iyuv_32)
// ============================================================================

const DemuxerSlot = struct {
    in_use: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    stream_count: u32 = 1,
    duration_hns: i64 = 0,
    position_hns: i64 = 0,
    mime: [32]u8 = @splat(0),
};

const MAX_DEMUXERS = 16;
const DEMUXER_HANDLE_BASE: u32 = 0xD000;
var g_demuxers: [MAX_DEMUXERS]DemuxerSlot = @splat(.{});

pub fn vodkaDmoCheckMime(mime: ?[*:0]const u8) i32 {
    const p = mime orelse return E_INVALIDARG;
    const s = std.mem.span(p);
    const supported = [_][]const u8{
        "audio/wav",
        "audio/x-wav",
        "audio/mpeg",
        "audio/ogg",
        "audio/flac",
        "video/mp4",
        "video/webm",
        "video/x-msvideo",
        "video/x-ms-asf",
        "video/x-matroska",
    };
    for (supported) |sup| {
        if (utf16.eqlAsciiIgnoreCase(s, sup)) return S_OK;
    }
    return S_FALSE;
}

pub fn vodkaDmoCreateDemuxer(
    out_handle: ?*i64,
    out_stream_count: ?*u32,
    out_duration: ?*i64,
) i32 {
    const h = out_handle orelse return E_POINTER;
    for (&g_demuxers, 0..) |*slot, i| {
        if (slot.in_use.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) {
            slot.stream_count = 1;
            slot.duration_hns = 0;
            slot.position_hns = 0;
            copyCString(&slot.mime, "video/mp4");
            h.* = @intCast(DEMUXER_HANDLE_BASE + @as(u32, @intCast(i)));
            if (out_stream_count) |sc| sc.* = slot.stream_count;
            if (out_duration) |dur| dur.* = slot.duration_hns;
            return S_OK;
        }
    }
    h.* = 0;
    return E_OUTOFMEMORY;
}

fn findDemuxer(handle: i64) ?*DemuxerSlot {
    if (handle < DEMUXER_HANDLE_BASE or handle >= DEMUXER_HANDLE_BASE + MAX_DEMUXERS) return null;
    const idx: usize = @intCast(handle - DEMUXER_HANDLE_BASE);
    if (g_demuxers[idx].in_use.load(.acquire) == 0) return null;
    return &g_demuxers[idx];
}

pub fn vodkaDmoDestroyDemuxer(handle_ptr: ?*i64) i32 {
    const hp = handle_ptr orelse return E_INVALIDARG;
    const slot = findDemuxer(hp.*) orelse return E_HANDLE;
    slot.in_use.store(0, .release);
    hp.* = 0;
    return S_OK;
}

pub fn vodkaDmoSeekDemuxer(handle: i64, pos_hns: i64) i32 {
    const slot = findDemuxer(handle) orelse return E_HANDLE;
    if (pos_hns < 0) return E_INVALIDARG;
    slot.position_hns = pos_hns;
    return S_OK;
}

pub fn vodkaDmoStreamLang(handle: i64, stream_idx: u32, buf: ?[*]u8, len: u32) i32 {
    const slot = findDemuxer(handle) orelse return E_HANDLE;
    if (stream_idx >= slot.stream_count) return E_INVALIDARG;
    if (buf != null and len > 0) copyCString(buf.?[0..len], "eng");
    return S_OK;
}

pub fn vodkaDmoStreamName(handle: i64, stream_idx: u32, buf: ?[*]u8, len: u32) i32 {
    const slot = findDemuxer(handle) orelse return E_HANDLE;
    if (stream_idx >= slot.stream_count) return E_INVALIDARG;
    if (buf != null and len > 0) copyCString(buf.?[0..len], "Vodka Stream 0");
    return S_OK;
}

// VFW Codec DriverProc helper (shared by ir50_32.dll & iyuv_32.dll)
pub const DRV_LOAD: u32 = 0x0001;
pub const DRV_ENABLE: u32 = 0x0002;
pub const DRV_OPEN: u32 = 0x0003;
pub const DRV_CLOSE: u32 = 0x0004;
pub const DRV_DISABLE: u32 = 0x0005;
pub const DRV_FREE: u32 = 0x0006;
pub const DRV_CONFIGURE: u32 = 0x0007;
pub const DRV_QUERYCONFIGURE: u32 = 0x0008;
pub const ICM_GETINFO: u32 = 0x5000 + 40;
pub const ICM_COMPRESS_QUERY: u32 = 0x4000 + 6;
pub const ICM_COMPRESS_BEGIN: u32 = 0x4000 + 7;
pub const ICM_COMPRESS: u32 = 0x4000 + 8;
pub const ICM_COMPRESS_END: u32 = 0x4000 + 9;
pub const ICM_DECOMPRESS_QUERY: u32 = 0x4000 + 12;
pub const ICM_DECOMPRESS_BEGIN: u32 = 0x4000 + 13;
pub const ICM_DECOMPRESS: u32 = 0x4000 + 14;
pub const ICM_DECOMPRESS_END: u32 = 0x4000 + 15;

pub const ICInfo = extern struct {
    dwSize: u32 = @sizeOf(ICInfo),
    fccType: u32 = 0,
    fccHandler: u32 = 0,
    dwFlags: u32 = 0,
    dwVersion: u32 = 0x00010000,
    dwVersionICM: u32 = 0x00000104,
    szName: [16]u16 = @splat(0),
    szDescription: [128]u16 = @splat(0),
    szDriver: [128]u16 = @splat(0),
};

pub fn fourcc(a: u8, b: u8, c: u8, d: u8) u32 {
    return @as(u32, a) | (@as(u32, b) << 8) | (@as(u32, c) << 16) | (@as(u32, d) << 24);
}

pub fn vfwDriverProcImpl(
    comptime handler_fcc: u32,
    comptime short_name: []const u8,
    comptime desc: []const u8,
    msg: u32,
    lparam1: isize,
    lparam2: isize,
) isize {
    return switch (msg) {
        DRV_LOAD, DRV_ENABLE, DRV_DISABLE, DRV_FREE, DRV_CLOSE => 1,
        DRV_OPEN => 0x0001_0001,
        DRV_QUERYCONFIGURE => 0,
        DRV_CONFIGURE => 0,
        ICM_GETINFO => blk: {
            if (lparam1 == 0 or lparam2 < @sizeOf(ICInfo)) break :blk @as(isize, @sizeOf(ICInfo));
            const info: *ICInfo = @ptrFromInt(@as(usize, @bitCast(lparam1)));
            info.* = .{
                .dwSize = @sizeOf(ICInfo),
                .fccType = fourcc('v', 'i', 'd', 'c'),
                .fccHandler = handler_fcc,
                .dwFlags = 0,
                .dwVersion = 0x00010000,
                .dwVersionICM = 0x00000104,
            };
            _ = utf16.asciiToUtf16Buf(short_name, &info.szName);
            _ = utf16.asciiToUtf16Buf(desc, &info.szDescription);
            break :blk @as(isize, @sizeOf(ICInfo));
        },
        ICM_DECOMPRESS_QUERY, ICM_DECOMPRESS_BEGIN, ICM_DECOMPRESS, ICM_DECOMPRESS_END => 0, // ICERR_OK
        ICM_COMPRESS_QUERY, ICM_COMPRESS_BEGIN, ICM_COMPRESS, ICM_COMPRESS_END => 0,
        else => 0,
    };
}

// ============================================================================
// 10. From-Scratch Speech / TTS Engine (sapi.dll, msttsengine.dll, protontts.dll)
// ============================================================================

pub const CLSID_SpVoice = Guid{
    .data1 = 0x96749377,
    .data2 = 0x3391,
    .data3 = 0x11D2,
    .data4 = .{ 0x9E, 0xE3, 0x00, 0xC0, 0x4F, 0x79, 0x73, 0x96 },
};
pub const IID_ISpVoice = Guid{
    .data1 = 0x6C44DF74,
    .data2 = 0x72B9,
    .data3 = 0x4992,
    .data4 = .{ 0xA1, 0xEC, 0xEF, 0x99, 0x6E, 0x04, 0x22, 0xD4 },
};
pub const CLSID_SpObjectTokenCategory = Guid{
    .data1 = 0xA910187F,
    .data2 = 0x0C7A,
    .data3 = 0x45AC,
    .data4 = .{ 0x92, 0xCC, 0x59, 0xED, 0xAF, 0xB7, 0x7B, 0x53 },
};
pub const CLSID_SpObjectToken = Guid{
    .data1 = 0xEF411752,
    .data2 = 0x3736,
    .data3 = 0x4CB4,
    .data4 = .{ 0x9C, 0x8C, 0x8E, 0xF4, 0xCC, 0xB5, 0x8E, 0xFE },
};
pub const CLSID_SpTTSEngine = Guid{
    .data1 = 0xA74D7C8E,
    .data2 = 0x4CC5,
    .data3 = 0x4F2F,
    .data4 = .{ 0xA6, 0xEB, 0x80, 0x4D, 0xEE, 0x18, 0x50, 0x0E },
};
pub const IID_ISpTTSEngine = Guid{
    .data1 = 0xA74D7C8E,
    .data2 = 0x4CC5,
    .data3 = 0x4F2F,
    .data4 = .{ 0xA6, 0xEB, 0x80, 0x4D, 0xEE, 0x18, 0x50, 0x0E },
};
pub const CLSID_ProtonTTSEngine = Guid{
    .data1 = 0x7A49A836,
    .data2 = 0x5623,
    .data3 = 0x4F39,
    .data4 = .{ 0x92, 0x0F, 0x2E, 0xB3, 0x8F, 0xA6, 0x55, 0x01 },
};

pub const ISpVoiceVtbl = extern struct {
    // IUnknown
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ISpNotifySource (6)
    SetNotifySink: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetNotifyWindowMessage: *const fn (*anyopaque, usize, u32, usize, isize) callconv(win_cc) i32,
    SetNotifyCallbackFunction: *const fn (*anyopaque, ?*anyopaque, usize, isize) callconv(win_cc) i32,
    SetNotifyCallbackInterface: *const fn (*anyopaque, ?*anyopaque, usize, isize) callconv(win_cc) i32,
    SetNotifyWin32Event: *const fn (*anyopaque) callconv(win_cc) i32,
    WaitForNotifyEvent: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetNotifyEventHandle: *const fn (*anyopaque) callconv(win_cc) usize,
    // ISpEventSource (3)
    SetInterest: *const fn (*anyopaque, u64, u64) callconv(win_cc) i32,
    GetEvents: *const fn (*anyopaque, u32, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    GetInfo: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    // ISpVoice
    SetOutput: *const fn (*anyopaque, ?*anyopaque, i32) callconv(win_cc) i32,
    GetOutputObjectToken: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    GetOutputStream: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    Pause: *const fn (*anyopaque) callconv(win_cc) i32,
    Resume: *const fn (*anyopaque) callconv(win_cc) i32,
    SetVoice: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetVoice: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    Speak: *const fn (*anyopaque, ?[*:0]const u16, u32, ?*u32) callconv(win_cc) i32,
    SpeakStream: *const fn (*anyopaque, ?*anyopaque, u32, ?*u32) callconv(win_cc) i32,
    GetStatus: *const fn (*anyopaque, ?*anyopaque, ?*?[*:0]u16) callconv(win_cc) i32,
    Skip: *const fn (*anyopaque, ?[*:0]const u16, i32, ?*i32) callconv(win_cc) i32,
    SetPriority: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    GetPriority: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    SetAlertBoundary: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    GetAlertBoundary: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    SetRate: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    GetRate: *const fn (*anyopaque, ?*i32) callconv(win_cc) i32,
    SetVolume: *const fn (*anyopaque, u16) callconv(win_cc) i32,
    GetVolume: *const fn (*anyopaque, ?*u16) callconv(win_cc) i32,
    WaitUntilDone: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    SetSyncSpeakTimeout: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetSyncSpeakTimeout: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    SpeakCompleteEvent: *const fn (*anyopaque) callconv(win_cc) usize,
    IsUISupported: *const fn (*anyopaque, ?[*:0]const u16, ?*anyopaque, u32, ?*i32) callconv(win_cc) i32,
    DisplayUI: *const fn (*anyopaque, usize, ?[*:0]const u16, ?[*:0]const u16, ?*anyopaque, u32) callconv(win_cc) i32,
};

pub const SpVoiceObj = extern struct {
    lpVtbl: *const ISpVoiceVtbl,
    in_use: std.atomic.Value(u32),
    ref_count: std.atomic.Value(u32),
    volume: u16,
    rate: i32,
    priority: i32,
    alert_boundary: i32,
    timeout_ms: u32,
    paused: u32,
    stream_num: u32,
};

fn spVoiceQi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_ISpVoice) or id.eql(IID_IDispatch)) {
        _ = spVoiceAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn spVoiceAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const v: *SpVoiceObj = @ptrCast(@alignCast(self));
    return v.ref_count.fetchAdd(1, .acq_rel) + 1;
}
fn spVoiceRelease(self: *anyopaque) callconv(win_cc) u32 {
    const v: *SpVoiceObj = @ptrCast(@alignCast(self));
    const prev = v.ref_count.fetchSub(1, .acq_rel);
    if (prev <= 1) {
        v.in_use.store(0, .release);
        return 0;
    }
    return prev - 1;
}
fn spOk1(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn spOkPtr(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn spOkU32(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn spOkWinMsg(_: *anyopaque, _: usize, _: u32, _: usize, _: isize) callconv(win_cc) i32 {
    return S_OK;
}
fn spOkCb(_: *anyopaque, _: ?*anyopaque, _: usize, _: isize) callconv(win_cc) i32 {
    return S_OK;
}
fn spNullHandle(_: *anyopaque) callconv(win_cc) usize {
    return 0;
}
fn spSetInterest(_: *anyopaque, _: u64, _: u64) callconv(win_cc) i32 {
    return S_OK;
}
fn spGetEvents(_: *anyopaque, _: u32, _: ?*anyopaque, fetched: ?*u32) callconv(win_cc) i32 {
    if (fetched) |f| f.* = 0;
    return S_FALSE;
}
fn spSetOutput(_: *anyopaque, _: ?*anyopaque, _: i32) callconv(win_cc) i32 {
    return S_OK;
}
fn spGetNullObj(_: *anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out) |p| p.* = null;
    return S_FALSE;
}
fn spPause(self: *anyopaque) callconv(win_cc) i32 {
    const v: *SpVoiceObj = @ptrCast(@alignCast(self));
    v.paused = 1;
    return S_OK;
}
fn spResume(self: *anyopaque) callconv(win_cc) i32 {
    const v: *SpVoiceObj = @ptrCast(@alignCast(self));
    v.paused = 0;
    return S_OK;
}
fn spSpeak(self: *anyopaque, _: ?[*:0]const u16, _: u32, out_stream: ?*u32) callconv(win_cc) i32 {
    const v: *SpVoiceObj = @ptrCast(@alignCast(self));
    v.stream_num += 1;
    if (out_stream) |s| s.* = v.stream_num;
    return S_OK;
}
fn spSpeakStream(self: *anyopaque, _: ?*anyopaque, _: u32, out_stream: ?*u32) callconv(win_cc) i32 {
    const v: *SpVoiceObj = @ptrCast(@alignCast(self));
    v.stream_num += 1;
    if (out_stream) |s| s.* = v.stream_num;
    return S_OK;
}
fn spGetStatus(_: *anyopaque, _: ?*anyopaque, out_bmk: ?*?[*:0]u16) callconv(win_cc) i32 {
    if (out_bmk) |p| p.* = null;
    return S_OK;
}
fn spSkip(_: *anyopaque, _: ?[*:0]const u16, _: i32, out_skipped: ?*i32) callconv(win_cc) i32 {
    if (out_skipped) |p| p.* = 0;
    return S_OK;
}
fn spSetPriority(self: *anyopaque, prio: i32) callconv(win_cc) i32 {
    const v: *SpVoiceObj = @ptrCast(@alignCast(self));
    v.priority = prio;
    return S_OK;
}
fn spGetPriority(self: *anyopaque, out: ?*i32) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    const v: *const SpVoiceObj = @ptrCast(@alignCast(self));
    p.* = v.priority;
    return S_OK;
}
fn spSetAlert(self: *anyopaque, b: i32) callconv(win_cc) i32 {
    const v: *SpVoiceObj = @ptrCast(@alignCast(self));
    v.alert_boundary = b;
    return S_OK;
}
fn spGetAlert(self: *anyopaque, out: ?*i32) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    const v: *const SpVoiceObj = @ptrCast(@alignCast(self));
    p.* = v.alert_boundary;
    return S_OK;
}
fn spSetRate(self: *anyopaque, r: i32) callconv(win_cc) i32 {
    const v: *SpVoiceObj = @ptrCast(@alignCast(self));
    v.rate = std.math.clamp(r, -10, 10);
    return S_OK;
}
fn spGetRate(self: *anyopaque, out: ?*i32) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    const v: *const SpVoiceObj = @ptrCast(@alignCast(self));
    p.* = v.rate;
    return S_OK;
}
fn spSetVolume(self: *anyopaque, vol: u16) callconv(win_cc) i32 {
    if (vol > 100) return E_INVALIDARG;
    const v: *SpVoiceObj = @ptrCast(@alignCast(self));
    v.volume = vol;
    return S_OK;
}
fn spGetVolume(self: *anyopaque, out: ?*u16) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    const v: *const SpVoiceObj = @ptrCast(@alignCast(self));
    p.* = v.volume;
    return S_OK;
}
fn spSetTimeout(self: *anyopaque, ms: u32) callconv(win_cc) i32 {
    const v: *SpVoiceObj = @ptrCast(@alignCast(self));
    v.timeout_ms = ms;
    return S_OK;
}
fn spGetTimeout(self: *anyopaque, out: ?*u32) callconv(win_cc) i32 {
    const p = out orelse return E_POINTER;
    const v: *const SpVoiceObj = @ptrCast(@alignCast(self));
    p.* = v.timeout_ms;
    return S_OK;
}
fn spIsUiSupported(_: *anyopaque, _: ?[*:0]const u16, _: ?*anyopaque, _: u32, out: ?*i32) callconv(win_cc) i32 {
    if (out) |p| p.* = 0;
    return S_OK;
}
fn spDisplayUi(_: *anyopaque, _: usize, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return E_NOTIMPL;
}

const g_spvoice_vtbl = ISpVoiceVtbl{
    .QueryInterface = spVoiceQi,
    .AddRef = spVoiceAddRef,
    .Release = spVoiceRelease,
    .SetNotifySink = spOkPtr,
    .SetNotifyWindowMessage = spOkWinMsg,
    .SetNotifyCallbackFunction = spOkCb,
    .SetNotifyCallbackInterface = spOkCb,
    .SetNotifyWin32Event = spOk1,
    .WaitForNotifyEvent = spOkU32,
    .GetNotifyEventHandle = spNullHandle,
    .SetInterest = spSetInterest,
    .GetEvents = spGetEvents,
    .GetInfo = spOkPtr,
    .SetOutput = spSetOutput,
    .GetOutputObjectToken = spGetNullObj,
    .GetOutputStream = spGetNullObj,
    .Pause = spPause,
    .Resume = spResume,
    .SetVoice = spOkPtr,
    .GetVoice = spGetNullObj,
    .Speak = spSpeak,
    .SpeakStream = spSpeakStream,
    .GetStatus = spGetStatus,
    .Skip = spSkip,
    .SetPriority = spSetPriority,
    .GetPriority = spGetPriority,
    .SetAlertBoundary = spSetAlert,
    .GetAlertBoundary = spGetAlert,
    .SetRate = spSetRate,
    .GetRate = spGetRate,
    .SetVolume = spSetVolume,
    .GetVolume = spGetVolume,
    .WaitUntilDone = spOkU32,
    .SetSyncSpeakTimeout = spSetTimeout,
    .GetSyncSpeakTimeout = spGetTimeout,
    .SpeakCompleteEvent = spNullHandle,
    .IsUISupported = spIsUiSupported,
    .DisplayUI = spDisplayUi,
};

const MAX_SP_VOICES = 8;
var g_sp_voices: [MAX_SP_VOICES]SpVoiceObj = @splat(.{
    .lpVtbl = &g_spvoice_vtbl,
    .in_use = std.atomic.Value(u32).init(0),
    .ref_count = std.atomic.Value(u32).init(0),
    .volume = 100,
    .rate = 0,
    .priority = 0,
    .alert_boundary = 0,
    .timeout_ms = 10000,
    .paused = 0,
    .stream_num = 0,
});

pub fn createSpVoice(riid: ?*const Guid, ppv: *?*anyopaque) i32 {
    for (&g_sp_voices) |*slot| {
        if (slot.in_use.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) {
            slot.lpVtbl = &g_spvoice_vtbl;
            slot.ref_count.store(1, .release);
            slot.volume = 100;
            slot.rate = 0;
            slot.priority = 0;
            slot.paused = 0;
            slot.stream_num = 0;
            const hr = spVoiceQi(slot, riid, ppv);
            _ = spVoiceRelease(slot);
            return hr;
        }
    }
    return E_OUTOFMEMORY;
}

pub const SpVoiceFactory = makeClassFactory(createSpVoice);

// ISpTTSEngine (msttsengine.dll & protontts.dll)
pub const ISpTTSEngineVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Speak: *const fn (*anyopaque, u32, ?*const Guid, ?*const anyopaque, ?*const anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetOutputFormat: *const fn (*anyopaque, ?*const Guid, ?*const anyopaque, ?*Guid, ?*?*anyopaque) callconv(win_cc) i32,
};

fn ttsEngineQi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_ISpTTSEngine)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn ttsEngineSpeak(_: *anyopaque, _: u32, _: ?*const Guid, _: ?*const anyopaque, _: ?*const anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn ttsEngineGetFmt(_: *anyopaque, target_fmt: ?*const Guid, _: ?*const anyopaque, out_fmt: ?*Guid, out_wf: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out_fmt != null and target_fmt != null) out_fmt.?.* = target_fmt.?.*;
    if (out_wf) |p| p.* = null;
    return S_OK;
}

const g_tts_engine_vtbl = ISpTTSEngineVtbl{
    .QueryInterface = ttsEngineQi,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .Speak = ttsEngineSpeak,
    .GetOutputFormat = ttsEngineGetFmt,
};

pub var g_tts_engine = com_base.ComObject{ .lpVtbl = &g_tts_engine_vtbl };

fn createTtsEngine(riid: ?*const Guid, ppv: *?*anyopaque) i32 {
    return ttsEngineQi(&g_tts_engine, riid, ppv);
}

pub const TtsEngineFactory = makeClassFactory(createTtsEngine);

// ============================================================================
// 11. From-Scratch Magnification API Engine — magnification.dll
// ============================================================================

pub const MagTransform = extern struct {
    v: [3][3]f32 = .{
        .{ 1.0, 0.0, 0.0 },
        .{ 0.0, 1.0, 0.0 },
        .{ 0.0, 0.0, 1.0 },
    },
};

pub const MagColorEffect = extern struct {
    transform: [5][5]f32 = .{
        .{ 1.0, 0.0, 0.0, 0.0, 0.0 },
        .{ 0.0, 1.0, 0.0, 0.0, 0.0 },
        .{ 0.0, 0.0, 1.0, 0.0, 0.0 },
        .{ 0.0, 0.0, 0.0, 1.0, 0.0 },
        .{ 0.0, 0.0, 0.0, 0.0, 1.0 },
    },
};

pub const MagRect = extern struct {
    left: i32 = 0,
    top: i32 = 0,
    right: i32 = 1920,
    bottom: i32 = 1080,
};

const MagWindowSlot = struct {
    in_use: bool = false,
    hwnd: usize = 0,
    transform: MagTransform = .{},
    color_effect: MagColorEffect = .{},
    source_rect: MagRect = .{},
    filter_mode: u32 = 0,
    filter_count: u32 = 0,
    filter_hwnds: [16]usize = @splat(0),
    scaling_cb: ?*anyopaque = null,
    lens_smoothing: i32 = 0,
};

const MAX_MAG_WINDOWS = 16;
var g_mag_init_count = std.atomic.Value(u32).init(0);
var g_mag_windows: [MAX_MAG_WINDOWS]MagWindowSlot = @splat(.{});
var g_mag_fs_level: f32 = 1.0;
var g_mag_fs_x: i32 = 0;
var g_mag_fs_y: i32 = 0;
var g_mag_fs_effect: MagColorEffect = .{};
var g_mag_fs_smoothing: i32 = 0;
var g_mag_show_cursor: i32 = 1;
var g_mag_input_enabled: i32 = 0;
var g_mag_input_src: MagRect = .{};
var g_mag_input_dst: MagRect = .{};

pub fn magInitializeImpl() DllBool {
    _ = g_mag_init_count.fetchAdd(1, .acq_rel);
    return dllTrue();
}

pub fn magUninitializeImpl() DllBool {
    const prev = g_mag_init_count.load(.acquire);
    if (prev == 0) return dllFalse();
    if (g_mag_init_count.fetchSub(1, .acq_rel) <= 1) {
        for (&g_mag_windows) |*w| w.* = .{};
        g_mag_fs_level = 1.0;
        g_mag_fs_x = 0;
        g_mag_fs_y = 0;
        g_mag_fs_effect = .{};
    }
    return dllTrue();
}

fn magFindOrCreateWindow(hwnd: usize, create: bool) ?*MagWindowSlot {
    if (hwnd == 0) return null;
    for (&g_mag_windows) |*w| {
        if (w.in_use and w.hwnd == hwnd) return w;
    }
    if (!create) return null;
    for (&g_mag_windows) |*w| {
        if (!w.in_use) {
            w.* = .{ .in_use = true, .hwnd = hwnd };
            return w;
        }
    }
    return null;
}

pub fn magSetWindowTransformImpl(hwnd: usize, matrix: ?*const MagTransform) DllBool {
    if (g_mag_init_count.load(.acquire) == 0) return dllFalse();
    const m = matrix orelse return dllFalse();
    const w = magFindOrCreateWindow(hwnd, true) orelse return dllFalse();
    w.transform = m.*;
    return dllTrue();
}

pub fn magGetWindowTransformImpl(hwnd: usize, matrix: ?*MagTransform) DllBool {
    if (g_mag_init_count.load(.acquire) == 0) return dllFalse();
    const m = matrix orelse return dllFalse();
    if (magFindOrCreateWindow(hwnd, false)) |w| {
        m.* = w.transform;
    } else {
        m.* = .{};
    }
    return dllTrue();
}

pub fn magSetColorEffectImpl(hwnd: usize, effect: ?*const MagColorEffect) DllBool {
    if (g_mag_init_count.load(.acquire) == 0) return dllFalse();
    const w = magFindOrCreateWindow(hwnd, true) orelse return dllFalse();
    w.color_effect = if (effect) |e| e.* else .{};
    return dllTrue();
}

pub fn magGetColorEffectImpl(hwnd: usize, effect: ?*MagColorEffect) DllBool {
    if (g_mag_init_count.load(.acquire) == 0) return dllFalse();
    const e = effect orelse return dllFalse();
    if (magFindOrCreateWindow(hwnd, false)) |w| {
        e.* = w.color_effect;
    } else {
        e.* = .{};
    }
    return dllTrue();
}

pub fn magSetWindowSourceImpl(hwnd: usize, rect: MagRect) DllBool {
    if (g_mag_init_count.load(.acquire) == 0) return dllFalse();
    const w = magFindOrCreateWindow(hwnd, true) orelse return dllFalse();
    w.source_rect = rect;
    return dllTrue();
}

pub fn magGetWindowSourceImpl(hwnd: usize, out_rect: ?*MagRect) DllBool {
    if (g_mag_init_count.load(.acquire) == 0) return dllFalse();
    const r = out_rect orelse return dllFalse();
    if (magFindOrCreateWindow(hwnd, false)) |w| {
        r.* = w.source_rect;
    } else {
        r.* = .{};
    }
    return dllTrue();
}

pub fn magSetWindowFilterListImpl(hwnd: usize, mode: u32, count: i32, list: ?[*]const usize) DllBool {
    if (g_mag_init_count.load(.acquire) == 0) return dllFalse();
    if (count < 0) return dllFalse();
    const w = magFindOrCreateWindow(hwnd, true) orelse return dllFalse();
    w.filter_mode = mode;
    const n: usize = @min(@as(usize, @intCast(count)), w.filter_hwnds.len);
    w.filter_count = @intCast(n);
    if (list) |l| {
        for (0..n) |i| w.filter_hwnds[i] = l[i];
    }
    return dllTrue();
}

pub fn magGetWindowFilterListImpl(hwnd: usize, mode: ?*u32, count: i32, list: ?[*]usize) i32 {
    if (g_mag_init_count.load(.acquire) == 0) return -1;
    const w = magFindOrCreateWindow(hwnd, false) orelse {
        if (mode) |m| m.* = 0;
        return 0;
    };
    if (mode) |m| m.* = w.filter_mode;
    if (list != null and count > 0) {
        const n: usize = @min(@as(usize, @intCast(count)), w.filter_count);
        for (0..n) |i| list.?[i] = w.filter_hwnds[i];
    }
    return @intCast(w.filter_count);
}

pub fn magSetFullscreenTransformImpl(level: f32, x_off: i32, y_off: i32) DllBool {
    if (g_mag_init_count.load(.acquire) == 0 or level < 1.0) return dllFalse();
    g_mag_fs_level = level;
    g_mag_fs_x = x_off;
    g_mag_fs_y = y_off;
    return dllTrue();
}

pub fn magGetFullscreenTransformImpl(out_level: ?*f32, out_x: ?*i32, out_y: ?*i32) DllBool {
    if (g_mag_init_count.load(.acquire) == 0) return dllFalse();
    if (out_level) |p| p.* = g_mag_fs_level;
    if (out_x) |p| p.* = g_mag_fs_x;
    if (out_y) |p| p.* = g_mag_fs_y;
    return dllTrue();
}

pub fn magSetFullscreenColorEffectImpl(effect: ?*const MagColorEffect) DllBool {
    if (g_mag_init_count.load(.acquire) == 0) return dllFalse();
    g_mag_fs_effect = if (effect) |e| e.* else .{};
    return dllTrue();
}

pub fn magGetFullscreenColorEffectImpl(effect: ?*MagColorEffect) DllBool {
    if (g_mag_init_count.load(.acquire) == 0) return dllFalse();
    const e = effect orelse return dllFalse();
    e.* = g_mag_fs_effect;
    return dllTrue();
}

pub fn magSetImageScalingCallbackImpl(hwnd: usize, cb: ?*anyopaque) DllBool {
    if (g_mag_init_count.load(.acquire) == 0) return dllFalse();
    const w = magFindOrCreateWindow(hwnd, true) orelse return dllFalse();
    w.scaling_cb = cb;
    return dllTrue();
}

pub fn magGetImageScalingCallbackImpl(hwnd: usize) ?*anyopaque {
    if (g_mag_init_count.load(.acquire) == 0) return null;
    const w = magFindOrCreateWindow(hwnd, false) orelse return null;
    return w.scaling_cb;
}

pub fn magSetInputTransformImpl(enabled: i32, src: ?*const MagRect, dst: ?*const MagRect) DllBool {
    if (g_mag_init_count.load(.acquire) == 0) return dllFalse();
    g_mag_input_enabled = if (enabled != 0) 1 else 0;
    if (src) |s| g_mag_input_src = s.*;
    if (dst) |d| g_mag_input_dst = d.*;
    return dllTrue();
}

pub fn magGetInputTransformImpl(enabled: ?*i32, src: ?*MagRect, dst: ?*MagRect) DllBool {
    if (g_mag_init_count.load(.acquire) == 0) return dllFalse();
    if (enabled) |e| e.* = g_mag_input_enabled;
    if (src) |s| s.* = g_mag_input_src;
    if (dst) |d| d.* = g_mag_input_dst;
    return dllTrue();
}

pub fn magShowSystemCursorImpl(show: i32) DllBool {
    if (g_mag_init_count.load(.acquire) == 0) return dllFalse();
    g_mag_show_cursor = if (show != 0) 1 else 0;
    return dllTrue();
}

pub fn magSetFullscreenSmoothingImpl(enable: i32) DllBool {
    if (g_mag_init_count.load(.acquire) == 0) return dllFalse();
    g_mag_fs_smoothing = if (enable != 0) 1 else 0;
    return dllTrue();
}

pub fn magSetLensSmoothingImpl(hwnd: usize, enable: i32) DllBool {
    if (g_mag_init_count.load(.acquire) == 0) return dllFalse();
    const w = magFindOrCreateWindow(hwnd, true) orelse return dllFalse();
    w.lens_smoothing = if (enable != 0) 1 else 0;
    return dllTrue();
}

// ============================================================================
// 12. From-Scratch FontSub (fontsub.dll) & T2Embed (t2embed.dll)
// ============================================================================

pub const FONTSUB_NO_ERROR: u32 = 0;
pub const FONTSUB_ERR_GENERIC: u32 = 1000;
pub const FONTSUB_ERR_READOUTOFBOUNDS: u32 = 1001;
pub const FONTSUB_ERR_MEM: u32 = 1004;
pub const FONTSUB_ERR_INVALID_ARG: u32 = 1006;

pub const FontSubAllocFn = *const fn (usize) callconv(.c) ?*anyopaque;
pub const FontSubReallocFn = *const fn (?*anyopaque, usize) callconv(.c) ?*anyopaque;
pub const FontSubFreeFn = *const fn (?*anyopaque) callconv(.c) void;

pub fn isValidSfntHeader(data: []const u8) bool {
    if (data.len < 12) return false;
    const tag = std.mem.readInt(u32, data[0..4], .big);
    return tag == 0x00010000 or tag == 0x4F54544F or tag == 0x74746366 or tag == 0x74727565;
}

pub fn createFontPackageImpl(
    src_buf: ?[*]const u8,
    src_len: u32,
    out_buf: ?*?[*]u8,
    out_buf_len: ?*u32,
    out_bytes_written: ?*u32,
    alloc_fn: ?FontSubAllocFn,
) u32 {
    const src = src_buf orelse return FONTSUB_ERR_INVALID_ARG;
    const obuf = out_buf orelse return FONTSUB_ERR_INVALID_ARG;
    const olen = out_buf_len orelse return FONTSUB_ERR_INVALID_ARG;
    const owritten = out_bytes_written orelse return FONTSUB_ERR_INVALID_ARG;
    const alloc = alloc_fn orelse return FONTSUB_ERR_INVALID_ARG;

    if (src_len < 12 or !isValidSfntHeader(src[0..src_len])) return FONTSUB_ERR_READOUTOFBOUNDS;
    const raw = alloc(src_len) orelse return FONTSUB_ERR_MEM;
    const dst: [*]u8 = @ptrCast(raw);
    @memcpy(dst[0..src_len], src[0..src_len]);
    obuf.* = dst;
    olen.* = src_len;
    owritten.* = src_len;
    return FONTSUB_NO_ERROR;
}

pub fn mergeFontPackageImpl(
    pkg1_buf: ?[*]const u8,
    pkg1_len: u32,
    pkg2_buf: ?[*]const u8,
    pkg2_len: u32,
    out_buf: ?*?[*]u8,
    out_buf_len: ?*u32,
    out_bytes_written: ?*u32,
    alloc_fn: ?FontSubAllocFn,
) u32 {
    if (pkg1_buf != null and pkg1_len >= 12) {
        return createFontPackageImpl(pkg1_buf, pkg1_len, out_buf, out_buf_len, out_bytes_written, alloc_fn);
    }
    return createFontPackageImpl(pkg2_buf, pkg2_len, out_buf, out_buf_len, out_bytes_written, alloc_fn);
}

// T2Embed (t2embed.dll)
pub const T2_E_NONE: i32 = 0;
pub const T2_E_API_NOTIMPL: i32 = 0x0001;
pub const T2_E_HDCINVALID: i32 = 0x0006;
pub const T2_E_NOFREEMEMORY: i32 = 0x0007;
pub const T2_E_FONTREFERENCEINVALID: i32 = 0x0008;
pub const T2_E_NOTATRUETYPEFONT: i32 = 0x000A;
pub const T2_E_ERRORACCESSINGFONTDATA: i32 = 0x000C;
pub const T2_E_INVALIDPARAM: i32 = 0x0107;

pub const EMBED_INSTALLABLE: u32 = 0;
pub const EMBED_PREVIEWPRINT: u32 = 1;
pub const EMBED_EDITABLE: u32 = 2;
pub const EMBED_NOEMBEDDING: u32 = 3;

pub const TTLoadInfo = extern struct {
    usStructSize: u16 = @sizeOf(TTLoadInfo),
    usRefStrSize: u16 = 0,
    pusRefStr: ?[*:0]u16 = null,
};

pub const ReadEmbedProc = *const fn (?*anyopaque, ?*anyopaque, u32) callconv(win_cc) u32;
pub const WriteEmbedProc = *const fn (?*anyopaque, ?*const anyopaque, u32) callconv(win_cc) u32;

const EmbeddedFontSlot = struct {
    in_use: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    flags: u32 = 0,
    charset: u32 = 0,
    bytes_read: u32 = 0,
    family_name: [64]u16 = @splat(0),
};

const MAX_EMBEDDED_FONTS = 64;
const T2_HANDLE_BASE: usize = 0x72E0_0000;
var g_embedded_fonts: [MAX_EMBEDDED_FONTS]EmbeddedFontSlot = @splat(.{});
var g_t2_embedding_enabled = std.atomic.Value(u32).init(1);

pub fn ttLoadEmbeddedFontImpl(
    out_handle: ?*usize,
    flags: u32,
    out_priv_status: ?*u32,
    _: u32,
    out_status: ?*u32,
    read_cb: ?ReadEmbedProc,
    read_stream: ?*anyopaque,
    win_family_name: ?[*:0]const u16,
    mac_font_name: ?[*:0]const u8,
    _: ?*const TTLoadInfo,
) i32 {
    const h_out = out_handle orelse return T2_E_INVALIDPARAM;
    h_out.* = 0;
    const cb = read_cb orelse return T2_E_INVALIDPARAM;

    var probe: [64]u8 = @splat(0);
    const nread = cb(read_stream, &probe, probe.len);
    if (nread == 0) return T2_E_ERRORACCESSINGFONTDATA;

    for (&g_embedded_fonts, 0..) |*slot, i| {
        if (slot.in_use.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) {
            slot.flags = flags;
            slot.bytes_read = nread;
            slot.family_name[0] = 0;
            if (win_family_name) |wf| {
                const wlen = @min(utf16.lenW(wf), slot.family_name.len - 1);
                for (0..wlen) |j| slot.family_name[j] = wf[j];
                slot.family_name[wlen] = 0;
            } else if (mac_font_name) |mf| {
                _ = utf16.asciiToUtf16Buf(std.mem.span(mf), &slot.family_name);
            }
            if (out_priv_status) |ps| ps.* = EMBED_INSTALLABLE;
            if (out_status) |st| st.* = 0; // TTLOAD_FONT_SUBSETTED = 0 / full
            h_out.* = T2_HANDLE_BASE + i;
            return T2_E_NONE;
        }
    }
    return T2_E_NOFREEMEMORY;
}

pub fn ttDeleteEmbeddedFontImpl(handle: usize, _: u32, out_status: ?*u32) i32 {
    if (handle < T2_HANDLE_BASE or handle >= T2_HANDLE_BASE + MAX_EMBEDDED_FONTS) {
        return T2_E_FONTREFERENCEINVALID;
    }
    const idx = handle - T2_HANDLE_BASE;
    if (g_embedded_fonts[idx].in_use.swap(0, .acq_rel) == 0) return T2_E_FONTREFERENCEINVALID;
    if (out_status) |st| st.* = 0;
    return T2_E_NONE;
}

pub fn ttGetEmbeddingTypeImpl(hdc: usize, out_status: ?*u32) i32 {
    if (hdc == 0) return T2_E_HDCINVALID;
    const st = out_status orelse return T2_E_INVALIDPARAM;
    st.* = EMBED_INSTALLABLE;
    return T2_E_NONE;
}

pub fn ttIsEmbeddingEnabledImpl(hdc: usize, out_enabled: ?*i32) i32 {
    if (hdc == 0) return T2_E_HDCINVALID;
    const en = out_enabled orelse return T2_E_INVALIDPARAM;
    en.* = @intCast(g_t2_embedding_enabled.load(.acquire));
    return T2_E_NONE;
}

pub fn ttIsEmbeddingEnabledForFacenameImpl(facename: ?[*:0]const u8, out_enabled: ?*i32) i32 {
    if (facename == null) return T2_E_INVALIDPARAM;
    const en = out_enabled orelse return T2_E_INVALIDPARAM;
    en.* = @intCast(g_t2_embedding_enabled.load(.acquire));
    return T2_E_NONE;
}

pub fn ttEnableEmbeddingForFacenameImpl(facename: ?[*:0]const u8, enable: i32) i32 {
    if (facename == null) return T2_E_INVALIDPARAM;
    g_t2_embedding_enabled.store(if (enable != 0) 1 else 0, .release);
    return T2_E_NONE;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "AMD AGS lifecycle and RDNA3 GPU profile" {
    var ctx: ?*AGSContext = null;
    var gpu_info: AGSGPUInfo = .{};
    try std.testing.expectEqual(AGS_SUCCESS, agsInitializeImpl(AGS_PACKED_VERSION, null, &ctx, &gpu_info));
    try std.testing.expect(ctx != null);
    try std.testing.expectEqual(@as(i32, 1), gpu_info.numDevices);
    try std.testing.expect(gpu_info.devices != null);
    const dev = gpu_info.devices.?[0];
    try std.testing.expectEqual(@as(i32, 0x1002), dev.vendorId);
    try std.testing.expectEqualStrings("AMD Radeon RX 7900 XT", std.mem.span(dev.adapterString));

    var dx12_ret: AGSDX12ReturnedParams = .{};
    try std.testing.expectEqual(AGS_SUCCESS, agsCreateDx12DeviceImpl(ctx, null, null, &dx12_ret));
    try std.testing.expect(dx12_ret.pDevice != null);
    try std.testing.expectEqual(AGS_SUCCESS, agsDeInitializeImpl(ctx));
}

test "ATI ADL context, adapter info, and active status" {
    const dummyMalloc = struct {
        fn f(_: i32) callconv(.c) ?*anyopaque {
            return null;
        }
    }.f;

    var ctx: ?*anyopaque = null;
    try std.testing.expectEqual(ADL_OK, adlCreateContext(dummyMalloc, 1, &ctx));
    try std.testing.expect(ctx != null);

    var info: ADLAdapterInfo = .{};
    adlFillAdapterInfo(&info);
    try std.testing.expectEqual(@as(i32, 0x1002), info.iVendorID);
    try std.testing.expectEqual(@as(i32, 1), info.iPresent);
    try std.testing.expectEqual(ADL_OK, adlDestroyContext(ctx));
}

test "DXCore factory -> adapter list -> adapter hardware properties" {
    var fac_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, dxcoreCreateAdapterFactoryImpl(&IID_IDXCoreAdapterFactory, &fac_raw));
    const fac: *com_base.ComObject = @ptrCast(@alignCast(fac_raw.?));
    const fvtbl: *const IDXCoreAdapterFactoryVtbl = @ptrCast(@alignCast(fac.lpVtbl));

    var attrs = [_]Guid{DXCORE_ADAPTER_ATTRIBUTE_D3D12_GRAPHICS};
    var list_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, fvtbl.CreateAdapterList(fac_raw.?, 1, &attrs, &IID_IDXCoreAdapterList, &list_raw));
    const list: *com_base.ComObject = @ptrCast(@alignCast(list_raw.?));
    const lvtbl: *const IDXCoreAdapterListVtbl = @ptrCast(@alignCast(list.lpVtbl));
    try std.testing.expectEqual(@as(u32, 1), lvtbl.GetAdapterCount(list_raw.?));

    var adp_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, lvtbl.GetAdapter(list_raw.?, 0, &IID_IDXCoreAdapter, &adp_raw));
    const adp: *com_base.ComObject = @ptrCast(@alignCast(adp_raw.?));
    const avtbl: *const IDXCoreAdapterVtbl = @ptrCast(@alignCast(adp.lpVtbl));
    try std.testing.expect(avtbl.IsValid(adp_raw.?));

    var hw_id: DXCoreHardwareID = .{};
    try std.testing.expectEqual(S_OK, avtbl.GetProperty(adp_raw.?, @intFromEnum(DXCoreAdapterProperty.HardwareID), @sizeOf(DXCoreHardwareID), &hw_id));
    try std.testing.expectEqual(AMD_VENDOR_ID, hw_id.vendorID);
    try std.testing.expectEqual(AMD_RDNA3_DEVICE_ID, hw_id.deviceID);
}

test "RTWorkQ startup, shared queue, async result, and callback dispatch" {
    const TestCb = extern struct {
        lpVtbl: *const IRtwqAsyncCallbackVtbl,
        invoked: u32 = 0,
        fn qi(self: *anyopaque, _: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
            ppv.* = self;
            return S_OK;
        }
        fn ar(_: *anyopaque) callconv(win_cc) u32 {
            return 1;
        }
        fn gp(_: *anyopaque, f: ?*u32, q: ?*u32) callconv(win_cc) i32 {
            if (f) |p| p.* = 0;
            if (q) |p| p.* = 0;
            return S_OK;
        }
        fn inv(self: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
            const me: *@This() = @ptrCast(@alignCast(self));
            me.invoked += 1;
            return S_OK;
        }
        const vtbl = IRtwqAsyncCallbackVtbl{
            .QueryInterface = qi,
            .AddRef = ar,
            .Release = ar,
            .GetParameters = gp,
            .Invoke = inv,
        };
    };

    try std.testing.expectEqual(S_OK, rtwqStartupImpl());
    defer _ = rtwqShutdownImpl();

    var qid: u32 = 0;
    var task_id: u32 = 0;
    var cls_w = [_]u16{ 'G', 'a', 'm', 'e', 's', 0 };
    try std.testing.expectEqual(S_OK, rtwqLockSharedWorkQueueImpl(@ptrCast(&cls_w), 0, &task_id, &qid));
    try std.testing.expect(qid >= RTWQ_QUEUE_BASE_ID);
    try std.testing.expect(task_id > 0);

    var out_cls: [16]u16 = undefined;
    var out_cch: u32 = 16;
    try std.testing.expectEqual(S_OK, rtwqGetWorkQueueMMCSSClassImpl(qid, &out_cls, &out_cch));
    try std.testing.expectEqual(@as(u32, 6), out_cch);

    var cb = TestCb{ .lpVtbl = &TestCb.vtbl };
    var ar_raw: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, rtwqCreateAsyncResultImpl(null, &cb, null, &ar_raw));
    try std.testing.expectEqual(S_OK, rtwqPutWorkItemImpl(qid, 0, ar_raw));
    try std.testing.expectEqual(@as(u32, 1), cb.invoked);
    _ = comRelease(ar_raw.?);
    try std.testing.expectEqual(S_OK, rtwqUnlockWorkQueueImpl(qid));
}

test "WinG32 bitmap creation and blit + Magnification + T2Embed" {
    wingResetAllForTest();
    const dc1 = wingCreateDCImpl();
    const dc2 = wingCreateDCImpl();
    try std.testing.expect(dc1 != 0 and dc2 != 0);

    var hdr: BitmapInfoHeader = .{};
    try std.testing.expectEqual(dllTrue(), wingRecommendDIBFormatImpl(&hdr));
    hdr.biWidth = 16;
    hdr.biHeight = -16;
    hdr.biBitCount = 8;

    var bits1: ?*anyopaque = null;
    var bits2: ?*anyopaque = null;
    const bm1 = wingCreateBitmapImpl(dc1, &hdr, &bits1);
    const bm2 = wingCreateBitmapImpl(dc2, &hdr, &bits2);
    try std.testing.expect(bm1 != 0 and bm2 != 0);
    const p1: [*]u8 = @ptrCast(bits1.?);
    const p2: [*]u8 = @ptrCast(bits2.?);
    p1[0] = 0xA5;
    try std.testing.expectEqual(dllTrue(), wingBitBltImpl(dc2, 0, 0, 16, 16, dc1, 0, 0));
    try std.testing.expectEqual(@as(u8, 0xA5), p2[0]);

    try std.testing.expectEqual(dllTrue(), magInitializeImpl());
    defer _ = magUninitializeImpl();
    var t_in = MagTransform{};
    t_in.v[0][0] = 2.0;
    t_in.v[1][1] = 2.0;
    try std.testing.expectEqual(dllTrue(), magSetWindowTransformImpl(0x1234, &t_in));
    var t_out = MagTransform{};
    try std.testing.expectEqual(dllTrue(), magGetWindowTransformImpl(0x1234, &t_out));
    try std.testing.expectEqual(@as(f32, 2.0), t_out.v[0][0]);
}

// ============================================================================
// 15. From-Scratch NVIDIA NVAPI Core (nvapi64.dll / nvapi.dll)
// ============================================================================

pub const NVAPI_OK: i32 = 0;
pub const NVAPI_ERROR: i32 = -1;
pub const NVAPI_LIBRARY_NOT_FOUND: i32 = -2;
pub const NVAPI_NO_IMPLEMENTATION: i32 = -3;
pub const NVAPI_API_NOT_INITIALIZED: i32 = -4;
pub const NVAPI_INVALID_ARGUMENT: i32 = -5;
pub const NVAPI_NVIDIA_DEVICE_NOT_FOUND: i32 = -6;
pub const NVAPI_END_ENUMERATION: i32 = -7;
pub const NVAPI_INVALID_HANDLE: i32 = -8;
pub const NVAPI_INCOMPATIBLE_STRUCT_VERSION: i32 = -9;
pub const NVAPI_INVALID_POINTER: i32 = -14;
pub const NVAPI_NOT_SUPPORTED: i32 = -104;

pub const NVAPI_MAX_PHYSICAL_GPUS: usize = 64;
pub const NVAPI_SHORT_STRING_MAX: usize = 64;
pub const NVAPI_MAX_THERMAL_SENSORS_PER_GPU: usize = 3;

pub const NVIDIA_VENDOR_ID: u32 = 0x10DE;
pub const NVAPI_PHYSICAL_GPU_HANDLE: usize = 0x4E56_0001;
pub const NVAPI_LOGICAL_GPU_HANDLE: usize = 0x4E56_1001;

// Documented public NVAPI interface query IDs
pub const NVAPI_ID_INITIALIZE: u32 = 0x0150E828;
pub const NVAPI_ID_UNLOAD: u32 = 0xD22BDD7E;
pub const NVAPI_ID_GET_ERROR_MESSAGE: u32 = 0x6C2D048C;
pub const NVAPI_ID_GET_INTERFACE_VERSION_STRING: u32 = 0x01053FA5;
pub const NVAPI_ID_SYS_GET_DRIVER_AND_BRANCH_VERSION: u32 = 0x2926AAAD;
pub const NVAPI_ID_ENUM_PHYSICAL_GPUS: u32 = 0xE5AC921F;
pub const NVAPI_ID_ENUM_LOGICAL_GPUS: u32 = 0x48B3EA59;
pub const NVAPI_ID_GPU_GET_FULL_NAME: u32 = 0xCEEE8E9F;
pub const NVAPI_ID_GPU_GET_PCI_IDENTIFIERS: u32 = 0x2DDFB66E;
pub const NVAPI_ID_GPU_GET_MEMORY_INFO: u32 = 0x07F9B368;
pub const NVAPI_ID_GPU_GET_MEMORY_INFO_EX: u32 = 0xC0599498;
pub const NVAPI_ID_GPU_GET_ARCH_INFO: u32 = 0xD8265D24;
pub const NVAPI_ID_GPU_GET_GPU_CORE_COUNT: u32 = 0xC7026A87;
pub const NVAPI_ID_GPU_GET_SYSTEM_TYPE: u32 = 0xBAAABFCC;
pub const NVAPI_ID_GPU_GET_GPU_TYPE: u32 = 0xC33BAEB1;
pub const NVAPI_ID_GPU_GET_BUS_TYPE: u32 = 0x1BB18724;
pub const NVAPI_ID_GPU_GET_THERMAL_SETTINGS: u32 = 0xE3640A56;
pub const NVAPI_ID_D3D_SET_SLEEP_MODE: u32 = 0xAC1CA9E0;
pub const NVAPI_ID_D3D_GET_SLEEP_STATUS: u32 = 0xAEF96CA1;
pub const NVAPI_ID_D3D_SLEEP: u32 = 0x852CD1D2;
pub const NVAPI_ID_D3D_SET_LATENCY_MARKER: u32 = 0xD9984C05;
pub const NVAPI_ID_D3D_GET_LATENCY: u32 = 0x1A587F9C;

// Documented NV_GPU_ARCHITECTURE_ID constants
pub const NV_GPU_ARCH_GP100: u32 = 0x130; // Pascal (GTX 1000)
pub const NV_GPU_ARCH_GV100: u32 = 0x140; // Volta
pub const NV_GPU_ARCH_TU100: u32 = 0x160; // Turing (GTX 1600 / RTX 2000)
pub const NV_GPU_ARCH_GA100: u32 = 0x170; // Ampere (RTX 3000)
pub const NV_GPU_ARCH_AD100: u32 = 0x190; // Ada Lovelace (RTX 4000)
pub const NV_GPU_ARCH_GB200: u32 = 0x1B0; // Blackwell (RTX 5000)

pub const NvDisplayDriverMemoryInfoV1 = extern struct {
    version: u32,
    dedicatedVideoMemory: u32,
    availableDedicatedVideoMemory: u32,
    systemVideoMemory: u32,
    sharedSystemMemory: u32,
};

pub const NvDisplayDriverMemoryInfoV2 = extern struct {
    version: u32,
    dedicatedVideoMemory: u32,
    availableDedicatedVideoMemory: u32,
    systemVideoMemory: u32,
    sharedSystemMemory: u32,
    curAvailableDedicatedVideoMemory: u32,
};

pub const NvDisplayDriverMemoryInfoV3 = extern struct {
    version: u32,
    dedicatedVideoMemory: u32,
    availableDedicatedVideoMemory: u32,
    systemVideoMemory: u32,
    sharedSystemMemory: u32,
    curAvailableDedicatedVideoMemory: u32,
    dedicatedVideoMemoryEvictionsSize: u32,
    dedicatedVideoMemoryEvictionCount: u32,
};

pub const NvGpuMemoryInfoEx = extern struct {
    version: u32,
    _pad: u32 = 0,
    dedicatedVideoMemory: u64 = 0,
    availableDedicatedVideoMemory: u64 = 0,
    systemVideoMemory: u64 = 0,
    sharedSystemMemory: u64 = 0,
    curAvailableDedicatedVideoMemory: u64 = 0,
    dedicatedVideoMemoryEvictionsSize: u64 = 0,
    dedicatedVideoMemoryEvictionCount: u64 = 0,
    dedicatedVideoMemoryPromotionsSize: u64 = 0,
    dedicatedVideoMemoryPromotionCount: u64 = 0,
};

pub const NvGpuArchInfo = extern struct {
    version: u32,
    architecture: u32 = 0,
    implementation: u32 = 0,
    revision: u32 = 0,
};

pub const NvGpuThermalSensor = extern struct {
    controller: i32 = 2, // NVAPI_THERMAL_CONTROLLER_GPU_INTERNAL
    defaultMinTemp: i32 = 0,
    defaultMaxTemp: i32 = 95,
    currentTemp: i32 = 58,
    target: i32 = 1, // NVAPI_THERMAL_TARGET_GPU
};

pub const NvGpuThermalSettings = extern struct {
    version: u32,
    count: u32 = 1,
    sensor: [NVAPI_MAX_THERMAL_SENSORS_PER_GPU]NvGpuThermalSensor = @splat(.{}),
};

pub const NvSetSleepModeParams = extern struct {
    version: u32,
    bLowLatencyMode: u8 = 0,
    bLowLatencyBoost: u8 = 0,
    _pad0: [2]u8 = @splat(0),
    minimumIntervalUs: u32 = 0,
    bUseMarkersToOptimize: u8 = 0,
    rsvd: [31]u8 = @splat(0),
};

pub const NvGetSleepStatusParams = extern struct {
    version: u32,
    bLowLatencyMode: u8 = 0,
    bFsVrr: u8 = 0,
    bCplVsyncOn: u8 = 0,
    rsvd: [125]u8 = @splat(0),
};

pub const NvLatencyMarkerParams = extern struct {
    version: u32,
    _pad0: u32 = 0,
    frameID: u64 = 0,
    markerType: u32 = 0,
    rsvd: [56]u8 = @splat(0),
};

pub const NvLatencyFrameReport = extern struct {
    frameID: u64 = 0,
    inputSampleTime: u64 = 0,
    simStartTime: u64 = 0,
    simEndTime: u64 = 0,
    renderSubmitStartTime: u64 = 0,
    renderSubmitEndTime: u64 = 0,
    presentStartTime: u64 = 0,
    presentEndTime: u64 = 0,
    driverStartTime: u64 = 0,
    driverEndTime: u64 = 0,
    osRenderQueueStartTime: u64 = 0,
    osRenderQueueEndTime: u64 = 0,
    gpuRenderStartTime: u64 = 0,
    gpuRenderEndTime: u64 = 0,
    gpuActiveRenderTimeUs: u32 = 0,
    gpuFrameTimeUs: u32 = 0,
    rsvd: [120]u8 = @splat(0),
};

pub const NvLatencyResultParams = extern struct {
    version: u32,
    _pad0: u32 = 0,
    frameReport: [64]NvLatencyFrameReport = @splat(.{}),
    rsvd: [32]u8 = @splat(0),
};

pub const NvDeviceClass = struct {
    arch_id: u32,
    impl_id: u32,
    core_count: u32,
    default_vram_mib: u32,
    default_name: []const u8,
};

pub fn nvapiClassifyDevice(device_id: u32) NvDeviceClass {
    switch (device_id) {
        0x1B06 => return .{ .arch_id = NV_GPU_ARCH_GP100, .impl_id = 0x2, .core_count = 3584, .default_vram_mib = 11264, .default_name = "NVIDIA GeForce GTX 1080 Ti" },
        0x1B80 => return .{ .arch_id = NV_GPU_ARCH_GP100, .impl_id = 0x4, .core_count = 2560, .default_vram_mib = 8192, .default_name = "NVIDIA GeForce GTX 1080" },
        0x1B81 => return .{ .arch_id = NV_GPU_ARCH_GP100, .impl_id = 0x4, .core_count = 1920, .default_vram_mib = 8192, .default_name = "NVIDIA GeForce GTX 1070" },
        0x1B82 => return .{ .arch_id = NV_GPU_ARCH_GP100, .impl_id = 0x4, .core_count = 2432, .default_vram_mib = 8192, .default_name = "NVIDIA GeForce GTX 1070 Ti" },
        0x1C02, 0x1C03 => return .{ .arch_id = NV_GPU_ARCH_GP100, .impl_id = 0x6, .core_count = 1280, .default_vram_mib = 6144, .default_name = "NVIDIA GeForce GTX 1060 6GB" },
        0x1C81 => return .{ .arch_id = NV_GPU_ARCH_GP100, .impl_id = 0x7, .core_count = 640, .default_vram_mib = 2048, .default_name = "NVIDIA GeForce GTX 1050" },
        0x1C82 => return .{ .arch_id = NV_GPU_ARCH_GP100, .impl_id = 0x7, .core_count = 768, .default_vram_mib = 4096, .default_name = "NVIDIA GeForce GTX 1050 Ti" },
        0x2684 => return .{ .arch_id = NV_GPU_ARCH_AD100, .impl_id = 0x2, .core_count = 16384, .default_vram_mib = 24576, .default_name = "NVIDIA GeForce RTX 4090" },
        0x2B85 => return .{ .arch_id = NV_GPU_ARCH_GB200, .impl_id = 0x2, .core_count = 21760, .default_vram_mib = 32768, .default_name = "NVIDIA GeForce RTX 5090" },
        else => {},
    }
    return switch (device_id) {
        0x15F0...0x15FF => .{ .arch_id = NV_GPU_ARCH_GP100, .impl_id = 0x0, .core_count = 3584, .default_vram_mib = 16384, .default_name = "NVIDIA Tesla P100" },
        0x1B00...0x1CFF => .{ .arch_id = NV_GPU_ARCH_GP100, .impl_id = 0x4, .core_count = 1920, .default_vram_mib = 8192, .default_name = "NVIDIA GeForce GTX 10 Series" },
        0x1D00...0x1DFF => .{ .arch_id = NV_GPU_ARCH_GV100, .impl_id = 0x0, .core_count = 384, .default_vram_mib = 2048, .default_name = "NVIDIA GeForce GT 1030 / Volta" },
        0x1E00...0x21FF => .{ .arch_id = NV_GPU_ARCH_TU100, .impl_id = 0x4, .core_count = 2304, .default_vram_mib = 8192, .default_name = "NVIDIA GeForce RTX 20 Series" },
        0x2200...0x25FF => .{ .arch_id = NV_GPU_ARCH_GA100, .impl_id = 0x4, .core_count = 5888, .default_vram_mib = 12288, .default_name = "NVIDIA GeForce RTX 30 Series" },
        0x2600...0x28FF => .{ .arch_id = NV_GPU_ARCH_AD100, .impl_id = 0x4, .core_count = 7680, .default_vram_mib = 12288, .default_name = "NVIDIA GeForce RTX 40 Series" },
        0x2B00...0x2FFF => .{ .arch_id = NV_GPU_ARCH_GB200, .impl_id = 0x3, .core_count = 10752, .default_vram_mib = 16384, .default_name = "NVIDIA GeForce RTX 50 Series" },
        else => .{ .arch_id = NV_GPU_ARCH_AD100, .impl_id = 0x2, .core_count = 10240, .default_vram_mib = 16384, .default_name = "NVIDIA GeForce RTX" },
    };
}

pub const NvApiProfile = struct {
    nvidia_present: bool = false,
    forced: bool = false,
    disabled: bool = false,
    vendor_id: u32 = NVIDIA_VENDOR_ID,
    device_id: u32 = 0x2684,
    subsys_id: u32 = 0x16B3_10DE,
    revision_id: u32 = 0xA1,
    driver_version: u32 = 57086, // 570.86
    vram_mib: u32 = 24576,
    shared_ram_mib: u32 = 16384,
    core_count: u32 = 16384,
    arch_id: u32 = NV_GPU_ARCH_AD100,
    impl_id: u32 = 0x2,
    gpu_name: [NVAPI_SHORT_STRING_MAX]u8 = @splat(0),
    branch_string: [NVAPI_SHORT_STRING_MAX]u8 = @splat(0),
    temp_override_deg_c: ?i32 = null,
};

pub const NvApiReflexState = struct {
    low_latency_mode: bool = false,
    low_latency_boost: bool = false,
    use_markers: bool = false,
    min_interval_us: u32 = 0,
    sleep_calls: u32 = 0,
    marker_count: u32 = 0,
    last_frame_id: u64 = 0,
    tick_counter: u64 = 1000,
    reports: [64]NvLatencyFrameReport = @splat(.{}),
    report_head: u32 = 0,
};

var g_nvapi_init_count = std.atomic.Value(u32).init(0);
var g_nvapi_probed = std.atomic.Value(u32).init(0);
var g_nvapi_profile: NvApiProfile = .{};
var g_nvapi_reflex: NvApiReflexState = .{};

fn parseHexU32(text: []const u8) ?u32 {
    const trimmed = std.mem.trim(u8, text, " \t\r\n");
    if (trimmed.len == 0) return null;
    if (std.mem.startsWith(u8, trimmed, "0x") or std.mem.startsWith(u8, trimmed, "0X")) {
        return std.fmt.parseInt(u32, trimmed[2..], 16) catch null;
    }
    return std.fmt.parseInt(u32, trimmed, 16) catch null;
}

fn probeNvidiaLinuxDrm(profile: *NvApiProfile) bool {
    if (builtin.os.tag != .linux) return false;
    var path_buf: [256]u8 = undefined;
    var val_buf: [64]u8 = undefined;
    var card_idx: u32 = 0;
    while (card_idx < 8) : (card_idx += 1) {
        const vp = bufPrintZ(&path_buf, "/sys/class/drm/card{d}/device/vendor", .{card_idx}) orelse continue;
        const vraw = readSysfsReadOnly(vp.ptr, &val_buf) orelse continue;
        const ven = parseHexU32(vraw) orelse continue;
        if (ven != NVIDIA_VENDOR_ID) continue;

        const dp = bufPrintZ(&path_buf, "/sys/class/drm/card{d}/device/device", .{card_idx}) orelse continue;
        const dev_id = if (readSysfsReadOnly(dp.ptr, &val_buf)) |r| (parseHexU32(r) orelse 0x2684) else 0x2684;

        const svp = bufPrintZ(&path_buf, "/sys/class/drm/card{d}/device/subsystem_vendor", .{card_idx}) orelse continue;
        const sub_ven = if (readSysfsReadOnly(svp.ptr, &val_buf)) |r| (parseHexU32(r) orelse NVIDIA_VENDOR_ID) else NVIDIA_VENDOR_ID;
        const sdp = bufPrintZ(&path_buf, "/sys/class/drm/card{d}/device/subsystem_device", .{card_idx}) orelse continue;
        const sub_dev = if (readSysfsReadOnly(sdp.ptr, &val_buf)) |r| (parseHexU32(r) orelse dev_id) else dev_id;
        const rp = bufPrintZ(&path_buf, "/sys/class/drm/card{d}/device/revision", .{card_idx}) orelse continue;
        const rev_id = if (readSysfsReadOnly(rp.ptr, &val_buf)) |r| (parseHexU32(r) orelse 0xA1) else 0xA1;

        const cls = nvapiClassifyDevice(dev_id);
        profile.nvidia_present = true;
        profile.vendor_id = NVIDIA_VENDOR_ID;
        profile.device_id = dev_id;
        profile.subsys_id = (sub_dev << 16) | (sub_ven & 0xFFFF);
        profile.revision_id = rev_id;
        profile.arch_id = cls.arch_id;
        profile.impl_id = cls.impl_id;
        profile.core_count = cls.core_count;
        profile.vram_mib = cls.default_vram_mib;
        copyCString(&profile.gpu_name, cls.default_name);
        copyCString(&profile.branch_string, "r570_00");
        return true;
    }
    return false;
}

fn readWinEnvA(name: [*:0]const u8, buf: []u8) ?[]const u8 {
    if (builtin.os.tag != .windows) return null;
    const K32 = struct {
        extern "kernel32" fn GetEnvironmentVariableA(lpName: [*:0]const u8, lpBuffer: [*]u8, nSize: u32) callconv(win_cc) u32;
    };
    const n = K32.GetEnvironmentVariableA(name, buf.ptr, @intCast(buf.len));
    if (n == 0 or n >= buf.len) return null;
    return buf[0..n];
}

fn envTruthy(val_opt: ?[]const u8) bool {
    const v = val_opt orelse return false;
    return std.mem.eql(u8, v, "1") or std.ascii.eqlIgnoreCase(v, "true") or std.ascii.eqlIgnoreCase(v, "yes");
}

fn ensureNvApiProbed() *NvApiProfile {
    if (g_nvapi_probed.load(.acquire) != 0) return &g_nvapi_profile;
    var p = NvApiProfile{};
    copyCString(&p.gpu_name, "NVIDIA GeForce RTX 4090");
    copyCString(&p.branch_string, "r570_00");

    if (builtin.os.tag == .windows) {
        var ebuf: [128]u8 = undefined;
        if (envTruthy(readWinEnvA("PROTON_DISABLE_NVAPI", &ebuf))) {
            p.disabled = true;
            p.nvidia_present = false;
        } else {
            const forced = envTruthy(readWinEnvA("PROTON_FORCE_NVAPI", &ebuf)) or
                envTruthy(readWinEnvA("VODKA_HIDE_AMD_GPU", &ebuf));
            p.forced = forced;
            var vendor_is_nv = false;
            if (readWinEnvA("PISCO_GPU_VENDOR", &ebuf)) |gv| {
                if (std.ascii.eqlIgnoreCase(gv, "nvidia") or std.ascii.eqlIgnoreCase(gv, "0x10de") or std.ascii.eqlIgnoreCase(gv, "10de")) {
                    vendor_is_nv = true;
                }
            }
            if (readWinEnvA("VODKA_NVAPI_DEVICE_ID", &ebuf)) |did_s| {
                if (parseHexU32(did_s)) |did| {
                    const cls = nvapiClassifyDevice(did);
                    p.device_id = did;
                    p.arch_id = cls.arch_id;
                    p.impl_id = cls.impl_id;
                    p.core_count = cls.core_count;
                    p.vram_mib = cls.default_vram_mib;
                    copyCString(&p.gpu_name, cls.default_name);
                    vendor_is_nv = true;
                }
            }
            if (readWinEnvA("VODKA_NVAPI_VRAM_MIB", &ebuf)) |vm_s| {
                if (std.fmt.parseInt(u32, vm_s, 10) catch null) |vm| p.vram_mib = vm;
            }
            if (readWinEnvA("VODKA_NVAPI_GPU_NAME", &ebuf)) |nm| {
                copyCString(&p.gpu_name, nm);
            }
            p.nvidia_present = vendor_is_nv or forced;
        }
    } else if (builtin.os.tag == .linux) {
        _ = probeNvidiaLinuxDrm(&p);
    }

    g_nvapi_profile = p;
    g_nvapi_probed.store(1, .release);
    return &g_nvapi_profile;
}

pub fn nvapiResetForTest(profile: NvApiProfile) void {
    g_nvapi_init_count.store(0, .release);
    g_nvapi_profile = profile;
    g_nvapi_reflex = .{};
    g_nvapi_probed.store(1, .release);
}

pub fn nvapiHasActiveDevice() bool {
    const p = ensureNvApiProbed();
    if (p.disabled) return false;
    return p.nvidia_present or p.forced;
}

pub fn nvapiInitializeImpl() i32 {
    if (!nvapiHasActiveDevice()) return NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    _ = g_nvapi_init_count.fetchAdd(1, .acq_rel);
    return NVAPI_OK;
}

pub fn nvapiUnloadImpl() i32 {
    const cur = g_nvapi_init_count.load(.acquire);
    if (cur == 0) return NVAPI_OK;
    _ = g_nvapi_init_count.fetchSub(1, .acq_rel);
    return NVAPI_OK;
}

pub fn nvapiGetErrorMessageImpl(nr: i32, out_desc: ?*[NVAPI_SHORT_STRING_MAX]u8) i32 {
    const dst = out_desc orelse return NVAPI_INVALID_POINTER;
    const msg: []const u8 = switch (nr) {
        NVAPI_OK => "NVAPI_OK",
        NVAPI_ERROR => "NVAPI_ERROR",
        NVAPI_LIBRARY_NOT_FOUND => "NVAPI_LIBRARY_NOT_FOUND",
        NVAPI_NO_IMPLEMENTATION => "NVAPI_NO_IMPLEMENTATION",
        NVAPI_API_NOT_INITIALIZED => "NVAPI_API_NOT_INITIALIZED",
        NVAPI_INVALID_ARGUMENT => "NVAPI_INVALID_ARGUMENT",
        NVAPI_NVIDIA_DEVICE_NOT_FOUND => "NVAPI_NVIDIA_DEVICE_NOT_FOUND",
        NVAPI_END_ENUMERATION => "NVAPI_END_ENUMERATION",
        NVAPI_INVALID_HANDLE => "NVAPI_INVALID_HANDLE",
        NVAPI_INCOMPATIBLE_STRUCT_VERSION => "NVAPI_INCOMPATIBLE_STRUCT_VERSION",
        NVAPI_INVALID_POINTER => "NVAPI_INVALID_POINTER",
        NVAPI_NOT_SUPPORTED => "NVAPI_NOT_SUPPORTED",
        else => "NVAPI_ERROR",
    };
    copyCString(dst, msg);
    return NVAPI_OK;
}

pub fn nvapiGetInterfaceVersionStringImpl(out_desc: ?*[NVAPI_SHORT_STRING_MAX]u8) i32 {
    const dst = out_desc orelse return NVAPI_INVALID_POINTER;
    copyCString(dst, "NVidia Complete Version 1.10");
    return NVAPI_OK;
}

pub fn nvapiSysGetDriverAndBranchVersionImpl(out_driver_ver: ?*u32, out_branch: ?*[NVAPI_SHORT_STRING_MAX]u8) i32 {
    if (!nvapiHasActiveDevice()) return NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    const dv = out_driver_ver orelse return NVAPI_INVALID_POINTER;
    const br = out_branch orelse return NVAPI_INVALID_POINTER;
    const p = ensureNvApiProbed();
    dv.* = p.driver_version;
    const br_len = std.mem.indexOfScalar(u8, &p.branch_string, 0) orelse p.branch_string.len;
    copyCString(br, if (br_len > 0) p.branch_string[0..br_len] else "r570_00");
    return NVAPI_OK;
}

pub fn nvapiEnumPhysicalGPUsImpl(handles: ?*[NVAPI_MAX_PHYSICAL_GPUS]usize, count: ?*u32) i32 {
    const h = handles orelse return NVAPI_INVALID_POINTER;
    const c = count orelse return NVAPI_INVALID_POINTER;
    if (!nvapiHasActiveDevice()) {
        c.* = 0;
        return NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    }
    h[0] = NVAPI_PHYSICAL_GPU_HANDLE;
    c.* = 1;
    return NVAPI_OK;
}

pub fn nvapiEnumLogicalGPUsImpl(handles: ?*[NVAPI_MAX_PHYSICAL_GPUS]usize, count: ?*u32) i32 {
    const h = handles orelse return NVAPI_INVALID_POINTER;
    const c = count orelse return NVAPI_INVALID_POINTER;
    if (!nvapiHasActiveDevice()) {
        c.* = 0;
        return NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    }
    h[0] = NVAPI_LOGICAL_GPU_HANDLE;
    c.* = 1;
    return NVAPI_OK;
}

fn nvapiValidGpuHandle(handle: usize) bool {
    return handle == NVAPI_PHYSICAL_GPU_HANDLE or handle == NVAPI_LOGICAL_GPU_HANDLE;
}

pub fn nvapiGpuGetFullNameImpl(handle: usize, out_name: ?*[NVAPI_SHORT_STRING_MAX]u8) i32 {
    if (!nvapiValidGpuHandle(handle)) return NVAPI_INVALID_HANDLE;
    const dst = out_name orelse return NVAPI_INVALID_POINTER;
    if (!nvapiHasActiveDevice()) return NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    const p = ensureNvApiProbed();
    const len = std.mem.indexOfScalar(u8, &p.gpu_name, 0) orelse p.gpu_name.len;
    copyCString(dst, if (len > 0) p.gpu_name[0..len] else "NVIDIA GeForce RTX");
    return NVAPI_OK;
}

pub fn nvapiGpuGetPciIdentifiersImpl(
    handle: usize,
    out_dev_id: ?*u32,
    out_subsys_id: ?*u32,
    out_rev_id: ?*u32,
    out_ext_dev_id: ?*u32,
) i32 {
    if (!nvapiValidGpuHandle(handle)) return NVAPI_INVALID_HANDLE;
    if (!nvapiHasActiveDevice()) return NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    const p = ensureNvApiProbed();
    // NVAPI encodes pDeviceId as (device_id << 16) | vendor_id
    if (out_dev_id) |d| d.* = (p.device_id << 16) | (p.vendor_id & 0xFFFF);
    if (out_subsys_id) |s| s.* = p.subsys_id;
    if (out_rev_id) |r| r.* = p.revision_id;
    if (out_ext_dev_id) |e| e.* = p.device_id;
    return NVAPI_OK;
}

pub fn nvapiGpuGetMemoryInfoImpl(handle: usize, raw_info: ?*anyopaque) i32 {
    if (!nvapiValidGpuHandle(handle)) return NVAPI_INVALID_HANDLE;
    const ptr = raw_info orelse return NVAPI_INVALID_POINTER;
    if (!nvapiHasActiveDevice()) return NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    const p = ensureNvApiProbed();

    const ver_ptr: *const u32 = @ptrCast(@alignCast(ptr));
    const version = ver_ptr.*;
    const struct_size = version & 0xFFFF;
    const struct_ver = version >> 16;
    if (struct_ver < 1 or struct_ver > 3 or struct_size < @sizeOf(NvDisplayDriverMemoryInfoV1)) {
        return NVAPI_INCOMPATIBLE_STRUCT_VERSION;
    }

    const total_kb: u32 = p.vram_mib *| 1024;
    const avail_kb: u32 = (total_kb / 10) * 9;
    const shared_kb: u32 = p.shared_ram_mib *| 1024;

    const v1: *NvDisplayDriverMemoryInfoV1 = @ptrCast(@alignCast(ptr));
    v1.dedicatedVideoMemory = total_kb;
    v1.availableDedicatedVideoMemory = total_kb;
    v1.systemVideoMemory = 0;
    v1.sharedSystemMemory = shared_kb;

    if (struct_ver >= 2 and struct_size >= @sizeOf(NvDisplayDriverMemoryInfoV2)) {
        const v2: *NvDisplayDriverMemoryInfoV2 = @ptrCast(@alignCast(ptr));
        v2.curAvailableDedicatedVideoMemory = avail_kb;
    }
    if (struct_ver >= 3 and struct_size >= @sizeOf(NvDisplayDriverMemoryInfoV3)) {
        const v3: *NvDisplayDriverMemoryInfoV3 = @ptrCast(@alignCast(ptr));
        v3.dedicatedVideoMemoryEvictionsSize = 0;
        v3.dedicatedVideoMemoryEvictionCount = 0;
    }
    return NVAPI_OK;
}

pub fn nvapiGpuGetMemoryInfoExImpl(handle: usize, out_info: ?*NvGpuMemoryInfoEx) i32 {
    if (!nvapiValidGpuHandle(handle)) return NVAPI_INVALID_HANDLE;
    const info = out_info orelse return NVAPI_INVALID_POINTER;
    if (!nvapiHasActiveDevice()) return NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    const struct_size = info.version & 0xFFFF;
    const struct_ver = info.version >> 16;
    if (struct_ver != 1 or struct_size < @sizeOf(NvGpuMemoryInfoEx)) {
        return NVAPI_INCOMPATIBLE_STRUCT_VERSION;
    }
    const p = ensureNvApiProbed();
    const total_bytes: u64 = @as(u64, p.vram_mib) * 1024 * 1024;
    const avail_bytes: u64 = (total_bytes / 10) * 9;
    const shared_bytes: u64 = @as(u64, p.shared_ram_mib) * 1024 * 1024;
    info.dedicatedVideoMemory = total_bytes;
    info.availableDedicatedVideoMemory = total_bytes;
    info.systemVideoMemory = 0;
    info.sharedSystemMemory = shared_bytes;
    info.curAvailableDedicatedVideoMemory = avail_bytes;
    info.dedicatedVideoMemoryEvictionsSize = 0;
    info.dedicatedVideoMemoryEvictionCount = 0;
    info.dedicatedVideoMemoryPromotionsSize = 0;
    info.dedicatedVideoMemoryPromotionCount = 0;
    return NVAPI_OK;
}

pub fn nvapiGpuGetArchInfoImpl(handle: usize, out_info: ?*NvGpuArchInfo) i32 {
    if (!nvapiValidGpuHandle(handle)) return NVAPI_INVALID_HANDLE;
    const info = out_info orelse return NVAPI_INVALID_POINTER;
    if (!nvapiHasActiveDevice()) return NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    const struct_size = info.version & 0xFFFF;
    const struct_ver = info.version >> 16;
    if ((struct_ver != 1 and struct_ver != 2) or struct_size < @sizeOf(NvGpuArchInfo)) {
        return NVAPI_INCOMPATIBLE_STRUCT_VERSION;
    }
    const p = ensureNvApiProbed();
    info.architecture = p.arch_id;
    info.implementation = p.impl_id;
    info.revision = p.revision_id;
    return NVAPI_OK;
}

pub fn nvapiGpuGetCoreCountImpl(handle: usize, out_cores: ?*u32) i32 {
    if (!nvapiValidGpuHandle(handle)) return NVAPI_INVALID_HANDLE;
    const c = out_cores orelse return NVAPI_INVALID_POINTER;
    if (!nvapiHasActiveDevice()) return NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    c.* = ensureNvApiProbed().core_count;
    return NVAPI_OK;
}

pub fn nvapiGpuGetThermalSettingsImpl(handle: usize, _: u32, out_settings: ?*NvGpuThermalSettings) i32 {
    if (!nvapiValidGpuHandle(handle)) return NVAPI_INVALID_HANDLE;
    const settings = out_settings orelse return NVAPI_INVALID_POINTER;
    if (!nvapiHasActiveDevice()) return NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    const struct_size = settings.version & 0xFFFF;
    const struct_ver = settings.version >> 16;
    if ((struct_ver != 1 and struct_ver != 2) or struct_size < @sizeOf(NvGpuThermalSettings)) {
        return NVAPI_INCOMPATIBLE_STRUCT_VERSION;
    }
    const p = ensureNvApiProbed();
    const temp_c: i32 = p.temp_override_deg_c orelse readGpuTempDegC();
    settings.count = 1;
    settings.sensor[0] = .{
        .controller = 2,
        .defaultMinTemp = 0,
        .defaultMaxTemp = 95,
        .currentTemp = temp_c,
        .target = 1,
    };
    return NVAPI_OK;
}

pub fn nvapiD3dSetSleepModeImpl(dev: ?*anyopaque, params: ?*const NvSetSleepModeParams) i32 {
    if (dev == null) return NVAPI_INVALID_ARGUMENT;
    const p = params orelse return NVAPI_INVALID_POINTER;
    if (!nvapiHasActiveDevice()) return NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    const struct_ver = p.version >> 16;
    if (struct_ver != 1) return NVAPI_INCOMPATIBLE_STRUCT_VERSION;
    g_nvapi_reflex.low_latency_mode = (p.bLowLatencyMode != 0);
    g_nvapi_reflex.low_latency_boost = (p.bLowLatencyBoost != 0);
    g_nvapi_reflex.min_interval_us = p.minimumIntervalUs;
    g_nvapi_reflex.use_markers = (p.bUseMarkersToOptimize != 0);
    return NVAPI_OK;
}

pub fn nvapiD3dGetSleepStatusImpl(dev: ?*anyopaque, out_params: ?*NvGetSleepStatusParams) i32 {
    if (dev == null) return NVAPI_INVALID_ARGUMENT;
    const p = out_params orelse return NVAPI_INVALID_POINTER;
    if (!nvapiHasActiveDevice()) return NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    const struct_ver = p.version >> 16;
    if (struct_ver != 1) return NVAPI_INCOMPATIBLE_STRUCT_VERSION;
    p.bLowLatencyMode = if (g_nvapi_reflex.low_latency_mode) 1 else 0;
    p.bFsVrr = 1;
    p.bCplVsyncOn = 0;
    return NVAPI_OK;
}

pub fn nvapiD3dSleepImpl(dev: ?*anyopaque) i32 {
    if (dev == null) return NVAPI_INVALID_ARGUMENT;
    if (!nvapiHasActiveDevice()) return NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    g_nvapi_reflex.sleep_calls +%= 1;
    g_nvapi_reflex.tick_counter +%= 100;
    return NVAPI_OK;
}

pub fn nvapiD3dSetLatencyMarkerImpl(dev: ?*anyopaque, params: ?*const NvLatencyMarkerParams) i32 {
    if (dev == null) return NVAPI_INVALID_ARGUMENT;
    const p = params orelse return NVAPI_INVALID_POINTER;
    if (!nvapiHasActiveDevice()) return NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    const struct_ver = p.version >> 16;
    if (struct_ver != 1) return NVAPI_INCOMPATIBLE_STRUCT_VERSION;

    g_nvapi_reflex.marker_count +%= 1;
    g_nvapi_reflex.last_frame_id = p.frameID;
    g_nvapi_reflex.tick_counter +%= 250;
    const ts = g_nvapi_reflex.tick_counter;

    // Update matching frame report slot or allocate next circular slot.
    var slot_idx: usize = g_nvapi_reflex.report_head % 64;
    var found = false;
    for (&g_nvapi_reflex.reports, 0..) |*rep, idx| {
        if (rep.frameID == p.frameID and p.frameID != 0) {
            slot_idx = idx;
            found = true;
            break;
        }
    }
    if (!found) {
        slot_idx = g_nvapi_reflex.report_head % 64;
        g_nvapi_reflex.report_head +%= 1;
        g_nvapi_reflex.reports[slot_idx] = .{ .frameID = p.frameID };
    }
    const rep = &g_nvapi_reflex.reports[slot_idx];
    switch (p.markerType) {
        0 => rep.simStartTime = ts,
        1 => rep.simEndTime = ts,
        2 => rep.renderSubmitStartTime = ts,
        3 => rep.renderSubmitEndTime = ts,
        4 => rep.presentStartTime = ts,
        5 => rep.presentEndTime = ts,
        6 => rep.inputSampleTime = ts,
        else => {},
    }
    return NVAPI_OK;
}

pub fn nvapiD3dGetLatencyImpl(dev: ?*anyopaque, out_params: ?*NvLatencyResultParams) i32 {
    if (dev == null) return NVAPI_INVALID_ARGUMENT;
    const p = out_params orelse return NVAPI_INVALID_POINTER;
    if (!nvapiHasActiveDevice()) return NVAPI_NVIDIA_DEVICE_NOT_FOUND;
    const struct_ver = p.version >> 16;
    if (struct_ver != 1) return NVAPI_INCOMPATIBLE_STRUCT_VERSION;
    p.frameReport = g_nvapi_reflex.reports;
    return NVAPI_OK;
}

test "Read-only Linux hwmon GPU temperature millidegree parsing and missing-sysfs fallback" {
    try std.testing.expectEqual(@as(?i32, 64500), parseHwmonTempMillidegC("64500\n"));
    try std.testing.expectEqual(@as(?i32, 42000), parseHwmonTempMillidegC("  42000 \r\n"));
    try std.testing.expectEqual(@as(?i32, null), parseHwmonTempMillidegC(""));
    try std.testing.expectEqual(@as(?i32, null), parseHwmonTempMillidegC("not_a_number"));
    try std.testing.expectEqual(@as(?i32, null), parseHwmonTempMillidegC("999999"));

    // Synthetic drm/hwmon directory tree (read-only verification)
    if (builtin.os.tag == .linux) {
        var tmp = std.testing.tmpDir(.{});
        defer tmp.cleanup();
        var root_buf: [256]u8 = undefined;
        const root = try std.fmt.bufPrint(&root_buf, ".zig-cache/tmp/{s}", .{tmp.sub_path});

        // Missing hwmon returns null (fallback path)
        try std.testing.expectEqual(@as(?i32, null), readHwmonGpuTempFromDrmRoot(root));

        try tmp.dir.createDirPath(std.testing.io, "card0/device/hwmon/hwmon2");
        try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "card0/device/hwmon/hwmon2/temp1_input", .data = "67250\n" });

        const mc = readHwmonGpuTempFromDrmRoot(root).?;
        try std.testing.expectEqual(@as(i32, 67250), mc);
        try std.testing.expectEqual(@as(i32, 67), @divTrunc(mc, 1000));
    }
}
