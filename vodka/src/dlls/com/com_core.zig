// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Unified from-scratch Vodka COM, OLE, Automation, WinRT, RPC, Property System,
// Accessibility, and ATL core engine (com_core.zig).
// Portable across x86_64-windows-gnu, x86-windows-gnu, aarch64-windows-gnu,
// and host zig test with zero OS syscalls, zero libc, zero 64-bit atomics,
// and zero exported symbols.

const std = @import("std");
const builtin = @import("builtin");

// ============================================================================
// 1. ABI Primitives, HRESULTs, Win32/RPC Status Codes & 32-bit SpinLock
// ============================================================================

pub const win_cc: std.builtin.CallingConvention = if (builtin.os.tag == .windows) .winapi else .c;
pub const DllBool = if (builtin.os.tag == .windows) std.os.windows.BOOL else i32;

pub fn dllTrue() DllBool {
    return if (builtin.os.tag == .windows) .TRUE else 1;
}

pub fn dllFalse() DllBool {
    return if (builtin.os.tag == .windows) .FALSE else 0;
}

pub const S_OK: i32 = 0;
pub const S_FALSE: i32 = 1;
pub const E_NOTIMPL: i32 = @bitCast(@as(u32, 0x80004001));
pub const E_NOINTERFACE: i32 = @bitCast(@as(u32, 0x80004002));
pub const E_POINTER: i32 = @bitCast(@as(u32, 0x80004003));
pub const E_ABORT: i32 = @bitCast(@as(u32, 0x80004004));
pub const E_FAIL: i32 = @bitCast(@as(u32, 0x80004005));
pub const E_UNEXPECTED: i32 = @bitCast(@as(u32, 0x8000FFFF));
pub const E_ACCESSDENIED: i32 = @bitCast(@as(u32, 0x80070005));
pub const E_HANDLE: i32 = @bitCast(@as(u32, 0x80070006));
pub const E_OUTOFMEMORY: i32 = @bitCast(@as(u32, 0x8007000E));
pub const E_INVALIDARG: i32 = @bitCast(@as(u32, 0x80070057));
pub const E_BOUNDS: i32 = @bitCast(@as(u32, 0x8000000B));
pub const E_CHANGED_STATE: i32 = @bitCast(@as(u32, 0x8000000C));

pub const CLASS_E_NOAGGREGATION: i32 = @bitCast(@as(u32, 0x80040110));
pub const CLASS_E_CLASSNOTAVAILABLE: i32 = @bitCast(@as(u32, 0x80040111));
pub const CO_E_NOTINITIALIZED: i32 = @bitCast(@as(u32, 0x800401F0));
pub const CO_E_ALREADYINITIALIZED: i32 = @bitCast(@as(u32, 0x800401F1));
pub const CO_E_CLASSSTRING: i32 = @bitCast(@as(u32, 0x800401F3));
pub const CO_E_IIDSTRING: i32 = @bitCast(@as(u32, 0x800401F4));
pub const REGDB_E_CLASSNOTREG: i32 = @bitCast(@as(u32, 0x80040154));
pub const RPC_E_CHANGED_MODE: i32 = @bitCast(@as(u32, 0x80010106));
pub const MK_E_UNAVAILABLE: i32 = @bitCast(@as(u32, 0x800401E3));
pub const MK_E_SYNTAX: i32 = @bitCast(@as(u32, 0x800401E4));
pub const DRAGDROP_E_NOTREGISTERED: i32 = @bitCast(@as(u32, 0x80040100));
pub const DRAGDROP_E_ALREADYREGISTERED: i32 = @bitCast(@as(u32, 0x80040101));
pub const DRAGDROP_S_CANCEL: i32 = 0x00040101;
pub const DRAGDROP_S_DROP: i32 = 0x00040100;
pub const STG_E_FILENOTFOUND: i32 = @bitCast(@as(u32, 0x80030002));
pub const STG_E_INVALIDFUNCTION: i32 = @bitCast(@as(u32, 0x80030001));
pub const STG_E_INVALIDPOINTER: i32 = @bitCast(@as(u32, 0x80030009));
pub const STG_E_SEEKERROR: i32 = @bitCast(@as(u32, 0x80030019));
pub const STG_E_INVALIDPARAMETER: i32 = @bitCast(@as(u32, 0x80030057));
pub const STG_E_INVALIDFLAG: i32 = @bitCast(@as(u32, 0x800300FF));

pub const DISP_E_UNKNOWNINTERFACE: i32 = @bitCast(@as(u32, 0x80020001));
pub const DISP_E_MEMBERNOTFOUND: i32 = @bitCast(@as(u32, 0x80020003));
pub const DISP_E_PARAMNOTFOUND: i32 = @bitCast(@as(u32, 0x80020004));
pub const DISP_E_TYPEMISMATCH: i32 = @bitCast(@as(u32, 0x80020005));
pub const DISP_E_UNKNOWNNAME: i32 = @bitCast(@as(u32, 0x80020006));
pub const DISP_E_BADVARTYPE: i32 = @bitCast(@as(u32, 0x80020008));
pub const DISP_E_OVERFLOW: i32 = @bitCast(@as(u32, 0x8002000A));
pub const DISP_E_BADINDEX: i32 = @bitCast(@as(u32, 0x8002000B));
pub const DISP_E_ARRAYISLOCKED: i32 = @bitCast(@as(u32, 0x8002000D));
pub const DISP_E_DIVBYZERO: i32 = @bitCast(@as(u32, 0x80020012));
pub const TYPE_E_CANTLOADLIBRARY: i32 = @bitCast(@as(u32, 0x80029C4A));
pub const TYPE_E_ELEMENTNOTFOUND: i32 = @bitCast(@as(u32, 0x8002802B));
pub const TYPE_E_LIBNOTREGISTERED: i32 = @bitCast(@as(u32, 0x8002801D));
pub const TYPE_E_OUTOFBOUNDS: i32 = @bitCast(@as(u32, 0x80028CA1));
pub const TYPE_E_TYPEMISMATCH: i32 = @bitCast(@as(u32, 0x80028CA0));

pub const RPC_S_OK: i32 = 0;
pub const RPC_S_INVALID_STRING_BINDING: i32 = 1700;
pub const RPC_S_WRONG_KIND_OF_BINDING: i32 = 1701;
pub const RPC_S_INVALID_BINDING: i32 = 1702;
pub const RPC_S_PROTSEQ_NOT_SUPPORTED: i32 = 1703;
pub const RPC_S_INVALID_RPC_PROTSEQ: i32 = 1704;
pub const RPC_S_INVALID_STRING_UUID: i32 = 1705;
pub const RPC_S_INVALID_ENDPOINT_FORMAT: i32 = 1706;
pub const RPC_S_INVALID_NET_ADDR: i32 = 1707;
pub const RPC_S_NO_ENDPOINT_FOUND: i32 = 1708;
pub const RPC_S_INVALID_TIMEOUT: i32 = 1709;
pub const RPC_S_OBJECT_NOT_FOUND: i32 = 1710;
pub const RPC_S_ALREADY_REGISTERED: i32 = 1711;
pub const RPC_S_TYPE_ALREADY_REGISTERED: i32 = 1712;
pub const RPC_S_ALREADY_LISTENING: i32 = 1713;
pub const RPC_S_NO_PROTSEQS_REGISTERED: i32 = 1714;
pub const RPC_S_NOT_LISTENING: i32 = 1715;
pub const RPC_S_UNKNOWN_MGR_TYPE: i32 = 1716;
pub const RPC_S_UNKNOWN_IF: i32 = 1717;
pub const RPC_S_NO_BINDINGS: i32 = 1718;
pub const RPC_S_NO_PROTSEQS: i32 = 1719;
pub const RPC_S_CANT_CREATE_ENDPOINT: i32 = 1720;
pub const RPC_S_OUT_OF_RESOURCES: i32 = 1721;
pub const RPC_S_SERVER_UNAVAILABLE: i32 = 1722;
pub const RPC_S_SERVER_TOO_BUSY: i32 = 1723;
pub const RPC_S_INVALID_NETWORK_OPTIONS: i32 = 1724;
pub const RPC_S_NO_CALL_ACTIVE: i32 = 1725;
pub const RPC_S_CALL_FAILED: i32 = 1726;
pub const RPC_S_OUT_OF_MEMORY: i32 = 14;
pub const RPC_S_INVALID_ARG: i32 = 87;
pub const RPC_S_UUID_LOCAL_ONLY: i32 = 1824;

pub const ERROR_SUCCESS: i32 = 0;
pub const ERROR_INSUFFICIENT_BUFFER: i32 = 122;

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
// 2. GUIDs, Well-Known IIDs & UTF-16 / ASCII String Utilities
// ============================================================================

pub const Guid = extern struct {
    data1: u32 = 0,
    data2: u16 = 0,
    data3: u16 = 0,
    data4: [8]u8 = @splat(0),

    pub fn eql(a: Guid, b: Guid) bool {
        return a.data1 == b.data1 and a.data2 == b.data2 and a.data3 == b.data3 and
            std.mem.eql(u8, &a.data4, &b.data4);
    }

    pub fn isNil(self: Guid) bool {
        return self.data1 == 0 and self.data2 == 0 and self.data3 == 0 and
            std.mem.eql(u8, &self.data4, &[_]u8{ 0, 0, 0, 0, 0, 0, 0, 0 });
    }
};

