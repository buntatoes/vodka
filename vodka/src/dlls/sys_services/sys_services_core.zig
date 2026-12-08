// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Unified from-scratch Vodka System Services, Power Management, Restart Manager,
// User Environment, Branding, AppCompat, MLang, Licensing, SFC, Performance
// Data Helper (PDH), Event Log (WevtAPI/TDH), Terminal Services (WTS/WinSta),
// Storage/VHD/VSS/WOF/Filter/USB/Bluetooth/KTM, Task Scheduler/BITS/WU,
// Cluster/Query/Connect, NetDDE & SNMP Core Engine (sys_services_core.zig).
//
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
pub const ComObject = com_base.ComObject;

// ============================================================================
// Common Constants (HRESULT / Win32 / NTSTATUS / PDH / SL / SNMP)
// ============================================================================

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

pub const ERROR_SUCCESS: u32 = abi.ERROR_SUCCESS;
pub const ERROR_INVALID_FUNCTION: u32 = abi.ERROR_INVALID_FUNCTION;
pub const ERROR_FILE_NOT_FOUND: u32 = abi.ERROR_FILE_NOT_FOUND;
pub const ERROR_ACCESS_DENIED: u32 = abi.ERROR_ACCESS_DENIED;
pub const ERROR_INVALID_HANDLE: u32 = abi.ERROR_INVALID_HANDLE;
pub const ERROR_NOT_ENOUGH_MEMORY: u32 = abi.ERROR_NOT_ENOUGH_MEMORY;
pub const ERROR_OUTOFMEMORY: u32 = abi.ERROR_OUTOFMEMORY;
pub const ERROR_NOT_SUPPORTED: u32 = abi.ERROR_NOT_SUPPORTED;
pub const ERROR_INVALID_PARAMETER: u32 = abi.ERROR_INVALID_PARAMETER;
pub const ERROR_CALL_NOT_IMPLEMENTED: u32 = abi.ERROR_CALL_NOT_IMPLEMENTED;
pub const ERROR_INSUFFICIENT_BUFFER: u32 = abi.ERROR_INSUFFICIENT_BUFFER;
pub const ERROR_MORE_DATA: u32 = 234;
pub const ERROR_NO_MORE_ITEMS: u32 = abi.ERROR_NO_MORE_ITEMS;
pub const ERROR_NOT_FOUND: u32 = 1168;
pub const ERROR_INVALID_STATE: u32 = 5023;
pub const ERROR_ALREADY_EXISTS: u32 = 183;
pub const ERROR_BAD_ARGUMENTS: u32 = 160;
pub const ERROR_SERVICE_NOT_ACTIVE: u32 = 1062;

pub const STATUS_SUCCESS: i32 = abi.STATUS_SUCCESS;
pub const STATUS_NOT_IMPLEMENTED: i32 = abi.STATUS_NOT_IMPLEMENTED;
pub const STATUS_INVALID_PARAMETER: i32 = abi.STATUS_INVALID_PARAMETER;
pub const STATUS_BUFFER_TOO_SMALL: i32 = abi.STATUS_BUFFER_TOO_SMALL;
pub const STATUS_NO_MEMORY: i32 = abi.STATUS_NO_MEMORY;

// Software Licensing HRESULTs
pub const SL_E_VALUE_NOT_FOUND: i32 = @bitCast(@as(u32, 0xC004F012));
pub const SL_E_RIGHT_NOT_GRANTED: i32 = @bitCast(@as(u32, 0xC004F013));

// PDH status codes
pub const PDH_CSTATUS_VALID_DATA: u32 = 0x00000000;
pub const PDH_CSTATUS_NEW_DATA: u32 = 0x00000001;
pub const PDH_CSTATUS_NO_COUNTER: u32 = 0xC0000BB9;
pub const PDH_CSTATUS_BAD_COUNTERNAME: u32 = 0xC0000BC0;
pub const PDH_INVALID_HANDLE: u32 = 0xC0000BBC;
pub const PDH_INVALID_ARGUMENT: u32 = 0xC0000BBD;
pub const PDH_MEMORY_ALLOCATION_FAILURE: u32 = 0xC0000BBB;
pub const PDH_MORE_DATA: u32 = 0x800007D2;
pub const PDH_NO_DATA: u32 = 0x800007D5;
pub const PDH_NOT_IMPLEMENTED: u32 = 0xC0000BD3;
pub const PDH_CVERSION_WIN50: u32 = 0x00000500;

pub const PDH_FMT_RAW: u32 = 0x00000010;
pub const PDH_FMT_ANSI: u32 = 0x00000020;
pub const PDH_FMT_UNICODE: u32 = 0x00000040;
pub const PDH_FMT_LONG: u32 = 0x00000100;
pub const PDH_FMT_DOUBLE: u32 = 0x00000200;
pub const PDH_FMT_LARGE: u32 = 0x00000400;
pub const PDH_FMT_1000: u32 = 0x00002000;
pub const PDH_FMT_NODATA: u32 = 0x00004000;
pub const PDH_FMT_NOSCALE: u32 = 0x00001000;

pub const IID_IUnknown = abi.IID_IUnknown;
pub const IID_IClassFactory = abi.IID_IClassFactory;
pub const IID_IDispatch = abi.IID_IDispatch;

// ============================================================================
// Portable 32-bit SpinLock & Helpers (zero 64-bit atomics for i386)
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

        pub var instance = ComObject{ .lpVtbl = &vtbl };
    };
}

pub fn copyAsciiZ(dst: []u8, src: []const u8) usize {
    if (dst.len == 0) return 0;
    const n = @min(dst.len - 1, src.len);
    @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
    return n;
}

pub fn copyUtf16Z(dst: []u16, src: []const u16) usize {
    if (dst.len == 0) return 0;
    const n = @min(dst.len - 1, src.len);
    @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
    return n;
}

pub fn copyAsciiToUtf16Z(dst: []u16, src: []const u8) usize {
    return utf16.asciiToUtf16Buf(src, dst);
}

pub fn writeAsciiSized(src: []const u8, dst: ?[*]u8, size_inout: ?*u32) bool {
    const req: u32 = @intCast(src.len + 1);
    const sz = size_inout orelse return false;
    if (dst == null or sz.* < req) {
        sz.* = req;
        return false;
    }
    const out = dst.?[0..req];
    @memcpy(out[0..src.len], src);
    out[src.len] = 0;
    sz.* = req;
    return true;
}

pub fn writeUtf16SizedFromAscii(src: []const u8, dst: ?[*]u16, size_inout: ?*u32) bool {
    const req: u32 = @intCast(src.len + 1);
    const sz = size_inout orelse return false;
    if (dst == null or sz.* < req) {
        sz.* = req;
        return false;
    }
    const out = dst.?[0..req];
    for (src, 0..) |c, i| out[i] = c;
    out[src.len] = 0;
    sz.* = req;
    return true;
}

pub fn startsWithIgnoreCaseA(haystack: []const u8, prefix: []const u8) bool {
    if (haystack.len < prefix.len) return false;
    return utf16.eqlAsciiIgnoreCase(haystack[0..prefix.len], prefix);
}

pub fn startsWithIgnoreCaseW(haystack: []const u16, prefix: []const u8) bool {
    if (haystack.len < prefix.len) return false;
    return utf16.eqlUtf16IgnoreCaseAscii(haystack[0..prefix.len], prefix);
}

