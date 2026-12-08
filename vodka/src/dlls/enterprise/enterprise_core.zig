// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Unified from-scratch Vodka Enterprise Engine (enterprise_core.zig):
//   - ODBC 3.8 Driver Manager & Installer (odbc32, odbccp32)
//   - OLEDB / ADO / InfoSoft COM Servers (oledb32, msado15, msdaps, msdasql, infosoft)
//   - Active Directory / NTDS / MAPI / CDO (activeds, adsldp, dsquery, dsuiext, ntdsapi, objsel, mapi32, vodkamapi, cdosys)
//   - .NET CLR Hosting / Fusion GAC / WinSxS / C++/CX / CRT0 / XtaJIT64 (mscoree, fusion, sxs, vccorlib140, vodkacrt0, xtajit64)
//   - Print / TWAIN / WIM / OPC / Explorer / Ctl3D / Control Panel (compstui, ntprint, prntvpt, winprint, twaindsm, wiaservc, wimgapi, opcservices, packager, explorerframe, ctl3d32, appwiz, desk, mmcndmgr)
//   - SmartCard PC/SC / TAPI 2.x / SerialUI / CAPI 2.0 / Identity / DRM / WSD (winscard, scardsvr, tapi32, serialui, capi2032, msident, msdrm, msisys, wsdapi)
//
// Portable across x86_64-windows, i386-windows, aarch64-windows, and host zig test
// with link_libc = false and zero 64-bit atomics (std.atomic.Value(u32) only).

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
pub const HRESULT_FROM_WIN32_FILE_NOT_FOUND: i32 = @bitCast(@as(u32, 0x80070002));
pub const HRESULT_FROM_WIN32_INSUFFICIENT_BUFFER: i32 = @bitCast(@as(u32, 0x8007007A));
pub const CLR_E_SHIM_RUNTIMELOAD: i32 = @bitCast(@as(u32, 0x80131700));
pub const FUSION_E_INVALID_NAME: i32 = @bitCast(@as(u32, 0x80131047));

// Win32 Error Codes
pub const ERROR_SUCCESS: u32 = abi.ERROR_SUCCESS;
pub const ERROR_FILE_NOT_FOUND: u32 = abi.ERROR_FILE_NOT_FOUND;
pub const ERROR_INVALID_HANDLE: u32 = abi.ERROR_INVALID_HANDLE;
pub const ERROR_NOT_ENOUGH_MEMORY: u32 = abi.ERROR_NOT_ENOUGH_MEMORY;
pub const ERROR_OUTOFMEMORY: u32 = abi.ERROR_OUTOFMEMORY;
pub const ERROR_NOT_SUPPORTED: u32 = abi.ERROR_NOT_SUPPORTED;
pub const ERROR_INVALID_PARAMETER: u32 = abi.ERROR_INVALID_PARAMETER;
pub const ERROR_INSUFFICIENT_BUFFER: u32 = abi.ERROR_INSUFFICIENT_BUFFER;
pub const ERROR_NO_MORE_ITEMS: u32 = abi.ERROR_NO_MORE_ITEMS;
pub const ERROR_BUFFER_OVERFLOW: u32 = 111;
pub const ERROR_INVALID_DATA: u32 = 13;

pub const IID_IUnknown = abi.IID_IUnknown;
pub const IID_IClassFactory = abi.IID_IClassFactory;
pub const IID_IDispatch = abi.IID_IDispatch;

// ============================================================================
// Shared Spinlock (32-bit atomic only) & Generic COM Factory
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

pub fn copyCString(dst: []u8, src: []const u8) usize {
    if (dst.len == 0) return 0;
    const n = @min(dst.len - 1, src.len);
    if (n > 0) @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
    return n;
}

pub fn copyWStringFromAscii(dst: []u16, src: []const u8) usize {
    return utf16.asciiToUtf16Buf(src, dst);
}

pub fn copyWString(dst: []u16, src: []const u16) usize {
    if (dst.len == 0) return 0;
    const n = @min(dst.len - 1, src.len);
    if (n > 0) @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
    return n;
}

pub fn sliceFromCString(ptr: ?[*:0]const u8) []const u8 {
    const p = ptr orelse return "";
    return p[0..utf16.lenA(p)];
}

pub fn sliceFromWString(ptr: ?[*:0]const u16) []const u16 {
    const p = ptr orelse return &.{};
    return p[0..utf16.lenW(p)];
}

// ============================================================================
// Fixed-Capacity Linked Heap Pool (ADs / MAPI / WSD / C++/CX / PrintTicket)
// ============================================================================

const HEAP_SLOTS: usize = 128;
const HEAP_SLOT_BYTES: usize = 1024;
const HEAP_NO_PARENT: u16 = 0xFFFF;

const HeapSlot = struct {
    in_use: bool = false,
    size: u32 = 0,
    parent: u16 = HEAP_NO_PARENT,
    data: [HEAP_SLOT_BYTES]u8 align(16) = @splat(0),
};

var g_heap_lock = SpinLock{};
var g_heap_slots: [HEAP_SLOTS]HeapSlot = @splat(.{});

fn heapIndexFromPtr(ptr: *anyopaque) ?usize {
    const addr = @intFromPtr(ptr);
    for (0..HEAP_SLOTS) |i| {
        if (addr == @intFromPtr(&g_heap_slots[i].data[0])) return i;
    }
    return null;
}

pub fn heapAlloc(size: usize, parent_ptr: ?*anyopaque) ?*anyopaque {
    if (size > HEAP_SLOT_BYTES) return null;
    const alloc_sz: u32 = @intCast(if (size == 0) 1 else size);
    g_heap_lock.lock();
    defer g_heap_lock.unlock();

    var parent_idx: u16 = HEAP_NO_PARENT;
    if (parent_ptr) |p| {
        if (heapIndexFromPtr(p)) |idx| {
            if (g_heap_slots[idx].in_use) {
                parent_idx = @intCast(idx);
            }
        }
    }

    for (0..HEAP_SLOTS) |i| {
        if (!g_heap_slots[i].in_use) {
            g_heap_slots[i].in_use = true;
            g_heap_slots[i].size = alloc_sz;
            g_heap_slots[i].parent = parent_idx;
            @memset(g_heap_slots[i].data[0..alloc_sz], 0);
            return @ptrCast(&g_heap_slots[i].data[0]);
        }
    }
    return null;
}

pub fn heapRealloc(ptr: ?*anyopaque, old_size: usize, new_size: usize) ?*anyopaque {
    if (ptr == null) return heapAlloc(new_size, null);
    if (new_size > HEAP_SLOT_BYTES) return null;
    g_heap_lock.lock();
    defer g_heap_lock.unlock();

    const idx = heapIndexFromPtr(ptr.?) orelse return null;
    if (!g_heap_slots[idx].in_use) return null;
    const prev_sz = @min(@as(usize, g_heap_slots[idx].size), old_size);
    if (new_size > prev_sz) {
        @memset(g_heap_slots[idx].data[prev_sz..new_size], 0);
    }
    g_heap_slots[idx].size = @intCast(if (new_size == 0) 1 else new_size);
    return ptr;
}

pub fn heapAttach(parent_ptr: ?*anyopaque, child_ptr: ?*anyopaque) bool {
    const p = parent_ptr orelse return false;
    const c = child_ptr orelse return false;
    g_heap_lock.lock();
    defer g_heap_lock.unlock();
    const pidx = heapIndexFromPtr(p) orelse return false;
    const cidx = heapIndexFromPtr(c) orelse return false;
    if (!g_heap_slots[pidx].in_use or !g_heap_slots[cidx].in_use or pidx == cidx) return false;
    g_heap_slots[cidx].parent = @intCast(pidx);
    return true;
}

pub fn heapDetach(child_ptr: ?*anyopaque) bool {
    const c = child_ptr orelse return false;
    g_heap_lock.lock();
    defer g_heap_lock.unlock();
    const cidx = heapIndexFromPtr(c) orelse return false;
    if (!g_heap_slots[cidx].in_use) return false;
    g_heap_slots[cidx].parent = HEAP_NO_PARENT;
    return true;
}

fn heapFreeRecursiveLocked(idx: usize) void {
    if (!g_heap_slots[idx].in_use) return;
    g_heap_slots[idx].in_use = false;
    g_heap_slots[idx].size = 0;
    g_heap_slots[idx].parent = HEAP_NO_PARENT;
    for (0..HEAP_SLOTS) |i| {
        if (g_heap_slots[i].in_use and g_heap_slots[i].parent == @as(u16, @intCast(idx))) {
            heapFreeRecursiveLocked(i);
        }
    }
}

pub fn heapFree(ptr: ?*anyopaque) bool {
    const p = ptr orelse return true;
    g_heap_lock.lock();
    defer g_heap_lock.unlock();
    const idx = heapIndexFromPtr(p) orelse return false;
    if (!g_heap_slots[idx].in_use) return false;
    heapFreeRecursiveLocked(idx);
    return true;
}

// ============================================================================
// 1. ODBC 3.8 Driver Manager & Installer (odbc32.dll, odbccp32.dll)
// ============================================================================

pub const SQL_SUCCESS: i16 = 0;
pub const SQL_SUCCESS_WITH_INFO: i16 = 1;
pub const SQL_NO_DATA: i16 = 100;
pub const SQL_ERROR: i16 = -1;
pub const SQL_INVALID_HANDLE: i16 = -2;
pub const SQL_NTS: i32 = -3;

pub const SQL_HANDLE_ENV: i16 = 1;
pub const SQL_HANDLE_DBC: i16 = 2;
pub const SQL_HANDLE_STMT: i16 = 3;
pub const SQL_HANDLE_DESC: i16 = 4;

pub const SQL_ATTR_ODBC_VERSION: i32 = 200;
pub const SQL_ATTR_CONNECTION_POOLING: i32 = 201;
pub const SQL_ATTR_CP_MATCH: i32 = 202;
pub const SQL_ATTR_OUTPUT_NTS: i32 = 10001;

pub const SQL_OV_ODBC2: usize = 2;
pub const SQL_OV_ODBC3: usize = 3;
pub const SQL_OV_ODBC3_80: usize = 380;

pub const SQL_ATTR_ACCESS_MODE: i32 = 101;
pub const SQL_ATTR_AUTOCOMMIT: i32 = 102;
pub const SQL_ATTR_LOGIN_TIMEOUT: i32 = 103;
pub const SQL_ATTR_TXN_ISOLATION: i32 = 108;
pub const SQL_ATTR_CURRENT_CATALOG: i32 = 109;

pub const SQL_FETCH_NEXT: u16 = 1;
pub const SQL_FETCH_FIRST: u16 = 2;
pub const SQL_FETCH_FIRST_USER: u16 = 31;
pub const SQL_FETCH_FIRST_SYSTEM: u16 = 32;

pub const SQL_DRIVER_NAME: u16 = 6;
pub const SQL_DRIVER_VER: u16 = 7;
pub const SQL_DBMS_NAME: u16 = 17;
pub const SQL_DBMS_VER: u16 = 18;
pub const SQL_DATA_SOURCE_NAME: u16 = 2;
pub const SQL_ODBC_VER: u16 = 10;

pub const ODBC_ADD_DSN: u16 = 1;
pub const ODBC_CONFIG_DSN: u16 = 2;
pub const ODBC_REMOVE_DSN: u16 = 3;
pub const ODBC_ADD_SYS_DSN: u16 = 4;
pub const ODBC_CONFIG_SYS_DSN: u16 = 5;
pub const ODBC_REMOVE_SYS_DSN: u16 = 6;

const ODBC_MAX_HANDLES: usize = 64;
const ODBC_HANDLE_BASE: usize = 0x0DBC0001;
const ODBC_MAX_DSNS: usize = 16;

const OdbcHandle = struct {
    in_use: bool = false,
    handle_type: i16 = 0,
    parent_idx: i16 = -1,
    odbc_version: u32 = 3,
    conn_pooling: u32 = 0,
    cp_match: u32 = 0,
    output_nts: u32 = 1,
    autocommit: u32 = 1,
    login_timeout: u32 = 15,
    access_mode: u32 = 0,
    txn_isolation: u32 = 2,
    connected: bool = false,
    cursor_open: bool = false,
    row_index: u32 = 0,
    row_count: i32 = 0,
    num_cols: i16 = 0,
    enum_dsn_idx: usize = 0,
    enum_drv_idx: usize = 0,
    dsn: [64]u8 = @splat(0),
    conn_str: [256]u8 = @splat(0),
    last_sql: [256]u8 = @splat(0),
    cursor_name: [64]u8 = @splat(0),
    has_diag: bool = false,
    sqlstate: [6]u8 = .{ '0', '0', '0', '0', '0', 0 },
    native_err: i32 = 0,
    diag_msg: [128]u8 = @splat(0),
};

const OdbcDsnEntry = struct {
    in_use: bool = false,
    is_system: bool = false,
    name: [64]u8 = @splat(0),
    driver: [64]u8 = @splat(0),
};

const OdbcDriverDesc = struct {
    name: []const u8,
    attrs: []const u8,
};

const g_builtin_odbc_drivers = [_]OdbcDriverDesc{
    .{ .name = "Vodka ODBC Driver", .attrs = "Description=Vodka From-Scratch ODBC 3.8 Driver" },
    .{ .name = "SQL Server", .attrs = "Description=Vodka SQL Server Wire Driver" },
    .{ .name = "SQLite3 ODBC Driver", .attrs = "Description=Vodka SQLite3 Driver" },
};

var g_odbc_lock = SpinLock{};
var g_odbc_handles: [ODBC_MAX_HANDLES]OdbcHandle = @splat(.{});
var g_odbc_dsns: [ODBC_MAX_DSNS]OdbcDsnEntry = initDefaultDsns();
var g_odbc_config_mode: u16 = 0; // ODBC_BOTH_DSN
var g_odbc_inst_err_code: u32 = 0;
var g_odbc_inst_err_msg: [128]u8 = @splat(0);

fn initDefaultDsns() [ODBC_MAX_DSNS]OdbcDsnEntry {
    var list: [ODBC_MAX_DSNS]OdbcDsnEntry = @splat(.{});
    list[0].in_use = true;
    list[0].is_system = true;
    @memcpy(list[0].name[0..12], "VodkaDefault");
    @memcpy(list[0].driver[0..17], "Vodka ODBC Driver");
    return list;
}

fn odbcIdxFromHandle(handle: usize) ?usize {
    if (handle < ODBC_HANDLE_BASE) return null;
    const idx = handle - ODBC_HANDLE_BASE;
    if (idx >= ODBC_MAX_HANDLES) return null;
    if (!g_odbc_handles[idx].in_use) return null;
    return idx;
}

fn odbcSetDiagLocked(idx: usize, state: []const u8, native_err: i32, msg: []const u8) void {
    g_odbc_handles[idx].has_diag = true;
    const sn = @min(state.len, 5);
    @memset(&g_odbc_handles[idx].sqlstate, 0);
    @memcpy(g_odbc_handles[idx].sqlstate[0..sn], state[0..sn]);
    g_odbc_handles[idx].native_err = native_err;
    _ = copyCString(&g_odbc_handles[idx].diag_msg, msg);
}

fn odbcClearDiagLocked(idx: usize) void {
    g_odbc_handles[idx].has_diag = false;
    g_odbc_handles[idx].native_err = 0;
    g_odbc_handles[idx].sqlstate = .{ '0', '0', '0', '0', '0', 0 };
    g_odbc_handles[idx].diag_msg[0] = 0;
}

pub fn odbcAllocHandle(handle_type: i16, input_handle: usize, output_ptr: ?*usize) i16 {
    const out = output_ptr orelse return SQL_ERROR;
    out.* = 0;

    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();

    var parent_idx: i16 = -1;
    switch (handle_type) {
        SQL_HANDLE_ENV => {
            if (input_handle != 0) return SQL_INVALID_HANDLE;
        },
        SQL_HANDLE_DBC => {
            const pidx = odbcIdxFromHandle(input_handle) orelse return SQL_INVALID_HANDLE;
            if (g_odbc_handles[pidx].handle_type != SQL_HANDLE_ENV) return SQL_INVALID_HANDLE;
            parent_idx = @intCast(pidx);
        },
        SQL_HANDLE_STMT, SQL_HANDLE_DESC => {
            const pidx = odbcIdxFromHandle(input_handle) orelse return SQL_INVALID_HANDLE;
            if (g_odbc_handles[pidx].handle_type != SQL_HANDLE_DBC) return SQL_INVALID_HANDLE;
            parent_idx = @intCast(pidx);
        },
        else => return SQL_ERROR,
    }

    for (0..ODBC_MAX_HANDLES) |i| {
        if (!g_odbc_handles[i].in_use) {
            g_odbc_handles[i] = .{
                .in_use = true,
                .handle_type = handle_type,
                .parent_idx = parent_idx,
            };
            out.* = ODBC_HANDLE_BASE + i;
            return SQL_SUCCESS;
        }
    }
    return SQL_ERROR;
}

pub fn odbcFreeHandle(handle_type: i16, handle: usize) i16 {
    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();

    const idx = odbcIdxFromHandle(handle) orelse return SQL_INVALID_HANDLE;
    if (g_odbc_handles[idx].handle_type != handle_type) return SQL_INVALID_HANDLE;

    // Ensure no child handles remain open.
    for (0..ODBC_MAX_HANDLES) |i| {
        if (g_odbc_handles[i].in_use and g_odbc_handles[i].parent_idx == @as(i16, @intCast(idx))) {
            odbcSetDiagLocked(idx, "HY010", 0, "Function sequence error: child handles still allocated");
            return SQL_ERROR;
        }
    }

    g_odbc_handles[idx] = .{};
    return SQL_SUCCESS;
}