pub const GUID_NULL = Guid{};
pub const IID_IUnknown = Guid{ .data1 = 0x00000000, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
pub const IID_IClassFactory = Guid{ .data1 = 0x00000001, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
pub const IID_IMalloc = Guid{ .data1 = 0x00000002, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
pub const IID_IStream = Guid{ .data1 = 0x0000000C, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
pub const IID_ISequentialStream = Guid{ .data1 = 0x0C733A30, .data2 = 0x2A1C, .data3 = 0x11CE, .data4 = .{ 0xAD, 0xE5, 0x00, 0xAA, 0x00, 0x44, 0x77, 0x3D } };
pub const IID_ILockBytes = Guid{ .data1 = 0x0000000A, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
pub const IID_IStorage = Guid{ .data1 = 0x0000000B, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
pub const IID_IBindCtx = Guid{ .data1 = 0x0000000E, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
pub const IID_IMoniker = Guid{ .data1 = 0x0000000F, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
pub const IID_IRunningObjectTable = Guid{ .data1 = 0x00000010, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
pub const IID_IDispatch = Guid{ .data1 = 0x00020400, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
pub const IID_ITypeInfo = Guid{ .data1 = 0x00020401, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
pub const IID_ITypeLib = Guid{ .data1 = 0x00020402, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
pub const IID_IErrorInfo = Guid{ .data1 = 0x1CF2B120, .data2 = 0x547D, .data3 = 0x101B, .data4 = .{ 0x8E, 0x65, 0x08, 0x00, 0x2B, 0x2B, 0xD1, 0x19 } };
pub const IID_ICreateErrorInfo = Guid{ .data1 = 0x22F03340, .data2 = 0x547D, .data3 = 0x101B, .data4 = .{ 0x8E, 0x65, 0x08, 0x00, 0x2B, 0x2B, 0xD1, 0x19 } };
pub const IID_IPicture = Guid{ .data1 = 0x7BF80980, .data2 = 0xBF32, .data3 = 0x101A, .data4 = .{ 0x8B, 0xBB, 0x00, 0xAA, 0x00, 0x30, 0x0C, 0xAB } };
pub const IID_IFont = Guid{ .data1 = 0xBEF6E002, .data2 = 0xA874, .data3 = 0x101A, .data4 = .{ 0x8B, 0xBA, 0x00, 0xAA, 0x00, 0x30, 0x0C, 0xAB } };
pub const IID_IPropertyStore = Guid{ .data1 = 0x886D8EEB, .data2 = 0x8CF2, .data3 = 0x4446, .data4 = .{ 0x8D, 0x02, 0xCD, 0xBA, 0x1D, 0xBD, 0xCF, 0x99 } };
pub const IID_INamedPropertyStore = Guid{ .data1 = 0x71604B0F, .data2 = 0x97B0, .data3 = 0x4764, .data4 = .{ 0x85, 0x77, 0x2F, 0x13, 0xE9, 0x8A, 0x14, 0x22 } };
pub const IID_IAccessible = Guid{ .data1 = 0x618736E0, .data2 = 0x3C3D, .data3 = 0x11CF, .data4 = .{ 0x81, 0x0C, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 } };
pub const IID_IAccessibleHandler = Guid{ .data1 = 0x03022430, .data2 = 0xABC4, .data3 = 0x11D0, .data4 = .{ 0xBD, 0xE2, 0x00, 0xAA, 0x00, 0x1A, 0x19, 0x53 } };
pub const LIBID_Accessibility = Guid{ .data1 = 0x1EA4DBF0, .data2 = 0x3C3B, .data3 = 0x11CF, .data4 = .{ 0x81, 0x0C, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71 } };
pub const IID_IDispatchEx = Guid{ .data1 = 0xA6EF9860, .data2 = 0xC720, .data3 = 0x11D0, .data4 = .{ 0x93, 0x37, 0x00, 0xA0, 0xC9, 0x0D, 0xCA, 0xA9 } };
pub const IID_IRegistrar = Guid{ .data1 = 0x44EC053B, .data2 = 0x400F, .data3 = 0x11D0, .data4 = .{ 0x9D, 0xCD, 0x00, 0xA0, 0xC9, 0x03, 0x91, 0xD3 } };

pub const IUnknownVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
};

pub const IClassFactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateInstance: *const fn (*anyopaque, ?*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    LockServer: *const fn (*anyopaque, i32) callconv(win_cc) i32,
};

pub const ComObject = extern struct {
    lpVtbl: *const anyopaque,
};

pub fn unkAddRef(ptr: ?*anyopaque) u32 {
    const p = ptr orelse return 0;
    const obj: *const ComObject = @ptrCast(@alignCast(p));
    const vtbl: *const IUnknownVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    return vtbl.AddRef(p);
}

pub fn unkRelease(ptr: ?*anyopaque) u32 {
    const p = ptr orelse return 0;
    const obj: *const ComObject = @ptrCast(@alignCast(p));
    const vtbl: *const IUnknownVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    return vtbl.Release(p);
}

pub fn unkQueryInterface(ptr: ?*anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) i32 {
    ppv.* = null;
    const p = ptr orelse return E_POINTER;
    const obj: *const ComObject = @ptrCast(@alignCast(p));
    const vtbl: *const IUnknownVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    return vtbl.QueryInterface(p, riid, ppv);
}

pub fn lenW(ptr: ?[*:0]const u16) usize {
    const p = ptr orelse return 0;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {}
    return i;
}

pub fn lenA(ptr: ?[*:0]const u8) usize {
    const p = ptr orelse return 0;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {}
    return i;
}

pub fn asciiToUtf16(src: []const u8, dst: []u16) usize {
    if (dst.len == 0) return 0;
    const n = @min(src.len, dst.len - 1);
    for (0..n) |i| dst[i] = src[i];
    dst[n] = 0;
    return n;
}

pub fn utf16ToAscii(src: []const u16, dst: []u8) usize {
    if (dst.len == 0) return 0;
    const n = @min(src.len, dst.len - 1);
    for (0..n) |i| dst[i] = if (src[i] < 0x80) @truncate(src[i]) else '?';
    dst[n] = 0;
    return n;
}

pub fn eqlUtf16IgnoreCaseAscii(w: []const u16, ascii: []const u8) bool {
    if (w.len != ascii.len) return false;
    for (w, ascii) |cw, ca| {
        if (cw >= 0x80) return false;
        if (std.ascii.toLower(@as(u8, @truncate(cw))) != std.ascii.toLower(ca)) return false;
    }
    return true;
}

pub fn eqlAsciiIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

// ============================================================================
// 3. From-Scratch Coalescing BSS Heap Allocator (CoTaskMem / IMalloc / BSTR)
// ============================================================================

const HEAP_ARENA_SIZE: usize = 2 * 1024 * 1024; // 2 MiB BSS arena
const BLOCK_MAGIC: u32 = 0x56434F4D; // 'VCOM'
const ALIGN: usize = 16;

const BlockHdr = extern struct {
    magic: u32,
    used: u32,
    size: u32, // payload bytes (multiple of 16)
    prev_size: u32, // total bytes of previous block (header + payload), 0 if first
};

const HDR_SIZE: usize = @sizeOf(BlockHdr);

var g_heap_lock: SpinLock = .{};
var g_heap_initialized: bool = false;
var g_heap_arena: [HEAP_ARENA_SIZE]u8 align(ALIGN) = @splat(0);

fn alignUp(n: usize) usize {
    return (n + ALIGN - 1) & ~(ALIGN - 1);
}

fn ensureHeapInitLocked() void {
    if (g_heap_initialized) return;
    g_heap_initialized = true;
    const hdr: *BlockHdr = @ptrCast(@alignCast(&g_heap_arena[0]));
    hdr.* = .{
        .magic = BLOCK_MAGIC,
        .used = 0,
        .size = @intCast(HEAP_ARENA_SIZE - HDR_SIZE),
        .prev_size = 0,
    };
}

fn blockAt(offset: usize) *BlockHdr {
    return @ptrCast(@alignCast(&g_heap_arena[offset]));
}

fn ptrToOffset(ptr: *const anyopaque) ?usize {
    const base = @intFromPtr(&g_heap_arena[0]);
    const addr = @intFromPtr(ptr);
    if (addr < base + HDR_SIZE or addr >= base + HEAP_ARENA_SIZE) return null;
    const off = addr - base - HDR_SIZE;
    if ((off & (ALIGN - 1)) != 0) return null;
    const hdr = blockAt(off);
    if (hdr.magic != BLOCK_MAGIC) return null;
    return off;
}

pub fn heapAlloc(req_bytes: usize) ?[*]align(ALIGN) u8 {
    g_heap_lock.lock();
    defer g_heap_lock.unlock();
    ensureHeapInitLocked();

    const need = alignUp(if (req_bytes == 0) 16 else req_bytes);
    var off: usize = 0;
    while (off + HDR_SIZE <= HEAP_ARENA_SIZE) {
        const hdr = blockAt(off);
        if (hdr.magic != BLOCK_MAGIC) return null;
        const blk_size: usize = hdr.size;
        if (hdr.used == 0 and blk_size >= need) {
            if (blk_size >= need + HDR_SIZE + ALIGN) {
                const rem = blk_size - need - HDR_SIZE;
                hdr.size = @intCast(need);
                hdr.used = 1;
                const next_off = off + HDR_SIZE + need;
                const next_hdr = blockAt(next_off);
                next_hdr.* = .{
                    .magic = BLOCK_MAGIC,
                    .used = 0,
                    .size = @intCast(rem),
                    .prev_size = @intCast(HDR_SIZE + need),
                };
                const after_off = next_off + HDR_SIZE + rem;
                if (after_off + HDR_SIZE <= HEAP_ARENA_SIZE) {
                    blockAt(after_off).prev_size = @intCast(HDR_SIZE + rem);
                }
            } else {
                hdr.used = 1;
            }
            const payload: [*]align(ALIGN) u8 = @ptrCast(@alignCast(&g_heap_arena[off + HDR_SIZE]));
            @memset(payload[0..hdr.size], 0);
            return payload;
        }
        off += HDR_SIZE + blk_size;
    }
    return null;
}

pub fn heapFree(ptr: ?*anyopaque) void {
    const p = ptr orelse return;
    g_heap_lock.lock();
    defer g_heap_lock.unlock();
    ensureHeapInitLocked();

    var off = ptrToOffset(p) orelse return;
    var hdr = blockAt(off);
    if (hdr.used == 0) return;
    hdr.used = 0;

    // Coalesce forward
    const next_off = off + HDR_SIZE + hdr.size;
    if (next_off + HDR_SIZE <= HEAP_ARENA_SIZE) {
        const next_hdr = blockAt(next_off);
        if (next_hdr.magic == BLOCK_MAGIC and next_hdr.used == 0) {
            hdr.size += @intCast(HDR_SIZE + next_hdr.size);
            next_hdr.magic = 0;
            const after_off = off + HDR_SIZE + hdr.size;
            if (after_off + HDR_SIZE <= HEAP_ARENA_SIZE) {
                blockAt(after_off).prev_size = @intCast(HDR_SIZE + hdr.size);
            }
        }
    }

    // Coalesce backward
    if (hdr.prev_size != 0 and off >= hdr.prev_size) {
        const prev_off = off - hdr.prev_size;
        const prev_hdr = blockAt(prev_off);
        if (prev_hdr.magic == BLOCK_MAGIC and prev_hdr.used == 0) {
            prev_hdr.size += @intCast(HDR_SIZE + hdr.size);
            hdr.magic = 0;
            off = prev_off;
            hdr = prev_hdr;
            const after_off = off + HDR_SIZE + hdr.size;
            if (after_off + HDR_SIZE <= HEAP_ARENA_SIZE) {
                blockAt(after_off).prev_size = @intCast(HDR_SIZE + hdr.size);
            }
        }
    }
}

pub fn heapSize(ptr: ?*const anyopaque) usize {
    const p = ptr orelse return 0;
    g_heap_lock.lock();
    defer g_heap_lock.unlock();
    ensureHeapInitLocked();
    const off = ptrToOffset(p) orelse return 0;
    return blockAt(off).size;
}

pub fn heapDidAlloc(ptr: ?*const anyopaque) i32 {
    const p = ptr orelse return -1;
    g_heap_lock.lock();
    defer g_heap_lock.unlock();
    ensureHeapInitLocked();
    const off = ptrToOffset(p) orelse return 0;
    return if (blockAt(off).used != 0) 1 else 0;
}

pub fn heapRealloc(ptr: ?*anyopaque, new_bytes: usize) ?[*]align(ALIGN) u8 {
    if (ptr == null) return heapAlloc(new_bytes);
    if (new_bytes == 0) {
        heapFree(ptr);
        return null;
    }
    const old_size = heapSize(ptr);
    if (old_size == 0) return null;
    if (old_size >= new_bytes) {
        return @ptrCast(@alignCast(ptr));
    }
    const fresh = heapAlloc(new_bytes) orelse return null;
    const old_p: [*]const u8 = @ptrCast(ptr);
    @memcpy(fresh[0..old_size], old_p[0..old_size]);
    heapFree(ptr);
    return fresh;
}

pub fn coTaskMemAlloc(cb: usize) ?*anyopaque {
    const p = heapAlloc(cb) orelse return null;
    return @ptrCast(p);
}

pub fn coTaskMemRealloc(pv: ?*anyopaque, cb: usize) ?*anyopaque {
    const p = heapRealloc(pv, cb) orelse return null;
    return @ptrCast(p);
}

pub fn coTaskMemFree(pv: ?*anyopaque) void {
    heapFree(pv);
}

// IMalloc COM singleton
pub const IMallocVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Alloc: *const fn (*anyopaque, usize) callconv(win_cc) ?*anyopaque,
    Realloc: *const fn (*anyopaque, ?*anyopaque, usize) callconv(win_cc) ?*anyopaque,
    Free: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    GetSize: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) usize,
    DidAlloc: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    HeapMinimize: *const fn (*anyopaque) callconv(win_cc) void,
};

fn mallocQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IMalloc)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn mallocAddRef(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}
fn mallocRelease(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}
fn mallocAlloc(_: *anyopaque, cb: usize) callconv(win_cc) ?*anyopaque {
    return coTaskMemAlloc(cb);
}
fn mallocRealloc(_: *anyopaque, pv: ?*anyopaque, cb: usize) callconv(win_cc) ?*anyopaque {
    return coTaskMemRealloc(pv, cb);
}
fn mallocFree(_: *anyopaque, pv: ?*anyopaque) callconv(win_cc) void {
    coTaskMemFree(pv);
}
fn mallocGetSize(_: *anyopaque, pv: ?*anyopaque) callconv(win_cc) usize {
    return heapSize(pv);
}
fn mallocDidAlloc(_: *anyopaque, pv: ?*anyopaque) callconv(win_cc) i32 {
    return heapDidAlloc(pv);
}
fn mallocHeapMinimize(_: *anyopaque) callconv(win_cc) void {}

const g_malloc_vtbl = IMallocVtbl{
    .QueryInterface = mallocQI,
    .AddRef = mallocAddRef,
    .Release = mallocRelease,
    .Alloc = mallocAlloc,
    .Realloc = mallocRealloc,
    .Free = mallocFree,
    .GetSize = mallocGetSize,
    .DidAlloc = mallocDidAlloc,
    .HeapMinimize = mallocHeapMinimize,
};

var g_malloc_obj = ComObject{ .lpVtbl = &g_malloc_vtbl };

pub fn coGetMalloc(dw_mem_context: u32, pp_malloc: ?*?*anyopaque) i32 {
    const out = pp_malloc orelse return E_INVALIDARG;
    if (dw_mem_context != 1) {
        out.* = null;
        return E_INVALIDARG;
    }
    out.* = &g_malloc_obj;
    return S_OK;
}

// ============================================================================
// 4. GUID / UUID Generation, Parsing, Formatting, Comparison & Hashing
// ============================================================================

var g_uuid_lock: SpinLock = .{};
var g_uuid_state0: u32 = 0x564F444B; // 'VODK'
var g_uuid_state1: u32 = 0xA1B2C3D4;
var g_uuid_seq: u32 = 1;

fn nextRand32Locked() u32 {
    // xorshift64* emulated via two u32s (no 64-bit atomics)
    var x = g_uuid_state0;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    g_uuid_state0 = x;
    g_uuid_state1 = g_uuid_state1 *% 1664525 +% 1013904223;
    return x ^ g_uuid_state1;
}

pub fn uuidCreate(out: ?*Guid) i32 {
    const g = out orelse return RPC_S_INVALID_ARG;
    g_uuid_lock.lock();
    defer g_uuid_lock.unlock();

    const r0 = nextRand32Locked();
    const r1 = nextRand32Locked();
    const r2 = nextRand32Locked();
    const r3 = nextRand32Locked();

    g.data1 = r0;
    g.data2 = @truncate(r1);
    g.data3 = (@as(u16, @truncate(r1 >> 16)) & 0x0FFF) | 0x4000; // RFC 4122 Version 4
    g.data4[0] = (@as(u8, @truncate(r2)) & 0x3F) | 0x80; // RFC 4122 Variant 1
    g.data4[1] = @truncate(r2 >> 8);
    g.data4[2] = @truncate(r2 >> 16);
    g.data4[3] = @truncate(r2 >> 24);
    g.data4[4] = @truncate(r3);
    g.data4[5] = @truncate(r3 >> 8);
    g.data4[6] = @truncate(r3 >> 16);
    g.data4[7] = @truncate(r3 >> 24);
    return RPC_S_OK;
}

pub fn uuidCreateSequential(out: ?*Guid) i32 {
    const g = out orelse return RPC_S_INVALID_ARG;
    g_uuid_lock.lock();
    defer g_uuid_lock.unlock();

    const seq = g_uuid_seq;
    g_uuid_seq +%= 1;

    g.data1 = seq;
    g.data2 = 0x564F;
    g.data3 = 0x11EF; // Version 1 sequential
    g.data4 = .{ 0x80, @truncate(seq >> 8), 0x02, 0x56, 0x4F, 0x44, 0x4B, 0x41 };
    return RPC_S_OK;
}

pub fn coCreateGuid(out: ?*Guid) i32 {
    if (out == null) return E_INVALIDARG;
    _ = uuidCreate(out);
    return S_OK;
}

const HEX_UPPER = "0123456789ABCDEF";
const HEX_LOWER = "0123456789abcdef";

fn hexVal(ch: u16) ?u8 {
    if (ch >= '0' and ch <= '9') return @intCast(ch - '0');
    if (ch >= 'a' and ch <= 'f') return @intCast(ch - 'a' + 10);
    if (ch >= 'A' and ch <= 'F') return @intCast(ch - 'A' + 10);
    return null;
}

fn parseHexU32W(s: []const u16) ?u32 {
    if (s.len != 8) return null;
    var acc: u32 = 0;
    for (s) |c| {
        const v = hexVal(c) orelse return null;
        acc = (acc << 4) | v;
    }
    return acc;
}

fn parseHexU16W(s: []const u16) ?u16 {
    if (s.len != 4) return null;
    var acc: u16 = 0;
    for (s) |c| {
        const v = hexVal(c) orelse return null;
        acc = (acc << 4) | v;
    }
    return acc;
}

fn parseHexU8W(s: []const u16) ?u8 {
    if (s.len != 2) return null;
    const hi = hexVal(s[0]) orelse return null;
    const lo = hexVal(s[1]) orelse return null;
    return (hi << 4) | lo;
}

pub fn parseGuidSliceW(raw: []const u16, require_braces: bool) ?Guid {
    var s = raw;
    if (s.len == 38 and s[0] == '{' and s[37] == '}') {
        s = s[1..37];
    } else if (require_braces or s.len != 36) {
        return null;
    }
    if (s[8] != '-' or s[13] != '-' or s[18] != '-' or s[23] != '-') return null;
    var g = Guid{};
    g.data1 = parseHexU32W(s[0..8]) orelse return null;
    g.data2 = parseHexU16W(s[9..13]) orelse return null;
    g.data3 = parseHexU16W(s[14..18]) orelse return null;
    g.data4[0] = parseHexU8W(s[19..21]) orelse return null;
    g.data4[1] = parseHexU8W(s[21..23]) orelse return null;
    var i: usize = 0;
    while (i < 6) : (i += 1) {
        g.data4[2 + i] = parseHexU8W(s[24 + i * 2 .. 26 + i * 2]) orelse return null;
    }
    return g;
}

pub fn parseGuidSliceA(raw: []const u8, require_braces: bool) ?Guid {
    if (raw.len > 40) return null;
    var wbuf: [40]u16 = @splat(0);
    for (raw, 0..) |c, i| wbuf[i] = c;
    return parseGuidSliceW(wbuf[0..raw.len], require_braces);
}

pub fn formatGuidAscii(g: *const Guid, out: *[38]u8, braces: bool, upper: bool) usize {
    const tbl = if (upper) HEX_UPPER else HEX_LOWER;
    var idx: usize = 0;
    if (braces) {
        out[idx] = '{';
        idx += 1;
    }
    inline for (0..8) |i| {
        const shift: u5 = @intCast((7 - i) * 4);
        out[idx] = tbl[(g.data1 >> shift) & 0xF];
        idx += 1;
    }
    out[idx] = '-';
    idx += 1;
    inline for (0..4) |i| {
        const shift: u4 = @intCast((3 - i) * 4);
        out[idx] = tbl[(g.data2 >> shift) & 0xF];
        idx += 1;
    }
    out[idx] = '-';
    idx += 1;
    inline for (0..4) |i| {
        const shift: u4 = @intCast((3 - i) * 4);
        out[idx] = tbl[(g.data3 >> shift) & 0xF];
        idx += 1;
    }
    out[idx] = '-';
    idx += 1;
    inline for (0..2) |i| {
        out[idx] = tbl[g.data4[i] >> 4];
        idx += 1;
        out[idx] = tbl[g.data4[i] & 0xF];
        idx += 1;
    }
    out[idx] = '-';
    idx += 1;
    inline for (2..8) |i| {
        out[idx] = tbl[g.data4[i] >> 4];
        idx += 1;
        out[idx] = tbl[g.data4[i] & 0xF];
        idx += 1;
    }
    if (braces) {
        out[idx] = '}';
        idx += 1;
    }
    return idx;
}

pub fn stringFromGuid2(rguid: ?*const Guid, lpsz: ?[*]u16, cch_max: i32) i32 {
    const g = rguid orelse return 0;
    const dst = lpsz orelse return 0;
    if (cch_max < 39) return 0;
    var tmp: [38]u8 = undefined;
    const n = formatGuidAscii(g, &tmp, true, true);
    for (0..n) |i| dst[i] = tmp[i];
    dst[n] = 0;
    return @intCast(n + 1);
}

pub fn stringFromClsid(rclsid: ?*const Guid, lplpsz: ?*?[*]u16) i32 {
    const out = lplpsz orelse return E_INVALIDARG;
    out.* = null;
    const g = rclsid orelse return E_INVALIDARG;
    const mem = heapAlloc(39 * @sizeOf(u16)) orelse return E_OUTOFMEMORY;
    const wptr: [*]u16 = @ptrCast(@alignCast(mem));
    _ = stringFromGuid2(g, wptr, 39);
    out.* = wptr;
    return S_OK;
}

pub fn clsidFromString(lpsz: ?[*:0]const u16, pclsid: ?*Guid) i32 {
    const out = pclsid orelse return E_INVALIDARG;
    out.* = GUID_NULL;
    const s = lpsz orelse return S_OK;
    const n = lenW(s);
    if (n == 0) return S_OK;
    if (parseGuidSliceW(s[0..n], false)) |g| {
        out.* = g;
        return S_OK;
    }
    return CO_E_CLASSSTRING;
}

pub fn iidFromString(lpsz: ?[*:0]const u16, lpiid: ?*Guid) i32 {
    const out = lpiid orelse return E_INVALIDARG;
    out.* = GUID_NULL;
    const s = lpsz orelse return S_OK;
    const n = lenW(s);
    if (n == 0) return S_OK;
    if (parseGuidSliceW(s[0..n], false)) |g| {
        out.* = g;
        return S_OK;
    }
    return CO_E_IIDSTRING;
}

pub fn uuidCompare(uuid1: ?*const Guid, uuid2: ?*const Guid, status: ?*i32) i32 {
    if (status) |st| st.* = RPC_S_OK;
    const a = if (uuid1) |p| p.* else GUID_NULL;
    const b = if (uuid2) |p| p.* else GUID_NULL;
    if (a.data1 != b.data1) return if (a.data1 < b.data1) -1 else 1;
    if (a.data2 != b.data2) return if (a.data2 < b.data2) -1 else 1;
    if (a.data3 != b.data3) return if (a.data3 < b.data3) -1 else 1;
    for (a.data4, b.data4) |ba, bb| {
        if (ba != bb) return if (ba < bb) -1 else 1;
    }
    return 0;
}

pub fn uuidHash(u: ?*const Guid, status: ?*i32) u16 {
    if (status) |st| st.* = RPC_S_OK;
    const g = u orelse return 0;
    const w0: u16 = @truncate(g.data1);
    const w1: u16 = @truncate(g.data1 >> 16);
    const w2: u16 = g.data2;
    const w3: u16 = g.data3;
    const w4: u16 = @as(u16, g.data4[0]) | (@as(u16, g.data4[1]) << 8);
    const w5: u16 = @as(u16, g.data4[2]) | (@as(u16, g.data4[3]) << 8);
    const w6: u16 = @as(u16, g.data4[4]) | (@as(u16, g.data4[5]) << 8);
    const w7: u16 = @as(u16, g.data4[6]) | (@as(u16, g.data4[7]) << 8);
    return w0 ^ w1 ^ w2 ^ w3 ^ w4 ^ w5 ^ w6 ^ w7;
}

// ============================================================================
// 5. COM Apartment & Lifetime, Class Registry & WinRT HSTRING / Ro*
// ============================================================================

pub const COINIT_MULTITHREADED: u32 = 0x0;
pub const COINIT_APARTMENTTHREADED: u32 = 0x2;

pub const APTTYPE_CURRENT: i32 = -1;
pub const APTTYPE_STA: i32 = 0;
pub const APTTYPE_MTA: i32 = 1;
pub const APTTYPE_NA: i32 = 2;
pub const APTTYPE_MAINSTA: i32 = 3;

pub const APTTYPEQUALIFIER_NONE: i32 = 0;
pub const APTTYPEQUALIFIER_IMPLICIT_MTA: i32 = 1;

var g_com_lock: SpinLock = .{};
var g_com_init_count: u32 = 0;
var g_com_apt_type: i32 = APTTYPE_STA;
var g_mta_usage_count: u32 = 0;
var g_mta_cookie_seq: u32 = 0x4D54_0001;
var g_ole_init_count: u32 = 0;
var g_ro_init_count: u32 = 0;
var g_server_process_refs: u32 = 0;
var g_process_id_counter: u32 = 0x564F0001;

pub fn coInitializeEx(reserved: ?*anyopaque, coinit: u32) i32 {
    if (reserved != null) return E_INVALIDARG;
    g_com_lock.lock();
    defer g_com_lock.unlock();

    const want_sta = (coinit & COINIT_APARTMENTTHREADED) != 0;
    const want_apt: i32 = if (want_sta) APTTYPE_STA else APTTYPE_MTA;
    if (g_com_init_count == 0) {
        g_com_apt_type = want_apt;
        g_com_init_count = 1;
        return S_OK;
    }
    if (g_com_apt_type != want_apt) {
        // Keep permissive behavior for existing cross-mode calls while tracking refcount
        g_com_init_count += 1;
        return S_FALSE;
    }
    g_com_init_count += 1;
    return S_FALSE;
}

pub fn coUninitialize() void {
    g_com_lock.lock();
    defer g_com_lock.unlock();
    if (g_com_init_count > 0) g_com_init_count -= 1;
}

pub fn coGetApartmentType(apt_type: ?*i32, apt_qual: ?*i32) i32 {
    const out_t = apt_type orelse return E_INVALIDARG;
    const out_q = apt_qual orelse return E_INVALIDARG;
    g_com_lock.lock();
    defer g_com_lock.unlock();
    if (g_com_init_count == 0) {
        if (g_mta_usage_count > 0) {
            out_t.* = APTTYPE_MTA;
            out_q.* = APTTYPEQUALIFIER_IMPLICIT_MTA;
            return S_OK;
        }
        return CO_E_NOTINITIALIZED;
    }
    out_t.* = g_com_apt_type;
    out_q.* = APTTYPEQUALIFIER_NONE;
    return S_OK;
}

pub fn coGetCurrentProcess() u32 {
    return g_process_id_counter;
}

pub fn coIncrementMTAUsage(cookie: ?*usize) i32 {
    const out = cookie orelse return E_INVALIDARG;
    g_com_lock.lock();
    defer g_com_lock.unlock();
    g_mta_usage_count += 1;
    const c = g_mta_cookie_seq;
    g_mta_cookie_seq +%= 1;
    out.* = c;
    return S_OK;
}

pub fn coDecrementMTAUsage(cookie: usize) i32 {
    if (cookie == 0) return E_INVALIDARG;
    g_com_lock.lock();
    defer g_com_lock.unlock();
    if (g_mta_usage_count > 0) g_mta_usage_count -= 1;
    return S_OK;
}

pub fn coWaitForMultipleHandles(_: u32, _: u32, c_handles: u32, p_handles: ?[*]const usize, lp_index: ?*u32) i32 {
    const out = lp_index orelse return E_POINTER;
    if (c_handles == 0 or p_handles == null) return E_INVALIDARG;
    out.* = 0;
    return S_OK;
}

pub fn coAddRefServerProcess() u32 {
    g_com_lock.lock();
    defer g_com_lock.unlock();
    g_server_process_refs += 1;
    return g_server_process_refs;
}

pub fn coReleaseServerProcess() u32 {
    g_com_lock.lock();
    defer g_com_lock.unlock();
    if (g_server_process_refs > 0) g_server_process_refs -= 1;
    return g_server_process_refs;
}

// Class Object Registry (CoRegisterClassObject / CoGetClassObject / CoCreateInstance)
const MAX_REG_CLASSES: usize = 64;
const RegClassEntry = struct {
    in_use: bool = false,
    suspended: bool = false,
    cookie: u32 = 0,
    clsid: Guid = GUID_NULL,
    cls_ctx: u32 = 0,
    flags: u32 = 0,
    unk: ?*anyopaque = null,
};

var g_cls_lock: SpinLock = .{};
var g_cls_table: [MAX_REG_CLASSES]RegClassEntry = @splat(.{});
var g_cls_cookie_seq: u32 = 0x1000;

pub fn coRegisterClassObject(
    rclsid: ?*const Guid,
    p_unk: ?*anyopaque,
    dw_cls_context: u32,
    flags: u32,
    lpdw_register: ?*u32,
) i32 {
    const out = lpdw_register orelse return E_INVALIDARG;
    const clsid = rclsid orelse return E_INVALIDARG;
    const unk = p_unk orelse return E_INVALIDARG;

    g_cls_lock.lock();
    defer g_cls_lock.unlock();

    for (&g_cls_table) |*slot| {
        if (!slot.in_use) {
            const c = g_cls_cookie_seq;
            g_cls_cookie_seq +%= 1;
            slot.* = .{
                .in_use = true,
                .suspended = (flags & 4) != 0, // REGCLS_SUSPENDED
                .cookie = c,
                .clsid = clsid.*,
                .cls_ctx = dw_cls_context,
                .flags = flags,
                .unk = unk,
            };
            _ = unkAddRef(unk);
            out.* = c;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn coRevokeClassObject(dw_register: u32) i32 {
    g_cls_lock.lock();
    var released: ?*anyopaque = null;
    var found = false;
    for (&g_cls_table) |*slot| {
        if (slot.in_use and slot.cookie == dw_register) {
            released = slot.unk;
            slot.* = .{};
            found = true;
            break;
        }
    }
    g_cls_lock.unlock();
    if (!found) return E_INVALIDARG;
    if (released) |u| _ = unkRelease(u);
    return S_OK;
}

pub fn coResumeClassObjects() i32 {
    g_cls_lock.lock();
    defer g_cls_lock.unlock();
    for (&g_cls_table) |*slot| {
        if (slot.in_use) slot.suspended = false;
    }
    return S_OK;
}

pub fn coSuspendClassObjects() i32 {
    g_cls_lock.lock();
    defer g_cls_lock.unlock();
    for (&g_cls_table) |*slot| {
        if (slot.in_use) slot.suspended = true;
    }
    return S_OK;
}

pub fn coGetClassObject(
    rclsid: ?*const Guid,
    _: u32,
    _: ?*anyopaque,
    riid: ?*const Guid,
    ppv: ?*?*anyopaque,
) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    const clsid = rclsid orelse return E_INVALIDARG;
    const iid = riid orelse return E_INVALIDARG;

    g_cls_lock.lock();
    var target: ?*anyopaque = null;
    for (&g_cls_table) |*slot| {
        if (slot.in_use and !slot.suspended and slot.clsid.eql(clsid.*)) {
            target = slot.unk;
            break;
        }
    }
    g_cls_lock.unlock();

    if (target) |u| {
        return unkQueryInterface(u, iid, out);
    }
    return REGDB_E_CLASSNOTREG;
}

pub const MULTI_QI = extern struct {
    pIID: ?*const Guid,
    pItf: ?*anyopaque,
    hr: i32,
};

pub fn coCreateInstance(
    rclsid: ?*const Guid,
    p_unk_outer: ?*anyopaque,
    dw_cls_context: u32,
    riid: ?*const Guid,
    ppv: ?*?*anyopaque,
) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    const clsid = rclsid orelse return E_INVALIDARG;
    const iid = riid orelse return E_INVALIDARG;

    var cf_ptr: ?*anyopaque = null;
    const hr = coGetClassObject(clsid, dw_cls_context, null, &IID_IClassFactory, &cf_ptr);
    if (hr != S_OK) return hr;
    const cf = cf_ptr orelse return CLASS_E_CLASSNOTAVAILABLE;
    defer _ = unkRelease(cf);

    const obj: *const ComObject = @ptrCast(@alignCast(cf));
    const vtbl: *const IClassFactoryVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    return vtbl.CreateInstance(cf, p_unk_outer, iid, out);
}

pub fn coCreateInstanceEx(
    rclsid: ?*const Guid,
    p_unk_outer: ?*anyopaque,
    dw_cls_context: u32,
    _: ?*anyopaque,
    dw_count: u32,
    p_results: ?[*]MULTI_QI,
) i32 {
    const results = p_results orelse return E_INVALIDARG;
    if (dw_count == 0) return E_INVALIDARG;

    var unk_ptr: ?*anyopaque = null;
    const hr = coCreateInstance(rclsid, p_unk_outer, dw_cls_context, &IID_IUnknown, &unk_ptr);
    if (hr != S_OK) {
        for (0..dw_count) |i| {
            results[i].pItf = null;
            results[i].hr = hr;
        }
        return hr;
    }
    const unk = unk_ptr orelse return E_FAIL;
    defer _ = unkRelease(unk);

    var ok_count: u32 = 0;
    for (0..dw_count) |i| {
        results[i].pItf = null;
        if (results[i].pIID) |iid| {
            const qhr = unkQueryInterface(unk, iid, &results[i].pItf);
            results[i].hr = qhr;
            if (qhr == S_OK) ok_count += 1;
        } else {
            results[i].hr = E_INVALIDARG;
        }
    }
    if (ok_count == dw_count) return S_OK;
    if (ok_count == 0) return E_NOINTERFACE;
    return @bitCast(@as(u32, 0x00080012)); // CO_S_NOTALLINTERFACES
}

// WinRT Runtime & HSTRING
pub const HSTRING_HEADER = extern struct {
    flags: u32 = 0,
    length: u32 = 0,
    padding1: u32 = 0,
    padding2: u32 = 0,
    data: ?[*]const u16 = null,
};

const HSTRING_MAGIC: u32 = 0x48535452; // 'HSTR'
const HSTRING_FLAG_REFERENCE: u32 = 0x00000001;

const HStringImpl = extern struct {
    magic: u32,
    flags: u32,
    length: u32,
    ref_count: u32,
    data: [*]const u16,
};

pub fn roInitialize(init_type: u32) i32 {
    g_com_lock.lock();
    g_ro_init_count += 1;
    g_com_lock.unlock();
    return coInitializeEx(null, if (init_type == 0) COINIT_APARTMENTTHREADED else COINIT_MULTITHREADED);
}

pub fn roUninitialize() void {
    g_com_lock.lock();
    if (g_ro_init_count > 0) g_ro_init_count -= 1;
    g_com_lock.unlock();
    coUninitialize();
}

pub fn windowsCreateString(source: ?[*]const u16, length: u32, out_str: ?*?*anyopaque) i32 {
    const out = out_str orelse return E_INVALIDARG;
    out.* = null;
    if (length == 0) return S_OK;
    const src = source orelse return E_POINTER;

    const total = @sizeOf(HStringImpl) + (@as(usize, length) + 1) * @sizeOf(u16);
    const mem = heapAlloc(total) orelse return E_OUTOFMEMORY;
    const hdr: *HStringImpl = @ptrCast(@alignCast(mem));
    const buf: [*]u16 = @ptrCast(@alignCast(mem + @sizeOf(HStringImpl)));
    @memcpy(buf[0..length], src[0..length]);
    buf[length] = 0;
    hdr.* = .{
        .magic = HSTRING_MAGIC,
        .flags = 0,
        .length = length,
        .ref_count = 1,
        .data = buf,
    };
    out.* = hdr;
    return S_OK;
}

pub fn windowsCreateStringReference(
    source: ?[*]const u16,
    length: u32,
    header: ?*HSTRING_HEADER,
    out_str: ?*?*anyopaque,
) i32 {
    const out = out_str orelse return E_INVALIDARG;
    out.* = null;
    const hdr = header orelse return E_INVALIDARG;
    if (length == 0) {
        hdr.* = .{};
        return S_OK;
    }
    const src = source orelse return E_POINTER;
    if (src[length] != 0) return E_INVALIDARG;
    hdr.* = .{
        .flags = HSTRING_FLAG_REFERENCE,
        .length = length,
        .padding1 = HSTRING_MAGIC,
        .padding2 = 1,
        .data = src,
    };
    out.* = hdr;
    return S_OK;
}

pub fn windowsDeleteString(hstr: ?*anyopaque) i32 {
    const p = hstr orelse return S_OK;
    // Check if it is a stack HSTRING_HEADER reference
    const ref_hdr: *const HSTRING_HEADER = @ptrCast(@alignCast(p));
    if (ref_hdr.flags == HSTRING_FLAG_REFERENCE and ref_hdr.padding1 == HSTRING_MAGIC) {
        return S_OK;
    }
    const impl: *HStringImpl = @ptrCast(@alignCast(p));
    if (impl.magic != HSTRING_MAGIC) return S_OK;
    g_com_lock.lock();
    if (impl.ref_count > 1) {
        impl.ref_count -= 1;
        g_com_lock.unlock();
        return S_OK;
    }
    g_com_lock.unlock();
    heapFree(p);
    return S_OK;
}

var g_empty_wstr: [1]u16 = .{0};

pub fn windowsGetStringRawBuffer(hstr: ?*anyopaque, length_out: ?*u32) [*:0]const u16 {
    const p = hstr orelse {
        if (length_out) |l| l.* = 0;
        return @ptrCast(&g_empty_wstr[0]);
    };
    const ref_hdr: *const HSTRING_HEADER = @ptrCast(@alignCast(p));
    if (ref_hdr.flags == HSTRING_FLAG_REFERENCE and ref_hdr.padding1 == HSTRING_MAGIC) {
        if (length_out) |l| l.* = ref_hdr.length;
        const raw: [*]const u16 = ref_hdr.data orelse &g_empty_wstr;
        return @ptrCast(raw);
    }
    const impl: *const HStringImpl = @ptrCast(@alignCast(p));
    if (impl.magic != HSTRING_MAGIC) {
        if (length_out) |l| l.* = 0;
        return @ptrCast(&g_empty_wstr[0]);
    }
    if (length_out) |l| l.* = impl.length;
    return @ptrCast(impl.data);
}

pub fn windowsGetStringLen(hstr: ?*anyopaque) u32 {
    var l: u32 = 0;
    _ = windowsGetStringRawBuffer(hstr, &l);
    return l;
}

pub fn windowsIsStringEmpty(hstr: ?*anyopaque) i32 {
    return if (windowsGetStringLen(hstr) == 0) 1 else 0;
}

pub fn windowsDuplicateString(hstr: ?*anyopaque, out_str: ?*?*anyopaque) i32 {
    const out = out_str orelse return E_INVALIDARG;
    out.* = null;
    const p = hstr orelse return S_OK;
    const ref_hdr: *const HSTRING_HEADER = @ptrCast(@alignCast(p));
    if (ref_hdr.flags == HSTRING_FLAG_REFERENCE and ref_hdr.padding1 == HSTRING_MAGIC) {
        return windowsCreateString(ref_hdr.data, ref_hdr.length, out);
    }
    const impl: *HStringImpl = @ptrCast(@alignCast(p));
    if (impl.magic != HSTRING_MAGIC) return E_INVALIDARG;
    g_com_lock.lock();
    impl.ref_count += 1;
    g_com_lock.unlock();
    out.* = impl;
    return S_OK;
}

pub fn windowsCompareStringOrdinal(s1: ?*anyopaque, s2: ?*anyopaque, result: ?*i32) i32 {
    const out = result orelse return E_INVALIDARG;
    var l1: u32 = 0;
    var l2: u32 = 0;
    const p1 = windowsGetStringRawBuffer(s1, &l1);
    const p2 = windowsGetStringRawBuffer(s2, &l2);
    const min_l = @min(l1, l2);
    for (0..min_l) |i| {
        if (p1[i] != p2[i]) {
            out.* = if (p1[i] < p2[i]) -1 else 1;
            return S_OK;
        }
    }
    if (l1 < l2) {
        out.* = -1;
    } else if (l1 > l2) {
        out.* = 1;
    } else {
        out.* = 0;
    }
    return S_OK;
}

pub fn windowsConcatString(s1: ?*anyopaque, s2: ?*anyopaque, out_str: ?*?*anyopaque) i32 {
    const out = out_str orelse return E_INVALIDARG;
    out.* = null;
    var l1: u32 = 0;
    var l2: u32 = 0;
    const p1 = windowsGetStringRawBuffer(s1, &l1);
    const p2 = windowsGetStringRawBuffer(s2, &l2);
    const total_len = l1 + l2;
    if (total_len == 0) return S_OK;
    const total_bytes = @sizeOf(HStringImpl) + (@as(usize, total_len) + 1) * @sizeOf(u16);
    const mem = heapAlloc(total_bytes) orelse return E_OUTOFMEMORY;
    const hdr: *HStringImpl = @ptrCast(@alignCast(mem));
    const buf: [*]u16 = @ptrCast(@alignCast(mem + @sizeOf(HStringImpl)));
    if (l1 > 0) @memcpy(buf[0..l1], p1[0..l1]);
    if (l2 > 0) @memcpy(buf[l1..total_len], p2[0..l2]);
    buf[total_len] = 0;
    hdr.* = .{ .magic = HSTRING_MAGIC, .flags = 0, .length = total_len, .ref_count = 1, .data = buf };
    out.* = hdr;
    return S_OK;
}

// ============================================================================
// 6. OLE Storage, In-Memory IStream, ILockBytes, Monikers, ROT & Clipboard
// ============================================================================

pub const FILETIME = extern struct {
    dwLowDateTime: u32 = 0,
    dwHighDateTime: u32 = 0,
};

pub const STATSTG = extern struct {
    pwcsName: ?[*:0]u16 = null,
    type: u32 = 0,
    cbSize: u64 = 0,
    mtime: FILETIME = .{},
    ctime: FILETIME = .{},
    atime: FILETIME = .{},
    grfMode: u32 = 0,
    grfLocksSupported: u32 = 0,
    clsid: Guid = GUID_NULL,
    grfStateBits: u32 = 0,
    reserved: u32 = 0,
};

pub const STGTY_STORAGE: u32 = 1;
pub const STGTY_STREAM: u32 = 2;
pub const STGTY_LOCKBYTES: u32 = 3;

pub const STREAM_SEEK_SET: u32 = 0;
pub const STREAM_SEEK_CUR: u32 = 1;
pub const STREAM_SEEK_END: u32 = 2;

pub const IStreamVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Read: *const fn (*anyopaque, ?*anyopaque, u32, ?*u32) callconv(win_cc) i32,
    Write: *const fn (*anyopaque, ?*const anyopaque, u32, ?*u32) callconv(win_cc) i32,
    Seek: *const fn (*anyopaque, i64, u32, ?*u64) callconv(win_cc) i32,
    SetSize: *const fn (*anyopaque, u64) callconv(win_cc) i32,
    CopyTo: *const fn (*anyopaque, ?*anyopaque, u64, ?*u64, ?*u64) callconv(win_cc) i32,
    Commit: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Revert: *const fn (*anyopaque) callconv(win_cc) i32,
    LockRegion: *const fn (*anyopaque, u64, u64, u32) callconv(win_cc) i32,
    UnlockRegion: *const fn (*anyopaque, u64, u64, u32) callconv(win_cc) i32,
    Stat: *const fn (*anyopaque, ?*STATSTG, u32) callconv(win_cc) i32,
    Clone: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

const MemStream = extern struct {
    lpVtbl: *const IStreamVtbl,
    ref_count: u32,
    delete_on_release: u32,
    hglobal: usize,
    buf: ?[*]u8,
    len: usize,
    cap: usize,
    pos: usize,
    clsid: Guid,
};

fn streamEnsureCap(st: *MemStream, needed: usize) bool {
    if (needed <= st.cap) return true;
    const new_cap = @max(needed, @max(@as(usize, 256), st.cap * 2));
    const new_mem = heapRealloc(if (st.buf) |b| @ptrCast(b) else null, new_cap) orelse return false;
    st.buf = new_mem;
    st.cap = new_cap;
    if (st.hglobal == 0 or st.hglobal == @intFromPtr(st.buf)) {
        st.hglobal = @intFromPtr(new_mem);
    }
    return true;
}

fn streamQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_ISequentialStream) or id.eql(IID_IStream)) {
        _ = streamAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn streamAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const st: *MemStream = @ptrCast(@alignCast(self));
    st.ref_count += 1;
    return st.ref_count;
}

fn streamRelease(self: *anyopaque) callconv(win_cc) u32 {
    const st: *MemStream = @ptrCast(@alignCast(self));
    if (st.ref_count > 1) {
        st.ref_count -= 1;
        return st.ref_count;
    }
    if (st.delete_on_release != 0) {
        if (st.buf) |b| heapFree(@ptrCast(b));
    }
    heapFree(self);
    return 0;
}

fn streamRead(self: *anyopaque, pv: ?*anyopaque, cb: u32, pcb_read: ?*u32) callconv(win_cc) i32 {
    const dst_ptr = pv orelse return STG_E_INVALIDPOINTER;
    const st: *MemStream = @ptrCast(@alignCast(self));
    if (st.pos >= st.len or cb == 0) {
        if (pcb_read) |pr| pr.* = 0;
        return if (cb == 0) S_OK else S_FALSE;
    }
    const avail = st.len - st.pos;
    const n = @min(@as(usize, cb), avail);
    if (st.buf) |src| {
        const dst: [*]u8 = @ptrCast(dst_ptr);
        @memcpy(dst[0..n], src[st.pos .. st.pos + n]);
    }
    st.pos += n;
    if (pcb_read) |pr| pr.* = @intCast(n);
    return if (n < cb) S_FALSE else S_OK;
}

fn streamWrite(self: *anyopaque, pv: ?*const anyopaque, cb: u32, pcb_written: ?*u32) callconv(win_cc) i32 {
    const src_ptr = pv orelse return STG_E_INVALIDPOINTER;
    const st: *MemStream = @ptrCast(@alignCast(self));
    if (cb == 0) {
        if (pcb_written) |pw| pw.* = 0;
        return S_OK;
    }
    const end_pos = st.pos + @as(usize, cb);
    if (!streamEnsureCap(st, end_pos)) return E_OUTOFMEMORY;
    if (st.buf) |dst| {
        const src: [*]const u8 = @ptrCast(src_ptr);
        @memcpy(dst[st.pos..end_pos], src[0..cb]);
    }
    st.pos = end_pos;
    if (end_pos > st.len) st.len = end_pos;
    if (pcb_written) |pw| pw.* = cb;
    return S_OK;
}

fn streamSeek(self: *anyopaque, move: i64, origin: u32, new_pos: ?*u64) callconv(win_cc) i32 {
    const st: *MemStream = @ptrCast(@alignCast(self));
    const base: i64 = switch (origin) {
        STREAM_SEEK_SET => 0,
        STREAM_SEEK_CUR => @intCast(st.pos),
        STREAM_SEEK_END => @intCast(st.len),
        else => return STG_E_INVALIDFUNCTION,
    };
    const target = base + move;
    if (target < 0) return STG_E_SEEKERROR;
    st.pos = @intCast(target);
    if (new_pos) |np| np.* = @intCast(target);
    return S_OK;
}

fn streamSetSize(self: *anyopaque, lib_new_size: u64) callconv(win_cc) i32 {
    const st: *MemStream = @ptrCast(@alignCast(self));
    const sz: usize = @intCast(lib_new_size);
    if (sz > st.cap) {
        if (!streamEnsureCap(st, sz)) return E_OUTOFMEMORY;
    }
    if (sz > st.len) {
        if (st.buf) |b| @memset(b[st.len..sz], 0);
    }
    st.len = sz;
    return S_OK;
}

fn streamCopyTo(self: *anyopaque, pstm: ?*anyopaque, cb: u64, pcb_read: ?*u64, pcb_written: ?*u64) callconv(win_cc) i32 {
    const dst_stm = pstm orelse return STG_E_INVALIDPOINTER;
    const dst_obj: *const ComObject = @ptrCast(@alignCast(dst_stm));
    const dst_vtbl: *const IStreamVtbl = @ptrCast(@alignCast(dst_obj.lpVtbl));

    var tmp: [256]u8 = undefined;
    var total_r: u64 = 0;
    var total_w: u64 = 0;
    var rem = cb;
    while (rem > 0) {
        const chunk: u32 = @intCast(@min(rem, @as(u64, tmp.len)));
        var got: u32 = 0;
        const rhr = streamRead(self, &tmp[0], chunk, &got);
        if (got == 0) break;
        total_r += got;
        var put: u32 = 0;
        const whr = dst_vtbl.Write(dst_stm, &tmp[0], got, &put);
        total_w += put;
        if (whr != S_OK) {
            if (pcb_read) |pr| pr.* = total_r;
            if (pcb_written) |pw| pw.* = total_w;
            return whr;
        }
        rem -= got;
        if (rhr == S_FALSE) break;
    }
    if (pcb_read) |pr| pr.* = total_r;
    if (pcb_written) |pw| pw.* = total_w;
    return S_OK;
}

fn streamCommit(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn streamRevert(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn streamLockRegion(_: *anyopaque, _: u64, _: u64, _: u32) callconv(win_cc) i32 {
    return STG_E_INVALIDFUNCTION;
}
fn streamUnlockRegion(_: *anyopaque, _: u64, _: u64, _: u32) callconv(win_cc) i32 {
    return STG_E_INVALIDFUNCTION;
}

fn streamStat(self: *anyopaque, pstatstg: ?*STATSTG, _: u32) callconv(win_cc) i32 {
    const stat = pstatstg orelse return STG_E_INVALIDPOINTER;
    const st: *MemStream = @ptrCast(@alignCast(self));
    stat.* = .{
        .pwcsName = null,
        .type = STGTY_STREAM,
        .cbSize = st.len,
        .clsid = st.clsid,
    };
    return S_OK;
}

fn streamClone(self: *anyopaque, ppstm: *?*anyopaque) callconv(win_cc) i32 {
    ppstm.* = null;
    const st: *MemStream = @ptrCast(@alignCast(self));
    var out: ?*anyopaque = null;
    const hr = createStreamOnHGlobal(0, 1, &out);
    if (hr != S_OK) return hr;
    const cloned: *MemStream = @ptrCast(@alignCast(out.?));
    if (st.len > 0 and st.buf != null) {
        if (!streamEnsureCap(cloned, st.len)) {
            _ = streamRelease(out.?);
            return E_OUTOFMEMORY;
        }
        @memcpy(cloned.buf.?[0..st.len], st.buf.?[0..st.len]);
        cloned.len = st.len;
    }
    cloned.pos = st.pos;
    cloned.clsid = st.clsid;
    ppstm.* = out;
    return S_OK;
}

const g_stream_vtbl = IStreamVtbl{
    .QueryInterface = streamQI,
    .AddRef = streamAddRef,
    .Release = streamRelease,
    .Read = streamRead,
    .Write = streamWrite,
    .Seek = streamSeek,
    .SetSize = streamSetSize,
    .CopyTo = streamCopyTo,
    .Commit = streamCommit,
    .Revert = streamRevert,
    .LockRegion = streamLockRegion,
    .UnlockRegion = streamUnlockRegion,
    .Stat = streamStat,
    .Clone = streamClone,
};

pub fn createStreamOnHGlobal(hglobal: usize, delete_on_release: i32, ppstm: ?*?*anyopaque) i32 {
    const out = ppstm orelse return E_INVALIDARG;
    out.* = null;
    const mem = heapAlloc(@sizeOf(MemStream)) orelse return E_OUTOFMEMORY;
    const st: *MemStream = @ptrCast(@alignCast(mem));
    st.* = .{
        .lpVtbl = &g_stream_vtbl,
        .ref_count = 1,
        .delete_on_release = if (delete_on_release != 0) 1 else 0,
        .hglobal = hglobal,
        .buf = null,
        .len = 0,
        .cap = 0,
        .pos = 0,
        .clsid = GUID_NULL,
    };
    if (hglobal == 0) {
        _ = streamEnsureCap(st, 256);
    } else if (heapDidAlloc(@ptrFromInt(hglobal)) == 1) {
        const sz = heapSize(@ptrFromInt(hglobal));
        st.buf = @ptrFromInt(hglobal);
        st.len = sz;
        st.cap = sz;
    }
    out.* = st;
    return S_OK;
}

pub fn getHGlobalFromStream(pstm: ?*anyopaque, phglobal: ?*usize) i32 {
    const out = phglobal orelse return E_INVALIDARG;
    const p = pstm orelse return E_INVALIDARG;
    const obj: *const ComObject = @ptrCast(@alignCast(p));
    if (obj.lpVtbl != @as(*const anyopaque, @ptrCast(&g_stream_vtbl))) return E_INVALIDARG;
    const st: *const MemStream = @ptrCast(@alignCast(p));
    out.* = if (st.hglobal != 0) st.hglobal else if (st.buf) |b| @intFromPtr(b) else 0;
    return S_OK;
}

// ILockBytes (shares backing semantics with MemStream)
pub const ILockBytesVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    ReadAt: *const fn (*anyopaque, u64, ?*anyopaque, u32, ?*u32) callconv(win_cc) i32,
    WriteAt: *const fn (*anyopaque, u64, ?*const anyopaque, u32, ?*u32) callconv(win_cc) i32,
    Flush: *const fn (*anyopaque) callconv(win_cc) i32,
    SetSize: *const fn (*anyopaque, u64) callconv(win_cc) i32,
    LockRegion: *const fn (*anyopaque, u64, u64, u32) callconv(win_cc) i32,
    UnlockRegion: *const fn (*anyopaque, u64, u64, u32) callconv(win_cc) i32,
    Stat: *const fn (*anyopaque, ?*STATSTG, u32) callconv(win_cc) i32,
};

const MemLockBytes = extern struct {
    lpVtbl: *const ILockBytesVtbl,
    ref_count: u32,
    delete_on_release: u32,
    hglobal: usize,
    buf: ?[*]u8,
    len: usize,
    cap: usize,
};

fn lbQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_ILockBytes)) {
        _ = lbAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn lbAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const lb: *MemLockBytes = @ptrCast(@alignCast(self));
    lb.ref_count += 1;
    return lb.ref_count;
}
fn lbRelease(self: *anyopaque) callconv(win_cc) u32 {
    const lb: *MemLockBytes = @ptrCast(@alignCast(self));
    if (lb.ref_count > 1) {
        lb.ref_count -= 1;
        return lb.ref_count;
    }
    if (lb.delete_on_release != 0) {
        if (lb.buf) |b| heapFree(@ptrCast(b));
    }
    heapFree(self);
    return 0;
}
fn lbReadAt(self: *anyopaque, offset: u64, pv: ?*anyopaque, cb: u32, pcb_read: ?*u32) callconv(win_cc) i32 {
    const dst = pv orelse return STG_E_INVALIDPOINTER;
    const lb: *MemLockBytes = @ptrCast(@alignCast(self));
    const off: usize = @intCast(offset);
    if (off >= lb.len or cb == 0) {
        if (pcb_read) |p| p.* = 0;
        return S_OK;
    }
    const n = @min(@as(usize, cb), lb.len - off);
    if (lb.buf) |b| {
        const out: [*]u8 = @ptrCast(dst);
        @memcpy(out[0..n], b[off .. off + n]);
    }
    if (pcb_read) |p| p.* = @intCast(n);
    return S_OK;
}
fn lbWriteAt(self: *anyopaque, offset: u64, pv: ?*const anyopaque, cb: u32, pcb_written: ?*u32) callconv(win_cc) i32 {
    const src = pv orelse return STG_E_INVALIDPOINTER;
    const lb: *MemLockBytes = @ptrCast(@alignCast(self));
    const off: usize = @intCast(offset);
    const end_pos = off + @as(usize, cb);
    if (end_pos > lb.cap) {
        const new_cap = @max(end_pos, @max(@as(usize, 256), lb.cap * 2));
        const mem = heapRealloc(if (lb.buf) |b| @ptrCast(b) else null, new_cap) orelse return E_OUTOFMEMORY;
        lb.buf = mem;
        lb.cap = new_cap;
        lb.hglobal = @intFromPtr(mem);
    }
    if (lb.buf) |b| {
        const in_p: [*]const u8 = @ptrCast(src);
        @memcpy(b[off..end_pos], in_p[0..cb]);
    }
    if (end_pos > lb.len) lb.len = end_pos;
    if (pcb_written) |p| p.* = cb;
    return S_OK;
}
fn lbFlush(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn lbSetSize(self: *anyopaque, sz64: u64) callconv(win_cc) i32 {
    const lb: *MemLockBytes = @ptrCast(@alignCast(self));
    const sz: usize = @intCast(sz64);
    if (sz > lb.cap) {
        const mem = heapRealloc(if (lb.buf) |b| @ptrCast(b) else null, sz) orelse return E_OUTOFMEMORY;
        lb.buf = mem;
        lb.cap = sz;
        lb.hglobal = @intFromPtr(mem);
    }
    lb.len = sz;
    return S_OK;
}
fn lbLock(_: *anyopaque, _: u64, _: u64, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn lbUnlock(_: *anyopaque, _: u64, _: u64, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn lbStat(self: *anyopaque, pstat: ?*STATSTG, _: u32) callconv(win_cc) i32 {
    const s = pstat orelse return STG_E_INVALIDPOINTER;
    const lb: *MemLockBytes = @ptrCast(@alignCast(self));
    s.* = .{ .type = STGTY_LOCKBYTES, .cbSize = lb.len };
    return S_OK;
}

const g_lb_vtbl = ILockBytesVtbl{
    .QueryInterface = lbQI,
    .AddRef = lbAddRef,
    .Release = lbRelease,
    .ReadAt = lbReadAt,
    .WriteAt = lbWriteAt,
    .Flush = lbFlush,
    .SetSize = lbSetSize,
    .LockRegion = lbLock,
    .UnlockRegion = lbUnlock,
    .Stat = lbStat,
};

pub fn createILockBytesOnHGlobal(hglobal: usize, delete_on_release: i32, pplkbyt: ?*?*anyopaque) i32 {
    const out = pplkbyt orelse return E_INVALIDARG;
    out.* = null;
    const mem = heapAlloc(@sizeOf(MemLockBytes)) orelse return E_OUTOFMEMORY;
    const lb: *MemLockBytes = @ptrCast(@alignCast(mem));
    lb.* = .{
        .lpVtbl = &g_lb_vtbl,
        .ref_count = 1,
        .delete_on_release = if (delete_on_release != 0) 1 else 0,
        .hglobal = hglobal,
        .buf = null,
        .len = 0,
        .cap = 0,
    };
    if (hglobal == 0) {
        if (heapAlloc(256)) |b| {
            lb.buf = b;
            lb.cap = 256;
            lb.hglobal = @intFromPtr(b);
        }
    }
    out.* = lb;
    return S_OK;
}

pub fn getHGlobalFromILockBytes(plkbyt: ?*anyopaque, phglobal: ?*usize) i32 {
    const out = phglobal orelse return E_INVALIDARG;
    const p = plkbyt orelse return E_INVALIDARG;
    const obj: *const ComObject = @ptrCast(@alignCast(p));
    if (obj.lpVtbl != @as(*const anyopaque, @ptrCast(&g_lb_vtbl))) return E_INVALIDARG;
    const lb: *const MemLockBytes = @ptrCast(@alignCast(p));
    out.* = lb.hglobal;
    return S_OK;
}

// In-Memory Compound IStorage
pub const IStorageVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateStream: *const fn (*anyopaque, ?[*:0]const u16, u32, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    OpenStream: *const fn (*anyopaque, ?[*:0]const u16, ?*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    CreateStorage: *const fn (*anyopaque, ?[*:0]const u16, u32, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    OpenStorage: *const fn (*anyopaque, ?[*:0]const u16, ?*anyopaque, u32, ?*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    CopyTo: *const fn (*anyopaque, u32, ?*const Guid, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    MoveElementTo: *const fn (*anyopaque, ?[*:0]const u16, ?*anyopaque, ?[*:0]const u16, u32) callconv(win_cc) i32,
    Commit: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Revert: *const fn (*anyopaque) callconv(win_cc) i32,
    EnumElements: *const fn (*anyopaque, u32, ?*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    DestroyElement: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    RenameElement: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    SetElementTimes: *const fn (*anyopaque, ?[*:0]const u16, ?*const FILETIME, ?*const FILETIME, ?*const FILETIME) callconv(win_cc) i32,
    SetClass: *const fn (*anyopaque, ?*const Guid) callconv(win_cc) i32,
    SetStateBits: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
    Stat: *const fn (*anyopaque, ?*STATSTG, u32) callconv(win_cc) i32,
};

const MAX_STG_CHILDREN: usize = 16;
const StgChild = extern struct {
    used: u32 = 0,
    is_storage: u32 = 0,
    name: [32]u16 = @splat(0),
    obj: ?*anyopaque = null,
};

const MemStorage = extern struct {
    lpVtbl: *const IStorageVtbl,
    ref_count: u32,
    clsid: Guid,
    state_bits: u32,
    name: [64]u16,
    children: [MAX_STG_CHILDREN]StgChild,
};

fn stgQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IStorage)) {
        _ = stgAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn stgAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const s: *MemStorage = @ptrCast(@alignCast(self));
    s.ref_count += 1;
    return s.ref_count;
}
fn stgRelease(self: *anyopaque) callconv(win_cc) u32 {
    const s: *MemStorage = @ptrCast(@alignCast(self));
    if (s.ref_count > 1) {
        s.ref_count -= 1;
        return s.ref_count;
    }
    for (&s.children) |*c| {
        if (c.used != 0) {
            if (c.obj) |o| _ = unkRelease(o);
        }
    }
    heapFree(self);
    return 0;
}
fn copyNameW(dst: []u16, src: ?[*:0]const u16) void {
    @memset(dst, 0);
    const p = src orelse return;
    const n = @min(lenW(p), dst.len - 1);
    @memcpy(dst[0..n], p[0..n]);
}
fn eqlNameW(a: []const u16, b_ptr: ?[*:0]const u16) bool {
    const b = b_ptr orelse return false;
    const blen = lenW(b);
    var alen: usize = 0;
    while (alen < a.len and a[alen] != 0) : (alen += 1) {}
    if (alen != blen) return false;
    for (0..alen) |i| {
        const ca = if (a[i] >= 'A' and a[i] <= 'Z') a[i] + 32 else a[i];
        const cb = if (b[i] >= 'A' and b[i] <= 'Z') b[i] + 32 else b[i];
        if (ca != cb) return false;
    }
    return true;
}
fn stgCreateStream(self: *anyopaque, name: ?[*:0]const u16, _: u32, _: u32, _: u32, ppstm: *?*anyopaque) callconv(win_cc) i32 {
    ppstm.* = null;
    if (name == null) return STG_E_INVALIDPARAMETER;
    const s: *MemStorage = @ptrCast(@alignCast(self));
    var stm: ?*anyopaque = null;
    const hr = createStreamOnHGlobal(0, 1, &stm);
    if (hr != S_OK) return hr;
    for (&s.children) |*c| {
        if (c.used == 0) {
            c.used = 1;
            c.is_storage = 0;
            copyNameW(&c.name, name);
            c.obj = stm;
            _ = unkAddRef(stm);
            ppstm.* = stm;
            return S_OK;
        }
    }
    _ = unkRelease(stm);
    return E_OUTOFMEMORY;
}
fn stgOpenStream(self: *anyopaque, name: ?[*:0]const u16, _: ?*anyopaque, _: u32, _: u32, ppstm: *?*anyopaque) callconv(win_cc) i32 {
    ppstm.* = null;
    const s: *MemStorage = @ptrCast(@alignCast(self));
    for (&s.children) |*c| {
        if (c.used != 0 and c.is_storage == 0 and eqlNameW(&c.name, name)) {
            if (c.obj) |o| {
                _ = unkAddRef(o);
                ppstm.* = o;
                return S_OK;
            }
        }
    }
    return STG_E_FILENOTFOUND;
}
fn stgCreateSubStorage(self: *anyopaque, name: ?[*:0]const u16, _: u32, _: u32, _: u32, ppstg: *?*anyopaque) callconv(win_cc) i32 {
    ppstg.* = null;
    const s: *MemStorage = @ptrCast(@alignCast(self));
    var sub: ?*anyopaque = null;
    const hr = stgCreateDocfile(name, 0, 0, &sub);
    if (hr != S_OK) return hr;
    for (&s.children) |*c| {
        if (c.used == 0) {
            c.used = 1;
            c.is_storage = 1;
            copyNameW(&c.name, name);
            c.obj = sub;
            _ = unkAddRef(sub);
            ppstg.* = sub;
            return S_OK;
        }
    }
    _ = unkRelease(sub);
    return E_OUTOFMEMORY;
}
fn stgOpenSubStorage(self: *anyopaque, name: ?[*:0]const u16, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, ppstg: *?*anyopaque) callconv(win_cc) i32 {
    ppstg.* = null;
    const s: *MemStorage = @ptrCast(@alignCast(self));
    for (&s.children) |*c| {
        if (c.used != 0 and c.is_storage != 0 and eqlNameW(&c.name, name)) {
            if (c.obj) |o| {
                _ = unkAddRef(o);
                ppstg.* = o;
                return S_OK;
            }
        }
    }
    return STG_E_FILENOTFOUND;
}
fn stgCopyTo(_: *anyopaque, _: u32, _: ?*const Guid, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn stgMoveElementTo(_: *anyopaque, _: ?[*:0]const u16, _: ?*anyopaque, _: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn stgCommit(_: *anyopaque, _: u32) callconv(win_cc) i32 {
    return S_OK;
}
fn stgRevert(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}
fn stgEnumElements(_: *anyopaque, _: u32, _: ?*anyopaque, _: u32, ppenum: *?*anyopaque) callconv(win_cc) i32 {
    ppenum.* = null;
    return E_NOTIMPL;
}
fn stgDestroyElement(self: *anyopaque, name: ?[*:0]const u16) callconv(win_cc) i32 {
    const s: *MemStorage = @ptrCast(@alignCast(self));
    for (&s.children) |*c| {
        if (c.used != 0 and eqlNameW(&c.name, name)) {
            if (c.obj) |o| _ = unkRelease(o);
            c.* = .{};
            return S_OK;
        }
    }
    return STG_E_FILENOTFOUND;
}
fn stgRenameElement(self: *anyopaque, old_name: ?[*:0]const u16, new_name: ?[*:0]const u16) callconv(win_cc) i32 {
    const s: *MemStorage = @ptrCast(@alignCast(self));
    for (&s.children) |*c| {
        if (c.used != 0 and eqlNameW(&c.name, old_name)) {
            copyNameW(&c.name, new_name);
            return S_OK;
        }
    }
    return STG_E_FILENOTFOUND;
}
fn stgSetElementTimes(_: *anyopaque, _: ?[*:0]const u16, _: ?*const FILETIME, _: ?*const FILETIME, _: ?*const FILETIME) callconv(win_cc) i32 {
    return S_OK;
}
fn stgSetClass(self: *anyopaque, clsid: ?*const Guid) callconv(win_cc) i32 {
    const s: *MemStorage = @ptrCast(@alignCast(self));
    if (clsid) |g| s.clsid = g.*;
    return S_OK;
}
fn stgSetStateBits(self: *anyopaque, bits: u32, mask: u32) callconv(win_cc) i32 {
    const s: *MemStorage = @ptrCast(@alignCast(self));
    s.state_bits = (s.state_bits & ~mask) | (bits & mask);
    return S_OK;
}
fn stgStat(self: *anyopaque, pstat: ?*STATSTG, _: u32) callconv(win_cc) i32 {
    const stat = pstat orelse return STG_E_INVALIDPOINTER;
    const s: *MemStorage = @ptrCast(@alignCast(self));
    stat.* = .{
        .type = STGTY_STORAGE,
        .clsid = s.clsid,
        .grfStateBits = s.state_bits,
    };
    return S_OK;
}

const g_stg_vtbl = IStorageVtbl{
    .QueryInterface = stgQI,
    .AddRef = stgAddRef,
    .Release = stgRelease,
    .CreateStream = stgCreateStream,
    .OpenStream = stgOpenStream,
    .CreateStorage = stgCreateSubStorage,
    .OpenStorage = stgOpenSubStorage,
    .CopyTo = stgCopyTo,
    .MoveElementTo = stgMoveElementTo,
    .Commit = stgCommit,
    .Revert = stgRevert,
    .EnumElements = stgEnumElements,
    .DestroyElement = stgDestroyElement,
    .RenameElement = stgRenameElement,
    .SetElementTimes = stgSetElementTimes,
    .SetClass = stgSetClass,
    .SetStateBits = stgSetStateBits,
    .Stat = stgStat,
};

const MAX_DOCFILES: usize = 16;
const DocfileSlot = struct {
    in_use: bool = false,
    name: [64]u16 = @splat(0),
    stg: ?*anyopaque = null,
};
var g_stg_lock: SpinLock = .{};
var g_docfiles: [MAX_DOCFILES]DocfileSlot = @splat(.{});

pub fn stgCreateDocfile(pwcs_name: ?[*:0]const u16, _: u32, _: u32, ppstg_open: ?*?*anyopaque) i32 {
    const out = ppstg_open orelse return STG_E_INVALIDPOINTER;
    out.* = null;
    const mem = heapAlloc(@sizeOf(MemStorage)) orelse return E_OUTOFMEMORY;
    const s: *MemStorage = @ptrCast(@alignCast(mem));
    s.* = .{
        .lpVtbl = &g_stg_vtbl,
        .ref_count = 1,
        .clsid = GUID_NULL,
        .state_bits = 0,
        .name = @splat(0),
        .children = @splat(.{}),
    };
    copyNameW(&s.name, pwcs_name);

    if (pwcs_name != null and lenW(pwcs_name) > 0) {
        g_stg_lock.lock();
        for (&g_docfiles) |*slot| {
            if (!slot.in_use or eqlNameW(&slot.name, pwcs_name)) {
                if (slot.in_use) {
                    if (slot.stg) |old| _ = unkRelease(old);
                }
                slot.in_use = true;
                copyNameW(&slot.name, pwcs_name);
                slot.stg = s;
                _ = unkAddRef(s);
                break;
            }
        }
        g_stg_lock.unlock();
    }

    out.* = s;
    return S_OK;
}

pub fn stgOpenStorage(pwcs_name: ?[*:0]const u16, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, ppstg_open: ?*?*anyopaque) i32 {
    const out = ppstg_open orelse return STG_E_INVALIDPOINTER;
    out.* = null;
    const name = pwcs_name orelse return STG_E_INVALIDPARAMETER;
    g_stg_lock.lock();
    var found: ?*anyopaque = null;
    for (&g_docfiles) |*slot| {
        if (slot.in_use and eqlNameW(&slot.name, name)) {
            found = slot.stg;
            break;
        }
    }
    g_stg_lock.unlock();
    if (found) |f| {
        _ = unkAddRef(f);
        out.* = f;
        return S_OK;
    }
    return STG_E_FILENOTFOUND;
}

pub fn stgIsStorageFile(pwcs_name: ?[*:0]const u16) i32 {
    const name = pwcs_name orelse return STG_E_INVALIDPARAMETER;
    g_stg_lock.lock();
    defer g_stg_lock.unlock();
    for (&g_docfiles) |*slot| {
        if (slot.in_use and eqlNameW(&slot.name, name)) return S_OK;
    }
    return S_FALSE;
}

pub fn readClassStg(pstg: ?*anyopaque, pclsid: ?*Guid) i32 {
    const out = pclsid orelse return E_INVALIDARG;
    out.* = GUID_NULL;
    const p = pstg orelse return E_INVALIDARG;
    const obj: *const ComObject = @ptrCast(@alignCast(p));
    const vtbl: *const IStorageVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    var stat: STATSTG = .{};
    const hr = vtbl.Stat(p, &stat, 1);
    if (hr == S_OK) out.* = stat.clsid;
    return hr;
}

pub fn writeClassStg(pstg: ?*anyopaque, rclsid: ?*const Guid) i32 {
    const p = pstg orelse return E_INVALIDARG;
    const g = rclsid orelse return E_INVALIDARG;
    const obj: *const ComObject = @ptrCast(@alignCast(p));
    const vtbl: *const IStorageVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    return vtbl.SetClass(p, g);
}

pub fn readClassStm(pstm: ?*anyopaque, pclsid: ?*Guid) i32 {
    const out = pclsid orelse return E_INVALIDARG;
    const p = pstm orelse return E_INVALIDARG;
    const obj: *const ComObject = @ptrCast(@alignCast(p));
    const vtbl: *const IStreamVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    var got: u32 = 0;
    const hr = vtbl.Read(p, out, @sizeOf(Guid), &got);
    if (hr != S_OK or got != @sizeOf(Guid)) return STG_E_SEEKERROR;
    return S_OK;
}

pub fn writeClassStm(pstm: ?*anyopaque, rclsid: ?*const Guid) i32 {
    const p = pstm orelse return E_INVALIDARG;
    const g = rclsid orelse return E_INVALIDARG;
    const obj: *const ComObject = @ptrCast(@alignCast(p));
    const vtbl: *const IStreamVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    var put: u32 = 0;
    return vtbl.Write(p, g, @sizeOf(Guid), &put);
}

// Monikers, BindCtx & Running Object Table (ROT)
const BindCtxImpl = extern struct {
    lpVtbl: *const IUnknownVtbl,
    ref_count: u32,
};

fn simpleRefQI(iid_extra: Guid) *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32 {
    return struct {
        fn qi(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
            const id = riid orelse {
                ppv.* = null;
                return E_POINTER;
            };
            if (id.eql(IID_IUnknown) or id.eql(iid_extra)) {
                _ = simpleRefAddRef(self);
                ppv.* = self;
                return S_OK;
            }
            ppv.* = null;
            return E_NOINTERFACE;
        }
    }.qi;
}

fn simpleRefAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const bc: *BindCtxImpl = @ptrCast(@alignCast(self));
    bc.ref_count += 1;
    return bc.ref_count;
}

fn simpleRefRelease(self: *anyopaque) callconv(win_cc) u32 {
    const bc: *BindCtxImpl = @ptrCast(@alignCast(self));
    if (bc.ref_count > 1) {
        bc.ref_count -= 1;
        return bc.ref_count;
    }
    heapFree(self);
    return 0;
}

const g_bindctx_vtbl = IUnknownVtbl{
    .QueryInterface = simpleRefQI(IID_IBindCtx),
    .AddRef = simpleRefAddRef,
    .Release = simpleRefRelease,
};

const MonikerImpl = extern struct {
    lpVtbl: *const IUnknownVtbl,
    ref_count: u32,
    kind: u32, // 1=file, 2=item, 3=composite
    name: [128]u16,
};

const g_moniker_vtbl = IUnknownVtbl{
    .QueryInterface = simpleRefQI(IID_IMoniker),
    .AddRef = simpleRefAddRef,
    .Release = simpleRefRelease,
};

pub fn createBindCtx(reserved: u32, ppbc: ?*?*anyopaque) i32 {
    if (reserved != 0) return E_INVALIDARG;
    const out = ppbc orelse return E_POINTER;
    out.* = null;
    const mem = heapAlloc(@sizeOf(BindCtxImpl)) orelse return E_OUTOFMEMORY;
    const bc: *BindCtxImpl = @ptrCast(@alignCast(mem));
    bc.* = .{ .lpVtbl = &g_bindctx_vtbl, .ref_count = 1 };
    out.* = bc;
    return S_OK;
}

pub fn createFileMoniker(path: ?[*:0]const u16, ppmk: ?*?*anyopaque) i32 {
    const out = ppmk orelse return E_POINTER;
    out.* = null;
    const p = path orelse return MK_E_SYNTAX;
    if (lenW(p) == 0) return MK_E_SYNTAX;
    const mem = heapAlloc(@sizeOf(MonikerImpl)) orelse return E_OUTOFMEMORY;
    const mk: *MonikerImpl = @ptrCast(@alignCast(mem));
    mk.* = .{ .lpVtbl = &g_moniker_vtbl, .ref_count = 1, .kind = 1, .name = @splat(0) };
    copyNameW(&mk.name, p);
    out.* = mk;
    return S_OK;
}

pub fn createItemMoniker(delim: ?[*:0]const u16, item: ?[*:0]const u16, ppmk: ?*?*anyopaque) i32 {
    _ = delim;
    const out = ppmk orelse return E_POINTER;
    out.* = null;
    const it = item orelse return E_INVALIDARG;
    const mem = heapAlloc(@sizeOf(MonikerImpl)) orelse return E_OUTOFMEMORY;
    const mk: *MonikerImpl = @ptrCast(@alignCast(mem));
    mk.* = .{ .lpVtbl = &g_moniker_vtbl, .ref_count = 1, .kind = 2, .name = @splat(0) };
    copyNameW(&mk.name, it);
    out.* = mk;
    return S_OK;
}

pub const IRunningObjectTableVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Register: *const fn (*anyopaque, u32, ?*anyopaque, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    Revoke: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    IsRunning: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetObject: *const fn (*anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    NoteChangeTime: *const fn (*anyopaque, u32, ?*const FILETIME) callconv(win_cc) i32,
    GetTimeOfLastChange: *const fn (*anyopaque, ?*anyopaque, ?*FILETIME) callconv(win_cc) i32,
    EnumRunning: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

const MAX_ROT_ENTRIES: usize = 32;
const RotEntry = struct {
    in_use: bool = false,
    cookie: u32 = 0,
    obj: ?*anyopaque = null,
    mk: ?*anyopaque = null,
    ft: FILETIME = .{},
};

var g_rot_lock: SpinLock = .{};
var g_rot_table: [MAX_ROT_ENTRIES]RotEntry = @splat(.{});
var g_rot_seq: u32 = 0x2000;

fn rotQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IRunningObjectTable)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn rotAddRef(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}
fn rotRelease(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}
fn rotRegister(_: *anyopaque, _: u32, punk: ?*anyopaque, pmk: ?*anyopaque, pdw_reg: ?*u32) callconv(win_cc) i32 {
    const out = pdw_reg orelse return E_POINTER;
    const obj = punk orelse return E_INVALIDARG;
    const mk = pmk orelse return E_INVALIDARG;
    g_rot_lock.lock();
    defer g_rot_lock.unlock();
    for (&g_rot_table) |*e| {
        if (!e.in_use) {
            const c = g_rot_seq;
            g_rot_seq +%= 1;
            e.* = .{ .in_use = true, .cookie = c, .obj = obj, .mk = mk };
            _ = unkAddRef(obj);
            _ = unkAddRef(mk);
            out.* = c;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}
fn rotRevoke(_: *anyopaque, cookie: u32) callconv(win_cc) i32 {
    g_rot_lock.lock();
    var obj: ?*anyopaque = null;
    var mk: ?*anyopaque = null;
    var found = false;
    for (&g_rot_table) |*e| {
        if (e.in_use and e.cookie == cookie) {
            obj = e.obj;
            mk = e.mk;
            e.* = .{};
            found = true;
            break;
        }
    }
    g_rot_lock.unlock();
    if (!found) return E_INVALIDARG;
    if (obj) |o| _ = unkRelease(o);
    if (mk) |m| _ = unkRelease(m);
    return S_OK;
}
fn rotIsRunning(_: *anyopaque, pmk: ?*anyopaque) callconv(win_cc) i32 {
    const mk = pmk orelse return E_INVALIDARG;
    g_rot_lock.lock();
    defer g_rot_lock.unlock();
    for (&g_rot_table) |*e| {
        if (e.in_use and e.mk == mk) return S_OK;
    }
    return S_FALSE;
}
fn rotGetObject(_: *anyopaque, pmk: ?*anyopaque, ppunk: *?*anyopaque) callconv(win_cc) i32 {
    ppunk.* = null;
    const mk = pmk orelse return E_INVALIDARG;
    g_rot_lock.lock();
    var found: ?*anyopaque = null;
    for (&g_rot_table) |*e| {
        if (e.in_use and e.mk == mk) {
            found = e.obj;
            break;
        }
    }
    g_rot_lock.unlock();
    if (found) |o| {
        _ = unkAddRef(o);
        ppunk.* = o;
        return S_OK;
    }
    return MK_E_UNAVAILABLE;
}
fn rotNoteChangeTime(_: *anyopaque, cookie: u32, pft: ?*const FILETIME) callconv(win_cc) i32 {
    const ft = pft orelse return E_INVALIDARG;
    g_rot_lock.lock();
    defer g_rot_lock.unlock();
    for (&g_rot_table) |*e| {
        if (e.in_use and e.cookie == cookie) {
            e.ft = ft.*;
            return S_OK;
        }
    }
    return E_INVALIDARG;
}
fn rotGetTimeOfLastChange(_: *anyopaque, pmk: ?*anyopaque, pft: ?*FILETIME) callconv(win_cc) i32 {
    const ft = pft orelse return E_INVALIDARG;
    const mk = pmk orelse return E_INVALIDARG;
    g_rot_lock.lock();
    defer g_rot_lock.unlock();
    for (&g_rot_table) |*e| {
        if (e.in_use and e.mk == mk) {
            ft.* = e.ft;
            return S_OK;
        }
    }
    return MK_E_UNAVAILABLE;
}
fn rotEnumRunning(_: *anyopaque, ppenum: *?*anyopaque) callconv(win_cc) i32 {
    ppenum.* = null;
    return E_NOTIMPL;
}

const g_rot_vtbl = IRunningObjectTableVtbl{
    .QueryInterface = rotQI,
    .AddRef = rotAddRef,
    .Release = rotRelease,
    .Register = rotRegister,
    .Revoke = rotRevoke,
    .IsRunning = rotIsRunning,
    .GetObject = rotGetObject,
    .NoteChangeTime = rotNoteChangeTime,
    .GetTimeOfLastChange = rotGetTimeOfLastChange,
    .EnumRunning = rotEnumRunning,
};

var g_rot_singleton = ComObject{ .lpVtbl = &g_rot_vtbl };

pub fn getRunningObjectTable(reserved: u32, pprot: ?*?*anyopaque) i32 {
    if (reserved != 0) return E_INVALIDARG;
    const out = pprot orelse return E_POINTER;
    out.* = &g_rot_singleton;
    return S_OK;
}

// OLE Lifecycle, Clipboard, DragDrop & STGMEDIUM
pub const TYMED_NULL: u32 = 0;
pub const TYMED_HGLOBAL: u32 = 1;
pub const TYMED_FILE: u32 = 2;
pub const TYMED_ISTREAM: u32 = 4;
pub const TYMED_ISTORAGE: u32 = 8;

pub const STGMEDIUM = extern struct {
    tymed: u32 = 0,
    handle: usize = 0,
    pUnkForRelease: ?*anyopaque = null,
};

var g_ole_lock: SpinLock = .{};
var g_clip_data_obj: ?*anyopaque = null;

const MAX_DRAGDROP: usize = 32;
const DragDropSlot = struct {
    in_use: bool = false,
    hwnd: usize = 0,
    target: ?*anyopaque = null,
};
var g_dragdrop: [MAX_DRAGDROP]DragDropSlot = @splat(.{});

pub fn oleInitialize(reserved: ?*anyopaque) i32 {
    if (reserved != null) return E_INVALIDARG;
    const hr = coInitializeEx(null, COINIT_APARTMENTTHREADED);
    g_ole_lock.lock();
    g_ole_init_count += 1;
    g_ole_lock.unlock();
    return hr;
}

pub fn oleUninitialize() void {
    g_ole_lock.lock();
    if (g_ole_init_count > 0) g_ole_init_count -= 1;
    g_ole_lock.unlock();
    coUninitialize();
}

pub fn oleSetClipboard(p_data_obj: ?*anyopaque) i32 {
    g_ole_lock.lock();
    const old = g_clip_data_obj;
    if (p_data_obj) |n| _ = unkAddRef(n);
    g_clip_data_obj = p_data_obj;
    g_ole_lock.unlock();
    if (old) |o| _ = unkRelease(o);
    return S_OK;
}

pub fn oleGetClipboard(pp_data_obj: ?*?*anyopaque) i32 {
    const out = pp_data_obj orelse return E_INVALIDARG;
    g_ole_lock.lock();
    const cur = g_clip_data_obj;
    if (cur) |c| _ = unkAddRef(c);
    g_ole_lock.unlock();
    out.* = cur;
    return if (cur != null) S_OK else S_OK;
}

pub fn oleFlushClipboard() i32 {
    return oleSetClipboard(null);
}

pub fn oleIsCurrentClipboard(p_data_obj: ?*anyopaque) i32 {
    if (p_data_obj == null) return S_FALSE;
    g_ole_lock.lock();
    defer g_ole_lock.unlock();
    return if (g_clip_data_obj == p_data_obj) S_OK else S_FALSE;
}

pub fn registerDragDrop(hwnd: usize, p_drop_target: ?*anyopaque) i32 {
    if (hwnd == 0) return DRAGDROP_E_NOTREGISTERED;
    const target = p_drop_target orelse return E_INVALIDARG;
    g_ole_lock.lock();
    defer g_ole_lock.unlock();
    for (&g_dragdrop) |*slot| {
        if (slot.in_use and slot.hwnd == hwnd) return DRAGDROP_E_ALREADYREGISTERED;
    }
    for (&g_dragdrop) |*slot| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .hwnd = hwnd, .target = target };
            _ = unkAddRef(target);
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn revokeDragDrop(hwnd: usize) i32 {
    g_ole_lock.lock();
    var old: ?*anyopaque = null;
    var found = false;
    for (&g_dragdrop) |*slot| {
        if (slot.in_use and slot.hwnd == hwnd) {
            old = slot.target;
            slot.* = .{};
            found = true;
            break;
        }
    }
    g_ole_lock.unlock();
    if (!found) return DRAGDROP_E_NOTREGISTERED;
    if (old) |o| _ = unkRelease(o);
    return S_OK;
}

pub fn doDragDrop(p_data_obj: ?*anyopaque, p_drop_source: ?*anyopaque, _: u32, pdw_effect: ?*u32) i32 {
    if (p_data_obj == null or p_drop_source == null) return E_INVALIDARG;
    if (pdw_effect) |eff| eff.* = 0;
    return DRAGDROP_S_CANCEL;
}

pub fn releaseStgMedium(p_med: ?*STGMEDIUM) void {
    const m = p_med orelse return;
    if (m.pUnkForRelease) |u| {
        _ = unkRelease(u);
    } else {
        switch (m.tymed) {
            TYMED_HGLOBAL, TYMED_FILE => {
                if (m.handle != 0 and heapDidAlloc(@ptrFromInt(m.handle)) == 1) {
                    heapFree(@ptrFromInt(m.handle));
                }
            },
            TYMED_ISTREAM, TYMED_ISTORAGE => {
                if (m.handle != 0) _ = unkRelease(@ptrFromInt(m.handle));
            },
            else => {},
        }
    }
    m.* = .{};
}

// ============================================================================
// 7. OLE Automation: BSTR, VARIANT, SAFEARRAY, Date/Time, Conversions,
//    IDispatch / ITypeLib, IErrorInfo, IPicture / IFont
// ============================================================================

pub const BSTR = [*]u16;

const BSTR_MAGIC: u32 = 0x42535452; // 'BSTR'
const BstrHeader = extern struct {
    magic: u32,
    pad0: u32,
    pad1: u32,
    byte_len: u32,
};

pub fn sysAllocStringByteLen(psz: ?[*]const u8, byte_len: u32) ?BSTR {
    const total = @sizeOf(BstrHeader) + @as(usize, byte_len) + 2;
    const mem = heapAlloc(total) orelse return null;
    const hdr: *BstrHeader = @ptrCast(@alignCast(mem));
    hdr.* = .{ .magic = BSTR_MAGIC, .pad0 = 0, .pad1 = 0, .byte_len = byte_len };
    const data_bytes: [*]u8 = mem + @sizeOf(BstrHeader);
    if (psz) |src| {
        if (byte_len > 0) @memcpy(data_bytes[0..byte_len], src[0..byte_len]);
    } else {
        if (byte_len > 0) @memset(data_bytes[0..byte_len], 0);
    }
    data_bytes[byte_len] = 0;
    data_bytes[byte_len + 1] = 0;
    return @ptrCast(@alignCast(data_bytes));
}

pub fn sysAllocStringLen(str_in: ?[*]const u16, ui: u32) ?BSTR {
    const byte_len = ui * 2;
    const bstr = sysAllocStringByteLen(null, byte_len) orelse return null;
    if (str_in) |src| {
        if (ui > 0) @memcpy(bstr[0..ui], src[0..ui]);
    }
    bstr[ui] = 0;
    return bstr;
}

pub fn sysAllocString(psz: ?[*:0]const u16) ?BSTR {
    const s = psz orelse return null;
    return sysAllocStringLen(s, @intCast(lenW(s)));
}

pub fn sysStringByteLen(bstr: ?BSTR) u32 {
    const b = bstr orelse return 0;
    const len_ptr: *const u32 = @ptrFromInt(@intFromPtr(b) - @sizeOf(u32));
    return len_ptr.*;
}

pub fn sysStringLen(bstr: ?BSTR) u32 {
    return sysStringByteLen(bstr) / 2;
}

pub fn sysFreeString(bstr: ?BSTR) void {
    const b = bstr orelse return;
    const base_addr = @intFromPtr(b) - @sizeOf(BstrHeader);
    const hdr: *const BstrHeader = @ptrFromInt(base_addr);
    if (hdr.magic == BSTR_MAGIC) {
        heapFree(@ptrFromInt(base_addr));
    }
}

pub fn sysReAllocStringLen(pbstr: ?*?BSTR, psz: ?[*]const u16, len: u32) i32 {
    const slot = pbstr orelse return 0;
    const old = slot.*;
    const fresh = sysAllocStringLen(null, len) orelse return 0;
    if (psz) |src| {
        if (len > 0) @memcpy(fresh[0..len], src[0..len]);
    } else if (old) |ob| {
        const copy_n = @min(len, sysStringLen(ob));
        if (copy_n > 0) @memcpy(fresh[0..copy_n], ob[0..copy_n]);
    }
    fresh[len] = 0;
    sysFreeString(old);
    slot.* = fresh;
    return 1;
}

pub fn sysReAllocString(pbstr: ?*?BSTR, psz: ?[*:0]const u16) i32 {
    const slot = pbstr orelse return 0;
    const old = slot.*;
    if (psz == null) {
        sysFreeString(old);
        slot.* = null;
        return 1;
    }
    const fresh = sysAllocString(psz) orelse return 0;
    sysFreeString(old);
    slot.* = fresh;
    return 1;
}

// VARTYPE constants
pub const VT_EMPTY: u16 = 0;
pub const VT_NULL: u16 = 1;
pub const VT_I2: u16 = 2;
pub const VT_I4: u16 = 3;
pub const VT_R4: u16 = 4;
pub const VT_R8: u16 = 5;
pub const VT_CY: u16 = 6;
pub const VT_DATE: u16 = 7;
pub const VT_BSTR: u16 = 8;
pub const VT_DISPATCH: u16 = 9;
pub const VT_ERROR: u16 = 10;
pub const VT_BOOL: u16 = 11;
pub const VT_VARIANT: u16 = 12;
pub const VT_UNKNOWN: u16 = 13;
pub const VT_DECIMAL: u16 = 14;
pub const VT_I1: u16 = 16;
pub const VT_UI1: u16 = 17;
pub const VT_UI2: u16 = 18;
pub const VT_UI4: u16 = 19;
pub const VT_I8: u16 = 20;
pub const VT_UI8: u16 = 21;
pub const VT_INT: u16 = 22;
pub const VT_UINT: u16 = 23;
pub const VT_LPSTR: u16 = 30;
pub const VT_LPWSTR: u16 = 31;
pub const VT_FILETIME: u16 = 64;
pub const VT_BLOB: u16 = 65;
pub const VT_CLSID: u16 = 72;
pub const VT_VECTOR: u16 = 0x1000;
pub const VT_ARRAY: u16 = 0x2000;
pub const VT_BYREF: u16 = 0x4000;
pub const VT_TYPEMASK: u16 = 0x0FFF;

pub const VARIANT_TRUE: i16 = -1;
pub const VARIANT_FALSE: i16 = 0;

// SAFEARRAY
pub const FADF_AUTO: u16 = 0x0001;
pub const FADF_STATIC: u16 = 0x0002;
pub const FADF_EMBEDDED: u16 = 0x0004;
pub const FADF_FIXEDSIZE: u16 = 0x0010;
pub const FADF_RECORD: u16 = 0x0020;
pub const FADF_HAVEIID: u16 = 0x0040;
pub const FADF_HAVEVARTYPE: u16 = 0x0080;
pub const FADF_BSTR: u16 = 0x0100;
pub const FADF_UNKNOWN: u16 = 0x0200;
pub const FADF_DISPATCH: u16 = 0x0400;
pub const FADF_VARIANT: u16 = 0x0800;

pub const SAFEARRAYBOUND = extern struct {
    cElements: u32 = 0,
    lLbound: i32 = 0,
};

pub const SAFEARRAY = extern struct {
    cDims: u16 = 0,
    fFeatures: u16 = 0,
    cbElements: u32 = 0,
    cLocks: u32 = 0,
    pvData: ?*anyopaque = null,
    rgsabound: [1]SAFEARRAYBOUND = .{.{}},
};

const SA_MAGIC: u32 = 0x53415252; // 'SARR'
const SafeArrayPrefix = extern struct {
    magic: u32,
    vt: u16,
    alloc_dims: u16,
    iid: Guid,
    rec_info: ?*anyopaque,
    _pad: usize,
};

fn safeArrayPrefix(psa: *const SAFEARRAY) ?*SafeArrayPrefix {
    const addr = @intFromPtr(psa);
    if (addr < @sizeOf(SafeArrayPrefix)) return null;
    const p: *SafeArrayPrefix = @ptrFromInt(addr - @sizeOf(SafeArrayPrefix));
    if (p.magic != SA_MAGIC) return null;
    return p;
}

fn vtElemSize(vt: u16) u32 {
    return switch (vt) {
        VT_I1, VT_UI1 => 1,
        VT_I2, VT_UI2, VT_BOOL => 2,
        VT_I4, VT_UI4, VT_INT, VT_UINT, VT_R4, VT_ERROR => 4,
        VT_I8, VT_UI8, VT_R8, VT_DATE, VT_CY => 8,
        VT_BSTR, VT_UNKNOWN, VT_DISPATCH => @sizeOf(?*anyopaque),
        VT_VARIANT => @sizeOf(VARIANT),
        VT_DECIMAL => 16,
        else => 0,
    };
}

fn saBoundsSlice(psa: *SAFEARRAY) [*]SAFEARRAYBOUND {
    return @ptrCast(&psa.rgsabound[0]);
}

fn saBoundsSliceConst(psa: *const SAFEARRAY) [*]const SAFEARRAYBOUND {
    return @ptrCast(&psa.rgsabound[0]);
}

fn saTotalElements(psa: *const SAFEARRAY) usize {
    if (psa.cDims == 0) return 0;
    const bounds = saBoundsSliceConst(psa);
    var total: usize = 1;
    for (0..psa.cDims) |i| {
        total *= bounds[i].cElements;
    }
    return total;
}

pub fn safeArrayAllocDescriptorEx(vt: u16, c_dims: u32, ppsa_out: ?*?*SAFEARRAY) i32 {
    const out = ppsa_out orelse return E_INVALIDARG;
    out.* = null;
    if (c_dims == 0 or c_dims > 64) return E_INVALIDARG;
    const extra_bounds = if (c_dims > 1) (c_dims - 1) * @sizeOf(SAFEARRAYBOUND) else 0;
    const total = @sizeOf(SafeArrayPrefix) + @sizeOf(SAFEARRAY) + extra_bounds;
    const mem = heapAlloc(total) orelse return E_OUTOFMEMORY;
    const pfx: *SafeArrayPrefix = @ptrCast(@alignCast(mem));
    pfx.* = .{
        .magic = SA_MAGIC,
        .vt = vt,
        .alloc_dims = @intCast(c_dims),
        .iid = GUID_NULL,
        .rec_info = null,
        ._pad = 0,
    };
    const sa: *SAFEARRAY = @ptrCast(@alignCast(mem + @sizeOf(SafeArrayPrefix)));
    sa.* = .{
        .cDims = @intCast(c_dims),
        .fFeatures = if (vt != VT_EMPTY) FADF_HAVEVARTYPE else 0,
        .cbElements = vtElemSize(vt),
        .cLocks = 0,
        .pvData = null,
        .rgsabound = .{.{}},
    };
    if (vt == VT_BSTR) sa.fFeatures |= FADF_BSTR;
    if (vt == VT_UNKNOWN) sa.fFeatures |= FADF_UNKNOWN;
    if (vt == VT_DISPATCH) sa.fFeatures |= FADF_DISPATCH;
    if (vt == VT_VARIANT) sa.fFeatures |= FADF_VARIANT;
    out.* = sa;
    return S_OK;
}

pub fn safeArrayAllocData(psa: ?*SAFEARRAY) i32 {
    const sa = psa orelse return E_INVALIDARG;
    const total_elems = saTotalElements(sa);
    const bytes = total_elems * @as(usize, sa.cbElements);
    if (bytes == 0) {
        sa.pvData = null;
        return S_OK;
    }
    const data = heapAlloc(bytes) orelse return E_OUTOFMEMORY;
    sa.pvData = data;
    return S_OK;
}

pub fn safeArrayCreateEx(vt: u16, c_dims: u32, rgsabound: ?[*]const SAFEARRAYBOUND, pv_extra: ?*anyopaque) ?*SAFEARRAY {
    const bounds_in = rgsabound orelse return null;
    if (vtElemSize(vt) == 0 and vt != 36) return null; // 36=VT_RECORD
    var sa_ptr: ?*SAFEARRAY = null;
    if (safeArrayAllocDescriptorEx(vt, c_dims, &sa_ptr) != S_OK) return null;
    const sa = sa_ptr orelse return null;
    const dst_bounds = saBoundsSlice(sa);
    // Windows SafeArrayCreate reverses rgsabound into internal storage (dim 1 is last element)
    for (0..c_dims) |i| {
        dst_bounds[c_dims - 1 - i] = bounds_in[i];
    }
    if (pv_extra) |ex| {
        if (vt == VT_UNKNOWN or vt == VT_DISPATCH) {
            if (safeArrayPrefix(sa)) |pfx| {
                pfx.iid = @as(*const Guid, @ptrCast(@alignCast(ex))).*;
                sa.fFeatures |= FADF_HAVEIID;
            }
        }
    }
    if (safeArrayAllocData(sa) != S_OK) {
        _ = safeArrayDestroyDescriptor(sa);
        return null;
    }
    return sa;
}

pub fn safeArrayCreate(vt: u16, c_dims: u32, rgsabound: ?[*]const SAFEARRAYBOUND) ?*SAFEARRAY {
    return safeArrayCreateEx(vt, c_dims, rgsabound, null);
}

pub fn safeArrayCreateVectorEx(vt: u16, l_lbound: i32, c_elements: u32, pv_extra: ?*anyopaque) ?*SAFEARRAY {
    const b = SAFEARRAYBOUND{ .cElements = c_elements, .lLbound = l_lbound };
    return safeArrayCreateEx(vt, 1, @ptrCast(&b), pv_extra);
}

pub fn safeArrayCreateVector(vt: u16, l_lbound: i32, c_elements: u32) ?*SAFEARRAY {
    return safeArrayCreateVectorEx(vt, l_lbound, c_elements, null);
}

pub fn safeArrayDestroyData(psa: ?*SAFEARRAY) i32 {
    const sa = psa orelse return S_OK;
    if (sa.cLocks > 0) return DISP_E_ARRAYISLOCKED;
    const data = sa.pvData orelse return S_OK;
    const count = saTotalElements(sa);
    if ((sa.fFeatures & FADF_BSTR) != 0) {
        const ptrs: [*]?BSTR = @ptrCast(@alignCast(data));
        for (0..count) |i| {
            sysFreeString(ptrs[i]);
            ptrs[i] = null;
        }
    } else if ((sa.fFeatures & (FADF_UNKNOWN | FADF_DISPATCH)) != 0) {
        const ptrs: [*]?*anyopaque = @ptrCast(@alignCast(data));
        for (0..count) |i| {
            _ = unkRelease(ptrs[i]);
            ptrs[i] = null;
        }
    } else if ((sa.fFeatures & FADF_VARIANT) != 0) {
        const vars: [*]VARIANT = @ptrCast(@alignCast(data));
        for (0..count) |i| _ = variantClear(&vars[i]);
    }
    heapFree(data);
    sa.pvData = null;
    return S_OK;
}

pub fn safeArrayDestroyDescriptor(psa: ?*SAFEARRAY) i32 {
    const sa = psa orelse return S_OK;
    if (sa.cLocks > 0) return DISP_E_ARRAYISLOCKED;
    if (safeArrayPrefix(sa)) |pfx| {
        heapFree(@ptrCast(pfx));
    }
    return S_OK;
}

pub fn safeArrayDestroy(psa: ?*SAFEARRAY) i32 {
    const sa = psa orelse return S_OK;
    if (sa.cLocks > 0) return DISP_E_ARRAYISLOCKED;
    const hr = safeArrayDestroyData(sa);
    if (hr != S_OK) return hr;
    return safeArrayDestroyDescriptor(sa);
}

pub fn safeArrayGetDim(psa: ?*const SAFEARRAY) u32 {
    const sa = psa orelse return 0;
    return sa.cDims;
}

pub fn safeArrayGetElemsize(psa: ?*const SAFEARRAY) u32 {
    const sa = psa orelse return 0;
    return sa.cbElements;
}

pub fn safeArrayGetLBound(psa: ?*const SAFEARRAY, n_dim: u32, pl_lbound: ?*i32) i32 {
    const sa = psa orelse return E_INVALIDARG;
    const out = pl_lbound orelse return E_INVALIDARG;
    if (n_dim == 0 or n_dim > sa.cDims) return DISP_E_BADINDEX;
    const bounds = saBoundsSliceConst(sa);
    out.* = bounds[sa.cDims - n_dim].lLbound;
    return S_OK;
}

pub fn safeArrayGetUBound(psa: ?*const SAFEARRAY, n_dim: u32, pl_ubound: ?*i32) i32 {
    const sa = psa orelse return E_INVALIDARG;
    const out = pl_ubound orelse return E_INVALIDARG;
    if (n_dim == 0 or n_dim > sa.cDims) return DISP_E_BADINDEX;
    const bounds = saBoundsSliceConst(sa);
    const b = bounds[sa.cDims - n_dim];
    out.* = b.lLbound + @as(i32, @intCast(b.cElements)) - 1;
    return S_OK;
}

pub fn safeArrayLock(psa: ?*SAFEARRAY) i32 {
    const sa = psa orelse return E_INVALIDARG;
    sa.cLocks += 1;
    return S_OK;
}

pub fn safeArrayUnlock(psa: ?*SAFEARRAY) i32 {
    const sa = psa orelse return E_INVALIDARG;
    if (sa.cLocks == 0) return E_UNEXPECTED;
    sa.cLocks -= 1;
    return S_OK;
}

pub fn safeArrayAccessData(psa: ?*SAFEARRAY, ppv_data: ?*?*anyopaque) i32 {
    const out = ppv_data orelse return E_INVALIDARG;
    const sa = psa orelse return E_INVALIDARG;
    _ = safeArrayLock(sa);
    out.* = sa.pvData;
    return S_OK;
}

pub fn safeArrayUnaccessData(psa: ?*SAFEARRAY) i32 {
    return safeArrayUnlock(psa);
}

pub fn safeArrayPtrOfIndex(psa: ?*SAFEARRAY, rg_indices: ?[*]const i32, ppv_data: ?*?*anyopaque) i32 {
    const sa = psa orelse return E_INVALIDARG;
    const indices = rg_indices orelse return E_INVALIDARG;
    const out = ppv_data orelse return E_INVALIDARG;
    const data = sa.pvData orelse return E_INVALIDARG;
    const bounds = saBoundsSliceConst(sa);

    var linear: usize = 0;
    var stride: usize = 1;
    for (0..sa.cDims) |dim| {
        const b = bounds[sa.cDims - 1 - dim];
        const idx = indices[dim] - b.lLbound;
        if (idx < 0 or @as(u32, @intCast(idx)) >= b.cElements) return DISP_E_BADINDEX;
        linear += @as(usize, @intCast(idx)) * stride;
        stride *= b.cElements;
    }
    const base: [*]u8 = @ptrCast(data);
    out.* = @ptrCast(base + linear * sa.cbElements);
    return S_OK;
}

pub fn safeArrayGetElement(psa: ?*SAFEARRAY, rg_indices: ?[*]const i32, pv: ?*anyopaque) i32 {
    const sa = psa orelse return E_INVALIDARG;
    const dst = pv orelse return E_INVALIDARG;
    var elem_ptr: ?*anyopaque = null;
    const hr = safeArrayPtrOfIndex(sa, rg_indices, &elem_ptr);
    if (hr != S_OK) return hr;
    const ep = elem_ptr.?;
    if ((sa.fFeatures & FADF_BSTR) != 0) {
        const src: *const ?BSTR = @ptrCast(@alignCast(ep));
        const out: *?BSTR = @ptrCast(@alignCast(dst));
        out.* = if (src.*) |b| sysAllocStringLen(b, sysStringLen(b)) else null;
    } else if ((sa.fFeatures & (FADF_UNKNOWN | FADF_DISPATCH)) != 0) {
        const src: *const ?*anyopaque = @ptrCast(@alignCast(ep));
        const out: *?*anyopaque = @ptrCast(@alignCast(dst));
        out.* = src.*;
        _ = unkAddRef(src.*);
    } else if ((sa.fFeatures & FADF_VARIANT) != 0) {
        const src: *const VARIANT = @ptrCast(@alignCast(ep));
        const out: *VARIANT = @ptrCast(@alignCast(dst));
        variantInit(out);
        return variantCopy(out, src);
    } else {
        const s_bytes: [*]const u8 = @ptrCast(ep);
        const d_bytes: [*]u8 = @ptrCast(dst);
        @memcpy(d_bytes[0..sa.cbElements], s_bytes[0..sa.cbElements]);
    }
    return S_OK;
}

pub fn safeArrayPutElement(psa: ?*SAFEARRAY, rg_indices: ?[*]const i32, pv: ?*anyopaque) i32 {
    const sa = psa orelse return E_INVALIDARG;
    var elem_ptr: ?*anyopaque = null;
    const hr = safeArrayPtrOfIndex(sa, rg_indices, &elem_ptr);
    if (hr != S_OK) return hr;
    const ep = elem_ptr.?;
    if ((sa.fFeatures & FADF_BSTR) != 0) {
        const dst: *?BSTR = @ptrCast(@alignCast(ep));
        sysFreeString(dst.*);
        const b_in: ?BSTR = @ptrCast(@alignCast(pv));
        dst.* = if (b_in) |b| sysAllocStringLen(b, sysStringLen(b)) else null;
    } else if ((sa.fFeatures & (FADF_UNKNOWN | FADF_DISPATCH)) != 0) {
        const dst: *?*anyopaque = @ptrCast(@alignCast(ep));
        _ = unkRelease(dst.*);
        dst.* = pv;
        _ = unkAddRef(pv);
    } else if ((sa.fFeatures & FADF_VARIANT) != 0) {
        const src: *const VARIANT = @ptrCast(@alignCast(pv orelse return E_INVALIDARG));
        const dst: *VARIANT = @ptrCast(@alignCast(ep));
        return variantCopy(dst, src);
    } else {
        const src = pv orelse return E_INVALIDARG;
        const s_bytes: [*]const u8 = @ptrCast(src);
        const d_bytes: [*]u8 = @ptrCast(ep);
        @memcpy(d_bytes[0..sa.cbElements], s_bytes[0..sa.cbElements]);
    }
    return S_OK;
}

pub fn safeArrayRedim(psa: ?*SAFEARRAY, psabound_new: ?*const SAFEARRAYBOUND) i32 {
    const sa = psa orelse return E_INVALIDARG;
    const new_b = psabound_new orelse return E_INVALIDARG;
    if (sa.cLocks > 0) return DISP_E_ARRAYISLOCKED;
    if (sa.cDims == 0) return E_INVALIDARG;

    const old_total = saTotalElements(sa);
    const bounds = saBoundsSlice(sa);
    const old_b0 = bounds[0];
    bounds[0] = new_b.*;
    const new_total = saTotalElements(sa);
    const new_bytes = new_total * sa.cbElements;
    const old_bytes = old_total * sa.cbElements;

    if (new_bytes == 0) {
        _ = safeArrayDestroyData(sa);
        return S_OK;
    }
    const fresh = heapAlloc(new_bytes) orelse {
        bounds[0] = old_b0;
        return E_OUTOFMEMORY;
    };
    if (sa.pvData) |old_data| {
        const copy_bytes = @min(old_bytes, new_bytes);
        const src: [*]const u8 = @ptrCast(old_data);
        @memcpy(fresh[0..copy_bytes], src[0..copy_bytes]);
        heapFree(old_data);
    }
    sa.pvData = fresh;
    return S_OK;
}

pub fn safeArrayCopyData(psa_source: ?*SAFEARRAY, psa_target: ?*SAFEARRAY) i32 {
    const src = psa_source orelse return E_INVALIDARG;
    const dst = psa_target orelse return E_INVALIDARG;
    if (src.cDims != dst.cDims or src.cbElements != dst.cbElements) return E_INVALIDARG;
    const count = saTotalElements(src);
    if (count != saTotalElements(dst)) return E_INVALIDARG;
    if (count == 0) return S_OK;
    const sdata = src.pvData orelse return S_OK;
    const ddata = dst.pvData orelse return E_INVALIDARG;

    if ((src.fFeatures & FADF_BSTR) != 0) {
        const sp: [*]?BSTR = @ptrCast(@alignCast(sdata));
        const dp: [*]?BSTR = @ptrCast(@alignCast(ddata));
        for (0..count) |i| {
            sysFreeString(dp[i]);
            dp[i] = if (sp[i]) |b| sysAllocStringLen(b, sysStringLen(b)) else null;
        }
    } else if ((src.fFeatures & (FADF_UNKNOWN | FADF_DISPATCH)) != 0) {
        const sp: [*]?*anyopaque = @ptrCast(@alignCast(sdata));
        const dp: [*]?*anyopaque = @ptrCast(@alignCast(ddata));
        for (0..count) |i| {
            _ = unkRelease(dp[i]);
            dp[i] = sp[i];
            _ = unkAddRef(dp[i]);
        }
    } else if ((src.fFeatures & FADF_VARIANT) != 0) {
        const sp: [*]const VARIANT = @ptrCast(@alignCast(sdata));
        const dp: [*]VARIANT = @ptrCast(@alignCast(ddata));
        for (0..count) |i| {
            const hr = variantCopy(&dp[i], &sp[i]);
            if (hr != S_OK) return hr;
        }
    } else {
        const total_bytes = count * src.cbElements;
        const sb: [*]const u8 = @ptrCast(sdata);
        const db: [*]u8 = @ptrCast(ddata);
        @memcpy(db[0..total_bytes], sb[0..total_bytes]);
    }
    return S_OK;
}

pub fn safeArrayCopy(psa: ?*SAFEARRAY, ppsa_out: ?*?*SAFEARRAY) i32 {
    const out = ppsa_out orelse return E_INVALIDARG;
    out.* = null;
    const src = psa orelse return S_OK;
    var vt: u16 = VT_EMPTY;
    _ = safeArrayGetVartype(src, &vt);
    var dst_ptr: ?*SAFEARRAY = null;
    const hr = safeArrayAllocDescriptorEx(vt, src.cDims, &dst_ptr);
    if (hr != S_OK) return hr;
    const dst = dst_ptr.?;
    dst.fFeatures = src.fFeatures;
    dst.cbElements = src.cbElements;
    const sb = saBoundsSliceConst(src);
    const db = saBoundsSlice(dst);
    for (0..src.cDims) |i| db[i] = sb[i];
    if (safeArrayAllocData(dst) != S_OK) {
        _ = safeArrayDestroyDescriptor(dst);
        return E_OUTOFMEMORY;
    }
    const chr = safeArrayCopyData(src, dst);
    if (chr != S_OK) {
        _ = safeArrayDestroy(dst);
        return chr;
    }
    out.* = dst;
    return S_OK;
}

pub fn safeArrayGetVartype(psa: ?*const SAFEARRAY, pvt: ?*u16) i32 {
    const sa = psa orelse return E_INVALIDARG;
    const out = pvt orelse return E_INVALIDARG;
    if (safeArrayPrefix(sa)) |pfx| {
        if (pfx.vt != VT_EMPTY) {
            out.* = pfx.vt;
            return S_OK;
        }
    }
    if ((sa.fFeatures & FADF_BSTR) != 0) {
        out.* = VT_BSTR;
    } else if ((sa.fFeatures & FADF_UNKNOWN) != 0) {
        out.* = VT_UNKNOWN;
    } else if ((sa.fFeatures & FADF_DISPATCH) != 0) {
        out.* = VT_DISPATCH;
    } else if ((sa.fFeatures & FADF_VARIANT) != 0) {
        out.* = VT_VARIANT;
    } else {
        out.* = VT_EMPTY;
        return E_INVALIDARG;
    }
    return S_OK;
}

pub fn safeArraySetIID(psa: ?*SAFEARRAY, guid: ?*const Guid) i32 {
    const sa = psa orelse return E_INVALIDARG;
    const g = guid orelse return E_INVALIDARG;
    const pfx = safeArrayPrefix(sa) orelse return E_INVALIDARG;
    pfx.iid = g.*;
    sa.fFeatures |= FADF_HAVEIID;
    return S_OK;
}

pub fn safeArrayGetIID(psa: ?*const SAFEARRAY, pguid: ?*Guid) i32 {
    const sa = psa orelse return E_INVALIDARG;
    const out = pguid orelse return E_INVALIDARG;
    const pfx = safeArrayPrefix(sa) orelse return E_INVALIDARG;
    if ((sa.fFeatures & FADF_HAVEIID) == 0) return E_INVALIDARG;
    out.* = pfx.iid;
    return S_OK;
}

// VARIANT
pub const BRECORD = extern struct {
    pvRecord: ?*anyopaque = null,
    pRecInfo: ?*anyopaque = null,
};

pub const VariantData = extern union {
    llVal: i64,
    ullVal: u64,
    lVal: i32,
    ulVal: u32,
    iVal: i16,
    uiVal: u16,
    cVal: i8,
    bVal: u8,
    fltVal: f32,
    dblVal: f64,
    boolVal: i16,
    scode: i32,
    cyVal: i64,
    date: f64,
    bstrVal: ?BSTR,
    punkVal: ?*anyopaque,
    pdispVal: ?*anyopaque,
    parray: ?*SAFEARRAY,
    byref: ?*anyopaque,
    brecord: BRECORD,
};

pub const VARIANT = extern struct {
    vt: u16 = VT_EMPTY,
    wReserved1: u16 = 0,
    wReserved2: u16 = 0,
    wReserved3: u16 = 0,
    data: VariantData = .{ .llVal = 0 },
};

pub fn variantInit(pvarg: ?*VARIANT) void {
    const v = pvarg orelse return;
    v.vt = VT_EMPTY;
}

pub fn variantClear(pvarg: ?*VARIANT) i32 {
    const v = pvarg orelse return E_INVALIDARG;
    if ((v.vt & VT_BYREF) == 0) {
        if ((v.vt & VT_ARRAY) != 0) {
            const hr = safeArrayDestroy(v.data.parray);
            if (hr != S_OK) return hr;
        } else {
            switch (v.vt) {
                VT_BSTR => sysFreeString(v.data.bstrVal),
                VT_UNKNOWN => _ = unkRelease(v.data.punkVal),
                VT_DISPATCH => _ = unkRelease(v.data.pdispVal),
                else => {},
            }
        }
    }
    v.* = .{};
    return S_OK;
}

pub fn variantCopy(pvarg_dest: ?*VARIANT, pvarg_src: ?*const VARIANT) i32 {
    const dst = pvarg_dest orelse return E_INVALIDARG;
    const src = pvarg_src orelse return E_INVALIDARG;
    if (dst == src) return S_OK;

    const clr_hr = variantClear(dst);
    if (clr_hr != S_OK) return clr_hr;

    dst.* = src.*;
    if ((src.vt & VT_BYREF) != 0) return S_OK;

    if ((src.vt & VT_ARRAY) != 0) {
        dst.data.parray = null;
        return safeArrayCopy(src.data.parray, &dst.data.parray);
    }

    switch (src.vt) {
        VT_BSTR => {
            if (src.data.bstrVal) |b| {
                dst.data.bstrVal = sysAllocStringLen(b, sysStringLen(b)) orelse {
                    dst.vt = VT_EMPTY;
                    return E_OUTOFMEMORY;
                };
            }
        },
        VT_UNKNOWN => _ = unkAddRef(src.data.punkVal),
        VT_DISPATCH => _ = unkAddRef(src.data.pdispVal),
        else => {},
    }
    return S_OK;
}

pub fn variantCopyInd(pvar_dest: ?*VARIANT, pvarg_src: ?*const VARIANT) i32 {
    const dst = pvar_dest orelse return E_INVALIDARG;
    const src = pvarg_src orelse return E_INVALIDARG;
    if ((src.vt & VT_BYREF) == 0) {
        return variantCopy(dst, src);
    }
    const base_vt = src.vt & ~VT_BYREF;
    const ptr = src.data.byref orelse return E_INVALIDARG;
    var tmp = VARIANT{ .vt = base_vt };
    if (base_vt == VT_VARIANT) {
        const inner: *const VARIANT = @ptrCast(@alignCast(ptr));
        return variantCopyInd(dst, inner);
    } else if ((base_vt & VT_ARRAY) != 0) {
        const ppsa: *const ?*SAFEARRAY = @ptrCast(@alignCast(ptr));
        tmp.data.parray = ppsa.*;
    } else {
        switch (base_vt) {
            VT_I1 => tmp.data.cVal = @as(*const i8, @ptrCast(ptr)).*,
            VT_UI1 => tmp.data.bVal = @as(*const u8, @ptrCast(ptr)).*,
            VT_I2, VT_BOOL => tmp.data.iVal = @as(*const i16, @ptrCast(@alignCast(ptr))).*,
            VT_UI2 => tmp.data.uiVal = @as(*const u16, @ptrCast(@alignCast(ptr))).*,
            VT_I4, VT_INT, VT_ERROR => tmp.data.lVal = @as(*const i32, @ptrCast(@alignCast(ptr))).*,
            VT_UI4, VT_UINT => tmp.data.ulVal = @as(*const u32, @ptrCast(@alignCast(ptr))).*,
            VT_I8, VT_CY => tmp.data.llVal = @as(*const i64, @ptrCast(@alignCast(ptr))).*,
            VT_UI8 => tmp.data.ullVal = @as(*const u64, @ptrCast(@alignCast(ptr))).*,
            VT_R4 => tmp.data.fltVal = @as(*const f32, @ptrCast(@alignCast(ptr))).*,
            VT_R8, VT_DATE => tmp.data.dblVal = @as(*const f64, @ptrCast(@alignCast(ptr))).*,
            VT_BSTR => tmp.data.bstrVal = @as(*const ?BSTR, @ptrCast(@alignCast(ptr))).*,
            VT_UNKNOWN => tmp.data.punkVal = @as(*const ?*anyopaque, @ptrCast(@alignCast(ptr))).*,
            VT_DISPATCH => tmp.data.pdispVal = @as(*const ?*anyopaque, @ptrCast(@alignCast(ptr))).*,
            else => return DISP_E_BADVARTYPE,
        }
    }
    return variantCopy(dst, &tmp);
}

// String <-> Number / Bool scalar conversions
pub fn varI4FromStr(str_in: ?[*:0]const u16, _: u32, _: u32, pl_out: ?*i32) i32 {
    const out = pl_out orelse return E_INVALIDARG;
    const s = str_in orelse return DISP_E_TYPEMISMATCH;
    var abuf: [64]u8 = @splat(0);
    const n = utf16ToAscii(s[0..lenW(s)], &abuf);
    const trimmed = std.mem.trim(u8, abuf[0..n], " \t\r\n");
    if (trimmed.len == 0) return DISP_E_TYPEMISMATCH;
    const val = std.fmt.parseInt(i64, trimmed, 10) catch {
        // Try floating point rounded
        const fv = std.fmt.parseFloat(f64, trimmed) catch return DISP_E_TYPEMISMATCH;
        if (fv < -2147483648.0 or fv > 2147483647.0) return DISP_E_OVERFLOW;
        out.* = @intFromFloat(@round(fv));
        return S_OK;
    };
    if (val < std.math.minInt(i32) or val > std.math.maxInt(i32)) return DISP_E_OVERFLOW;
    out.* = @intCast(val);
    return S_OK;
}

pub fn varR8FromStr(str_in: ?[*:0]const u16, _: u32, _: u32, pdbl_out: ?*f64) i32 {
    const out = pdbl_out orelse return E_INVALIDARG;
    const s = str_in orelse return DISP_E_TYPEMISMATCH;
    var abuf: [96]u8 = @splat(0);
    const n = utf16ToAscii(s[0..lenW(s)], &abuf);
    const trimmed = std.mem.trim(u8, abuf[0..n], " \t\r\n");
    if (trimmed.len == 0) return DISP_E_TYPEMISMATCH;
    const val = std.fmt.parseFloat(f64, trimmed) catch return DISP_E_TYPEMISMATCH;
    out.* = val;
    return S_OK;
}

pub fn varBoolFromStr(str_in: ?[*:0]const u16, _: u32, _: u32, pbool_out: ?*i16) i32 {
    const out = pbool_out orelse return E_INVALIDARG;
    const s = str_in orelse return DISP_E_TYPEMISMATCH;
    var abuf: [64]u8 = @splat(0);
    const n = utf16ToAscii(s[0..lenW(s)], &abuf);
    const trimmed = std.mem.trim(u8, abuf[0..n], " \t\r\n");
    if (eqlAsciiIgnoreCase(trimmed, "true") or eqlAsciiIgnoreCase(trimmed, "#TRUE#")) {
        out.* = VARIANT_TRUE;
        return S_OK;
    }
    if (eqlAsciiIgnoreCase(trimmed, "false") or eqlAsciiIgnoreCase(trimmed, "#FALSE#")) {
        out.* = VARIANT_FALSE;
        return S_OK;
    }
    const fv = std.fmt.parseFloat(f64, trimmed) catch return DISP_E_TYPEMISMATCH;
    out.* = if (fv != 0.0) VARIANT_TRUE else VARIANT_FALSE;
    return S_OK;
}

fn allocBstrFromAscii(s: []const u8) ?BSTR {
    var wbuf: [128]u16 = @splat(0);
    const n = @min(s.len, wbuf.len - 1);
    for (0..n) |i| wbuf[i] = s[i];
    return sysAllocStringLen(&wbuf, @intCast(n));
}

pub fn varBstrFromI4(l_in: i32, _: u32, _: u32, pbstr_out: ?*?BSTR) i32 {
    const out = pbstr_out orelse return E_INVALIDARG;
    var buf: [32]u8 = undefined;
    const slice = std.fmt.bufPrint(&buf, "{d}", .{l_in}) catch return E_FAIL;
    out.* = allocBstrFromAscii(slice) orelse return E_OUTOFMEMORY;
    return S_OK;
}

pub fn varBstrFromI8(ll_in: i64, _: u32, _: u32, pbstr_out: ?*?BSTR) i32 {
    const out = pbstr_out orelse return E_INVALIDARG;
    var buf: [40]u8 = undefined;
    const slice = std.fmt.bufPrint(&buf, "{d}", .{ll_in}) catch return E_FAIL;
    out.* = allocBstrFromAscii(slice) orelse return E_OUTOFMEMORY;
    return S_OK;
}

pub fn varBstrFromUI8(ull_in: u64, _: u32, _: u32, pbstr_out: ?*?BSTR) i32 {
    const out = pbstr_out orelse return E_INVALIDARG;
    var buf: [40]u8 = undefined;
    const slice = std.fmt.bufPrint(&buf, "{d}", .{ull_in}) catch return E_FAIL;
    out.* = allocBstrFromAscii(slice) orelse return E_OUTOFMEMORY;
    return S_OK;
}

pub fn varBstrFromR8(dbl_in: f64, _: u32, _: u32, pbstr_out: ?*?BSTR) i32 {
    const out = pbstr_out orelse return E_INVALIDARG;
    var buf: [64]u8 = undefined;
    const slice = std.fmt.bufPrint(&buf, "{d}", .{dbl_in}) catch return E_FAIL;
    out.* = allocBstrFromAscii(slice) orelse return E_OUTOFMEMORY;
    return S_OK;
}

pub fn varBstrFromBool(bool_in: i16, _: u32, _: u32, pbstr_out: ?*?BSTR) i32 {
    const out = pbstr_out orelse return E_INVALIDARG;
    const txt = if (bool_in != 0) "True" else "False";
    out.* = allocBstrFromAscii(txt) orelse return E_OUTOFMEMORY;
    return S_OK;
}

fn variantToF64(v: *const VARIANT) ?f64 {
    return switch (v.vt) {
        VT_EMPTY => 0.0,
        VT_I1 => @floatFromInt(v.data.cVal),
        VT_UI1 => @floatFromInt(v.data.bVal),
        VT_I2 => @floatFromInt(v.data.iVal),
        VT_UI2 => @floatFromInt(v.data.uiVal),
        VT_I4, VT_INT, VT_ERROR => @floatFromInt(v.data.lVal),
        VT_UI4, VT_UINT => @floatFromInt(v.data.ulVal),
        VT_I8 => @floatFromInt(v.data.llVal),
        VT_UI8 => @floatFromInt(v.data.ullVal),
        VT_R4 => @floatCast(v.data.fltVal),
        VT_R8, VT_DATE => v.data.dblVal,
        VT_CY => @as(f64, @floatFromInt(v.data.cyVal)) / 10000.0,
        VT_BOOL => if (v.data.boolVal != 0) -1.0 else 0.0,
        VT_BSTR => blk: {
            const b = v.data.bstrVal orelse break :blk null;
            var d: f64 = 0.0;
            if (varR8FromStr(@ptrCast(b), 0, 0, &d) == S_OK) break :blk d;
            break :blk null;
        },
        else => null,
    };
}

fn variantToI64(v: *const VARIANT) ?i64 {
    return switch (v.vt) {
        VT_EMPTY => 0,
        VT_I1 => v.data.cVal,
        VT_UI1 => v.data.bVal,
        VT_I2 => v.data.iVal,
        VT_UI2 => v.data.uiVal,
        VT_I4, VT_INT, VT_ERROR => v.data.lVal,
        VT_UI4, VT_UINT => v.data.ulVal,
        VT_I8 => v.data.llVal,
        VT_UI8 => if (v.data.ullVal <= std.math.maxInt(i64)) @intCast(v.data.ullVal) else null,
        VT_BOOL => if (v.data.boolVal != 0) -1 else 0,
        VT_CY => @divTrunc(v.data.cyVal, 10000),
        VT_R4 => @intFromFloat(@round(@as(f64, @floatCast(v.data.fltVal)))),
        VT_R8, VT_DATE => @intFromFloat(@round(v.data.dblVal)),
        VT_BSTR => blk: {
            const b = v.data.bstrVal orelse break :blk null;
            var abuf: [64]u8 = @splat(0);
            const n = utf16ToAscii(b[0..sysStringLen(b)], &abuf);
            const trimmed = std.mem.trim(u8, abuf[0..n], " \t\r\n");
            break :blk std.fmt.parseInt(i64, trimmed, 10) catch null;
        },
        else => null,
    };
}

pub fn variantChangeTypeEx(
    pvarg_dest: ?*VARIANT,
    pvar_src: ?*const VARIANT,
    lcid: u32,
    w_flags: u16,
    vt: u16,
) i32 {
    const dst = pvarg_dest orelse return E_INVALIDARG;
    const src_in = pvar_src orelse return E_INVALIDARG;

    var resolved = VARIANT{};
    const hr_ind = variantCopyInd(&resolved, src_in);
    if (hr_ind != S_OK) return hr_ind;
    defer _ = variantClear(&resolved);

    if (resolved.vt == vt) {
        return variantCopy(dst, &resolved);
    }

    var out = VARIANT{ .vt = vt };
    switch (vt) {
        VT_EMPTY => {},
        VT_NULL => {
            if (resolved.vt != VT_NULL and resolved.vt != VT_EMPTY) return DISP_E_TYPEMISMATCH;
        },
        VT_I1 => {
            const iv = variantToI64(&resolved) orelse return DISP_E_TYPEMISMATCH;
            if (iv < std.math.minInt(i8) or iv > std.math.maxInt(i8)) return DISP_E_OVERFLOW;
            out.data.cVal = @intCast(iv);
        },
        VT_UI1 => {
            const iv = variantToI64(&resolved) orelse return DISP_E_TYPEMISMATCH;
            if (iv < 0 or iv > 255) return DISP_E_OVERFLOW;
            out.data.bVal = @intCast(iv);
        },
        VT_I2 => {
            const iv = variantToI64(&resolved) orelse return DISP_E_TYPEMISMATCH;
            if (iv < std.math.minInt(i16) or iv > std.math.maxInt(i16)) return DISP_E_OVERFLOW;
            out.data.iVal = @intCast(iv);
        },
        VT_UI2 => {
            const iv = variantToI64(&resolved) orelse return DISP_E_TYPEMISMATCH;
            if (iv < 0 or iv > 65535) return DISP_E_OVERFLOW;
            out.data.uiVal = @intCast(iv);
        },
        VT_I4, VT_INT, VT_ERROR => {
            const iv = variantToI64(&resolved) orelse return DISP_E_TYPEMISMATCH;
            if (iv < std.math.minInt(i32) or iv > std.math.maxInt(i32)) return DISP_E_OVERFLOW;
            out.data.lVal = @intCast(iv);
        },
        VT_UI4, VT_UINT => {
            const iv = variantToI64(&resolved) orelse return DISP_E_TYPEMISMATCH;
            if (iv < 0 or iv > std.math.maxInt(u32)) return DISP_E_OVERFLOW;
            out.data.ulVal = @intCast(iv);
        },
        VT_I8 => {
            out.data.llVal = variantToI64(&resolved) orelse return DISP_E_TYPEMISMATCH;
        },
        VT_UI8 => {
            if (resolved.vt == VT_UI8) {
                out.data.ullVal = resolved.data.ullVal;
            } else {
                const iv = variantToI64(&resolved) orelse return DISP_E_TYPEMISMATCH;
                if (iv < 0) return DISP_E_OVERFLOW;
                out.data.ullVal = @intCast(iv);
            }
        },
        VT_R4 => {
            const fv = variantToF64(&resolved) orelse return DISP_E_TYPEMISMATCH;
            out.data.fltVal = @floatCast(fv);
        },
        VT_R8, VT_DATE => {
            out.data.dblVal = variantToF64(&resolved) orelse return DISP_E_TYPEMISMATCH;
        },
        VT_CY => {
            const fv = variantToF64(&resolved) orelse return DISP_E_TYPEMISMATCH;
            out.data.cyVal = @intFromFloat(@round(fv * 10000.0));
        },
        VT_BOOL => {
            if (resolved.vt == VT_BSTR) {
                const b = resolved.data.bstrVal orelse return DISP_E_TYPEMISMATCH;
                const hr = varBoolFromStr(@ptrCast(b), lcid, w_flags, &out.data.boolVal);
                if (hr != S_OK) return hr;
            } else {
                const fv = variantToF64(&resolved) orelse return DISP_E_TYPEMISMATCH;
                out.data.boolVal = if (fv != 0.0) VARIANT_TRUE else VARIANT_FALSE;
            }
        },
        VT_BSTR => {
            var b_out: ?BSTR = null;
            const hr = switch (resolved.vt) {
                VT_EMPTY => blk: {
                    b_out = sysAllocStringLen(null, 0);
                    break :blk if (b_out != null) S_OK else E_OUTOFMEMORY;
                },
                VT_BOOL => varBstrFromBool(resolved.data.boolVal, lcid, w_flags, &b_out),
                VT_I1 => varBstrFromI4(resolved.data.cVal, lcid, w_flags, &b_out),
                VT_UI1 => varBstrFromI4(resolved.data.bVal, lcid, w_flags, &b_out),
                VT_I2 => varBstrFromI4(resolved.data.iVal, lcid, w_flags, &b_out),
                VT_UI2 => varBstrFromI4(resolved.data.uiVal, lcid, w_flags, &b_out),
                VT_I4, VT_INT, VT_ERROR => varBstrFromI4(resolved.data.lVal, lcid, w_flags, &b_out),
                VT_UI4, VT_UINT => varBstrFromUI8(resolved.data.ulVal, lcid, w_flags, &b_out),
                VT_I8 => varBstrFromI8(resolved.data.llVal, lcid, w_flags, &b_out),
                VT_UI8 => varBstrFromUI8(resolved.data.ullVal, lcid, w_flags, &b_out),
                VT_R4 => varBstrFromR8(@floatCast(resolved.data.fltVal), lcid, w_flags, &b_out),
                VT_R8, VT_DATE => varBstrFromR8(resolved.data.dblVal, lcid, w_flags, &b_out),
                VT_CY => varBstrFromR8(@as(f64, @floatFromInt(resolved.data.cyVal)) / 10000.0, lcid, w_flags, &b_out),
                else => DISP_E_TYPEMISMATCH,
            };
            if (hr != S_OK) return hr;
            out.data.bstrVal = b_out;
        },
        VT_UNKNOWN => {
            if (resolved.vt == VT_DISPATCH) {
                if (resolved.data.pdispVal) |d| {
                    const hr = unkQueryInterface(d, &IID_IUnknown, &out.data.punkVal);
                    if (hr != S_OK) return hr;
                }
            } else {
                return DISP_E_TYPEMISMATCH;
            }
        },
        VT_DISPATCH => {
            if (resolved.vt == VT_UNKNOWN) {
                if (resolved.data.punkVal) |u| {
                    const hr = unkQueryInterface(u, &IID_IDispatch, &out.data.pdispVal);
                    if (hr != S_OK) return hr;
                }
            } else {
                return DISP_E_TYPEMISMATCH;
            }
        },
        else => return DISP_E_BADVARTYPE,
    }

    _ = variantClear(dst);
    dst.* = out;
    return S_OK;
}

pub fn variantChangeType(dst: ?*VARIANT, src: ?*const VARIANT, w_flags: u16, vt: u16) i32 {
    return variantChangeTypeEx(dst, src, 0x0400, w_flags, vt);
}

// SYSTEMTIME <-> OLE DATE (VariantTime: days since 1899-12-30)
pub const SYSTEMTIME = extern struct {
    wYear: u16 = 0,
    wMonth: u16 = 0,
    wDayOfWeek: u16 = 0,
    wDay: u16 = 0,
    wHour: u16 = 0,
    wMinute: u16 = 0,
    wSecond: u16 = 0,
    wMilliseconds: u16 = 0,
};

fn isLeapYear(y: i32) bool {
    return (@mod(y, 4) == 0 and @mod(y, 100) != 0) or (@mod(y, 400) == 0);
}

fn daysInMonth(y: i32, m: i32) i32 {
    return switch (m) {
        1, 3, 5, 7, 8, 10, 12 => 31,
        4, 6, 9, 11 => 30,
        2 => if (isLeapYear(y)) 29 else 28,
        else => 0,
    };
}

// Gregorian date -> Julian Day Number
fn ymdToJdn(year: i32, month: i32, day: i32) i32 {
    const a: i32 = @divFloor(14 - month, 12);
    const y: i32 = year + 4800 - a;
    const m: i32 = month + 12 * a - 3;
    return day + @divFloor(153 * m + 2, 5) + 365 * y + @divFloor(y, 4) - @divFloor(y, 100) + @divFloor(y, 400) - 32045;
}

const OLE_EPOCH_JDN: i32 = 2415019; // 1899-12-30

pub fn systemTimeToVariantTime(lp_st: ?*const SYSTEMTIME, pvtime: ?*f64) i32 {
    const st = lp_st orelse return 0;
    const out = pvtime orelse return 0;
    if (st.wYear < 100 or st.wYear > 9999) return 0;
    if (st.wMonth < 1 or st.wMonth > 12) return 0;
    const max_d = daysInMonth(st.wYear, st.wMonth);
    if (st.wDay < 1 or st.wDay > max_d) return 0;
    if (st.wHour > 23 or st.wMinute > 59 or st.wSecond > 59) return 0;

    const days: i32 = ymdToJdn(st.wYear, st.wMonth, st.wDay) - OLE_EPOCH_JDN;
    const secs: f64 = @as(f64, @floatFromInt(@as(u32, st.wHour) * 3600 + @as(u32, st.wMinute) * 60 + @as(u32, st.wSecond)));
    const frac: f64 = secs / 86400.0;
    if (days >= 0) {
        out.* = @as(f64, @floatFromInt(days)) + frac;
    } else {
        out.* = @as(f64, @floatFromInt(days)) - frac;
    }
    return 1;
}

pub fn variantTimeToSystemTime(vtime: f64, lp_st: ?*SYSTEMTIME) i32 {
    const out = lp_st orelse return 0;
    if (vtime < -657434.0 or vtime >= 2958466.0) return 0;

    const whole_days: i32 = @intFromFloat(@trunc(vtime));
    const frac_abs: f64 = @abs(vtime - @trunc(vtime));
    var total_secs: u32 = @intFromFloat(@round(frac_abs * 86400.0));
    var adj_days: i32 = whole_days;
    if (total_secs >= 86400) {
        total_secs -= 86400;
        adj_days += if (vtime >= 0.0) 1 else -1;
    }

    const jdn: i32 = adj_days + OLE_EPOCH_JDN;
    const a: i32 = jdn + 32044;
    const b: i32 = @divFloor(4 * a + 3, 146097);
    const c: i32 = a - @divFloor(146097 * b, 4);
    const d: i32 = @divFloor(4 * c + 3, 1461);
    const e: i32 = c - @divFloor(1461 * d, 4);
    const m: i32 = @divFloor(5 * e + 2, 153);

    const day: i32 = e - @divFloor(153 * m + 2, 5) + 1;
    const month: i32 = m + 3 - 12 * @divFloor(m, 10);
    const year: i32 = 100 * b + d - 4800 + @divFloor(m, 10);
    const dow: i32 = @mod(jdn + 1, 7); // 0 = Sunday

    out.* = .{
        .wYear = @intCast(year),
        .wMonth = @intCast(month),
        .wDayOfWeek = @intCast(dow),
        .wDay = @intCast(day),
        .wHour = @intCast(total_secs / 3600),
        .wMinute = @intCast((total_secs % 3600) / 60),
        .wSecond = @intCast(total_secs % 60),
        .wMilliseconds = 0,
    };
    return 1;
}

// IErrorInfo & ICreateErrorInfo
pub const IErrorInfoVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetGUID: *const fn (*anyopaque, ?*Guid) callconv(win_cc) i32,
    GetSource: *const fn (*anyopaque, ?*?BSTR) callconv(win_cc) i32,
    GetDescription: *const fn (*anyopaque, ?*?BSTR) callconv(win_cc) i32,
    GetHelpFile: *const fn (*anyopaque, ?*?BSTR) callconv(win_cc) i32,
    GetHelpContext: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
};

pub const ICreateErrorInfoVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetGUID: *const fn (*anyopaque, ?*const Guid) callconv(win_cc) i32,
    SetSource: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    SetDescription: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    SetHelpFile: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    SetHelpContext: *const fn (*anyopaque, u32) callconv(win_cc) i32,
};

const ErrorInfoImpl = extern struct {
    vtbl_err: *const IErrorInfoVtbl,
    vtbl_create: *const ICreateErrorInfoVtbl,
    ref_count: u32,
    guid: Guid,
    source: ?BSTR,
    description: ?BSTR,
    help_file: ?BSTR,
    help_context: u32,
};

fn errFromCreate(p: *anyopaque) *ErrorInfoImpl {
    const addr = @intFromPtr(p) - @offsetOf(ErrorInfoImpl, "vtbl_create");
    return @ptrFromInt(addr);
}

fn errQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    const e: *ErrorInfoImpl = @ptrCast(@alignCast(self));
    if (id.eql(IID_IUnknown) or id.eql(IID_IErrorInfo)) {
        e.ref_count += 1;
        ppv.* = @ptrCast(&e.vtbl_err);
        return S_OK;
    }
    if (id.eql(IID_ICreateErrorInfo)) {
        e.ref_count += 1;
        ppv.* = @ptrCast(&e.vtbl_create);
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn errAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const e: *ErrorInfoImpl = @ptrCast(@alignCast(self));
    e.ref_count += 1;
    return e.ref_count;
}
fn errRelease(self: *anyopaque) callconv(win_cc) u32 {
    const e: *ErrorInfoImpl = @ptrCast(@alignCast(self));
    if (e.ref_count > 1) {
        e.ref_count -= 1;
        return e.ref_count;
    }
    sysFreeString(e.source);
    sysFreeString(e.description);
    sysFreeString(e.help_file);
    heapFree(self);
    return 0;
}
fn errGetGUID(self: *anyopaque, pguid: ?*Guid) callconv(win_cc) i32 {
    const out = pguid orelse return E_POINTER;
    const e: *ErrorInfoImpl = @ptrCast(@alignCast(self));
    out.* = e.guid;
    return S_OK;
}
fn errGetSource(self: *anyopaque, pbstr: ?*?BSTR) callconv(win_cc) i32 {
    const out = pbstr orelse return E_POINTER;
    const e: *ErrorInfoImpl = @ptrCast(@alignCast(self));
    out.* = if (e.source) |s| sysAllocStringLen(s, sysStringLen(s)) else null;
    return S_OK;
}
fn errGetDescription(self: *anyopaque, pbstr: ?*?BSTR) callconv(win_cc) i32 {
    const out = pbstr orelse return E_POINTER;
    const e: *ErrorInfoImpl = @ptrCast(@alignCast(self));
    out.* = if (e.description) |s| sysAllocStringLen(s, sysStringLen(s)) else null;
    return S_OK;
}
fn errGetHelpFile(self: *anyopaque, pbstr: ?*?BSTR) callconv(win_cc) i32 {
    const out = pbstr orelse return E_POINTER;
    const e: *ErrorInfoImpl = @ptrCast(@alignCast(self));
    out.* = if (e.help_file) |s| sysAllocStringLen(s, sysStringLen(s)) else null;
    return S_OK;
}
fn errGetHelpContext(self: *anyopaque, pdw: ?*u32) callconv(win_cc) i32 {
    const out = pdw orelse return E_POINTER;
    const e: *ErrorInfoImpl = @ptrCast(@alignCast(self));
    out.* = e.help_context;
    return S_OK;
}

fn cerrQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    return errQI(errFromCreate(self), riid, ppv);
}
fn cerrAddRef(self: *anyopaque) callconv(win_cc) u32 {
    return errAddRef(errFromCreate(self));
}
fn cerrRelease(self: *anyopaque) callconv(win_cc) u32 {
    return errRelease(errFromCreate(self));
}
fn cerrSetGUID(self: *anyopaque, rguid: ?*const Guid) callconv(win_cc) i32 {
    const g = rguid orelse return E_INVALIDARG;
    errFromCreate(self).guid = g.*;
    return S_OK;
}
fn cerrSetSource(self: *anyopaque, sz: ?[*:0]const u16) callconv(win_cc) i32 {
    const e = errFromCreate(self);
    sysFreeString(e.source);
    e.source = sysAllocString(sz);
    return S_OK;
}
fn cerrSetDescription(self: *anyopaque, sz: ?[*:0]const u16) callconv(win_cc) i32 {
    const e = errFromCreate(self);
    sysFreeString(e.description);
    e.description = sysAllocString(sz);
    return S_OK;
}
fn cerrSetHelpFile(self: *anyopaque, sz: ?[*:0]const u16) callconv(win_cc) i32 {
    const e = errFromCreate(self);
    sysFreeString(e.help_file);
    e.help_file = sysAllocString(sz);
    return S_OK;
}
fn cerrSetHelpContext(self: *anyopaque, ctx: u32) callconv(win_cc) i32 {
    errFromCreate(self).help_context = ctx;
    return S_OK;
}

const g_err_vtbl = IErrorInfoVtbl{
    .QueryInterface = errQI,
    .AddRef = errAddRef,
    .Release = errRelease,
    .GetGUID = errGetGUID,
    .GetSource = errGetSource,
    .GetDescription = errGetDescription,
    .GetHelpFile = errGetHelpFile,
    .GetHelpContext = errGetHelpContext,
};

const g_cerr_vtbl = ICreateErrorInfoVtbl{
    .QueryInterface = cerrQI,
    .AddRef = cerrAddRef,
    .Release = cerrRelease,
    .SetGUID = cerrSetGUID,
    .SetSource = cerrSetSource,
    .SetDescription = cerrSetDescription,
    .SetHelpFile = cerrSetHelpFile,
    .SetHelpContext = cerrSetHelpContext,
};

var g_err_lock: SpinLock = .{};
var g_cur_err_info: ?*anyopaque = null;

pub fn createErrorInfo(pperrinfo: ?*?*anyopaque) i32 {
    const out = pperrinfo orelse return E_INVALIDARG;
    out.* = null;
    const mem = heapAlloc(@sizeOf(ErrorInfoImpl)) orelse return E_OUTOFMEMORY;
    const e: *ErrorInfoImpl = @ptrCast(@alignCast(mem));
    e.* = .{
        .vtbl_err = &g_err_vtbl,
        .vtbl_create = &g_cerr_vtbl,
        .ref_count = 1,
        .guid = GUID_NULL,
        .source = null,
        .description = null,
        .help_file = null,
        .help_context = 0,
    };
    out.* = @ptrCast(&e.vtbl_create);
    return S_OK;
}

pub fn setErrorInfo(dw_reserved: u32, perrinfo: ?*anyopaque) i32 {
    if (dw_reserved != 0) return E_INVALIDARG;
    g_err_lock.lock();
    const old = g_cur_err_info;
    if (perrinfo) |n| _ = unkAddRef(n);
    g_cur_err_info = perrinfo;
    g_err_lock.unlock();
    if (old) |o| _ = unkRelease(o);
    return S_OK;
}

pub fn getErrorInfo(dw_reserved: u32, pperrinfo: ?*?*anyopaque) i32 {
    const out = pperrinfo orelse return E_INVALIDARG;
    out.* = null;
    if (dw_reserved != 0) return E_INVALIDARG;
    g_err_lock.lock();
    const cur = g_cur_err_info;
    g_cur_err_info = null;
    g_err_lock.unlock();
    if (cur) |c| {
        out.* = c;
        return S_OK;
    }
    return S_FALSE;
}

// TypeLib Registry & Picture / Font Helpers
const MAX_TYPELIBS: usize = 16;
const TypeLibSlot = struct {
    in_use: bool = false,
    libid: Guid = GUID_NULL,
    ver_major: u16 = 0,
    ver_minor: u16 = 0,
    path: [128]u16 = @splat(0),
    tlib: ?*anyopaque = null,
};
var g_tlib_lock: SpinLock = .{};
var g_tlibs: [MAX_TYPELIBS]TypeLibSlot = @splat(.{});

const SimpleTypeLib = extern struct {
    lpVtbl: *const IUnknownVtbl,
    ref_count: u32,
    libid: Guid,
};

const g_typelib_vtbl = IUnknownVtbl{
    .QueryInterface = simpleRefQI(IID_ITypeLib),
    .AddRef = simpleRefAddRef,
    .Release = simpleRefRelease,
};

pub fn loadTypeLibEx(sz_file: ?[*:0]const u16, _: u32, pptlib: ?*?*anyopaque) i32 {
    const out = pptlib orelse return E_INVALIDARG;
    out.* = null;
    const f = sz_file orelse return E_INVALIDARG;
    if (lenW(f) == 0) return TYPE_E_CANTLOADLIBRARY;

    g_tlib_lock.lock();
    for (&g_tlibs) |*slot| {
        if (slot.in_use and eqlNameW(&slot.path, f)) {
            if (slot.tlib) |t| {
                _ = unkAddRef(t);
                out.* = t;
                g_tlib_lock.unlock();
                return S_OK;
            }
        }
    }
    g_tlib_lock.unlock();
    return TYPE_E_CANTLOADLIBRARY;
}

pub fn registerTypeLib(ptlib: ?*anyopaque, sz_full_path: ?[*:0]const u16, _: ?[*:0]const u16) i32 {
    const tlib = ptlib orelse return E_INVALIDARG;
    g_tlib_lock.lock();
    defer g_tlib_lock.unlock();
    for (&g_tlibs) |*slot| {
        if (!slot.in_use) {
            slot.in_use = true;
            slot.tlib = tlib;
            _ = unkAddRef(tlib);
            copyNameW(&slot.path, sz_full_path);
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn loadRegTypeLib(rguid: ?*const Guid, w_ver_major: u16, w_ver_minor: u16, _: u32, pptlib: ?*?*anyopaque) i32 {
    const out = pptlib orelse return E_INVALIDARG;
    out.* = null;
    const g = rguid orelse return E_INVALIDARG;
    g_tlib_lock.lock();
    defer g_tlib_lock.unlock();
    for (&g_tlibs) |*slot| {
        if (slot.in_use and slot.libid.eql(g.*) and slot.ver_major == w_ver_major and slot.ver_minor >= w_ver_minor) {
            if (slot.tlib) |t| {
                _ = unkAddRef(t);
                out.* = t;
                return S_OK;
            }
        }
    }
    return TYPE_E_LIBNOTREGISTERED;
}

// OLE Picture / Font objects
pub const PICTDESC = extern struct {
    cbSizeofstruct: u32 = 0,
    picType: u32 = 0,
    handle: usize = 0,
    extra1: usize = 0,
    extra2: usize = 0,
};

pub const FONTDESC = extern struct {
    cbSizeofstruct: u32 = 0,
    lpstrName: ?[*:0]const u16 = null,
    cySize: i64 = 0,
    sWeight: i16 = 0,
    sCharset: i16 = 0,
    fItalic: i32 = 0,
    fUnderline: i32 = 0,
    fStrikethrough: i32 = 0,
};

const OlePictureImpl = extern struct {
    lpVtbl: *const IUnknownVtbl,
    ref_count: u32,
    pic_type: u32,
    handle: usize,
};

const g_picture_vtbl = IUnknownVtbl{
    .QueryInterface = simpleRefQI(IID_IPicture),
    .AddRef = simpleRefAddRef,
    .Release = simpleRefRelease,
};

const OleFontImpl = extern struct {
    lpVtbl: *const IUnknownVtbl,
    ref_count: u32,
    size_cy: i64,
    weight: i16,
    name: [32]u16,
};

const g_font_vtbl = IUnknownVtbl{
    .QueryInterface = simpleRefQI(IID_IFont),
    .AddRef = simpleRefAddRef,
    .Release = simpleRefRelease,
};

pub fn oleCreatePictureIndirect(lp_pict: ?*const PICTDESC, riid: ?*const Guid, _: i32, lplpv_obj: ?*?*anyopaque) i32 {
    const out = lplpv_obj orelse return E_POINTER;
    out.* = null;
    const iid = riid orelse return E_INVALIDARG;
    const mem = heapAlloc(@sizeOf(OlePictureImpl)) orelse return E_OUTOFMEMORY;
    const p: *OlePictureImpl = @ptrCast(@alignCast(mem));
    p.* = .{
        .lpVtbl = &g_picture_vtbl,
        .ref_count = 1,
        .pic_type = if (lp_pict) |d| d.picType else 0,
        .handle = if (lp_pict) |d| d.handle else 0,
    };
    const hr = unkQueryInterface(p, iid, out);
    _ = unkRelease(p);
    return hr;
}

pub fn oleCreateFontIndirect(lp_font: ?*const FONTDESC, riid: ?*const Guid, lplpv_obj: ?*?*anyopaque) i32 {
    const out = lplpv_obj orelse return E_POINTER;
    out.* = null;
    const iid = riid orelse return E_INVALIDARG;
    const mem = heapAlloc(@sizeOf(OleFontImpl)) orelse return E_OUTOFMEMORY;
    const f: *OleFontImpl = @ptrCast(@alignCast(mem));
    f.* = .{
        .lpVtbl = &g_font_vtbl,
        .ref_count = 1,
        .size_cy = if (lp_font) |d| d.cySize else 80000,
        .weight = if (lp_font) |d| d.sWeight else 400,
        .name = @splat(0),
    };
    if (lp_font) |d| copyNameW(&f.name, d.lpstrName);
    const hr = unkQueryInterface(f, iid, out);
    _ = unkRelease(f);
    return hr;
}

pub fn oleLoadPicture(pstm: ?*anyopaque, _: i32, _: i32, riid: ?*const Guid, lplpv_obj: ?*?*anyopaque) i32 {
    if (pstm == null) return E_POINTER;
    const desc = PICTDESC{ .cbSizeofstruct = @sizeOf(PICTDESC), .picType = 1, .handle = 0 };
    return oleCreatePictureIndirect(&desc, riid, 1, lplpv_obj);
}

pub fn oleTranslateColor(clr: u32, _: usize, pcolorref: ?*u32) i32 {
    const out = pcolorref orelse return E_POINTER;
    if ((clr & 0x80000000) != 0) {
        // System color index -> return standard RGB fallback
        const idx = clr & 0xFF;
        out.* = switch (idx) {
            5 => 0x00FFFFFF, // COLOR_WINDOW
            8 => 0x00000000, // COLOR_WINDOWTEXT
            15 => 0x00F0F0F0, // COLOR_BTNFACE
            else => 0x00C0C0C0,
        };
    } else {
        out.* = clr & 0x00FFFFFF;
    }
    return S_OK;
}

// ============================================================================
// 8. RPC & UUID Runtime (rpcrt4)
// ============================================================================

pub fn uuidToStringA(uuid: ?*const Guid, out_str: ?*?[*]u8) i32 {
    const out = out_str orelse return RPC_S_INVALID_ARG;
    out.* = null;
    const g = if (uuid) |u| u.* else GUID_NULL;
    const mem = heapAlloc(37) orelse return RPC_S_OUT_OF_MEMORY;
    var tmp: [38]u8 = undefined;
    const n = formatGuidAscii(&g, &tmp, false, false);
    @memcpy(mem[0..n], tmp[0..n]);
    mem[n] = 0;
    out.* = mem;
    return RPC_S_OK;
}

pub fn uuidToStringW(uuid: ?*const Guid, out_str: ?*?[*]u16) i32 {
    const out = out_str orelse return RPC_S_INVALID_ARG;
    out.* = null;
    const g = if (uuid) |u| u.* else GUID_NULL;
    const mem = heapAlloc(37 * @sizeOf(u16)) orelse return RPC_S_OUT_OF_MEMORY;
    const wptr: [*]u16 = @ptrCast(@alignCast(mem));
    var tmp: [38]u8 = undefined;
    const n = formatGuidAscii(&g, &tmp, false, false);
    for (0..n) |i| wptr[i] = tmp[i];
    wptr[n] = 0;
    out.* = wptr;
    return RPC_S_OK;
}

pub fn uuidFromStringA(str: ?[*:0]const u8, uuid: ?*Guid) i32 {
    const out = uuid orelse return RPC_S_INVALID_ARG;
    const s = str orelse {
        out.* = GUID_NULL;
        return RPC_S_OK;
    };
    const n = lenA(s);
    if (n == 0) {
        out.* = GUID_NULL;
        return RPC_S_OK;
    }
    if (parseGuidSliceA(s[0..n], false)) |g| {
        out.* = g;
        return RPC_S_OK;
    }
    return RPC_S_INVALID_STRING_UUID;
}

pub fn uuidFromStringW(str: ?[*:0]const u16, uuid: ?*Guid) i32 {
    const out = uuid orelse return RPC_S_INVALID_ARG;
    const s = str orelse {
        out.* = GUID_NULL;
        return RPC_S_OK;
    };
    const n = lenW(s);
    if (n == 0) {
        out.* = GUID_NULL;
        return RPC_S_OK;
    }
    if (parseGuidSliceW(s[0..n], false)) |g| {
        out.* = g;
        return RPC_S_OK;
    }
    return RPC_S_INVALID_STRING_UUID;
}

pub fn rpcStringFreeA(pstr: ?*?[*]u8) i32 {
    const slot = pstr orelse return RPC_S_INVALID_ARG;
    if (slot.*) |p| {
        heapFree(@ptrCast(p));
        slot.* = null;
    }
    return RPC_S_OK;
}

pub fn rpcStringFreeW(pstr: ?*?[*]u16) i32 {
    const slot = pstr orelse return RPC_S_INVALID_ARG;
    if (slot.*) |p| {
        heapFree(@ptrCast(p));
        slot.* = null;
    }
    return RPC_S_OK;
}

fn allocRpcStrA(s: []const u8) ?[*]u8 {
    const mem = heapAlloc(s.len + 1) orelse return null;
    if (s.len > 0) @memcpy(mem[0..s.len], s);
    mem[s.len] = 0;
    return mem;
}

fn allocRpcStrWFromAscii(s: []const u8) ?[*]u16 {
    const mem = heapAlloc((s.len + 1) * @sizeOf(u16)) orelse return null;
    const w: [*]u16 = @ptrCast(@alignCast(mem));
    for (0..s.len) |i| w[i] = s[i];
    w[s.len] = 0;
    return w;
}

// String binding format: [ObjUuid@]Protseq:[NetworkAddr][[Endpoint[,Options]]]
pub fn rpcStringBindingComposeA(
    obj_uuid: ?[*:0]const u8,
    protseq: ?[*:0]const u8,
    net_addr: ?[*:0]const u8,
    endpoint: ?[*:0]const u8,
    options: ?[*:0]const u8,
    out_binding: ?*?[*]u8,
) i32 {
    const out = out_binding orelse return RPC_S_INVALID_ARG;
    out.* = null;
    var buf: [512]u8 = undefined;
    var idx: usize = 0;

    const append = struct {
        fn put(b: []u8, pos: *usize, src: []const u8) bool {
            if (pos.* + src.len >= b.len) return false;
            @memcpy(b[pos.* .. pos.* + src.len], src);
            pos.* += src.len;
            return true;
        }
    }.put;

    if (obj_uuid) |u| {
        const n = lenA(u);
        if (n > 0) {
            if (!append(&buf, &idx, u[0..n]) or !append(&buf, &idx, "@")) return RPC_S_OUT_OF_MEMORY;
        }
    }
    if (protseq) |p| {
        const n = lenA(p);
        if (n > 0) {
            if (!append(&buf, &idx, p[0..n]) or !append(&buf, &idx, ":")) return RPC_S_OUT_OF_MEMORY;
        }
    }
    if (net_addr) |a| {
        const n = lenA(a);
        if (n > 0) {
            if (!append(&buf, &idx, a[0..n])) return RPC_S_OUT_OF_MEMORY;
        }
    }
    const ep_len = lenA(endpoint);
    const opt_len = lenA(options);
    if (ep_len > 0 or opt_len > 0) {
        if (!append(&buf, &idx, "[")) return RPC_S_OUT_OF_MEMORY;
        if (ep_len > 0) {
            if (!append(&buf, &idx, endpoint.?[0..ep_len])) return RPC_S_OUT_OF_MEMORY;
        }
        if (opt_len > 0) {
            if (ep_len > 0) {
                if (!append(&buf, &idx, ",")) return RPC_S_OUT_OF_MEMORY;
            }
            if (!append(&buf, &idx, options.?[0..opt_len])) return RPC_S_OUT_OF_MEMORY;
        }
        if (!append(&buf, &idx, "]")) return RPC_S_OUT_OF_MEMORY;
    }

    out.* = allocRpcStrA(buf[0..idx]) orelse return RPC_S_OUT_OF_MEMORY;
    return RPC_S_OK;
}

pub fn rpcStringBindingComposeW(
    obj_uuid: ?[*:0]const u16,
    protseq: ?[*:0]const u16,
    net_addr: ?[*:0]const u16,
    endpoint: ?[*:0]const u16,
    options: ?[*:0]const u16,
    out_binding: ?*?[*]u16,
) i32 {
    const out = out_binding orelse return RPC_S_INVALID_ARG;
    out.* = null;
    var a_uuid: [64]u8 = @splat(0);
    var a_prot: [64]u8 = @splat(0);
    var a_addr: [128]u8 = @splat(0);
    var a_ep: [128]u8 = @splat(0);
    var a_opt: [128]u8 = @splat(0);

    const p_uuid: ?[*:0]const u8 = if (obj_uuid) |w| blk: {
        _ = utf16ToAscii(w[0..lenW(w)], &a_uuid);
        break :blk @ptrCast(&a_uuid[0]);
    } else null;
    const p_prot: ?[*:0]const u8 = if (protseq) |w| blk: {
        _ = utf16ToAscii(w[0..lenW(w)], &a_prot);
        break :blk @ptrCast(&a_prot[0]);
    } else null;
    const p_addr: ?[*:0]const u8 = if (net_addr) |w| blk: {
        _ = utf16ToAscii(w[0..lenW(w)], &a_addr);
        break :blk @ptrCast(&a_addr[0]);
    } else null;
    const p_ep: ?[*:0]const u8 = if (endpoint) |w| blk: {
        _ = utf16ToAscii(w[0..lenW(w)], &a_ep);
        break :blk @ptrCast(&a_ep[0]);
    } else null;
    const p_opt: ?[*:0]const u8 = if (options) |w| blk: {
        _ = utf16ToAscii(w[0..lenW(w)], &a_opt);
        break :blk @ptrCast(&a_opt[0]);
    } else null;

    var tmp_a: ?[*]u8 = null;
    const st = rpcStringBindingComposeA(p_uuid, p_prot, p_addr, p_ep, p_opt, &tmp_a);
    if (st != RPC_S_OK) return st;
    defer _ = rpcStringFreeA(&tmp_a);

    const res_a = tmp_a.?;
    const n = lenA(@ptrCast(res_a));
    out.* = allocRpcStrWFromAscii(res_a[0..n]) orelse return RPC_S_OUT_OF_MEMORY;
    return RPC_S_OK;
}

pub fn rpcStringBindingParseA(
    binding_str: ?[*:0]const u8,
    obj_uuid: ?*?[*]u8,
    protseq: ?*?[*]u8,
    net_addr: ?*?[*]u8,
    endpoint: ?*?[*]u8,
    options: ?*?[*]u8,
) i32 {
    const raw_ptr = binding_str orelse return RPC_S_INVALID_STRING_BINDING;
    var s = raw_ptr[0..lenA(raw_ptr)];
    if (s.len == 0) return RPC_S_INVALID_STRING_BINDING;

    var uuid_s: []const u8 = "";
    var prot_s: []const u8 = "";
    var addr_s: []const u8 = "";
    var ep_s: []const u8 = "";
    var opt_s: []const u8 = "";

    if (std.mem.indexOfScalar(u8, s, '@')) |at| {
        uuid_s = s[0..at];
        s = s[at + 1 ..];
    }
    if (std.mem.indexOfScalar(u8, s, ':')) |colon| {
        prot_s = s[0..colon];
        s = s[colon + 1 ..];
    } else {
        return RPC_S_INVALID_STRING_BINDING;
    }
    if (std.mem.indexOfScalar(u8, s, '[')) |lb| {
        addr_s = s[0..lb];
        const rest = s[lb + 1 ..];
        const rb = std.mem.indexOfScalar(u8, rest, ']') orelse return RPC_S_INVALID_STRING_BINDING;
        const inner = rest[0..rb];
        if (std.mem.indexOfScalar(u8, inner, ',')) |comma| {
            ep_s = inner[0..comma];
            opt_s = inner[comma + 1 ..];
        } else {
            ep_s = inner;
        }
    } else {
        addr_s = s;
    }

    if (obj_uuid) |o| o.* = allocRpcStrA(uuid_s) orelse return RPC_S_OUT_OF_MEMORY;
    if (protseq) |o| o.* = allocRpcStrA(prot_s) orelse return RPC_S_OUT_OF_MEMORY;
    if (net_addr) |o| o.* = allocRpcStrA(addr_s) orelse return RPC_S_OUT_OF_MEMORY;
    if (endpoint) |o| o.* = allocRpcStrA(ep_s) orelse return RPC_S_OUT_OF_MEMORY;
    if (options) |o| o.* = allocRpcStrA(opt_s) orelse return RPC_S_OUT_OF_MEMORY;
    return RPC_S_OK;
}

pub fn rpcStringBindingParseW(
    binding_str: ?[*:0]const u16,
    obj_uuid: ?*?[*]u16,
    protseq: ?*?[*]u16,
    net_addr: ?*?[*]u16,
    endpoint: ?*?[*]u16,
    options: ?*?[*]u16,
) i32 {
    const raw_w = binding_str orelse return RPC_S_INVALID_STRING_BINDING;
    var abuf: [512]u8 = @splat(0);
    _ = utf16ToAscii(raw_w[0..lenW(raw_w)], &abuf);

    var u_a: ?[*]u8 = null;
    var p_a: ?[*]u8 = null;
    var a_a: ?[*]u8 = null;
    var e_a: ?[*]u8 = null;
    var o_a: ?[*]u8 = null;
    const st = rpcStringBindingParseA(@ptrCast(&abuf[0]), &u_a, &p_a, &a_a, &e_a, &o_a);
    if (st != RPC_S_OK) return st;
    defer {
        _ = rpcStringFreeA(&u_a);
        _ = rpcStringFreeA(&p_a);
        _ = rpcStringFreeA(&a_a);
        _ = rpcStringFreeA(&e_a);
        _ = rpcStringFreeA(&o_a);
    }

    if (obj_uuid) |out| out.* = allocRpcStrWFromAscii(u_a.?[0..lenA(@ptrCast(u_a.?))]) orelse return RPC_S_OUT_OF_MEMORY;
    if (protseq) |out| out.* = allocRpcStrWFromAscii(p_a.?[0..lenA(@ptrCast(p_a.?))]) orelse return RPC_S_OUT_OF_MEMORY;
    if (net_addr) |out| out.* = allocRpcStrWFromAscii(a_a.?[0..lenA(@ptrCast(a_a.?))]) orelse return RPC_S_OUT_OF_MEMORY;
    if (endpoint) |out| out.* = allocRpcStrWFromAscii(e_a.?[0..lenA(@ptrCast(e_a.?))]) orelse return RPC_S_OUT_OF_MEMORY;
    if (options) |out| out.* = allocRpcStrWFromAscii(o_a.?[0..lenA(@ptrCast(o_a.?))]) orelse return RPC_S_OUT_OF_MEMORY;
    return RPC_S_OK;
}

// RPC Binding & Server Registry
const RPC_BINDING_MAGIC: u32 = 0x52504342; // 'RPCB'
const RpcBindingImpl = extern struct {
    magic: u32,
    obj_uuid: Guid,
    authn_level: u32,
    authn_svc: u32,
    protseq: [32]u8,
    net_addr: [64]u8,
    endpoint: [64]u8,
    server_princ: [64]u8,
};

pub fn rpcBindingFromStringBindingA(str: ?[*:0]const u8, out_binding: ?*?*anyopaque) i32 {
    const out = out_binding orelse return RPC_S_INVALID_ARG;
    out.* = null;
    var u_a: ?[*]u8 = null;
    var p_a: ?[*]u8 = null;
    var a_a: ?[*]u8 = null;
    var e_a: ?[*]u8 = null;
    var o_a: ?[*]u8 = null;
    const st = rpcStringBindingParseA(str, &u_a, &p_a, &a_a, &e_a, &o_a);
    if (st != RPC_S_OK) return st;
    defer {
        _ = rpcStringFreeA(&u_a);
        _ = rpcStringFreeA(&p_a);
        _ = rpcStringFreeA(&a_a);
        _ = rpcStringFreeA(&e_a);
        _ = rpcStringFreeA(&o_a);
    }

    const mem = heapAlloc(@sizeOf(RpcBindingImpl)) orelse return RPC_S_OUT_OF_MEMORY;
    const b: *RpcBindingImpl = @ptrCast(@alignCast(mem));
    b.* = .{
        .magic = RPC_BINDING_MAGIC,
        .obj_uuid = GUID_NULL,
        .authn_level = 0,
        .authn_svc = 0,
        .protseq = @splat(0),
        .net_addr = @splat(0),
        .endpoint = @splat(0),
        .server_princ = @splat(0),
    };
    if (u_a) |us| _ = uuidFromStringA(@ptrCast(us), &b.obj_uuid);
    copyAsciiBuf(&b.protseq, p_a);
    copyAsciiBuf(&b.net_addr, a_a);
    copyAsciiBuf(&b.endpoint, e_a);
    out.* = b;
    return RPC_S_OK;
}

pub fn rpcBindingFromStringBindingW(str: ?[*:0]const u16, out_binding: ?*?*anyopaque) i32 {
    const raw = str orelse return RPC_S_INVALID_STRING_BINDING;
    var abuf: [512]u8 = @splat(0);
    _ = utf16ToAscii(raw[0..lenW(raw)], &abuf);
    return rpcBindingFromStringBindingA(@ptrCast(&abuf[0]), out_binding);
}

fn copyAsciiBuf(dst: []u8, src: ?[*]const u8) void {
    @memset(dst, 0);
    const s = src orelse return;
    const n = @min(lenA(@ptrCast(s)), dst.len - 1);
    if (n > 0) @memcpy(dst[0..n], s[0..n]);
}

pub fn rpcBindingFree(binding: ?*?*anyopaque) i32 {
    const slot = binding orelse return RPC_S_INVALID_BINDING;
    const p = slot.* orelse return RPC_S_OK;
    const b: *const RpcBindingImpl = @ptrCast(@alignCast(p));
    if (b.magic != RPC_BINDING_MAGIC) return RPC_S_INVALID_BINDING;
    heapFree(p);
    slot.* = null;
    return RPC_S_OK;
}

pub fn rpcBindingSetAuthInfoA(binding: ?*anyopaque, princ: ?[*:0]const u8, level: u32, svc: u32, _: ?*anyopaque, _: u32) i32 {
    const p = binding orelse return RPC_S_INVALID_BINDING;
    const b: *RpcBindingImpl = @ptrCast(@alignCast(p));
    if (b.magic != RPC_BINDING_MAGIC) return RPC_S_INVALID_BINDING;
    b.authn_level = level;
    b.authn_svc = svc;
    copyAsciiBuf(&b.server_princ, if (princ) |sp| @ptrCast(sp) else null);
    return RPC_S_OK;
}

pub fn rpcBindingSetAuthInfoW(binding: ?*anyopaque, princ: ?[*:0]const u16, level: u32, svc: u32, auth_id: ?*anyopaque, authz: u32) i32 {
    var abuf: [64]u8 = @splat(0);
    const p_a: ?[*:0]const u8 = if (princ) |w| blk: {
        _ = utf16ToAscii(w[0..lenW(w)], &abuf);
        break :blk @ptrCast(&abuf[0]);
    } else null;
    return rpcBindingSetAuthInfoA(binding, p_a, level, svc, auth_id, authz);
}

pub fn rpcBindingToStringBindingA(binding: ?*anyopaque, out_str: ?*?[*]u8) i32 {
    const p = binding orelse return RPC_S_INVALID_BINDING;
    const b: *const RpcBindingImpl = @ptrCast(@alignCast(p));
    if (b.magic != RPC_BINDING_MAGIC) return RPC_S_INVALID_BINDING;
    var u_str: ?[*]u8 = null;
    if (!b.obj_uuid.isNil()) _ = uuidToStringA(&b.obj_uuid, &u_str);
    defer _ = rpcStringFreeA(&u_str);
    return rpcStringBindingComposeA(
        if (u_str) |u| @ptrCast(u) else null,
        @ptrCast(&b.protseq[0]),
        @ptrCast(&b.net_addr[0]),
        @ptrCast(&b.endpoint[0]),
        null,
        out_str,
    );
}

const MAX_RPC_IFS: usize = 32;
const RpcIfSlot = struct {
    in_use: bool = false,
    if_spec: ?*const anyopaque = null,
    flags: u32 = 0,
};
const MAX_RPC_EPS: usize = 16;
const RpcEpSlot = struct {
    in_use: bool = false,
    protseq: [32]u8 = @splat(0),
    endpoint: [64]u8 = @splat(0),
};

var g_rpc_lock: SpinLock = .{};
var g_rpc_ifs: [MAX_RPC_IFS]RpcIfSlot = @splat(.{});
var g_rpc_eps: [MAX_RPC_EPS]RpcEpSlot = @splat(.{});
var g_rpc_listening: bool = false;

pub fn rpcServerRegisterIf(if_spec: ?*const anyopaque, _: ?*const Guid, _: ?*anyopaque, flags: u32) i32 {
    const spec = if_spec orelse return RPC_S_INVALID_ARG;
    g_rpc_lock.lock();
    defer g_rpc_lock.unlock();
    for (&g_rpc_ifs) |*slot| {
        if (slot.in_use and slot.if_spec == spec) return RPC_S_TYPE_ALREADY_REGISTERED;
    }
    for (&g_rpc_ifs) |*slot| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .if_spec = spec, .flags = flags };
            return RPC_S_OK;
        }
    }
    return RPC_S_OUT_OF_RESOURCES;
}

pub fn rpcServerUnregisterIf(if_spec: ?*const anyopaque, _: ?*const Guid, _: u32) i32 {
    g_rpc_lock.lock();
    defer g_rpc_lock.unlock();
    if (if_spec == null) {
        for (&g_rpc_ifs) |*slot| slot.* = .{};
        return RPC_S_OK;
    }
    for (&g_rpc_ifs) |*slot| {
        if (slot.in_use and slot.if_spec == if_spec) {
            slot.* = .{};
            return RPC_S_OK;
        }
    }
    return RPC_S_UNKNOWN_IF;
}

pub fn rpcServerUseProtseqEpA(protseq: ?[*:0]const u8, _: u32, endpoint: ?[*:0]const u8, _: ?*anyopaque) i32 {
    const ps = protseq orelse return RPC_S_INVALID_RPC_PROTSEQ;
    if (lenA(ps) == 0) return RPC_S_INVALID_RPC_PROTSEQ;
    g_rpc_lock.lock();
    defer g_rpc_lock.unlock();
    for (&g_rpc_eps) |*slot| {
        if (!slot.in_use) {
            slot.in_use = true;
            copyAsciiBuf(&slot.protseq, @ptrCast(ps));
            copyAsciiBuf(&slot.endpoint, if (endpoint) |e| @ptrCast(e) else null);
            return RPC_S_OK;
        }
    }
    return RPC_S_OUT_OF_RESOURCES;
}

pub fn rpcServerUseProtseqEpW(protseq: ?[*:0]const u16, max_calls: u32, endpoint: ?[*:0]const u16, sec_desc: ?*anyopaque) i32 {
    const ps = protseq orelse return RPC_S_INVALID_RPC_PROTSEQ;
    var a_ps: [32]u8 = @splat(0);
    var a_ep: [64]u8 = @splat(0);
    _ = utf16ToAscii(ps[0..lenW(ps)], &a_ps);
    const p_ep: ?[*:0]const u8 = if (endpoint) |e| blk: {
        _ = utf16ToAscii(e[0..lenW(e)], &a_ep);
        break :blk @ptrCast(&a_ep[0]);
    } else null;
    return rpcServerUseProtseqEpA(@ptrCast(&a_ps[0]), max_calls, p_ep, sec_desc);
}

pub fn rpcServerListen(_: u32, _: u32, dont_wait: u32) i32 {
    _ = dont_wait;
    g_rpc_lock.lock();
    defer g_rpc_lock.unlock();
    if (g_rpc_listening) return RPC_S_ALREADY_LISTENING;
    g_rpc_listening = true;
    return RPC_S_OK;
}

pub fn rpcMgmtStopServerListening(_: ?*anyopaque) i32 {
    g_rpc_lock.lock();
    defer g_rpc_lock.unlock();
    g_rpc_listening = false;
    return RPC_S_OK;
}

pub fn rpcMgmtWaitServerListen() i32 {
    g_rpc_lock.lock();
    defer g_rpc_lock.unlock();
    if (!g_rpc_listening) return RPC_S_NOT_LISTENING;
    g_rpc_listening = false;
    return RPC_S_OK;
}

pub fn rpcMgmtIsServerListening(_: ?*anyopaque) i32 {
    g_rpc_lock.lock();
    defer g_rpc_lock.unlock();
    return if (g_rpc_listening) RPC_S_OK else RPC_S_NOT_LISTENING;
}

pub fn iRpcMapWin32Status(status: i32) i32 {
    return switch (status) {
        0 => RPC_S_OK,
        @as(i32, @bitCast(@as(u32, 0xC0000017))) => RPC_S_OUT_OF_MEMORY,
        @as(i32, @bitCast(@as(u32, 0xC000000D))) => RPC_S_INVALID_ARG,
        @as(i32, @bitCast(@as(u32, 0xC0000022))) => 5, // ERROR_ACCESS_DENIED
        else => status,
    };
}

// ============================================================================
// 9. Property System (propsys): PROPVARIANT, PROPERTYKEY & IPropertyStore
// ============================================================================

pub const PROPERTYKEY = extern struct {
    fmtid: Guid = GUID_NULL,
    pid: u32 = 0,

    pub fn eql(a: PROPERTYKEY, b: PROPERTYKEY) bool {
        return a.pid == b.pid and a.fmtid.eql(b.fmtid);
    }
};

pub const BLOB = extern struct {
    cbSize: u32 = 0,
    pBlobData: ?[*]u8 = null,
};

pub const CALPWSTR = extern struct {
    cElems: u32 = 0,
    pElems: ?[*]?[*:0]u16 = null,
};

pub const PropVariantData = extern union {
    cVal: i8,
    bVal: u8,
    iVal: i16,
    uiVal: u16,
    lVal: i32,
    ulVal: u32,
    hVal: i64,
    uhVal: u64,
    fltVal: f32,
    dblVal: f64,
    boolVal: i16,
    scode: i32,
    filetime: FILETIME,
    puuid: ?*Guid,
    pszVal: ?[*:0]u8,
    pwszVal: ?[*:0]u16,
    bstrVal: ?BSTR,
    blob: BLOB,
    calpwstr: CALPWSTR,
    punkVal: ?*anyopaque,
    pdispVal: ?*anyopaque,
    parray: ?*SAFEARRAY,
};

pub const PROPVARIANT = extern struct {
    vt: u16 = VT_EMPTY,
    wReserved1: u16 = 0,
    wReserved2: u16 = 0,
    wReserved3: u16 = 0,
    data: PropVariantData = .{ .hVal = 0 },
};

pub fn propVariantInit(pvar: ?*PROPVARIANT) void {
    const v = pvar orelse return;
    v.* = .{};
}

pub fn propVariantClear(pvar: ?*PROPVARIANT) i32 {
    const v = pvar orelse return E_INVALIDARG;
    switch (v.vt) {
        VT_LPSTR => {
            if (v.data.pszVal) |p| coTaskMemFree(@ptrCast(p));
        },
        VT_LPWSTR => {
            if (v.data.pwszVal) |p| coTaskMemFree(@ptrCast(p));
        },
        VT_BSTR => sysFreeString(v.data.bstrVal),
        VT_CLSID => {
            if (v.data.puuid) |p| coTaskMemFree(@ptrCast(p));
        },
        VT_BLOB => {
            if (v.data.blob.pBlobData) |p| coTaskMemFree(@ptrCast(p));
        },
        VT_UNKNOWN => _ = unkRelease(v.data.punkVal),
        VT_DISPATCH => _ = unkRelease(v.data.pdispVal),
        VT_VECTOR | VT_LPWSTR => {
            if (v.data.calpwstr.pElems) |elems| {
                for (0..v.data.calpwstr.cElems) |i| {
                    if (elems[i]) |s| coTaskMemFree(@ptrCast(s));
                }
                coTaskMemFree(@ptrCast(elems));
            }
        },
        else => {
            if ((v.vt & VT_ARRAY) != 0) {
                _ = safeArrayDestroy(v.data.parray);
            }
        },
    }
    v.* = .{};
    return S_OK;
}

fn dupCoTaskStrW(src: ?[*:0]const u16) ?[*:0]u16 {
    const s = src orelse return null;
    const n = lenW(s);
    const mem = heapAlloc((n + 1) * @sizeOf(u16)) orelse return null;
    const w: [*]u16 = @ptrCast(@alignCast(mem));
    if (n > 0) @memcpy(w[0..n], s[0..n]);
    w[n] = 0;
    return @ptrCast(w);
}

fn dupCoTaskStrA(src: ?[*:0]const u8) ?[*:0]u8 {
    const s = src orelse return null;
    const n = lenA(s);
    const mem = heapAlloc(n + 1) orelse return null;
    if (n > 0) @memcpy(mem[0..n], s[0..n]);
    mem[n] = 0;
    return @ptrCast(mem);
}

pub fn propVariantCopy(pvar_dest: ?*PROPVARIANT, pvar_src: ?*const PROPVARIANT) i32 {
    const dst = pvar_dest orelse return E_INVALIDARG;
    const src = pvar_src orelse return E_INVALIDARG;
    if (dst == src) return S_OK;

    dst.* = src.*;
    switch (src.vt) {
        VT_LPWSTR => {
            if (src.data.pwszVal) |s| {
                dst.data.pwszVal = dupCoTaskStrW(s) orelse return E_OUTOFMEMORY;
            }
        },
        VT_LPSTR => {
            if (src.data.pszVal) |s| {
                dst.data.pszVal = dupCoTaskStrA(s) orelse return E_OUTOFMEMORY;
            }
        },
        VT_BSTR => {
            if (src.data.bstrVal) |b| {
                dst.data.bstrVal = sysAllocStringLen(b, sysStringLen(b)) orelse return E_OUTOFMEMORY;
            }
        },
        VT_CLSID => {
            if (src.data.puuid) |g| {
                const mem = heapAlloc(@sizeOf(Guid)) orelse return E_OUTOFMEMORY;
                const ng: *Guid = @ptrCast(@alignCast(mem));
                ng.* = g.*;
                dst.data.puuid = ng;
            }
        },
        VT_BLOB => {
            if (src.data.blob.cbSize > 0 and src.data.blob.pBlobData != null) {
                const mem = heapAlloc(src.data.blob.cbSize) orelse return E_OUTOFMEMORY;
                @memcpy(mem[0..src.data.blob.cbSize], src.data.blob.pBlobData.?[0..src.data.blob.cbSize]);
                dst.data.blob.pBlobData = mem;
            }
        },
        VT_UNKNOWN => _ = unkAddRef(src.data.punkVal),
        VT_DISPATCH => _ = unkAddRef(src.data.pdispVal),
        else => {},
    }
    return S_OK;
}

pub fn initPropVariantFromString(psz: ?[*:0]const u16, ppropvar: ?*PROPVARIANT) i32 {
    const pv = ppropvar orelse return E_POINTER;
    pv.* = .{};
    const s = psz orelse return E_INVALIDARG;
    const dup = dupCoTaskStrW(s) orelse return E_OUTOFMEMORY;
    pv.vt = VT_LPWSTR;
    pv.data.pwszVal = dup;
    return S_OK;
}

pub fn initPropVariantFromInt32(l_val: i32, ppropvar: ?*PROPVARIANT) i32 {
    const pv = ppropvar orelse return E_POINTER;
    pv.* = .{ .vt = VT_I4, .data = .{ .lVal = l_val } };
    return S_OK;
}

pub fn initPropVariantFromUInt32(ul_val: u32, ppropvar: ?*PROPVARIANT) i32 {
    const pv = ppropvar orelse return E_POINTER;
    pv.* = .{ .vt = VT_UI4, .data = .{ .ulVal = ul_val } };
    return S_OK;
}

pub fn initPropVariantFromInt64(ll_val: i64, ppropvar: ?*PROPVARIANT) i32 {
    const pv = ppropvar orelse return E_POINTER;
    pv.* = .{ .vt = VT_I8, .data = .{ .hVal = ll_val } };
    return S_OK;
}

pub fn initPropVariantFromUInt64(ull_val: u64, ppropvar: ?*PROPVARIANT) i32 {
    const pv = ppropvar orelse return E_POINTER;
    pv.* = .{ .vt = VT_UI8, .data = .{ .uhVal = ull_val } };
    return S_OK;
}

pub fn initPropVariantFromBoolean(f_val: i32, ppropvar: ?*PROPVARIANT) i32 {
    const pv = ppropvar orelse return E_POINTER;
    pv.* = .{ .vt = VT_BOOL, .data = .{ .boolVal = if (f_val != 0) VARIANT_TRUE else VARIANT_FALSE } };
    return S_OK;
}

pub fn initPropVariantFromBuffer(pv_in: ?*const anyopaque, cb: u32, ppropvar: ?*PROPVARIANT) i32 {
    const pv = ppropvar orelse return E_POINTER;
    pv.* = .{};
    if (cb > 0 and pv_in == null) return E_INVALIDARG;
    var dst_ptr: ?[*]u8 = null;
    if (cb > 0) {
        const mem = heapAlloc(cb) orelse return E_OUTOFMEMORY;
        const src: [*]const u8 = @ptrCast(pv_in.?);
        @memcpy(mem[0..cb], src[0..cb]);
        dst_ptr = mem;
    }
    pv.vt = VT_BLOB;
    pv.data.blob = .{ .cbSize = cb, .pBlobData = dst_ptr };
    return S_OK;
}

pub fn initPropVariantFromCLSID(clsid: ?*const Guid, ppropvar: ?*PROPVARIANT) i32 {
    const pv = ppropvar orelse return E_POINTER;
    const g = clsid orelse return E_INVALIDARG;
    pv.* = .{};
    const mem = heapAlloc(@sizeOf(Guid)) orelse return E_OUTOFMEMORY;
    const ng: *Guid = @ptrCast(@alignCast(mem));
    ng.* = g.*;
    pv.vt = VT_CLSID;
    pv.data.puuid = ng;
    return S_OK;
}

pub fn propVariantToInt64(pv: ?*const PROPVARIANT, pll_ret: ?*i64) i32 {
    const out = pll_ret orelse return E_POINTER;
    out.* = 0;
    const v = pv orelse return E_INVALIDARG;
    switch (v.vt) {
        VT_I1 => out.* = v.data.cVal,
        VT_UI1 => out.* = v.data.bVal,
        VT_I2 => out.* = v.data.iVal,
        VT_UI2 => out.* = v.data.uiVal,
        VT_I4, VT_INT, VT_ERROR => out.* = v.data.lVal,
        VT_UI4, VT_UINT => out.* = v.data.ulVal,
        VT_I8 => out.* = v.data.hVal,
        VT_UI8 => {
            if (v.data.uhVal > std.math.maxInt(i64)) return DISP_E_OVERFLOW;
            out.* = @intCast(v.data.uhVal);
        },
        VT_BOOL => out.* = if (v.data.boolVal != 0) 1 else 0,
        VT_R4 => out.* = @intFromFloat(@round(@as(f64, @floatCast(v.data.fltVal)))),
        VT_R8 => out.* = @intFromFloat(@round(v.data.dblVal)),
        VT_LPWSTR => {
            const s = v.data.pwszVal orelse return E_INVALIDARG;
            var abuf: [64]u8 = @splat(0);
            const n = utf16ToAscii(s[0..lenW(s)], &abuf);
            const t = std.mem.trim(u8, abuf[0..n], " \t\r\n");
            out.* = std.fmt.parseInt(i64, t, 10) catch return DISP_E_TYPEMISMATCH;
        },
        VT_BSTR => {
            const b = v.data.bstrVal orelse return E_INVALIDARG;
            var abuf: [64]u8 = @splat(0);
            const n = utf16ToAscii(b[0..sysStringLen(b)], &abuf);
            const t = std.mem.trim(u8, abuf[0..n], " \t\r\n");
            out.* = std.fmt.parseInt(i64, t, 10) catch return DISP_E_TYPEMISMATCH;
        },
        else => return E_INVALIDARG,
    }
    return S_OK;
}

pub fn propVariantToInt32(pv: ?*const PROPVARIANT, pl_ret: ?*i32) i32 {
    const out = pl_ret orelse return E_POINTER;
    out.* = 0;
    var v64: i64 = 0;
    const hr = propVariantToInt64(pv, &v64);
    if (hr != S_OK) return hr;
    if (v64 < std.math.minInt(i32) or v64 > std.math.maxInt(i32)) return DISP_E_OVERFLOW;
    out.* = @intCast(v64);
    return S_OK;
}

pub fn propVariantToUInt32(pv: ?*const PROPVARIANT, pul_ret: ?*u32) i32 {
    const out = pul_ret orelse return E_POINTER;
    out.* = 0;
    var v64: i64 = 0;
    const hr = propVariantToInt64(pv, &v64);
    if (hr != S_OK) return hr;
    if (v64 < 0 or v64 > std.math.maxInt(u32)) return DISP_E_OVERFLOW;
    out.* = @intCast(v64);
    return S_OK;
}

pub fn propVariantToBoolean(pv: ?*const PROPVARIANT, pf_ret: ?*i32) i32 {
    const out = pf_ret orelse return E_POINTER;
    out.* = 0;
    const v = pv orelse return E_INVALIDARG;
    switch (v.vt) {
        VT_BOOL => {
            out.* = if (v.data.boolVal != 0) 1 else 0;
            return S_OK;
        },
        VT_LPWSTR => {
            const s = v.data.pwszVal orelse return E_INVALIDARG;
            var b: i16 = 0;
            const hr = varBoolFromStr(s, 0, 0, &b);
            if (hr != S_OK) return hr;
            out.* = if (b != 0) 1 else 0;
            return S_OK;
        },
        VT_BSTR => {
            const s = v.data.bstrVal orelse return E_INVALIDARG;
            var b: i16 = 0;
            const hr = varBoolFromStr(@ptrCast(s), 0, 0, &b);
            if (hr != S_OK) return hr;
            out.* = if (b != 0) 1 else 0;
            return S_OK;
        },
        else => {
            var v64: i64 = 0;
            const hr = propVariantToInt64(pv, &v64);
            if (hr != S_OK) return hr;
            out.* = if (v64 != 0) 1 else 0;
            return S_OK;
        },
    }
}

pub fn propVariantToString(pv: ?*const PROPVARIANT, psz: ?[*]u16, cch: u32) i32 {
    const dst = psz orelse return E_POINTER;
    if (cch == 0) return E_INVALIDARG;
    dst[0] = 0;
    const v = pv orelse return E_INVALIDARG;
    switch (v.vt) {
        VT_EMPTY, VT_NULL => return S_OK,
        VT_LPWSTR => {
            const s = v.data.pwszVal orelse return S_OK;
            const n = lenW(s);
            const copy_n = @min(n, @as(usize, cch) - 1);
            if (copy_n > 0) @memcpy(dst[0..copy_n], s[0..copy_n]);
            dst[copy_n] = 0;
            return if (n >= cch) @bitCast(@as(u32, 0x8007007A)) else S_OK;
        },
        VT_BSTR => {
            const b = v.data.bstrVal orelse return S_OK;
            const n = sysStringLen(b);
            const copy_n = @min(@as(usize, n), @as(usize, cch) - 1);
            if (copy_n > 0) @memcpy(dst[0..copy_n], b[0..copy_n]);
            dst[copy_n] = 0;
            return if (n >= cch) @bitCast(@as(u32, 0x8007007A)) else S_OK;
        },
        VT_LPSTR => {
            const s = v.data.pszVal orelse return S_OK;
            _ = asciiToUtf16(s[0..lenA(s)], dst[0..cch]);
            return S_OK;
        },
        VT_BOOL => {
            const txt = if (v.data.boolVal != 0) "true" else "false";
            _ = asciiToUtf16(txt, dst[0..cch]);
            return S_OK;
        },
        VT_CLSID => {
            const g = v.data.puuid orelse return E_INVALIDARG;
            _ = stringFromGuid2(g, dst, @intCast(cch));
            return S_OK;
        },
        else => {
            var v64: i64 = 0;
            if (propVariantToInt64(v, &v64) == S_OK) {
                var buf: [40]u8 = undefined;
                const slice = std.fmt.bufPrint(&buf, "{d}", .{v64}) catch return E_FAIL;
                _ = asciiToUtf16(slice, dst[0..cch]);
                return S_OK;
            }
            return E_INVALIDARG;
        },
    }
}

pub fn propVariantToStringAlloc(pv: ?*const PROPVARIANT, ppsz_out: ?*?[*:0]u16) i32 {
    const out = ppsz_out orelse return E_POINTER;
    out.* = null;
    const v = pv orelse return E_INVALIDARG;
    if (v.vt == VT_LPWSTR) {
        out.* = dupCoTaskStrW(v.data.pwszVal orelse @ptrCast(&g_empty_wstr[0])) orelse return E_OUTOFMEMORY;
        return S_OK;
    }
    var tmp: [256]u16 = @splat(0);
    const hr = propVariantToString(v, &tmp, tmp.len);
    if (hr != S_OK) return hr;
    out.* = dupCoTaskStrW(@ptrCast(&tmp)) orelse return E_OUTOFMEMORY;
    return S_OK;
}

// PROPERTYKEY <-> String & Canonical Property Names
const CanonicalProp = struct {
    name: []const u8,
    key: PROPERTYKEY,
};

const FMTID_SummaryInfo = Guid{ .data1 = 0xF29F85E0, .data2 = 0x4FF9, .data3 = 0x1068, .data4 = .{ 0xAB, 0x91, 0x08, 0x00, 0x2B, 0x27, 0xB3, 0xD9 } };
const FMTID_Storage = Guid{ .data1 = 0xB725F130, .data2 = 0x47EF, .data3 = 0x101A, .data4 = .{ 0xA5, 0xF1, 0x02, 0x60, 0x8C, 0x9E, 0xEB, 0xAC } };
const FMTID_AppUserModel = Guid{ .data1 = 0x9F4C2855, .data2 = 0x9F79, .data3 = 0x4B39, .data4 = .{ 0xA8, 0xD0, 0xE1, 0xD4, 0x2D, 0xE1, 0xD5, 0xF3 } };
const FMTID_ShellCore = Guid{ .data1 = 0x28636AA6, .data2 = 0x953D, .data3 = 0x11D2, .data4 = .{ 0xB5, 0xD6, 0x00, 0xC0, 0x4F, 0xD9, 0x18, 0xD0 } };
const FMTID_Media = Guid{ .data1 = 0x64440490, .data2 = 0x4C8B, .data3 = 0x11D1, .data4 = .{ 0x8B, 0x70, 0x08, 0x00, 0x36, 0xB1, 0x1A, 0x03 } };

const CANONICAL_PROPS = [_]CanonicalProp{
    .{ .name = "System.Title", .key = .{ .fmtid = FMTID_SummaryInfo, .pid = 2 } },
    .{ .name = "System.Subject", .key = .{ .fmtid = FMTID_SummaryInfo, .pid = 3 } },
    .{ .name = "System.Author", .key = .{ .fmtid = FMTID_SummaryInfo, .pid = 4 } },
    .{ .name = "System.Keywords", .key = .{ .fmtid = FMTID_SummaryInfo, .pid = 5 } },
    .{ .name = "System.Comment", .key = .{ .fmtid = FMTID_SummaryInfo, .pid = 6 } },
    .{ .name = "System.ApplicationName", .key = .{ .fmtid = FMTID_SummaryInfo, .pid = 18 } },
    .{ .name = "System.ItemNameDisplay", .key = .{ .fmtid = FMTID_Storage, .pid = 10 } },
    .{ .name = "System.Size", .key = .{ .fmtid = FMTID_Storage, .pid = 12 } },
    .{ .name = "System.DateModified", .key = .{ .fmtid = FMTID_Storage, .pid = 14 } },
    .{ .name = "System.DateCreated", .key = .{ .fmtid = FMTID_Storage, .pid = 15 } },
    .{ .name = "System.ItemPathDisplay", .key = .{ .fmtid = FMTID_ShellCore, .pid = 11 } },
    .{ .name = "System.AppUserModel.ID", .key = .{ .fmtid = FMTID_AppUserModel, .pid = 5 } },
    .{ .name = "System.Media.Duration", .key = .{ .fmtid = FMTID_Media, .pid = 3 } },
};

pub fn psStringFromPropertyKey(pkey: ?*const PROPERTYKEY, psz: ?[*]u16, cch: u32) i32 {
    const key = pkey orelse return E_POINTER;
    const dst = psz orelse return E_POINTER;
    if (cch < 41) return @bitCast(@as(u32, 0x8007007A)); // HRESULT_FROM_WIN32(ERROR_INSUFFICIENT_BUFFER)
    var gbuf: [38]u8 = undefined;
    const gn = formatGuidAscii(&key.fmtid, &gbuf, true, true);
    var pbuf: [16]u8 = undefined;
    const pid_s = std.fmt.bufPrint(&pbuf, " {d}", .{key.pid}) catch return E_FAIL;
    const total = gn + pid_s.len;
    if (total + 1 > cch) return @bitCast(@as(u32, 0x8007007A));
    for (0..gn) |i| dst[i] = gbuf[i];
    for (0..pid_s.len) |i| dst[gn + i] = pid_s[i];
    dst[total] = 0;
    return S_OK;
}

pub fn psPropertyKeyFromString(psz: ?[*:0]const u16, pkey: ?*PROPERTYKEY) i32 {
    const out = pkey orelse return E_POINTER;
    out.* = .{};
    const s = psz orelse return E_INVALIDARG;
    const n = lenW(s);
    if (n < 39 or s[0] != '{') return E_INVALIDARG;
    const g = parseGuidSliceW(s[0..38], true) orelse return E_INVALIDARG;
    var pos: usize = 38;
    while (pos < n and (s[pos] == ' ' or s[pos] == ',' or s[pos] == '\t')) : (pos += 1) {}
    if (pos >= n) return E_INVALIDARG;
    var abuf: [32]u8 = @splat(0);
    const pn = utf16ToAscii(s[pos..n], &abuf);
    const pid = std.fmt.parseInt(u32, std.mem.trim(u8, abuf[0..pn], " \t\r\n"), 10) catch return E_INVALIDARG;
    out.* = .{ .fmtid = g, .pid = pid };
    return S_OK;
}

pub fn psGetPropertyKeyFromName(psz_name: ?[*:0]const u16, pkey: ?*PROPERTYKEY) i32 {
    const out = pkey orelse return E_POINTER;
    out.* = .{};
    const s = psz_name orelse return E_INVALIDARG;
    const slice = s[0..lenW(s)];
    for (CANONICAL_PROPS) |cp| {
        if (eqlUtf16IgnoreCaseAscii(slice, cp.name)) {
            out.* = cp.key;
            return S_OK;
        }
    }
    return TYPE_E_ELEMENTNOTFOUND;
}

// In-Memory IPropertyStore
pub const IPropertyStoreVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetCount: *const fn (*anyopaque, ?*u32) callconv(win_cc) i32,
    GetAt: *const fn (*anyopaque, u32, ?*PROPERTYKEY) callconv(win_cc) i32,
    GetValue: *const fn (*anyopaque, ?*const PROPERTYKEY, ?*PROPVARIANT) callconv(win_cc) i32,
    SetValue: *const fn (*anyopaque, ?*const PROPERTYKEY, ?*const PROPVARIANT) callconv(win_cc) i32,
    Commit: *const fn (*anyopaque) callconv(win_cc) i32,
};

const MAX_STORE_PROPS: usize = 32;
const PropStoreEntry = extern struct {
    in_use: u32 = 0,
    key: PROPERTYKEY = .{},
    val: PROPVARIANT = .{},
};

const MemPropertyStore = extern struct {
    lpVtbl: *const IPropertyStoreVtbl,
    ref_count: u32,
    count: u32,
    entries: [MAX_STORE_PROPS]PropStoreEntry,
};

fn psQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IPropertyStore)) {
        _ = psAddRef(self);
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}
fn psAddRef(self: *anyopaque) callconv(win_cc) u32 {
    const ps: *MemPropertyStore = @ptrCast(@alignCast(self));
    ps.ref_count += 1;
    return ps.ref_count;
}
fn psRelease(self: *anyopaque) callconv(win_cc) u32 {
    const ps: *MemPropertyStore = @ptrCast(@alignCast(self));
    if (ps.ref_count > 1) {
        ps.ref_count -= 1;
        return ps.ref_count;
    }
    for (&ps.entries) |*e| {
        if (e.in_use != 0) _ = propVariantClear(&e.val);
    }
    heapFree(self);
    return 0;
}
fn psGetCount(self: *anyopaque, cprops: ?*u32) callconv(win_cc) i32 {
    const out = cprops orelse return E_POINTER;
    const ps: *MemPropertyStore = @ptrCast(@alignCast(self));
    out.* = ps.count;
    return S_OK;
}
fn psGetAt(self: *anyopaque, i_prop: u32, pkey: ?*PROPERTYKEY) callconv(win_cc) i32 {
    const out = pkey orelse return E_POINTER;
    const ps: *MemPropertyStore = @ptrCast(@alignCast(self));
    var seen: u32 = 0;
    for (&ps.entries) |*e| {
        if (e.in_use != 0) {
            if (seen == i_prop) {
                out.* = e.key;
                return S_OK;
            }
            seen += 1;
        }
    }
    return E_INVALIDARG;
}
fn psGetValue(self: *anyopaque, key: ?*const PROPERTYKEY, pv: ?*PROPVARIANT) callconv(win_cc) i32 {
    const k = key orelse return E_POINTER;
    const out = pv orelse return E_POINTER;
    propVariantInit(out);
    const ps: *MemPropertyStore = @ptrCast(@alignCast(self));
    for (&ps.entries) |*e| {
        if (e.in_use != 0 and e.key.eql(k.*)) {
            return propVariantCopy(out, &e.val);
        }
    }
    return S_OK; // Not found -> VT_EMPTY + S_OK per Windows spec
}
fn psSetValue(self: *anyopaque, key: ?*const PROPERTYKEY, pv: ?*const PROPVARIANT) callconv(win_cc) i32 {
    const k = key orelse return E_POINTER;
    const val = pv orelse return E_POINTER;
    const ps: *MemPropertyStore = @ptrCast(@alignCast(self));
    for (&ps.entries) |*e| {
        if (e.in_use != 0 and e.key.eql(k.*)) {
            _ = propVariantClear(&e.val);
            if (val.vt == VT_EMPTY) {
                e.in_use = 0;
                ps.count -= 1;
                return S_OK;
            }
            return propVariantCopy(&e.val, val);
        }
    }
    if (val.vt == VT_EMPTY) return S_OK;
    for (&ps.entries) |*e| {
        if (e.in_use == 0) {
            e.key = k.*;
            propVariantInit(&e.val);
            const hr = propVariantCopy(&e.val, val);
            if (hr != S_OK) return hr;
            e.in_use = 1;
            ps.count += 1;
            return S_OK;
        }
    }
    return E_OUTOFMEMORY;
}
fn psCommit(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

const g_propstore_vtbl = IPropertyStoreVtbl{
    .QueryInterface = psQI,
    .AddRef = psAddRef,
    .Release = psRelease,
    .GetCount = psGetCount,
    .GetAt = psGetAt,
    .GetValue = psGetValue,
    .SetValue = psSetValue,
    .Commit = psCommit,
};

pub fn psCreateMemoryPropertyStore(riid: ?*const Guid, ppv: ?*?*anyopaque) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    const iid = riid orelse return E_INVALIDARG;
    const mem = heapAlloc(@sizeOf(MemPropertyStore)) orelse return E_OUTOFMEMORY;
    const ps: *MemPropertyStore = @ptrCast(@alignCast(mem));
    ps.* = .{
        .lpVtbl = &g_propstore_vtbl,
        .ref_count = 1,
        .count = 0,
        .entries = @splat(.{}),
    };
    const hr = unkQueryInterface(ps, iid, out);
    _ = unkRelease(ps);
    return hr;
}

// ============================================================================
// 10. ATL Runtime, ATL Thunk, MSAA Accessibility (oleacc) & OLE Helpers
// ============================================================================

pub const SIZE = extern struct {
    cx: i32 = 0,
    cy: i32 = 0,
};

var g_atl_lock: SpinLock = .{};
var g_atl_ax_inited: bool = false;
var g_atl_per_user_reg: bool = false;

pub fn atlAxWinInit() i32 {
    g_atl_lock.lock();
    g_atl_ax_inited = true;
    g_atl_lock.unlock();
    return 1;
}

pub fn atlHiMetricToPixel(lp_hi: ?*const SIZE, lp_px: ?*SIZE) void {
    const src = lp_hi orelse return;
    const dst = lp_px orelse return;
    // Standard 96 DPI: 1 inch = 2540 HIMETRIC units
    dst.cx = @divTrunc(src.cx * 96 + 1270, 2540);
    dst.cy = @divTrunc(src.cy * 96 + 1270, 2540);
}

pub fn atlPixelToHiMetric(lp_px: ?*const SIZE, lp_hi: ?*SIZE) void {
    const src = lp_px orelse return;
    const dst = lp_hi orelse return;
    dst.cx = @divTrunc(src.cx * 2540 + 48, 96);
    dst.cy = @divTrunc(src.cy * 2540 + 48, 96);
}

pub fn atlComPtrAssign(pp: ?*?*anyopaque, lp: ?*anyopaque) ?*anyopaque {
    const slot = pp orelse return null;
    if (lp) |p| _ = unkAddRef(p);
    if (slot.*) |old| _ = unkRelease(old);
    slot.* = lp;
    return lp;
}

pub fn atlComQIPtrAssign(pp: ?*?*anyopaque, lp: ?*anyopaque, riid: ?*const Guid) ?*anyopaque {
    const slot = pp orelse return null;
    const old = slot.*;
    slot.* = null;
    if (lp) |p| {
        _ = unkQueryInterface(p, riid, slot);
    }
    if (old) |o| _ = unkRelease(o);
    return slot.*;
}

pub fn atlSetPerUserRegistration(enable: i32) i32 {
    g_atl_lock.lock();
    g_atl_per_user_reg = (enable != 0);
    g_atl_lock.unlock();
    return S_OK;
}

pub fn atlGetPerUserRegistration(out_enable: ?*i32) i32 {
    const out = out_enable orelse return E_POINTER;
    g_atl_lock.lock();
    out.* = if (g_atl_per_user_reg) 1 else 0;
    g_atl_lock.unlock();
    return S_OK;
}

// ATL Thunk data structure
pub const AtlThunkData = extern struct {
    magic: u32,
    proc: ?*anyopaque,
    context: usize,
};

const ATL_THUNK_MAGIC: u32 = 0x41544C54; // 'ATLT'

pub fn atlThunkAllocateData() ?*AtlThunkData {
    const mem = heapAlloc(@sizeOf(AtlThunkData)) orelse return null;
    const td: *AtlThunkData = @ptrCast(@alignCast(mem));
    td.* = .{ .magic = ATL_THUNK_MAGIC, .proc = null, .context = 0 };
    return td;
}

pub fn atlThunkInitData(thunk: ?*AtlThunkData, proc: ?*anyopaque, first_ctx: usize) void {
    const td = thunk orelse return;
    td.magic = ATL_THUNK_MAGIC;
    td.proc = proc;
    td.context = first_ctx;
}

pub fn atlThunkDataToCode(thunk: ?*AtlThunkData) ?*anyopaque {
    const td = thunk orelse return null;
    return td.proc;
}

pub fn atlThunkFreeData(thunk: ?*AtlThunkData) void {
    if (thunk) |td| heapFree(@ptrCast(td));
}

// MSAA Accessibility (oleacc)
const AccessibleImpl = extern struct {
    lpVtbl: *const IUnknownVtbl,
    ref_count: u32,
    hwnd: usize,
    obj_id: i32,
};

const g_accessible_vtbl = IUnknownVtbl{
    .QueryInterface = simpleRefQI(IID_IAccessible),
    .AddRef = simpleRefAddRef,
    .Release = simpleRefRelease,
};

pub fn createStdAccessibleObject(hwnd: usize, id_object: i32, riid: ?*const Guid, ppv: ?*?*anyopaque) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    const iid = riid orelse return E_INVALIDARG;
    const mem = heapAlloc(@sizeOf(AccessibleImpl)) orelse return E_OUTOFMEMORY;
    const acc: *AccessibleImpl = @ptrCast(@alignCast(mem));
    acc.* = .{
        .lpVtbl = &g_accessible_vtbl,
        .ref_count = 1,
        .hwnd = hwnd,
        .obj_id = id_object,
    };
    const hr = unkQueryInterface(acc, iid, out);
    _ = unkRelease(acc);
    return hr;
}

pub fn windowFromAccessibleObject(pacc: ?*anyopaque, phwnd: ?*usize) i32 {
    const out = phwnd orelse return E_POINTER;
    out.* = 0;
    const p = pacc orelse return E_INVALIDARG;
    const obj: *const ComObject = @ptrCast(@alignCast(p));
    if (obj.lpVtbl == @as(*const anyopaque, @ptrCast(&g_accessible_vtbl))) {
        const acc: *const AccessibleImpl = @ptrCast(@alignCast(p));
        out.* = acc.hwnd;
        return S_OK;
    }
    return S_OK;
}

const MAX_LRESULT_REFS: usize = 32;
const LresultSlot = struct {
    in_use: bool = false,
    token: isize = 0,
    iid: Guid = GUID_NULL,
    obj: ?*anyopaque = null,
};
var g_acc_lock: SpinLock = .{};
var g_lresults: [MAX_LRESULT_REFS]LresultSlot = @splat(.{});
var g_lresult_seq: u32 = 1;

pub fn lresultFromObject(riid: ?*const Guid, _: usize, punk: ?*anyopaque) isize {
    const iid = riid orelse return E_INVALIDARG;
    const obj = punk orelse return E_INVALIDARG;
    g_acc_lock.lock();
    defer g_acc_lock.unlock();
    for (&g_lresults) |*slot| {
        if (!slot.in_use) {
            const tok: isize = @intCast(g_lresult_seq);
            g_lresult_seq +%= 1;
            slot.* = .{ .in_use = true, .token = tok, .iid = iid.*, .obj = obj };
            _ = unkAddRef(obj);
            return tok;
        }
    }
    return E_OUTOFMEMORY;
}

pub fn objectFromLresult(lresult: isize, riid: ?*const Guid, _: usize, ppv: ?*?*anyopaque) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    const iid = riid orelse return E_INVALIDARG;
    if (lresult <= 0) return E_INVALIDARG;

    g_acc_lock.lock();
    var target: ?*anyopaque = null;
    for (&g_lresults) |*slot| {
        if (slot.in_use and slot.token == lresult) {
            target = slot.obj;
            slot.* = .{};
            break;
        }
    }
    g_acc_lock.unlock();

    const obj = target orelse return E_INVALIDARG;
    const hr = unkQueryInterface(obj, iid, out);
    _ = unkRelease(obj);
    return hr;
}

pub fn roleTextSlice(role: u32) []const u8 {
    return switch (role) {
        1 => "title bar",
        2 => "menu bar",
        3 => "scroll bar",
        4 => "grip",
        5 => "sound",
        6 => "cursor",
        7 => "caret",
        8 => "alert",
        9 => "window",
        10 => "client",
        11 => "popup menu",
        12 => "menu item",
        13 => "tool tip",
        14 => "application",
        15 => "document",
        16 => "pane",
        17 => "chart",
        18 => "dialog",
        19 => "border",
        20 => "grouping",
        21 => "separator",
        22 => "tool bar",
        23 => "status bar",
        24 => "table",
        25 => "column header",
        26 => "row header",
        27 => "column",
        28 => "row",
        29 => "cell",
        30 => "link",
        33 => "list",
        34 => "list item",
        35 => "outline",
        36 => "outline item",
        37 => "page tab",
        38 => "property page",
        40 => "graphic",
        41 => "text",
        42 => "editable text",
        43 => "push button",
        44 => "check box",
        45 => "radio button",
        46 => "combo box",
        48 => "progress bar",
        51 => "slider",
        52 => "spin button",
        60 => "page tab list",
        else => "unknown",
    };
}

pub fn stateTextSlice(state_bit: u32) []const u8 {
    return switch (state_bit) {
        0x00000000 => "normal",
        0x00000001 => "unavailable",
        0x00000002 => "selected",
        0x00000004 => "focused",
        0x00000008 => "pressed",
        0x00000010 => "checked",
        0x00000020 => "mixed",
        0x00000040 => "read only",
        0x00000080 => "hot tracked",
        0x00000100 => "default",
        0x00000200 => "expanded",
        0x00000400 => "collapsed",
        0x00000800 => "busy",
        0x00008000 => "invisible",
        0x00010000 => "offscreen",
        0x00020000 => "sizeable",
        0x00040000 => "moveable",
        0x00100000 => "focusable",
        0x00200000 => "selectable",
        0x00400000 => "linked",
        else => "",
    };
}

pub fn getRoleTextA(role: u32, buf: ?[*]u8, max_chars: u32) u32 {
    const s = roleTextSlice(role);
    if (buf == null) return @intCast(s.len);
    if (max_chars == 0) return 0;
    const n = @min(s.len, @as(usize, max_chars) - 1);
    @memcpy(buf.?[0..n], s[0..n]);
    buf.?[n] = 0;
    return @intCast(n);
}

pub fn getRoleTextW(role: u32, buf: ?[*]u16, max_chars: u32) u32 {
    const s = roleTextSlice(role);
    if (buf == null) return @intCast(s.len);
    if (max_chars == 0) return 0;
    return @intCast(asciiToUtf16(s, buf.?[0..max_chars]));
}

pub fn getStateTextA(state_bit: u32, buf: ?[*]u8, max_chars: u32) u32 {
    const s = stateTextSlice(state_bit);
    if (buf == null) return @intCast(s.len);
    if (max_chars == 0) return 0;
    const n = @min(s.len, @as(usize, max_chars) - 1);
    if (n > 0) @memcpy(buf.?[0..n], s[0..n]);
    buf.?[n] = 0;
    return @intCast(n);
}

pub fn getStateTextW(state_bit: u32, buf: ?[*]u16, max_chars: u32) u32 {
    const s = stateTextSlice(state_bit);
    if (buf == null) return @intCast(s.len);
    if (max_chars == 0) return 0;
    return @intCast(asciiToUtf16(s, buf.?[0..max_chars]));
}

// ============================================================================
// 11. Unit Tests
// ============================================================================

test "com_core CoTaskMemAlloc/Realloc/Free and IMalloc" {
    const p1 = coTaskMemAlloc(64) orelse return error.OutOfMemory;
    const bytes: [*]u8 = @ptrCast(p1);
    bytes[0] = 0x56;
    bytes[63] = 0x4B;
    try std.testing.expectEqual(@as(i32, 1), heapDidAlloc(p1));
    try std.testing.expect(heapSize(p1) >= 64);

    const p2 = coTaskMemRealloc(p1, 512) orelse return error.OutOfMemory;
    const b2: [*]u8 = @ptrCast(p2);
    try std.testing.expectEqual(@as(u8, 0x56), b2[0]);
    try std.testing.expectEqual(@as(u8, 0x4B), b2[63]);
    coTaskMemFree(p2);

    var malloc_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, coGetMalloc(1, &malloc_ptr));
    const obj: *const ComObject = @ptrCast(@alignCast(malloc_ptr.?));
    const vtbl: *const IMallocVtbl = @ptrCast(@alignCast(obj.lpVtbl));
    const m = vtbl.Alloc(malloc_ptr.?, 128) orelse return error.OutOfMemory;
    try std.testing.expectEqual(@as(i32, 1), vtbl.DidAlloc(malloc_ptr.?, m));
    vtbl.Free(malloc_ptr.?, m);
}

test "com_core GUID/UUID generation, formatting, parsing, and COM apartments" {
    try std.testing.expectEqual(S_OK, coInitializeEx(null, COINIT_APARTMENTTHREADED));
    var apt: i32 = -1;
    var qual: i32 = -1;
    try std.testing.expectEqual(S_OK, coGetApartmentType(&apt, &qual));
    try std.testing.expectEqual(APTTYPE_STA, apt);

    var g1: Guid = .{};
    try std.testing.expectEqual(S_OK, coCreateGuid(&g1));
    try std.testing.expectEqual(@as(u16, 0x4000), g1.data3 & 0xF000);
    try std.testing.expectEqual(@as(u8, 0x80), g1.data4[0] & 0xC0);

    var wbuf: [40]u16 = @splat(0);
    const written = stringFromGuid2(&g1, &wbuf, 40);
    try std.testing.expectEqual(@as(i32, 39), written);

    var g2: Guid = .{};
    try std.testing.expectEqual(S_OK, clsidFromString(@ptrCast(&wbuf), &g2));
    try std.testing.expect(g1.eql(g2));

    var ustr: ?[*]u8 = null;
    try std.testing.expectEqual(RPC_S_OK, uuidToStringA(&g1, &ustr));
    var g3: Guid = .{};
    try std.testing.expectEqual(RPC_S_OK, uuidFromStringA(@ptrCast(ustr.?), &g3));
    try std.testing.expect(g1.eql(g3));
    try std.testing.expectEqual(RPC_S_OK, rpcStringFreeA(&ustr));

    coUninitialize();
}

test "com_core WinRT HSTRING lifecycle and comparison" {
    const s1_w = [_:0]u16{ 'V', 'o', 'd', 'k', 'a' };
    const s2_w = [_:0]u16{ 'C', 'O', 'M' };
    var h1: ?*anyopaque = null;
    var h2: ?*anyopaque = null;
    var hcat: ?*anyopaque = null;

    try std.testing.expectEqual(S_OK, windowsCreateString(&s1_w, 5, &h1));
    var hdr = HSTRING_HEADER{};
    try std.testing.expectEqual(S_OK, windowsCreateStringReference(&s2_w, 3, &hdr, &h2));

    try std.testing.expectEqual(@as(u32, 5), windowsGetStringLen(h1));
    try std.testing.expectEqual(@as(u32, 3), windowsGetStringLen(h2));
    try std.testing.expectEqual(@as(i32, 0), windowsIsStringEmpty(h1));
    try std.testing.expectEqual(@as(i32, 1), windowsIsStringEmpty(null));

    var cmp: i32 = 0;
    try std.testing.expectEqual(S_OK, windowsCompareStringOrdinal(h1, h2, &cmp));
    try std.testing.expect(cmp > 0);

    try std.testing.expectEqual(S_OK, windowsConcatString(h1, h2, &hcat));
    try std.testing.expectEqual(@as(u32, 8), windowsGetStringLen(hcat));

    try std.testing.expectEqual(S_OK, windowsDeleteString(hcat));
    try std.testing.expectEqual(S_OK, windowsDeleteString(h2));
    try std.testing.expectEqual(S_OK, windowsDeleteString(h1));
}

test "com_core in-memory IStream and IStorage" {
    var stm_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, createStreamOnHGlobal(0, 1, &stm_ptr));
    const stm = stm_ptr.?;
    const obj: *const ComObject = @ptrCast(@alignCast(stm));
    const vtbl: *const IStreamVtbl = @ptrCast(@alignCast(obj.lpVtbl));

    const payload = "Vodka-COM-Stream-Data";
    var written: u32 = 0;
    try std.testing.expectEqual(S_OK, vtbl.Write(stm, payload.ptr, payload.len, &written));
    try std.testing.expectEqual(@as(u32, payload.len), written);

    var new_pos: u64 = 99;
    try std.testing.expectEqual(S_OK, vtbl.Seek(stm, 0, STREAM_SEEK_SET, &new_pos));
    try std.testing.expectEqual(@as(u64, 0), new_pos);

    var rbuf: [32]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(S_OK, vtbl.Read(stm, &rbuf[0], payload.len, &got));
    try std.testing.expectEqualStrings(payload, rbuf[0..got]);

    var stat: STATSTG = .{};
    try std.testing.expectEqual(S_OK, vtbl.Stat(stm, &stat, 1));
    try std.testing.expectEqual(@as(u64, payload.len), stat.cbSize);

    var cloned: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, vtbl.Clone(stm, &cloned));
    try std.testing.expect(cloned != null);
    _ = unkRelease(cloned);

    var hg: usize = 0;
    try std.testing.expectEqual(S_OK, getHGlobalFromStream(stm, &hg));
    try std.testing.expect(hg != 0);
    _ = unkRelease(stm);

    // IStorage
    const doc_name = [_:0]u16{ 't', 'e', 's', 't', '.', 's', 't', 'g' };
    var stg: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, stgCreateDocfile(&doc_name, 0, 0, &stg));
    try std.testing.expectEqual(S_OK, stgIsStorageFile(&doc_name));
    try std.testing.expectEqual(S_OK, writeClassStg(stg, &IID_IStream));
    var out_cls: Guid = .{};
    try std.testing.expectEqual(S_OK, readClassStg(stg, &out_cls));
    try std.testing.expect(out_cls.eql(IID_IStream));
    _ = unkRelease(stg);
}

test "com_core OLE Automation BSTR, VARIANT, SAFEARRAY, Date/Time & ErrorInfo" {
    const hi_w = [_:0]u16{ '1', '2', '3', '4', '5' };
    const b = sysAllocString(&hi_w) orelse return error.OutOfMemory;
    try std.testing.expectEqual(@as(u32, 5), sysStringLen(b));
    try std.testing.expectEqual(@as(u32, 10), sysStringByteLen(b));

    var v_str = VARIANT{ .vt = VT_BSTR, .data = .{ .bstrVal = b } };
    var v_i4 = VARIANT{};
    try std.testing.expectEqual(S_OK, variantChangeType(&v_i4, &v_str, 0, VT_I4));
    try std.testing.expectEqual(VT_I4, v_i4.vt);
    try std.testing.expectEqual(@as(i32, 12345), v_i4.data.lVal);

    var v_r8 = VARIANT{};
    try std.testing.expectEqual(S_OK, variantChangeType(&v_r8, &v_i4, 0, VT_R8));
    try std.testing.expectEqual(@as(f64, 12345.0), v_r8.data.dblVal);

    var v_back = VARIANT{};
    try std.testing.expectEqual(S_OK, variantChangeType(&v_back, &v_i4, 0, VT_BSTR));
    try std.testing.expectEqual(@as(u32, 5), sysStringLen(v_back.data.bstrVal));
    _ = variantClear(&v_back);
    _ = variantClear(&v_str);

    // SAFEARRAY
    const psa = safeArrayCreateVector(VT_I4, 10, 4) orelse return error.OutOfMemory;
    try std.testing.expectEqual(@as(u32, 1), safeArrayGetDim(psa));
    try std.testing.expectEqual(@as(u32, 4), safeArrayGetElemsize(psa));
    var lb: i32 = 0;
    var ub: i32 = 0;
    try std.testing.expectEqual(S_OK, safeArrayGetLBound(psa, 1, &lb));
    try std.testing.expectEqual(S_OK, safeArrayGetUBound(psa, 1, &ub));
    try std.testing.expectEqual(@as(i32, 10), lb);
    try std.testing.expectEqual(@as(i32, 13), ub);

    var idx = [_]i32{12};
    var put_val: i32 = 4242;
    var got_val: i32 = 0;
    try std.testing.expectEqual(S_OK, safeArrayPutElement(psa, &idx, &put_val));
    try std.testing.expectEqual(S_OK, safeArrayGetElement(psa, &idx, &got_val));
    try std.testing.expectEqual(@as(i32, 4242), got_val);

    var vt_check: u16 = 0;
    try std.testing.expectEqual(S_OK, safeArrayGetVartype(psa, &vt_check));
    try std.testing.expectEqual(VT_I4, vt_check);
    try std.testing.expectEqual(S_OK, safeArrayDestroy(psa));

    // VariantTime round-trip (2000-01-01 12:00:00 -> 36526.5)
    const st_in = SYSTEMTIME{ .wYear = 2000, .wMonth = 1, .wDay = 1, .wHour = 12, .wMinute = 0, .wSecond = 0 };
    var dt: f64 = 0.0;
    try std.testing.expectEqual(@as(i32, 1), systemTimeToVariantTime(&st_in, &dt));
    try std.testing.expectApproxEqAbs(@as(f64, 36526.5), dt, 1e-6);
    var st_out: SYSTEMTIME = .{};
    try std.testing.expectEqual(@as(i32, 1), variantTimeToSystemTime(dt, &st_out));
    try std.testing.expectEqual(@as(u16, 2000), st_out.wYear);
    try std.testing.expectEqual(@as(u16, 1), st_out.wMonth);
    try std.testing.expectEqual(@as(u16, 1), st_out.wDay);
    try std.testing.expectEqual(@as(u16, 12), st_out.wHour);

    // IErrorInfo round-trip
    var cerr_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, createErrorInfo(&cerr_ptr));
    const cerr_obj: *const ComObject = @ptrCast(@alignCast(cerr_ptr.?));
    const cerr_vtbl: *const ICreateErrorInfoVtbl = @ptrCast(@alignCast(cerr_obj.lpVtbl));
    try std.testing.expectEqual(S_OK, cerr_vtbl.SetDescription(cerr_ptr.?, &hi_w));
    var ei_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, unkQueryInterface(cerr_ptr.?, &IID_IErrorInfo, &ei_ptr));
    try std.testing.expectEqual(S_OK, setErrorInfo(0, ei_ptr));
    _ = unkRelease(ei_ptr);
    _ = unkRelease(cerr_ptr);

    var fetched: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, getErrorInfo(0, &fetched));
    try std.testing.expect(fetched != null);
    _ = unkRelease(fetched);
}

test "com_core RPC string bindings, PropertyStore & ATL/MSAA" {
    var composed: ?[*]u8 = null;
    try std.testing.expectEqual(RPC_S_OK, rpcStringBindingComposeA(null, "ncalrpc", "localhost", "vodka_ep", null, &composed));
    var prot: ?[*]u8 = null;
    var ep: ?[*]u8 = null;
    try std.testing.expectEqual(RPC_S_OK, rpcStringBindingParseA(@ptrCast(composed.?), null, &prot, null, &ep, null));
    try std.testing.expectEqualStrings("ncalrpc", prot.?[0..lenA(@ptrCast(prot.?))]);
    try std.testing.expectEqualStrings("vodka_ep", ep.?[0..lenA(@ptrCast(ep.?))]);
    _ = rpcStringFreeA(&prot);
    _ = rpcStringFreeA(&ep);
    _ = rpcStringFreeA(&composed);

    // Property System
    const name_w = [_:0]u16{ 'S', 'y', 's', 't', 'e', 'm', '.', 'T', 'i', 't', 'l', 'e' };
    var pkey: PROPERTYKEY = .{};
    try std.testing.expectEqual(S_OK, psGetPropertyKeyFromName(&name_w, &pkey));
    try std.testing.expectEqual(@as(u32, 2), pkey.pid);

    var store_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, psCreateMemoryPropertyStore(&IID_IPropertyStore, &store_ptr));
    const store = store_ptr.?;
    const sobj: *const ComObject = @ptrCast(@alignCast(store));
    const svtbl: *const IPropertyStoreVtbl = @ptrCast(@alignCast(sobj.lpVtbl));

    var pv_in: PROPVARIANT = .{};
    try std.testing.expectEqual(S_OK, initPropVariantFromInt32(777, &pv_in));
    try std.testing.expectEqual(S_OK, svtbl.SetValue(store, &pkey, &pv_in));
    var cnt: u32 = 0;
    try std.testing.expectEqual(S_OK, svtbl.GetCount(store, &cnt));
    try std.testing.expectEqual(@as(u32, 1), cnt);

    var pv_out: PROPVARIANT = .{};
    try std.testing.expectEqual(S_OK, svtbl.GetValue(store, &pkey, &pv_out));
    var out_i32: i32 = 0;
    try std.testing.expectEqual(S_OK, propVariantToInt32(&pv_out, &out_i32));
    try std.testing.expectEqual(@as(i32, 777), out_i32);
    _ = propVariantClear(&pv_out);
    _ = unkRelease(store);

    // ATL Thunk & MSAA role text
    const thunk = atlThunkAllocateData() orelse return error.OutOfMemory;
    atlThunkInitData(thunk, @ptrFromInt(0x1234), 99);
    try std.testing.expectEqual(@as(usize, 0x1234), @intFromPtr(atlThunkDataToCode(thunk)));
    atlThunkFreeData(thunk);

    var role_buf: [32]u8 = @splat(0);
    const rlen = getRoleTextA(43, &role_buf, 32);
    try std.testing.expectEqualStrings("push button", role_buf[0..rlen]);
}