pub fn containsIgnoreCaseA(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (haystack.len < needle.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (utf16.eqlAsciiIgnoreCase(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

pub fn containsIgnoreCaseW(haystack: []const u16, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (haystack.len < needle.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (utf16.eqlUtf16IgnoreCaseAscii(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

// ============================================================================
// 1. Power Management Engine (powrprof.dll)
// ============================================================================

pub const GUID_MAX_POWER_SAVINGS = Guid{
    .data1 = 0xA1841308,
    .data2 = 0x3541,
    .data3 = 0x4FAB,
    .data4 = .{ 0xBC, 0x81, 0xF7, 0x15, 0x56, 0xF2, 0x0B, 0x4A },
};

pub const GUID_TYPICAL_POWER_SAVINGS = Guid{
    .data1 = 0x381B4222,
    .data2 = 0xF694,
    .data3 = 0x41F0,
    .data4 = .{ 0x96, 0x85, 0xFF, 0x5B, 0xB2, 0x60, 0xDF, 0x2E },
};

pub const GUID_MIN_POWER_SAVINGS = Guid{
    .data1 = 0x8C5E7FDA,
    .data2 = 0xE8BF,
    .data3 = 0x4A96,
    .data4 = .{ 0x9A, 0x85, 0xA6, 0xE2, 0x3A, 0x8C, 0x63, 0x5C },
};

pub const BATTERY_REPORTING_SCALE = extern struct {
    Granularity: u32 = 0,
    Capacity: u32 = 0,
};

pub const SYSTEM_POWER_CAPABILITIES = extern struct {
    PowerButtonPresent: u8 = 1,
    SleepButtonPresent: u8 = 1,
    LidPresent: u8 = 0,
    SystemS1: u8 = 0,
    SystemS2: u8 = 0,
    SystemS3: u8 = 1,
    SystemS4: u8 = 1,
    SystemS5: u8 = 1,
    HiberFilePresent: u8 = 0,
    FullWake: u8 = 1,
    VideoDimPresent: u8 = 0,
    ApmPresent: u8 = 0,
    UpsPresent: u8 = 0,
    ThermalControl: u8 = 1,
    ProcessorThrottle: u8 = 1,
    ProcessorMinThrottle: u8 = 5,
    ProcessorMaxThrottle: u8 = 100,
    FastSystemS4: u8 = 0,
    Hiberboot: u8 = 0,
    WakeAlarmPresent: u8 = 0,
    AoAc: u8 = 0,
    DiskSpinDown: u8 = 1,
    HiberFileType: u8 = 0,
    AoAcConnectivitySupported: u8 = 0,
    spare3: [6]u8 = .{ 0, 0, 0, 0, 0, 0 },
    SystemBatteriesPresent: u8 = 0,
    BatteriesAreShortTerm: u8 = 0,
    BatteryScale: [3]BATTERY_REPORTING_SCALE = .{ .{}, .{}, .{} },
    AcOnLineWake: u32 = 4, // PowerSystemSleeping3
    SoftLidWake: u32 = 1,
    RtcWake: u32 = 4,
    MinDeviceWakeState: u32 = 4,
    DefaultLowLatencyWake: u32 = 4,
};

pub const SYSTEM_BATTERY_STATE = extern struct {
    AcOnLine: u8 = 1,
    BatteryPresent: u8 = 0,
    Charging: u8 = 0,
    Discharging: u8 = 0,
    Spare1: [3]u8 = .{ 0, 0, 0 },
    Tag: u8 = 0,
    MaxCapacity: u32 = 0,
    RemainingCapacity: u32 = 0,
    Rate: u32 = 0,
    EstimatedTime: u32 = 0xFFFFFFFF,
    DefaultAlert1: u32 = 0,
    DefaultAlert2: u32 = 0,
};

pub const PROCESSOR_POWER_INFORMATION = extern struct {
    Number: u32 = 0,
    MaxMhz: u32 = 3600,
    CurrentMhz: u32 = 3600,
    MhzLimit: u32 = 3600,
    MaxIdleState: u32 = 2,
    CurrentIdleState: u32 = 0,
};

pub const SYSTEM_POWER_INFORMATION = extern struct {
    MaxIdlenessAllowed: u32 = 50,
    Idleness: u32 = 10,
    TimeRemaining: u32 = 0,
    CoolingMode: u8 = 0,
};

const PowerValueEntry = struct {
    used: bool = false,
    scheme: Guid = GUID_TYPICAL_POWER_SAVINGS,
    subgroup: Guid = std.mem.zeroes(Guid),
    setting: Guid = std.mem.zeroes(Guid),
    ac_value: u32 = 0,
    dc_value: u32 = 0,
};

const PowerNotifySlot = struct {
    used: bool = false,
    flags: u32 = 0,
    recipient: ?*anyopaque = null,
    setting_guid: Guid = std.mem.zeroes(Guid),
};

var g_power_lock = SpinLock{};
var g_active_scheme_guid: Guid = GUID_TYPICAL_POWER_SAVINGS;
var g_active_legacy_scheme: u32 = 0;
var g_scheme_return_pool: [8]Guid = @splat(GUID_TYPICAL_POWER_SAVINGS);
var g_scheme_return_idx: u32 = 0;
var g_power_values: [32]PowerValueEntry = @splat(.{});
var g_power_notifies: [32]PowerNotifySlot = @splat(.{});
var g_global_pwr_policy_buf: [256]u8 = @splat(0);
var g_legacy_scheme_bufs: [4][256]u8 = @splat(@splat(0));
var g_proc_scheme_bufs: [4][256]u8 = @splat(@splat(0));

pub fn powerGetCapabilities(caps: ?*SYSTEM_POWER_CAPABILITIES) bool {
    const out = caps orelse return false;
    out.* = .{};
    return true;
}

pub fn powerCallNtInformation(
    info_level: i32,
    _: ?*const anyopaque,
    _: u32,
    out_buf: ?*anyopaque,
    out_len: u32,
) i32 {
    switch (info_level) {
        4 => { // SystemPowerCapabilities
            if (out_buf == null or out_len < @sizeOf(SYSTEM_POWER_CAPABILITIES)) return STATUS_BUFFER_TOO_SMALL;
            const p: *SYSTEM_POWER_CAPABILITIES = @ptrCast(@alignCast(out_buf.?));
            p.* = .{};
            return STATUS_SUCCESS;
        },
        5 => { // SystemBatteryState
            if (out_buf == null or out_len < @sizeOf(SYSTEM_BATTERY_STATE)) return STATUS_BUFFER_TOO_SMALL;
            const p: *SYSTEM_BATTERY_STATE = @ptrCast(@alignCast(out_buf.?));
            p.* = .{};
            return STATUS_SUCCESS;
        },
        11 => { // ProcessorInformation
            const elem_size = @sizeOf(PROCESSOR_POWER_INFORMATION);
            if (out_buf == null or out_len < elem_size) return STATUS_BUFFER_TOO_SMALL;
            const count = out_len / elem_size;
            const arr: [*]PROCESSOR_POWER_INFORMATION = @ptrCast(@alignCast(out_buf.?));
            for (0..count) |i| {
                arr[i] = .{ .Number = @intCast(i) };
            }
            return STATUS_SUCCESS;
        },
        12 => { // SystemPowerInformation
            if (out_buf == null or out_len < @sizeOf(SYSTEM_POWER_INFORMATION)) return STATUS_BUFFER_TOO_SMALL;
            const p: *SYSTEM_POWER_INFORMATION = @ptrCast(@alignCast(out_buf.?));
            p.* = .{};
            return STATUS_SUCCESS;
        },
        16 => { // SystemExecutionState
            if (out_buf == null or out_len < @sizeOf(u32)) return STATUS_BUFFER_TOO_SMALL;
            const p: *u32 = @ptrCast(@alignCast(out_buf.?));
            p.* = 0;
            return STATUS_SUCCESS;
        },
        0, 1, 8, 18, 19, 22 => {
            if (out_buf) |buf| {
                const bytes: [*]u8 = @ptrCast(buf);
                @memset(bytes[0..out_len], 0);
            }
            return STATUS_SUCCESS;
        },
        else => {
            if (out_buf) |buf| {
                const bytes: [*]u8 = @ptrCast(buf);
                @memset(bytes[0..out_len], 0);
            }
            return STATUS_SUCCESS;
        },
    }
}

pub fn powerGetActiveScheme(out_guid: ?*?*Guid) u32 {
    const out = out_guid orelse return ERROR_INVALID_PARAMETER;
    g_power_lock.lock();
    defer g_power_lock.unlock();
    const idx = g_scheme_return_idx % g_scheme_return_pool.len;
    g_scheme_return_idx +%= 1;
    g_scheme_return_pool[idx] = g_active_scheme_guid;
    out.* = &g_scheme_return_pool[idx];
    return ERROR_SUCCESS;
}

pub fn powerSetActiveScheme(scheme_guid: ?*const Guid) u32 {
    g_power_lock.lock();
    defer g_power_lock.unlock();
    if (scheme_guid) |g| {
        g_active_scheme_guid = g.*;
        if (g.eql(GUID_MAX_POWER_SAVINGS)) {
            g_active_legacy_scheme = 2;
        } else if (g.eql(GUID_MIN_POWER_SAVINGS)) {
            g_active_legacy_scheme = 1;
        } else {
            g_active_legacy_scheme = 0;
        }
    } else {
        g_active_scheme_guid = GUID_TYPICAL_POWER_SAVINGS;
        g_active_legacy_scheme = 0;
    }
    return ERROR_SUCCESS;
}

pub fn powerReadValue(
    is_ac: bool,
    scheme_guid: ?*const Guid,
    subgroup_guid: ?*const Guid,
    setting_guid: ?*const Guid,
    out_type: ?*u32,
    out_buf: ?[*]u8,
    buf_size: ?*u32,
) u32 {
    const sz = buf_size orelse return ERROR_INVALID_PARAMETER;
    const scheme = if (scheme_guid) |g| g.* else g_active_scheme_guid;
    const sub = if (subgroup_guid) |g| g.* else std.mem.zeroes(Guid);
    const set = if (setting_guid) |g| g.* else std.mem.zeroes(Guid);

    g_power_lock.lock();
    var val: u32 = if (is_ac) 100 else 50;
    for (g_power_values) |entry| {
        if (entry.used and entry.scheme.eql(scheme) and entry.subgroup.eql(sub) and entry.setting.eql(set)) {
            val = if (is_ac) entry.ac_value else entry.dc_value;
            break;
        }
    }
    g_power_lock.unlock();

    if (out_type) |t| t.* = 4; // REG_DWORD
    if (out_buf == null or sz.* < @sizeOf(u32)) {
        sz.* = @sizeOf(u32);
        return if (out_buf == null) ERROR_SUCCESS else ERROR_MORE_DATA;
    }
    const bytes = std.mem.asBytes(&val);
    @memcpy(out_buf.?[0..4], bytes);
    sz.* = 4;
    return ERROR_SUCCESS;
}

pub fn powerWriteValueIndex(
    is_ac: bool,
    scheme_guid: ?*const Guid,
    subgroup_guid: ?*const Guid,
    setting_guid: ?*const Guid,
    val: u32,
) u32 {
    const scheme = if (scheme_guid) |g| g.* else g_active_scheme_guid;
    const sub = if (subgroup_guid) |g| g.* else std.mem.zeroes(Guid);
    const set = if (setting_guid) |g| g.* else std.mem.zeroes(Guid);

    g_power_lock.lock();
    defer g_power_lock.unlock();
    for (&g_power_values) |*entry| {
        if (entry.used and entry.scheme.eql(scheme) and entry.subgroup.eql(sub) and entry.setting.eql(set)) {
            if (is_ac) entry.ac_value = val else entry.dc_value = val;
            return ERROR_SUCCESS;
        }
    }
    for (&g_power_values) |*entry| {
        if (!entry.used) {
            entry.* = .{
                .used = true,
                .scheme = scheme,
                .subgroup = sub,
                .setting = set,
                .ac_value = if (is_ac) val else 100,
                .dc_value = if (is_ac) 50 else val,
            };
            return ERROR_SUCCESS;
        }
    }
    return ERROR_NOT_ENOUGH_MEMORY;
}

pub fn powerReadFriendlyName(
    scheme_guid: ?*const Guid,
    out_buf: ?[*]u8,
    buf_size: ?*u32,
) u32 {
    const sz = buf_size orelse return ERROR_INVALID_PARAMETER;
    const name: []const u8 = if (scheme_guid) |g| blk: {
        if (g.eql(GUID_MAX_POWER_SAVINGS)) break :blk "Power saver";
        if (g.eql(GUID_MIN_POWER_SAVINGS)) break :blk "High performance";
        break :blk "Balanced";
    } else "Balanced";

    const req_bytes: u32 = @intCast((name.len + 1) * 2);
    if (out_buf == null or sz.* < req_bytes) {
        sz.* = req_bytes;
        return if (out_buf == null) ERROR_SUCCESS else ERROR_MORE_DATA;
    }
    const wdst: [*]u16 = @ptrCast(@alignCast(out_buf.?));
    for (name, 0..) |c, i| wdst[i] = c;
    wdst[name.len] = 0;
    sz.* = req_bytes;
    return ERROR_SUCCESS;
}

pub fn powerEnumerate(
    index: u32,
    out_buf: ?[*]u8,
    buf_size: ?*u32,
) u32 {
    const schemes = [_]Guid{
        GUID_TYPICAL_POWER_SAVINGS,
        GUID_MIN_POWER_SAVINGS,
        GUID_MAX_POWER_SAVINGS,
    };
    if (index >= schemes.len) return ERROR_NO_MORE_ITEMS;
    const sz = buf_size orelse return ERROR_INVALID_PARAMETER;
    const req: u32 = @sizeOf(Guid);
    if (out_buf == null or sz.* < req) {
        sz.* = req;
        return if (out_buf == null) ERROR_SUCCESS else ERROR_MORE_DATA;
    }
    const g = schemes[index];
    @memcpy(out_buf.?[0..req], std.mem.asBytes(&g));
    sz.* = req;
    return ERROR_SUCCESS;
}

pub fn powerRegisterNotification(
    flags: u32,
    recipient: ?*anyopaque,
    setting_guid: ?*const Guid,
    out_handle: ?*?*anyopaque,
) u32 {
    const out = out_handle orelse return ERROR_INVALID_PARAMETER;
    g_power_lock.lock();
    defer g_power_lock.unlock();
    for (&g_power_notifies, 0..) |*slot, i| {
        if (!slot.used) {
            slot.* = .{
                .used = true,
                .flags = flags,
                .recipient = recipient,
                .setting_guid = if (setting_guid) |g| g.* else std.mem.zeroes(Guid),
            };
            out.* = @ptrFromInt(0x50570001 + i);
            return ERROR_SUCCESS;
        }
    }
    return ERROR_NOT_ENOUGH_MEMORY;
}

pub fn powerUnregisterNotification(handle: ?*anyopaque) u32 {
    const h = @intFromPtr(handle orelse return ERROR_INVALID_HANDLE);
    if (h < 0x50570001 or h >= 0x50570001 + g_power_notifies.len) return ERROR_INVALID_HANDLE;
    const idx = h - 0x50570001;
    g_power_lock.lock();
    defer g_power_lock.unlock();
    if (!g_power_notifies[idx].used) return ERROR_INVALID_HANDLE;
    g_power_notifies[idx].used = false;
    return ERROR_SUCCESS;
}

pub fn powerGetActiveLegacyScheme(out_id: ?*u32) bool {
    const p = out_id orelse return false;
    g_power_lock.lock();
    defer g_power_lock.unlock();
    p.* = g_active_legacy_scheme;
    return true;
}

pub fn powerSetActiveLegacyScheme(id: u32) bool {
    g_power_lock.lock();
    defer g_power_lock.unlock();
    g_active_legacy_scheme = id;
    g_active_scheme_guid = switch (id) {
        1 => GUID_MIN_POWER_SAVINGS,
        2 => GUID_MAX_POWER_SAVINGS,
        else => GUID_TYPICAL_POWER_SAVINGS,
    };
    return true;
}

pub fn powerReadGlobalPolicy(dst: ?*anyopaque) bool {
    const p = dst orelse return false;
    g_power_lock.lock();
    defer g_power_lock.unlock();
    const out: [*]u8 = @ptrCast(p);
    @memcpy(out[0..176], g_global_pwr_policy_buf[0..176]);
    return true;
}

pub fn powerWriteGlobalPolicy(src: ?*const anyopaque) bool {
    const p = src orelse return false;
    g_power_lock.lock();
    defer g_power_lock.unlock();
    const inp: [*]const u8 = @ptrCast(p);
    @memcpy(g_global_pwr_policy_buf[0..176], inp[0..176]);
    return true;
}

pub fn powerReadLegacyScheme(id: u32, dst: ?*anyopaque) bool {
    const p = dst orelse return false;
    const slot = id % g_legacy_scheme_bufs.len;
    g_power_lock.lock();
    defer g_power_lock.unlock();
    const out: [*]u8 = @ptrCast(p);
    @memcpy(out[0..168], g_legacy_scheme_bufs[slot][0..168]);
    return true;
}

pub fn powerWriteLegacyScheme(id: u32, src: ?*const anyopaque) bool {
    const p = src orelse return false;
    const slot = id % g_legacy_scheme_bufs.len;
    g_power_lock.lock();
    defer g_power_lock.unlock();
    const inp: [*]const u8 = @ptrCast(p);
    @memcpy(g_legacy_scheme_bufs[slot][0..168], inp[0..168]);
    return true;
}

pub fn powerReadProcScheme(id: u32, dst: ?*anyopaque) bool {
    const p = dst orelse return false;
    const slot = id % g_proc_scheme_bufs.len;
    g_power_lock.lock();
    defer g_power_lock.unlock();
    const out: [*]u8 = @ptrCast(p);
    @memcpy(out[0..128], g_proc_scheme_bufs[slot][0..128]);
    return true;
}

pub fn powerWriteProcScheme(id: u32, src: ?*const anyopaque) bool {
    const p = src orelse return false;
    const slot = id % g_proc_scheme_bufs.len;
    g_power_lock.lock();
    defer g_power_lock.unlock();
    const inp: [*]const u8 = @ptrCast(p);
    @memcpy(g_proc_scheme_bufs[slot][0..128], inp[0..128]);
    return true;
}

// ============================================================================
// 2. Restart Manager Engine (rstrtmgr.dll)
// ============================================================================

pub const FILETIME = extern struct {
    dwLowDateTime: u32 = 0,
    dwHighDateTime: u32 = 0,
};

pub const RM_UNIQUE_PROCESS = extern struct {
    dwProcessId: u32 = 0,
    ProcessStartTime: FILETIME = .{},
};

pub const RM_PROCESS_INFO = extern struct {
    Process: RM_UNIQUE_PROCESS = .{},
    strAppName: [256]u16 = @splat(0),
    strServiceShortName: [64]u16 = @splat(0),
    ApplicationType: u32 = 0,
    AppStatus: u32 = 1, // RmStatusRunning
    TSSessionId: u32 = 1,
    bRestartable: i32 = 1,
};

const RmSession = struct {
    used: bool = false,
    handle: u32 = 0,
    key: [36]u16 = @splat(0),
    file_count: u32 = 0,
    proc_count: u32 = 0,
    svc_count: u32 = 0,
    filter_count: u32 = 0,
    shutdown_called: bool = false,
    restarted_called: bool = false,
    procs: [16]RM_UNIQUE_PROCESS = @splat(.{}),
};

var g_rm_lock = SpinLock{};
var g_rm_sessions: [16]RmSession = @splat(.{});
var g_rm_next_handle: u32 = 1;

fn writeHexU32W(dst: []u16, val: u32) void {
    const hex = "0123456789ABCDEF";
    var i: usize = 0;
    while (i < 8 and i < dst.len) : (i += 1) {
        const shift: u5 = @intCast((7 - i) * 4);
        dst[i] = hex[(val >> shift) & 0xF];
    }
}

pub fn rmStartSession(p_handle: ?*u32, flags: u32, str_key: ?[*]u16) u32 {
    if (flags != 0) return ERROR_INVALID_PARAMETER;
    const out_h = p_handle orelse return ERROR_INVALID_PARAMETER;
    const out_key = str_key orelse return ERROR_INVALID_PARAMETER;

    g_rm_lock.lock();
    defer g_rm_lock.unlock();
    for (&g_rm_sessions, 0..) |*s, i| {
        if (!s.used) {
            const h = g_rm_next_handle;
            g_rm_next_handle +%= 1;
            if (g_rm_next_handle == 0) g_rm_next_handle = 1;
            s.* = .{ .used = true, .handle = h };
            // Generate 32-char hex session key + NUL
            writeHexU32W(s.key[0..8], 0x564F444B); // VODK
            writeHexU32W(s.key[8..16], h);
            writeHexU32W(s.key[16..24], @intCast(i + 0x1000));
            writeHexU32W(s.key[24..32], 0x524D3842);
            s.key[32] = 0;
            @memcpy(out_key[0..33], s.key[0..33]);
            out_h.* = h;
            return ERROR_SUCCESS;
        }
    }
    return ERROR_NOT_ENOUGH_MEMORY;
}

pub fn rmJoinSession(p_handle: ?*u32, str_key: ?[*:0]const u16) u32 {
    const out_h = p_handle orelse return ERROR_INVALID_PARAMETER;
    const key = str_key orelse return ERROR_INVALID_PARAMETER;
    const klen = utf16.lenW(key);

    g_rm_lock.lock();
    defer g_rm_lock.unlock();
    for (g_rm_sessions) |s| {
        if (s.used) {
            const slen = utf16.lenW(@ptrCast(&s.key));
            if (slen == klen and std.mem.eql(u16, s.key[0..slen], key[0..klen])) {
                out_h.* = s.handle;
                return ERROR_SUCCESS;
            }
        }
    }
    return ERROR_INVALID_HANDLE;
}

pub fn rmEndSession(handle: u32) u32 {
    g_rm_lock.lock();
    defer g_rm_lock.unlock();
    for (&g_rm_sessions) |*s| {
        if (s.used and s.handle == handle) {
            s.used = false;
            return ERROR_SUCCESS;
        }
    }
    return ERROR_INVALID_HANDLE;
}

pub fn rmRegisterResources(
    handle: u32,
    n_files: u32,
    rgs_files: ?[*]const ?[*:0]const u16,
    n_procs: u32,
    rg_procs: ?[*]const RM_UNIQUE_PROCESS,
    n_svcs: u32,
    rgs_svcs: ?[*]const ?[*:0]const u16,
) u32 {
    if (n_files > 0 and rgs_files == null) return ERROR_INVALID_PARAMETER;
    if (n_procs > 0 and rg_procs == null) return ERROR_INVALID_PARAMETER;
    if (n_svcs > 0 and rgs_svcs == null) return ERROR_INVALID_PARAMETER;

    g_rm_lock.lock();
    defer g_rm_lock.unlock();
    for (&g_rm_sessions) |*s| {
        if (s.used and s.handle == handle) {
            s.file_count +|= n_files;
            s.svc_count +|= n_svcs;
            if (n_procs > 0) {
                const procs = rg_procs.?;
                for (0..n_procs) |i| {
                    if (s.proc_count < s.procs.len) {
                        s.procs[s.proc_count] = procs[i];
                        s.proc_count += 1;
                    }
                }
            }
            return ERROR_SUCCESS;
        }
    }
    return ERROR_INVALID_HANDLE;
}

pub fn rmGetList(
    handle: u32,
    pn_proc_info_needed: ?*u32,
    pn_proc_info: ?*u32,
    rg_affected_apps: ?[*]RM_PROCESS_INFO,
    lpdw_reboot_reasons: ?*u32,
) u32 {
    const needed = pn_proc_info_needed orelse return ERROR_INVALID_PARAMETER;
    const count_ptr = pn_proc_info orelse return ERROR_INVALID_PARAMETER;
    if (lpdw_reboot_reasons) |r| r.* = 0; // RmRebootReasonNone

    g_rm_lock.lock();
    defer g_rm_lock.unlock();
    for (g_rm_sessions) |s| {
        if (s.used and s.handle == handle) {
            needed.* = s.proc_count;
            if (s.proc_count == 0) {
                count_ptr.* = 0;
                return ERROR_SUCCESS;
            }
            if (rg_affected_apps == null or count_ptr.* < s.proc_count) {
                count_ptr.* = 0;
                return ERROR_MORE_DATA;
            }
            const out = rg_affected_apps.?;
            for (0..s.proc_count) |i| {
                out[i] = .{
                    .Process = s.procs[i],
                    .ApplicationType = 3, // RmOtherWindow
                    .AppStatus = if (s.shutdown_called and !s.restarted_called) 2 else 1,
                    .TSSessionId = 1,
                    .bRestartable = 1,
                };
                _ = copyAsciiToUtf16Z(&out[i].strAppName, "Registered Process");
            }
            count_ptr.* = s.proc_count;
            return ERROR_SUCCESS;
        }
    }
    return ERROR_INVALID_HANDLE;
}

pub fn rmShutdown(handle: u32, _: u32, status_cb: ?*const fn (u32) callconv(win_cc) void) u32 {
    g_rm_lock.lock();
    var found = false;
    for (&g_rm_sessions) |*s| {
        if (s.used and s.handle == handle) {
            s.shutdown_called = true;
            s.restarted_called = false;
            found = true;
            break;
        }
    }
    g_rm_lock.unlock();
    if (!found) return ERROR_INVALID_HANDLE;
    if (status_cb) |cb| cb(100);
    return ERROR_SUCCESS;
}

pub fn rmRestart(handle: u32, _: u32, status_cb: ?*const fn (u32) callconv(win_cc) void) u32 {
    g_rm_lock.lock();
    var found = false;
    for (&g_rm_sessions) |*s| {
        if (s.used and s.handle == handle) {
            s.restarted_called = true;
            found = true;
            break;
        }
    }
    g_rm_lock.unlock();
    if (!found) return ERROR_INVALID_HANDLE;
    if (status_cb) |cb| cb(100);
    return ERROR_SUCCESS;
}

pub fn rmModifyFilter(handle: u32, add: bool) u32 {
    g_rm_lock.lock();
    defer g_rm_lock.unlock();
    for (&g_rm_sessions) |*s| {
        if (s.used and s.handle == handle) {
            if (add) s.filter_count +|= 1 else s.filter_count -|= 1;
            return ERROR_SUCCESS;
        }
    }
    return ERROR_INVALID_HANDLE;
}

// ============================================================================
// 3. User Environment, Branding, AppHelp, MLang, Licensing & SFC
// ============================================================================

const EnvBlockSlot = struct {
    used: bool = false,
    data: [1024]u16 = @splat(0),
};

var g_env_lock = SpinLock{};
var g_env_blocks: [16]EnvBlockSlot = @splat(.{});

const EnvPair = struct {
    k: []const u8,
    v: []const u8,
};

pub const DEFAULT_ENV_VARS = [_]EnvPair{
    .{ .k = "ALLUSERSPROFILE", .v = "C:\\ProgramData" },
    .{ .k = "APPDATA", .v = "C:\\Users\\Vodka\\AppData\\Roaming" },
    .{ .k = "COMPUTERNAME", .v = "VODKA" },
    .{ .k = "HOMEDRIVE", .v = "C:" },
    .{ .k = "HOMEPATH", .v = "\\Users\\Vodka" },
    .{ .k = "LOCALAPPDATA", .v = "C:\\Users\\Vodka\\AppData\\Local" },
    .{ .k = "OS", .v = "Windows_NT" },
    .{ .k = "PROGRAMDATA", .v = "C:\\ProgramData" },
    .{ .k = "PROGRAMFILES", .v = "C:\\Program Files" },
    .{ .k = "SYSTEMDRIVE", .v = "C:" },
    .{ .k = "SYSTEMROOT", .v = "C:\\Windows" },
    .{ .k = "TEMP", .v = "C:\\Users\\Vodka\\AppData\\Local\\Temp" },
    .{ .k = "TMP", .v = "C:\\Users\\Vodka\\AppData\\Local\\Temp" },
    .{ .k = "USERDOMAIN", .v = "VODKA" },
    .{ .k = "USERNAME", .v = "Vodka" },
    .{ .k = "USERPROFILE", .v = "C:\\Users\\Vodka" },
    .{ .k = "WINDIR", .v = "C:\\Windows" },
};

pub fn userenvCreateBlock(out_env: ?*?*anyopaque) bool {
    const out = out_env orelse return false;
    g_env_lock.lock();
    defer g_env_lock.unlock();
    for (&g_env_blocks) |*slot| {
        if (!slot.used) {
            slot.used = true;
            var pos: usize = 0;
            for (DEFAULT_ENV_VARS) |kv| {
                const entry_len = kv.k.len + 1 + kv.v.len + 1;
                if (pos + entry_len + 1 >= slot.data.len) break;
                for (kv.k) |c| {
                    slot.data[pos] = c;
                    pos += 1;
                }
                slot.data[pos] = '=';
                pos += 1;
                for (kv.v) |c| {
                    slot.data[pos] = c;
                    pos += 1;
                }
                slot.data[pos] = 0;
                pos += 1;
            }
            slot.data[pos] = 0;
            out.* = &slot.data[0];
            return true;
        }
    }
    return false;
}

pub fn userenvDestroyBlock(env_ptr: ?*anyopaque) bool {
    const p = env_ptr orelse return false;
    const addr = @intFromPtr(p);
    g_env_lock.lock();
    defer g_env_lock.unlock();
    for (&g_env_blocks) |*slot| {
        if (slot.used and @intFromPtr(&slot.data[0]) == addr) {
            slot.used = false;
            return true;
        }
    }
    return false;
}

fn lookupEnvVarA(name: []const u8) ?[]const u8 {
    for (DEFAULT_ENV_VARS) |kv| {
        if (utf16.eqlAsciiIgnoreCase(kv.k, name)) return kv.v;
    }
    return null;
}

pub fn userenvExpandA(src_ptr: ?[*:0]const u8, dst_ptr: ?[*]u8, dst_size: u32) bool {
    const src_z = src_ptr orelse return false;
    const dst = dst_ptr orelse return false;
    if (dst_size == 0) return false;
    const src = src_z[0..utf16.lenA(src_z)];
    var out_i: usize = 0;
    var i: usize = 0;
    const max_out: usize = dst_size - 1;
    while (i < src.len and out_i < max_out) {
        if (src[i] == '%') {
            var end = i + 1;
            while (end < src.len and src[end] != '%') : (end += 1) {}
            if (end < src.len and end > i + 1) {
                if (lookupEnvVarA(src[i + 1 .. end])) |val| {
                    const n = @min(val.len, max_out - out_i);
                    @memcpy(dst[out_i .. out_i + n], val[0..n]);
                    out_i += n;
                    i = end + 1;
                    continue;
                }
            }
        }
        dst[out_i] = src[i];
        out_i += 1;
        i += 1;
    }
    dst[out_i] = 0;
    return true;
}

pub fn userenvExpandW(src_ptr: ?[*:0]const u16, dst_ptr: ?[*]u16, dst_size: u32) bool {
    const src_z = src_ptr orelse return false;
    const dst = dst_ptr orelse return false;
    if (dst_size == 0) return false;
    const src = src_z[0..utf16.lenW(src_z)];
    var out_i: usize = 0;
    var i: usize = 0;
    const max_out: usize = dst_size - 1;
    var name_buf: [64]u8 = undefined;
    while (i < src.len and out_i < max_out) {
        if (src[i] == '%') {
            var end = i + 1;
            while (end < src.len and src[end] != '%') : (end += 1) {}
            if (end < src.len and end > i + 1 and (end - i - 1) <= name_buf.len) {
                const nlen = end - i - 1;
                var ok = true;
                for (0..nlen) |k| {
                    if (src[i + 1 + k] >= 0x80) {
                        ok = false;
                        break;
                    }
                    name_buf[k] = @truncate(src[i + 1 + k]);
                }
                if (ok) {
                    if (lookupEnvVarA(name_buf[0..nlen])) |val| {
                        const n = @min(val.len, max_out - out_i);
                        for (0..n) |k| dst[out_i + k] = val[k];
                        out_i += n;
                        i = end + 1;
                        continue;
                    }
                }
            }
        }
        dst[out_i] = src[i];
        out_i += 1;
        i += 1;
    }
    dst[out_i] = 0;
    return true;
}

// --- Branding (winbrand.dll) ---
var g_brand_lock = SpinLock{};
var g_brand_pool: [8][256]u16 = @splat(@splat(0));
var g_brand_idx: u32 = 0;

pub fn brandingFormatString(fmt_ptr: ?[*:0]const u16) ?[*:0]u16 {
    const fmt_z = fmt_ptr orelse return null;
    const fmt = fmt_z[0..utf16.lenW(fmt_z)];
    g_brand_lock.lock();
    defer g_brand_lock.unlock();
    const slot = g_brand_idx % g_brand_pool.len;
    g_brand_idx +%= 1;
    var dst = &g_brand_pool[slot];
    var out_i: usize = 0;
    var i: usize = 0;
    const max_out = dst.len - 1;

    const BrandToken = struct { tok: []const u8, rep: []const u8 };
    const tokens = [_]BrandToken{
        .{ .tok = "%WINDOWS_LONG%", .rep = "Windows 10 Pro" },
        .{ .tok = "%WINDOWS_SHORT%", .rep = "Windows" },
        .{ .tok = "%WINDOWS_PRODUCT%", .rep = "Windows 10" },
        .{ .tok = "%WINDOWS_GENERIC%", .rep = "Windows" },
        .{ .tok = "%MICROSOFT_COMPANYNAME%", .rep = "Microsoft Corporation" },
        .{ .tok = "%WINDOWS_COPYRIGHT%", .rep = "Copyright (c) Microsoft Corporation" },
    };

    while (i < fmt.len and out_i < max_out) {
        if (fmt[i] == '%') {
            var matched = false;
            for (tokens) |t| {
                if (i + t.tok.len <= fmt.len and utf16.eqlUtf16IgnoreCaseAscii(fmt[i .. i + t.tok.len], t.tok)) {
                    const n = @min(t.rep.len, max_out - out_i);
                    for (0..n) |k| dst[out_i + k] = t.rep[k];
                    out_i += n;
                    i += t.tok.len;
                    matched = true;
                    break;
                }
            }
            if (matched) continue;
        }
        dst[out_i] = fmt[i];
        out_i += 1;
        i += 1;
    }
    dst[out_i] = 0;
    return @ptrCast(&dst[0]);
}

// --- AppHelp SDB Pool (apphelp.dll) ---
const SdbSlot = struct {
    used: bool = false,
    flags: u32 = 0,
    path: [128]u16 = @splat(0),
};

var g_sdb_lock = SpinLock{};
var g_sdb_slots: [16]SdbSlot = @splat(.{});
var g_perm_layer_buf: [256]u16 = @splat(0);

pub fn sdbInitDatabase(flags: u32, path: ?[*:0]const u16) ?*anyopaque {
    g_sdb_lock.lock();
    defer g_sdb_lock.unlock();
    for (&g_sdb_slots, 0..) |*s, i| {
        if (!s.used) {
            s.* = .{ .used = true, .flags = flags };
            if (path) |p| _ = copyUtf16Z(&s.path, p[0..utf16.lenW(p)]);
            return @ptrFromInt(0x53440001 + i);
        }
    }
    return null;
}

pub fn sdbReleaseDatabase(handle: ?*anyopaque) void {
    const h = @intFromPtr(handle orelse return);
    if (h < 0x53440001 or h >= 0x53440001 + g_sdb_slots.len) return;
    g_sdb_lock.lock();
    defer g_sdb_lock.unlock();
    g_sdb_slots[h - 0x53440001].used = false;
}

pub fn sdbIsValid(handle: ?*anyopaque) bool {
    const h = @intFromPtr(handle orelse return false);
    if (h < 0x53440001 or h >= 0x53440001 + g_sdb_slots.len) return false;
    g_sdb_lock.lock();
    defer g_sdb_lock.unlock();
    return g_sdb_slots[h - 0x53440001].used;
}

pub fn sdbSetPermLayer(layers: ?[*:0]const u16) bool {
    g_sdb_lock.lock();
    defer g_sdb_lock.unlock();
    if (layers) |l| {
        _ = copyUtf16Z(&g_perm_layer_buf, l[0..utf16.lenW(l)]);
    } else {
        g_perm_layer_buf[0] = 0;
    }
    return true;
}

pub fn sdbGetPermLayer(dst: ?[*]u16, size_bytes: ?*u32) bool {
    const sz = size_bytes orelse return false;
    g_sdb_lock.lock();
    defer g_sdb_lock.unlock();
    const len = utf16.lenW(@ptrCast(&g_perm_layer_buf));
    const req: u32 = @intCast((len + 1) * 2);
    if (dst == null or sz.* < req) {
        sz.* = req;
        return false;
    }
    @memcpy(dst.?[0 .. len + 1], g_perm_layer_buf[0 .. len + 1]);
    sz.* = req;
    return true;
}

// --- MLang Locale & CodePage Engine + IMultiLanguage2 COM (mlang.dll) ---
pub const CLSID_CMultiLanguage = Guid{
    .data1 = 0x275C23E2,
    .data2 = 0x3747,
    .data3 = 0x11D0,
    .data4 = .{ 0x9F, 0xEA, 0x00, 0xAA, 0x00, 0x3F, 0x86, 0x46 },
};
pub const IID_IMultiLanguage = Guid{
    .data1 = 0x275C23E1,
    .data2 = 0x3747,
    .data3 = 0x11D0,
    .data4 = .{ 0x9F, 0xEA, 0x00, 0xAA, 0x00, 0x3F, 0x86, 0x46 },
};
pub const IID_IMultiLanguage2 = Guid{
    .data1 = 0xDCCFC164,
    .data2 = 0x2B38,
    .data3 = 0x11D2,
    .data4 = .{ 0xB7, 0xEC, 0x00, 0xC0, 0x4F, 0x8F, 0x5D, 0x9A },
};
pub const IID_IMLangFontLink = Guid{
    .data1 = 0x359F3441,
    .data2 = 0xBD4A,
    .data3 = 0x11D0,
    .data4 = .{ 0xB1, 0x88, 0x00, 0xAA, 0x00, 0x38, 0xC9, 0x69 },
};
pub const IID_IMLangFontLink2 = Guid{
    .data1 = 0xDCCFC162,
    .data2 = 0x2B38,
    .data3 = 0x11D2,
    .data4 = .{ 0xB7, 0xEC, 0x00, 0xC0, 0x4F, 0x8F, 0x5D, 0x9A },
};

const RfcLcidEntry = struct {
    lcid: u32,
    tag: []const u8,
};

const RFC1766_TABLE = [_]RfcLcidEntry{
    .{ .lcid = 0x0409, .tag = "en-us" },
    .{ .lcid = 0x0809, .tag = "en-gb" },
    .{ .lcid = 0x0009, .tag = "en" },
    .{ .lcid = 0x040C, .tag = "fr-fr" },
    .{ .lcid = 0x000C, .tag = "fr" },
    .{ .lcid = 0x0407, .tag = "de-de" },
    .{ .lcid = 0x0007, .tag = "de" },
    .{ .lcid = 0x0C0A, .tag = "es-es" },
    .{ .lcid = 0x040A, .tag = "es-es" },
    .{ .lcid = 0x000A, .tag = "es" },
    .{ .lcid = 0x0410, .tag = "it-it" },
    .{ .lcid = 0x0411, .tag = "ja-jp" },
    .{ .lcid = 0x0011, .tag = "ja" },
    .{ .lcid = 0x0412, .tag = "ko-kr" },
    .{ .lcid = 0x0012, .tag = "ko" },
    .{ .lcid = 0x0804, .tag = "zh-cn" },
    .{ .lcid = 0x0404, .tag = "zh-tw" },
    .{ .lcid = 0x0419, .tag = "ru-ru" },
    .{ .lcid = 0x0416, .tag = "pt-br" },
    .{ .lcid = 0x0816, .tag = "pt-pt" },
    .{ .lcid = 0x0413, .tag = "nl-nl" },
    .{ .lcid = 0x0415, .tag = "pl-pl" },
    .{ .lcid = 0x041D, .tag = "sv-se" },
    .{ .lcid = 0x041F, .tag = "tr-tr" },
    .{ .lcid = 0x0401, .tag = "ar-sa" },
    .{ .lcid = 0x040D, .tag = "he-il" },
    .{ .lcid = 0x0405, .tag = "cs-cz" },
    .{ .lcid = 0x0406, .tag = "da-dk" },
    .{ .lcid = 0x040B, .tag = "fi-fi" },
    .{ .lcid = 0x0408, .tag = "el-gr" },
    .{ .lcid = 0x040E, .tag = "hu-hu" },
    .{ .lcid = 0x0414, .tag = "nb-no" },
    .{ .lcid = 0x0422, .tag = "uk-ua" },
    .{ .lcid = 0x042A, .tag = "vi-vn" },
    .{ .lcid = 0x041E, .tag = "th-th" },
};

pub fn mlangLcidToRfc1766A(lcid: u32, dst: ?[*]u8, nchar: i32) i32 {
    const out = dst orelse return E_INVALIDARG;
    if (nchar <= 0) return E_INVALIDARG;
    for (RFC1766_TABLE) |e| {
        if (e.lcid == lcid) {
            _ = copyAsciiZ(out[0..@intCast(nchar)], e.tag);
            return S_OK;
        }
    }
    // Primary lang match
    const primary = lcid & 0x3FF;
    for (RFC1766_TABLE) |e| {
        if ((e.lcid & 0x3FF) == primary) {
            _ = copyAsciiZ(out[0..@intCast(nchar)], e.tag);
            return S_OK;
        }
    }
    return E_FAIL;
}

pub fn mlangLcidToRfc1766W(lcid: u32, dst: ?[*]u16, nchar: i32) i32 {
    const out = dst orelse return E_INVALIDARG;
    if (nchar <= 0) return E_INVALIDARG;
    for (RFC1766_TABLE) |e| {
        if (e.lcid == lcid) {
            _ = copyAsciiToUtf16Z(out[0..@intCast(nchar)], e.tag);
            return S_OK;
        }
    }
    const primary = lcid & 0x3FF;
    for (RFC1766_TABLE) |e| {
        if ((e.lcid & 0x3FF) == primary) {
            _ = copyAsciiToUtf16Z(out[0..@intCast(nchar)], e.tag);
            return S_OK;
        }
    }
    return E_FAIL;
}

pub fn mlangRfc1766ToLcidA(out_lcid: ?*u32, rfc: ?[*:0]const u8) i32 {
    const out = out_lcid orelse return E_INVALIDARG;
    const s = rfc orelse return E_INVALIDARG;
    const slice = s[0..utf16.lenA(s)];
    for (RFC1766_TABLE) |e| {
        if (utf16.eqlAsciiIgnoreCase(slice, e.tag)) {
            out.* = e.lcid;
            return S_OK;
        }
    }
    return E_FAIL;
}

pub fn mlangRfc1766ToLcidW(out_lcid: ?*u32, rfc: ?[*:0]const u16) i32 {
    const out = out_lcid orelse return E_INVALIDARG;
    const s = rfc orelse return E_INVALIDARG;
    const slice = s[0..utf16.lenW(s)];
    for (RFC1766_TABLE) |e| {
        if (utf16.eqlUtf16IgnoreCaseAscii(slice, e.tag)) {
            out.* = e.lcid;
            return S_OK;
        }
    }
    return E_FAIL;
}

pub fn mlangMultiByteToUnicode(
    mode: ?*u32,
    encoding: u32,
    src_ptr: ?[*]const u8,
    src_size_ptr: ?*i32,
    dst_ptr: ?[*]u16,
    dst_size_ptr: ?*i32,
) i32 {
    if (mode) |m| m.* = 0;
    const src = src_ptr orelse return E_INVALIDARG;
    const dst_sz_p = dst_size_ptr orelse return E_INVALIDARG;
    const src_len: usize = if (src_size_ptr) |p| blk: {
        if (p.* < 0) {
            var n: usize = 0;
            while (src[n] != 0) : (n += 1) {}
            p.* = @intCast(n);
            break :blk n;
        }
        break :blk @intCast(p.*);
    } else 0;

    if (encoding == 65001) {
        // UTF-8 -> UTF-16LE
        var out_len: usize = 0;
        var i: usize = 0;
        const max_dst: usize = if (dst_ptr != null and dst_sz_p.* > 0) @intCast(dst_sz_p.*) else std.math.maxInt(usize);
        while (i < src_len) {
            const b0 = src[i];
            var cp: u21 = 0xFFFD;
            var adv: usize = 1;
            if (b0 < 0x80) {
                cp = b0;
            } else if ((b0 & 0xE0) == 0xC0 and i + 1 < src_len) {
                cp = (@as(u21, b0 & 0x1F) << 6) | @as(u21, src[i + 1] & 0x3F);
                adv = 2;
            } else if ((b0 & 0xF0) == 0xE0 and i + 2 < src_len) {
                cp = (@as(u21, b0 & 0x0F) << 12) | (@as(u21, src[i + 1] & 0x3F) << 6) | @as(u21, src[i + 2] & 0x3F);
                adv = 3;
            } else if ((b0 & 0xF8) == 0xF0 and i + 3 < src_len) {
                cp = (@as(u21, b0 & 0x07) << 18) | (@as(u21, src[i + 1] & 0x3F) << 12) | (@as(u21, src[i + 2] & 0x3F) << 6) | @as(u21, src[i + 3] & 0x3F);
                adv = 4;
            }
            if (cp < 0x10000) {
                if (dst_ptr) |d| {
                    if (out_len >= max_dst) break;
                    d[out_len] = @intCast(cp);
                }
                out_len += 1;
            } else {
                const sub = cp - 0x10000;
                if (dst_ptr) |d| {
                    if (out_len + 1 >= max_dst) break;
                    d[out_len] = @intCast(0xD800 + (sub >> 10));
                    d[out_len + 1] = @intCast(0xDC00 + (sub & 0x3FF));
                }
                out_len += 2;
            }
            i += adv;
        }
        if (src_size_ptr) |p| p.* = @intCast(i);
        dst_sz_p.* = @intCast(out_len);
        return S_OK;
    }

    // Single-byte codepages (ASCII, ISO-8859-1, CP1252, etc.)
    const count = if (dst_ptr != null and dst_sz_p.* >= 0) @min(src_len, @as(usize, @intCast(dst_sz_p.*))) else src_len;
    if (dst_ptr) |d| {
        for (0..count) |i| d[i] = src[i];
    }
    if (src_size_ptr) |p| p.* = @intCast(count);
    dst_sz_p.* = @intCast(count);
    return S_OK;
}

pub fn mlangUnicodeToMultiByte(
    mode: ?*u32,
    encoding: u32,
    src_ptr: ?[*]const u16,
    src_size_ptr: ?*i32,
    dst_ptr: ?[*]u8,
    dst_size_ptr: ?*i32,
) i32 {
    if (mode) |m| m.* = 0;
    const src = src_ptr orelse return E_INVALIDARG;
    const dst_sz_p = dst_size_ptr orelse return E_INVALIDARG;
    const src_len: usize = if (src_size_ptr) |p| blk: {
        if (p.* < 0) {
            var n: usize = 0;
            while (src[n] != 0) : (n += 1) {}
            p.* = @intCast(n);
            break :blk n;
        }
        break :blk @intCast(p.*);
    } else 0;

    if (encoding == 65001) {
        var out_len: usize = 0;
        var i: usize = 0;
        const max_dst: usize = if (dst_ptr != null and dst_sz_p.* > 0) @intCast(dst_sz_p.*) else std.math.maxInt(usize);
        while (i < src_len) {
            var cp: u21 = src[i];
            var adv: usize = 1;
            if (cp >= 0xD800 and cp <= 0xDBFF and i + 1 < src_len and src[i + 1] >= 0xDC00 and src[i + 1] <= 0xDFFF) {
                cp = 0x10000 + (((cp - 0xD800) << 10) | (src[i + 1] - 0xDC00));
                adv = 2;
            }
            var enc: [4]u8 = undefined;
            const n: usize = if (cp < 0x80) blk: {
                enc[0] = @intCast(cp);
                break :blk 1;
            } else if (cp < 0x800) blk: {
                enc[0] = @intCast(0xC0 | (cp >> 6));
                enc[1] = @intCast(0x80 | (cp & 0x3F));
                break :blk 2;
            } else if (cp < 0x10000) blk: {
                enc[0] = @intCast(0xE0 | (cp >> 12));
                enc[1] = @intCast(0x80 | ((cp >> 6) & 0x3F));
                enc[2] = @intCast(0x80 | (cp & 0x3F));
                break :blk 3;
            } else blk: {
                enc[0] = @intCast(0xF0 | (cp >> 18));
                enc[1] = @intCast(0x80 | ((cp >> 12) & 0x3F));
                enc[2] = @intCast(0x80 | ((cp >> 6) & 0x3F));
                enc[3] = @intCast(0x80 | (cp & 0x3F));
                break :blk 4;
            };
            if (dst_ptr) |d| {
                if (out_len + n > max_dst) break;
                @memcpy(d[out_len .. out_len + n], enc[0..n]);
            }
            out_len += n;
            i += adv;
        }
        if (src_size_ptr) |p| p.* = @intCast(i);
        dst_sz_p.* = @intCast(out_len);
        return S_OK;
    }

    const count = if (dst_ptr != null and dst_sz_p.* >= 0) @min(src_len, @as(usize, @intCast(dst_sz_p.*))) else src_len;
    if (dst_ptr) |d| {
        for (0..count) |i| d[i] = if (src[i] < 0x100) @truncate(src[i]) else '?';
    }
    if (src_size_ptr) |p| p.* = @intCast(count);
    dst_sz_p.* = @intCast(count);
    return S_OK;
}

pub const IMultiLanguage2Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetNumberOfCodePageInfo: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetCodePageInfo: *const fn (*anyopaque, u32, u16, ?*anyopaque) callconv(win_cc) i32,
    GetFamilyCodePage: *const fn (*anyopaque, u32, ?*u32) callconv(win_cc) i32,
    EnumCodePages: *const fn (*anyopaque, u32, u16, ?*?*anyopaque) callconv(win_cc) i32,
    GetCharsetInfo: *const fn (*anyopaque, ?[*:0]const u16, ?*anyopaque) callconv(win_cc) i32,
    IsConvertible: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
    ConvertString: *const fn (*anyopaque, ?*u32, u32, u32, ?[*]const u8, ?*u32, ?[*]u8, ?*u32) callconv(win_cc) i32,
    ConvertStringToUnicode: *const fn (*anyopaque, ?*u32, u32, ?[*]const u8, ?*u32, ?[*]u16, ?*u32) callconv(win_cc) i32,
    ConvertStringFromUnicode: *const fn (*anyopaque, ?*u32, u32, ?[*]const u16, ?*u32, ?[*]u8, ?*u32) callconv(win_cc) i32,
    ConvertStringReset: *const fn (*anyopaque) callconv(win_cc) i32,
    GetRfc1766FromLcid: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win_cc) i32,
    GetLcidFromRfc1766: *const fn (*anyopaque, ?*u32, ?[*:0]const u16) callconv(win_cc) i32,
    EnumRfc1766: *const fn (*anyopaque, u16, ?*?*anyopaque) callconv(win_cc) i32,
    GetRfc1766Info: *const fn (*anyopaque, u32, u16, ?*anyopaque) callconv(win_cc) i32,
    CreateConvertCharset: *const fn (*anyopaque, u32, u32, u32, ?*?*anyopaque) callconv(win_cc) i32,
    ConvertStringInIStream: *const fn (*anyopaque, ?*u32, u32, ?[*:0]const u16, u32, u32, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    ConvertStringToUnicodeEx: *const fn (*anyopaque, ?*u32, u32, ?[*]const u8, ?*u32, ?[*]u16, ?*u32, u32, ?[*:0]const u16) callconv(win_cc) i32,
    ConvertStringFromUnicodeEx: *const fn (*anyopaque, ?*u32, u32, ?[*]const u16, ?*u32, ?[*]u8, ?*u32, u32, ?[*:0]const u16) callconv(win_cc) i32,
    DetectCodepageInIStream: *const fn (*anyopaque, u32, u32, ?*anyopaque, ?*anyopaque, ?*i32) callconv(win_cc) i32,
    DetectInputCodepage: *const fn (*anyopaque, u32, u32, ?[*]const u8, ?*i32, ?*anyopaque, ?*i32) callconv(win_cc) i32,
    ValidateCodePage: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    GetCodePageDescription: *const fn (*anyopaque, u32, u32, ?[*]u16, i32) callconv(win_cc) i32,
    IsCodePageInstallable: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    SetMimeDBSource: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetNumberOfScripts: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    EnumScripts: *const fn (*anyopaque, u32, u16, ?*?*anyopaque) callconv(win_cc) i32,
    ValidateCodePageEx: *const fn (*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
};

fn mlQi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IMultiLanguage) or id.eql(IID_IMultiLanguage2) or
        id.eql(IID_IMLangFontLink) or id.eql(IID_IMLangFontLink2))
    {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn mlGetNumCP(_: *anyopaque, p: ?*u32) callconv(win_cc) i32 {
    const out = p orelse return E_INVALIDARG;
    out.* = 4;
    return S_OK;
}
fn mlGetCPInfo(_: *anyopaque, _: u32, _: u16, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mlGetFamilyCP(_: *anyopaque, cp: u32, out: ?*u32) callconv(win_cc) i32 {
    if (out) |p| p.* = if (cp == 65001) 1200 else cp;
    return S_OK;
}
fn mlEnumCP(_: *anyopaque, _: u32, _: u16, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out) |p| p.* = null;
    return E_NOTIMPL;
}
fn mlGetCharsetInfo(_: *anyopaque, _: ?[*:0]const u16, _: ?*anyopaque) callconv(win_cc) i32 {
    return E_FAIL;
}
fn mlIsConvertible(_: *anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn mlConvertString(_: *anyopaque, mode: ?*u32, _: u32, _: u32, src: ?[*]const u8, src_sz: ?*u32, dst: ?[*]u8, dst_sz: ?*u32) callconv(win_cc) i32 {
    if (mode) |m| m.* = 0;
    const s = src orelse return E_INVALIDARG;
    const ssz = src_sz orelse return E_INVALIDARG;
    const dsz = dst_sz orelse return E_INVALIDARG;
    const n = if (dst != null) @min(ssz.*, dsz.*) else ssz.*;
    if (dst) |d| @memcpy(d[0..n], s[0..n]);
    ssz.* = n;
    dsz.* = n;
    return S_OK;
}
fn mlConvertToUni(_: *anyopaque, mode: ?*u32, enc: u32, src: ?[*]const u8, src_sz: ?*u32, dst: ?[*]u16, dst_sz: ?*u32) callconv(win_cc) i32 {
    var s: i32 = if (src_sz) |p| @intCast(p.*) else 0;
    var d: i32 = if (dst_sz) |p| @intCast(p.*) else 0;
    const hr = mlangMultiByteToUnicode(mode, enc, src, &s, dst, &d);
    if (src_sz) |p| p.* = @intCast(@max(s, 0));
    if (dst_sz) |p| p.* = @intCast(@max(d, 0));
    return hr;
}
fn mlConvertFromUni(_: *anyopaque, mode: ?*u32, enc: u32, src: ?[*]const u16, src_sz: ?*u32, dst: ?[*]u8, dst_sz: ?*u32) callconv(win_cc) i32 {
    var s: i32 = if (src_sz) |p| @intCast(p.*) else 0;
    var d: i32 = if (dst_sz) |p| @intCast(p.*) else 0;
    const hr = mlangUnicodeToMultiByte(mode, enc, src, &s, dst, &d);
    if (src_sz) |p| p.* = @intCast(@max(s, 0));
    if (dst_sz) |p| p.* = @intCast(@max(d, 0));
    return hr;
}
fn mlReset(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mlGetRfc(_: *anyopaque, _: u32, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out) |p| p.* = null;
    return E_NOTIMPL;
}
fn mlGetLcid(_: *anyopaque, out: ?*u32, rfc: ?[*:0]const u16) callconv(win_cc) i32 {
    return mlangRfc1766ToLcidW(out, rfc);
}
fn mlEnumRfc(_: *anyopaque, _: u16, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out) |p| p.* = null;
    return E_NOTIMPL;
}
fn mlGetRfcInfo(_: *anyopaque, _: u32, _: u16, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mlCreateConv(_: *anyopaque, _: u32, _: u32, _: u32, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out) |p| p.* = null;
    return E_NOTIMPL;
}
fn mlConvStream(_: *anyopaque, _: ?*u32, _: u32, _: ?[*:0]const u16, _: u32, _: u32, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return E_NOTIMPL;
}
fn mlConvToUniEx(self: *anyopaque, mode: ?*u32, enc: u32, src: ?[*]const u8, src_sz: ?*u32, dst: ?[*]u16, dst_sz: ?*u32, _: u32, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return mlConvertToUni(self, mode, enc, src, src_sz, dst, dst_sz);
}
fn mlConvFromUniEx(self: *anyopaque, mode: ?*u32, enc: u32, src: ?[*]const u16, src_sz: ?*u32, dst: ?[*]u8, dst_sz: ?*u32, _: u32, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return mlConvertFromUni(self, mode, enc, src, src_sz, dst, dst_sz);
}
fn mlDetectStream(_: *anyopaque, _: u32, _: u32, _: ?*anyopaque, _: ?*anyopaque, scores: ?*i32) callconv(win_cc) i32 {
    if (scores) |p| p.* = 0;
    return S_OK;
}
fn mlDetectInput(_: *anyopaque, _: u32, _: u32, _: ?[*]const u8, _: ?*i32, _: ?*anyopaque, scores: ?*i32) callconv(win_cc) i32 {
    if (scores) |p| p.* = 0;
    return S_OK;
}
fn mlValidateCP(_: *anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn mlGetCPDesc(_: *anyopaque, cp: u32, _: u32, dst: ?[*]u16, cch: i32) callconv(win_cc) i32 {
    const out = dst orelse return E_INVALIDARG;
    if (cch <= 0) return E_INVALIDARG;
    const desc: []const u8 = switch (cp) {
        65001 => "Unicode (UTF-8)",
        1200 => "Unicode",
        1252 => "Western European (Windows)",
        else => "Standard Codepage",
    };
    _ = copyAsciiToUtf16Z(out[0..@intCast(cch)], desc);
    return S_OK;
}
fn mlIsInstallable(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn mlSetMime(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn mlGetNumScripts(_: *anyopaque, p: ?*u32) callconv(win_cc) i32 {
    if (p) |out| out.* = 1;
    return S_OK;
}
fn mlEnumScripts(_: *anyopaque, _: u32, _: u16, out: ?*?*anyopaque) callconv(win_cc) i32 {
    if (out) |p| p.* = null;
    return E_NOTIMPL;
}
fn mlValidateCPEx(_: *anyopaque, _: u32, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}

const g_mlang_vtbl = IMultiLanguage2Vtbl{
    .QueryInterface = mlQi,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .GetNumberOfCodePageInfo = mlGetNumCP,
    .GetCodePageInfo = mlGetCPInfo,
    .GetFamilyCodePage = mlGetFamilyCP,
    .EnumCodePages = mlEnumCP,
    .GetCharsetInfo = mlGetCharsetInfo,
    .IsConvertible = mlIsConvertible,
    .ConvertString = mlConvertString,
    .ConvertStringToUnicode = mlConvertToUni,
    .ConvertStringFromUnicode = mlConvertFromUni,
    .ConvertStringReset = mlReset,
    .GetRfc1766FromLcid = mlGetRfc,
    .GetLcidFromRfc1766 = mlGetLcid,
    .EnumRfc1766 = mlEnumRfc,
    .GetRfc1766Info = mlGetRfcInfo,
    .CreateConvertCharset = mlCreateConv,
    .ConvertStringInIStream = mlConvStream,
    .ConvertStringToUnicodeEx = mlConvToUniEx,
    .ConvertStringFromUnicodeEx = mlConvFromUniEx,
    .DetectCodepageInIStream = mlDetectStream,
    .DetectInputCodepage = mlDetectInput,
    .ValidateCodePage = mlValidateCP,
    .GetCodePageDescription = mlGetCPDesc,
    .IsCodePageInstallable = mlIsInstallable,
    .SetMimeDBSource = mlSetMime,
    .GetNumberOfScripts = mlGetNumScripts,
    .EnumScripts = mlEnumScripts,
    .ValidateCodePageEx = mlValidateCPEx,
};

pub var g_mlang_obj = ComObject{ .lpVtbl = &g_mlang_vtbl };

fn createMLangInstance(riid: ?*const Guid, ppv: *?*anyopaque) i32 {
    return mlQi(&g_mlang_obj, riid, ppv);
}

pub const MlangClassFactory = makeClassFactory(createMLangInstance);

// --- Software Licensing (slc.dll / sppc.dll) ---
pub const SL_LICENSING_STATUS = extern struct {
    SkuId: Guid = std.mem.zeroes(Guid),
    eStatus: u32 = 1, // SL_LICENSING_STATUS_LICENSED
    dwGraceTime: u32 = 0,
    dwTotalGraceDays: u32 = 0,
    hrReason: i32 = 0,
    qwValidityExpiration: u64 = 0,
};

var g_sl_lock = SpinLock{};
var g_sl_handles: [16]bool = @splat(false);
var g_sl_value_pool: [16][64]u8 = @splat(@splat(0));
var g_sl_value_idx: u32 = 0;
var g_sl_status_pool: [8]SL_LICENSING_STATUS = @splat(.{});
var g_sl_status_idx: u32 = 0;

pub fn slOpen(ph_slc: ?*?*anyopaque) i32 {
    const out = ph_slc orelse return E_INVALIDARG;
    g_sl_lock.lock();
    defer g_sl_lock.unlock();
    for (&g_sl_handles, 0..) |*used, i| {
        if (!used.*) {
            used.* = true;
            out.* = @ptrFromInt(0x534C0001 + i);
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn slClose(h_slc: ?*anyopaque) i32 {
    const h = @intFromPtr(h_slc orelse return E_INVALIDARG);
    if (h < 0x534C0001 or h >= 0x534C0001 + g_sl_handles.len) return E_INVALIDARG;
    g_sl_lock.lock();
    defer g_sl_lock.unlock();
    g_sl_handles[h - 0x534C0001] = false;
    return S_OK;
}

pub fn slGetLicensingStatus(
    h_slc: ?*anyopaque,
    out_count: ?*u32,
    out_status: ?*?*SL_LICENSING_STATUS,
) i32 {
    const h = @intFromPtr(h_slc orelse return E_INVALIDARG);
    if (h < 0x534C0001 or h >= 0x534C0001 + g_sl_handles.len) return E_INVALIDARG;
    const cnt = out_count orelse return E_INVALIDARG;
    const st = out_status orelse return E_INVALIDARG;
    g_sl_lock.lock();
    defer g_sl_lock.unlock();
    const idx = g_sl_status_idx % g_sl_status_pool.len;
    g_sl_status_idx +%= 1;
    g_sl_status_pool[idx] = .{
        .SkuId = .{
            .data1 = 0x2DE67392,
            .data2 = 0xB7A7,
            .data3 = 0x462A,
            .data4 = .{ 0xB1, 0xCA, 0x10, 0x8D, 0xD1, 0x89, 0xF5, 0x88 },
        },
        .eStatus = 1, // Licensed
    };
    cnt.* = 1;
    st.* = &g_sl_status_pool[idx];
    return S_OK;
}

pub fn slGetWindowsInformationDWORD(name_ptr: ?[*:0]const u16, out_val: ?*u32) i32 {
    const name_z = name_ptr orelse return E_INVALIDARG;
    const out = out_val orelse return E_INVALIDARG;
    const name = name_z[0..utf16.lenW(name_z)];
    if (name.len == 0) return E_INVALIDARG;

    if (utf16.eqlUtf16IgnoreCaseAscii(name, "Kernel-ProductInfo")) {
        out.* = 48; // PRODUCT_PROFESSIONAL
        return S_OK;
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(name, "Kernel-WindowsMaxMemAllowedx64")) {
        out.* = 0x200000; // 2 TB in MB
        return S_OK;
    }
    if (utf16.eqlUtf16IgnoreCaseAscii(name, "Kernel-WindowsMaxMemAllowedx86")) {
        out.* = 4096;
        return S_OK;
    }
    if (startsWithIgnoreCaseW(name, "Kernel-") or
        startsWithIgnoreCaseW(name, "Shell-") or
        startsWithIgnoreCaseW(name, "Security-SPP-") or
        startsWithIgnoreCaseW(name, "Microsoft-Windows-") or
        startsWithIgnoreCaseW(name, "Licensing-"))
    {
        out.* = 1;
        return S_OK;
    }
    return SL_E_VALUE_NOT_FOUND;
}

pub fn slGetWindowsInformation(
    name_ptr: ?[*:0]const u16,
    out_type: ?*u32,
    out_cb: ?*u32,
    out_val: ?*?[*]u8,
) i32 {
    const cb_p = out_cb orelse return E_INVALIDARG;
    const val_p = out_val orelse return E_INVALIDARG;
    var dw: u32 = 0;
    const hr = slGetWindowsInformationDWORD(name_ptr, &dw);
    if (hr != S_OK) return hr;
    if (out_type) |t| t.* = 4; // SL_DATA_DWORD
    g_sl_lock.lock();
    defer g_sl_lock.unlock();
    const idx = g_sl_value_idx % g_sl_value_pool.len;
    g_sl_value_idx +%= 1;
    @memcpy(g_sl_value_pool[idx][0..4], std.mem.asBytes(&dw));
    cb_p.* = 4;
    val_p.* = &g_sl_value_pool[idx];
    return S_OK;
}

// --- SFC (sfc_os.dll) ---
pub fn sfcIsFileProtected(path_ptr: ?[*:0]const u16) bool {
    const p = path_ptr orelse return false;
    const s = p[0..utf16.lenW(p)];
    if (containsIgnoreCaseW(s, "ntoskrnl.exe") or
        containsIgnoreCaseW(s, "kernel32.dll") or
        containsIgnoreCaseW(s, "ntdll.dll"))
    {
        return true;
    }
    return false;
}

// --- WinNLS32 IME state (winnls32.dll) ---
var g_winnls_ime_enabled = std.atomic.Value(u32).init(1);

pub fn winnlsEnableIme(enable: i32) i32 {
    const prev = g_winnls_ime_enabled.swap(if (enable != 0) 1 else 0, .acq_rel);
    return @intCast(prev);
}

pub fn winnlsGetEnableStatus() i32 {
    return @intCast(g_winnls_ime_enabled.load(.acquire));
}

// ============================================================================
// 4. Performance Data Helper (pdh.dll), Events (wevtapi.dll) & TDH (tdh.dll)
// ============================================================================

pub const PDH_FMT_COUNTERVALUE = extern struct {
    CStatus: u32 = 0,
    _pad: u32 = 0,
    u: extern union {
        longValue: i32,
        doubleValue: f64,
        largeValue: i64,
        AnsiStringValue: ?[*:0]u8,
        WideStringValue: ?[*:0]u16,
    } = .{ .largeValue = 0 },
};

pub const PDH_RAW_COUNTER = extern struct {
    CStatus: u32 = 0,
    TimeStamp: FILETIME = .{},
    FirstValue: i64 = 0,
    SecondValue: i64 = 0,
    MultiCount: u32 = 0,
    _pad: u32 = 0,
};

pub const PDH_COUNTER_PATH_ELEMENTS_A = extern struct {
    szMachineName: ?[*:0]u8 = null,
    szObjectName: ?[*:0]u8 = null,
    szInstanceName: ?[*:0]u8 = null,
    szParentInstance: ?[*:0]u8 = null,
    dwInstanceIndex: u32 = 0,
    szCounterName: ?[*:0]u8 = null,
};

pub const PDH_COUNTER_PATH_ELEMENTS_W = extern struct {
    szMachineName: ?[*:0]u16 = null,
    szObjectName: ?[*:0]u16 = null,
    szInstanceName: ?[*:0]u16 = null,
    szParentInstance: ?[*:0]u16 = null,
    dwInstanceIndex: u32 = 0,
    szCounterName: ?[*:0]u16 = null,
};

const PdhQuery = struct {
    used: bool = false,
    user_data: usize = 0,
    collect_count: u32 = 0,
};

const PdhCounter = struct {
    used: bool = false,
    query_idx: u32 = 0,
    user_data: usize = 0,
    scale_factor: i32 = 0,
    path: [192]u8 = @splat(0),
    path_len: u32 = 0,
    last_value: f64 = 0.0,
    raw_first: i64 = 0,
    raw_second: i64 = 0,
    collected: bool = false,
};

var g_pdh_lock = SpinLock{};
var g_pdh_queries: [16]PdhQuery = @splat(.{});
var g_pdh_counters: [64]PdhCounter = @splat(.{});

const PerfNameEntry = struct {
    index: u32,
    name: []const u8,
};

const PERF_NAMES = [_]PerfNameEntry{
    .{ .index = 2, .name = "System" },
    .{ .index = 4, .name = "Memory" },
    .{ .index = 6, .name = "% Processor Time" },
    .{ .index = 26, .name = "Available Bytes" },
    .{ .index = 230, .name = "Process" },
    .{ .index = 232, .name = "Thread" },
    .{ .index = 234, .name = "PhysicalDisk" },
    .{ .index = 236, .name = "LogicalDisk" },
    .{ .index = 238, .name = "Processor" },
    .{ .index = 510, .name = "Network Interface" },
    .{ .index = 1382, .name = "Available MBytes" },
    .{ .index = 180, .name = "Working Set" },
};

fn pdhComputeSyntheticValue(path: []const u8, tick: u32) f64 {
    if (containsIgnoreCaseA(path, "Processor Time")) {
        return 12.5 + @as(f64, @floatFromInt(tick % 10)) * 0.5;
    }
    if (containsIgnoreCaseA(path, "Available MBytes")) {
        return 8192.0;
    }
    if (containsIgnoreCaseA(path, "Available Bytes")) {
        return 8589934592.0;
    }
    if (containsIgnoreCaseA(path, "Working Set")) {
        return 67108864.0;
    }
    if (containsIgnoreCaseA(path, "Disk")) {
        return 1.0 + @as(f64, @floatFromInt(tick % 4));
    }
    return @as(f64, @floatFromInt(tick * 10 + 1));
}

pub fn pdhValidatePathStr(path: []const u8) u32 {
    if (path.len < 3) return PDH_CSTATUS_BAD_COUNTERNAME;
    // Must contain at least two backslashes: \Object\Counter or \\Machine\Object\Counter
    var bs_count: u32 = 0;
    for (path) |c| {
        if (c == '\\') bs_count += 1;
    }
    if (bs_count < 2) return PDH_CSTATUS_BAD_COUNTERNAME;
    if (path[0] != '\\') return PDH_CSTATUS_BAD_COUNTERNAME;
    if (path[path.len - 1] == '\\') return PDH_CSTATUS_BAD_COUNTERNAME;
    return ERROR_SUCCESS;
}

pub fn pdhOpenQuery(user_data: usize, out_query: ?*?*anyopaque) u32 {
    const out = out_query orelse return PDH_INVALID_ARGUMENT;
    g_pdh_lock.lock();
    defer g_pdh_lock.unlock();
    for (&g_pdh_queries, 0..) |*q, i| {
        if (!q.used) {
            q.* = .{ .used = true, .user_data = user_data, .collect_count = 0 };
            out.* = @ptrFromInt(0x50440001 + i);
            return ERROR_SUCCESS;
        }
    }
    return PDH_MEMORY_ALLOCATION_FAILURE;
}

pub fn pdhCloseQuery(query_h: ?*anyopaque) u32 {
    const h = @intFromPtr(query_h orelse return PDH_INVALID_HANDLE);
    if (h < 0x50440001 or h >= 0x50440001 + g_pdh_queries.len) return PDH_INVALID_HANDLE;
    const qidx: u32 = @intCast(h - 0x50440001);
    g_pdh_lock.lock();
    defer g_pdh_lock.unlock();
    if (!g_pdh_queries[qidx].used) return PDH_INVALID_HANDLE;
    g_pdh_queries[qidx].used = false;
    for (&g_pdh_counters) |*c| {
        if (c.used and c.query_idx == qidx) c.used = false;
    }
    return ERROR_SUCCESS;
}

pub fn pdhAddCounterA(query_h: ?*anyopaque, path_z: ?[*:0]const u8, user_data: usize, out_counter: ?*?*anyopaque) u32 {
    const h = @intFromPtr(query_h orelse return PDH_INVALID_HANDLE);
    if (h < 0x50440001 or h >= 0x50440001 + g_pdh_queries.len) return PDH_INVALID_HANDLE;
    const p = path_z orelse return PDH_INVALID_ARGUMENT;
    const out = out_counter orelse return PDH_INVALID_ARGUMENT;
    const path = p[0..utf16.lenA(p)];
    const vstatus = pdhValidatePathStr(path);
    if (vstatus != ERROR_SUCCESS) return vstatus;

    const qidx: u32 = @intCast(h - 0x50440001);
    g_pdh_lock.lock();
    defer g_pdh_lock.unlock();
    if (!g_pdh_queries[qidx].used) return PDH_INVALID_HANDLE;
    for (&g_pdh_counters, 0..) |*c, i| {
        if (!c.used) {
            c.* = .{
                .used = true,
                .query_idx = qidx,
                .user_data = user_data,
            };
            const n = copyAsciiZ(&c.path, path);
            c.path_len = @intCast(n);
            c.last_value = pdhComputeSyntheticValue(c.path[0..n], 0);
            c.raw_first = @intFromFloat(c.last_value);
            out.* = @ptrFromInt(0x50430001 + i);
            return ERROR_SUCCESS;
        }
    }
    return PDH_MEMORY_ALLOCATION_FAILURE;
}

pub fn pdhAddCounterW(query_h: ?*anyopaque, path_w: ?[*:0]const u16, user_data: usize, out_counter: ?*?*anyopaque) u32 {
    const pw = path_w orelse return PDH_INVALID_ARGUMENT;
    var abuf: [192]u8 = undefined;
    const n = utf16.utf16ToAsciiBuf(pw[0..utf16.lenW(pw)], &abuf);
    abuf[n] = 0;
    return pdhAddCounterA(query_h, @ptrCast(&abuf[0]), user_data, out_counter);
}

pub fn pdhRemoveCounter(counter_h: ?*anyopaque) u32 {
    const h = @intFromPtr(counter_h orelse return PDH_INVALID_HANDLE);
    if (h < 0x50430001 or h >= 0x50430001 + g_pdh_counters.len) return PDH_INVALID_HANDLE;
    const idx = h - 0x50430001;
    g_pdh_lock.lock();
    defer g_pdh_lock.unlock();
    if (!g_pdh_counters[idx].used) return PDH_INVALID_HANDLE;
    g_pdh_counters[idx].used = false;
    return ERROR_SUCCESS;
}

pub fn pdhCollectQueryData(query_h: ?*anyopaque) u32 {
    const h = @intFromPtr(query_h orelse return PDH_INVALID_HANDLE);
    if (h < 0x50440001 or h >= 0x50440001 + g_pdh_queries.len) return PDH_INVALID_HANDLE;
    const qidx: u32 = @intCast(h - 0x50440001);
    g_pdh_lock.lock();
    defer g_pdh_lock.unlock();
    if (!g_pdh_queries[qidx].used) return PDH_INVALID_HANDLE;
    g_pdh_queries[qidx].collect_count +%= 1;
    const tick = g_pdh_queries[qidx].collect_count;
    for (&g_pdh_counters) |*c| {
        if (c.used and c.query_idx == qidx) {
            c.collected = true;
            c.last_value = pdhComputeSyntheticValue(c.path[0..c.path_len], tick);
            c.raw_second = c.raw_first;
            c.raw_first = @intFromFloat(c.last_value);
        }
    }
    return ERROR_SUCCESS;
}

pub fn pdhGetFormattedCounterValue(
    counter_h: ?*anyopaque,
    fmt: u32,
    out_type: ?*u32,
    out_val: ?*PDH_FMT_COUNTERVALUE,
) u32 {
    const h = @intFromPtr(counter_h orelse return PDH_INVALID_HANDLE);
    if (h < 0x50430001 or h >= 0x50430001 + g_pdh_counters.len) return PDH_INVALID_HANDLE;
    const val = out_val orelse return PDH_INVALID_ARGUMENT;
    const idx = h - 0x50430001;
    g_pdh_lock.lock();
    defer g_pdh_lock.unlock();
    const c = &g_pdh_counters[idx];
    if (!c.used) return PDH_INVALID_HANDLE;
    if (out_type) |t| t.* = 0x00010000; // PERF_COUNTER_RAWCOUNT
    var scaled = c.last_value;
    if ((fmt & PDH_FMT_1000) != 0) scaled *= 1000.0;
    if ((fmt & PDH_FMT_NOSCALE) == 0 and c.scale_factor != 0) {
        const exp_f: f64 = @floatFromInt(c.scale_factor);
        scaled *= std.math.pow(f64, 10.0, exp_f);
    }
    val.* = .{ .CStatus = PDH_CSTATUS_VALID_DATA };
    if ((fmt & PDH_FMT_DOUBLE) != 0) {
        val.u = .{ .doubleValue = scaled };
    } else if ((fmt & PDH_FMT_LARGE) != 0) {
        val.u = .{ .largeValue = @intFromFloat(scaled) };
    } else {
        val.u = .{ .longValue = @intFromFloat(scaled) };
    }
    return ERROR_SUCCESS;
}

pub fn pdhGetRawCounterValue(counter_h: ?*anyopaque, out_type: ?*u32, out_raw: ?*PDH_RAW_COUNTER) u32 {
    const h = @intFromPtr(counter_h orelse return PDH_INVALID_HANDLE);
    if (h < 0x50430001 or h >= 0x50430001 + g_pdh_counters.len) return PDH_INVALID_HANDLE;
    const raw = out_raw orelse return PDH_INVALID_ARGUMENT;
    const idx = h - 0x50430001;
    g_pdh_lock.lock();
    defer g_pdh_lock.unlock();
    const c = &g_pdh_counters[idx];
    if (!c.used) return PDH_INVALID_HANDLE;
    if (out_type) |t| t.* = 0x00010000;
    raw.* = .{
        .CStatus = PDH_CSTATUS_VALID_DATA,
        .TimeStamp = .{ .dwLowDateTime = 1000, .dwHighDateTime = 0x01DB0000 },
        .FirstValue = c.raw_first,
        .SecondValue = c.raw_second,
        .MultiCount = 1,
    };
    return ERROR_SUCCESS;
}

pub fn pdhSetCounterScaleFactor(counter_h: ?*anyopaque, factor: i32) u32 {
    if (factor < -7 or factor > 7) return PDH_INVALID_ARGUMENT;
    const h = @intFromPtr(counter_h orelse return PDH_INVALID_HANDLE);
    if (h < 0x50430001 or h >= 0x50430001 + g_pdh_counters.len) return PDH_INVALID_HANDLE;
    const idx = h - 0x50430001;
    g_pdh_lock.lock();
    defer g_pdh_lock.unlock();
    if (!g_pdh_counters[idx].used) return PDH_INVALID_HANDLE;
    g_pdh_counters[idx].scale_factor = factor;
    return ERROR_SUCCESS;
}

pub fn pdhLookupPerfIndexByNameA(name_ptr: ?[*:0]const u8, out_idx: ?*u32) u32 {
    const p = name_ptr orelse return PDH_INVALID_ARGUMENT;
    const out = out_idx orelse return PDH_INVALID_ARGUMENT;
    const s = p[0..utf16.lenA(p)];
    for (PERF_NAMES) |e| {
        if (utf16.eqlAsciiIgnoreCase(e.name, s)) {
            out.* = e.index;
            return ERROR_SUCCESS;
        }
    }
    return PDH_CSTATUS_NO_COUNTER;
}

pub fn pdhLookupPerfNameByIndexA(index: u32, buf: ?[*]u8, size_inout: ?*u32) u32 {
    const sz = size_inout orelse return PDH_INVALID_ARGUMENT;
    for (PERF_NAMES) |e| {
        if (e.index == index) {
            const req: u32 = @intCast(e.name.len + 1);
            if (buf == null or sz.* < req) {
                sz.* = req;
                return PDH_MORE_DATA;
            }
            @memcpy(buf.?[0..e.name.len], e.name);
            buf.?[e.name.len] = 0;
            sz.* = req;
            return ERROR_SUCCESS;
        }
    }
    return PDH_CSTATUS_NO_COUNTER;
}

pub fn pdhLookupPerfNameByIndexW(index: u32, buf: ?[*]u16, size_inout: ?*u32) u32 {
    const sz = size_inout orelse return PDH_INVALID_ARGUMENT;
    for (PERF_NAMES) |e| {
        if (e.index == index) {
            const req: u32 = @intCast(e.name.len + 1);
            if (buf == null or sz.* < req) {
                sz.* = req;
                return PDH_MORE_DATA;
            }
            for (e.name, 0..) |c, i| buf.?[i] = c;
            buf.?[e.name.len] = 0;
            sz.* = req;
            return ERROR_SUCCESS;
        }
    }
    return PDH_CSTATUS_NO_COUNTER;
}

pub fn pdhMakeCounterPathA(elems_ptr: ?*const PDH_COUNTER_PATH_ELEMENTS_A, out_buf: ?[*]u8, size_inout: ?*u32) u32 {
    const elems = elems_ptr orelse return PDH_INVALID_ARGUMENT;
    const sz = size_inout orelse return PDH_INVALID_ARGUMENT;
    const obj_z = elems.szObjectName orelse return PDH_INVALID_ARGUMENT;
    const cnt_z = elems.szCounterName orelse return PDH_INVALID_ARGUMENT;

    var tmp: [256]u8 = undefined;
    var pos: usize = 0;
    if (elems.szMachineName) |m| {
        const ms = m[0..utf16.lenA(m)];
        if (ms.len > 0) {
            if (ms[0] != '\\' and pos + 2 < tmp.len) {
                tmp[pos] = '\\';
                tmp[pos + 1] = '\\';
                pos += 2;
            }
            const n = @min(ms.len, tmp.len - pos - 1);
            @memcpy(tmp[pos .. pos + n], ms[0..n]);
            pos += n;
        }
    }
    if (pos + 1 < tmp.len) {
        tmp[pos] = '\\';
        pos += 1;
    }
    const os = obj_z[0..utf16.lenA(obj_z)];
    {
        const n = @min(os.len, tmp.len - pos - 1);
        @memcpy(tmp[pos .. pos + n], os[0..n]);
        pos += n;
    }
    if (elems.szInstanceName) |inst| {
        const is = inst[0..utf16.lenA(inst)];
        if (is.len > 0 and pos + 2 < tmp.len) {
            tmp[pos] = '(';
            pos += 1;
            const n = @min(is.len, tmp.len - pos - 2);
            @memcpy(tmp[pos .. pos + n], is[0..n]);
            pos += n;
            tmp[pos] = ')';
            pos += 1;
        }
    }
    if (pos + 1 < tmp.len) {
        tmp[pos] = '\\';
        pos += 1;
    }
    const cs = cnt_z[0..utf16.lenA(cnt_z)];
    {
        const n = @min(cs.len, tmp.len - pos - 1);
        @memcpy(tmp[pos .. pos + n], cs[0..n]);
        pos += n;
    }
    tmp[pos] = 0;
    const req: u32 = @intCast(pos + 1);
    if (out_buf == null or sz.* < req) {
        sz.* = req;
        return PDH_MORE_DATA;
    }
    @memcpy(out_buf.?[0..req], tmp[0..req]);
    sz.* = req;
    return ERROR_SUCCESS;
}

pub fn pdhMakeCounterPathW(elems_ptr: ?*const PDH_COUNTER_PATH_ELEMENTS_W, out_buf: ?[*]u16, size_inout: ?*u32) u32 {
    const elems = elems_ptr orelse return PDH_INVALID_ARGUMENT;
    const sz = size_inout orelse return PDH_INVALID_ARGUMENT;
    const obj_z = elems.szObjectName orelse return PDH_INVALID_ARGUMENT;
    const cnt_z = elems.szCounterName orelse return PDH_INVALID_ARGUMENT;

    var tmp: [256]u16 = undefined;
    var pos: usize = 0;
    if (elems.szMachineName) |m| {
        const ms = m[0..utf16.lenW(m)];
        if (ms.len > 0) {
            if (ms[0] != '\\' and pos + 2 < tmp.len) {
                tmp[pos] = '\\';
                tmp[pos + 1] = '\\';
                pos += 2;
            }
            const n = @min(ms.len, tmp.len - pos - 1);
            @memcpy(tmp[pos .. pos + n], ms[0..n]);
            pos += n;
        }
    }
    if (pos + 1 < tmp.len) {
        tmp[pos] = '\\';
        pos += 1;
    }
    const os = obj_z[0..utf16.lenW(obj_z)];
    {
        const n = @min(os.len, tmp.len - pos - 1);
        @memcpy(tmp[pos .. pos + n], os[0..n]);
        pos += n;
    }
    if (elems.szInstanceName) |inst| {
        const is = inst[0..utf16.lenW(inst)];
        if (is.len > 0 and pos + 2 < tmp.len) {
            tmp[pos] = '(';
            pos += 1;
            const n = @min(is.len, tmp.len - pos - 2);
            @memcpy(tmp[pos .. pos + n], is[0..n]);
            pos += n;
            tmp[pos] = ')';
            pos += 1;
        }
    }
    if (pos + 1 < tmp.len) {
        tmp[pos] = '\\';
        pos += 1;
    }
    const cs = cnt_z[0..utf16.lenW(cnt_z)];
    {
        const n = @min(cs.len, tmp.len - pos - 1);
        @memcpy(tmp[pos .. pos + n], cs[0..n]);
        pos += n;
    }
    tmp[pos] = 0;
    const req: u32 = @intCast(pos + 1);
    if (out_buf == null or sz.* < req) {
        sz.* = req;
        return PDH_MORE_DATA;
    }
    @memcpy(out_buf.?[0..req], tmp[0..req]);
    sz.* = req;
    return ERROR_SUCCESS;
}

// --- Windows Event Log (wevtapi.dll) ---
pub const EvtHandleKind = enum(u8) {
    none = 0,
    session = 1,
    query = 2,
    channel_enum = 3,
    channel_config = 4,
    bookmark = 5,
    render_ctx = 6,
    log = 7,
    subscription = 8,
    publisher_enum = 9,
    publisher_meta = 10,
};

const EvtHandleSlot = struct {
    used: bool = false,
    kind: EvtHandleKind = .none,
    cursor: u32 = 0,
    enabled: u32 = 1,
    channel: [64]u16 = @splat(0),
};

var g_evt_lock = SpinLock{};
var g_evt_handles: [32]EvtHandleSlot = @splat(.{});

const EVT_CHANNELS = [_][]const u8{
    "Application",
    "Security",
    "Setup",
    "System",
};

pub fn evtAllocHandle(kind: EvtHandleKind, channel: ?[*:0]const u16) ?*anyopaque {
    g_evt_lock.lock();
    defer g_evt_lock.unlock();
    for (&g_evt_handles, 0..) |*slot, i| {
        if (!slot.used) {
            slot.* = .{ .used = true, .kind = kind, .cursor = 0, .enabled = 1 };
            if (channel) |ch| _ = copyUtf16Z(&slot.channel, ch[0..utf16.lenW(ch)]);
            return @ptrFromInt(0x45560001 + i);
        }
    }
    return null;
}

pub fn evtCloseHandle(handle: ?*anyopaque) bool {
    const h = @intFromPtr(handle orelse return false);
    if (h < 0x45560001 or h >= 0x45560001 + g_evt_handles.len) return false;
    const idx = h - 0x45560001;
    g_evt_lock.lock();
    defer g_evt_lock.unlock();
    if (!g_evt_handles[idx].used) return false;
    g_evt_handles[idx].used = false;
    return true;
}

pub fn evtNextChannelPath(handle: ?*anyopaque, buf_len: u32, buf: ?[*]u16, used_out: ?*u32) bool {
    const h = @intFromPtr(handle orelse return false);
    if (h < 0x45560001 or h >= 0x45560001 + g_evt_handles.len) return false;
    const idx = h - 0x45560001;
    g_evt_lock.lock();
    defer g_evt_lock.unlock();
    const slot = &g_evt_handles[idx];
    if (!slot.used or slot.kind != .channel_enum) return false;
    if (slot.cursor >= EVT_CHANNELS.len) return false;
    const name = EVT_CHANNELS[slot.cursor];
    const req: u32 = @intCast(name.len + 1);
    if (used_out) |u| u.* = req;
    if (buf == null or buf_len < req) return false;
    for (name, 0..) |c, i| buf.?[i] = c;
    buf.?[name.len] = 0;
    slot.cursor += 1;
    return true;
}

pub fn evtIsValidHandle(handle: ?*anyopaque) bool {
    const h = @intFromPtr(handle orelse return false);
    if (h < 0x45560001 or h >= 0x45560001 + g_evt_handles.len) return false;
    g_evt_lock.lock();
    defer g_evt_lock.unlock();
    return g_evt_handles[h - 0x45560001].used;
}

// --- TDH (tdh.dll) ---
pub const TRACE_PROVIDER_INFO = extern struct {
    ProviderGuid: Guid = std.mem.zeroes(Guid),
    SchemaSource: u32 = 0,
    ProviderNameOffset: u32 = 0,
};

pub const PROVIDER_ENUMERATION_INFO = extern struct {
    NumberOfProviders: u32 = 0,
    Reserved: u32 = 0,
    TraceProviderInfoArray: [1]TRACE_PROVIDER_INFO = .{.{}},
};

pub const TRACE_EVENT_INFO = extern struct {
    ProviderGuid: Guid = std.mem.zeroes(Guid),
    EventGuid: Guid = std.mem.zeroes(Guid),
    EventDescriptor: [16]u8 = @splat(0),
    DecodingSource: u32 = 0,
    ProviderNameOffset: u32 = 0,
    LevelNameOffset: u32 = 0,
    ChannelNameOffset: u32 = 0,
    KeywordsNameOffset: u32 = 0,
    TaskNameOffset: u32 = 0,
    OpcodeNameOffset: u32 = 0,
    EventMessageOffset: u32 = 0,
    ProviderMessageOffset: u32 = 0,
    BinaryXMLOffset: u32 = 0,
    BinaryXMLSize: u32 = 0,
    EventNameOffset: u32 = 0,
    EventAttributesOffset: u32 = 0,
    PropertyCount: u32 = 0,
    TopLevelPropertyCount: u32 = 0,
    Flags: u32 = 0,
};

pub fn tdhEnumerateProviders(buf: ?[*]u8, size_inout: ?*u32) u32 {
    const sz = size_inout orelse return ERROR_INVALID_PARAMETER;
    const prov_name = "Microsoft-Windows-Kernel-General";
    const hdr_sz = @sizeOf(PROVIDER_ENUMERATION_INFO);
    const name_bytes = (prov_name.len + 1) * 2;
    const req: u32 = @intCast(hdr_sz + name_bytes);
    if (buf == null or sz.* < req) {
        sz.* = req;
        return ERROR_INSUFFICIENT_BUFFER;
    }
    const info: *PROVIDER_ENUMERATION_INFO = @ptrCast(@alignCast(buf.?));
    info.* = .{
        .NumberOfProviders = 1,
        .Reserved = 0,
        .TraceProviderInfoArray = .{.{
            .ProviderGuid = .{
                .data1 = 0xA68CA8B7,
                .data2 = 0x004F,
                .data3 = 0xD7B6,
                .data4 = .{ 0xA6, 0x98, 0x07, 0xE2, 0xDE, 0x0F, 0x1F, 0x5D },
            },
            .SchemaSource = 0,
            .ProviderNameOffset = hdr_sz,
        }},
    };
    const wdst: [*]u16 = @ptrCast(@alignCast(buf.? + hdr_sz));
    for (prov_name, 0..) |c, i| wdst[i] = c;
    wdst[prov_name.len] = 0;
    sz.* = req;
    return ERROR_SUCCESS;
}

pub fn tdhGetEventInformation(
    event_record: ?*const anyopaque,
    buf: ?[*]u8,
    size_inout: ?*u32,
) u32 {
    if (event_record == null) return ERROR_INVALID_PARAMETER;
    const sz = size_inout orelse return ERROR_INVALID_PARAMETER;
    const req: u32 = @sizeOf(TRACE_EVENT_INFO);
    if (buf == null or sz.* < req) {
        sz.* = req;
        return ERROR_INSUFFICIENT_BUFFER;
    }
    const info: *TRACE_EVENT_INFO = @ptrCast(@alignCast(buf.?));
    info.* = .{};
    sz.* = req;
    return ERROR_SUCCESS;
}

// --- RTUtils Trace Pool (rtutils.dll) ---
var g_trace_next = std.atomic.Value(u32).init(1);

pub fn traceRegister() u32 {
    return g_trace_next.fetchAdd(1, .acq_rel);
}

// ============================================================================
// 5. Terminal Services Engine (wtsapi32.dll & winsta.dll)
// ============================================================================

pub const WTS_SESSION_INFOA = extern struct {
    SessionId: u32 = 1,
    pWinStationName: ?[*:0]u8 = null,
    State: u32 = 0, // WTSActive
};

pub const WTS_SESSION_INFOW = extern struct {
    SessionId: u32 = 1,
    pWinStationName: ?[*:0]u16 = null,
    State: u32 = 0, // WTSActive
};

pub const WTS_PROCESS_INFOA = extern struct {
    SessionId: u32 = 1,
    ProcessId: u32 = 4,
    pProcessName: ?[*:0]u8 = null,
    pUserSid: ?*anyopaque = null,
};

pub const WTS_PROCESS_INFOW = extern struct {
    SessionId: u32 = 1,
    ProcessId: u32 = 4,
    pProcessName: ?[*:0]u16 = null,
    pUserSid: ?*anyopaque = null,
};

pub const WTS_CLIENT_DISPLAY = extern struct {
    HorizontalResolution: u32 = 1920,
    VerticalResolution: u32 = 1080,
    ColorDepth: u32 = 32,
};

const WtsMemSlot = struct {
    used: bool = false,
    buf: [512]u8 align(8) = @splat(0),
};

const WtsChannelSlot = struct {
    used: bool = false,
    name: [32]u8 = @splat(0),
    buf: [256]u8 = @splat(0),
    len: u32 = 0,
};

const WtsNotifySlot = struct {
    used: bool = false,
    hwnd: usize = 0,
    flags: u32 = 0,
};

var g_wts_lock = SpinLock{};
var g_wts_mem: [32]WtsMemSlot = @splat(.{});
var g_wts_channels: [16]WtsChannelSlot = @splat(.{});
var g_wts_notifies: [32]WtsNotifySlot = @splat(.{});
var g_wts_child_sessions = std.atomic.Value(u32).init(0);

pub fn wtsAllocMem() ?*[512]u8 {
    g_wts_lock.lock();
    defer g_wts_lock.unlock();
    for (&g_wts_mem) |*slot| {
        if (!slot.used) {
            slot.used = true;
            @memset(&slot.buf, 0);
            return &slot.buf;
        }
    }
    return null;
}

pub fn wtsFreeMem(ptr: ?*anyopaque) void {
    const p = ptr orelse return;
    const addr = @intFromPtr(p);
    g_wts_lock.lock();
    defer g_wts_lock.unlock();
    for (&g_wts_mem) |*slot| {
        if (slot.used and @intFromPtr(&slot.buf[0]) == addr) {
            slot.used = false;
            return;
        }
    }
}

pub fn wtsEnumerateSessionsA(out_info: ?*?*WTS_SESSION_INFOA, out_count: ?*u32) bool {
    const info_p = out_info orelse return false;
    const cnt_p = out_count orelse return false;
    const mem = wtsAllocMem() orelse return false;
    const entry: *WTS_SESSION_INFOA = @ptrCast(@alignCast(&mem[0]));
    const name_off = @sizeOf(WTS_SESSION_INFOA);
    _ = copyAsciiZ(mem[name_off..], "Console");
    entry.* = .{
        .SessionId = 1,
        .pWinStationName = @ptrCast(&mem[name_off]),
        .State = 0, // WTSActive
    };
    info_p.* = entry;
    cnt_p.* = 1;
    return true;
}

pub fn wtsEnumerateSessionsW(out_info: ?*?*WTS_SESSION_INFOW, out_count: ?*u32) bool {
    const info_p = out_info orelse return false;
    const cnt_p = out_count orelse return false;
    const mem = wtsAllocMem() orelse return false;
    const entry: *WTS_SESSION_INFOW = @ptrCast(@alignCast(&mem[0]));
    const name_off = (@sizeOf(WTS_SESSION_INFOW) + 1) & ~@as(usize, 1);
    const wdst: [*]u16 = @ptrCast(@alignCast(&mem[name_off]));
    _ = copyAsciiToUtf16Z(wdst[0..32], "Console");
    entry.* = .{
        .SessionId = 1,
        .pWinStationName = @ptrCast(wdst),
        .State = 0,
    };
    info_p.* = entry;
    cnt_p.* = 1;
    return true;
}

pub fn wtsEnumerateProcessesA(out_info: ?*?*WTS_PROCESS_INFOA, out_count: ?*u32) bool {
    const info_p = out_info orelse return false;
    const cnt_p = out_count orelse return false;
    const mem = wtsAllocMem() orelse return false;
    const entry: *WTS_PROCESS_INFOA = @ptrCast(@alignCast(&mem[0]));
    const name_off = @sizeOf(WTS_PROCESS_INFOA);
    _ = copyAsciiZ(mem[name_off..], "System");
    entry.* = .{
        .SessionId = 1,
        .ProcessId = 4,
        .pProcessName = @ptrCast(&mem[name_off]),
        .pUserSid = null,
    };
    info_p.* = entry;
    cnt_p.* = 1;
    return true;
}

pub fn wtsEnumerateProcessesW(out_info: ?*?*WTS_PROCESS_INFOW, out_count: ?*u32) bool {
    const info_p = out_info orelse return false;
    const cnt_p = out_count orelse return false;
    const mem = wtsAllocMem() orelse return false;
    const entry: *WTS_PROCESS_INFOW = @ptrCast(@alignCast(&mem[0]));
    const name_off = (@sizeOf(WTS_PROCESS_INFOW) + 1) & ~@as(usize, 1);
    const wdst: [*]u16 = @ptrCast(@alignCast(&mem[name_off]));
    _ = copyAsciiToUtf16Z(wdst[0..32], "System");
    entry.* = .{
        .SessionId = 1,
        .ProcessId = 4,
        .pProcessName = @ptrCast(wdst),
        .pUserSid = null,
    };
    info_p.* = entry;
    cnt_p.* = 1;
    return true;
}

pub fn wtsQuerySessionInfoA(info_class: u32, out_buf: ?*?*u8, out_bytes: ?*u32) bool {
    const bp = out_buf orelse return false;
    const cb = out_bytes orelse return false;
    const mem = wtsAllocMem() orelse return false;
    switch (info_class) {
        0, 1, 2 => { // InitialProgram, ApplicationName, WorkingDirectory
            mem[0] = 0;
            bp.* = &mem[0];
            cb.* = 1;
            return true;
        },
        4 => { // WTSSessionId
            const v: u32 = 1;
            @memcpy(mem[0..4], std.mem.asBytes(&v));
            bp.* = &mem[0];
            cb.* = 4;
            return true;
        },
        5 => { // WTSUserName
            const n = copyAsciiZ(mem, "Vodka");
            bp.* = &mem[0];
            cb.* = @intCast(n + 1);
            return true;
        },
        6 => { // WTSWinStationName
            const n = copyAsciiZ(mem, "Console");
            bp.* = &mem[0];
            cb.* = @intCast(n + 1);
            return true;
        },
        7, 10 => { // WTSDomainName, WTSClientName
            const n = copyAsciiZ(mem, "VODKA");
            bp.* = &mem[0];
            cb.* = @intCast(n + 1);
            return true;
        },
        8 => { // WTSConnectState -> WTSActive (0)
            const v: u32 = 0;
            @memcpy(mem[0..4], std.mem.asBytes(&v));
            bp.* = &mem[0];
            cb.* = 4;
            return true;
        },
        13 => { // WTSClientDisplay
            const disp: *WTS_CLIENT_DISPLAY = @ptrCast(@alignCast(&mem[0]));
            disp.* = .{};
            bp.* = &mem[0];
            cb.* = @sizeOf(WTS_CLIENT_DISPLAY);
            return true;
        },
        16 => { // WTSClientProtocolType (0 = console)
            const v: u16 = 0;
            @memcpy(mem[0..2], std.mem.asBytes(&v));
            bp.* = &mem[0];
            cb.* = 2;
            return true;
        },
        29 => { // WTSIsRemoteSession (BOOLEAN = 0)
            mem[0] = 0;
            bp.* = &mem[0];
            cb.* = 1;
            return true;
        },
        else => {
            const v: u32 = 0;
            @memcpy(mem[0..4], std.mem.asBytes(&v));
            bp.* = &mem[0];
            cb.* = 4;
            return true;
        },
    }
}

pub fn wtsQuerySessionInfoW(info_class: u32, out_buf: ?*?*u16, out_bytes: ?*u32) bool {
    const bp = out_buf orelse return false;
    const cb = out_bytes orelse return false;
    const mem = wtsAllocMem() orelse return false;
    const wdst: [*]u16 = @ptrCast(@alignCast(&mem[0]));
    const wfirst: *u16 = &wdst[0];
    switch (info_class) {
        0, 1, 2 => {
            wdst[0] = 0;
            bp.* = wfirst;
            cb.* = 2;
            return true;
        },
        4 => { // WTSSessionId
            const v: u32 = 1;
            @memcpy(mem[0..4], std.mem.asBytes(&v));
            bp.* = wfirst;
            cb.* = 4;
            return true;
        },
        5 => { // WTSUserName
            const n = copyAsciiToUtf16Z(wdst[0..64], "Vodka");
            bp.* = wfirst;
            cb.* = @intCast((n + 1) * 2);
            return true;
        },
        6 => { // WTSWinStationName
            const n = copyAsciiToUtf16Z(wdst[0..64], "Console");
            bp.* = wfirst;
            cb.* = @intCast((n + 1) * 2);
            return true;
        },
        7, 10 => { // WTSDomainName, WTSClientName
            const n = copyAsciiToUtf16Z(wdst[0..64], "VODKA");
            bp.* = wfirst;
            cb.* = @intCast((n + 1) * 2);
            return true;
        },
        8 => { // WTSConnectState
            const v: u32 = 0;
            @memcpy(mem[0..4], std.mem.asBytes(&v));
            bp.* = wfirst;
            cb.* = 4;
            return true;
        },
        13 => { // WTSClientDisplay
            const disp: *WTS_CLIENT_DISPLAY = @ptrCast(@alignCast(&mem[0]));
            disp.* = .{};
            bp.* = wfirst;
            cb.* = @sizeOf(WTS_CLIENT_DISPLAY);
            return true;
        },
        16 => { // WTSClientProtocolType
            const v: u16 = 0;
            @memcpy(mem[0..2], std.mem.asBytes(&v));
            bp.* = wfirst;
            cb.* = 2;
            return true;
        },
        29 => { // WTSIsRemoteSession
            mem[0] = 0;
            bp.* = wfirst;
            cb.* = 1;
            return true;
        },
        else => {
            const v: u32 = 0;
            @memcpy(mem[0..4], std.mem.asBytes(&v));
            bp.* = wfirst;
            cb.* = 4;
            return true;
        },
    }
}

pub fn wtsRegisterNotification(hwnd: usize, flags: u32) bool {
    g_wts_lock.lock();
    defer g_wts_lock.unlock();
    for (&g_wts_notifies) |*s| {
        if (s.used and s.hwnd == hwnd) {
            s.flags = flags;
            return true;
        }
    }
    for (&g_wts_notifies) |*s| {
        if (!s.used) {
            s.* = .{ .used = true, .hwnd = hwnd, .flags = flags };
            return true;
        }
    }
    return false;
}

pub fn wtsUnregisterNotification(hwnd: usize) bool {
    g_wts_lock.lock();
    defer g_wts_lock.unlock();
    for (&g_wts_notifies) |*s| {
        if (s.used and s.hwnd == hwnd) {
            s.used = false;
            return true;
        }
    }
    return false;
}

pub fn wtsChannelOpen(name_ptr: ?[*:0]const u8) ?*anyopaque {
    const p = name_ptr orelse return null;
    g_wts_lock.lock();
    defer g_wts_lock.unlock();
    for (&g_wts_channels, 0..) |*ch, i| {
        if (!ch.used) {
            ch.* = .{ .used = true };
            _ = copyAsciiZ(&ch.name, p[0..utf16.lenA(p)]);
            return @ptrFromInt(0x57540001 + i);
        }
    }
    return null;
}

pub fn wtsChannelClose(handle: ?*anyopaque) bool {
    const h = @intFromPtr(handle orelse return false);
    if (h < 0x57540001 or h >= 0x57540001 + g_wts_channels.len) return false;
    g_wts_lock.lock();
    defer g_wts_lock.unlock();
    const idx = h - 0x57540001;
    if (!g_wts_channels[idx].used) return false;
    g_wts_channels[idx].used = false;
    return true;
}

pub fn wtsChannelWrite(handle: ?*anyopaque, data: ?[*]const u8, len: u32, written: ?*u32) bool {
    const h = @intFromPtr(handle orelse return false);
    if (h < 0x57540001 or h >= 0x57540001 + g_wts_channels.len) return false;
    const d = data orelse return false;
    const idx = h - 0x57540001;
    g_wts_lock.lock();
    defer g_wts_lock.unlock();
    const ch = &g_wts_channels[idx];
    if (!ch.used) return false;
    const n: u32 = @intCast(@min(@as(usize, len), ch.buf.len));
    @memcpy(ch.buf[0..n], d[0..n]);
    ch.len = n;
    if (written) |w| w.* = n;
    return true;
}

pub fn wtsChannelRead(handle: ?*anyopaque, data: ?[*]u8, len: u32, read_out: ?*u32) bool {
    const h = @intFromPtr(handle orelse return false);
    if (h < 0x57540001 or h >= 0x57540001 + g_wts_channels.len) return false;
    const d = data orelse return false;
    const idx = h - 0x57540001;
    g_wts_lock.lock();
    defer g_wts_lock.unlock();
    const ch = &g_wts_channels[idx];
    if (!ch.used) return false;
    const n: u32 = @min(len, ch.len);
    if (n > 0) @memcpy(d[0..n], ch.buf[0..n]);
    ch.len = 0;
    if (read_out) |r| r.* = n;
    return true;
}

pub fn wtsChannelPurge(handle: ?*anyopaque) bool {
    const h = @intFromPtr(handle orelse return false);
    if (h < 0x57540001 or h >= 0x57540001 + g_wts_channels.len) return false;
    const idx = h - 0x57540001;
    g_wts_lock.lock();
    defer g_wts_lock.unlock();
    if (!g_wts_channels[idx].used) return false;
    g_wts_channels[idx].len = 0;
    return true;
}

pub fn wtsEnableChildSessions(enable: i32) bool {
    g_wts_child_sessions.store(if (enable != 0) 1 else 0, .release);
    return true;
}

// ============================================================================
// 6. Storage / KTM / VirtDisk / VSS / Filter / WinUSB / Bluetooth
// ============================================================================

// --- Kernel Transaction Manager (ktmw32.dll) ---
pub const TxState = enum(u8) {
    free = 0,
    active = 1,
    committed = 2,
    rolled_back = 3,
};

const KtmTxSlot = struct {
    state: TxState = .free,
    id: Guid = std.mem.zeroes(Guid),
    isolation_level: u32 = 0,
    timeout: u32 = 0,
    desc: [64]u16 = @splat(0),
};

var g_ktm_lock = SpinLock{};
var g_ktm_txs: [32]KtmTxSlot = @splat(.{});
var g_ktm_seq: u32 = 1;

pub fn ktmCreateTransaction(isolation_level: u32, timeout: u32, desc: ?[*:0]const u16) ?*anyopaque {
    g_ktm_lock.lock();
    defer g_ktm_lock.unlock();
    for (&g_ktm_txs, 0..) |*tx, i| {
        if (tx.state == .free) {
            const seq = g_ktm_seq;
            g_ktm_seq +%= 1;
            tx.* = .{
                .state = .active,
                .id = .{
                    .data1 = 0x4B544D00 +% seq,
                    .data2 = @intCast(i),
                    .data3 = 0x4000,
                    .data4 = .{ 0x80, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07 },
                },
                .isolation_level = isolation_level,
                .timeout = timeout,
            };
            if (desc) |d| _ = copyUtf16Z(&tx.desc, d[0..utf16.lenW(d)]);
            return @ptrFromInt(0x4B540001 + i);
        }
    }
    return null;
}

pub fn ktmCommitTransaction(handle: ?*anyopaque) bool {
    const h = @intFromPtr(handle orelse return false);
    if (h < 0x4B540001 or h >= 0x4B540001 + g_ktm_txs.len) return false;
    const idx = h - 0x4B540001;
    g_ktm_lock.lock();
    defer g_ktm_lock.unlock();
    if (g_ktm_txs[idx].state != .active) return false;
    g_ktm_txs[idx].state = .committed;
    return true;
}

pub fn ktmRollbackTransaction(handle: ?*anyopaque) bool {
    const h = @intFromPtr(handle orelse return false);
    if (h < 0x4B540001 or h >= 0x4B540001 + g_ktm_txs.len) return false;
    const idx = h - 0x4B540001;
    g_ktm_lock.lock();
    defer g_ktm_lock.unlock();
    if (g_ktm_txs[idx].state != .active) return false;
    g_ktm_txs[idx].state = .rolled_back;
    return true;
}

pub fn ktmGetTransactionId(handle: ?*anyopaque, out_id: ?*Guid) bool {
    const h = @intFromPtr(handle orelse return false);
    const out = out_id orelse return false;
    if (h < 0x4B540001 or h >= 0x4B540001 + g_ktm_txs.len) return false;
    const idx = h - 0x4B540001;
    g_ktm_lock.lock();
    defer g_ktm_lock.unlock();
    if (g_ktm_txs[idx].state == .free) return false;
    out.* = g_ktm_txs[idx].id;
    return true;
}

// --- Virtual Disk API (virtdisk.dll) ---
pub const VIRTUAL_STORAGE_TYPE = extern struct {
    DeviceId: u32 = 2, // VHD
    VendorId: Guid = std.mem.zeroes(Guid),
};

pub const GET_VIRTUAL_DISK_INFO_SIZE = extern struct {
    Version: u32 = 1,
    _pad: u32 = 0,
    VirtualSize: u64 = 64 * 1024 * 1024,
    PhysicalSize: u64 = 4 * 1024 * 1024,
    BlockSize: u32 = 2 * 1024 * 1024,
    SectorSize: u32 = 512,
};

const VirtDiskSlot = struct {
    used: bool = false,
    attached: bool = false,
    device_id: u32 = 2,
    virtual_size: u64 = 64 * 1024 * 1024,
    path: [128]u16 = @splat(0),
};

var g_vhd_lock = SpinLock{};
var g_vhd_slots: [16]VirtDiskSlot = @splat(.{});

pub fn vhdOpen(storage_type: ?*const VIRTUAL_STORAGE_TYPE, path: ?[*:0]const u16, out_handle: ?*?*anyopaque) u32 {
    const st = storage_type orelse return ERROR_INVALID_PARAMETER;
    const p = path orelse return ERROR_INVALID_PARAMETER;
    const out = out_handle orelse return ERROR_INVALID_PARAMETER;
    g_vhd_lock.lock();
    defer g_vhd_lock.unlock();
    for (&g_vhd_slots, 0..) |*slot, i| {
        if (!slot.used) {
            slot.* = .{ .used = true, .attached = false, .device_id = st.DeviceId };
            _ = copyUtf16Z(&slot.path, p[0..utf16.lenW(p)]);
            out.* = @ptrFromInt(0x56480001 + i);
            return ERROR_SUCCESS;
        }
    }
    return ERROR_NOT_ENOUGH_MEMORY;
}

pub fn vhdAttach(handle: ?*anyopaque) u32 {
    const h = @intFromPtr(handle orelse return ERROR_INVALID_HANDLE);
    if (h < 0x56480001 or h >= 0x56480001 + g_vhd_slots.len) return ERROR_INVALID_HANDLE;
    g_vhd_lock.lock();
    defer g_vhd_lock.unlock();
    const slot = &g_vhd_slots[h - 0x56480001];
    if (!slot.used) return ERROR_INVALID_HANDLE;
    slot.attached = true;
    return ERROR_SUCCESS;
}

pub fn vhdDetach(handle: ?*anyopaque) u32 {
    const h = @intFromPtr(handle orelse return ERROR_INVALID_HANDLE);
    if (h < 0x56480001 or h >= 0x56480001 + g_vhd_slots.len) return ERROR_INVALID_HANDLE;
    g_vhd_lock.lock();
    defer g_vhd_lock.unlock();
    const slot = &g_vhd_slots[h - 0x56480001];
    if (!slot.used) return ERROR_INVALID_HANDLE;
    slot.attached = false;
    return ERROR_SUCCESS;
}

pub fn vhdGetInfo(handle: ?*anyopaque, size_inout: ?*u32, info_buf: ?*anyopaque, size_used: ?*u32) u32 {
    const h = @intFromPtr(handle orelse return ERROR_INVALID_HANDLE);
    if (h < 0x56480001 or h >= 0x56480001 + g_vhd_slots.len) return ERROR_INVALID_HANDLE;
    const sz = size_inout orelse return ERROR_INVALID_PARAMETER;
    const buf = info_buf orelse return ERROR_INVALID_PARAMETER;
    const idx = h - 0x56480001;
    g_vhd_lock.lock();
    defer g_vhd_lock.unlock();
    const slot = &g_vhd_slots[idx];
    if (!slot.used) return ERROR_INVALID_HANDLE;
    const ver_ptr: *u32 = @ptrCast(@alignCast(buf));
    const version = ver_ptr.*;
    if (version == 1) { // GET_VIRTUAL_DISK_INFO_SIZE
        const req: u32 = @sizeOf(GET_VIRTUAL_DISK_INFO_SIZE);
        if (sz.* < req) {
            sz.* = req;
            return ERROR_INSUFFICIENT_BUFFER;
        }
        const out: *GET_VIRTUAL_DISK_INFO_SIZE = @ptrCast(@alignCast(buf));
        out.* = .{ .Version = 1, .VirtualSize = slot.virtual_size };
        if (size_used) |u| u.* = req;
        return ERROR_SUCCESS;
    }
    if (size_used) |u| u.* = @min(sz.*, 24);
    return ERROR_SUCCESS;
}

// --- Filter Manager Library (fltlib.dll) ---
const FltPortSlot = struct {
    used: bool = false,
    name: [64]u16 = @splat(0),
};

var g_flt_lock = SpinLock{};
var g_flt_ports: [16]FltPortSlot = @splat(.{});

pub fn fltConnectPort(port_name: ?[*:0]const u16, out_port: ?*?*anyopaque) i32 {
    const name = port_name orelse return E_INVALIDARG;
    const out = out_port orelse return E_INVALIDARG;
    g_flt_lock.lock();
    defer g_flt_lock.unlock();
    for (&g_flt_ports, 0..) |*slot, i| {
        if (!slot.used) {
            slot.* = .{ .used = true };
            _ = copyUtf16Z(&slot.name, name[0..utf16.lenW(name)]);
            out.* = @ptrFromInt(0x464C0001 + i);
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn fltSendMessage(
    port: ?*anyopaque,
    in_buf: ?*const anyopaque,
    in_len: u32,
    out_buf: ?*anyopaque,
    out_len: u32,
    bytes_returned: ?*u32,
) i32 {
    const h = @intFromPtr(port orelse return E_HANDLE);
    if (h < 0x464C0001 or h >= 0x464C0001 + g_flt_ports.len) return E_HANDLE;
    const ret = bytes_returned orelse return E_INVALIDARG;
    g_flt_lock.lock();
    const valid = g_flt_ports[h - 0x464C0001].used;
    g_flt_lock.unlock();
    if (!valid) return E_HANDLE;
    if (in_buf != null and out_buf != null and in_len > 0 and out_len > 0) {
        const n = @min(in_len, out_len);
        const dst: [*]u8 = @ptrCast(out_buf.?);
        const src: [*]const u8 = @ptrCast(in_buf.?);
        @memcpy(dst[0..n], src[0..n]);
        ret.* = n;
    } else {
        ret.* = 0;
    }
    return S_OK;
}

pub fn fltClose(port: ?*anyopaque) i32 {
    const h = @intFromPtr(port orelse return E_HANDLE);
    if (h < 0x464C0001 or h >= 0x464C0001 + g_flt_ports.len) return E_HANDLE;
    g_flt_lock.lock();
    defer g_flt_lock.unlock();
    g_flt_ports[h - 0x464C0001].used = false;
    return S_OK;
}

// --- WinUSB (winusb.dll) ---
const WinUsbSlot = struct {
    used: bool = false,
    device_handle: ?*anyopaque = null,
    alt_setting: u8 = 0,
    pipe_timeout: u32 = 1000,
};

var g_usb_lock = SpinLock{};
var g_usb_slots: [16]WinUsbSlot = @splat(.{});

pub fn winUsbInitialize(dev_handle: ?*anyopaque, out_iface: ?*?*anyopaque) bool {
    const out = out_iface orelse return false;
    if (dev_handle == null) return false;
    g_usb_lock.lock();
    defer g_usb_lock.unlock();
    for (&g_usb_slots, 0..) |*slot, i| {
        if (!slot.used) {
            slot.* = .{ .used = true, .device_handle = dev_handle, .alt_setting = 0 };
            out.* = @ptrFromInt(0x55530001 + i);
            return true;
        }
    }
    return false;
}

pub fn winUsbFree(iface_handle: ?*anyopaque) bool {
    const h = @intFromPtr(iface_handle orelse return false);
    if (h < 0x55530001 or h >= 0x55530001 + g_usb_slots.len) return false;
    g_usb_lock.lock();
    defer g_usb_lock.unlock();
    const idx = h - 0x55530001;
    if (!g_usb_slots[idx].used) return false;
    g_usb_slots[idx].used = false;
    return true;
}

pub fn winUsbIsValid(iface_handle: ?*anyopaque) bool {
    const h = @intFromPtr(iface_handle orelse return false);
    if (h < 0x55530001 or h >= 0x55530001 + g_usb_slots.len) return false;
    g_usb_lock.lock();
    defer g_usb_lock.unlock();
    return g_usb_slots[h - 0x55530001].used;
}

pub fn winUsbSetAlt(iface_handle: ?*anyopaque, alt: u8) bool {
    const h = @intFromPtr(iface_handle orelse return false);
    if (h < 0x55530001 or h >= 0x55530001 + g_usb_slots.len) return false;
    g_usb_lock.lock();
    defer g_usb_lock.unlock();
    const slot = &g_usb_slots[h - 0x55530001];
    if (!slot.used) return false;
    slot.alt_setting = alt;
    return true;
}

pub fn winUsbGetAlt(iface_handle: ?*anyopaque, out_alt: ?*u8) bool {
    const h = @intFromPtr(iface_handle orelse return false);
    const out = out_alt orelse return false;
    if (h < 0x55530001 or h >= 0x55530001 + g_usb_slots.len) return false;
    g_usb_lock.lock();
    defer g_usb_lock.unlock();
    const slot = &g_usb_slots[h - 0x55530001];
    if (!slot.used) return false;
    out.* = slot.alt_setting;
    return true;
}

// --- Bluetooth APIs (bluetoothapis.dll) ---
pub const BLUETOOTH_RADIO_INFO = extern struct {
    dwSize: u32 = @sizeOf(BLUETOOTH_RADIO_INFO),
    _pad: u32 = 0,
    address: u64 = 0x001122334455,
    szName: [248]u16 = @splat(0),
    ulClassofDevice: u32 = 0x000C0104,
    lmpSubversion: u16 = 0x000B,
    manufacturer: u16 = 0x0006, // Microsoft
};

const BtFindSlot = struct {
    used: bool = false,
    exhausted: bool = false,
};

var g_bt_lock = SpinLock{};
var g_bt_finds: [16]BtFindSlot = @splat(.{});
var g_bt_discoverable = std.atomic.Value(u32).init(1);
var g_bt_connectable = std.atomic.Value(u32).init(1);

pub fn btFindFirstRadio(out_radio: ?*?*anyopaque) ?*anyopaque {
    const out = out_radio orelse return null;
    g_bt_lock.lock();
    defer g_bt_lock.unlock();
    for (&g_bt_finds, 0..) |*slot, i| {
        if (!slot.used) {
            slot.* = .{ .used = true, .exhausted = false };
            out.* = @ptrFromInt(0x42541001); // Virtual Radio 0 handle
            return @ptrFromInt(0x42540001 + i);
        }
    }
    return null;
}

pub fn btFindNextRadio(find_handle: ?*anyopaque, _: ?*?*anyopaque) bool {
    const h = @intFromPtr(find_handle orelse return false);
    if (h < 0x42540001 or h >= 0x42540001 + g_bt_finds.len) return false;
    g_bt_lock.lock();
    defer g_bt_lock.unlock();
    g_bt_finds[h - 0x42540001].exhausted = true;
    return false; // Single virtual radio
}

pub fn btFindRadioClose(find_handle: ?*anyopaque) bool {
    const h = @intFromPtr(find_handle orelse return false);
    if (h < 0x42540001 or h >= 0x42540001 + g_bt_finds.len) return false;
    g_bt_lock.lock();
    defer g_bt_lock.unlock();
    const idx = h - 0x42540001;
    if (!g_bt_finds[idx].used) return false;
    g_bt_finds[idx].used = false;
    return true;
}

pub fn btGetRadioInfo(radio_handle: ?*anyopaque, out_info: ?*BLUETOOTH_RADIO_INFO) u32 {
    if (radio_handle == null) return ERROR_INVALID_HANDLE;
    const info = out_info orelse return ERROR_INVALID_PARAMETER;
    if (info.dwSize < @sizeOf(BLUETOOTH_RADIO_INFO)) return ERROR_REVISION_MISMATCH;
    info.address = 0x001122334455;
    _ = copyAsciiToUtf16Z(&info.szName, "Vodka Virtual Bluetooth Radio");
    info.ulClassofDevice = 0x000C0104;
    info.lmpSubversion = 0x000B;
    info.manufacturer = 0x0006;
    return ERROR_SUCCESS;
}

pub const ERROR_REVISION_MISMATCH: u32 = 1306;

pub fn btIsDiscoverable() bool {
    return g_bt_discoverable.load(.acquire) != 0;
}

pub fn btEnableDiscovery(enable: bool) bool {
    g_bt_discoverable.store(if (enable) 1 else 0, .release);
    return true;
}

pub fn btIsConnectable() bool {
    return g_bt_connectable.load(.acquire) != 0;
}

pub fn btEnableIncoming(enable: bool) bool {
    g_bt_connectable.store(if (enable) 1 else 0, .release);
    return true;
}

// ============================================================================
// 7. SNMP Utility Engine (snmpapi.dll, wsnmp32.dll, inetmib1.dll, mgmtapi.dll)
// ============================================================================

pub const AsnObjectIdentifier = extern struct {
    idLength: u32 = 0,
    ids: ?[*]u32 = null,
};

pub const AsnOctetString = extern struct {
    stream: ?[*]u8 = null,
    length: u32 = 0,
    dynamic: i32 = 0,
};

pub const AsnAny = extern struct {
    asnType: u8 = 0x05, // ASN_NULL
    asnValue: extern union {
        number: i32,
        unsigned32: u32,
        counter64: u64,
        string: AsnOctetString,
        bits: AsnOctetString,
        object: AsnObjectIdentifier,
        sequence: AsnOctetString,
        address: AsnOctetString,
        counter: u32,
        gauge: u32,
        ticks: u32,
        arbitrary: AsnOctetString,
    } = .{ .counter64 = 0 },
};

pub const SnmpVarBind = extern struct {
    name: AsnObjectIdentifier = .{},
    value: AsnAny = .{},
};

pub const SnmpVarBindList = extern struct {
    list: ?[*]SnmpVarBind = null,
    len: u32 = 0,
};

pub const ASN_INTEGER: u8 = 0x02;
pub const ASN_OCTETSTRING: u8 = 0x04;
pub const ASN_NULL: u8 = 0x05;
pub const ASN_OBJECTIDENTIFIER: u8 = 0x06;
pub const ASN_SEQUENCE: u8 = 0x30;
pub const ASN_IPADDRESS: u8 = 0x40;
pub const ASN_COUNTER32: u8 = 0x41;
pub const ASN_GAUGE32: u8 = 0x42;
pub const ASN_TIMETICKS: u8 = 0x43;
pub const ASN_OPAQUE: u8 = 0x44;
pub const ASN_COUNTER64: u8 = 0x46;

const SnmpMemSlot = struct {
    used: bool = false,
    size: u32 = 0,
    data: [1024]u8 align(8) = @splat(0),
};

var g_snmp_lock = SpinLock{};
var g_snmp_mem: [64]SnmpMemSlot = @splat(.{});
var g_snmp_oid_str_buf: [256]u8 = @splat(0);
var g_snmp_uptime = std.atomic.Value(u32).init(100);

pub fn snmpMemAlloc(nbytes: u32) ?*anyopaque {
    if (nbytes == 0 or nbytes > 1024) return null;
    g_snmp_lock.lock();
    defer g_snmp_lock.unlock();
    for (&g_snmp_mem) |*slot| {
        if (!slot.used) {
            slot.used = true;
            slot.size = nbytes;
            @memset(slot.data[0..nbytes], 0);
            return &slot.data[0];
        }
    }
    return null;
}

pub fn snmpMemFree(ptr: ?*anyopaque) void {
    const p = ptr orelse return;
    const addr = @intFromPtr(p);
    g_snmp_lock.lock();
    defer g_snmp_lock.unlock();
    for (&g_snmp_mem) |*slot| {
        if (slot.used and @intFromPtr(&slot.data[0]) == addr) {
            slot.used = false;
            slot.size = 0;
            return;
        }
    }
}

pub fn snmpMemReAlloc(ptr: ?*anyopaque, nbytes: u32) ?*anyopaque {
    if (ptr == null) return snmpMemAlloc(nbytes);
    if (nbytes == 0) {
        snmpMemFree(ptr);
        return null;
    }
    if (nbytes > 1024) return null;
    const addr = @intFromPtr(ptr.?);
    g_snmp_lock.lock();
    defer g_snmp_lock.unlock();
    for (&g_snmp_mem) |*slot| {
        if (slot.used and @intFromPtr(&slot.data[0]) == addr) {
            if (nbytes > slot.size) {
                @memset(slot.data[slot.size..nbytes], 0);
            }
            slot.size = nbytes;
            return &slot.data[0];
        }
    }
    return null;
}

pub fn snmpSvcGetUptime() u32 {
    return g_snmp_uptime.fetchAdd(1, .monotonic);
}

pub fn snmpOidCpy(dst: ?*AsnObjectIdentifier, src: ?*const AsnObjectIdentifier) i32 {
    const d = dst orelse return 0;
    const s = src orelse return 0;
    d.* = .{};
    if (s.idLength == 0 or s.ids == null) return 1;
    const byte_sz = s.idLength * @sizeOf(u32);
    const mem = snmpMemAlloc(byte_sz) orelse return 0;
    const dst_ids: [*]u32 = @ptrCast(@alignCast(mem));
    @memcpy(dst_ids[0..s.idLength], s.ids.?[0..s.idLength]);
    d.idLength = s.idLength;
    d.ids = dst_ids;
    return 1;
}

pub fn snmpOidFree(oid: ?*AsnObjectIdentifier) void {
    const o = oid orelse return;
    if (o.ids) |p| snmpMemFree(p);
    o.ids = null;
    o.idLength = 0;
}

pub fn snmpOidAppend(dst: ?*AsnObjectIdentifier, src: ?*const AsnObjectIdentifier) i32 {
    const d = dst orelse return 0;
    const s = src orelse return 0;
    if (s.idLength == 0 or s.ids == null) return 1;
    const new_len = d.idLength + s.idLength;
    const mem = snmpMemReAlloc(if (d.ids) |p| @as(*anyopaque, p) else null, new_len * @sizeOf(u32)) orelse return 0;
    const dst_ids: [*]u32 = @ptrCast(@alignCast(mem));
    @memcpy(dst_ids[d.idLength..new_len], s.ids.?[0..s.idLength]);
    d.ids = dst_ids;
    d.idLength = new_len;
    return 1;
}

pub fn snmpOidNCmp(a: ?*const AsnObjectIdentifier, b: ?*const AsnObjectIdentifier, max_sub: u32) i32 {
    const oa = a orelse return 0;
    const ob = b orelse return 0;
    const n = @min(@min(oa.idLength, ob.idLength), max_sub);
    for (0..n) |i| {
        const va = oa.ids.?[i];
        const vb = ob.ids.?[i];
        if (va < vb) return -1;
        if (va > vb) return 1;
    }
    if (n == max_sub) return 0;
    if (oa.idLength < ob.idLength) return -1;
    if (oa.idLength > ob.idLength) return 1;
    return 0;
}

pub fn snmpOidCmp(a: ?*const AsnObjectIdentifier, b: ?*const AsnObjectIdentifier) i32 {
    const oa = a orelse return 0;
    const ob = b orelse return 0;
    return snmpOidNCmp(oa, ob, @max(oa.idLength, ob.idLength));
}

pub fn snmpIdsToA(ids: ?[*]const u32, id_len: u32) ?[*:0]u8 {
    g_snmp_lock.lock();
    defer g_snmp_lock.unlock();
    var pos: usize = 0;
    if (ids) |arr| {
        for (0..id_len) |i| {
            if (i > 0 and pos < g_snmp_oid_str_buf.len - 1) {
                g_snmp_oid_str_buf[pos] = '.';
                pos += 1;
            }
            var num_buf: [16]u8 = undefined;
            const num_s = std.fmt.bufPrint(&num_buf, "{d}", .{arr[i]}) catch break;
            const n = @min(num_s.len, g_snmp_oid_str_buf.len - 1 - pos);
            @memcpy(g_snmp_oid_str_buf[pos .. pos + n], num_s[0..n]);
            pos += n;
        }
    }
    g_snmp_oid_str_buf[pos] = 0;
    return @ptrCast(&g_snmp_oid_str_buf[0]);
}

pub fn snmpOctetsCpy(dst: ?*AsnOctetString, src: ?*const AsnOctetString) i32 {
    const d = dst orelse return 0;
    const s = src orelse return 0;
    d.* = .{};
    if (s.length == 0 or s.stream == null) return 1;
    const mem = snmpMemAlloc(s.length) orelse return 0;
    const dst_b: [*]u8 = @ptrCast(mem);
    @memcpy(dst_b[0..s.length], s.stream.?[0..s.length]);
    d.stream = dst_b;
    d.length = s.length;
    d.dynamic = 1;
    return 1;
}

pub fn snmpOctetsFree(oct: ?*AsnOctetString) void {
    const o = oct orelse return;
    if (o.dynamic != 0) {
        if (o.stream) |p| snmpMemFree(p);
    }
    o.stream = null;
    o.length = 0;
    o.dynamic = 0;
}

pub fn snmpOctetsNCmp(a: ?*const AsnOctetString, b: ?*const AsnOctetString, max_chars: u32) i32 {
    const oa = a orelse return 0;
    const ob = b orelse return 0;
    const n = @min(@min(oa.length, ob.length), max_chars);
    for (0..n) |i| {
        const ca = oa.stream.?[i];
        const cb = ob.stream.?[i];
        if (ca < cb) return -1;
        if (ca > cb) return 1;
    }
    if (n == max_chars) return 0;
    if (oa.length < ob.length) return -1;
    if (oa.length > ob.length) return 1;
    return 0;
}

pub fn snmpAsnAnyCpy(dst: ?*AsnAny, src: ?*const AsnAny) i32 {
    const d = dst orelse return 0;
    const s = src orelse return 0;
    d.asnType = s.asnType;
    switch (s.asnType) {
        ASN_OBJECTIDENTIFIER => return snmpOidCpy(&d.asnValue.object, &s.asnValue.object),
        ASN_OCTETSTRING, ASN_SEQUENCE, ASN_IPADDRESS, ASN_OPAQUE => return snmpOctetsCpy(&d.asnValue.string, &s.asnValue.string),
        else => {
            d.asnValue = s.asnValue;
            return 1;
        },
    }
}

pub fn snmpAsnAnyFree(val: ?*AsnAny) void {
    const v = val orelse return;
    switch (v.asnType) {
        ASN_OBJECTIDENTIFIER => snmpOidFree(&v.asnValue.object),
        ASN_OCTETSTRING, ASN_SEQUENCE, ASN_IPADDRESS, ASN_OPAQUE => snmpOctetsFree(&v.asnValue.string),
        else => {},
    }
    v.asnType = ASN_NULL;
}

pub fn snmpVarBindCpy(dst: ?*SnmpVarBind, src: ?*const SnmpVarBind) i32 {
    const d = dst orelse return 0;
    const s = src orelse return 0;
    if (snmpOidCpy(&d.name, &s.name) == 0) return 0;
    if (snmpAsnAnyCpy(&d.value, &s.value) == 0) {
        snmpOidFree(&d.name);
        return 0;
    }
    return 1;
}

pub fn snmpVarBindFree(vb: ?*SnmpVarBind) void {
    const v = vb orelse return;
    snmpOidFree(&v.name);
    snmpAsnAnyFree(&v.value);
}

pub fn snmpVarBindListCpy(dst: ?*SnmpVarBindList, src: ?*const SnmpVarBindList) i32 {
    const d = dst orelse return 0;
    const s = src orelse return 0;
    d.* = .{};
    if (s.len == 0 or s.list == null) return 1;
    const mem = snmpMemAlloc(s.len * @sizeOf(SnmpVarBind)) orelse return 0;
    const arr: [*]SnmpVarBind = @ptrCast(@alignCast(mem));
    for (0..s.len) |i| {
        if (snmpVarBindCpy(&arr[i], &s.list.?[i]) == 0) {
            for (0..i) |j| snmpVarBindFree(&arr[j]);
            snmpMemFree(mem);
            return 0;
        }
    }
    d.list = arr;
    d.len = s.len;
    return 1;
}

pub fn snmpVarBindListFree(vbl: ?*SnmpVarBindList) void {
    const l = vbl orelse return;
    if (l.list) |arr| {
        for (0..l.len) |i| snmpVarBindFree(&arr[i]);
        snmpMemFree(arr);
    }
    l.list = null;
    l.len = 0;
}

// --- NetDDE Share Pool (nddeapi.dll) ---
const NddeShareSlot = struct {
    used: bool = false,
    trusted: bool = false,
    name: [64]u8 = @splat(0),
};

var g_ndde_lock = SpinLock{};
var g_ndde_shares: [16]NddeShareSlot = @splat(.{});

pub fn nddeShareAdd(name: []const u8) u32 {
    if (name.len == 0 or name.len >= 64) return 17; // NDDE_INVALID_SHARE
    g_ndde_lock.lock();
    defer g_ndde_lock.unlock();
    for (g_ndde_shares) |s| {
        if (s.used and utf16.eqlAsciiIgnoreCase(s.name[0..utf16.lenA(@ptrCast(&s.name))], name)) {
            return 22; // NDDE_SHARE_ALREADY_EXIST
        }
    }
    for (&g_ndde_shares) |*s| {
        if (!s.used) {
            s.* = .{ .used = true, .trusted = false };
            _ = copyAsciiZ(&s.name, name);
            return 0; // NDDE_NO_ERROR
        }
    }
    return 14; // NDDE_OUT_OF_MEMORY
}

pub fn nddeShareDel(name: []const u8) u32 {
    g_ndde_lock.lock();
    defer g_ndde_lock.unlock();
    for (&g_ndde_shares) |*s| {
        if (s.used and utf16.eqlAsciiIgnoreCase(s.name[0..utf16.lenA(@ptrCast(&s.name))], name)) {
            s.used = false;
            return 0;
        }
    }
    return 23; // NDDE_SHARE_NOT_EXIST
}

pub fn nddeShareSetTrusted(name: []const u8, trusted: bool) u32 {
    g_ndde_lock.lock();
    defer g_ndde_lock.unlock();
    for (&g_ndde_shares) |*s| {
        if (s.used and utf16.eqlAsciiIgnoreCase(s.name[0..utf16.lenA(@ptrCast(&s.name))], name)) {
            s.trusted = trusted;
            return 0;
        }
    }
    return 23;
}

// ============================================================================
// 8. Generic COM Service Object Builder (TaskSchd, MSTask, BITS, WU, WPC, VSS)
// ============================================================================

pub fn makeSimpleComObject(comptime primary_iid: Guid) type {
    return struct {
        fn qi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
            const id = riid orelse {
                ppv.* = null;
                return E_POINTER;
            };
            if (id.eql(IID_IUnknown) or id.eql(IID_IDispatch) or id.eql(primary_iid)) {
                ppv.* = self;
                return S_OK;
            }
            ppv.* = null;
            return E_NOINTERFACE;
        }

        const vtbl = com_base.IUnknownVtbl{
            .QueryInterface = qi,
            .AddRef = com_base.staticAddRef,
            .Release = com_base.staticRelease,
        };

        pub var obj = ComObject{ .lpVtbl = &vtbl };

        fn create(riid: ?*const Guid, ppv: *?*anyopaque) i32 {
            return qi(&obj, riid, ppv);
        }

        pub const Factory = makeClassFactory(create);
    };
}

// ============================================================================
// Unit Tests
// ============================================================================

test "Power management scheme, AC/DC values, capabilities & notifications" {
    var caps: SYSTEM_POWER_CAPABILITIES = undefined;
    try std.testing.expect(powerGetCapabilities(&caps));
    try std.testing.expectEqual(@as(u8, 1), caps.SystemS3);
    try std.testing.expectEqual(@as(u8, 1), caps.SystemS5);

    var p_guid: ?*Guid = null;
    try std.testing.expectEqual(ERROR_SUCCESS, powerGetActiveScheme(&p_guid));
    try std.testing.expect(p_guid.?.eql(GUID_TYPICAL_POWER_SAVINGS));

    try std.testing.expectEqual(ERROR_SUCCESS, powerSetActiveScheme(&GUID_MIN_POWER_SAVINGS));
    try std.testing.expectEqual(ERROR_SUCCESS, powerGetActiveScheme(&p_guid));
    try std.testing.expect(p_guid.?.eql(GUID_MIN_POWER_SAVINGS));

    try std.testing.expectEqual(ERROR_SUCCESS, powerWriteValueIndex(true, &GUID_MIN_POWER_SAVINGS, null, null, 77));
    var out_buf: [4]u8 = undefined;
    var sz: u32 = 4;
    var rtype: u32 = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, powerReadValue(true, &GUID_MIN_POWER_SAVINGS, null, null, &rtype, &out_buf, &sz));
    try std.testing.expectEqual(@as(u32, 77), std.mem.bytesToValue(u32, &out_buf));

    var notify_h: ?*anyopaque = null;
    try std.testing.expectEqual(ERROR_SUCCESS, powerRegisterNotification(0, null, null, &notify_h));
    try std.testing.expect(notify_h != null);
    try std.testing.expectEqual(ERROR_SUCCESS, powerUnregisterNotification(notify_h));

    // Reset active scheme
    _ = powerSetActiveScheme(&GUID_TYPICAL_POWER_SAVINGS);
}

test "Restart Manager session lifecycle" {
    var handle: u32 = 0;
    var key: [64]u16 = @splat(0);
    try std.testing.expectEqual(ERROR_SUCCESS, rmStartSession(&handle, 0, &key));
    try std.testing.expect(handle != 0);

    const procs = [_]RM_UNIQUE_PROCESS{.{ .dwProcessId = 1234 }};
    try std.testing.expectEqual(ERROR_SUCCESS, rmRegisterResources(handle, 0, null, 1, &procs, 0, null));

    var needed: u32 = 0;
    var count: u32 = 4;
    var infos: [4]RM_PROCESS_INFO = undefined;
    var reasons: u32 = 99;
    try std.testing.expectEqual(ERROR_SUCCESS, rmGetList(handle, &needed, &count, &infos, &reasons));
    try std.testing.expectEqual(@as(u32, 1), needed);
    try std.testing.expectEqual(@as(u32, 1), count);
    try std.testing.expectEqual(@as(u32, 1234), infos[0].Process.dwProcessId);
    try std.testing.expectEqual(@as(u32, 0), reasons);

    try std.testing.expectEqual(ERROR_SUCCESS, rmShutdown(handle, 0, null));
    try std.testing.expectEqual(ERROR_SUCCESS, rmRestart(handle, 0, null));
    try std.testing.expectEqual(ERROR_SUCCESS, rmEndSession(handle));
}

test "UserEnv block, expansion, Branding, MLang & Licensing" {
    var env_blk: ?*anyopaque = null;
    try std.testing.expect(userenvCreateBlock(&env_blk));
    try std.testing.expect(env_blk != null);
    try std.testing.expect(userenvDestroyBlock(env_blk));

    var exp_buf: [128]u8 = undefined;
    try std.testing.expect(userenvExpandA("%USERPROFILE%\\Docs", &exp_buf, exp_buf.len));
    try std.testing.expectEqualStrings("C:\\Users\\Vodka\\Docs", exp_buf[0..utf16.lenA(@ptrCast(&exp_buf))]);

    var fmt_w: [32]u16 = undefined;
    _ = copyAsciiToUtf16Z(&fmt_w, "%WINDOWS_LONG%");
    const branded = brandingFormatString(@ptrCast(&fmt_w)).?;
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(branded[0..utf16.lenW(branded)], "Windows 10 Pro"));

    var lcid: u32 = 0;
    try std.testing.expectEqual(S_OK, mlangRfc1766ToLcidA(&lcid, "en-us"));
    try std.testing.expectEqual(@as(u32, 0x0409), lcid);

    var rfc: [16]u8 = undefined;
    try std.testing.expectEqual(S_OK, mlangLcidToRfc1766A(0x0411, &rfc, 16));
    try std.testing.expectEqualStrings("ja-jp", rfc[0..utf16.lenA(@ptrCast(&rfc))]);

    var sl_h: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, slOpen(&sl_h));
    var prod_w: [32]u16 = undefined;
    _ = copyAsciiToUtf16Z(&prod_w, "Kernel-ProductInfo");
    var dw: u32 = 0;
    try std.testing.expectEqual(S_OK, slGetWindowsInformationDWORD(@ptrCast(&prod_w), &dw));
    try std.testing.expectEqual(@as(u32, 48), dw);
    try std.testing.expectEqual(S_OK, slClose(sl_h));
}

test "PDH query/counter pool, WevtAPI, WTS, KTM, VirtDisk, BT & SNMP" {
    var q: ?*anyopaque = null;
    var c: ?*anyopaque = null;
    try std.testing.expectEqual(ERROR_SUCCESS, pdhOpenQuery(0, &q));
    try std.testing.expectEqual(ERROR_SUCCESS, pdhAddCounterA(q, "\\Processor(_Total)\\% Processor Time", 0, &c));
    try std.testing.expectEqual(ERROR_SUCCESS, pdhCollectQueryData(q));
    var fval: PDH_FMT_COUNTERVALUE = undefined;
    try std.testing.expectEqual(ERROR_SUCCESS, pdhGetFormattedCounterValue(c, PDH_FMT_DOUBLE, null, &fval));
    try std.testing.expect(fval.u.doubleValue > 0.0);
    try std.testing.expectEqual(ERROR_SUCCESS, pdhCloseQuery(q));

    const ch_enum = evtAllocHandle(.channel_enum, null).?;
    var ch_buf: [64]u16 = undefined;
    var used: u32 = 0;
    try std.testing.expect(evtNextChannelPath(ch_enum, 64, &ch_buf, &used));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(ch_buf[0 .. used - 1], "Application"));
    try std.testing.expect(evtCloseHandle(ch_enum));

    var sessions: ?*WTS_SESSION_INFOA = null;
    var scount: u32 = 0;
    try std.testing.expect(wtsEnumerateSessionsA(&sessions, &scount));
    try std.testing.expectEqual(@as(u32, 1), scount);
    try std.testing.expectEqual(@as(u32, 1), sessions.?.SessionId);
    wtsFreeMem(sessions);

    const tx = ktmCreateTransaction(0, 0, null).?;
    try std.testing.expect(ktmCommitTransaction(tx));
    try std.testing.expect(!ktmRollbackTransaction(tx));

    var radio_h: ?*anyopaque = null;
    const find_h = btFindFirstRadio(&radio_h).?;
    var rinfo = BLUETOOTH_RADIO_INFO{};
    try std.testing.expectEqual(ERROR_SUCCESS, btGetRadioInfo(radio_h, &rinfo));
    try std.testing.expectEqual(@as(u64, 0x001122334455), rinfo.address);
    try std.testing.expect(btFindRadioClose(find_h));

    var raw_ids = [_]u32{ 1, 3, 6, 1, 2, 1 };
    const src_oid = AsnObjectIdentifier{ .idLength = raw_ids.len, .ids = &raw_ids };
    var dst_oid = AsnObjectIdentifier{};
    try std.testing.expectEqual(@as(i32, 1), snmpOidCpy(&dst_oid, &src_oid));
    try std.testing.expectEqual(@as(i32, 0), snmpOidCmp(&src_oid, &dst_oid));
    const oid_str = snmpIdsToA(dst_oid.ids, dst_oid.idLength).?;
    try std.testing.expectEqualStrings("1.3.6.1.2.1", oid_str[0..utf16.lenA(oid_str)]);
    snmpOidFree(&dst_oid);
}