pub fn odbcSetEnvAttr(env_handle: usize, attr: i32, value: ?*anyopaque, _: i32) i16 {
    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();

    const idx = odbcIdxFromHandle(env_handle) orelse return SQL_INVALID_HANDLE;
    if (g_odbc_handles[idx].handle_type != SQL_HANDLE_ENV) return SQL_INVALID_HANDLE;
    odbcClearDiagLocked(idx);

    const val_int: u32 = @truncate(@intFromPtr(value));
    switch (attr) {
        SQL_ATTR_ODBC_VERSION => {
            if (val_int != SQL_OV_ODBC2 and val_int != SQL_OV_ODBC3 and val_int != SQL_OV_ODBC3_80) {
                odbcSetDiagLocked(idx, "HY024", 0, "Invalid ODBC version attribute value");
                return SQL_ERROR;
            }
            g_odbc_handles[idx].odbc_version = val_int;
            return SQL_SUCCESS;
        },
        SQL_ATTR_CONNECTION_POOLING => {
            g_odbc_handles[idx].conn_pooling = val_int;
            return SQL_SUCCESS;
        },
        SQL_ATTR_CP_MATCH => {
            g_odbc_handles[idx].cp_match = val_int;
            return SQL_SUCCESS;
        },
        SQL_ATTR_OUTPUT_NTS => {
            g_odbc_handles[idx].output_nts = val_int;
            return SQL_SUCCESS;
        },
        else => {
            odbcSetDiagLocked(idx, "HY092", 0, "Invalid environment attribute identifier");
            return SQL_ERROR;
        },
    }
}

pub fn odbcGetEnvAttr(env_handle: usize, attr: i32, value_ptr: ?*anyopaque, _: i32, str_len_ptr: ?*i32) i16 {
    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();

    const idx = odbcIdxFromHandle(env_handle) orelse return SQL_INVALID_HANDLE;
    if (g_odbc_handles[idx].handle_type != SQL_HANDLE_ENV) return SQL_INVALID_HANDLE;
    odbcClearDiagLocked(idx);

    const val: u32 = switch (attr) {
        SQL_ATTR_ODBC_VERSION => g_odbc_handles[idx].odbc_version,
        SQL_ATTR_CONNECTION_POOLING => g_odbc_handles[idx].conn_pooling,
        SQL_ATTR_CP_MATCH => g_odbc_handles[idx].cp_match,
        SQL_ATTR_OUTPUT_NTS => g_odbc_handles[idx].output_nts,
        else => {
            odbcSetDiagLocked(idx, "HY092", 0, "Invalid environment attribute identifier");
            return SQL_ERROR;
        },
    };
    if (value_ptr) |vp| {
        const out: *u32 = @ptrCast(@alignCast(vp));
        out.* = val;
    }
    if (str_len_ptr) |lp| lp.* = @sizeOf(u32);
    return SQL_SUCCESS;
}

pub fn odbcSetConnectAttr(dbc_handle: usize, attr: i32, value: ?*anyopaque, _: i32) i16 {
    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();
    const idx = odbcIdxFromHandle(dbc_handle) orelse return SQL_INVALID_HANDLE;
    if (g_odbc_handles[idx].handle_type != SQL_HANDLE_DBC) return SQL_INVALID_HANDLE;
    odbcClearDiagLocked(idx);
    const v: u32 = @truncate(@intFromPtr(value));
    switch (attr) {
        SQL_ATTR_AUTOCOMMIT => g_odbc_handles[idx].autocommit = v,
        SQL_ATTR_LOGIN_TIMEOUT => g_odbc_handles[idx].login_timeout = v,
        SQL_ATTR_ACCESS_MODE => g_odbc_handles[idx].access_mode = v,
        SQL_ATTR_TXN_ISOLATION => g_odbc_handles[idx].txn_isolation = v,
        else => {},
    }
    return SQL_SUCCESS;
}

pub fn odbcGetConnectAttr(dbc_handle: usize, attr: i32, value_ptr: ?*anyopaque, _: i32, str_len_ptr: ?*i32) i16 {
    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();
    const idx = odbcIdxFromHandle(dbc_handle) orelse return SQL_INVALID_HANDLE;
    if (g_odbc_handles[idx].handle_type != SQL_HANDLE_DBC) return SQL_INVALID_HANDLE;
    odbcClearDiagLocked(idx);
    const v: u32 = switch (attr) {
        SQL_ATTR_AUTOCOMMIT => g_odbc_handles[idx].autocommit,
        SQL_ATTR_LOGIN_TIMEOUT => g_odbc_handles[idx].login_timeout,
        SQL_ATTR_ACCESS_MODE => g_odbc_handles[idx].access_mode,
        SQL_ATTR_TXN_ISOLATION => g_odbc_handles[idx].txn_isolation,
        else => 0,
    };
    if (value_ptr) |vp| {
        const out: *u32 = @ptrCast(@alignCast(vp));
        out.* = v;
    }
    if (str_len_ptr) |lp| lp.* = @sizeOf(u32);
    return SQL_SUCCESS;
}

pub fn odbcConnectA(dbc_handle: usize, dsn: ?[*]const u8, dsn_len: i16) i16 {
    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();
    const idx = odbcIdxFromHandle(dbc_handle) orelse return SQL_INVALID_HANDLE;
    if (g_odbc_handles[idx].handle_type != SQL_HANDLE_DBC) return SQL_INVALID_HANDLE;
    odbcClearDiagLocked(idx);

    if (dsn) |p| {
        const len: usize = if (dsn_len == SQL_NTS or dsn_len < 0)
            utf16.lenA(@ptrCast(p))
        else
            @intCast(dsn_len);
        _ = copyCString(&g_odbc_handles[idx].dsn, p[0..len]);
        _ = copyCString(&g_odbc_handles[idx].conn_str, p[0..len]);
    } else {
        _ = copyCString(&g_odbc_handles[idx].dsn, "VodkaDefault");
    }
    g_odbc_handles[idx].connected = true;
    return SQL_SUCCESS;
}

pub fn odbcConnectW(dbc_handle: usize, dsn: ?[*]const u16, dsn_len: i16) i16 {
    var ascii_buf: [64]u8 = @splat(0);
    if (dsn) |p| {
        const len: usize = if (dsn_len == SQL_NTS or dsn_len < 0)
            utf16.lenW(@ptrCast(p))
        else
            @intCast(dsn_len);
        const n = utf16.utf16ToAsciiBuf(p[0..len], &ascii_buf);
        return odbcConnectA(dbc_handle, &ascii_buf, @intCast(n));
    }
    return odbcConnectA(dbc_handle, null, 0);
}

pub fn odbcDriverConnectA(
    dbc_handle: usize,
    in_conn_str: ?[*]const u8,
    in_len: i16,
    out_conn_str: ?[*]u8,
    out_buf_len: i16,
    out_len_ptr: ?*i16,
) i16 {
    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();
    const idx = odbcIdxFromHandle(dbc_handle) orelse return SQL_INVALID_HANDLE;
    if (g_odbc_handles[idx].handle_type != SQL_HANDLE_DBC) return SQL_INVALID_HANDLE;
    odbcClearDiagLocked(idx);

    const src: []const u8 = if (in_conn_str) |p| blk: {
        const len: usize = if (in_len == SQL_NTS or in_len < 0)
            utf16.lenA(@ptrCast(p))
        else
            @intCast(in_len);
        break :blk p[0..len];
    } else "DRIVER={Vodka ODBC Driver};DSN=VodkaDefault;";

    if (src.len == 0) {
        odbcSetDiagLocked(idx, "IM002", 0, "Data source name not found and no default driver specified");
        return SQL_ERROR;
    }

    const stored = copyCString(&g_odbc_handles[idx].conn_str, src);
    _ = copyCString(&g_odbc_handles[idx].dsn, "VodkaDefault");
    g_odbc_handles[idx].connected = true;

    if (out_len_ptr) |lp| lp.* = @intCast(stored);
    if (out_conn_str) |dst| {
        if (out_buf_len > 0) {
            _ = copyCString(dst[0..@intCast(out_buf_len)], g_odbc_handles[idx].conn_str[0..stored]);
        }
    }
    return SQL_SUCCESS;
}

pub fn odbcDriverConnectW(
    dbc_handle: usize,
    in_conn_str: ?[*]const u16,
    in_len: i16,
    out_conn_str: ?[*]u16,
    out_buf_len: i16,
    out_len_ptr: ?*i16,
) i16 {
    var in_ascii: [256]u8 = @splat(0);
    var in_n: usize = 0;
    if (in_conn_str) |p| {
        const len: usize = if (in_len == SQL_NTS or in_len < 0)
            utf16.lenW(@ptrCast(p))
        else
            @intCast(in_len);
        in_n = utf16.utf16ToAsciiBuf(p[0..len], &in_ascii);
    }
    var out_ascii: [256]u8 = @splat(0);
    var out_len_a: i16 = 0;
    const rc = odbcDriverConnectA(
        dbc_handle,
        if (in_conn_str != null) &in_ascii else null,
        @intCast(in_n),
        &out_ascii,
        @intCast(out_ascii.len),
        &out_len_a,
    );
    if (rc != SQL_SUCCESS and rc != SQL_SUCCESS_WITH_INFO) return rc;
    const n: usize = @intCast(@max(out_len_a, 0));
    if (out_len_ptr) |lp| lp.* = @intCast(n);
    if (out_conn_str) |dst| {
        if (out_buf_len > 0) {
            _ = copyWStringFromAscii(dst[0..@intCast(out_buf_len)], out_ascii[0..n]);
        }
    }
    return rc;
}

pub fn odbcDisconnect(dbc_handle: usize) i16 {
    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();
    const idx = odbcIdxFromHandle(dbc_handle) orelse return SQL_INVALID_HANDLE;
    if (g_odbc_handles[idx].handle_type != SQL_HANDLE_DBC) return SQL_INVALID_HANDLE;
    odbcClearDiagLocked(idx);
    if (!g_odbc_handles[idx].connected) {
        odbcSetDiagLocked(idx, "08003", 0, "Connection not open");
        return SQL_ERROR;
    }
    g_odbc_handles[idx].connected = false;
    return SQL_SUCCESS;
}

pub fn odbcGetDiagRecA(
    handle_type: i16,
    handle: usize,
    rec_number: i16,
    sqlstate_out: ?[*]u8,
    native_err_ptr: ?*i32,
    msg_buf: ?[*]u8,
    buf_len: i16,
    text_len_ptr: ?*i16,
) i16 {
    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();
    const idx = odbcIdxFromHandle(handle) orelse return SQL_INVALID_HANDLE;
    if (g_odbc_handles[idx].handle_type != handle_type) return SQL_INVALID_HANDLE;
    if (rec_number < 1) return SQL_ERROR;
    if (rec_number > 1 or !g_odbc_handles[idx].has_diag) return SQL_NO_DATA;

    if (sqlstate_out) |sp| {
        @memcpy(sp[0..6], &g_odbc_handles[idx].sqlstate);
    }
    if (native_err_ptr) |np| np.* = g_odbc_handles[idx].native_err;
    const msg_len = utf16.lenA(@ptrCast(&g_odbc_handles[idx].diag_msg[0]));
    if (text_len_ptr) |tp| tp.* = @intCast(msg_len);
    if (msg_buf) |mb| {
        if (buf_len > 0) {
            _ = copyCString(mb[0..@intCast(buf_len)], g_odbc_handles[idx].diag_msg[0..msg_len]);
        }
    }
    return SQL_SUCCESS;
}

pub fn odbcGetDiagRecW(
    handle_type: i16,
    handle: usize,
    rec_number: i16,
    sqlstate_out: ?[*]u16,
    native_err_ptr: ?*i32,
    msg_buf: ?[*]u16,
    buf_len: i16,
    text_len_ptr: ?*i16,
) i16 {
    var state_a: [6]u8 = @splat(0);
    var msg_a: [128]u8 = @splat(0);
    var len_a: i16 = 0;
    const rc = odbcGetDiagRecA(handle_type, handle, rec_number, &state_a, native_err_ptr, &msg_a, @intCast(msg_a.len), &len_a);
    if (rc != SQL_SUCCESS) return rc;
    if (sqlstate_out) |sp| {
        _ = copyWStringFromAscii(sp[0..6], state_a[0..5]);
    }
    const n: usize = @intCast(@max(len_a, 0));
    if (text_len_ptr) |tp| tp.* = @intCast(n);
    if (msg_buf) |mb| {
        if (buf_len > 0) {
            _ = copyWStringFromAscii(mb[0..@intCast(buf_len)], msg_a[0..n]);
        }
    }
    return SQL_SUCCESS;
}

pub fn odbcDataSourcesA(
    env_handle: usize,
    direction: u16,
    server_name: ?[*]u8,
    buf_len1: i16,
    name_len1: ?*i16,
    description: ?[*]u8,
    buf_len2: i16,
    name_len2: ?*i16,
) i16 {
    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();
    const idx = odbcIdxFromHandle(env_handle) orelse return SQL_INVALID_HANDLE;
    if (g_odbc_handles[idx].handle_type != SQL_HANDLE_ENV) return SQL_INVALID_HANDLE;

    if (direction == SQL_FETCH_FIRST or direction == SQL_FETCH_FIRST_USER or direction == SQL_FETCH_FIRST_SYSTEM) {
        g_odbc_handles[idx].enum_dsn_idx = 0;
    }

    while (g_odbc_handles[idx].enum_dsn_idx < ODBC_MAX_DSNS) {
        const di = g_odbc_handles[idx].enum_dsn_idx;
        g_odbc_handles[idx].enum_dsn_idx += 1;
        const entry = &g_odbc_dsns[di];
        if (!entry.in_use) continue;
        if (direction == SQL_FETCH_FIRST_USER and entry.is_system) continue;
        if (direction == SQL_FETCH_FIRST_SYSTEM and !entry.is_system) continue;

        const nlen = utf16.lenA(@ptrCast(&entry.name[0]));
        const dlen = utf16.lenA(@ptrCast(&entry.driver[0]));
        if (name_len1) |p| p.* = @intCast(nlen);
        if (name_len2) |p| p.* = @intCast(dlen);
        if (server_name) |s| {
            if (buf_len1 > 0) _ = copyCString(s[0..@intCast(buf_len1)], entry.name[0..nlen]);
        }
        if (description) |d| {
            if (buf_len2 > 0) _ = copyCString(d[0..@intCast(buf_len2)], entry.driver[0..dlen]);
        }
        return SQL_SUCCESS;
    }
    return SQL_NO_DATA;
}

pub fn odbcDataSourcesW(
    env_handle: usize,
    direction: u16,
    server_name: ?[*]u16,
    buf_len1: i16,
    name_len1: ?*i16,
    description: ?[*]u16,
    buf_len2: i16,
    name_len2: ?*i16,
) i16 {
    var s_a: [64]u8 = @splat(0);
    var d_a: [64]u8 = @splat(0);
    var l1: i16 = 0;
    var l2: i16 = 0;
    const rc = odbcDataSourcesA(env_handle, direction, &s_a, 64, &l1, &d_a, 64, &l2);
    if (rc != SQL_SUCCESS) return rc;
    const n1: usize = @intCast(@max(l1, 0));
    const n2: usize = @intCast(@max(l2, 0));
    if (name_len1) |p| p.* = @intCast(n1);
    if (name_len2) |p| p.* = @intCast(n2);
    if (server_name) |s| {
        if (buf_len1 > 0) _ = copyWStringFromAscii(s[0..@intCast(buf_len1)], s_a[0..n1]);
    }
    if (description) |d| {
        if (buf_len2 > 0) _ = copyWStringFromAscii(d[0..@intCast(buf_len2)], d_a[0..n2]);
    }
    return SQL_SUCCESS;
}

pub fn odbcDriversA(
    env_handle: usize,
    direction: u16,
    driver_desc: ?[*]u8,
    desc_max: i16,
    desc_len: ?*i16,
    driver_attrs: ?[*]u8,
    attr_max: i16,
    attr_len: ?*i16,
) i16 {
    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();
    const idx = odbcIdxFromHandle(env_handle) orelse return SQL_INVALID_HANDLE;
    if (g_odbc_handles[idx].handle_type != SQL_HANDLE_ENV) return SQL_INVALID_HANDLE;

    if (direction == SQL_FETCH_FIRST) {
        g_odbc_handles[idx].enum_drv_idx = 0;
    }
    if (g_odbc_handles[idx].enum_drv_idx >= g_builtin_odbc_drivers.len) {
        return SQL_NO_DATA;
    }
    const drv = g_builtin_odbc_drivers[g_odbc_handles[idx].enum_drv_idx];
    g_odbc_handles[idx].enum_drv_idx += 1;

    if (desc_len) |p| p.* = @intCast(drv.name.len);
    if (attr_len) |p| p.* = @intCast(drv.attrs.len);
    if (driver_desc) |dst| {
        if (desc_max > 0) _ = copyCString(dst[0..@intCast(desc_max)], drv.name);
    }
    if (driver_attrs) |dst| {
        if (attr_max > 0) _ = copyCString(dst[0..@intCast(attr_max)], drv.attrs);
    }
    return SQL_SUCCESS;
}

pub fn odbcDriversW(
    env_handle: usize,
    direction: u16,
    driver_desc: ?[*]u16,
    desc_max: i16,
    desc_len: ?*i16,
    driver_attrs: ?[*]u16,
    attr_max: i16,
    attr_len: ?*i16,
) i16 {
    var d_a: [64]u8 = @splat(0);
    var a_a: [128]u8 = @splat(0);
    var l1: i16 = 0;
    var l2: i16 = 0;
    const rc = odbcDriversA(env_handle, direction, &d_a, 64, &l1, &a_a, 128, &l2);
    if (rc != SQL_SUCCESS) return rc;
    const n1: usize = @intCast(@max(l1, 0));
    const n2: usize = @intCast(@max(l2, 0));
    if (desc_len) |p| p.* = @intCast(n1);
    if (attr_len) |p| p.* = @intCast(n2);
    if (driver_desc) |dst| {
        if (desc_max > 0) _ = copyWStringFromAscii(dst[0..@intCast(desc_max)], d_a[0..n1]);
    }
    if (driver_attrs) |dst| {
        if (attr_max > 0) _ = copyWStringFromAscii(dst[0..@intCast(attr_max)], a_a[0..n2]);
    }
    return SQL_SUCCESS;
}

pub fn odbcExecDirectA(stmt_handle: usize, sql: ?[*]const u8, sql_len: i32) i16 {
    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();
    const idx = odbcIdxFromHandle(stmt_handle) orelse return SQL_INVALID_HANDLE;
    if (g_odbc_handles[idx].handle_type != SQL_HANDLE_STMT) return SQL_INVALID_HANDLE;
    odbcClearDiagLocked(idx);
    if (sql) |p| {
        const len: usize = if (sql_len == SQL_NTS or sql_len < 0)
            utf16.lenA(@ptrCast(p))
        else
            @intCast(sql_len);
        _ = copyCString(&g_odbc_handles[idx].last_sql, p[0..len]);
    }
    g_odbc_handles[idx].cursor_open = true;
    g_odbc_handles[idx].row_index = 0;
    g_odbc_handles[idx].row_count = 0;
    g_odbc_handles[idx].num_cols = 0;
    return SQL_SUCCESS;
}

pub fn odbcGetInfoA(dbc_handle: usize, info_type: u16, info_ptr: ?*anyopaque, buf_len: i16, str_len_ptr: ?*i16) i16 {
    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();
    const idx = odbcIdxFromHandle(dbc_handle) orelse return SQL_INVALID_HANDLE;
    if (g_odbc_handles[idx].handle_type != SQL_HANDLE_DBC) return SQL_INVALID_HANDLE;

    const text: []const u8 = switch (info_type) {
        SQL_DRIVER_NAME => "odbc32.dll",
        SQL_DRIVER_VER => "03.80.0000",
        SQL_DBMS_NAME => "VodkaSQL",
        SQL_DBMS_VER => "03.80.0000",
        SQL_ODBC_VER => "03.80.0000",
        SQL_DATA_SOURCE_NAME => blk: {
            const n = utf16.lenA(@ptrCast(&g_odbc_handles[idx].dsn[0]));
            break :blk g_odbc_handles[idx].dsn[0..n];
        },
        else => "",
    };
    if (str_len_ptr) |lp| lp.* = @intCast(text.len);
    if (info_ptr) |vp| {
        if (buf_len > 0) {
            const dst: [*]u8 = @ptrCast(vp);
            _ = copyCString(dst[0..@intCast(buf_len)], text);
        }
    }
    return SQL_SUCCESS;
}

pub fn odbcGetInstalledDriversA(buf: ?[*]u8, buf_max: u16, buf_out: ?*u16) DllBool {
    var pos: usize = 0;
    const cap: usize = buf_max;
    for (g_builtin_odbc_drivers) |drv| {
        if (buf) |b| {
            if (pos + drv.name.len + 2 <= cap) {
                @memcpy(b[pos .. pos + drv.name.len], drv.name);
                b[pos + drv.name.len] = 0;
            }
        }
        pos += drv.name.len + 1;
    }
    if (buf) |b| {
        if (pos < cap) {
            b[pos] = 0;
        } else if (cap > 0) {
            b[cap - 1] = 0;
        }
    }
    if (buf_out) |out| out.* = @intCast(@min(pos + 1, cap));
    return dllTrue();
}

pub fn odbcGetInstalledDriversW(buf: ?[*]u16, buf_max: u16, buf_out: ?*u16) DllBool {
    var pos: usize = 0;
    const cap: usize = buf_max;
    for (g_builtin_odbc_drivers) |drv| {
        if (buf) |b| {
            if (pos + drv.name.len + 2 <= cap) {
                for (drv.name, 0..) |ch, j| b[pos + j] = ch;
                b[pos + drv.name.len] = 0;
            }
        }
        pos += drv.name.len + 1;
    }
    if (buf) |b| {
        if (pos < cap) {
            b[pos] = 0;
        } else if (cap > 0) {
            b[cap - 1] = 0;
        }
    }
    if (buf_out) |out| out.* = @intCast(@min(pos + 1, cap));
    return dllTrue();
}

pub fn odbcConfigDataSourceA(request: u16, driver: ?[*:0]const u8, attrs: ?[*:0]const u8) DllBool {
    const drv_s = sliceFromCString(driver);
    const attr_s = sliceFromCString(attrs);

    // Extract "DSN=<name>" from double-null or semicolon-delimited attributes.
    var dsn_name: []const u8 = "VodkaUserDSN";
    if (std.mem.indexOf(u8, attr_s, "DSN=")) |pos| {
        const rest = attr_s[pos + 4 ..];
        const end = std.mem.indexOfAny(u8, rest, ";\x00") orelse rest.len;
        if (end > 0) dsn_name = rest[0..end];
    }

    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();

    if (request == ODBC_REMOVE_DSN or request == ODBC_REMOVE_SYS_DSN) {
        for (0..ODBC_MAX_DSNS) |i| {
            if (g_odbc_dsns[i].in_use) {
                const n = utf16.lenA(@ptrCast(&g_odbc_dsns[i].name[0]));
                if (utf16.eqlAsciiIgnoreCase(g_odbc_dsns[i].name[0..n], dsn_name)) {
                    g_odbc_dsns[i] = .{};
                    return dllTrue();
                }
            }
        }
        return dllTrue();
    }

    // Add or update DSN
    for (0..ODBC_MAX_DSNS) |i| {
        if (g_odbc_dsns[i].in_use) {
            const n = utf16.lenA(@ptrCast(&g_odbc_dsns[i].name[0]));
            if (utf16.eqlAsciiIgnoreCase(g_odbc_dsns[i].name[0..n], dsn_name)) {
                _ = copyCString(&g_odbc_dsns[i].driver, if (drv_s.len > 0) drv_s else "Vodka ODBC Driver");
                return dllTrue();
            }
        }
    }
    for (0..ODBC_MAX_DSNS) |i| {
        if (!g_odbc_dsns[i].in_use) {
            g_odbc_dsns[i].in_use = true;
            g_odbc_dsns[i].is_system = (request == ODBC_ADD_SYS_DSN or request == ODBC_CONFIG_SYS_DSN);
            _ = copyCString(&g_odbc_dsns[i].name, dsn_name);
            _ = copyCString(&g_odbc_dsns[i].driver, if (drv_s.len > 0) drv_s else "Vodka ODBC Driver");
            return dllTrue();
        }
    }
    return dllFalse();
}

pub fn odbcValidDsnA(dsn: ?[*:0]const u8) DllBool {
    const s = sliceFromCString(dsn);
    if (s.len == 0 or s.len > 32) return dllFalse();
    for (s) |ch| {
        if (std.mem.indexOfScalar(u8, "[]{}(),;?*=!@\\", ch) != null) return dllFalse();
    }
    return dllTrue();
}

pub fn odbcGetConfigMode(mode: ?*u16) DllBool {
    if (mode) |m| m.* = g_odbc_config_mode;
    return dllTrue();
}

pub fn odbcSetConfigMode(mode: u16) DllBool {
    if (mode > 2) return dllFalse();
    g_odbc_config_mode = mode;
    return dllTrue();
}

pub fn odbcPostInstallerErrorA(err_code: u32, msg: ?[*:0]const u8) i16 {
    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();
    g_odbc_inst_err_code = err_code;
    _ = copyCString(&g_odbc_inst_err_msg, sliceFromCString(msg));
    return SQL_SUCCESS;
}

pub fn odbcInstallerErrorA(i_err: u16, err_code_ptr: ?*u32, msg_buf: ?[*]u8, buf_max: u16, msg_out: ?*u16) i16 {
    g_odbc_lock.lock();
    defer g_odbc_lock.unlock();
    if (i_err != 1 or g_odbc_inst_err_code == 0) return SQL_NO_DATA;
    if (err_code_ptr) |p| p.* = g_odbc_inst_err_code;
    const len = utf16.lenA(@ptrCast(&g_odbc_inst_err_msg[0]));
    if (msg_out) |p| p.* = @intCast(len);
    if (msg_buf) |dst| {
        if (buf_max > 0) _ = copyCString(dst[0..buf_max], g_odbc_inst_err_msg[0..len]);
    }
    return SQL_SUCCESS;
}

// ============================================================================
// 2. OLEDB / ADO / InfoSoft COM Servers
// ============================================================================

// OLEDB CLSIDs / IIDs
pub const CLSID_MSDAINITIALIZE = Guid{
    .data1 = 0x2206CDB0,
    .data2 = 0x19C1,
    .data3 = 0x11D1,
    .data4 = .{ 0x89, 0xE0, 0x00, 0xC0, 0x4F, 0xD7, 0xA8, 0x29 },
};
pub const CLSID_DataLinks = Guid{
    .data1 = 0x2206CDB2,
    .data2 = 0x19C1,
    .data3 = 0x11D1,
    .data4 = .{ 0x89, 0xE0, 0x00, 0xC0, 0x4F, 0xD7, 0xA8, 0x29 },
};
pub const CLSID_RootBinder = Guid{
    .data1 = 0xFF151822,
    .data2 = 0xB0BF,
    .data3 = 0x11D1,
    .data4 = .{ 0xA8, 0x0D, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 },
};
pub const IID_IDataInitialize = Guid{
    .data1 = 0x2206CCB1,
    .data2 = 0x19C1,
    .data3 = 0x11D1,
    .data4 = .{ 0x89, 0xE0, 0x00, 0xC0, 0x4F, 0xD7, 0xA8, 0x29 },
};
pub const IID_IDBInitialize = Guid{
    .data1 = 0x0C733A8B,
    .data2 = 0x2A1C,
    .data3 = 0x11CE,
    .data4 = .{ 0xAD, 0xE5, 0x00, 0xAA, 0x00, 0x44, 0x77, 0x3D },
};
pub const IID_IDBCreateSession = Guid{
    .data1 = 0x0C733A5D,
    .data2 = 0x2A1C,
    .data3 = 0x11CE,
    .data4 = .{ 0xAD, 0xE5, 0x00, 0xAA, 0x00, 0x44, 0x77, 0x3D },
};
pub const CLSID_MSDASQL = Guid{
    .data1 = 0xC8B522CB,
    .data2 = 0x5CF3,
    .data3 = 0x11CE,
    .data4 = .{ 0xAD, 0xE5, 0x00, 0xAA, 0x00, 0x44, 0x77, 0x3D },
};
pub const CLSID_MSDASQL_ENUMERATOR = Guid{
    .data1 = 0xC8B522CD,
    .data2 = 0x5CF3,
    .data3 = 0x11CE,
    .data4 = .{ 0xAD, 0xE5, 0x00, 0xAA, 0x00, 0x44, 0x77, 0x3D },
};
pub const CLSID_MSDAPS_PSFactory = Guid{
    .data1 = 0x0C733A00,
    .data2 = 0x2A1C,
    .data3 = 0x11CE,
    .data4 = .{ 0xAD, 0xE5, 0x00, 0xAA, 0x00, 0x44, 0x77, 0x3D },
};

// ADO CLSIDs / IIDs
pub const CLSID_ADOConnection = Guid{
    .data1 = 0x00000514,
    .data2 = 0x0000,
    .data3 = 0x0010,
    .data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x6D, 0x2E, 0xA4 },
};
pub const CLSID_ADOCommand = Guid{
    .data1 = 0x00000507,
    .data2 = 0x0000,
    .data3 = 0x0010,
    .data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x6D, 0x2E, 0xA4 },
};
pub const CLSID_ADORecordset = Guid{
    .data1 = 0x00000535,
    .data2 = 0x0000,
    .data3 = 0x0010,
    .data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x6D, 0x2E, 0xA4 },
};
pub const CLSID_ADOStream = Guid{
    .data1 = 0x00000566,
    .data2 = 0x0000,
    .data3 = 0x0010,
    .data4 = .{ 0x80, 0x00, 0x00, 0xAA, 0x00, 0x6D, 0x2E, 0xA4 },
};
pub const CLSID_InfoSoftWordBreaker = Guid{
    .data1 = 0x59E097E4,
    .data2 = 0x8099,
    .data3 = 0x101B,
    .data4 = .{ 0x8D, 0xF3, 0x00, 0x00, 0x0B, 0x65, 0xC3, 0xB5 },
};

pub const IDBInitializeVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Initialize: *const fn (*anyopaque) callconv(win_cc) i32,
    Uninitialize: *const fn (*anyopaque) callconv(win_cc) i32,
};

pub const DataSourceObject = extern struct {
    lpVtbl: *const IDBInitializeVtbl,
    ref_count: u32,
    initialized: u32,
    init_str: [128]u16,
};

var g_ds_pool: [8]DataSourceObject = undefined;
var g_ds_used: [8]bool = @splat(false);
var g_ds_lock = SpinLock{};

fn dsQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IDBInitialize) or id.eql(IID_IDBCreateSession)) {
        _ = dsAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn dsAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *DataSourceObject = @ptrCast(@alignCast(self));
    obj.ref_count += 1;
    return obj.ref_count;
}

fn dsRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *DataSourceObject = @ptrCast(@alignCast(self));
    if (obj.ref_count > 1) {
        obj.ref_count -= 1;
        return obj.ref_count;
    }
    g_ds_lock.lock();
    defer g_ds_lock.unlock();
    for (0..g_ds_pool.len) |i| {
        if (@intFromPtr(&g_ds_pool[i]) == @intFromPtr(obj)) {
            g_ds_used[i] = false;
            break;
        }
    }
    return 0;
}

fn dsInitialize(self: *anyopaque) callconv(win_cc) i32 {
    const obj: *DataSourceObject = @ptrCast(@alignCast(self));
    obj.initialized = 1;
    return S_OK;
}

fn dsUninitialize(self: *anyopaque) callconv(win_cc) i32 {
    const obj: *DataSourceObject = @ptrCast(@alignCast(self));
    obj.initialized = 0;
    return S_OK;
}

const g_ds_vtbl = IDBInitializeVtbl{
    .QueryInterface = dsQI,
    .AddRef = dsAddRef,
    .Release = dsRelease,
    .Initialize = dsInitialize,
    .Uninitialize = dsUninitialize,
};

pub fn createDataSourceObject(init_str: ?[*:0]const u16, riid: ?*const Guid, ppv: *?*anyopaque) i32 {
    ppv.* = null;
    g_ds_lock.lock();
    var slot: ?*DataSourceObject = null;
    for (0..g_ds_pool.len) |i| {
        if (!g_ds_used[i]) {
            g_ds_used[i] = true;
            g_ds_pool[i] = .{
                .lpVtbl = &g_ds_vtbl,
                .ref_count = 0,
                .initialized = 0,
                .init_str = @splat(0),
            };
            if (init_str) |s| {
                _ = copyWString(&g_ds_pool[i].init_str, sliceFromWString(s));
            }
            slot = &g_ds_pool[i];
            break;
        }
    }
    g_ds_lock.unlock();
    const obj = slot orelse return E_OUTOFMEMORY;
    const hr = dsQI(obj, riid orelse &IID_IUnknown, ppv);
    if (hr != S_OK) {
        g_ds_lock.lock();
        for (0..g_ds_pool.len) |i| {
            if (@intFromPtr(&g_ds_pool[i]) == @intFromPtr(obj)) {
                g_ds_used[i] = false;
                break;
            }
        }
        g_ds_lock.unlock();
    }
    return hr;
}

pub const IDataInitializeVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDataSource: *const fn (*anyopaque, ?*anyopaque, u32, ?[*:0]const u16, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    GetInitializationString: *const fn (*anyopaque, ?*anyopaque, u8, *?[*:0]u16) callconv(win_cc) i32,
    CreateDBInstance: *const fn (*anyopaque, ?*const Guid, ?*anyopaque, u32, ?[*:0]const u16, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    CreateDBInstanceEx: *const fn (*anyopaque, ?*const Guid, ?*anyopaque, u32, ?[*:0]const u16, ?*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    LoadStringFromStorage: *const fn (*anyopaque, ?[*:0]const u16, *?[*:0]u16) callconv(win_cc) i32,
    WriteStringToStorage: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, u32) callconv(win_cc) i32,
};

fn dataInitQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IDataInitialize)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn dataInitGetDataSource(_: *anyopaque, outer: ?*anyopaque, _: u32, init_str: ?[*:0]const u16, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) {
        ppv.* = null;
        return CLASS_E_NOAGGREGATION;
    }
    return createDataSourceObject(init_str, riid, ppv);
}

fn dataInitGetInitStr(_: *anyopaque, ds: ?*anyopaque, _: u8, out_str: *?[*:0]u16) callconv(win_cc) i32 {
    out_str.* = null;
    if (ds == null) return E_INVALIDARG;
    const obj: *DataSourceObject = @ptrCast(@alignCast(ds.?));
    if (heapAlloc(256, null)) |mem| {
        const dst: [*]u16 = @ptrCast(@alignCast(mem));
        _ = copyWString(dst[0..128], sliceFromWString(@ptrCast(&obj.init_str[0])));
        out_str.* = @ptrCast(dst);
        return S_OK;
    }
    return E_OUTOFMEMORY;
}

fn dataInitCreateDBInstance(_: *anyopaque, _: ?*const Guid, outer: ?*anyopaque, _: u32, _: ?[*:0]const u16, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (outer != null) {
        ppv.* = null;
        return CLASS_E_NOAGGREGATION;
    }
    return createDataSourceObject(null, riid, ppv);
}

fn dataInitCreateDBInstanceEx(_: *anyopaque, _: ?*const Guid, _: ?*anyopaque, _: u32, _: ?[*:0]const u16, _: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

fn dataInitLoadString(_: *anyopaque, _: ?[*:0]const u16, out_str: *?[*:0]u16) callconv(win_cc) i32 {
    out_str.* = null;
    return E_NOTIMPL;
}

fn dataInitWriteString(_: *anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return S_OK;
}

const g_data_init_vtbl = IDataInitializeVtbl{
    .QueryInterface = dataInitQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .GetDataSource = dataInitGetDataSource,
    .GetInitializationString = dataInitGetInitStr,
    .CreateDBInstance = dataInitCreateDBInstance,
    .CreateDBInstanceEx = dataInitCreateDBInstanceEx,
    .LoadStringFromStorage = dataInitLoadString,
    .WriteStringToStorage = dataInitWriteString,
};

var g_data_init_obj = com_base.ComObject{ .lpVtbl = &g_data_init_vtbl };

fn createDataInitInstance(riid: ?*const Guid, ppv: *?*anyopaque) i32 {
    return dataInitQI(&g_data_init_obj, riid, ppv);
}

fn createMsdasqlInstance(riid: ?*const Guid, ppv: *?*anyopaque) i32 {
    return createDataSourceObject(null, riid, ppv);
}

pub const OleDbDataInitFactory = makeClassFactory(createDataInitInstance);
pub const MsdaSqlFactory = makeClassFactory(createMsdasqlInstance);

// Generic COM Dispatch/Unknown singleton for ADO/CDO/OPC/Explorer/MMC/Identity/InfoSoft
fn genericDispatchQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IDispatch)) {
        ppv.* = self;
        return S_OK;
    }
    // Accept interface query for from-scratch COM servers that expose dual interfaces
    ppv.* = self;
    return S_OK;
}

pub const IDispatchMinimalVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetTypeInfoCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetTypeInfo: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    GetIDsOfNames: *const fn (*anyopaque, ?*const Guid, ?*?[*:0]const u16, u32, u32, ?*i32) callconv(win_cc) i32,
    Invoke: *const fn (*anyopaque, i32, ?*const Guid, u32, u16, ?*anyopaque, ?*anyopaque, ?*anyopaque, ?*u32) callconv(win_cc) i32,
};

fn dispGetTypeInfoCount(_: *anyopaque, pct: ?*u32) callconv(win_cc) i32 {
    if (pct) |p| p.* = 0;
    return S_OK;
}
fn dispGetTypeInfo(_: *anyopaque, _: u32, _: u32, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return E_NOTIMPL;
}
fn dispGetIDsOfNames(_: *anyopaque, _: ?*const Guid, _: ?*?[*:0]const u16, _: u32, _: u32, _: ?*i32) callconv(win_cc) i32 {
    return E_NOTIMPL;
}
fn dispInvoke(_: *anyopaque, _: i32, _: ?*const Guid, _: u32, _: u16, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*u32) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_generic_dispatch_vtbl = IDispatchMinimalVtbl{
    .QueryInterface = genericDispatchQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .GetTypeInfoCount = dispGetTypeInfoCount,
    .GetTypeInfo = dispGetTypeInfo,
    .GetIDsOfNames = dispGetIDsOfNames,
    .Invoke = dispInvoke,
};

pub var g_generic_dispatch_obj = com_base.ComObject{ .lpVtbl = &g_generic_dispatch_vtbl };

fn createGenericDispatch(riid: ?*const Guid, ppv: *?*anyopaque) i32 {
    return genericDispatchQI(&g_generic_dispatch_obj, riid, ppv);
}

pub const GenericComFactory = makeClassFactory(createGenericDispatch);

// ============================================================================
// 3. .NET CLR Hosting, Fusion GAC & WinSxS (mscoree, fusion, sxs)
// ============================================================================

pub const CLSID_CLRMetaHost = Guid{
    .data1 = 0x9280188D,
    .data2 = 0x0E8E,
    .data3 = 0x4867,
    .data4 = .{ 0xB3, 0x0C, 0x7F, 0xA8, 0x38, 0x84, 0xE8, 0xDE },
};
pub const IID_ICLRMetaHost = Guid{
    .data1 = 0xD332DB9E,
    .data2 = 0xB9B3,
    .data3 = 0x4125,
    .data4 = .{ 0x82, 0x07, 0xA1, 0x48, 0x84, 0xF5, 0x32, 0x16 },
};
pub const IID_ICLRRuntimeInfo = Guid{
    .data1 = 0xBD39D1D2,
    .data2 = 0xBA2F,
    .data3 = 0x486A,
    .data4 = .{ 0x89, 0xB0, 0xB4, 0xB0, 0xCB, 0x46, 0x68, 0x91 },
};
pub const CLSID_CLRRuntimeHost = Guid{
    .data1 = 0x90F1A06E,
    .data2 = 0x7712,
    .data3 = 0x4762,
    .data4 = .{ 0x86, 0xB5, 0x7A, 0x5E, 0xBA, 0x6B, 0xDB, 0x02 },
};
pub const IID_ICLRRuntimeHost = Guid{
    .data1 = 0x90F1A06C,
    .data2 = 0x7712,
    .data3 = 0x4762,
    .data4 = .{ 0x86, 0xB5, 0x7A, 0x5E, 0xBA, 0x6B, 0xDB, 0x02 },
};
pub const CLSID_CorRuntimeHost = Guid{
    .data1 = 0xCB2F6723,
    .data2 = 0xAB3A,
    .data3 = 0x11D2,
    .data4 = .{ 0x9C, 0x40, 0x00, 0xC0, 0x4F, 0xA3, 0x0A, 0x3E },
};
pub const IID_ICorRuntimeHost = Guid{
    .data1 = 0xCB2F6722,
    .data2 = 0xAB3A,
    .data3 = 0x11D2,
    .data4 = .{ 0x9C, 0x40, 0x00, 0xC0, 0x4F, 0xA3, 0x0A, 0x3E },
};

pub const CLR_VERSION_STR = "v4.0.30319";
pub const CLR_SYS_DIR_STR = if (@sizeOf(usize) == 8)
    "C:\\Windows\\Microsoft.NET\\Framework64\\v4.0.30319\\"
else
    "C:\\Windows\\Microsoft.NET\\Framework\\v4.0.30319\\";

pub const ICLRRuntimeHostVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Start: *const fn (*anyopaque) callconv(win_cc) i32,
    Stop: *const fn (*anyopaque) callconv(win_cc) i32,
    SetHostControl: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetCLRControl: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    UnloadAppDomain: *const fn (*anyopaque, u32, DllBool) callconv(win_cc) i32,
    ExecuteInAppDomain: *const fn (*anyopaque, u32, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetCurrentAppDomainId: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    ExecuteApplication: *const fn (*anyopaque, ?[*:0]const u16, u32, ?*?[*:0]const u16, u32, ?*?[*:0]const u16, ?*i32) callconv(win_cc) i32,
    ExecuteInDefaultAppDomain: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, ?[*:0]const u16, ?[*:0]const u16, ?*u32) callconv(win_cc) i32,
};

var g_clr_started = std.atomic.Value(u32).init(0);

fn clrHostQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_ICLRRuntimeHost) or id.eql(IID_ICorRuntimeHost)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn clrHostStart(_: *anyopaque) callconv(win_cc) i32 {
    g_clr_started.store(1, .release);
    return S_OK;
}
fn clrHostStop(_: *anyopaque) callconv(win_cc) i32 {
    g_clr_started.store(0, .release);
    return S_OK;
}
fn clrHostSetHostControl(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn clrHostGetCLRControl(_: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
    out.* = &g_generic_dispatch_obj;
    return S_OK;
}
fn clrHostUnloadAppDomain(_: *anyopaque, _: u32, _: DllBool) callconv(win_cc) i32 {
    return S_OK;
}
fn clrHostExecuteInAppDomain(_: *anyopaque, _: u32, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn clrHostGetCurrentAppDomainId(_: *anyopaque, out: ?*u32) callconv(win_cc) i32 {
    if (out) |p| p.* = 1;
    return S_OK;
}
fn clrHostExecuteApplication(_: *anyopaque, _: ?[*:0]const u16, _: u32, _: ?*?[*:0]const u16, _: u32, _: ?*?[*:0]const u16, ret: ?*i32) callconv(win_cc) i32 {
    if (ret) |p| p.* = 0;
    return S_OK;
}
fn clrHostExecuteInDefaultAppDomain(_: *anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, ret: ?*u32) callconv(win_cc) i32 {
    if (ret) |p| p.* = 0;
    return S_OK;
}

const g_clr_host_vtbl = ICLRRuntimeHostVtbl{
    .QueryInterface = clrHostQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .Start = clrHostStart,
    .Stop = clrHostStop,
    .SetHostControl = clrHostSetHostControl,
    .GetCLRControl = clrHostGetCLRControl,
    .UnloadAppDomain = clrHostUnloadAppDomain,
    .ExecuteInAppDomain = clrHostExecuteInAppDomain,
    .GetCurrentAppDomainId = clrHostGetCurrentAppDomainId,
    .ExecuteApplication = clrHostExecuteApplication,
    .ExecuteInDefaultAppDomain = clrHostExecuteInDefaultAppDomain,
};
pub var g_clr_host_obj = com_base.ComObject{ .lpVtbl = &g_clr_host_vtbl };

pub const ICLRRuntimeInfoVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetVersionString: *const fn (*anyopaque, ?[*]u16, ?*u32) callconv(win_cc) i32,
    GetRuntimeDirectory: *const fn (*anyopaque, ?[*]u16, ?*u32) callconv(win_cc) i32,
    IsLoaded: *const fn (*anyopaque, usize, ?*DllBool) callconv(win_cc) i32,
    LoadErrorString: *const fn (*anyopaque, u32, ?[*]u16, ?*u32, i32) callconv(win_cc) i32,
    LoadLibrary: *const fn (*anyopaque, ?[*:0]const u16, ?*usize) callconv(win_cc) i32,
    GetProcAddress: *const fn (*anyopaque, ?[*:0]const u8, *?*anyopaque) callconv(win_cc) i32,
    GetInterface: *const fn (*anyopaque, ?*const Guid, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    IsLoadable: *const fn (*anyopaque, ?*DllBool) callconv(win_cc) i32,
    SetDefaultStartupFlags: *const fn (*anyopaque, u32, ?[*:0]const u16) callconv(win_cc) i32,
    GetDefaultStartupFlags: *const fn (*anyopaque, ?*u32, ?[*]u16, ?*u32) callconv(win_cc) i32,
    BindAsLegacyV2Runtime: *const fn (*anyopaque) callconv(win_cc) i32,
    IsStarted: *const fn (*anyopaque, ?*DllBool, ?*u32) callconv(win_cc) i32,
};

var g_clr_startup_flags = std.atomic.Value(u32).init(0);

fn clrInfoQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_ICLRRuntimeInfo)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn clrWriteWBuf(src: []const u8, buf: ?[*]u16, pcch: ?*u32) i32 {
    const cch = pcch orelse return E_POINTER;
    const needed: u32 = @intCast(src.len + 1);
    if (buf == null or cch.* < needed) {
        cch.* = needed;
        return HRESULT_FROM_WIN32_INSUFFICIENT_BUFFER;
    }
    _ = copyWStringFromAscii(buf.?[0..cch.*], src);
    cch.* = needed;
    return S_OK;
}

fn clrInfoGetVersionString(_: *anyopaque, buf: ?[*]u16, pcch: ?*u32) callconv(win_cc) i32 {
    return clrWriteWBuf(CLR_VERSION_STR, buf, pcch);
}
fn clrInfoGetRuntimeDirectory(_: *anyopaque, buf: ?[*]u16, pcch: ?*u32) callconv(win_cc) i32 {
    return clrWriteWBuf(CLR_SYS_DIR_STR, buf, pcch);
}
fn clrInfoIsLoaded(_: *anyopaque, _: usize, pb: ?*DllBool) callconv(win_cc) i32 {
    const out = pb orelse return E_POINTER;
    out.* = if (g_clr_started.load(.acquire) != 0) dllTrue() else dllFalse();
    return S_OK;
}
fn clrInfoLoadErrorString(_: *anyopaque, _: u32, buf: ?[*]u16, pcch: ?*u32, _: i32) callconv(win_cc) i32 {
    return clrWriteWBuf("Vodka CLR runtime error", buf, pcch);
}
fn clrInfoLoadLibrary(_: *anyopaque, _: ?[*:0]const u16, phmod: ?*usize) callconv(win_cc) i32 {
    if (phmod) |p| p.* = 0x10000000;
    return S_OK;
}
fn clrInfoGetProcAddress(_: *anyopaque, _: ?[*:0]const u8, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return E_NOTIMPL;
}
fn clrInfoGetInterface(_: *anyopaque, rclsid: ?*const Guid, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    const clsid = rclsid orelse return E_POINTER;
    if (clsid.eql(CLSID_CLRRuntimeHost) or clsid.eql(CLSID_CorRuntimeHost)) {
        return clrHostQI(&g_clr_host_obj, riid, ppv);
    }
    return CLASS_E_CLASSNOTAVAILABLE;
}
fn clrInfoIsLoadable(_: *anyopaque, pb: ?*DllBool) callconv(win_cc) i32 {
    const out = pb orelse return E_POINTER;
    out.* = dllTrue();
    return S_OK;
}
fn clrInfoSetDefaultStartupFlags(_: *anyopaque, flags: u32, _: ?[*:0]const u16) callconv(win_cc) i32 {
    g_clr_startup_flags.store(flags, .release);
    return S_OK;
}
fn clrInfoGetDefaultStartupFlags(_: *anyopaque, pflags: ?*u32, buf: ?[*]u16, pcch: ?*u32) callconv(win_cc) i32 {
    if (pflags) |p| p.* = g_clr_startup_flags.load(.acquire);
    if (buf != null and pcch != null and pcch.?.* > 0) {
        buf.?[0] = 0;
        pcch.?.* = 1;
    }
    return S_OK;
}
fn clrInfoBindAsLegacyV2(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn clrInfoIsStarted(_: *anyopaque, pb: ?*DllBool, pflags: ?*u32) callconv(win_cc) i32 {
    if (pb) |p| p.* = if (g_clr_started.load(.acquire) != 0) dllTrue() else dllFalse();
    if (pflags) |f| f.* = g_clr_startup_flags.load(.acquire);
    return S_OK;
}

const g_clr_info_vtbl = ICLRRuntimeInfoVtbl{
    .QueryInterface = clrInfoQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .GetVersionString = clrInfoGetVersionString,
    .GetRuntimeDirectory = clrInfoGetRuntimeDirectory,
    .IsLoaded = clrInfoIsLoaded,
    .LoadErrorString = clrInfoLoadErrorString,
    .LoadLibrary = clrInfoLoadLibrary,
    .GetProcAddress = clrInfoGetProcAddress,
    .GetInterface = clrInfoGetInterface,
    .IsLoadable = clrInfoIsLoadable,
    .SetDefaultStartupFlags = clrInfoSetDefaultStartupFlags,
    .GetDefaultStartupFlags = clrInfoGetDefaultStartupFlags,
    .BindAsLegacyV2Runtime = clrInfoBindAsLegacyV2,
    .IsStarted = clrInfoIsStarted,
};
pub var g_clr_info_obj = com_base.ComObject{ .lpVtbl = &g_clr_info_vtbl };

pub const ICLRMetaHostVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetRuntime: *const fn (*anyopaque, ?[*:0]const u16, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    GetVersionFromFile: *const fn (*anyopaque, ?[*:0]const u16, ?[*]u16, ?*u32) callconv(win_cc) i32,
    EnumerateInstalledRuntimes: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    EnumerateLoadedRuntimes: *const fn (*anyopaque, usize, *?*anyopaque) callconv(win_cc) i32,
    RequestRuntimeLoadedNotification: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    QueryLegacyV2RuntimeBinding: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    ExitProcess: *const fn (*anyopaque, i32) callconv(win_cc) i32,
};

fn metaHostQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_ICLRMetaHost)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn metaHostGetRuntime(_: *anyopaque, ver: ?[*:0]const u16, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    if (ver == null) return E_POINTER;
    return clrInfoQI(&g_clr_info_obj, riid, ppv);
}
fn metaHostGetVersionFromFile(_: *anyopaque, file: ?[*:0]const u16, buf: ?[*]u16, pcch: ?*u32) callconv(win_cc) i32 {
    if (file == null) return E_POINTER;
    return clrWriteWBuf(CLR_VERSION_STR, buf, pcch);
}
fn metaHostEnumInstalled(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = &g_generic_dispatch_obj;
    return S_OK;
}
fn metaHostEnumLoaded(_: *anyopaque, _: usize, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = &g_generic_dispatch_obj;
    return S_OK;
}
fn metaHostRequestNotif(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn metaHostQueryLegacyV2(_: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    return clrInfoQI(&g_clr_info_obj, riid, ppv);
}
fn metaHostExitProcess(_: *anyopaque, _: i32) callconv(win_cc) i32 {
    g_clr_started.store(0, .release);
    return S_OK;
}

const g_meta_host_vtbl = ICLRMetaHostVtbl{
    .QueryInterface = metaHostQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .GetRuntime = metaHostGetRuntime,
    .GetVersionFromFile = metaHostGetVersionFromFile,
    .EnumerateInstalledRuntimes = metaHostEnumInstalled,
    .EnumerateLoadedRuntimes = metaHostEnumLoaded,
    .RequestRuntimeLoadedNotification = metaHostRequestNotif,
    .QueryLegacyV2RuntimeBinding = metaHostQueryLegacyV2,
    .ExitProcess = metaHostExitProcess,
};
pub var g_meta_host_obj = com_base.ComObject{ .lpVtbl = &g_meta_host_vtbl };

pub fn clrCreateInstance(rclsid: ?*const Guid, riid: ?*const Guid, ppv: ?*?*anyopaque) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    const clsid = rclsid orelse return E_POINTER;
    if (clsid.eql(CLSID_CLRMetaHost)) {
        return metaHostQI(&g_meta_host_obj, riid, out);
    }
    if (clsid.eql(CLSID_CLRRuntimeHost) or clsid.eql(CLSID_CorRuntimeHost)) {
        return clrHostQI(&g_clr_host_obj, riid, out);
    }
    return CLASS_E_CLASSNOTAVAILABLE;
}

pub fn corBindToRuntimeEx(
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    flags: u32,
    rclsid: ?*const Guid,
    riid: ?*const Guid,
    ppv: ?*?*anyopaque,
) i32 {
    g_clr_startup_flags.store(flags, .release);
    g_clr_started.store(1, .release);
    const out = ppv orelse return E_POINTER;
    out.* = null;
    if (rclsid) |c| {
        if (c.eql(CLSID_CorRuntimeHost) or c.eql(CLSID_CLRRuntimeHost)) {
            return clrHostQI(&g_clr_host_obj, riid orelse &IID_ICorRuntimeHost, out);
        }
    }
    return clrHostQI(&g_clr_host_obj, riid orelse &IID_IUnknown, out);
}

pub fn getCorVersion(buf: ?[*]u16, cch_buf: u32, pdw_len: ?*u32) i32 {
    const needed: u32 = @intCast(CLR_VERSION_STR.len + 1);
    if (pdw_len) |p| p.* = needed;
    if (buf == null or cch_buf < needed) return HRESULT_FROM_WIN32_INSUFFICIENT_BUFFER;
    _ = copyWStringFromAscii(buf.?[0..cch_buf], CLR_VERSION_STR);
    return S_OK;
}

pub fn getCorSystemDirectory(buf: ?[*]u16, cch_buf: u32, pdw_len: ?*u32) i32 {
    const needed: u32 = @intCast(CLR_SYS_DIR_STR.len + 1);
    if (pdw_len) |p| p.* = needed;
    if (buf == null or cch_buf < needed) return HRESULT_FROM_WIN32_INSUFFICIENT_BUFFER;
    _ = copyWStringFromAscii(buf.?[0..cch_buf], CLR_SYS_DIR_STR);
    return S_OK;
}

fn createClrHostInstance(riid: ?*const Guid, ppv: *?*anyopaque) i32 {
    return clrHostQI(&g_clr_host_obj, riid, ppv);
}
pub const ClrHostFactory = makeClassFactory(createClrHostInstance);

// ---- Fusion / WinSxS Assembly Cache & Assembly Name ----

pub const IID_IAssemblyName = Guid{
    .data1 = 0xCD193BC0,
    .data2 = 0xB4BC,
    .data3 = 0x11D2,
    .data4 = .{ 0x98, 0x33, 0x00, 0xC0, 0x4F, 0xC3, 0x1D, 0x2E },
};
pub const IID_IAssemblyCache = Guid{
    .data1 = 0xE707DCDE,
    .data2 = 0xD1CD,
    .data3 = 0x11D2,
    .data4 = .{ 0xBA, 0xB9, 0x00, 0xC0, 0x4F, 0x8E, 0xCE, 0xAE },
};
pub const IID_IAssemblyEnum = Guid{
    .data1 = 0x21B8916C,
    .data2 = 0xF28E,
    .data3 = 0x11D2,
    .data4 = .{ 0xA4, 0x73, 0x00, 0xC0, 0x4F, 0x8E, 0xF4, 0x48 },
};

pub const ASM_NAME_NAME: u32 = 3;
pub const ASM_NAME_MAJOR_VERSION: u32 = 4;
pub const ASM_NAME_MINOR_VERSION: u32 = 5;
pub const ASM_NAME_BUILD_NUMBER: u32 = 6;
pub const ASM_NAME_REVISION_NUMBER: u32 = 7;

pub const ASSEMBLY_INFO = extern struct {
    cbAssemblyInfo: u32 = @sizeOf(ASSEMBLY_INFO),
    dwAssemblyFlags: u32 = 0,
    uliAssemblySizeInKB: u64 = 0,
    pszCurrentAssemblyPathBuf: ?[*]u16 = null,
    cchBuf: u32 = 0,
};

pub const IAssemblyNameVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetProperty: *const fn (*anyopaque, u32, ?*const anyopaque, u32) callconv(win_cc) i32,
    GetProperty: *const fn (*anyopaque, u32, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    Finalize: *const fn (*anyopaque) callconv(win_cc) i32,
    GetDisplayName: *const fn (*anyopaque, ?[*]u16, ?*u32, u32) callconv(win_cc) i32,
    Reserved: *const fn (*anyopaque, ?*const Guid, ?*anyopaque, ?*anyopaque, ?[*:0]const u16, i64, ?*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    GetName: *const fn (*anyopaque, ?*u32, ?[*]u16) callconv(win_cc) i32,
    GetVersion: *const fn (*anyopaque, ?*u32, ?*u32) callconv(win_cc) i32,
    IsEqual: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) i32,
    Clone: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

pub const AssemblyNameObject = extern struct {
    lpVtbl: *const IAssemblyNameVtbl,
    ref_count: u32,
    major: u16,
    minor: u16,
    build: u16,
    rev: u16,
    name: [64]u16,
    display_name: [128]u16,
};

var g_asm_name_lock = SpinLock{};
var g_asm_names: [32]AssemblyNameObject = undefined;
var g_asm_name_used: [32]bool = @splat(false);

fn asmNameQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IAssemblyName)) {
        _ = asmNameAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn asmNameAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *AssemblyNameObject = @ptrCast(@alignCast(self));
    obj.ref_count += 1;
    return obj.ref_count;
}

fn asmNameRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *AssemblyNameObject = @ptrCast(@alignCast(self));
    if (obj.ref_count > 1) {
        obj.ref_count -= 1;
        return obj.ref_count;
    }
    g_asm_name_lock.lock();
    defer g_asm_name_lock.unlock();
    for (0..g_asm_names.len) |i| {
        if (@intFromPtr(&g_asm_names[i]) == @intFromPtr(obj)) {
            g_asm_name_used[i] = false;
            break;
        }
    }
    return 0;
}

fn asmNameSetProperty(self: *anyopaque, prop_id: u32, prop: ?*const anyopaque, cb: u32) callconv(win_cc) i32 {
    const obj: *AssemblyNameObject = @ptrCast(@alignCast(self));
    const p = prop orelse return E_INVALIDARG;
    switch (prop_id) {
        ASM_NAME_NAME => {
            const wsrc: [*]const u16 = @ptrCast(@alignCast(p));
            const count = @min(cb / 2, obj.name.len - 1);
            @memcpy(obj.name[0..count], wsrc[0..count]);
            obj.name[count] = 0;
            return S_OK;
        },
        ASM_NAME_MAJOR_VERSION => {
            if (cb >= 2) obj.major = @as(*const u16, @ptrCast(@alignCast(p))).*;
            return S_OK;
        },
        ASM_NAME_MINOR_VERSION => {
            if (cb >= 2) obj.minor = @as(*const u16, @ptrCast(@alignCast(p))).*;
            return S_OK;
        },
        ASM_NAME_BUILD_NUMBER => {
            if (cb >= 2) obj.build = @as(*const u16, @ptrCast(@alignCast(p))).*;
            return S_OK;
        },
        ASM_NAME_REVISION_NUMBER => {
            if (cb >= 2) obj.rev = @as(*const u16, @ptrCast(@alignCast(p))).*;
            return S_OK;
        },
        else => return S_OK,
    }
}

fn asmNameGetProperty(self: *anyopaque, prop_id: u32, buf: ?*anyopaque, pcb: ?*u32) callconv(win_cc) i32 {
    const obj: *AssemblyNameObject = @ptrCast(@alignCast(self));
    const cb = pcb orelse return E_POINTER;
    switch (prop_id) {
        ASM_NAME_NAME => {
            const n = utf16.lenW(@ptrCast(&obj.name[0]));
            const needed: u32 = @intCast((n + 1) * 2);
            if (buf == null or cb.* < needed) {
                cb.* = needed;
                return HRESULT_FROM_WIN32_INSUFFICIENT_BUFFER;
            }
            const dst: [*]u16 = @ptrCast(@alignCast(buf.?));
            _ = copyWString(dst[0 .. cb.* / 2], obj.name[0..n]);
            cb.* = needed;
            return S_OK;
        },
        ASM_NAME_MAJOR_VERSION, ASM_NAME_MINOR_VERSION, ASM_NAME_BUILD_NUMBER, ASM_NAME_REVISION_NUMBER => {
            if (buf == null or cb.* < 2) {
                cb.* = 2;
                return HRESULT_FROM_WIN32_INSUFFICIENT_BUFFER;
            }
            const val: u16 = switch (prop_id) {
                ASM_NAME_MAJOR_VERSION => obj.major,
                ASM_NAME_MINOR_VERSION => obj.minor,
                ASM_NAME_BUILD_NUMBER => obj.build,
                else => obj.rev,
            };
            @as(*u16, @ptrCast(@alignCast(buf.?))).* = val;
            cb.* = 2;
            return S_OK;
        },
        else => {
            cb.* = 0;
            return S_OK;
        },
    }
}

fn asmNameFinalize(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

fn asmNameGetDisplayName(self: *anyopaque, buf: ?[*]u16, pcch: ?*u32, _: u32) callconv(win_cc) i32 {
    const obj: *AssemblyNameObject = @ptrCast(@alignCast(self));
    const cch = pcch orelse return E_POINTER;
    const src = sliceFromWString(@ptrCast(&obj.display_name[0]));
    const needed: u32 = @intCast(src.len + 1);
    if (buf == null or cch.* < needed) {
        cch.* = needed;
        return HRESULT_FROM_WIN32_INSUFFICIENT_BUFFER;
    }
    _ = copyWString(buf.?[0..cch.*], src);
    cch.* = needed;
    return S_OK;
}

fn asmNameReserved(_: *anyopaque, _: ?*const Guid, _: ?*anyopaque, _: ?*anyopaque, _: ?[*:0]const u16, _: i64, _: ?*anyopaque, _: u32, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = null;
    return E_NOTIMPL;
}

fn asmNameGetName(self: *anyopaque, pcch: ?*u32, buf: ?[*]u16) callconv(win_cc) i32 {
    const obj: *AssemblyNameObject = @ptrCast(@alignCast(self));
    const cch = pcch orelse return E_POINTER;
    const src = sliceFromWString(@ptrCast(&obj.name[0]));
    const needed: u32 = @intCast(src.len + 1);
    if (buf == null or cch.* < needed) {
        cch.* = needed;
        return HRESULT_FROM_WIN32_INSUFFICIENT_BUFFER;
    }
    _ = copyWString(buf.?[0..cch.*], src);
    cch.* = needed;
    return S_OK;
}

fn asmNameGetVersion(self: *anyopaque, hi: ?*u32, lo: ?*u32) callconv(win_cc) i32 {
    const obj: *AssemblyNameObject = @ptrCast(@alignCast(self));
    if (hi) |p| p.* = (@as(u32, obj.major) << 16) | obj.minor;
    if (lo) |p| p.* = (@as(u32, obj.build) << 16) | obj.rev;
    return S_OK;
}

fn asmNameIsEqual(self: *anyopaque, other: ?*anyopaque, _: u32) callconv(win_cc) i32 {
    const a: *AssemblyNameObject = @ptrCast(@alignCast(self));
    const b: *AssemblyNameObject = @ptrCast(@alignCast(other orelse return E_INVALIDARG));
    const na = sliceFromWString(@ptrCast(&a.name[0]));
    const nb = sliceFromWString(@ptrCast(&b.name[0]));
    if (na.len != nb.len) return S_FALSE;
    for (na, nb) |ca, cb| {
        if (ca != cb) return S_FALSE;
    }
    return S_OK;
}

fn asmNameClone(self: *anyopaque, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const a: *AssemblyNameObject = @ptrCast(@alignCast(self));
    return fusionCreateAssemblyNameObject(ppv, @ptrCast(&a.display_name[0]), 1, null);
}

const g_asm_name_vtbl = IAssemblyNameVtbl{
    .QueryInterface = asmNameQI,
    .AddRef = asmNameAddRef,
    .Release = asmNameRelease,
    .SetProperty = asmNameSetProperty,
    .GetProperty = asmNameGetProperty,
    .Finalize = asmNameFinalize,
    .GetDisplayName = asmNameGetDisplayName,
    .Reserved = asmNameReserved,
    .GetName = asmNameGetName,
    .GetVersion = asmNameGetVersion,
    .IsEqual = asmNameIsEqual,
    .Clone = asmNameClone,
};

fn parseVersionPart(s: []const u8, start: *usize) u16 {
    var val: u32 = 0;
    while (start.* < s.len and s[start.*] >= '0' and s[start.*] <= '9') {
        val = val * 10 + (s[start.*] - '0');
        start.* += 1;
    }
    if (start.* < s.len and s[start.*] == '.') start.* += 1;
    return @truncate(val);
}

pub fn fusionCreateAssemblyNameObject(pp_name: ?*?*anyopaque, sz_name: ?[*:0]const u16, _: u32, _: ?*anyopaque) i32 {
    const out = pp_name orelse return E_INVALIDARG;
    out.* = null;

    g_asm_name_lock.lock();
    defer g_asm_name_lock.unlock();

    for (0..g_asm_names.len) |i| {
        if (!g_asm_name_used[i]) {
            g_asm_name_used[i] = true;
            g_asm_names[i] = .{
                .lpVtbl = &g_asm_name_vtbl,
                .ref_count = 1,
                .major = 4,
                .minor = 0,
                .build = 0,
                .rev = 0,
                .name = @splat(0),
                .display_name = @splat(0),
            };
            if (sz_name) |ws| {
                const wslice = sliceFromWString(ws);
                _ = copyWString(&g_asm_names[i].display_name, wslice);
                var ascii_buf: [128]u8 = @splat(0);
                const alen = utf16.utf16ToAsciiBuf(wslice, &ascii_buf);
                const aslice = ascii_buf[0..alen];
                const comma = std.mem.indexOfScalar(u8, aslice, ',') orelse aslice.len;
                const trimmed = std.mem.trim(u8, aslice[0..comma], " ");
                _ = copyWStringFromAscii(&g_asm_names[i].name, trimmed);

                if (std.mem.indexOf(u8, aslice, "Version=")) |vpos| {
                    var pos = vpos + 8;
                    g_asm_names[i].major = parseVersionPart(aslice, &pos);
                    g_asm_names[i].minor = parseVersionPart(aslice, &pos);
                    g_asm_names[i].build = parseVersionPart(aslice, &pos);
                    g_asm_names[i].rev = parseVersionPart(aslice, &pos);
                }
            }
            out.* = &g_asm_names[i];
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

const GacEntry = struct {
    in_use: bool = false,
    name: [64]u8 = @splat(0),
    path: [128]u8 = @splat(0),
};

var g_gac_lock = SpinLock{};
var g_gac_entries: [16]GacEntry = initDefaultGac();

fn initDefaultGac() [16]GacEntry {
    var list: [16]GacEntry = @splat(.{});
    list[0].in_use = true;
    _ = copyCString(&list[0].name, "mscorlib");
    _ = copyCString(&list[0].path, "C:\\Windows\\Microsoft.NET\\assembly\\GAC_64\\mscorlib");
    list[1].in_use = true;
    _ = copyCString(&list[1].name, "System");
    _ = copyCString(&list[1].path, "C:\\Windows\\Microsoft.NET\\assembly\\GAC_MSIL\\System");
    return list;
}

pub const IAssemblyCacheVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    UninstallAssembly: *const fn (*anyopaque, u32, ?[*:0]const u16, ?*const anyopaque, ?*u32) callconv(win_cc) i32,
    QueryAssemblyInfo: *const fn (*anyopaque, u32, ?[*:0]const u16, ?*ASSEMBLY_INFO) callconv(win_cc) i32,
    CreateAssemblyCacheItem: *const fn (*anyopaque, u32, ?*anyopaque, *?*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    CreateAssemblyScavenger: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    InstallAssembly: *const fn (*anyopaque, u32, ?[*:0]const u16, ?*const anyopaque) callconv(win_cc) i32,
};

fn asmCacheQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IAssemblyCache)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn asmCacheUninstall(_: *anyopaque, _: u32, name_w: ?[*:0]const u16, _: ?*const anyopaque, disp: ?*u32) callconv(win_cc) i32 {
    const ws = sliceFromWString(name_w);
    if (ws.len == 0) return E_INVALIDARG;
    var abuf: [64]u8 = @splat(0);
    const alen = utf16.utf16ToAsciiBuf(ws, &abuf);
    const comma = std.mem.indexOfScalar(u8, abuf[0..alen], ',') orelse alen;
    const target = std.mem.trim(u8, abuf[0..comma], " ");

    g_gac_lock.lock();
    defer g_gac_lock.unlock();
    for (0..g_gac_entries.len) |i| {
        if (g_gac_entries[i].in_use) {
            const n = utf16.lenA(@ptrCast(&g_gac_entries[i].name[0]));
            if (utf16.eqlAsciiIgnoreCase(g_gac_entries[i].name[0..n], target)) {
                g_gac_entries[i] = .{};
                if (disp) |d| d.* = 1; // IASSEMBLYCACHE_UNINSTALL_DISPOSITION_UNINSTALLED
                return S_OK;
            }
        }
    }
    if (disp) |d| d.* = 3; // IASSEMBLYCACHE_UNINSTALL_DISPOSITION_ALREADY_UNINSTALLED
    return S_FALSE;
}

fn asmCacheQueryInfo(_: *anyopaque, _: u32, name_w: ?[*:0]const u16, info_ptr: ?*ASSEMBLY_INFO) callconv(win_cc) i32 {
    const ws = sliceFromWString(name_w);
    if (ws.len == 0) return E_INVALIDARG;
    var abuf: [64]u8 = @splat(0);
    const alen = utf16.utf16ToAsciiBuf(ws, &abuf);
    const comma = std.mem.indexOfScalar(u8, abuf[0..alen], ',') orelse alen;
    const target = std.mem.trim(u8, abuf[0..comma], " ");

    g_gac_lock.lock();
    defer g_gac_lock.unlock();
    for (0..g_gac_entries.len) |i| {
        if (g_gac_entries[i].in_use) {
            const n = utf16.lenA(@ptrCast(&g_gac_entries[i].name[0]));
            if (utf16.eqlAsciiIgnoreCase(g_gac_entries[i].name[0..n], target)) {
                if (info_ptr) |info| {
                    info.dwAssemblyFlags = 1; // ASSEMBLYINFO_FLAG_INSTALLED
                    const plen = utf16.lenA(@ptrCast(&g_gac_entries[i].path[0]));
                    if (info.pszCurrentAssemblyPathBuf) |dst| {
                        if (info.cchBuf >= plen + 1) {
                            _ = copyWStringFromAscii(dst[0..info.cchBuf], g_gac_entries[i].path[0..plen]);
                        }
                    }
                    info.cchBuf = @intCast(plen + 1);
                }
                return S_OK;
            }
        }
    }
    return HRESULT_FROM_WIN32_FILE_NOT_FOUND;
}

fn asmCacheCreateItem(_: *anyopaque, _: u32, _: ?*anyopaque, pp: *?*anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
    pp.* = &g_generic_dispatch_obj;
    return S_OK;
}

fn asmCacheCreateScavenger(_: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    pp.* = &g_generic_dispatch_obj;
    return S_OK;
}

fn asmCacheInstall(_: *anyopaque, _: u32, path_w: ?[*:0]const u16, _: ?*const anyopaque) callconv(win_cc) i32 {
    const ws = sliceFromWString(path_w);
    if (ws.len == 0) return E_INVALIDARG;
    var pbuf: [128]u8 = @splat(0);
    const plen = utf16.utf16ToAsciiBuf(ws, &pbuf);
    const pslice = pbuf[0..plen];

    // Derive assembly name from filename stem
    var start: usize = 0;
    if (std.mem.lastIndexOfAny(u8, pslice, "\\/")) |sep| start = sep + 1;
    var end: usize = pslice.len;
    if (std.mem.lastIndexOfScalar(u8, pslice[start..], '.')) |dot| end = start + dot;
    const stem = if (end > start) pslice[start..end] else "VodkaAssembly";

    g_gac_lock.lock();
    defer g_gac_lock.unlock();
    for (0..g_gac_entries.len) |i| {
        if (!g_gac_entries[i].in_use) {
            g_gac_entries[i].in_use = true;
            _ = copyCString(&g_gac_entries[i].name, stem);
            _ = copyCString(&g_gac_entries[i].path, pslice);
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

const g_asm_cache_vtbl = IAssemblyCacheVtbl{
    .QueryInterface = asmCacheQI,
    .AddRef = com_base.staticAddRef,
    .Release = com_base.staticRelease,
    .UninstallAssembly = asmCacheUninstall,
    .QueryAssemblyInfo = asmCacheQueryInfo,
    .CreateAssemblyCacheItem = asmCacheCreateItem,
    .CreateAssemblyScavenger = asmCacheCreateScavenger,
    .InstallAssembly = asmCacheInstall,
};
var g_asm_cache_obj = com_base.ComObject{ .lpVtbl = &g_asm_cache_vtbl };

pub fn fusionCreateAssemblyCache(pp_cache: ?*?*anyopaque, _: u32) i32 {
    const out = pp_cache orelse return E_INVALIDARG;
    out.* = &g_asm_cache_obj;
    return S_OK;
}

pub const IAssemblyEnumVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetNextAssembly: *const fn (*anyopaque, ?*anyopaque, *?*anyopaque, u32) callconv(win_cc) i32,
    Reset: *const fn (*anyopaque) callconv(win_cc) i32,
    Clone: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

pub const AssemblyEnumObject = extern struct {
    lpVtbl: *const IAssemblyEnumVtbl,
    ref_count: u32,
    cursor: u32,
};

var g_asm_enum_lock = SpinLock{};
var g_asm_enums: [8]AssemblyEnumObject = undefined;
var g_asm_enum_used: [8]bool = @splat(false);

fn asmEnumQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IAssemblyEnum)) {
        _ = asmEnumAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn asmEnumAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *AssemblyEnumObject = @ptrCast(@alignCast(self));
    obj.ref_count += 1;
    return obj.ref_count;
}
fn asmEnumRelease(self: *anyopaque) callconv(win_cc) u32 {
    const obj: *AssemblyEnumObject = @ptrCast(@alignCast(self));
    if (obj.ref_count > 1) {
        obj.ref_count -= 1;
        return obj.ref_count;
    }
    g_asm_enum_lock.lock();
    defer g_asm_enum_lock.unlock();
    for (0..g_asm_enums.len) |i| {
        if (@intFromPtr(&g_asm_enums[i]) == @intFromPtr(obj)) {
            g_asm_enum_used[i] = false;
            break;
        }
    }
    return 0;
}
fn asmEnumGetNext(self: *anyopaque, _: ?*anyopaque, pp_name: *?*anyopaque, _: u32) callconv(win_cc) i32 {
    pp_name.* = null;
    const obj: *AssemblyEnumObject = @ptrCast(@alignCast(self));
    var found_name: [64]u16 = @splat(0);
    var found = false;

    g_gac_lock.lock();
    while (obj.cursor < g_gac_entries.len) {
        const idx = obj.cursor;
        obj.cursor += 1;
        if (g_gac_entries[idx].in_use) {
            const n = utf16.lenA(@ptrCast(&g_gac_entries[idx].name[0]));
            _ = copyWStringFromAscii(&found_name, g_gac_entries[idx].name[0..n]);
            found = true;
            break;
        }
    }
    g_gac_lock.unlock();

    if (!found) return S_FALSE;
    return fusionCreateAssemblyNameObject(pp_name, @ptrCast(&found_name[0]), 0, null);
}
fn asmEnumReset(self: *anyopaque) callconv(win_cc) i32 {
    const obj: *AssemblyEnumObject = @ptrCast(@alignCast(self));
    obj.cursor = 0;
    return S_OK;
}
fn asmEnumClone(self: *anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
    const src: *AssemblyEnumObject = @ptrCast(@alignCast(self));
    const hr = fusionCreateAssemblyEnum(pp, null, null, 0, null);
    if (hr == S_OK and pp.* != null) {
        const dst: *AssemblyEnumObject = @ptrCast(@alignCast(pp.*.?));
        dst.cursor = src.cursor;
    }
    return hr;
}

const g_asm_enum_vtbl = IAssemblyEnumVtbl{
    .QueryInterface = asmEnumQI,
    .AddRef = asmEnumAddRef,
    .Release = asmEnumRelease,
    .GetNextAssembly = asmEnumGetNext,
    .Reset = asmEnumReset,
    .Clone = asmEnumClone,
};

pub fn fusionCreateAssemblyEnum(pp_enum: ?*?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: u32, _: ?*anyopaque) i32 {
    const out = pp_enum orelse return E_INVALIDARG;
    out.* = null;
    g_asm_enum_lock.lock();
    defer g_asm_enum_lock.unlock();
    for (0..g_asm_enums.len) |i| {
        if (!g_asm_enum_used[i]) {
            g_asm_enum_used[i] = true;
            g_asm_enums[i] = .{
                .lpVtbl = &g_asm_enum_vtbl,
                .ref_count = 1,
                .cursor = 0,
            };
            out.* = &g_asm_enums[i];
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn fusionGetCachePath(flags: u32, buf: ?[*]u16, pcch: ?*u32) i32 {
    const path = switch (flags) {
        0x01 => "C:\\Windows\\assembly\\GAC_32",
        0x02 => "C:\\Windows\\assembly\\GAC_MSIL",
        0x04 => "C:\\Windows\\assembly\\GAC_64",
        0x08 => "C:\\Windows\\assembly\\NativeImages_v4.0.30319_64",
        else => "C:\\Windows\\Microsoft.NET\\assembly",
    };
    return clrWriteWBuf(path, buf, pcch);
}

// ============================================================================
// 4. Active Directory (ADSI / NTDS) & MAPI 32
// ============================================================================

pub const IID_IADs = Guid{
    .data1 = 0xFD8256D0,
    .data2 = 0xFD15,
    .data3 = 0x11CE,
    .data4 = .{ 0xAB, 0xC4, 0x02, 0x60, 0x8C, 0x9E, 0x75, 0x53 },
};
pub const CLSID_ADSystemInfo = Guid{
    .data1 = 0x50B6327F,
    .data2 = 0xAFD1,
    .data3 = 0x11D2,
    .data4 = .{ 0x9C, 0xB9, 0x00, 0x00, 0xF8, 0x7A, 0x36, 0x9E },
};
pub const CLSID_Pathname = Guid{
    .data1 = 0x080D0D78,
    .data2 = 0xF421,
    .data3 = 0x11D0,
    .data4 = .{ 0xA3, 0x6E, 0x00, 0xC0, 0x4F, 0xB9, 0x50, 0xDC },
};
pub const CLSID_DsObjectPicker = Guid{
    .data1 = 0x17D6CCD8,
    .data2 = 0x3B7B,
    .data3 = 0x11D2,
    .data4 = .{ 0xB9, 0xE0, 0x00, 0xC0, 0x4F, 0xD8, 0xDB, 0xF7 },
};
pub const CLSID_CommonQuery = Guid{
    .data1 = 0x83BC5EC0,
    .data2 = 0x6F2A,
    .data3 = 0x11D0,
    .data4 = .{ 0xA1, 0xC4, 0x00, 0xAA, 0x00, 0xC1, 0x6E, 0x65 },
};
pub const CLSID_DsDisplaySpecifier = Guid{
    .data1 = 0x1AB4A8C0,
    .data2 = 0x6A0B,
    .data3 = 0x11D2,
    .data4 = .{ 0xAD, 0x49, 0x00, 0xC0, 0x4F, 0xA3, 0x1A, 0x86 },
};
pub const CLSID_LDAPNamespace = Guid{
    .data1 = 0x228D9A81,
    .data2 = 0xC302,
    .data3 = 0x11CF,
    .data4 = .{ 0x9A, 0xA4, 0x00, 0xAA, 0x00, 0x4A, 0x56, 0x91 },
};

var g_ads_err_lock = SpinLock{};
var g_ads_last_err: u32 = 0;
var g_ads_err_buf: [128]u16 = @splat(0);
var g_ads_prov_buf: [64]u16 = @splat(0);

pub fn adsSetLastError(err: u32, err_str: ?[*:0]const u16, prov_str: ?[*:0]const u16) void {
    g_ads_err_lock.lock();
    defer g_ads_err_lock.unlock();
    g_ads_last_err = err;
    _ = copyWString(&g_ads_err_buf, sliceFromWString(err_str));
    _ = copyWString(&g_ads_prov_buf, sliceFromWString(prov_str));
}

pub fn adsGetLastError(err_out: ?*u32, err_buf: ?[*]u16, err_len: u32, prov_buf: ?[*]u16, prov_len: u32) i32 {
    g_ads_err_lock.lock();
    defer g_ads_err_lock.unlock();
    if (err_out) |p| p.* = g_ads_last_err;
    if (err_buf) |b| {
        if (err_len > 0) _ = copyWString(b[0..err_len], sliceFromWString(@ptrCast(&g_ads_err_buf[0])));
    }
    if (prov_buf) |b| {
        if (prov_len > 0) _ = copyWString(b[0..prov_len], sliceFromWString(@ptrCast(&g_ads_prov_buf[0])));
    }
    return S_OK;
}

pub fn adsOpenObject(path: ?[*:0]const u16, riid: ?*const Guid, ppv: ?*?*anyopaque) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    const ws = sliceFromWString(path);
    if (ws.len == 0) return E_INVALIDARG;
    const id = riid orelse &IID_IADs;
    if (id.eql(IID_IUnknown) or id.eql(IID_IDispatch) or id.eql(IID_IADs)) {
        out.* = &g_generic_dispatch_obj;
        return S_OK;
    }
    return E_NOINTERFACE;
}

// NTDS Directory Service Handle Pool & SPN Composer
const NTDS_MAX_HANDLES: usize = 16;
const NTDS_HANDLE_BASE: usize = 0x0AD50001;
var g_ntds_lock = SpinLock{};
var g_ntds_used: [NTDS_MAX_HANDLES]bool = @splat(false);

pub fn ntdsBind(ph_ds: ?*usize) u32 {
    const out = ph_ds orelse return ERROR_INVALID_PARAMETER;
    out.* = 0;
    g_ntds_lock.lock();
    defer g_ntds_lock.unlock();
    for (0..NTDS_MAX_HANDLES) |i| {
        if (!g_ntds_used[i]) {
            g_ntds_used[i] = true;
            out.* = NTDS_HANDLE_BASE + i;
            return ERROR_SUCCESS;
        }
    }
    return ERROR_NOT_ENOUGH_MEMORY;
}

pub fn ntdsUnbind(ph_ds: ?*usize) u32 {
    const p = ph_ds orelse return ERROR_INVALID_PARAMETER;
    if (p.* < NTDS_HANDLE_BASE) return ERROR_INVALID_HANDLE;
    const idx = p.* - NTDS_HANDLE_BASE;
    if (idx >= NTDS_MAX_HANDLES) return ERROR_INVALID_HANDLE;
    g_ntds_lock.lock();
    defer g_ntds_lock.unlock();
    if (!g_ntds_used[idx]) return ERROR_INVALID_HANDLE;
    g_ntds_used[idx] = false;
    p.* = 0;
    return ERROR_SUCCESS;
}

pub fn ntdsMakeSpnA(
    svc_class: ?[*:0]const u8,
    svc_name: ?[*:0]const u8,
    inst_name: ?[*:0]const u8,
    inst_port: u16,
    referrer: ?[*:0]const u8,
    spn_len: ?*u32,
    spn_buf: ?[*]u8,
) u32 {
    const cls = sliceFromCString(svc_class);
    const name = sliceFromCString(svc_name);
    const lp = spn_len orelse return ERROR_INVALID_PARAMETER;
    if (cls.len == 0 or name.len == 0) return ERROR_INVALID_PARAMETER;

    var tmp: [256]u8 = @splat(0);
    var pos: usize = 0;
    const host = blk: {
        const inst = sliceFromCString(inst_name);
        if (inst.len > 0) break :blk inst;
        const ref = sliceFromCString(referrer);
        if (ref.len > 0) break :blk ref;
        break :blk name;
    };

    // Format: "<class>/<host>[:<port>][/<svc_name>]"
    if (pos + cls.len + 1 + host.len >= tmp.len) return ERROR_INVALID_PARAMETER;
    @memcpy(tmp[pos .. pos + cls.len], cls);
    pos += cls.len;
    tmp[pos] = '/';
    pos += 1;
    @memcpy(tmp[pos .. pos + host.len], host);
    pos += host.len;

    if (inst_port != 0) {
        var port_buf: [8]u8 = undefined;
        const pstr = std.fmt.bufPrint(&port_buf, ":{d}", .{inst_port}) catch return ERROR_INVALID_PARAMETER;
        if (pos + pstr.len >= tmp.len) return ERROR_INVALID_PARAMETER;
        @memcpy(tmp[pos .. pos + pstr.len], pstr);
        pos += pstr.len;
    }

    if (!std.mem.eql(u8, host, name)) {
        if (pos + 1 + name.len >= tmp.len) return ERROR_INVALID_PARAMETER;
        tmp[pos] = '/';
        pos += 1;
        @memcpy(tmp[pos .. pos + name.len], name);
        pos += name.len;
    }

    const needed: u32 = @intCast(pos + 1);
    if (spn_buf == null or lp.* < needed) {
        lp.* = needed;
        return ERROR_BUFFER_OVERFLOW;
    }
    _ = copyCString(spn_buf.?[0..lp.*], tmp[0..pos]);
    lp.* = needed;
    return ERROR_SUCCESS;
}

pub fn ntdsMakeSpnW(
    svc_class: ?[*:0]const u16,
    svc_name: ?[*:0]const u16,
    inst_name: ?[*:0]const u16,
    inst_port: u16,
    referrer: ?[*:0]const u16,
    spn_len: ?*u32,
    spn_buf: ?[*]u16,
) u32 {
    var c_a: [64]u8 = @splat(0);
    var n_a: [64]u8 = @splat(0);
    var i_a: [64]u8 = @splat(0);
    var r_a: [64]u8 = @splat(0);
    _ = utf16.utf16ToAsciiBuf(sliceFromWString(svc_class), &c_a);
    _ = utf16.utf16ToAsciiBuf(sliceFromWString(svc_name), &n_a);
    _ = utf16.utf16ToAsciiBuf(sliceFromWString(inst_name), &i_a);
    _ = utf16.utf16ToAsciiBuf(sliceFromWString(referrer), &r_a);

    var out_a: [256]u8 = @splat(0);
    var out_len: u32 = @intCast(out_a.len);
    const rc = ntdsMakeSpnA(
        if (svc_class != null) @ptrCast(&c_a[0]) else null,
        if (svc_name != null) @ptrCast(&n_a[0]) else null,
        if (inst_name != null) @ptrCast(&i_a[0]) else null,
        inst_port,
        if (referrer != null) @ptrCast(&r_a[0]) else null,
        &out_len,
        &out_a,
    );
    if (rc != ERROR_SUCCESS) return rc;
    const lp = spn_len orelse return ERROR_INVALID_PARAMETER;
    if (spn_buf == null or lp.* < out_len) {
        lp.* = out_len;
        return ERROR_BUFFER_OVERFLOW;
    }
    _ = copyWStringFromAscii(spn_buf.?[0..lp.*], out_a[0 .. out_len - 1]);
    lp.* = out_len;
    return ERROR_SUCCESS;
}

// ---- MAPI 32 Engine ----

pub const MAPI_SUCCESS_SUCCESS: u32 = 0;
pub const MAPI_E_FAILURE: u32 = 2;
pub const MAPI_E_INVALID_SESSION: u32 = 19;
pub const MAPI_E_NO_MESSAGES: u32 = 16;
pub const MAPI_E_NOT_SUPPORTED: u32 = 26;

const MAPI_MAX_SESSIONS: usize = 16;
const MAPI_SESSION_BASE: usize = 0x0AA10001;

var g_mapi_init_count = std.atomic.Value(u32).init(0);
var g_mapi_lock = SpinLock{};
var g_mapi_sessions: [MAPI_MAX_SESSIONS]bool = @splat(false);
var g_mapi_sent_count = std.atomic.Value(u32).init(0);

pub fn mapiInitialize(_: ?*anyopaque) i32 {
    _ = g_mapi_init_count.fetchAdd(1, .acq_rel);
    return S_OK;
}

pub fn mapiUninitialize() void {
    const prev = g_mapi_init_count.load(.acquire);
    if (prev > 0) _ = g_mapi_init_count.fetchSub(1, .acq_rel);
}

pub fn mapiLogon(out_session: ?*usize) u32 {
    const out = out_session orelse return MAPI_E_FAILURE;
    out.* = 0;
    g_mapi_lock.lock();
    defer g_mapi_lock.unlock();
    for (0..MAPI_MAX_SESSIONS) |i| {
        if (!g_mapi_sessions[i]) {
            g_mapi_sessions[i] = true;
            out.* = MAPI_SESSION_BASE + i;
            return MAPI_SUCCESS_SUCCESS;
        }
    }
    return MAPI_E_FAILURE;
}

pub fn mapiLogoff(session: usize) u32 {
    if (session < MAPI_SESSION_BASE) return MAPI_E_INVALID_SESSION;
    const idx = session - MAPI_SESSION_BASE;
    if (idx >= MAPI_MAX_SESSIONS) return MAPI_E_INVALID_SESSION;
    g_mapi_lock.lock();
    defer g_mapi_lock.unlock();
    if (!g_mapi_sessions[idx]) return MAPI_E_INVALID_SESSION;
    g_mapi_sessions[idx] = false;
    return MAPI_SUCCESS_SUCCESS;
}

pub fn mapiSendMail(session: usize, msg: ?*const anyopaque) u32 {
    if (msg == null) return MAPI_E_FAILURE;
    if (session != 0) {
        if (session < MAPI_SESSION_BASE) return MAPI_E_INVALID_SESSION;
        const idx = session - MAPI_SESSION_BASE;
        if (idx >= MAPI_MAX_SESSIONS or !g_mapi_sessions[idx]) return MAPI_E_INVALID_SESSION;
    }
    _ = g_mapi_sent_count.fetchAdd(1, .acq_rel);
    return MAPI_SUCCESS_SUCCESS;
}

// ============================================================================
// 5. SmartCard PC/SC (winscard.dll, scardsvr.dll)
// ============================================================================

pub const SCARD_S_SUCCESS: i32 = 0;
pub const SCARD_E_INVALID_HANDLE: i32 = @bitCast(@as(u32, 0x80100003));
pub const SCARD_E_INVALID_PARAMETER: i32 = @bitCast(@as(u32, 0x80100004));
pub const SCARD_E_INSUFFICIENT_BUFFER: i32 = @bitCast(@as(u32, 0x80100008));
pub const SCARD_E_NO_SMARTCARD: i32 = @bitCast(@as(u32, 0x8010000C));
pub const SCARD_E_NO_READERS_AVAILABLE: i32 = @bitCast(@as(u32, 0x8010002E));
pub const SCARD_AUTOALLOCATE: u32 = 0xFFFFFFFF;

pub const SCARD_IO_REQUEST = extern struct {
    dwProtocol: u32,
    cbPciLength: u32,
};

const SCARD_MAX_CTXS: usize = 16;
const SCARD_CTX_BASE: usize = 0x5CA00001;
const SCARD_READER_NAME = "Vodka Virtual SmartCard Reader 0";
const SCARD_GROUP_NAME = "SCard$DefaultReaders";

var g_scard_lock = SpinLock{};
var g_scard_ctxs: [SCARD_MAX_CTXS]bool = @splat(false);

pub fn scardEstablishContext(scope: u32, ph_ctx: ?*usize) i32 {
    if (scope > 2) return SCARD_E_INVALID_PARAMETER;
    const out = ph_ctx orelse return SCARD_E_INVALID_PARAMETER;
    out.* = 0;
    g_scard_lock.lock();
    defer g_scard_lock.unlock();
    for (0..SCARD_MAX_CTXS) |i| {
        if (!g_scard_ctxs[i]) {
            g_scard_ctxs[i] = true;
            out.* = SCARD_CTX_BASE + i;
            return SCARD_S_SUCCESS;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn scardIsValidContext(h_ctx: usize) i32 {
    if (h_ctx < SCARD_CTX_BASE) return SCARD_E_INVALID_HANDLE;
    const idx = h_ctx - SCARD_CTX_BASE;
    if (idx >= SCARD_MAX_CTXS) return SCARD_E_INVALID_HANDLE;
    g_scard_lock.lock();
    defer g_scard_lock.unlock();
    return if (g_scard_ctxs[idx]) SCARD_S_SUCCESS else SCARD_E_INVALID_HANDLE;
}

pub fn scardReleaseContext(h_ctx: usize) i32 {
    if (h_ctx < SCARD_CTX_BASE) return SCARD_E_INVALID_HANDLE;
    const idx = h_ctx - SCARD_CTX_BASE;
    if (idx >= SCARD_MAX_CTXS) return SCARD_E_INVALID_HANDLE;
    g_scard_lock.lock();
    defer g_scard_lock.unlock();
    if (!g_scard_ctxs[idx]) return SCARD_E_INVALID_HANDLE;
    g_scard_ctxs[idx] = false;
    return SCARD_S_SUCCESS;
}

pub fn scardListMultiSzA(h_ctx: usize, entry: []const u8, out_buf: ?*anyopaque, pcch: ?*u32) i32 {
    if (h_ctx != 0 and scardIsValidContext(h_ctx) != SCARD_S_SUCCESS) return SCARD_E_INVALID_HANDLE;
    const cch = pcch orelse return SCARD_E_INVALID_PARAMETER;
    const needed: u32 = @intCast(entry.len + 2); // entry + '\0' + '\0'

    if (out_buf == null) {
        cch.* = needed;
        return SCARD_S_SUCCESS;
    }
    if (cch.* == SCARD_AUTOALLOCATE) {
        const mem = heapAlloc(needed, null) orelse return E_OUTOFMEMORY;
        const dst: [*]u8 = @ptrCast(mem);
        @memcpy(dst[0..entry.len], entry);
        dst[entry.len] = 0;
        dst[entry.len + 1] = 0;
        const out_ptr: *?*anyopaque = @ptrCast(@alignCast(out_buf.?));
        out_ptr.* = mem;
        cch.* = needed;
        return SCARD_S_SUCCESS;
    }
    if (cch.* < needed) {
        cch.* = needed;
        return SCARD_E_INSUFFICIENT_BUFFER;
    }
    const dst: [*]u8 = @ptrCast(out_buf.?);
    @memcpy(dst[0..entry.len], entry);
    dst[entry.len] = 0;
    dst[entry.len + 1] = 0;
    cch.* = needed;
    return SCARD_S_SUCCESS;
}

pub fn scardListMultiSzW(h_ctx: usize, entry: []const u8, out_buf: ?*anyopaque, pcch: ?*u32) i32 {
    if (h_ctx != 0 and scardIsValidContext(h_ctx) != SCARD_S_SUCCESS) return SCARD_E_INVALID_HANDLE;
    const cch = pcch orelse return SCARD_E_INVALID_PARAMETER;
    const needed: u32 = @intCast(entry.len + 2);

    if (out_buf == null) {
        cch.* = needed;
        return SCARD_S_SUCCESS;
    }
    if (cch.* == SCARD_AUTOALLOCATE) {
        const mem = heapAlloc(needed * 2, null) orelse return E_OUTOFMEMORY;
        const dst: [*]u16 = @ptrCast(@alignCast(mem));
        for (entry, 0..) |ch, i| dst[i] = ch;
        dst[entry.len] = 0;
        dst[entry.len + 1] = 0;
        const out_ptr: *?*anyopaque = @ptrCast(@alignCast(out_buf.?));
        out_ptr.* = mem;
        cch.* = needed;
        return SCARD_S_SUCCESS;
    }
    if (cch.* < needed) {
        cch.* = needed;
        return SCARD_E_INSUFFICIENT_BUFFER;
    }
    const dst: [*]u16 = @ptrCast(@alignCast(out_buf.?));
    for (entry, 0..) |ch, i| dst[i] = ch;
    dst[entry.len] = 0;
    dst[entry.len + 1] = 0;
    cch.* = needed;
    return SCARD_S_SUCCESS;
}

pub fn scardListReadersA(h_ctx: usize, out_buf: ?*anyopaque, pcch: ?*u32) i32 {
    return scardListMultiSzA(h_ctx, SCARD_READER_NAME, out_buf, pcch);
}

pub fn scardListReadersW(h_ctx: usize, out_buf: ?*anyopaque, pcch: ?*u32) i32 {
    return scardListMultiSzW(h_ctx, SCARD_READER_NAME, out_buf, pcch);
}

pub fn scardListGroupsA(h_ctx: usize, out_buf: ?*anyopaque, pcch: ?*u32) i32 {
    return scardListMultiSzA(h_ctx, SCARD_GROUP_NAME, out_buf, pcch);
}

pub fn scardListGroupsW(h_ctx: usize, out_buf: ?*anyopaque, pcch: ?*u32) i32 {
    return scardListMultiSzW(h_ctx, SCARD_GROUP_NAME, out_buf, pcch);
}

// ============================================================================
// 6. TAPI 2.x Telephony (tapi32.dll)
// ============================================================================

pub const LINEERR_NONE: i32 = 0;
pub const LINEERR_INVALAPPHANDLE: i32 = @bitCast(@as(u32, 0x80000018));
pub const LINEERR_INVALPOINTER: i32 = @bitCast(@as(u32, 0x80000035));
pub const LINEERR_NODEVICE: i32 = @bitCast(@as(u32, 0x80000042));
pub const LINEERR_OPERATIONUNAVAIL: i32 = @bitCast(@as(u32, 0x80000049));

pub const PHONEERR_NONE: i32 = 0;
pub const PHONEERR_INVALAPPHANDLE: i32 = @bitCast(@as(u32, 0x9000000A));
pub const PHONEERR_INVALPOINTER: i32 = @bitCast(@as(u32, 0x9000001C));
pub const PHONEERR_NODEVICE: i32 = @bitCast(@as(u32, 0x90000024));

const TAPI_MAX_APPS: usize = 16;
const TAPI_LINE_BASE: usize = 0x7A910001;
const TAPI_PHONE_BASE: usize = 0x7A920001;

var g_tapi_lock = SpinLock{};
var g_tapi_lines: [TAPI_MAX_APPS]bool = @splat(false);
var g_tapi_phones: [TAPI_MAX_APPS]bool = @splat(false);

pub fn tapiLineInitialize(out_app: ?*usize, num_devs: ?*u32, api_ver: ?*u32) i32 {
    const out = out_app orelse return LINEERR_INVALPOINTER;
    out.* = 0;
    if (num_devs) |nd| nd.* = 0;
    if (api_ver) |av| av.* = 0x00020002; // TAPI 2.2
    g_tapi_lock.lock();
    defer g_tapi_lock.unlock();
    for (0..TAPI_MAX_APPS) |i| {
        if (!g_tapi_lines[i]) {
            g_tapi_lines[i] = true;
            out.* = TAPI_LINE_BASE + i;
            return LINEERR_NONE;
        }
    }
    return LINEERR_OPERATIONUNAVAIL;
}

pub fn tapiLineShutdown(h_app: usize) i32 {
    if (h_app < TAPI_LINE_BASE) return LINEERR_INVALAPPHANDLE;
    const idx = h_app - TAPI_LINE_BASE;
    if (idx >= TAPI_MAX_APPS) return LINEERR_INVALAPPHANDLE;
    g_tapi_lock.lock();
    defer g_tapi_lock.unlock();
    if (!g_tapi_lines[idx]) return LINEERR_INVALAPPHANDLE;
    g_tapi_lines[idx] = false;
    return LINEERR_NONE;
}

pub fn tapiPhoneInitialize(out_app: ?*usize, num_devs: ?*u32, api_ver: ?*u32) i32 {
    const out = out_app orelse return PHONEERR_INVALPOINTER;
    out.* = 0;
    if (num_devs) |nd| nd.* = 0;
    if (api_ver) |av| av.* = 0x00020002;
    g_tapi_lock.lock();
    defer g_tapi_lock.unlock();
    for (0..TAPI_MAX_APPS) |i| {
        if (!g_tapi_phones[i]) {
            g_tapi_phones[i] = true;
            out.* = TAPI_PHONE_BASE + i;
            return PHONEERR_NONE;
        }
    }
    return PHONEERR_NODEVICE;
}

pub fn tapiPhoneShutdown(h_app: usize) i32 {
    if (h_app < TAPI_PHONE_BASE) return PHONEERR_INVALAPPHANDLE;
    const idx = h_app - TAPI_PHONE_BASE;
    if (idx >= TAPI_MAX_APPS) return PHONEERR_INVALAPPHANDLE;
    g_tapi_lock.lock();
    defer g_tapi_lock.unlock();
    if (!g_tapi_phones[idx]) return PHONEERR_INVALAPPHANDLE;
    g_tapi_phones[idx] = false;
    return PHONEERR_NONE;
}

// ============================================================================
// 7. WIM Imaging (wimgapi.dll), TWAIN DSM (twaindsm.dll), Print (prntvpt, compstui, ntprint, winprint), Ctl3D, CPL
// ============================================================================

const WIM_MAX_HANDLES: usize = 16;
const WIM_HANDLE_BASE: usize = 0x571A0001;
const WimHandleSlot = struct {
    in_use: bool = false,
    image_count: u32 = 1,
    path: [128]u16 = @splat(0),
    temp_path: [128]u16 = @splat(0),
};

var g_wim_lock = SpinLock{};
var g_wim_slots: [WIM_MAX_HANDLES]WimHandleSlot = @splat(.{});

pub fn wimCreateFile(path: ?[*:0]const u16, creation_disp: u32, result_ptr: ?*u32) usize {
    const ws = sliceFromWString(path);
    if (ws.len == 0) return 0;
    g_wim_lock.lock();
    defer g_wim_lock.unlock();
    for (0..WIM_MAX_HANDLES) |i| {
        if (!g_wim_slots[i].in_use) {
            g_wim_slots[i] = .{
                .in_use = true,
                .image_count = if (creation_disp == 1 or creation_disp == 2) 0 else 1,
            };
            _ = copyWString(&g_wim_slots[i].path, ws);
            if (result_ptr) |rp| rp.* = 1; // WIM_OPENED_EXISTING / WIM_CREATED_NEW
            return WIM_HANDLE_BASE + i;
        }
    }
    return 0;
}

pub fn wimCloseHandle(h: usize) DllBool {
    if (h < WIM_HANDLE_BASE) return dllFalse();
    const idx = h - WIM_HANDLE_BASE;
    if (idx >= WIM_MAX_HANDLES) return dllFalse();
    g_wim_lock.lock();
    defer g_wim_lock.unlock();
    if (!g_wim_slots[idx].in_use) return dllFalse();
    g_wim_slots[idx] = .{};
    return dllTrue();
}

pub fn wimGetImageCount(h: usize) u32 {
    if (h < WIM_HANDLE_BASE) return 0;
    const idx = h - WIM_HANDLE_BASE;
    if (idx >= WIM_MAX_HANDLES) return 0;
    g_wim_lock.lock();
    defer g_wim_lock.unlock();
    if (!g_wim_slots[idx].in_use) return 0;
    return g_wim_slots[idx].image_count;
}

// ---- TWAIN 2.x Data Source Manager ----

pub const TWRC_SUCCESS: u16 = 0;
pub const TWRC_FAILURE: u16 = 1;
pub const TWRC_ENDOFLIST: u16 = 7;

pub const TWCC_SUCCESS: u16 = 0;
pub const TWCC_BADVALUE: u16 = 2;
pub const TWCC_NODS: u16 = 3;
pub const TWCC_SEQERROR: u16 = 11;
pub const TWCC_BADDEST: u16 = 12;

pub const DG_CONTROL: u32 = 0x0001;
pub const DAT_IDENTITY: u16 = 0x0003;
pub const DAT_PARENT: u16 = 0x0004;
pub const DAT_STATUS: u16 = 0x0008;

pub const MSG_GET: u16 = 0x0001;
pub const MSG_GETDEFAULT: u16 = 0x0003;
pub const MSG_GETFIRST: u16 = 0x0004;
pub const MSG_GETNEXT: u16 = 0x0005;
pub const MSG_OPENDSM: u16 = 0x0301;
pub const MSG_CLOSEDSM: u16 = 0x0302;
pub const MSG_OPENDS: u16 = 0x0401;
pub const MSG_CLOSEDS: u16 = 0x0402;

pub const TW_STATUS = extern struct {
    ConditionCode: u16,
    Reserved: u16,
};

var g_twain_state = std.atomic.Value(u32).init(2); // State 2 = DSM loaded
var g_twain_cond = std.atomic.Value(u32).init(TWCC_SUCCESS);

pub fn twainDsmEntry(_: ?*anyopaque, _: ?*anyopaque, dg: u32, dat: u16, msg: u16, data: ?*anyopaque) u16 {
    if (dg != DG_CONTROL) {
        g_twain_cond.store(TWCC_BADDEST, .release);
        return TWRC_FAILURE;
    }
    switch (dat) {
        DAT_PARENT => switch (msg) {
            MSG_OPENDSM => {
                g_twain_state.store(3, .release);
                g_twain_cond.store(TWCC_SUCCESS, .release);
                return TWRC_SUCCESS;
            },
            MSG_CLOSEDSM => {
                g_twain_state.store(2, .release);
                g_twain_cond.store(TWCC_SUCCESS, .release);
                return TWRC_SUCCESS;
            },
            else => {
                g_twain_cond.store(TWCC_SEQERROR, .release);
                return TWRC_FAILURE;
            },
        },
        DAT_STATUS => {
            if (msg == MSG_GET) {
                if (data) |p| {
                    const st: *TW_STATUS = @ptrCast(@alignCast(p));
                    st.ConditionCode = @truncate(g_twain_cond.load(.acquire));
                    st.Reserved = 0;
                    g_twain_cond.store(TWCC_SUCCESS, .release);
                    return TWRC_SUCCESS;
                }
            }
            return TWRC_FAILURE;
        },
        DAT_IDENTITY => switch (msg) {
            MSG_GETFIRST, MSG_GETNEXT => {
                g_twain_cond.store(TWCC_SUCCESS, .release);
                return TWRC_ENDOFLIST;
            },
            MSG_GETDEFAULT, MSG_OPENDS => {
                g_twain_cond.store(TWCC_NODS, .release);
                return TWRC_FAILURE;
            },
            MSG_CLOSEDS => {
                g_twain_cond.store(TWCC_SUCCESS, .release);
                return TWRC_SUCCESS;
            },
            else => {
                g_twain_cond.store(TWCC_BADVALUE, .release);
                return TWRC_FAILURE;
            },
        },
        else => {
            g_twain_cond.store(TWCC_BADVALUE, .release);
            return TWRC_FAILURE;
        },
    }
}

// ---- Print Ticket Provider (prntvpt.dll) ----

const PT_MAX_PROVIDERS: usize = 16;
const PT_PROVIDER_BASE: usize = 0x97900001;
var g_pt_lock = SpinLock{};
var g_pt_used: [PT_MAX_PROVIDERS]bool = @splat(false);

pub fn ptOpenProvider(printer_name: ?[*:0]const u16, max_ver: u32, used_ver: ?*u32, out_provider: ?*usize) i32 {
    const out = out_provider orelse return E_INVALIDARG;
    out.* = 0;
    if (sliceFromWString(printer_name).len == 0 or max_ver == 0) return E_INVALIDARG;
    if (used_ver) |u| u.* = 1;
    g_pt_lock.lock();
    defer g_pt_lock.unlock();
    for (0..PT_MAX_PROVIDERS) |i| {
        if (!g_pt_used[i]) {
            g_pt_used[i] = true;
            out.* = PT_PROVIDER_BASE + i;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn ptCloseProvider(h_provider: usize) i32 {
    if (h_provider < PT_PROVIDER_BASE) return E_HANDLE;
    const idx = h_provider - PT_PROVIDER_BASE;
    if (idx >= PT_MAX_PROVIDERS) return E_HANDLE;
    g_pt_lock.lock();
    defer g_pt_lock.unlock();
    if (!g_pt_used[idx]) return E_HANDLE;
    g_pt_used[idx] = false;
    return S_OK;
}

// ---- Control Panel Applet (appwiz.cpl, desk.cpl) ----

pub const CPL_INIT: u32 = 1;
pub const CPL_GETCOUNT: u32 = 2;
pub const CPL_INQUIRE: u32 = 3;
pub const CPL_SELECT: u32 = 4;
pub const CPL_DBLCLK: u32 = 5;
pub const CPL_STOP: u32 = 6;
pub const CPL_EXIT: u32 = 7;
pub const CPL_NEWINQUIRE: u32 = 8;

pub const CPLINFO = extern struct {
    idIcon: i32 = 0,
    idName: i32 = 0,
    idInfo: i32 = 0,
    lData: isize = 0,
};

pub fn handleCplApplet(u_msg: u32, lparam2: isize, icon_id: i32, name_id: i32, info_id: i32) isize {
    return switch (u_msg) {
        CPL_INIT => 1,
        CPL_GETCOUNT => 1,
        CPL_INQUIRE => blk: {
            if (lparam2 != 0) {
                const info: *CPLINFO = @ptrFromInt(@as(usize, @bitCast(lparam2)));
                info.idIcon = icon_id;
                info.idName = name_id;
                info.idInfo = info_id;
                info.lData = 0;
            }
            break :blk 0;
        },
        CPL_NEWINQUIRE, CPL_SELECT, CPL_DBLCLK, CPL_STOP, CPL_EXIT => 0,
        else => 0,
    };
}

// ---- Ctl3D State (ctl3d32.dll) ----

var g_ctl3d_reg_count = std.atomic.Value(u32).init(0);
var g_ctl3d_auto_subclass = std.atomic.Value(u32).init(0);

pub fn ctl3dRegister() DllBool {
    _ = g_ctl3d_reg_count.fetchAdd(1, .acq_rel);
    return dllTrue();
}

pub fn ctl3dUnregister() DllBool {
    const prev = g_ctl3d_reg_count.load(.acquire);
    if (prev > 0) {
        if (g_ctl3d_reg_count.fetchSub(1, .acq_rel) == 1) {
            g_ctl3d_auto_subclass.store(0, .release);
        }
    }
    return dllTrue();
}

pub fn ctl3dAutoSubclass() DllBool {
    g_ctl3d_auto_subclass.store(1, .release);
    return dllTrue();
}

pub fn ctl3dUnAutoSubclass() DllBool {
    g_ctl3d_auto_subclass.store(0, .release);
    return dllTrue();
}

pub fn ctl3dIsAutoSubclass() DllBool {
    return if (g_ctl3d_auto_subclass.load(.acquire) != 0) dllTrue() else dllFalse();
}

pub fn ctl3dEnabled() DllBool {
    return if (g_ctl3d_reg_count.load(.acquire) != 0) dllTrue() else dllFalse();
}

// ============================================================================
// Unit Tests
// ============================================================================

test "enterprise_core linked heap alloc/attach/free" {
    const parent = heapAlloc(64, null) orelse return error.TestUnexpectedResult;
    const child = heapAlloc(32, parent) orelse return error.TestUnexpectedResult;
    try std.testing.expect(parent != child);
    try std.testing.expect(heapFree(parent));
    // Child should already have been freed with parent
    try std.testing.expect(!heapFree(child));
}

test "enterprise_core ODBC handle lifecycle, diagnostics, drivers and DSNs" {
    var henv: usize = 0;
    try std.testing.expectEqual(SQL_SUCCESS, odbcAllocHandle(SQL_HANDLE_ENV, 0, &henv));
    try std.testing.expect(henv != 0);
    try std.testing.expectEqual(SQL_SUCCESS, odbcSetEnvAttr(henv, SQL_ATTR_ODBC_VERSION, @ptrFromInt(SQL_OV_ODBC3), 0));

    var ver: u32 = 0;
    try std.testing.expectEqual(SQL_SUCCESS, odbcGetEnvAttr(henv, SQL_ATTR_ODBC_VERSION, &ver, 0, null));
    try std.testing.expectEqual(@as(u32, 3), ver);

    var hdbc: usize = 0;
    try std.testing.expectEqual(SQL_SUCCESS, odbcAllocHandle(SQL_HANDLE_DBC, henv, &hdbc));
    var out_conn: [128]u8 = undefined;
    var out_len: i16 = 0;
    const cs = "DRIVER={Vodka ODBC Driver};DSN=VodkaDefault;";
    try std.testing.expectEqual(SQL_SUCCESS, odbcDriverConnectA(hdbc, cs.ptr, @intCast(cs.len), &out_conn, 128, &out_len));
    try std.testing.expectEqualStrings(cs, out_conn[0..@intCast(out_len)]);

    var hstmt: usize = 0;
    try std.testing.expectEqual(SQL_SUCCESS, odbcAllocHandle(SQL_HANDLE_STMT, hdbc, &hstmt));
    try std.testing.expectEqual(SQL_SUCCESS, odbcExecDirectA(hstmt, "SELECT 1", SQL_NTS));
    try std.testing.expectEqual(SQL_SUCCESS, odbcFreeHandle(SQL_HANDLE_STMT, hstmt));
    try std.testing.expectEqual(SQL_SUCCESS, odbcDisconnect(hdbc));
    // Double disconnect sets 08003 diag
    try std.testing.expectEqual(SQL_ERROR, odbcDisconnect(hdbc));
    var state: [6]u8 = undefined;
    try std.testing.expectEqual(SQL_SUCCESS, odbcGetDiagRecA(SQL_HANDLE_DBC, hdbc, 1, &state, null, null, 0, null));
    try std.testing.expectEqualStrings("08003", state[0..5]);

    try std.testing.expectEqual(SQL_SUCCESS, odbcFreeHandle(SQL_HANDLE_DBC, hdbc));
    try std.testing.expectEqual(SQL_SUCCESS, odbcFreeHandle(SQL_HANDLE_ENV, henv));
}

test "enterprise_core CLR MetaHost -> RuntimeInfo -> RuntimeHost and Fusion GAC" {
    var mh_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, clrCreateInstance(&CLSID_CLRMetaHost, &IID_ICLRMetaHost, &mh_ptr));
    const mh: *com_base.ComObject = @ptrCast(@alignCast(mh_ptr.?));
    const mh_vtbl: *const ICLRMetaHostVtbl = @ptrCast(@alignCast(mh.lpVtbl));

    var ver_w: [16]u16 = undefined;
    _ = copyWStringFromAscii(&ver_w, "v4.0.30319");
    var ri_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, mh_vtbl.GetRuntime(mh, @ptrCast(&ver_w[0]), &IID_ICLRRuntimeInfo, &ri_ptr));
    const ri: *com_base.ComObject = @ptrCast(@alignCast(ri_ptr.?));
    const ri_vtbl: *const ICLRRuntimeInfoVtbl = @ptrCast(@alignCast(ri.lpVtbl));

    var out_ver: [32]u16 = undefined;
    var cch: u32 = 32;
    try std.testing.expectEqual(S_OK, ri_vtbl.GetVersionString(ri, &out_ver, &cch));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(out_ver[0 .. cch - 1], CLR_VERSION_STR));

    // Fusion AssemblyName & AssemblyEnum
    var an_ptr: ?*anyopaque = null;
    var an_w: [64]u16 = undefined;
    _ = copyWStringFromAscii(&an_w, "System.Core, Version=4.0.0.0, Culture=neutral");
    try std.testing.expectEqual(S_OK, fusionCreateAssemblyNameObject(&an_ptr, @ptrCast(&an_w[0]), 1, null));
    const an: *AssemblyNameObject = @ptrCast(@alignCast(an_ptr.?));
    var hi: u32 = 0;
    var lo: u32 = 0;
    try std.testing.expectEqual(S_OK, an.lpVtbl.GetVersion(an, &hi, &lo));
    try std.testing.expectEqual(@as(u32, 0x00040000), hi);
    _ = an.lpVtbl.Release(an);
}

test "enterprise_core NTDS SPN, SmartCard, TAPI, WIM, TWAIN, PrintTicket, Ctl3D" {
    var spn: [128]u8 = undefined;
    var spn_len: u32 = 128;
    try std.testing.expectEqual(ERROR_SUCCESS, ntdsMakeSpnA("HTTP", "srv.vodka.local", null, 8080, null, &spn_len, &spn));
    try std.testing.expectEqualStrings("HTTP/srv.vodka.local:8080", spn[0 .. spn_len - 1]);

    var sctx: usize = 0;
    try std.testing.expectEqual(SCARD_S_SUCCESS, scardEstablishContext(0, &sctx));
    try std.testing.expectEqual(SCARD_S_SUCCESS, scardIsValidContext(sctx));
    var rbuf: [128]u8 = undefined;
    var rcch: u32 = 128;
    try std.testing.expectEqual(SCARD_S_SUCCESS, scardListReadersA(sctx, &rbuf, &rcch));
    try std.testing.expectEqual(SCARD_S_SUCCESS, scardReleaseContext(sctx));

    var tapp: usize = 0;
    var ndevs: u32 = 99;
    try std.testing.expectEqual(LINEERR_NONE, tapiLineInitialize(&tapp, &ndevs, null));
    try std.testing.expectEqual(@as(u32, 0), ndevs);
    try std.testing.expectEqual(LINEERR_NONE, tapiLineShutdown(tapp));

    var wpath: [16]u16 = undefined;
    _ = copyWStringFromAscii(&wpath, "install.wim");
    const hwim = wimCreateFile(@ptrCast(&wpath[0]), 3, null);
    try std.testing.expect(hwim != 0);
    try std.testing.expectEqual(@as(u32, 1), wimGetImageCount(hwim));
    try std.testing.expectEqual(dllTrue(), wimCloseHandle(hwim));

    try std.testing.expectEqual(TWRC_SUCCESS, twainDsmEntry(null, null, DG_CONTROL, DAT_PARENT, MSG_OPENDSM, null));
    try std.testing.expectEqual(TWRC_ENDOFLIST, twainDsmEntry(null, null, DG_CONTROL, DAT_IDENTITY, MSG_GETFIRST, null));
    try std.testing.expectEqual(TWRC_SUCCESS, twainDsmEntry(null, null, DG_CONTROL, DAT_PARENT, MSG_CLOSEDSM, null));

    var hpt: usize = 0;
    try std.testing.expectEqual(S_OK, ptOpenProvider(@ptrCast(&wpath[0]), 1, null, &hpt));
    try std.testing.expectEqual(S_OK, ptCloseProvider(hpt));

    try std.testing.expectEqual(dllTrue(), ctl3dRegister());
    try std.testing.expectEqual(dllTrue(), ctl3dAutoSubclass());
    try std.testing.expectEqual(dllTrue(), ctl3dIsAutoSubclass());
    try std.testing.expectEqual(dllTrue(), ctl3dUnregister());
}
