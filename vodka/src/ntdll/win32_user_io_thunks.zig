// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka GUI, display/monitor, input, multimedia, HID/SetupAPI, UIAutomation,
// Winsock2 (named + ordinal), IPHLPAPI, WinHTTP, SHCore, and ComCtl32 thunks.

const std = @import("std");
const builtin = @import("builtin");
const audio_thunks = @import("audio_thunks.zig");
const gui_thunks = @import("gui_thunks.zig");
const net_input_thunks = @import("net_input_thunks.zig");
const os_thunks = @import("os_thunks.zig");
const path_mod = @import("path.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

pub const Point = gui_thunks.Point;
pub const Rect = gui_thunks.Rect;
pub const WinFdSet = net_input_thunks.WinFdSet;

pub const Guid = extern struct {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [8]u8,
};

const Timespec = extern struct { tv_sec: i64, tv_nsec: i64 };

const LinuxAddrInfo = extern struct {
    ai_flags: c_int,
    ai_family: c_int,
    ai_socktype: c_int,
    ai_protocol: c_int,
    ai_addrlen: u32,
    ai_addr: ?*anyopaque,
    ai_canonname: ?[*:0]u8,
    ai_next: ?*LinuxAddrInfo,
};

extern "c" fn nanosleep(req: *const Timespec, rem: ?*Timespec) c_int;
extern "c" fn poll(fds: [*]net_input_thunks.PollFd, nfds: usize, timeout: c_int) c_int;
extern "c" fn fcntl(fd: c_int, cmd: c_int, ...) c_int;
extern "c" fn send(fd: c_int, buf: [*]const u8, len: usize, flags: c_int) isize;
extern "c" fn recv(fd: c_int, buf: [*]u8, len: usize, flags: c_int) isize;
extern "c" fn sendto(fd: c_int, buf: [*]const u8, len: usize, flags: c_int, addr: ?*const anyopaque, addrlen: u32) isize;
extern "c" fn recvfrom(fd: c_int, buf: [*]u8, len: usize, flags: c_int, addr: ?*anyopaque, addrlen: ?*u32) isize;
const PosixIoVec = extern struct {
    iov_base: ?*anyopaque,
    iov_len: usize,
};
const PosixMsgHdr = extern struct {
    msg_name: ?*anyopaque,
    msg_namelen: u32,
    msg_iov: ?[*]PosixIoVec,
    msg_iovlen: usize,
    msg_control: ?*anyopaque = null,
    msg_controllen: usize = 0,
    msg_flags: c_int = 0,
};
extern "c" fn sendmsg(fd: c_int, msg: *const PosixMsgHdr, flags: c_int) isize;
extern "c" fn recvmsg(fd: c_int, msg: *PosixMsgHdr, flags: c_int) isize;
extern "c" fn gethostname(name: [*]u8, len: usize) c_int;
extern "c" fn getaddrinfo(node: ?[*:0]const u8, service: ?[*:0]const u8, hints: ?*const LinuxAddrInfo, res: *?*LinuxAddrInfo) c_int;
extern "c" fn freeaddrinfo(res: *LinuxAddrInfo) void;
extern "c" fn getnameinfo(sa: *const anyopaque, salen: u32, host: ?[*]u8, hostlen: u32, serv: ?[*]u8, servlen: u32, flags: c_int) c_int;

// ============================================================================
// Common Constants & ABI Structures
// ============================================================================

pub const PRIMARY_HMONITOR: usize = 0x10001;
const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);

const ERROR_SUCCESS: u32 = 0;
const ERROR_NOT_SUPPORTED: i32 = 50;
const ERROR_INVALID_PARAMETER: u32 = 87;
const ERROR_BUFFER_OVERFLOW: u32 = 111;
const ERROR_NO_MORE_ITEMS: u32 = 259;

const S_OK: i32 = 0;
const E_NOTIMPL: i32 = @bitCast(@as(u32, 0x80004001));
const E_INVALIDARG: i32 = @bitCast(@as(u32, 0x80070057));

const WAIT_OBJECT_0: u32 = 0x00000000;
const WAIT_TIMEOUT: u32 = 0x00000102;
const INFINITE: u32 = 0xFFFFFFFF;

const ENUM_CURRENT_SETTINGS: u32 = 0xFFFFFFFF;
const ENUM_REGISTRY_SETTINGS: u32 = 0xFFFFFFFE;

const DM_POSITION: u32 = 0x00000020;
const DM_BITSPERPEL: u32 = 0x00040000;
const DM_PELSWIDTH: u32 = 0x00080000;
const DM_PELSHEIGHT: u32 = 0x00100000;
const DM_DISPLAYFREQUENCY: u32 = 0x00400000;

const DISPLAY_DEVICE_ACTIVE: u32 = 0x00000001;
const DISPLAY_DEVICE_ATTACHED: u32 = 0x00000002;
const DISPLAY_DEVICE_PRIMARY_DEVICE: u32 = 0x00000004;

const WS_BORDER: u32 = 0x00800000;
const WS_DLGFRAME: u32 = 0x00400000;
const WS_CAPTION: u32 = 0x00C00000;
const WS_THICKFRAME: u32 = 0x00040000;

const WS_EX_DLGMODALFRAME: u32 = 0x00000001;
const WS_EX_TOOLWINDOW: u32 = 0x00000080;
const WS_EX_CLIENTEDGE: u32 = 0x00000200;
const WS_EX_STATICEDGE: u32 = 0x00020000;

const GWLP_WNDPROC: i32 = -4;

const F_GETFL: c_int = 3;
const F_SETFL: c_int = 4;
const O_NONBLOCK: c_int = os_thunks.POSIX_O_NONBLOCK;

const AF_INET: i32 = 2;
const AF_INET6_WIN: i32 = 23;
const AF_INET6_LINUX: i32 = if (os_thunks.is_freebsd) 28 else 10;

pub const DisplayDeviceA = extern struct {
    cb: u32,
    DeviceName: [32]u8,
    DeviceString: [128]u8,
    StateFlags: u32,
    DeviceID: [128]u8,
    DeviceKey: [128]u8,
};

pub const DevModeA = extern struct {
    dmDeviceName: [32]u8,
    dmSpecVersion: u16,
    dmDriverVersion: u16,
    dmSize: u16,
    dmDriverExtra: u16,
    dmFields: u32,
    dmPosition: Point,
    dmDisplayOrientation: u32,
    dmDisplayFixedOutput: u32,
    dmColor: i16,
    dmDuplex: i16,
    dmYResolution: i16,
    dmTTOption: i16,
    dmCollate: i16,
    dmFormName: [32]u8,
    dmLogPixels: u16,
    dmBitsPerPel: u32,
    dmPelsWidth: u32,
    dmPelsHeight: u32,
    dmDisplayFlags: u32,
    dmDisplayFrequency: u32,
    dmICMMethod: u32,
    dmICMIntent: u32,
    dmMediaType: u32,
    dmDitherType: u32,
    dmReserved1: u32,
    dmReserved2: u32,
    dmPanningWidth: u32,
    dmPanningHeight: u32,
};

pub const DevModeW = extern struct {
    dmDeviceName: [32]u16,
    dmSpecVersion: u16,
    dmDriverVersion: u16,
    dmSize: u16,
    dmDriverExtra: u16,
    dmFields: u32,
    dmPosition: Point,
    dmDisplayOrientation: u32,
    dmDisplayFixedOutput: u32,
    dmColor: i16,
    dmDuplex: i16,
    dmYResolution: i16,
    dmTTOption: i16,
    dmCollate: i16,
    dmFormName: [32]u16,
    dmLogPixels: u16,
    dmBitsPerPel: u32,
    dmPelsWidth: u32,
    dmPelsHeight: u32,
    dmDisplayFlags: u32,
    dmDisplayFrequency: u32,
    dmICMMethod: u32,
    dmICMIntent: u32,
    dmMediaType: u32,
    dmDitherType: u32,
    dmReserved1: u32,
    dmReserved2: u32,
    dmPanningWidth: u32,
    dmPanningHeight: u32,
};

pub const WindowPlacement = extern struct {
    length: u32,
    flags: u32,
    showCmd: u32,
    ptMinPosition: Point,
    ptMaxPosition: Point,
    rcNormalPosition: Rect,
};

pub const TrackMouseEventStruct = extern struct {
    cbSize: u32,
    dwFlags: u32,
    hwndTrack: usize,
    dwHoverTime: u32,
};

pub const UserObjectFlags = extern struct {
    fInherit: i32,
    fReserved: i32,
    dwFlags: u32,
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

pub const MmTime = extern struct {
    wType: u32,
    u: [8]u8,
};

pub const WsaBuf = extern struct {
    len: u32,
    _pad: u32 = 0,
    buf: ?[*]u8,
};

pub const WsaNetworkEvents = extern struct {
    lNetworkEvents: i32,
    iErrorCode: [10]i32,
};

pub const WinAddrInfoA = extern struct {
    ai_flags: i32,
    ai_family: i32,
    ai_socktype: i32,
    ai_protocol: i32,
    ai_addrlen: usize,
    ai_canonname: ?[*:0]u8,
    ai_addr: ?*anyopaque,
    ai_next: ?*WinAddrInfoA,
};

pub const WinAddrInfoExW = extern struct {
    ai_flags: i32,
    ai_family: i32,
    ai_socktype: i32,
    ai_protocol: i32,
    ai_addrlen: usize,
    ai_canonname: ?[*:0]u16,
    ai_addr: ?*anyopaque,
    ai_blob: ?*anyopaque,
    ai_bloblen: usize,
    ai_provider: ?*Guid,
    ai_next: ?*WinAddrInfoExW,
};

pub const WinHostEnt = extern struct {
    h_name: ?[*:0]u8,
    h_aliases: ?[*]?[*:0]u8,
    h_addrtype: i16,
    h_length: i16,
    h_addr_list: ?[*]?[*]u8,
};

pub const WinProtoEnt = extern struct {
    p_name: ?[*:0]u8,
    p_aliases: ?[*]?[*:0]u8,
    p_proto: i16,
};

pub const MibIfRow = extern struct {
    wszName: [256]u16,
    dwIndex: u32,
    dwType: u32,
    dwMtu: u32,
    dwSpeed: u32,
    dwPhysAddrLen: u32,
    bPhysAddr: [8]u8,
    dwAdminStatus: u32,
    dwOperStatus: u32,
    dwLastChange: u32,
    dwInOctets: u32,
    dwInUcastPkts: u32,
    dwInNUcastPkts: u32,
    dwInDiscards: u32,
    dwInErrors: u32,
    dwInUnknownProtos: u32,
    dwOutOctets: u32,
    dwOutUcastPkts: u32,
    dwOutNUcastPkts: u32,
    dwOutDiscards: u32,
    dwOutErrors: u32,
    dwOutQLen: u32,
    dwDescrLen: u32,
    bDescr: [256]u8,
};

pub const IpAddrString = extern struct {
    Next: ?*IpAddrString,
    IpAddress: [16]u8,
    IpMask: [16]u8,
    Context: u32,
};

pub const FixedInfo = extern struct {
    HostName: [132]u8,
    DomainName: [132]u8,
    CurrentDnsServer: ?*IpAddrString,
    DnsServerList: IpAddrString,
    NodeType: u32,
    ScopeId: [260]u8,
    EnableRouting: u32,
    EnableProxy: u32,
    EnableDns: u32,
};

pub const IpAdapterAddressesHeader = extern struct {
    Length: u32,
    IfIndex: u32,
    Next: ?*IpAdapterAddressesHeader,
    AdapterName: ?[*:0]u8,
    FirstUnicastAddress: ?*anyopaque,
    FirstAnycastAddress: ?*anyopaque,
    FirstMulticastAddress: ?*anyopaque,
    FirstDnsServerAddress: ?*anyopaque,
    DnsSuffix: ?[*:0]u16,
    Description: ?[*:0]u16,
    FriendlyName: ?[*:0]u16,
    PhysicalAddress: [8]u8,
    PhysicalAddressLength: u32,
    Flags: u32,
    Mtu: u32,
    IfType: u32,
    OperStatus: u32,
    Ipv6IfIndex: u32,
    ZoneIndices: [16]u32,
    FirstPrefix: ?*anyopaque,
    TransmitLinkSpeed: u64,
    ReceiveLinkSpeed: u64,
};

pub const WinHttpCurrentUserIeProxyConfig = extern struct {
    fAutoDetect: i32,
    _pad: u32 = 0,
    lpszAutoConfigUrl: ?[*:0]u16,
    lpszProxy: ?[*:0]u16,
    lpszProxyBypass: ?[*:0]u16,
};

pub const WinHttpProxyInfo = extern struct {
    dwAccessType: u32,
    _pad: u32 = 0,
    lpszProxy: ?[*:0]u16,
    lpszProxyBypass: ?[*:0]u16,
};

comptime {
    if (@sizeOf(DisplayDeviceA) != 424) @compileError("DISPLAY_DEVICEA size mismatch");
    if (@sizeOf(DevModeA) != 156) @compileError("DEVMODEA size mismatch");
    if (@sizeOf(DevModeW) != 220) @compileError("DEVMODEW size mismatch");
    if (@offsetOf(DevModeA, "dmBitsPerPel") != 104) @compileError("DEVMODEA.dmBitsPerPel offset mismatch");
    if (@offsetOf(DevModeW, "dmBitsPerPel") != 168) @compileError("DEVMODEW.dmBitsPerPel offset mismatch");
    if (@offsetOf(DevModeA, "dmDisplayFrequency") != 120) @compileError("DEVMODEA.dmDisplayFrequency offset mismatch");
    if (@offsetOf(DevModeW, "dmDisplayFrequency") != 184) @compileError("DEVMODEW.dmDisplayFrequency offset mismatch");
    if (@sizeOf(WindowPlacement) != 44) @compileError("WINDOWPLACEMENT size mismatch");
    if (@sizeOf(TrackMouseEventStruct) != 24) @compileError("TRACKMOUSEEVENT size mismatch");
    if (@sizeOf(WaveHdr) != 48) @compileError("WAVEHDR size mismatch");
    if (@sizeOf(WinAddrInfoA) != 48) @compileError("ADDRINFOA size mismatch");
    if (@sizeOf(WinAddrInfoExW) != 72) @compileError("ADDRINFOEXW size mismatch");
    if (@sizeOf(MibIfRow) != 860) @compileError("MIB_IFROW size mismatch");
}

// ============================================================================
// Internal Helpers & State Tables
// ============================================================================

fn asciiEqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

fn copyAsciiZ(dst: []u8, src: []const u8) void {
    if (dst.len == 0) return;
    const n = @min(src.len, dst.len - 1);
    @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
}

fn copyAsciiToUtf16Z(dst: []u16, src: []const u8) usize {
    if (dst.len == 0) return 0;
    const n = @min(src.len, dst.len - 1);
    for (0..n) |i| dst[i] = src[i];
    dst[n] = 0;
    return n;
}

fn normalizeDllStem(dll_name: []const u8) []const u8 {
    var s = std.mem.trim(u8, dll_name, " \t");
    if (std.mem.lastIndexOfAny(u8, s, "/\\")) |sep| {
        s = s[sep + 1 ..];
    }
    if (s.len >= 4 and asciiEqlIgnoreCase(s[s.len - 4 ..], ".dll")) {
        s = s[0 .. s.len - 4];
    }
    return s;
}

fn sleepMs(ms: u32) void {
    if (ms == 0) return;
    const ts = Timespec{
        .tv_sec = @intCast(ms / 1000),
        .tv_nsec = @intCast((ms % 1000) * 1_000_000),
    };
    _ = nanosleep(&ts, null);
}

// Clipboard state
const ClipboardSlot = struct {
    in_use: bool = false,
    format: u32 = 0,
    handle: usize = 0,
};
var g_clipboard_open: bool = false;
var g_clipboard_owner: usize = 0;
var g_clipboard_slots: [16]ClipboardSlot = @splat(.{});

// Registered window message / clipboard format atom table
const AtomEntry = struct {
    in_use: bool = false,
    id: u32 = 0,
    name: [128]u8 = @splat(0),
    len: usize = 0,
};
var g_atoms: [64]AtomEntry = @splat(.{});
var g_next_atom_id: u32 = 0xC000;

fn internAtom(name: []const u8) u32 {
    if (name.len == 0) return 0;
    for (&g_atoms) |*a| {
        if (a.in_use and asciiEqlIgnoreCase(a.name[0..a.len], name)) return a.id;
    }
    for (&g_atoms) |*a| {
        if (!a.in_use) {
            const id = g_next_atom_id;
            if (g_next_atom_id < 0xFFFF) g_next_atom_id += 1;
            const n = @min(name.len, a.name.len - 1);
            a.* = .{ .in_use = true, .id = id, .len = n };
            @memcpy(a.name[0..n], name[0..n]);
            return id;
        }
    }
    return 0xC000;
}

// Timer state
const TimerEntry = struct {
    in_use: bool = false,
    hwnd: usize = 0,
    id: usize = 0,
    elapse: u32 = 0,
    callback: usize = 0,
};
var g_timers: [64]TimerEntry = @splat(.{});
var g_next_timer_id: usize = 1;

// Input / mouse / device notify state
var g_mouse_in_pointer: bool = false;
var g_capture_hwnd: usize = 0;
var g_cursor_x: i32 = 0;
var g_cursor_y: i32 = 0;
var g_track_mouse_flags: u32 = 0;
var g_next_dev_notify: usize = 0x5100;

// ============================================================================
// 1. User32 Thunks (69 functions)
// ============================================================================

fn scaleDpi(px_at_96: i32, dpi: u32) i32 {
    const d: i32 = if (dpi == 0) 96 else @intCast(@min(dpi, 960));
    return @divTrunc(px_at_96 * d + 48, 96);
}

pub fn thunkAdjustWindowRectExForDpi(
    lp_rect: ?*Rect,
    dw_style: u32,
    b_menu: i32,
    dw_ex_style: u32,
    dpi: u32,
) callconv(win64_cc) i32 {
    const r = lp_rect orelse return 0;
    var bx: i32 = 0;
    var by: i32 = 0;

    if ((dw_style & WS_THICKFRAME) != 0) {
        bx += scaleDpi(8, dpi);
        by += scaleDpi(8, dpi);
    } else if ((dw_style & WS_DLGFRAME) != 0 or (dw_ex_style & WS_EX_DLGMODALFRAME) != 0) {
        bx += scaleDpi(3, dpi);
        by += scaleDpi(3, dpi);
    } else if ((dw_style & WS_BORDER) != 0) {
        bx += scaleDpi(1, dpi);
        by += scaleDpi(1, dpi);
    }

    if ((dw_ex_style & WS_EX_CLIENTEDGE) != 0) {
        bx += scaleDpi(2, dpi);
        by += scaleDpi(2, dpi);
    } else if ((dw_ex_style & WS_EX_STATICEDGE) != 0) {
        bx += scaleDpi(1, dpi);
        by += scaleDpi(1, dpi);
    }

    var caption_h: i32 = 0;
    if ((dw_style & WS_CAPTION) == WS_CAPTION) {
        caption_h = if ((dw_ex_style & WS_EX_TOOLWINDOW) != 0) scaleDpi(18, dpi) else scaleDpi(23, dpi);
    }
    const menu_h: i32 = if (b_menu != 0) scaleDpi(20, dpi) else 0;

    r.left -= bx;
    r.right += bx;
    r.top -= (by + caption_h + menu_h);
    r.bottom += by;
    return 1;
}

pub fn thunkAllowSetForegroundWindow(_: u32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkOpenClipboard(hwnd_owner: usize) callconv(win64_cc) i32 {
    g_clipboard_open = true;
    g_clipboard_owner = hwnd_owner;
    return 1;
}

pub fn thunkCloseClipboard() callconv(win64_cc) i32 {
    g_clipboard_open = false;
    return 1;
}

pub fn thunkEmptyClipboard() callconv(win64_cc) i32 {
    for (&g_clipboard_slots) |*slot| slot.* = .{};
    return 1;
}

pub fn thunkSetClipboardData(u_format: u32, h_mem: usize) callconv(win64_cc) usize {
    for (&g_clipboard_slots) |*slot| {
        if (slot.in_use and slot.format == u_format) {
            slot.handle = h_mem;
            return h_mem;
        }
    }
    for (&g_clipboard_slots) |*slot| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .format = u_format, .handle = h_mem };
            return h_mem;
        }
    }
    return 0;
}

pub fn thunkGetClipboardData(u_format: u32) callconv(win64_cc) usize {
    for (g_clipboard_slots) |slot| {
        if (slot.in_use and slot.format == u_format) return slot.handle;
    }
    return 0;
}

pub fn thunkIsClipboardFormatAvailable(u_format: u32) callconv(win64_cc) i32 {
    for (g_clipboard_slots) |slot| {
        if (slot.in_use and slot.format == u_format and slot.handle != 0) return 1;
    }
    return 0;
}

pub fn thunkRegisterClipboardFormatW(lpsz_format: ?[*:0]const u16) callconv(win64_cc) u32 {
    const w = lpsz_format orelse return 0;
    const utf8 = path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, w) catch return 0;
    defer std.heap.c_allocator.free(utf8);
    return internAtom(utf8);
}

pub fn thunkCopyRect(dst: ?*Rect, src: ?*const Rect) callconv(win64_cc) i32 {
    const d = dst orelse return 0;
    const s = src orelse return 0;
    d.* = s.*;
    return 1;
}

pub fn thunkOffsetRect(rc: ?*Rect, dx: i32, dy: i32) callconv(win64_cc) i32 {
    const r = rc orelse return 0;
    r.left +%= dx;
    r.right +%= dx;
    r.top +%= dy;
    r.bottom +%= dy;
    return 1;
}

pub fn thunkPtInRect(rc: ?*const Rect, pt_raw: u64) callconv(win64_cc) i32 {
    const r = rc orelse return 0;
    const px: i32 = @bitCast(@as(u32, @truncate(pt_raw)));
    const py: i32 = @bitCast(@as(u32, @truncate(pt_raw >> 32)));
    return if (px >= r.left and px < r.right and py >= r.top and py < r.bottom) 1 else 0;
}

pub fn thunkDestroyCursor(h_cur: usize) callconv(win64_cc) i32 {
    return gui_thunks.destroyCustomCursor(h_cur);
}

pub fn thunkDestroyIcon(_: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkLookupIconIdFromDirectoryEx(_: ?[*]const u8, _: i32, _: i32, _: i32, _: u32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkCreateIconFromResourceEx(_: ?[*]const u8, _: u32, _: i32, _: u32, _: i32, _: i32, _: u32) callconv(win64_cc) usize {
    return 0x1C01;
}

pub const IconInfo = extern struct {
    fIcon: i32 = 1,
    xHotspot: u32 = 0,
    yHotspot: u32 = 0,
    hbmMask: usize = 0,
    hbmColor: usize = 0,
};

pub fn thunkGetIconInfo(_: usize, info_opt: ?*IconInfo) callconv(win64_cc) i32 {
    const info = info_opt orelse return 0;
    info.* = .{};
    return 1;
}

pub fn thunkUnionRect(dst_opt: ?*Rect, r1_opt: ?*const Rect, r2_opt: ?*const Rect) callconv(win64_cc) i32 {
    const dst = dst_opt orelse return 0;
    const r1 = r1_opt orelse return 0;
    const r2 = r2_opt orelse return 0;
    const e1 = r1.left >= r1.right or r1.top >= r1.bottom;
    const e2 = r2.left >= r2.right or r2.top >= r2.bottom;
    if (e1 and e2) {
        dst.* = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
        return 0;
    } else if (e1) {
        dst.* = r2.*;
        return 1;
    } else if (e2) {
        dst.* = r1.*;
        return 1;
    }
    dst.* = .{
        .left = @min(r1.left, r2.left),
        .top = @min(r1.top, r2.top),
        .right = @max(r1.right, r2.right),
        .bottom = @max(r1.bottom, r2.bottom),
    };
    return 1;
}

pub fn thunkInflateRect(r_opt: ?*Rect, dx: i32, dy: i32) callconv(win64_cc) i32 {
    const r = r_opt orelse return 0;
    r.left -= dx;
    r.right += dx;
    r.top -= dy;
    r.bottom += dy;
    return 1;
}

pub fn thunkDialogBoxParamW(_: usize, _: ?*const anyopaque, _: usize, _: usize, _: isize) callconv(win64_cc) isize {
    return -1;
}

pub fn thunkEndDialog(_: usize, _: isize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkSendDlgItemMessageW(_: usize, _: i32, _: u32, _: usize, _: isize) callconv(win64_cc) isize {
    return 0;
}

pub fn thunkSetDlgItemTextA(_: usize, _: i32, _: ?[*:0]const u8) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkSetDlgItemTextW(_: usize, _: i32, _: ?[*:0]const u16) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkSetDlgItemInt(_: usize, _: i32, _: u32, _: i32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkGetDlgItem(_: usize, _: i32) callconv(win64_cc) usize {
    return 0;
}

pub fn thunkGetDlgItemTextA(_: usize, _: i32, buf: ?[*]u8, max_len: i32) callconv(win64_cc) u32 {
    if (buf) |b| {
        if (max_len > 0) b[0] = 0;
    }
    return 0;
}

pub fn thunkGetDlgItemTextW(_: usize, _: i32, buf: ?[*]u16, max_len: i32) callconv(win64_cc) u32 {
    if (buf) |b| {
        if (max_len > 0) b[0] = 0;
    }
    return 0;
}

pub fn thunkGetDisplayConfigBufferSizes(
    _: u32,
    num_path_elems: ?*u32,
    num_mode_elems: ?*u32,
) callconv(win64_cc) i32 {
    if (num_path_elems) |p| p.* = 0;
    if (num_mode_elems) |m| m.* = 0;
    return ERROR_NOT_SUPPORTED;
}

pub fn thunkQueryDisplayConfig(
    _: u32,
    num_path_elems: ?*u32,
    _: ?*anyopaque,
    num_mode_elems: ?*u32,
    _: ?*anyopaque,
    _: ?*u32,
) callconv(win64_cc) i32 {
    if (num_path_elems) |p| p.* = 0;
    if (num_mode_elems) |m| m.* = 0;
    return ERROR_NOT_SUPPORTED;
}

pub fn thunkDisplayConfigGetDeviceInfo(_: ?*anyopaque) callconv(win64_cc) i32 {
    return ERROR_NOT_SUPPORTED;
}

pub fn thunkEnableMouseInPointer(enable: i32) callconv(win64_cc) i32 {
    const on = (enable != 0);
    g_mouse_in_pointer = on;
    gui_thunks.setMouseInPointerEnabled(on);
    return 1;
}

pub fn thunkIsMouseInPointerEnabled() callconv(win64_cc) i32 {
    return if (gui_thunks.isMouseInPointerEnabled()) 1 else 0;
}

pub fn thunkEnumChildWindows(_: usize, _: usize, _: isize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkEnumDisplayDevicesA(
    lp_device: ?[*:0]const u8,
    i_dev_num: u32,
    lp_display_device: ?*DisplayDeviceA,
    _: u32,
) callconv(win64_cc) i32 {
    const dd = lp_display_device orelse return 0;
    const count = gui_thunks.getMonitorCount();
    const saved_cb = dd.cb;
    dd.* = std.mem.zeroes(DisplayDeviceA);
    dd.cb = if (saved_cb != 0) saved_cb else @sizeOf(DisplayDeviceA);

    if (lp_device == null) {
        if (i_dev_num >= count) return 0;
        const mon = gui_thunks.getMonitorByIndex(i_dev_num) orelse return 0;
        var name_buf: [32]u8 = @splat(0);
        const name = std.fmt.bufPrint(&name_buf, "\\\\.\\DISPLAY{d}", .{mon.index + 1}) catch "\\\\.\\DISPLAY1";
        copyAsciiZ(&dd.DeviceName, name);
        copyAsciiZ(&dd.DeviceString, if (mon.primary) "Vodka Primary Display Adapter" else "Vodka Secondary Display Adapter");
        dd.StateFlags = DISPLAY_DEVICE_ACTIVE | DISPLAY_DEVICE_ATTACHED | (if (mon.primary) DISPLAY_DEVICE_PRIMARY_DEVICE else 0);
        copyAsciiZ(&dd.DeviceID, "PCI\\VEN_1002&DEV_0001&SUBSYS_00000000&REV_00");
        copyAsciiZ(&dd.DeviceKey, "\\Registry\\Machine\\System\\CurrentControlSet\\Control\\Video\\{00000000-0000-0000-0000-000000000001}\\0000");
    } else {
        if (i_dev_num > 0) return 0;
        const mon_idx = gui_thunks.parseDisplayDeviceIndexA(lp_device);
        if (mon_idx >= count) return 0;
        var name_buf: [32]u8 = @splat(0);
        const name = std.fmt.bufPrint(&name_buf, "\\\\.\\DISPLAY{d}\\Monitor0", .{mon_idx + 1}) catch "\\\\.\\DISPLAY1\\Monitor0";
        copyAsciiZ(&dd.DeviceName, name);
        copyAsciiZ(&dd.DeviceString, "Generic PnP Monitor");
        dd.StateFlags = DISPLAY_DEVICE_ACTIVE | DISPLAY_DEVICE_ATTACHED;
        copyAsciiZ(&dd.DeviceID, "MONITOR\\VODKA001\\{4d36e96e-e325-11ce-bfc1-08002be10318}\\0000");
        copyAsciiZ(&dd.DeviceKey, "\\Registry\\Machine\\System\\CurrentControlSet\\Control\\Class\\{4d36e96e-e325-11ce-bfc1-08002be10318}\\0000");
    }
    return 1;
}

const MonitorEnumProc = *const fn (usize, usize, *Rect, isize) callconv(win64_cc) i32;

pub fn thunkEnumDisplayMonitors(
    _: usize,
    lprc_clip: ?*const Rect,
    lpfn_enum: usize,
    dw_data: isize,
) callconv(win64_cc) i32 {
    if (lpfn_enum == 0) return 0;
    const cb: MonitorEnumProc = @ptrFromInt(lpfn_enum);
    const count = gui_thunks.getMonitorCount();
    for (0..count) |mi| {
        const mon = gui_thunks.getMonitorByIndex(mi) orelse continue;
        var rc = Rect{
            .left = mon.x,
            .top = mon.y,
            .right = mon.x + @as(i32, @intCast(mon.w)),
            .bottom = mon.y + @as(i32, @intCast(mon.h)),
        };
        if (lprc_clip) |clip| {
            rc.left = @max(rc.left, clip.left);
            rc.top = @max(rc.top, clip.top);
            rc.right = @min(rc.right, clip.right);
            rc.bottom = @min(rc.bottom, clip.bottom);
            if (rc.left >= rc.right or rc.top >= rc.bottom) continue;
        }
        if (cb(gui_thunks.hmonitorForIndex(mi), 0, &rc, dw_data) == 0) break;
    }
    return 1;
}

const DisplayMode = struct {
    width: u32,
    height: u32,
    bpp: u32,
    freq: u32,
    pos_x: i32,
    pos_y: i32,
};

const standard_resolutions = [_][2]u32{
    .{ 1920, 1080 },
    .{ 1280, 720 },
    .{ 1280, 800 },
    .{ 1600, 900 },
    .{ 1920, 1200 },
    .{ 2560, 1080 },
    .{ 2560, 1440 },
    .{ 2560, 1600 },
    .{ 3440, 1440 },
    .{ 3840, 2160 },
    .{ 5120, 1440 },
    .{ 5120, 2160 },
};

const standard_refresh_rates = [_]u32{ 60, 30, 75, 90, 120, 144, 165, 240, 300, 360, 480 };

fn resolveDisplayModeForMonitor(mon_idx: usize, i_mode_num: u32) ?DisplayMode {
    const mon = gui_thunks.getMonitorByIndex(mon_idx) orelse gui_thunks.getMonitorByIndex(0) orelse return null;
    const native_w = mon.w;
    const native_h = mon.h;
    const native_hz = mon.hz;
    if (i_mode_num == ENUM_CURRENT_SETTINGS) {
        const active_sz = gui_thunks.getMonitorActiveSize(mon.index);
        const active_hz = gui_thunks.getMonitorActiveHz(mon.index);
        return .{ .width = active_sz.w, .height = active_sz.h, .bpp = 32, .freq = active_hz, .pos_x = mon.x, .pos_y = mon.y };
    }
    if (i_mode_num == ENUM_REGISTRY_SETTINGS) {
        return .{ .width = native_w, .height = native_h, .bpp = 32, .freq = native_hz, .pos_x = mon.x, .pos_y = mon.y };
    }
    var res_list: [standard_resolutions.len + 1][2]u32 = undefined;
    var res_count: usize = 0;
    var native_in_list = false;
    for (standard_resolutions) |r| {
        if (r[0] <= native_w and r[1] <= native_h) {
            res_list[res_count] = r;
            res_count += 1;
            if (r[0] == native_w and r[1] == native_h) native_in_list = true;
        }
    }
    if (!native_in_list) {
        res_list[res_count] = .{ native_w, native_h };
        res_count += 1;
    }

    var hz_list: [standard_refresh_rates.len + 1]u32 = undefined;
    var hz_count: usize = 0;
    var native_hz_in_list = false;
    for (standard_refresh_rates) |hz| {
        hz_list[hz_count] = hz;
        hz_count += 1;
        if (hz == native_hz) native_hz_in_list = true;
    }
    if (!native_hz_in_list) {
        hz_list[hz_count] = native_hz;
        hz_count += 1;
    }

    const total: usize = res_count * hz_count;
    if (i_mode_num >= total) return null;
    const rate_idx = i_mode_num / res_count;
    const res_idx = i_mode_num % res_count;
    return .{
        .width = res_list[res_idx][0],
        .height = res_list[res_idx][1],
        .bpp = 32,
        .freq = hz_list[rate_idx],
        .pos_x = mon.x,
        .pos_y = mon.y,
    };
}

pub fn thunkEnumDisplaySettingsA(
    lp_device: ?[*:0]const u8,
    i_mode_num: u32,
    lp_dev_mode: ?*DevModeA,
) callconv(win64_cc) i32 {
    const dm = lp_dev_mode orelse return 0;
    const mon_idx = gui_thunks.parseDisplayDeviceIndexA(lp_device);
    const mode = resolveDisplayModeForMonitor(mon_idx, i_mode_num) orelse return 0;
    dm.* = std.mem.zeroes(DevModeA);
    var dev_buf: [32]u8 = @splat(0);
    const dev_str = std.fmt.bufPrint(&dev_buf, "DISPLAY{d}", .{mon_idx + 1}) catch "DISPLAY1";
    copyAsciiZ(&dm.dmDeviceName, dev_str);
    dm.dmSpecVersion = 0x0401;
    dm.dmDriverVersion = 0x0401;
    dm.dmSize = @sizeOf(DevModeA);
    dm.dmFields = DM_POSITION | DM_BITSPERPEL | DM_PELSWIDTH | DM_PELSHEIGHT | DM_DISPLAYFREQUENCY;
    dm.dmPosition = .{ .x = mode.pos_x, .y = mode.pos_y };
    dm.dmLogPixels = 96;
    dm.dmBitsPerPel = mode.bpp;
    dm.dmPelsWidth = mode.width;
    dm.dmPelsHeight = mode.height;
    dm.dmDisplayFrequency = mode.freq;
    return 1;
}

pub fn thunkEnumDisplaySettingsW(
    lp_device: ?[*:0]const u16,
    i_mode_num: u32,
    lp_dev_mode: ?*DevModeW,
) callconv(win64_cc) i32 {
    const dm = lp_dev_mode orelse return 0;
    const mon_idx = gui_thunks.parseDisplayDeviceIndexW(lp_device);
    const mode = resolveDisplayModeForMonitor(mon_idx, i_mode_num) orelse return 0;
    dm.* = std.mem.zeroes(DevModeW);
    var dev_buf: [32]u8 = @splat(0);
    const dev_str = std.fmt.bufPrint(&dev_buf, "DISPLAY{d}", .{mon_idx + 1}) catch "DISPLAY1";
    _ = copyAsciiToUtf16Z(&dm.dmDeviceName, dev_str);
    dm.dmSpecVersion = 0x0401;
    dm.dmDriverVersion = 0x0401;
    dm.dmSize = @sizeOf(DevModeW);
    dm.dmFields = DM_POSITION | DM_BITSPERPEL | DM_PELSWIDTH | DM_PELSHEIGHT | DM_DISPLAYFREQUENCY;
    dm.dmPosition = .{ .x = mode.pos_x, .y = mode.pos_y };
    dm.dmLogPixels = 96;
    dm.dmBitsPerPel = mode.bpp;
    dm.dmPelsWidth = mode.width;
    dm.dmPelsHeight = mode.height;
    dm.dmDisplayFrequency = mode.freq;
    return 1;
}

pub fn thunkChangeDisplaySettingsW(lp_dev_mode: ?*const DevModeW, dw_flags: u32) callconv(win64_cc) i32 {
    return thunkChangeDisplaySettingsExW(null, lp_dev_mode, 0, dw_flags, null);
}

pub fn thunkChangeDisplaySettingsExW(
    lp_device: ?[*:0]const u16,
    lp_dev_mode: ?*const DevModeW,
    _: usize,
    dw_flags: u32,
    _: ?*anyopaque,
) callconv(win64_cc) i32 {
    if ((dw_flags & 0x00000002) != 0) return 0; // CDS_TEST
    const mon_idx = gui_thunks.parseDisplayDeviceIndexW(lp_device);
    const dm = lp_dev_mode orelse {
        gui_thunks.resetDisplayModeOverrideForMonitor(mon_idx);
        return 0;
    };
    const w: u32 = if ((dm.dmFields & DM_PELSWIDTH) != 0) dm.dmPelsWidth else 0;
    const h: u32 = if ((dm.dmFields & DM_PELSHEIGHT) != 0) dm.dmPelsHeight else 0;
    const hz: u32 = if ((dm.dmFields & DM_DISPLAYFREQUENCY) != 0) dm.dmDisplayFrequency else 0;
    if (w >= 320 and h >= 200) {
        gui_thunks.setDisplayModeOverrideForMonitor(mon_idx, w, h, hz);
    }
    return 0; // DISP_CHANGE_SUCCESSFUL
}

pub fn thunkChangeDisplaySettingsA(lp_dev_mode: ?*const DevModeA, dw_flags: u32) callconv(win64_cc) i32 {
    return thunkChangeDisplaySettingsExA(null, lp_dev_mode, 0, dw_flags, null);
}

pub fn thunkChangeDisplaySettingsExA(
    lp_device: ?[*:0]const u8,
    lp_dev_mode: ?*const DevModeA,
    _: usize,
    dw_flags: u32,
    _: ?*anyopaque,
) callconv(win64_cc) i32 {
    if ((dw_flags & 0x00000002) != 0) return 0; // CDS_TEST
    const mon_idx = gui_thunks.parseDisplayDeviceIndexA(lp_device);
    const dm = lp_dev_mode orelse {
        gui_thunks.resetDisplayModeOverrideForMonitor(mon_idx);
        return 0;
    };
    const w: u32 = if ((dm.dmFields & DM_PELSWIDTH) != 0) dm.dmPelsWidth else 0;
    const h: u32 = if ((dm.dmFields & DM_PELSHEIGHT) != 0) dm.dmPelsHeight else 0;
    const hz: u32 = if ((dm.dmFields & DM_DISPLAYFREQUENCY) != 0) dm.dmDisplayFrequency else 0;
    if (w >= 320 and h >= 200) {
        gui_thunks.setDisplayModeOverrideForMonitor(mon_idx, w, h, hz);
    }
    return 0; // DISP_CHANGE_SUCCESSFUL
}

const EnumWndProc = *const fn (usize, isize) callconv(win64_cc) i32;

pub fn thunkEnumThreadWindows(_: u32, lpfn: usize, l_param: isize) callconv(win64_cc) i32 {
    if (lpfn == 0) return 0;
    const hwnd = gui_thunks.thunkGetForegroundWindow();
    if (hwnd != 0) {
        const cb: EnumWndProc = @ptrFromInt(lpfn);
        return if (cb(hwnd, l_param) != 0) 1 else 0;
    }
    return 1;
}

pub fn thunkEnumWindows(lp_enum_func: usize, l_param: isize) callconv(win64_cc) i32 {
    if (lp_enum_func == 0) return 0;
    const hwnd = gui_thunks.thunkGetForegroundWindow();
    if (hwnd != 0) {
        const cb: EnumWndProc = @ptrFromInt(lp_enum_func);
        return if (cb(hwnd, l_param) != 0) 1 else 0;
    }
    return 1;
}

pub fn thunkGetActiveWindow() callconv(win64_cc) usize {
    return gui_thunks.thunkGetForegroundWindow();
}

pub fn thunkGetCaretBlinkTime() callconv(win64_cc) u32 {
    return 530;
}

pub fn thunkGetClassNameW(hwnd: usize, lp_class_name: ?[*]u16, n_max_count: i32) callconv(win64_cc) i32 {
    if (hwnd == 0) return 0;
    const dst = lp_class_name orelse return 0;
    if (n_max_count <= 0) return 0;
    const cls = gui_thunks.getWindowClassName(hwnd) orelse return 0;
    const n = copyAsciiToUtf16Z(dst[0..@intCast(n_max_count)], cls);
    return @intCast(n);
}

pub fn thunkGetDoubleClickTime() callconv(win64_cc) u32 {
    return 500;
}

fn scancodeToKeyName(sc: u8) []const u8 {
    return switch (sc) {
        0x01 => "Esc",
        0x02 => "1",
        0x03 => "2",
        0x04 => "3",
        0x05 => "4",
        0x06 => "5",
        0x07 => "6",
        0x08 => "7",
        0x09 => "8",
        0x0A => "9",
        0x0B => "0",
        0x0C => "-",
        0x0D => "=",
        0x0E => "Backspace",
        0x0F => "Tab",
        0x10 => "Q",
        0x11 => "W",
        0x12 => "E",
        0x13 => "R",
        0x14 => "T",
        0x15 => "Y",
        0x16 => "U",
        0x17 => "I",
        0x18 => "O",
        0x19 => "P",
        0x1A => "[",
        0x1B => "]",
        0x1C => "Enter",
        0x1D => "Ctrl",
        0x1E => "A",
        0x1F => "S",
        0x20 => "D",
        0x21 => "F",
        0x22 => "G",
        0x23 => "H",
        0x24 => "J",
        0x25 => "K",
        0x26 => "L",
        0x27 => ";",
        0x28 => "'",
        0x29 => "`",
        0x2A => "Shift",
        0x2B => "\\",
        0x2C => "Z",
        0x2D => "X",
        0x2E => "C",
        0x2F => "V",
        0x30 => "B",
        0x31 => "N",
        0x32 => "M",
        0x33 => ",",
        0x34 => ".",
        0x35 => "/",
        0x36 => "Right Shift",
        0x38 => "Alt",
        0x39 => "Space",
        0x3A => "Caps Lock",
        0x3B => "F1",
        0x3C => "F2",
        0x3D => "F3",
        0x3E => "F4",
        0x3F => "F5",
        0x40 => "F6",
        0x41 => "F7",
        0x42 => "F8",
        0x43 => "F9",
        0x44 => "F10",
        0x57 => "F11",
        0x58 => "F12",
        0x47 => "Home",
        0x48 => "Up",
        0x49 => "Page Up",
        0x4B => "Left",
        0x4D => "Right",
        0x4F => "End",
        0x50 => "Down",
        0x51 => "Page Down",
        0x52 => "Insert",
        0x53 => "Delete",
        else => "Key",
    };
}

pub fn thunkGetKeyNameTextA(l_param: i32, lp_string: ?[*]u8, cch_size: i32) callconv(win64_cc) i32 {
    const dst = lp_string orelse return 0;
    if (cch_size <= 0) return 0;
    const sc: u8 = @truncate(@as(u32, @bitCast(l_param)) >> 16);
    const label = scancodeToKeyName(sc);
    const n = @min(label.len, @as(usize, @intCast(cch_size)) - 1);
    @memcpy(dst[0..n], label[0..n]);
    dst[n] = 0;
    return @intCast(n);
}

pub fn thunkGetKeyNameTextW(l_param: i32, lp_string: ?[*]u16, cch_size: i32) callconv(win64_cc) i32 {
    const dst = lp_string orelse return 0;
    if (cch_size <= 0) return 0;
    const sc: u8 = @truncate(@as(u32, @bitCast(l_param)) >> 16);
    const label = scancodeToKeyName(sc);
    const n = copyAsciiToUtf16Z(dst[0..@intCast(cch_size)], label);
    return @intCast(n);
}

pub fn thunkGetKeyboardLayout(_: u32) callconv(win64_cc) usize {
    return 0x04090409;
}

pub fn thunkGetKeyboardLayoutNameW(pwsz_klid: ?[*]u16) callconv(win64_cc) i32 {
    const dst = pwsz_klid orelse return 0;
    _ = copyAsciiToUtf16Z(dst[0..9], "00000409");
    return 1;
}

pub fn thunkGetMessageExtraInfo() callconv(win64_cc) isize {
    return 0;
}

pub fn thunkGetParent(_: usize) callconv(win64_cc) usize {
    return 0;
}

pub fn thunkGetPointerInfo(pointer_id: u32, p_info: ?*anyopaque) callconv(win64_cc) i32 {
    const out: ?*gui_thunks.PointerInfo = if (p_info) |p| @ptrCast(@alignCast(p)) else null;
    return gui_thunks.getPointerInfo(pointer_id, out);
}

pub fn thunkGetPointerType(_: u32, p_type: ?*u32) callconv(win64_cc) i32 {
    const out = p_type orelse return 0;
    out.* = 4; // PT_MOUSE
    return 1;
}

pub fn thunkGetPointerDevices(p_count: ?*u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    if (p_count) |c| c.* = 0;
    return 1;
}

pub fn thunkGetPointerTouchOrPenInfo(_: u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    return 0;
}

pub fn thunkGetPointerTouchOrPenInfoHistory(_: u32, p_count: ?*u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    if (p_count) |c| c.* = 0;
    return 0;
}

pub fn thunkGetProcessDefaultLayout(pdw_default_layout: ?*u32) callconv(win64_cc) i32 {
    const out = pdw_default_layout orelse return 0;
    out.* = 0;
    return 1;
}

pub fn thunkGetRawInputBuffer(p_data: ?*anyopaque, pcb_size: ?*u32, cb_hdr: u32) callconv(win64_cc) u32 {
    const S = struct { var n: u32 = 0; };
    if (S.n < 5) {
        S.n += 1;
        gui_thunks.inputTrace("vodka-in: GetRawInputBuffer #{d} p={*} hdr={d}\n", .{ S.n, p_data, cb_hdr });
    }
    if (p_data == null) {
        if (pcb_size) |sz| sz.* = 0;
        return 0;
    }
    return 0;
}

pub fn thunkGetRawInputData(hraw: usize, ui_command: u32, p_data: ?*anyopaque, pcb_size: ?*u32, cb_size_header: u32) callconv(win64_cc) u32 {
    return gui_thunks.thunkGetRawInputData(hraw, ui_command, p_data, pcb_size, cb_size_header);
}

pub fn thunkGetRawInputDeviceInfoW(hdev: usize, ui_cmd: u32, p_data: ?*anyopaque, pcb_size: ?*u32) callconv(win64_cc) u32 {
    return gui_thunks.thunkGetRawInputDeviceInfoW(hdev, ui_cmd, p_data, pcb_size);
}

pub fn thunkGetRawInputDeviceList(p_list: ?*anyopaque, pui_num_devices: ?*u32, cb_size: u32) callconv(win64_cc) u32 {
    return gui_thunks.thunkGetRawInputDeviceList(p_list, pui_num_devices, cb_size);
}

pub fn thunkGetUserObjectInformationA(
    _: usize,
    n_index: i32,
    pv_info: ?*anyopaque,
    n_length: u32,
    lpn_length_needed: ?*u32,
) callconv(win64_cc) i32 {
    switch (n_index) {
        1 => { // UOI_FLAGS
            const need: u32 = @sizeOf(UserObjectFlags);
            if (lpn_length_needed) |ln| ln.* = need;
            if (pv_info == null or n_length < need) return 0;
            const flags = UserObjectFlags{ .fInherit = 0, .fReserved = 0, .dwFlags = 1 };
            const dst: [*]u8 = @ptrCast(pv_info.?);
            @memcpy(dst[0..need], std.mem.asBytes(&flags));
            return 1;
        },
        2, 3 => { // UOI_NAME, UOI_TYPE
            const str: []const u8 = if (n_index == 2) "Default" else "Desktop";
            const need: u32 = @intCast(str.len + 1);
            if (lpn_length_needed) |ln| ln.* = need;
            if (pv_info == null or n_length < need) return 0;
            const dst: [*]u8 = @ptrCast(pv_info.?);
            @memcpy(dst[0..str.len], str);
            dst[str.len] = 0;
            return 1;
        },
        else => {
            if (lpn_length_needed) |ln| ln.* = 0;
            return 0;
        },
    }
}

pub fn thunkGetWindowPlacement(hwnd: usize, lpwndpl: ?*WindowPlacement) callconv(win64_cc) i32 {
    const wp = lpwndpl orelse return 0;
    var rc = Rect{ .left = 0, .top = 0, .right = 1280, .bottom = 720 };
    var win_rc: Rect = undefined;
    if (hwnd != 0 and gui_thunks.thunkGetWindowRect(hwnd, &win_rc) != 0 and win_rc.right > win_rc.left and win_rc.bottom > win_rc.top) {
        rc = win_rc;
    }
    wp.* = .{
        .length = @sizeOf(WindowPlacement),
        .flags = 0,
        .showCmd = 1, // SW_SHOWNORMAL
        .ptMinPosition = .{ .x = -1, .y = -1 },
        .ptMaxPosition = .{ .x = -1, .y = -1 },
        .rcNormalPosition = rc,
    };
    return 1;
}

pub fn thunkIsIconic(_: usize) callconv(win64_cc) i32 {
    return 0;
}

pub fn thunkSetTimer(hwnd: usize, n_id_event: usize, u_elapse: u32, lp_timer_func: usize) callconv(win64_cc) usize {
    const eff_id: usize = if (n_id_event != 0) n_id_event else blk: {
        const id = g_next_timer_id;
        g_next_timer_id += 1;
        break :blk id;
    };
    for (&g_timers) |*t| {
        if (t.in_use and t.hwnd == hwnd and t.id == eff_id) {
            t.elapse = u_elapse;
            t.callback = lp_timer_func;
            return eff_id;
        }
    }
    for (&g_timers) |*t| {
        if (!t.in_use) {
            t.* = .{ .in_use = true, .hwnd = hwnd, .id = eff_id, .elapse = u_elapse, .callback = lp_timer_func };
            return eff_id;
        }
    }
    return eff_id;
}

pub fn thunkKillTimer(hwnd: usize, u_id_event: usize) callconv(win64_cc) i32 {
    for (&g_timers) |*t| {
        if (t.in_use and t.hwnd == hwnd and t.id == u_id_event) {
            t.in_use = false;
            return 1;
        }
    }
    return 0;
}

pub fn thunkLoadImageW(hinst: usize, name: ?*const anyopaque, img_type: u32, _: i32, _: i32, fu_load: u32) callconv(win64_cc) usize {
    // IMAGE_CURSOR = 2; LR_LOADFROMFILE = 0x0010
    if (img_type == 2) {
        if ((fu_load & 0x0010) != 0 and name != null and @intFromPtr(name.?) >= 0x10000) {
            const wptr: [*:0]const u16 = @ptrCast(@alignCast(name.?));
            if (path_mod.utf16ZToUtf8Alloc(std.heap.c_allocator, wptr)) |utf8| {
                defer std.heap.c_allocator.free(utf8);
                return gui_thunks.loadCursorFromFilePath(utf8);
            } else |_| {}
        }
        return gui_thunks.thunkLoadCursor(hinst, name);
    }
    return 0x3200 + @as(usize, img_type);
}

const VkScPair = struct { vk: u8, sc: u8 };
const g_vk_sc_table = [_]VkScPair{
    .{ .vk = 0x1B, .sc = 0x01 }, // VK_ESCAPE
    .{ .vk = '1', .sc = 0x02 },
    .{ .vk = '2', .sc = 0x03 },
    .{ .vk = '3', .sc = 0x04 },
    .{ .vk = '4', .sc = 0x05 },
    .{ .vk = '5', .sc = 0x06 },
    .{ .vk = '6', .sc = 0x07 },
    .{ .vk = '7', .sc = 0x08 },
    .{ .vk = '8', .sc = 0x09 },
    .{ .vk = '9', .sc = 0x0A },
    .{ .vk = '0', .sc = 0x0B },
    .{ .vk = 0xBD, .sc = 0x0C }, // VK_OEM_MINUS
    .{ .vk = 0xBB, .sc = 0x0D }, // VK_OEM_PLUS
    .{ .vk = 0x08, .sc = 0x0E }, // VK_BACK
    .{ .vk = 0x09, .sc = 0x0F }, // VK_TAB
    .{ .vk = 'Q', .sc = 0x10 },
    .{ .vk = 'W', .sc = 0x11 },
    .{ .vk = 'E', .sc = 0x12 },
    .{ .vk = 'R', .sc = 0x13 },
    .{ .vk = 'T', .sc = 0x14 },
    .{ .vk = 'Y', .sc = 0x15 },
    .{ .vk = 'U', .sc = 0x16 },
    .{ .vk = 'I', .sc = 0x17 },
    .{ .vk = 'O', .sc = 0x18 },
    .{ .vk = 'P', .sc = 0x19 },
    .{ .vk = 0xDB, .sc = 0x1A }, // VK_OEM_4 '['
    .{ .vk = 0xDD, .sc = 0x1B }, // VK_OEM_6 ']'
    .{ .vk = 0x0D, .sc = 0x1C }, // VK_RETURN
    .{ .vk = 0x11, .sc = 0x1D }, // VK_CONTROL
    .{ .vk = 'A', .sc = 0x1E },
    .{ .vk = 'S', .sc = 0x1F },
    .{ .vk = 'D', .sc = 0x20 },
    .{ .vk = 'F', .sc = 0x21 },
    .{ .vk = 'G', .sc = 0x22 },
    .{ .vk = 'H', .sc = 0x23 },
    .{ .vk = 'J', .sc = 0x24 },
    .{ .vk = 'K', .sc = 0x25 },
    .{ .vk = 'L', .sc = 0x26 },
    .{ .vk = 0xBA, .sc = 0x27 }, // VK_OEM_1 ';'
    .{ .vk = 0xDE, .sc = 0x28 }, // VK_OEM_7 '''
    .{ .vk = 0xC0, .sc = 0x29 }, // VK_OEM_3 '`'
    .{ .vk = 0x10, .sc = 0x2A }, // VK_SHIFT
    .{ .vk = 0xDC, .sc = 0x2B }, // VK_OEM_5 '\'
    .{ .vk = 'Z', .sc = 0x2C },
    .{ .vk = 'X', .sc = 0x2D },
    .{ .vk = 'C', .sc = 0x2E },
    .{ .vk = 'V', .sc = 0x2F },
    .{ .vk = 'B', .sc = 0x30 },
    .{ .vk = 'N', .sc = 0x31 },
    .{ .vk = 'M', .sc = 0x32 },
    .{ .vk = 0xBC, .sc = 0x33 }, // VK_OEM_COMMA
    .{ .vk = 0xBE, .sc = 0x34 }, // VK_OEM_PERIOD
    .{ .vk = 0xBF, .sc = 0x35 }, // VK_OEM_2 '/'
    .{ .vk = 0xA1, .sc = 0x36 }, // VK_RSHIFT
    .{ .vk = 0x12, .sc = 0x38 }, // VK_MENU
    .{ .vk = 0x20, .sc = 0x39 }, // VK_SPACE
    .{ .vk = 0x14, .sc = 0x3A }, // VK_CAPITAL
    .{ .vk = 0x70, .sc = 0x3B }, // VK_F1
    .{ .vk = 0x71, .sc = 0x3C }, // VK_F2
    .{ .vk = 0x72, .sc = 0x3D }, // VK_F3
    .{ .vk = 0x73, .sc = 0x3E }, // VK_F4
    .{ .vk = 0x74, .sc = 0x3F }, // VK_F5
    .{ .vk = 0x75, .sc = 0x40 }, // VK_F6
    .{ .vk = 0x76, .sc = 0x41 }, // VK_F7
    .{ .vk = 0x77, .sc = 0x42 }, // VK_F8
    .{ .vk = 0x78, .sc = 0x43 }, // VK_F9
    .{ .vk = 0x79, .sc = 0x44 }, // VK_F10
    .{ .vk = 0x7A, .sc = 0x57 }, // VK_F11
    .{ .vk = 0x7B, .sc = 0x58 }, // VK_F12
    .{ .vk = 0x24, .sc = 0x47 }, // VK_HOME
    .{ .vk = 0x26, .sc = 0x48 }, // VK_UP
    .{ .vk = 0x21, .sc = 0x49 }, // VK_PRIOR (PgUp)
    .{ .vk = 0x25, .sc = 0x4B }, // VK_LEFT
    .{ .vk = 0x27, .sc = 0x4D }, // VK_RIGHT
    .{ .vk = 0x23, .sc = 0x4F }, // VK_END
    .{ .vk = 0x28, .sc = 0x50 }, // VK_DOWN
    .{ .vk = 0x22, .sc = 0x51 }, // VK_NEXT (PgDn)
    .{ .vk = 0x2D, .sc = 0x52 }, // VK_INSERT
    .{ .vk = 0x2E, .sc = 0x53 }, // VK_DELETE
    .{ .vk = 0x60, .sc = 0x52 }, // VK_NUMPAD0
    .{ .vk = 0x61, .sc = 0x4F }, // VK_NUMPAD1
    .{ .vk = 0x62, .sc = 0x50 }, // VK_NUMPAD2
    .{ .vk = 0x63, .sc = 0x51 }, // VK_NUMPAD3
    .{ .vk = 0x64, .sc = 0x4B }, // VK_NUMPAD4
    .{ .vk = 0x65, .sc = 0x4C }, // VK_NUMPAD5
    .{ .vk = 0x66, .sc = 0x4D }, // VK_NUMPAD6
    .{ .vk = 0x67, .sc = 0x47 }, // VK_NUMPAD7
    .{ .vk = 0x68, .sc = 0x48 }, // VK_NUMPAD8
    .{ .vk = 0x69, .sc = 0x49 }, // VK_NUMPAD9
    .{ .vk = 0x6A, .sc = 0x37 }, // VK_MULTIPLY
    .{ .vk = 0x6B, .sc = 0x4E }, // VK_ADD
    .{ .vk = 0x6D, .sc = 0x4A }, // VK_SUBTRACT
    .{ .vk = 0x6E, .sc = 0x53 }, // VK_DECIMAL
    .{ .vk = 0x6F, .sc = 0x35 }, // VK_DIVIDE
};

fn vkToUnshiftedChar(vk: u32) u32 {
    if (vk >= 'A' and vk <= 'Z') return vk;
    if (vk >= '0' and vk <= '9') return vk;
    return switch (vk) {
        0x08 => 0x08,
        0x09 => '\t',
        0x0D => '\r',
        0x20 => ' ',
        0xBA => ';',
        0xBB => '=',
        0xBC => ',',
        0xBD => '-',
        0xBE => '.',
        0xBF => '/',
        0xC0 => '`',
        0xDB => '[',
        0xDC => '\\',
        0xDD => ']',
        0xDE => '\'',
        else => 0,
    };
}

pub fn thunkMapVirtualKeyA(u_code: u32, u_map_type: u32) callconv(win64_cc) u32 {
    switch (u_map_type) {
        0, 4 => { // MAPVK_VK_TO_VSC / MAPVK_VK_TO_VSC_EX
            const eff_vk: u32 = switch (u_code) {
                0xA0 => 0x10, // VK_LSHIFT -> VK_SHIFT
                0xA2, 0xA3 => 0x11, // VK_L/RCONTROL
                0xA4, 0xA5 => 0x12, // VK_L/RMENU
                else => u_code,
            };
            for (g_vk_sc_table) |p| {
                if (p.vk == eff_vk) return p.sc;
            }
            return 0;
        },
        1, 3 => { // MAPVK_VSC_TO_VK / MAPVK_VSC_TO_VK_EX
            const sc = u_code & 0xFF;
            if (u_map_type == 3) {
                if (sc == 0x2A) return 0xA0; // VK_LSHIFT
                if (sc == 0x36) return 0xA1; // VK_RSHIFT
                if (sc == 0x1D) return 0xA2; // VK_LCONTROL
                if (sc == 0x38) return 0xA4; // VK_LMENU
            }
            for (g_vk_sc_table) |p| {
                if (p.sc == sc) return p.vk;
            }
            return 0;
        },
        2 => { // MAPVK_VK_TO_CHAR
            return vkToUnshiftedChar(u_code);
        },
        else => return 0,
    }
}

pub fn thunkMapVirtualKeyExA(u_code: u32, u_map_type: u32, _: usize) callconv(win64_cc) u32 {
    return thunkMapVirtualKeyA(u_code, u_map_type);
}

pub fn thunkMapVirtualKeyExW(u_code: u32, u_map_type: u32, _: usize) callconv(win64_cc) u32 {
    return thunkMapVirtualKeyA(u_code, u_map_type);
}

pub fn thunkToUnicodeEx(
    w_virt_key: u32,
    w_scan_code: u32,
    lp_key_state: ?[*]const u8,
    pwsz_buff: ?[*]u16,
    cch_buff: i32,
    w_flags: u32,
    _: usize,
) callconv(win64_cc) i32 {
    return thunkToUnicode(w_virt_key, w_scan_code, lp_key_state, pwsz_buff, cch_buff, w_flags);
}

pub fn thunkMapVirtualKeyW(u_code: u32, u_map_type: u32) callconv(win64_cc) u32 {
    return thunkMapVirtualKeyA(u_code, u_map_type);
}

pub fn thunkToUnicode(
    w_virt_key: u32,
    _: u32,
    lp_key_state: ?[*]const u8,
    pwsz_buff: ?[*]u16,
    cch_buff: i32,
    _: u32,
) callconv(win64_cc) i32 {
    const out = pwsz_buff orelse return 0;
    if (cch_buff <= 0) return 0;
    const shifted = if (lp_key_state) |ks| ((ks[0x10] & 0x80) != 0) else false;

    var ch: u16 = 0;
    if (w_virt_key >= 'A' and w_virt_key <= 'Z') {
        ch = if (shifted) @intCast(w_virt_key) else @intCast(w_virt_key + 32);
    } else if (w_virt_key >= '0' and w_virt_key <= '9') {
        const shifted_digits = ")!@#$%^&*(";
        ch = if (shifted) shifted_digits[w_virt_key - '0'] else @intCast(w_virt_key);
    } else {
        ch = switch (w_virt_key) {
            0x08 => 0x08,
            0x09 => '\t',
            0x0D => '\r',
            0x20 => ' ',
            0xBA => if (shifted) ':' else ';',
            0xBB => if (shifted) '+' else '=',
            0xBC => if (shifted) '<' else ',',
            0xBD => if (shifted) '_' else '-',
            0xBE => if (shifted) '>' else '.',
            0xBF => if (shifted) '?' else '/',
            0xC0 => if (shifted) '~' else '`',
            0xDB => if (shifted) '{' else '[',
            0xDC => if (shifted) '|' else '\\',
            0xDD => if (shifted) '}' else ']',
            0xDE => if (shifted) '"' else '\'',
            else => 0,
        };
    }

    if (ch == 0) return 0;
    out[0] = ch;
    if (cch_buff > 1) out[1] = 0;
    return 1;
}

pub fn thunkMonitorFromPoint(pt_packed: u64, _: u32) callconv(win64_cc) usize {
    const px: i32 = @bitCast(@as(u32, @truncate(pt_packed)));
    const py: i32 = @bitCast(@as(u32, @truncate(pt_packed >> 32)));
    return gui_thunks.hmonitorForIndex(gui_thunks.findMonitorIndexForPoint(px, py));
}

pub fn thunkMonitorFromRect(lprc: ?*const Rect, _: u32) callconv(win64_cc) usize {
    const rc = lprc orelse return PRIMARY_HMONITOR;
    const cx = rc.left + @divTrunc(rc.right - rc.left, 2);
    const cy = rc.top + @divTrunc(rc.bottom - rc.top, 2);
    return gui_thunks.hmonitorForIndex(gui_thunks.findMonitorIndexForPoint(cx, cy));
}

pub fn thunkMsgWaitForMultipleObjects(
    n_count: u32,
    p_handles: ?[*]const usize,
    _: i32,
    dw_milliseconds: u32,
    _: u32,
) callconv(win64_cc) u32 {
    gui_thunks.pumpWaylandEvents();
    if (gui_thunks.hasQueuedMessages()) return WAIT_OBJECT_0 + n_count;
    if (n_count > 0) {
        if (p_handles) |hs| {
            const wait_cap: u32 = if (dw_milliseconds == INFINITE) 10 else @min(dw_milliseconds, 50);
            const rc = os_thunks.thunkWaitForSingleObject(hs[0], wait_cap);
            if (rc == WAIT_OBJECT_0) return WAIT_OBJECT_0;
            gui_thunks.pumpWaylandEvents();
            if (gui_thunks.hasQueuedMessages()) return WAIT_OBJECT_0 + n_count;
            return if (dw_milliseconds == INFINITE) WAIT_OBJECT_0 + n_count else WAIT_TIMEOUT;
        }
    }
    if (dw_milliseconds == 0) return WAIT_TIMEOUT;
    if (dw_milliseconds == INFINITE) {
        sleepMs(1);
        return WAIT_OBJECT_0;
    }
    sleepMs(@min(dw_milliseconds, 16));
    gui_thunks.pumpWaylandEvents();
    if (gui_thunks.hasQueuedMessages()) return WAIT_OBJECT_0 + n_count;
    return WAIT_TIMEOUT;
}

pub fn thunkMsgWaitForMultipleObjectsEx(
    n_count: u32,
    p_handles: ?[*]const usize,
    dw_milliseconds: u32,
    dw_wake_mask: u32,
    _: u32,
) callconv(win64_cc) u32 {
    return thunkMsgWaitForMultipleObjects(n_count, p_handles, 0, dw_milliseconds, dw_wake_mask);
}

pub fn thunkRegisterDeviceNotificationW(_: usize, _: ?*const anyopaque, _: u32) callconv(win64_cc) usize {
    const h = g_next_dev_notify;
    g_next_dev_notify += 1;
    return h;
}

pub fn thunkUnregisterDeviceNotification(_: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkRegisterRawInputDevices(p_devs: ?*const anyopaque, num: u32, cb_size: u32) callconv(win64_cc) i32 {
    const RawInputDev = extern struct { usage_page: u16, usage: u16, flags: u32, target: usize };
    if (p_devs) |p| {
        const arr: [*]const RawInputDev = @ptrCast(@alignCast(p));
        for (0..@min(num, 16)) |i| {
            gui_thunks.registerRawInputDevice(arr[i].usage_page, arr[i].usage, arr[i].flags, arr[i].target);
            gui_thunks.inputTrace("vodka-in: RegRawInput[{d}/{d}]: page=0x{x} usage=0x{x} flags=0x{x} target=0x{x} cb={d}\n", .{
                i, num, arr[i].usage_page, arr[i].usage, arr[i].flags, arr[i].target, cb_size,
            });
        }
    } else {
        gui_thunks.inputTrace("vodka-in: RegRawInput NULL num={d} cb={d}\n", .{ num, cb_size });
    }
    return 1;
}

pub fn thunkRegisterWindowMessageA(lp_string: ?[*:0]const u8) callconv(win64_cc) u32 {
    const s = lp_string orelse return 0;
    return internAtom(std.mem.span(s));
}

pub fn thunkSetCapture(hwnd: usize) callconv(win64_cc) usize {
    g_capture_hwnd = hwnd;
    return gui_thunks.thunkSetCapture(hwnd);
}

pub fn thunkReleaseCapture() callconv(win64_cc) i32 {
    g_capture_hwnd = 0;
    return gui_thunks.thunkReleaseCapture();
}

pub fn thunkSendMessageTimeoutA(
    hwnd: usize,
    msg: u32,
    w_param: usize,
    l_param: isize,
    _: u32,
    _: u32,
    lpdw_result: ?*usize,
) callconv(win64_cc) isize {
    const res: isize = if (hwnd != 0) gui_thunks.thunkSendMessageW(hwnd, msg, w_param, l_param) else 0;
    if (lpdw_result) |out| out.* = @bitCast(res);
    return 1;
}

pub fn thunkSetCursorPos(x: i32, y: i32) callconv(win64_cc) i32 {
    g_cursor_x = x;
    g_cursor_y = y;
    return gui_thunks.thunkSetCursorPos(x, y);
}

pub fn thunkTrackMouseEvent(lp_event_track: ?*TrackMouseEventStruct) callconv(win64_cc) i32 {
    const tme = lp_event_track orelse return 0;
    if ((tme.dwFlags & 0x40000000) != 0) { // TME_QUERY
        tme.dwFlags = g_track_mouse_flags;
    } else if ((tme.dwFlags & 0x80000000) != 0) { // TME_CANCEL
        g_track_mouse_flags &= ~(tme.dwFlags & 0x7FFFFFFF);
    } else {
        g_track_mouse_flags |= tme.dwFlags;
    }
    return 1;
}

pub fn thunkValidateRect(_: usize, _: ?*const Rect) callconv(win64_cc) i32 {
    return 1;
}

// ============================================================================
// 2. SHCore Thunk
// ============================================================================

pub fn thunkGetDpiForMonitor(_: usize, _: u32, dpi_x: ?*u32, dpi_y: ?*u32) callconv(win64_cc) i32 {
    const x = dpi_x orelse return E_INVALIDARG;
    const y = dpi_y orelse return E_INVALIDARG;
    x.* = 96;
    y.* = 96;
    return S_OK;
}

// ============================================================================
// 3. GDI32 Thunks (4 functions)
// ============================================================================

pub fn thunkGetDeviceCaps(_: usize, index: i32) callconv(win64_cc) i32 {
    const disp = gui_thunks.getPrimaryDisplaySize();
    return switch (index) {
        0 => 0x4000, // DRIVERVERSION
        2 => 1, // TECHNOLOGY (DT_RASDISPLAY)
        4 => 527, // HORZSIZE (mm)
        6 => 296, // VERTSIZE (mm)
        8 => @intCast(disp.w), // HORZRES
        10 => @intCast(disp.h), // VERTRES
        12 => 32, // BITSPIXEL
        14 => 1, // PLANES
        16, 18, 24 => -1, // NUMBRUSHES, NUMPENS, NUMCOLORS
        40, 42 => 36, // ASPECTX, ASPECTY
        44 => 51, // ASPECTXY
        88 => 96, // LOGPIXELSX
        90 => 96, // LOGPIXELSY
        108 => 24, // COLORRES
        116 => @intCast(gui_thunks.getPrimaryRefreshHz()), // VREFRESH
        117 => @intCast(disp.h), // DESKTOPVERTRES
        118 => @intCast(disp.w), // DESKTOPHORZRES
        119 => 1, // BLTALIGNMENT
        120 => 3, // SHADEBLENDCAPS
        else => 0,
    };
}

pub fn thunkChoosePixelFormat(_: usize, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkSetPixelFormat(_: usize, _: i32, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkSwapBuffers(_: usize) callconv(win64_cc) i32 {
    return 1;
}

// ============================================================================
// 4. DWMAPI Thunks (2 functions)
// ============================================================================

pub fn thunkDwmGetWindowAttribute(
    hwnd: usize,
    dw_attribute: u32,
    pv_attribute: ?*anyopaque,
    cb_attribute: u32,
) callconv(win64_cc) i32 {
    const pv = pv_attribute orelse return E_INVALIDARG;
    if (cb_attribute > 0) {
        const bytes: [*]u8 = @ptrCast(pv);
        @memset(bytes[0..cb_attribute], 0);
    }
    if (dw_attribute == 9 and cb_attribute >= @sizeOf(Rect)) { // DWMWA_EXTENDED_FRAME_BOUNDS
        var rc = Rect{ .left = 0, .top = 0, .right = 1280, .bottom = 720 };
        if (hwnd != 0) _ = gui_thunks.thunkGetWindowRect(hwnd, &rc);
        const dst: [*]u8 = @ptrCast(pv);
        @memcpy(dst[0..@sizeOf(Rect)], std.mem.asBytes(&rc));
    }
    return S_OK;
}

pub fn thunkDwmSetWindowAttribute(_: usize, _: u32, _: ?*const anyopaque, _: u32) callconv(win64_cc) i32 {
    return S_OK;
}

// ============================================================================
// 5. OpenGL32 Thunks (6 functions)
// ============================================================================

pub fn thunkWglCreateContext(_: usize) callconv(win64_cc) usize {
    return 0;
}

pub fn thunkWglDeleteContext(_: usize) callconv(win64_cc) i32 {
    return 0;
}

pub fn thunkWglGetCurrentContext() callconv(win64_cc) usize {
    return 0;
}

pub fn thunkWglGetCurrentDC() callconv(win64_cc) usize {
    return 0;
}

pub fn thunkWglGetProcAddress(_: ?[*:0]const u8) callconv(win64_cc) usize {
    return 0;
}

pub fn thunkWglMakeCurrent(_: usize, _: usize) callconv(win64_cc) i32 {
    return 0;
}

// ============================================================================
// 6. IMM32 Thunks (8 functions)
// ============================================================================

pub fn thunkImmAssociateContext(_: usize, _: usize) callconv(win64_cc) usize {
    return 0;
}

pub fn thunkImmAssociateContextEx(_: usize, _: usize, _: u32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkImmGetCompositionStringW(_: usize, _: u32, _: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    return 0;
}

pub fn thunkImmGetContext(_: usize) callconv(win64_cc) usize {
    return 0;
}

pub fn thunkImmGetConversionStatus(_: usize, lp_conv: ?*u32, lp_sent: ?*u32) callconv(win64_cc) i32 {
    if (lp_conv) |c| c.* = 0;
    if (lp_sent) |s| s.* = 0;
    return 0;
}

pub fn thunkImmNotifyIME(_: usize, _: u32, _: u32, _: u32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkImmReleaseContext(_: usize, _: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkImmSetCompositionStringW(
    _: usize,
    _: u32,
    _: ?*const anyopaque,
    _: u32,
    _: ?*const anyopaque,
    _: u32,
) callconv(win64_cc) i32 {
    return 0;
}

// ============================================================================
// 7. HID (14), SetupAPI (5), and UIAutomationCore (7) Thunks
// ============================================================================

const HIDP_STATUS_INVALID_PREPARSED_DATA: i32 = @bitCast(@as(u32, 0xC0110001));

pub fn thunkHidDFreePreparsedData(_: ?*anyopaque) callconv(win64_cc) u8 {
    return 1;
}

pub fn thunkHidDGetAttributes(_: usize, _: ?*anyopaque) callconv(win64_cc) u8 {
    return 0;
}

pub fn thunkHidDGetHidGuid(hid_guid: ?*Guid) callconv(win64_cc) void {
    const g = hid_guid orelse return;
    // {4D1E55B2-F16F-11CF-88CB-001111000030}
    g.* = .{
        .data1 = 0x4D1E55B2,
        .data2 = 0xF16F,
        .data3 = 0x11CF,
        .data4 = .{ 0x88, 0xCB, 0x00, 0x11, 0x11, 0x00, 0x00, 0x30 },
    };
}

pub fn thunkHidDGetManufacturerString(_: usize, _: ?*anyopaque, _: u32) callconv(win64_cc) u8 {
    return 0;
}

pub fn thunkHidDGetPreparsedData(_: usize, preparsed: ?*?*anyopaque) callconv(win64_cc) u8 {
    if (preparsed) |p| p.* = null;
    return 0;
}

pub fn thunkHidDGetProductString(_: usize, _: ?*anyopaque, _: u32) callconv(win64_cc) u8 {
    return 0;
}

pub fn thunkHidDGetSerialNumberString(_: usize, _: ?*anyopaque, _: u32) callconv(win64_cc) u8 {
    return 0;
}

pub fn thunkHidPGetButtonCaps(_: u32, _: ?*anyopaque, len: ?*u16, _: ?*anyopaque) callconv(win64_cc) i32 {
    if (len) |l| l.* = 0;
    return HIDP_STATUS_INVALID_PREPARSED_DATA;
}

pub fn thunkHidPGetCaps(_: ?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return HIDP_STATUS_INVALID_PREPARSED_DATA;
}

pub fn thunkHidPGetData(_: u32, _: ?*anyopaque, len: ?*u32, _: ?*anyopaque, _: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    if (len) |l| l.* = 0;
    return HIDP_STATUS_INVALID_PREPARSED_DATA;
}

pub fn thunkHidPGetValueCaps(_: u32, _: ?*anyopaque, len: ?*u16, _: ?*anyopaque) callconv(win64_cc) i32 {
    if (len) |l| l.* = 0;
    return HIDP_STATUS_INVALID_PREPARSED_DATA;
}

pub fn thunkHidPMaxDataListLength(_: u32, _: ?*anyopaque) callconv(win64_cc) u32 {
    return 0;
}

pub fn thunkHidPSetUsageValue(_: u32, _: u16, _: u16, _: u16, _: u32, _: ?*anyopaque, _: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    return HIDP_STATUS_INVALID_PREPARSED_DATA;
}

pub fn thunkHidPSetUsages(_: u32, _: u16, _: u16, _: ?*u16, _: ?*u32, _: ?*anyopaque, _: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    return HIDP_STATUS_INVALID_PREPARSED_DATA;
}

// SetupAPI
pub fn thunkSetupDiDestroyDeviceInfoList(_: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkSetupDiEnumDeviceInfo(_: usize, _: u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    os_thunks.thunkSetLastError(ERROR_NO_MORE_ITEMS);
    return 0;
}

pub fn thunkSetupDiEnumDeviceInterfaces(_: usize, _: ?*const anyopaque, _: ?*const Guid, _: u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    os_thunks.thunkSetLastError(ERROR_NO_MORE_ITEMS);
    return 0;
}

pub fn thunkSetupDiGetClassDevsA(_: ?*const Guid, _: ?[*:0]const u8, _: usize, _: u32) callconv(win64_cc) usize {
    return 0x70001; // Empty device info set handle (matches SetupDiGetClassDevsW)
}

pub fn thunkSetupDiGetDeviceInterfaceDetailW(
    _: usize,
    _: ?*const anyopaque,
    _: ?*anyopaque,
    _: u32,
    req_size: ?*u32,
    _: ?*anyopaque,
) callconv(win64_cc) i32 {
    if (req_size) |rs| rs.* = 0;
    os_thunks.thunkSetLastError(ERROR_NO_MORE_ITEMS);
    return 0;
}

// UIAutomationCore
pub fn thunkUiaClientsAreListening() callconv(win64_cc) i32 {
    return 0;
}

pub fn thunkUiaHostProviderFromHwnd(_: usize, pp_provider: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (pp_provider) |pp| pp.* = null;
    return E_NOTIMPL;
}

pub fn thunkUiaRaiseAutomationEvent(_: ?*anyopaque, _: i32) callconv(win64_cc) i32 {
    return S_OK;
}

pub fn thunkUiaRaiseAutomationPropertyChangedEvent(_: ?*anyopaque, _: i32, _: ?*const anyopaque, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return S_OK;
}

pub fn thunkUiaRaiseNotificationEvent(_: ?*anyopaque, _: i32, _: i32, _: ?*const anyopaque, _: ?*const anyopaque) callconv(win64_cc) i32 {
    return S_OK;
}

pub fn thunkUiaRaiseStructureChangedEvent(_: ?*anyopaque, _: i32, _: ?*const i32, _: i32) callconv(win64_cc) i32 {
    return S_OK;
}

pub fn thunkUiaReturnRawElementProvider(_: usize, _: usize, _: isize, _: ?*anyopaque) callconv(win64_cc) isize {
    return 0;
}

// ============================================================================
// 8. WinMM WaveIn / WaveOut Thunks (17 functions)
// ============================================================================

const MMSYSERR_NOERROR: u32 = 0;
const MMSYSERR_BADDEVICEID: u32 = 2;
const WHDR_DONE: u32 = 0x00000001;
const WHDR_PREPARED: u32 = 0x00000002;

pub fn thunkWaveInGetNumDevs() callconv(win64_cc) u32 {
    return audio_thunks.thunkWaveInGetNumDevs();
}

pub fn thunkWaveInGetDevCapsA(u_device_id: usize, pwic: ?*anyopaque, cbwic: u32) callconv(win64_cc) u32 {
    return audio_thunks.thunkWaveInGetDevCapsA(u_device_id, pwic, cbwic);
}

pub fn thunkWaveInGetDevCapsW(u_device_id: usize, pwic: ?*anyopaque, cbwic: u32) callconv(win64_cc) u32 {
    return audio_thunks.thunkWaveInGetDevCapsW(u_device_id, pwic, cbwic);
}

pub fn thunkWaveInOpen(phwi: ?*usize, u_device_id: u32, pwfx: ?*const anyopaque, dw_callback: usize, dw_instance: usize, fdw_open: u32) callconv(win64_cc) u32 {
    return audio_thunks.thunkWaveInOpen(phwi, u_device_id, @ptrCast(@alignCast(pwfx)), dw_callback, dw_instance, fdw_open);
}

pub fn thunkWaveInClose(hwi: usize) callconv(win64_cc) u32 {
    return audio_thunks.thunkWaveInClose(hwi);
}

pub fn thunkWaveInPrepareHeader(hwi: usize, pwh: ?*WaveHdr, cbwh: u32) callconv(win64_cc) u32 {
    return audio_thunks.thunkWaveInPrepareHeader(hwi, @ptrCast(pwh), cbwh);
}

pub fn thunkWaveInUnprepareHeader(hwi: usize, pwh: ?*WaveHdr, cbwh: u32) callconv(win64_cc) u32 {
    return audio_thunks.thunkWaveInUnprepareHeader(hwi, @ptrCast(pwh), cbwh);
}

pub fn thunkWaveInAddBuffer(hwi: usize, pwh: ?*WaveHdr, cbwh: u32) callconv(win64_cc) u32 {
    return audio_thunks.thunkWaveInAddBuffer(hwi, @ptrCast(pwh), cbwh);
}

pub fn thunkWaveInStart(hwi: usize) callconv(win64_cc) u32 {
    return audio_thunks.thunkWaveInStart(hwi);
}

pub fn thunkWaveInReset(hwi: usize) callconv(win64_cc) u32 {
    return audio_thunks.thunkWaveInReset(hwi);
}

pub fn thunkWaveOutGetDevCapsA(u_device_id: usize, pwoc: ?*anyopaque, cbwoc: u32) callconv(win64_cc) u32 {
    return audio_thunks.thunkWaveOutGetDevCapsA(u_device_id, pwoc, cbwoc);
}

pub fn thunkWaveOutGetDevCapsW(u_device_id: usize, pwoc: ?*anyopaque, cbwoc: u32) callconv(win64_cc) u32 {
    return audio_thunks.thunkWaveOutGetDevCapsW(u_device_id, pwoc, cbwoc);
}

pub fn thunkWaveOutGetPosition(_: usize, pmmt: ?*MmTime, cbmmt: u32) callconv(win64_cc) u32 {
    if (pmmt) |m| {
        if (cbmmt >= @sizeOf(MmTime)) {
            @memset(&m.u, 0);
        }
    }
    return MMSYSERR_NOERROR;
}

pub fn thunkWaveOutPrepareHeader(_: usize, pwh: ?*WaveHdr, _: u32) callconv(win64_cc) u32 {
    if (pwh) |h| h.dwFlags |= WHDR_PREPARED;
    return MMSYSERR_NOERROR;
}

pub fn thunkWaveOutUnprepareHeader(_: usize, pwh: ?*WaveHdr, _: u32) callconv(win64_cc) u32 {
    if (pwh) |h| h.dwFlags &= ~WHDR_PREPARED;
    return MMSYSERR_NOERROR;
}

pub fn thunkWaveOutWrite(_: usize, pwh: ?*WaveHdr, _: u32) callconv(win64_cc) u32 {
    if (pwh) |h| h.dwFlags |= WHDR_DONE;
    return MMSYSERR_NOERROR;
}

pub fn thunkWaveOutReset(_: usize) callconv(win64_cc) u32 {
    return MMSYSERR_NOERROR;
}

// ============================================================================
// 9. WS2_32 Thunks (Named + Full Standard Winsock2 Ordinals)
// ============================================================================

fn winFamilyToLinux(af: i32) c_int {
    return if (af == AF_INET6_WIN) AF_INET6_LINUX else af;
}

fn linuxFamilyToWin(af: c_int) i32 {
    return if (af == AF_INET6_LINUX) AF_INET6_WIN else af;
}

fn patchSockaddrFamilyToWin(buf: [*]u8, len: usize) void {
    if (len < 2) return;
    if (os_thunks.is_freebsd) {
        const bsd_fam: u16 = buf[1];
        const win_fam: u16 = if (bsd_fam == AF_INET6_LINUX) AF_INET6_WIN else bsd_fam;
        std.mem.writeInt(u16, buf[0..2], win_fam, .little);
        return;
    }
    const fam = std.mem.readInt(u16, buf[0..2], .little);
    if (fam == AF_INET6_LINUX) {
        std.mem.writeInt(u16, buf[0..2], AF_INET6_WIN, .little);
    }
}

pub fn thunkGetaddrinfo(
    p_node: ?[*:0]const u8,
    p_service: ?[*:0]const u8,
    p_hints: ?*const WinAddrInfoA,
    pp_result: ?*?*WinAddrInfoA,
) callconv(win64_cc) i32 {
    const out = pp_result orelse return 10022; // WSAEINVAL
    out.* = null;

    var lhints: LinuxAddrInfo = std.mem.zeroes(LinuxAddrInfo);
    const lhints_ptr: ?*const LinuxAddrInfo = if (p_hints) |h| blk: {
        lhints.ai_flags = h.ai_flags;
        lhints.ai_family = winFamilyToLinux(h.ai_family);
        lhints.ai_socktype = h.ai_socktype;
        lhints.ai_protocol = h.ai_protocol;
        break :blk &lhints;
    } else null;

    var lres: ?*LinuxAddrInfo = null;
    const rc = getaddrinfo(p_node, p_service, lhints_ptr, &lres);
    if (rc != 0) {
        net_input_thunks.thunkWSASetLastError(11001); // WSAHOST_NOT_FOUND
        return 11001;
    }
    defer if (lres) |r| freeaddrinfo(r);

    const alloc = std.heap.c_allocator;
    var head: ?*WinAddrInfoA = null;
    var tail: ?*WinAddrInfoA = null;
    var cur = lres;
    while (cur) |node| : (cur = node.ai_next) {
        const w = alloc.create(WinAddrInfoA) catch {
            thunkFreeaddrinfo(head);
            return 8; // WSA_NOT_ENOUGH_MEMORY
        };
        w.* = std.mem.zeroes(WinAddrInfoA);
        w.ai_flags = node.ai_flags;
        w.ai_family = linuxFamilyToWin(node.ai_family);
        w.ai_socktype = node.ai_socktype;
        w.ai_protocol = node.ai_protocol;
        w.ai_addrlen = node.ai_addrlen;

        if (node.ai_addr != null and node.ai_addrlen > 0) {
            const abuf = alloc.alloc(u8, node.ai_addrlen) catch {
                alloc.destroy(w);
                thunkFreeaddrinfo(head);
                return 8;
            };
            const src: [*]const u8 = @ptrCast(node.ai_addr.?);
            @memcpy(abuf, src[0..node.ai_addrlen]);
            patchSockaddrFamilyToWin(abuf.ptr, abuf.len);
            w.ai_addr = abuf.ptr;
        }
        if (node.ai_canonname) |cn| {
            const cspan = std.mem.span(cn);
            if (alloc.dupeSentinel(u8, cspan, 0)) |dup| {
                w.ai_canonname = dup.ptr;
            } else |_| {}
        }

        if (tail) |t| {
            t.ai_next = w;
            tail = w;
        } else {
            head = w;
            tail = w;
        }
    }

    out.* = head;
    return 0;
}

pub fn thunkFreeaddrinfo(p_addr_info: ?*WinAddrInfoA) callconv(win64_cc) void {
    const alloc = std.heap.c_allocator;
    var cur = p_addr_info;
    while (cur) |node| {
        const next = node.ai_next;
        if (node.ai_addr != null and node.ai_addrlen > 0) {
            const p: [*]u8 = @ptrCast(node.ai_addr.?);
            alloc.free(p[0..node.ai_addrlen]);
        }
        if (node.ai_canonname) |cn| {
            alloc.free(std.mem.span(cn));
        }
        alloc.destroy(node);
        cur = next;
    }
}

pub fn thunkGetnameinfo(
    p_sockaddr: ?*const anyopaque,
    sockaddr_len: i32,
    p_node_buf: ?[*]u8,
    node_buf_size: u32,
    p_serv_buf: ?[*]u8,
    serv_buf_size: u32,
    flags: i32,
) callconv(win64_cc) i32 {
    const sa = p_sockaddr orelse return 10022;
    if (sockaddr_len <= 0 or sockaddr_len > 128) return 10022;
    var local_sa: [128]u8 = @splat(0);
    const slen: usize = @intCast(sockaddr_len);
    const src: [*]const u8 = @ptrCast(sa);
    @memcpy(local_sa[0..slen], src[0..slen]);
    if (slen >= 2) {
        const fam = std.mem.readInt(u16, local_sa[0..2], .little);
        if (os_thunks.is_freebsd) {
            local_sa[0] = @intCast(@min(slen, 255));
            local_sa[1] = @intCast(winFamilyToLinux(@intCast(fam)));
        } else if (fam == AF_INET6_WIN) {
            std.mem.writeInt(u16, local_sa[0..2], AF_INET6_LINUX, .little);
        }
    }
    const rc = getnameinfo(&local_sa, @intCast(slen), p_node_buf, node_buf_size, p_serv_buf, serv_buf_size, flags);
    if (rc != 0) {
        net_input_thunks.thunkWSASetLastError(11001);
        return 11001;
    }
    return 0;
}

pub fn thunkGetAddrInfoExW(
    p_name: ?[*:0]const u16,
    p_service: ?[*:0]const u16,
    _: u32,
    _: ?*const Guid,
    hints: ?*const WinAddrInfoExW,
    pp_result: ?*?*WinAddrInfoExW,
    _: ?*const anyopaque,
    _: ?*anyopaque,
    _: ?*const anyopaque,
    lp_handle: ?*usize,
) callconv(win64_cc) i32 {
    const out = pp_result orelse return 10022;
    out.* = null;
    if (lp_handle) |lh| lh.* = 0;

    const alloc = std.heap.c_allocator;
    const node_z: ?[:0]u8 = if (p_name) |wn| blk: {
        const u = path_mod.utf16ZToUtf8Alloc(alloc, wn) catch return 8;
        defer alloc.free(u);
        break :blk alloc.dupeSentinel(u8, u, 0) catch return 8;
    } else null;
    defer if (node_z) |nz| alloc.free(nz);

    const serv_z: ?[:0]u8 = if (p_service) |ws| blk: {
        const u = path_mod.utf16ZToUtf8Alloc(alloc, ws) catch return 8;
        defer alloc.free(u);
        break :blk alloc.dupeSentinel(u8, u, 0) catch return 8;
    } else null;
    defer if (serv_z) |sz| alloc.free(sz);

    var lhints: LinuxAddrInfo = std.mem.zeroes(LinuxAddrInfo);
    const lhints_ptr: ?*const LinuxAddrInfo = if (hints) |h| blk: {
        lhints.ai_flags = h.ai_flags;
        lhints.ai_family = winFamilyToLinux(h.ai_family);
        lhints.ai_socktype = h.ai_socktype;
        lhints.ai_protocol = h.ai_protocol;
        break :blk &lhints;
    } else null;

    var lres: ?*LinuxAddrInfo = null;
    const rc = getaddrinfo(
        if (node_z) |nz| nz.ptr else null,
        if (serv_z) |sz| sz.ptr else null,
        lhints_ptr,
        &lres,
    );
    if (rc != 0) {
        net_input_thunks.thunkWSASetLastError(11001);
        return 11001;
    }
    defer if (lres) |r| freeaddrinfo(r);

    var head: ?*WinAddrInfoExW = null;
    var tail: ?*WinAddrInfoExW = null;
    var cur = lres;
    while (cur) |node| : (cur = node.ai_next) {
        const w = alloc.create(WinAddrInfoExW) catch {
            thunkFreeAddrInfoExW(head);
            return 8;
        };
        w.* = std.mem.zeroes(WinAddrInfoExW);
        w.ai_flags = node.ai_flags;
        w.ai_family = linuxFamilyToWin(node.ai_family);
        w.ai_socktype = node.ai_socktype;
        w.ai_protocol = node.ai_protocol;
        w.ai_addrlen = node.ai_addrlen;

        if (node.ai_addr != null and node.ai_addrlen > 0) {
            const abuf = alloc.alloc(u8, node.ai_addrlen) catch {
                alloc.destroy(w);
                thunkFreeAddrInfoExW(head);
                return 8;
            };
            const src: [*]const u8 = @ptrCast(node.ai_addr.?);
            @memcpy(abuf, src[0..node.ai_addrlen]);
            patchSockaddrFamilyToWin(abuf.ptr, abuf.len);
            w.ai_addr = abuf.ptr;
        }
        if (node.ai_canonname) |cn| {
            const cspan = std.mem.span(cn);
            if (alloc.allocSentinel(u16, cspan.len, 0)) |wcn| {
                for (cspan, 0..) |ch, idx| wcn[idx] = ch;
                w.ai_canonname = wcn.ptr;
            } else |_| {}
        }

        if (tail) |t| {
            t.ai_next = w;
            tail = w;
        } else {
            head = w;
            tail = w;
        }
    }

    out.* = head;
    return 0;
}

pub fn thunkFreeAddrInfoExW(p_addr_info: ?*WinAddrInfoExW) callconv(win64_cc) void {
    const alloc = std.heap.c_allocator;
    var cur = p_addr_info;
    while (cur) |node| {
        const next = node.ai_next;
        if (node.ai_addr != null and node.ai_addrlen > 0) {
            const p: [*]u8 = @ptrCast(node.ai_addr.?);
            alloc.free(p[0..node.ai_addrlen]);
        }
        if (node.ai_canonname) |cn| {
            alloc.free(std.mem.span(cn));
        }
        alloc.destroy(node);
        cur = next;
    }
}

pub fn thunkGetAddrInfoExCancel(_: ?*usize) callconv(win64_cc) i32 {
    return 0;
}

// WSA Event table
const WsaEventSlot = struct {
    in_use: bool = false,
    handle: usize = 0,
    signaled: bool = false,
    sock_fd: c_int = -1,
    net_events: i32 = 0,
};
var g_wsa_events: [64]WsaEventSlot = @splat(.{});
var g_next_wsa_event: usize = 0x90001;

fn findWsaEvent(h: usize) ?*WsaEventSlot {
    for (&g_wsa_events) |*e| {
        if (e.in_use and e.handle == h) return e;
    }
    return null;
}

pub fn thunkWSACreateEvent() callconv(win64_cc) usize {
    for (&g_wsa_events) |*e| {
        if (!e.in_use) {
            const h = g_next_wsa_event;
            g_next_wsa_event += 1;
            e.* = .{ .in_use = true, .handle = h, .signaled = false, .sock_fd = -1, .net_events = 0 };
            return h;
        }
    }
    return 0;
}

pub fn thunkWSACloseEvent(h_event: usize) callconv(win64_cc) i32 {
    const ev = findWsaEvent(h_event) orelse return 0;
    ev.in_use = false;
    return 1;
}

pub fn thunkWSAResetEvent(h_event: usize) callconv(win64_cc) i32 {
    const ev = findWsaEvent(h_event) orelse return 0;
    ev.signaled = false;
    return 1;
}

pub fn thunkWSAEventSelect(s: usize, h_event_object: usize, l_network_events: i32) callconv(win64_cc) i32 {
    if (l_network_events != 0) {
        const fd: c_int = @intCast(s);
        const cur = fcntl(fd, F_GETFL, @as(c_int, 0));
        if (cur >= 0) _ = fcntl(fd, F_SETFL, cur | O_NONBLOCK);
    }
    if (findWsaEvent(h_event_object)) |ev| {
        ev.sock_fd = if (l_network_events != 0) @intCast(s) else -1;
        ev.net_events = l_network_events;
    }
    return 0;
}

pub fn thunkWSAEnumNetworkEvents(
    s: usize,
    h_event_object: usize,
    lp_network_events: ?*WsaNetworkEvents,
) callconv(win64_cc) i32 {
    const out = lp_network_events orelse return -1;
    out.* = std.mem.zeroes(WsaNetworkEvents);
    if (findWsaEvent(h_event_object)) |ev| {
        ev.signaled = false;
    }
    var pfd = [1]net_input_thunks.PollFd{.{
        .fd = @intCast(s),
        .events = 0x0001 | 0x0004, // POLLIN | POLLOUT
        .revents = 0,
    }};
    if (poll(&pfd, 1, 0) > 0) {
        if ((pfd[0].revents & 0x0001) != 0) out.lNetworkEvents |= 0x01; // FD_READ
        if ((pfd[0].revents & 0x0004) != 0) out.lNetworkEvents |= 0x02; // FD_WRITE
        if ((pfd[0].revents & 0x0010) != 0) out.lNetworkEvents |= 0x20; // FD_CLOSE
    }
    return 0;
}

pub fn thunkWSAWaitForMultipleEvents(
    c_events: u32,
    lph_events: ?[*]const usize,
    _: i32,
    dw_timeout: u32,
    _: i32,
) callconv(win64_cc) u32 {
    const evs = lph_events orelse return WAIT_TIMEOUT;
    if (c_events == 0) return WAIT_TIMEOUT;
    const count = @min(@as(usize, c_events), 64);

    var pfds: [64]net_input_thunks.PollFd = undefined;
    var pfd_to_ev: [64]usize = undefined;
    var npfds: usize = 0;

    for (0..count) |i| {
        if (findWsaEvent(evs[i])) |slot| {
            if (slot.signaled) return WAIT_OBJECT_0 + @as(u32, @intCast(i));
            if (slot.sock_fd >= 0 and slot.net_events != 0) {
                var mask: i16 = 0;
                if ((slot.net_events & 0x09) != 0) mask |= 0x0001; // FD_READ | FD_ACCEPT -> POLLIN
                if ((slot.net_events & 0x12) != 0) mask |= 0x0004; // FD_WRITE | FD_CONNECT -> POLLOUT
                pfds[npfds] = .{ .fd = slot.sock_fd, .events = mask, .revents = 0 };
                pfd_to_ev[npfds] = i;
                npfds += 1;
            }
        }
    }

    const wait_ms: c_int = if (dw_timeout == INFINITE) 50 else @intCast(@min(dw_timeout, 50));
    if (npfds > 0) {
        if (poll(&pfds, npfds, wait_ms) > 0) {
            for (0..npfds) |k| {
                if (pfds[k].revents != 0) return WAIT_OBJECT_0 + @as(u32, @intCast(pfd_to_ev[k]));
            }
        }
        return WAIT_TIMEOUT;
    }

    if (dw_timeout > 0) sleepMs(@min(dw_timeout, 50));
    return WAIT_TIMEOUT;
}

pub fn thunkWSAIoctl(
    s: usize,
    dw_io_control_code: u32,
    lpv_in_buf: ?*const anyopaque,
    cb_in_buf: u32,
    _: ?*anyopaque,
    _: u32,
    lpcb_bytes_returned: ?*u32,
    _: ?*anyopaque,
    _: ?*const anyopaque,
) callconv(win64_cc) i32 {
    if (lpcb_bytes_returned) |b| b.* = 0;
    if (dw_io_control_code == 0x8004667E) { // FIONBIO
        if (lpv_in_buf != null and cb_in_buf >= 4) {
            var val: u32 = 0;
            const src: [*]const u8 = @ptrCast(lpv_in_buf.?);
            @memcpy(std.mem.asBytes(&val), src[0..4]);
            return net_input_thunks.thunkIoctlsocket(s, @bitCast(dw_io_control_code), &val);
        }
        return -1;
    }
    if (dw_io_control_code == 0xC8000006) { // SIO_GET_EXTENSION_FUNCTION_POINTER
        net_input_thunks.thunkWSASetLastError(10045); // WSAEOPNOTSUPP
        return -1;
    }
    return 0;
}

pub fn thunkWSASocketA(
    af: i32,
    sock_type: i32,
    protocol: i32,
    _: ?*const anyopaque,
    _: u32,
    _: u32,
) callconv(win64_cc) usize {
    return net_input_thunks.thunkSocket(winFamilyToLinux(af), sock_type, protocol);
}

pub fn thunkWSASocketW(
    af: i32,
    sock_type: i32,
    protocol: i32,
    lp_proto_info: ?*const anyopaque,
    g: u32,
    dw_flags: u32,
) callconv(win64_cc) usize {
    return thunkWSASocketA(af, sock_type, protocol, lp_proto_info, g, dw_flags);
}

pub fn thunkWSARecv(
    s: usize,
    lp_buffers: ?[*]WsaBuf,
    dw_buffer_count: u32,
    lp_number_of_bytes_recvd: ?*u32,
    lp_flags: ?*u32,
    _: ?*anyopaque,
    _: ?*const anyopaque,
) callconv(win64_cc) i32 {
    const bufs = lp_buffers orelse return -1;
    const flags: c_int = if (lp_flags) |f| @intCast(f.*) else 0;
    var total: u32 = 0;
    for (0..dw_buffer_count) |i| {
        const b = bufs[i].buf orelse continue;
        if (bufs[i].len == 0) continue;
        const n = recv(@intCast(s), b, bufs[i].len, flags);
        if (n < 0) {
            if (total > 0) break;
            net_input_thunks.thunkWSASetLastError(10035); // WSAEWOULDBLOCK
            return -1;
        }
        total += @intCast(n);
        if (n < bufs[i].len) break;
    }
    if (lp_number_of_bytes_recvd) |out| out.* = total;
    return 0;
}

pub fn thunkWSASend(
    s: usize,
    lp_buffers: ?[*]const WsaBuf,
    dw_buffer_count: u32,
    lp_number_of_bytes_sent: ?*u32,
    dw_flags: u32,
    _: ?*anyopaque,
    _: ?*const anyopaque,
) callconv(win64_cc) i32 {
    const bufs = lp_buffers orelse return -1;
    var total: u32 = 0;
    for (0..dw_buffer_count) |i| {
        const b = bufs[i].buf orelse continue;
        if (bufs[i].len == 0) continue;
        const n = send(@intCast(s), b, bufs[i].len, @intCast(dw_flags));
        if (n < 0) {
            if (total > 0) break;
            net_input_thunks.thunkWSASetLastError(10035);
            return -1;
        }
        total += @intCast(n);
    }
    if (lp_number_of_bytes_sent) |out| out.* = total;
    return 0;
}

pub fn thunkWSARecvFrom(
    s: usize,
    lp_buffers: ?[*]WsaBuf,
    dw_buffer_count: u32,
    lp_number_of_bytes_recvd: ?*u32,
    lp_flags: ?*u32,
    lp_from: ?*anyopaque,
    lp_fromlen: ?*i32,
    lp_overlapped: ?*anyopaque,
    _: ?*const anyopaque,
) callconv(win64_cc) i32 {
    if (s == INVALID_HANDLE_VALUE) {
        net_input_thunks.thunkWSASetLastError(10038); // WSAENOTSOCK
        return -1;
    }
    const bufs = lp_buffers orelse {
        net_input_thunks.thunkWSASetLastError(10014); // WSAEFAULT
        return -1;
    };
    const flags: c_int = if (lp_flags) |f| @intCast(f.*) else 0;
    var iovs: [64]PosixIoVec = undefined;
    var iov_count: usize = 0;
    for (0..dw_buffer_count) |i| {
        if (iov_count >= iovs.len) break;
        const b = bufs[i].buf orelse continue;
        iovs[iov_count] = .{ .iov_base = @ptrCast(b), .iov_len = bufs[i].len };
        iov_count += 1;
    }
    var msg: PosixMsgHdr = .{
        .msg_name = if (lp_from != null and lp_fromlen != null) lp_from else null,
        .msg_namelen = if (lp_from != null and lp_fromlen != null) (if (lp_fromlen.?.* > 0) @intCast(lp_fromlen.?.*) else 0) else 0,
        .msg_iov = if (iov_count > 0) &iovs else null,
        .msg_iovlen = iov_count,
    };
    const n = recvmsg(@intCast(s), &msg, flags);
    if (n < 0) {
        net_input_thunks.thunkWSASetLastError(10035); // WSAEWOULDBLOCK
        return -1;
    }
    if (lp_from) |faddr| {
        if (msg.msg_namelen >= 2) patchSockaddrFamilyToWin(@ptrCast(faddr), msg.msg_namelen);
    }
    if (lp_fromlen) |fl| fl.* = @intCast(msg.msg_namelen);
    const total: u32 = @intCast(n);
    if (lp_number_of_bytes_recvd) |out| out.* = total;
    if (lp_overlapped) |ov_raw| {
        const ov: [*]usize = @ptrCast(@alignCast(ov_raw));
        ov[0] = 0; // Internal = STATUS_SUCCESS
        ov[1] = total; // InternalHigh = bytes transferred
        if (ov[3] != 0) _ = os_thunks.thunkSetEvent(ov[3]); // hEvent
    }
    return 0;
}

pub fn thunkWSASendTo(
    s: usize,
    lp_buffers: ?[*]const WsaBuf,
    dw_buffer_count: u32,
    lp_number_of_bytes_sent: ?*u32,
    dw_flags: u32,
    lp_to: ?*const anyopaque,
    i_to_len: i32,
    lp_overlapped: ?*anyopaque,
    _: ?*const anyopaque,
) callconv(win64_cc) i32 {
    if (s == INVALID_HANDLE_VALUE) {
        net_input_thunks.thunkWSASetLastError(10038); // WSAENOTSOCK
        return -1;
    }
    const bufs = lp_buffers orelse {
        net_input_thunks.thunkWSASetLastError(10014); // WSAEFAULT
        return -1;
    };
    var sa_copy: [128]u8 = @splat(0);
    var to_ptr: ?*anyopaque = if (lp_to) |p| @constCast(p) else null;
    const to_len: u32 = if (i_to_len > 0) @intCast(i_to_len) else 0;
    if (lp_to) |src_sa| {
        if (to_len >= 2 and to_len <= sa_copy.len) {
            const sb: [*]const u8 = @ptrCast(src_sa);
            @memcpy(sa_copy[0..to_len], sb[0..to_len]);
            const fam = std.mem.readInt(u16, sa_copy[0..2], .little);
            if (os_thunks.is_freebsd) {
                sa_copy[0] = @intCast(@min(to_len, 255));
                sa_copy[1] = @intCast(winFamilyToLinux(@intCast(fam)));
            } else if (fam == AF_INET6_WIN) {
                std.mem.writeInt(u16, sa_copy[0..2], AF_INET6_LINUX, .little);
            }
            to_ptr = @ptrCast(&sa_copy[0]);
        }
    }
    var iovs: [64]PosixIoVec = undefined;
    var iov_count: usize = 0;
    for (0..dw_buffer_count) |i| {
        if (iov_count >= iovs.len) break;
        const b = bufs[i].buf orelse continue;
        iovs[iov_count] = .{ .iov_base = @ptrCast(b), .iov_len = bufs[i].len };
        iov_count += 1;
    }
    const msg: PosixMsgHdr = .{
        .msg_name = to_ptr,
        .msg_namelen = to_len,
        .msg_iov = if (iov_count > 0) &iovs else null,
        .msg_iovlen = iov_count,
    };
    const n = sendmsg(@intCast(s), &msg, @intCast(dw_flags));
    if (n < 0) {
        net_input_thunks.thunkWSASetLastError(10035); // WSAEWOULDBLOCK
        return -1;
    }
    const total: u32 = @intCast(n);
    if (lp_number_of_bytes_sent) |out| out.* = total;
    if (lp_overlapped) |ov_raw| {
        const ov: [*]usize = @ptrCast(@alignCast(ov_raw));
        ov[0] = 0;
        ov[1] = total;
        if (ov[3] != 0) _ = os_thunks.thunkSetEvent(ov[3]);
    }
    return 0;
}

pub fn thunkWSASendDisconnect(s: usize, _: ?*const WsaBuf) callconv(win64_cc) i32 {
    return net_input_thunks.thunkShutdown(s, 1); // SD_SEND
}

// Winsock2 additional ordinal-backed functions
var g_inet_ntoa_buf: [24]u8 = @splat(0);

pub fn thunkInetNtoa(in_addr: u32) callconv(win64_cc) ?[*:0]const u8 {
    const b0 = in_addr & 0xFF;
    const b1 = (in_addr >> 8) & 0xFF;
    const b2 = (in_addr >> 16) & 0xFF;
    const b3 = (in_addr >> 24) & 0xFF;
    @memset(&g_inet_ntoa_buf, 0);
    const s = std.fmt.bufPrint(g_inet_ntoa_buf[0 .. g_inet_ntoa_buf.len - 1], "{d}.{d}.{d}.{d}", .{ b0, b1, b2, b3 }) catch return null;
    g_inet_ntoa_buf[s.len] = 0;
    return @ptrCast(&g_inet_ntoa_buf);
}

var g_hostent_name: [128]u8 = @splat(0);
var g_hostent_addr: [4]u8 = .{ 127, 0, 0, 1 };
var g_hostent_aliases: [1]?[*:0]u8 = .{null};
var g_hostent_addr_list: [2]?[*]u8 = .{ null, null };
var g_hostent: WinHostEnt = .{
    .h_name = null,
    .h_aliases = null,
    .h_addrtype = AF_INET,
    .h_length = 4,
    .h_addr_list = null,
};

fn populateStaticHostent(name: []const u8, ipv4: [4]u8) *WinHostEnt {
    copyAsciiZ(&g_hostent_name, name);
    g_hostent_addr = ipv4;
    g_hostent_aliases[0] = null;
    g_hostent_addr_list[0] = &g_hostent_addr;
    g_hostent_addr_list[1] = null;
    g_hostent = .{
        .h_name = @ptrCast(&g_hostent_name),
        .h_aliases = &g_hostent_aliases,
        .h_addrtype = AF_INET,
        .h_length = 4,
        .h_addr_list = &g_hostent_addr_list,
    };
    return &g_hostent;
}

pub fn thunkGethostbyaddr(addr: ?*const anyopaque, len: i32, addr_type: i32) callconv(win64_cc) ?*WinHostEnt {
    const a = addr orelse return null;
    if (addr_type != AF_INET or len != 4) {
        net_input_thunks.thunkWSASetLastError(11001);
        return null;
    }
    const bytes: [*]const u8 = @ptrCast(a);
    return populateStaticHostent("localhost", .{ bytes[0], bytes[1], bytes[2], bytes[3] });
}

pub fn thunkGethostbyname(name: ?[*:0]const u8) callconv(win64_cc) ?*WinHostEnt {
    const n_ptr = name orelse return populateStaticHostent("localhost", .{ 127, 0, 0, 1 });
    const n_span = std.mem.span(n_ptr);
    if (n_span.len == 0 or asciiEqlIgnoreCase(n_span, "localhost") or std.mem.eql(u8, n_span, "127.0.0.1")) {
        return populateStaticHostent("localhost", .{ 127, 0, 0, 1 });
    }
    var hints = std.mem.zeroes(LinuxAddrInfo);
    hints.ai_family = AF_INET;
    var res: ?*LinuxAddrInfo = null;
    if (getaddrinfo(n_ptr, null, &hints, &res) == 0 and res != null) {
        defer freeaddrinfo(res.?);
        if (res.?.ai_addr != null and res.?.ai_addrlen >= 8) {
            const sa: [*]const u8 = @ptrCast(res.?.ai_addr.?);
            return populateStaticHostent(n_span, .{ sa[4], sa[5], sa[6], sa[7] });
        }
    }
    net_input_thunks.thunkWSASetLastError(11001);
    return null;
}

var g_proto_name: [16]u8 = @splat(0);
var g_proto_aliases: [1]?[*:0]u8 = .{null};
var g_protoent: WinProtoEnt = .{
    .p_name = null,
    .p_aliases = null,
    .p_proto = 0,
};

pub fn thunkGetprotobyname(name: ?[*:0]const u8) callconv(win64_cc) ?*WinProtoEnt {
    const n_ptr = name orelse return null;
    const s = std.mem.span(n_ptr);
    const proto: i16 = if (asciiEqlIgnoreCase(s, "tcp"))
        6
    else if (asciiEqlIgnoreCase(s, "udp"))
        17
    else if (asciiEqlIgnoreCase(s, "icmp"))
        1
    else if (asciiEqlIgnoreCase(s, "ip"))
        0
    else
        return null;
    copyAsciiZ(&g_proto_name, s);
    g_proto_aliases[0] = null;
    g_protoent = .{
        .p_name = @ptrCast(&g_proto_name),
        .p_aliases = &g_proto_aliases,
        .p_proto = proto,
    };
    return &g_protoent;
}

pub fn thunkWSAIsBlocking() callconv(win64_cc) i32 {
    return 0;
}

pub fn thunkWSAUnhookBlockingHook() callconv(win64_cc) i32 {
    return 0;
}

pub fn thunkWSAFDIsSet(fd: usize, set: ?*const WinFdSet) callconv(win64_cc) i32 {
    const s = set orelse return 0;
    const cnt = @min(@as(usize, s.fd_count), 64);
    for (0..cnt) |i| {
        if (s.fd_array[i] == fd) return 1;
    }
    return 0;
}

// ============================================================================
// 10. IPHLPAPI (6), WinHTTP (2), and ComCtl32 Subclass (#410, #412, #413)
// ============================================================================

const ADAPTER_BUF_SIZE: u32 = 640;

pub fn thunkGetAdaptersAddresses(
    _: u32,
    _: u32,
    _: ?*anyopaque,
    adapter_addresses: ?*anyopaque,
    size_pointer: ?*u32,
) callconv(win64_cc) u32 {
    const sz = size_pointer orelse return ERROR_INVALID_PARAMETER;
    if (adapter_addresses == null or sz.* < ADAPTER_BUF_SIZE) {
        sz.* = ADAPTER_BUF_SIZE;
        return ERROR_BUFFER_OVERFLOW;
    }

    const base: [*]u8 = @ptrCast(adapter_addresses.?);
    @memset(base[0..ADAPTER_BUF_SIZE], 0);

    // Inline strings after header region (offset 512..640)
    const name_ptr: [*]u8 = base + 512;
    copyAsciiZ(name_ptr[0..16], "lo");
    const desc_ptr: [*]u16 = @ptrCast(@alignCast(base + 528));
    _ = copyAsciiToUtf16Z(desc_ptr[0..16], "Loopback");
    const empty_w: [*]u16 = @ptrCast(@alignCast(base + 560));
    empty_w[0] = 0;

    const hdr: *IpAdapterAddressesHeader = @ptrCast(@alignCast(base));
    hdr.Length = 448;
    hdr.IfIndex = 1;
    hdr.Next = null;
    hdr.AdapterName = @ptrCast(name_ptr);
    hdr.DnsSuffix = @ptrCast(empty_w);
    hdr.Description = @ptrCast(desc_ptr);
    hdr.FriendlyName = @ptrCast(desc_ptr);
    hdr.PhysicalAddressLength = 0;
    hdr.Mtu = 65536;
    hdr.IfType = 24; // IF_TYPE_SOFTWARE_LOOPBACK
    hdr.OperStatus = 1; // IfOperStatusUp
    hdr.Ipv6IfIndex = 1;
    hdr.TransmitLinkSpeed = 1_000_000_000;
    hdr.ReceiveLinkSpeed = 1_000_000_000;
    return ERROR_SUCCESS;
}

pub fn thunkGetIfEntry(p_if_row: ?*MibIfRow) callconv(win64_cc) u32 {
    const row = p_if_row orelse return ERROR_INVALID_PARAMETER;
    row.dwType = 24; // MIB_IF_TYPE_LOOPBACK
    row.dwMtu = 65536;
    row.dwSpeed = 1_000_000_000;
    row.dwAdminStatus = 1;
    row.dwOperStatus = 5; // IF_OPER_STATUS_OPERATIONAL
    row.dwDescrLen = 8;
    copyAsciiZ(&row.bDescr, "Loopback");
    return ERROR_SUCCESS;
}

pub fn thunkGetNetworkParams(p_fixed_info: ?*FixedInfo, p_out_buf_len: ?*u32) callconv(win64_cc) u32 {
    const out_len = p_out_buf_len orelse return ERROR_INVALID_PARAMETER;
    const need: u32 = @sizeOf(FixedInfo);
    if (p_fixed_info == null or out_len.* < need) {
        out_len.* = need;
        return ERROR_BUFFER_OVERFLOW;
    }
    const fi = p_fixed_info.?;
    fi.* = std.mem.zeroes(FixedInfo);
    var host_buf: [128]u8 = @splat(0);
    if (gethostname(&host_buf, host_buf.len - 1) == 0) {
        copyAsciiZ(&fi.HostName, std.mem.sliceTo(&host_buf, 0));
    } else {
        copyAsciiZ(&fi.HostName, "vodka");
    }
    fi.NodeType = 1; // BROADCAST_NODETYPE
    return ERROR_SUCCESS;
}

pub fn thunkIcmpCreateFile() callconv(win64_cc) usize {
    return 0x6101;
}

pub fn thunkIcmpCloseHandle(_: usize) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkIcmpSendEcho(
    _: usize,
    _: u32,
    _: ?*const anyopaque,
    _: u16,
    _: ?*const anyopaque,
    _: ?*anyopaque,
    _: u32,
    _: u32,
) callconv(win64_cc) u32 {
    os_thunks.thunkSetLastError(11010); // IP_REQ_TIMED_OUT
    return 0;
}

// WinHTTP proxy helpers
pub fn thunkWinHttpGetIEProxyConfigForCurrentUser(
    p_proxy_config: ?*WinHttpCurrentUserIeProxyConfig,
) callconv(win64_cc) i32 {
    const cfg = p_proxy_config orelse return 0;
    cfg.* = std.mem.zeroes(WinHttpCurrentUserIeProxyConfig);
    return 1;
}

pub fn thunkWinHttpGetProxyForUrl(
    _: usize,
    _: ?[*:0]const u16,
    _: ?*const anyopaque,
    p_proxy_info: ?*WinHttpProxyInfo,
) callconv(win64_cc) i32 {
    const info = p_proxy_info orelse return 0;
    info.* = .{
        .dwAccessType = 1, // WINHTTP_ACCESS_TYPE_NO_PROXY
        .lpszProxy = null,
        .lpszProxyBypass = null,
    };
    return 1;
}

// ComCtl32 Window Subclass Engine (#410, #412, #413)
const SubclassProc = *const fn (usize, u32, usize, isize, usize, usize) callconv(win64_cc) isize;
const WndProcFn = *const fn (usize, u32, usize, isize) callconv(win64_cc) isize;

const SubclassEntry = struct {
    in_use: bool = false,
    hwnd: usize = 0,
    pfn: usize = 0,
    id: usize = 0,
    ref_data: usize = 0,
};

const SubclassOrigProc = struct {
    in_use: bool = false,
    hwnd: usize = 0,
    orig_wndproc: usize = 0,
};

var g_subclasses: [64]SubclassEntry = @splat(.{});
var g_subclass_origs: [32]SubclassOrigProc = @splat(.{});

// Dispatch cursor stack for re-entrant DefSubclassProc calls
const DispatchFrame = struct {
    hwnd: usize = 0,
    next_idx: isize = -1,
};
var g_dispatch_stack: [16]DispatchFrame = @splat(.{});
var g_dispatch_depth: usize = 0;

fn findOrigProc(hwnd: usize) usize {
    for (g_subclass_origs) |o| {
        if (o.in_use and o.hwnd == hwnd) return o.orig_wndproc;
    }
    return 0;
}

fn findPrevSubclass(hwnd: usize, start_before: isize) isize {
    var i: isize = start_before - 1;
    while (i >= 0) : (i -= 1) {
        const entry = g_subclasses[@intCast(i)];
        if (entry.in_use and entry.hwnd == hwnd) return i;
    }
    return -1;
}

fn callOriginalOrDefWndProc(hwnd: usize, msg: u32, w_param: usize, l_param: isize) isize {
    const orig = findOrigProc(hwnd);
    if (orig != 0 and orig != @intFromPtr(&subclassTrampolineWndProc)) {
        const f: WndProcFn = @ptrFromInt(orig);
        return f(hwnd, msg, w_param, l_param);
    }
    return gui_thunks.thunkDefWindowProcW(hwnd, msg, w_param, l_param);
}

fn subclassTrampolineWndProc(hwnd: usize, msg: u32, w_param: usize, l_param: isize) callconv(win64_cc) isize {
    const idx = findPrevSubclass(hwnd, @intCast(g_subclasses.len));
    if (idx < 0) return callOriginalOrDefWndProc(hwnd, msg, w_param, l_param);
    if (g_dispatch_depth >= g_dispatch_stack.len) return callOriginalOrDefWndProc(hwnd, msg, w_param, l_param);

    const entry = g_subclasses[@intCast(idx)];
    g_dispatch_stack[g_dispatch_depth] = .{ .hwnd = hwnd, .next_idx = idx };
    g_dispatch_depth += 1;
    defer g_dispatch_depth -= 1;

    const cb: SubclassProc = @ptrFromInt(entry.pfn);
    return cb(hwnd, msg, w_param, l_param, entry.id, entry.ref_data);
}

pub fn thunkSetWindowSubclass(
    hwnd: usize,
    pfn_subclass: usize,
    u_id_subclass: usize,
    dw_ref_data: usize,
) callconv(win64_cc) i32 {
    if (hwnd == 0 or pfn_subclass == 0) return 0;

    // Update existing subclass entry if already installed
    for (&g_subclasses) |*sc| {
        if (sc.in_use and sc.hwnd == hwnd and sc.pfn == pfn_subclass and sc.id == u_id_subclass) {
            sc.ref_data = dw_ref_data;
            return 1;
        }
    }

    var inserted = false;
    for (&g_subclasses) |*sc| {
        if (!sc.in_use) {
            sc.* = .{
                .in_use = true,
                .hwnd = hwnd,
                .pfn = pfn_subclass,
                .id = u_id_subclass,
                .ref_data = dw_ref_data,
            };
            inserted = true;
            break;
        }
    }
    if (!inserted) return 0;

    // Hook window's WndProc if not already hooked
    const cur_proc: usize = @bitCast(gui_thunks.thunkGetWindowLongPtrW(hwnd, GWLP_WNDPROC));
    const tramp_addr = @intFromPtr(&subclassTrampolineWndProc);
    if (cur_proc != tramp_addr) {
        for (&g_subclass_origs) |*o| {
            if (!o.in_use or o.hwnd == hwnd) {
                o.* = .{ .in_use = true, .hwnd = hwnd, .orig_wndproc = cur_proc };
                break;
            }
        }
        _ = gui_thunks.thunkSetWindowLongPtrW(hwnd, GWLP_WNDPROC, @bitCast(tramp_addr));
    }
    return 1;
}

pub fn thunkRemoveWindowSubclass(hwnd: usize, pfn_subclass: usize, u_id_subclass: usize) callconv(win64_cc) i32 {
    if (hwnd == 0 or pfn_subclass == 0) return 0;
    var removed = false;
    var remaining: usize = 0;
    for (&g_subclasses) |*sc| {
        if (sc.in_use and sc.hwnd == hwnd) {
            if (!removed and sc.pfn == pfn_subclass and sc.id == u_id_subclass) {
                sc.in_use = false;
                removed = true;
            } else {
                remaining += 1;
            }
        }
    }
    if (removed and remaining == 0) {
        for (&g_subclass_origs) |*o| {
            if (o.in_use and o.hwnd == hwnd) {
                _ = gui_thunks.thunkSetWindowLongPtrW(hwnd, GWLP_WNDPROC, @bitCast(o.orig_wndproc));
                o.in_use = false;
                break;
            }
        }
    }
    return if (removed) 1 else 0;
}

pub fn thunkDefSubclassProc(hwnd: usize, msg: u32, w_param: usize, l_param: isize) callconv(win64_cc) isize {
    if (g_dispatch_depth > 0) {
        const frame = &g_dispatch_stack[g_dispatch_depth - 1];
        if (frame.hwnd == hwnd) {
            const next = findPrevSubclass(hwnd, frame.next_idx);
            if (next >= 0) {
                const prev_cursor = frame.next_idx;
                frame.next_idx = next;
                defer frame.next_idx = prev_cursor;
                const entry = g_subclasses[@intCast(next)];
                const cb: SubclassProc = @ptrFromInt(entry.pfn);
                return cb(hwnd, msg, w_param, l_param, entry.id, entry.ref_data);
            }
            return callOriginalOrDefWndProc(hwnd, msg, w_param, l_param);
        }
    }
    return gui_thunks.thunkDefWindowProcW(hwnd, msg, w_param, l_param);
}

// ============================================================================
// Public Symbol & Ordinal Resolvers
// ============================================================================

const dll_domain = @import("dll_domain.zig");

pub fn resolveForDomain(domain: dll_domain.DllDomain, name: []const u8) ?usize {
    if (std.mem.eql(u8, name, "GetDpiForMonitor")) {
        return if (domain == .ole_com_shell or domain == .user_imm_uia) @intFromPtr(&thunkGetDpiForMonitor) else null;
    }
    if (std.mem.eql(u8, name, "GetDeviceCaps")) {
        return if (domain == .gdi_dwm) @intFromPtr(&thunkGetDeviceCaps) else null;
    }
    if (std.mem.startsWith(u8, name, "Dwm")) {
        return if (domain == .gdi_dwm) resolve(name) else null;
    }
    if (std.mem.startsWith(u8, name, "HidD_") or std.mem.startsWith(u8, name, "HidP_")) {
        return if (domain == .xinput_hid) resolve(name) else null;
    }
    if (std.mem.startsWith(u8, name, "SetupDi")) {
        return if (domain == .kernel_advapi_sys) resolve(name) else null;
    }
    if (std.mem.startsWith(u8, name, "waveIn") or std.mem.startsWith(u8, name, "waveOut")) {
        return if (domain == .audio_mm) resolve(name) else null;
    }
    const is_net = std.mem.startsWith(u8, name, "WSA") or
        std.mem.eql(u8, name, "__WSAFDIsSet") or
        std.mem.eql(u8, name, "FreeAddrInfoExW") or
        std.mem.eql(u8, name, "GetAddrInfoExCancel") or
        std.mem.eql(u8, name, "GetAddrInfoExW") or
        std.mem.eql(u8, name, "freeaddrinfo") or
        std.mem.eql(u8, name, "getaddrinfo") or
        std.mem.eql(u8, name, "getnameinfo") or
        std.mem.eql(u8, name, "inet_ntoa") or
        std.mem.eql(u8, name, "gethostbyaddr") or
        std.mem.eql(u8, name, "gethostbyname") or
        std.mem.eql(u8, name, "getprotobyname") or
        std.mem.startsWith(u8, name, "GetAdapters") or
        std.mem.eql(u8, name, "GetIfEntry") or
        std.mem.eql(u8, name, "GetNetworkParams") or
        std.mem.startsWith(u8, name, "Icmp") or
        std.mem.startsWith(u8, name, "WinHttp");
    if (is_net) {
        return if (domain == .winsock_net) resolve(name) else null;
    }
    return if (domain == .user_imm_uia) resolve(name) else null;
}

pub fn resolve(name: []const u8) ?usize {
    const map = .{
        // User32 (69)
        .{ "AdjustWindowRectExForDpi", @intFromPtr(&thunkAdjustWindowRectExForDpi) },
        .{ "AllowSetForegroundWindow", @intFromPtr(&thunkAllowSetForegroundWindow) },
        .{ "CloseClipboard", @intFromPtr(&thunkCloseClipboard) },
        .{ "CopyRect", @intFromPtr(&thunkCopyRect) },
        .{ "DestroyCursor", @intFromPtr(&thunkDestroyCursor) },
        .{ "DestroyIcon", @intFromPtr(&thunkDestroyIcon) },
        .{ "GetIconInfo", @intFromPtr(&thunkGetIconInfo) },
        .{ "LookupIconIdFromDirectoryEx", @intFromPtr(&thunkLookupIconIdFromDirectoryEx) },
        .{ "CreateIconFromResourceEx", @intFromPtr(&thunkCreateIconFromResourceEx) },
        .{ "LoadImageA", @intFromPtr(&thunkLoadImageW) },
        .{ "UnionRect", @intFromPtr(&thunkUnionRect) },
        .{ "InflateRect", @intFromPtr(&thunkInflateRect) },
        .{ "DialogBoxParamA", @intFromPtr(&thunkDialogBoxParamW) },
        .{ "DialogBoxParamW", @intFromPtr(&thunkDialogBoxParamW) },
        .{ "GetDlgItem", @intFromPtr(&thunkGetDlgItem) },
        .{ "GetDlgItemTextA", @intFromPtr(&thunkGetDlgItemTextA) },
        .{ "GetDlgItemTextW", @intFromPtr(&thunkGetDlgItemTextW) },
        .{ "DisplayConfigGetDeviceInfo", @intFromPtr(&thunkDisplayConfigGetDeviceInfo) },
        .{ "EmptyClipboard", @intFromPtr(&thunkEmptyClipboard) },
        .{ "EnableMouseInPointer", @intFromPtr(&thunkEnableMouseInPointer) },
        .{ "EndDialog", @intFromPtr(&thunkEndDialog) },
        .{ "EnumChildWindows", @intFromPtr(&thunkEnumChildWindows) },
        .{ "EnumDisplayDevicesA", @intFromPtr(&thunkEnumDisplayDevicesA) },
        .{ "EnumDisplayMonitors", @intFromPtr(&thunkEnumDisplayMonitors) },
        .{ "EnumDisplaySettingsA", @intFromPtr(&thunkEnumDisplaySettingsA) },
        .{ "EnumDisplaySettingsW", @intFromPtr(&thunkEnumDisplaySettingsW) },
        .{ "ChangeDisplaySettingsA", @intFromPtr(&thunkChangeDisplaySettingsA) },
        .{ "ChangeDisplaySettingsExA", @intFromPtr(&thunkChangeDisplaySettingsExA) },
        .{ "ChangeDisplaySettingsW", @intFromPtr(&thunkChangeDisplaySettingsW) },
        .{ "ChangeDisplaySettingsExW", @intFromPtr(&thunkChangeDisplaySettingsExW) },
        .{ "EnumThreadWindows", @intFromPtr(&thunkEnumThreadWindows) },
        .{ "EnumWindows", @intFromPtr(&thunkEnumWindows) },
        .{ "GetActiveWindow", @intFromPtr(&thunkGetActiveWindow) },
        .{ "GetCaretBlinkTime", @intFromPtr(&thunkGetCaretBlinkTime) },
        .{ "GetClassNameW", @intFromPtr(&thunkGetClassNameW) },
        .{ "GetClipboardData", @intFromPtr(&thunkGetClipboardData) },
        .{ "GetDisplayConfigBufferSizes", @intFromPtr(&thunkGetDisplayConfigBufferSizes) },
        .{ "GetDoubleClickTime", @intFromPtr(&thunkGetDoubleClickTime) },
        .{ "GetKeyNameTextA", @intFromPtr(&thunkGetKeyNameTextA) },
        .{ "GetKeyNameTextW", @intFromPtr(&thunkGetKeyNameTextW) },
        .{ "GetKeyboardLayout", @intFromPtr(&thunkGetKeyboardLayout) },
        .{ "GetKeyboardLayoutNameW", @intFromPtr(&thunkGetKeyboardLayoutNameW) },
        .{ "GetMessageExtraInfo", @intFromPtr(&thunkGetMessageExtraInfo) },
        .{ "GetParent", @intFromPtr(&thunkGetParent) },
        .{ "GetPointerDevices", @intFromPtr(&thunkGetPointerDevices) },
        .{ "GetPointerInfo", @intFromPtr(&thunkGetPointerInfo) },
        .{ "GetPointerPenInfo", @intFromPtr(&thunkGetPointerTouchOrPenInfo) },
        .{ "GetPointerPenInfoHistory", @intFromPtr(&thunkGetPointerTouchOrPenInfoHistory) },
        .{ "GetPointerTouchInfo", @intFromPtr(&thunkGetPointerTouchOrPenInfo) },
        .{ "GetPointerTouchInfoHistory", @intFromPtr(&thunkGetPointerTouchOrPenInfoHistory) },
        .{ "GetPointerType", @intFromPtr(&thunkGetPointerType) },
        .{ "GetProcessDefaultLayout", @intFromPtr(&thunkGetProcessDefaultLayout) },
        .{ "GetRawInputBuffer", @intFromPtr(&thunkGetRawInputBuffer) },
        .{ "GetUserObjectInformationA", @intFromPtr(&thunkGetUserObjectInformationA) },
        .{ "GetWindowPlacement", @intFromPtr(&thunkGetWindowPlacement) },
        .{ "IsClipboardFormatAvailable", @intFromPtr(&thunkIsClipboardFormatAvailable) },
        .{ "IsIconic", @intFromPtr(&thunkIsIconic) },
        .{ "IsMouseInPointerEnabled", @intFromPtr(&thunkIsMouseInPointerEnabled) },
        .{ "KillTimer", @intFromPtr(&thunkKillTimer) },
        .{ "LoadImageW", @intFromPtr(&thunkLoadImageW) },
        .{ "MapVirtualKeyA", @intFromPtr(&thunkMapVirtualKeyA) },
        .{ "MapVirtualKeyExA", @intFromPtr(&thunkMapVirtualKeyExA) },
        .{ "MapVirtualKeyExW", @intFromPtr(&thunkMapVirtualKeyExW) },
        .{ "MapVirtualKeyW", @intFromPtr(&thunkMapVirtualKeyW) },
        .{ "MonitorFromPoint", @intFromPtr(&thunkMonitorFromPoint) },
        .{ "MonitorFromRect", @intFromPtr(&thunkMonitorFromRect) },
        .{ "MsgWaitForMultipleObjects", @intFromPtr(&thunkMsgWaitForMultipleObjects) },
        .{ "MsgWaitForMultipleObjectsEx", @intFromPtr(&thunkMsgWaitForMultipleObjectsEx) },
        .{ "OffsetRect", @intFromPtr(&thunkOffsetRect) },
        .{ "OpenClipboard", @intFromPtr(&thunkOpenClipboard) },
        .{ "PtInRect", @intFromPtr(&thunkPtInRect) },
        .{ "QueryDisplayConfig", @intFromPtr(&thunkQueryDisplayConfig) },
        .{ "RegisterClipboardFormatW", @intFromPtr(&thunkRegisterClipboardFormatW) },
        .{ "RegisterDeviceNotificationA", @intFromPtr(&thunkRegisterDeviceNotificationW) },
        .{ "RegisterDeviceNotificationW", @intFromPtr(&thunkRegisterDeviceNotificationW) },
        .{ "RegisterRawInputDevices", @intFromPtr(&thunkRegisterRawInputDevices) },
        .{ "RegisterWindowMessageA", @intFromPtr(&thunkRegisterWindowMessageA) },
        .{ "SendDlgItemMessageA", @intFromPtr(&thunkSendDlgItemMessageW) },
        .{ "SendDlgItemMessageW", @intFromPtr(&thunkSendDlgItemMessageW) },
        .{ "SendMessageTimeoutA", @intFromPtr(&thunkSendMessageTimeoutA) },
        .{ "SendMessageTimeoutW", @intFromPtr(&thunkSendMessageTimeoutA) },
        .{ "SetClipboardData", @intFromPtr(&thunkSetClipboardData) },
        .{ "SetDlgItemInt", @intFromPtr(&thunkSetDlgItemInt) },
        .{ "SetDlgItemTextA", @intFromPtr(&thunkSetDlgItemTextA) },
        .{ "SetDlgItemTextW", @intFromPtr(&thunkSetDlgItemTextW) },
        .{ "SetTimer", @intFromPtr(&thunkSetTimer) },
        .{ "ToUnicode", @intFromPtr(&thunkToUnicode) },
        .{ "ToUnicodeEx", @intFromPtr(&thunkToUnicodeEx) },
        .{ "TrackMouseEvent", @intFromPtr(&thunkTrackMouseEvent) },
        .{ "UnregisterDeviceNotification", @intFromPtr(&thunkUnregisterDeviceNotification) },
        .{ "ValidateRect", @intFromPtr(&thunkValidateRect) },
        // SHCore (1)
        .{ "GetDpiForMonitor", @intFromPtr(&thunkGetDpiForMonitor) },
        // GDI32 (1)
        .{ "GetDeviceCaps", @intFromPtr(&thunkGetDeviceCaps) },
        // DWMAPI (2)
        .{ "DwmGetWindowAttribute", @intFromPtr(&thunkDwmGetWindowAttribute) },
        .{ "DwmSetWindowAttribute", @intFromPtr(&thunkDwmSetWindowAttribute) },
        // IMM32 (8)
        .{ "ImmAssociateContext", @intFromPtr(&thunkImmAssociateContext) },
        .{ "ImmAssociateContextEx", @intFromPtr(&thunkImmAssociateContextEx) },
        .{ "ImmGetCompositionStringW", @intFromPtr(&thunkImmGetCompositionStringW) },
        .{ "ImmGetContext", @intFromPtr(&thunkImmGetContext) },
        .{ "ImmGetConversionStatus", @intFromPtr(&thunkImmGetConversionStatus) },
        .{ "ImmNotifyIME", @intFromPtr(&thunkImmNotifyIME) },
        .{ "ImmReleaseContext", @intFromPtr(&thunkImmReleaseContext) },
        .{ "ImmSetCompositionStringW", @intFromPtr(&thunkImmSetCompositionStringW) },
        // HID (14)
        .{ "HidD_FreePreparsedData", @intFromPtr(&thunkHidDFreePreparsedData) },
        .{ "HidD_GetAttributes", @intFromPtr(&thunkHidDGetAttributes) },
        .{ "HidD_GetHidGuid", @intFromPtr(&thunkHidDGetHidGuid) },
        .{ "HidD_GetManufacturerString", @intFromPtr(&thunkHidDGetManufacturerString) },
        .{ "HidD_GetPreparsedData", @intFromPtr(&thunkHidDGetPreparsedData) },
        .{ "HidD_GetProductString", @intFromPtr(&thunkHidDGetProductString) },
        .{ "HidD_GetSerialNumberString", @intFromPtr(&thunkHidDGetSerialNumberString) },
        .{ "HidP_GetButtonCaps", @intFromPtr(&thunkHidPGetButtonCaps) },
        .{ "HidP_GetCaps", @intFromPtr(&thunkHidPGetCaps) },
        .{ "HidP_GetData", @intFromPtr(&thunkHidPGetData) },
        .{ "HidP_GetValueCaps", @intFromPtr(&thunkHidPGetValueCaps) },
        .{ "HidP_MaxDataListLength", @intFromPtr(&thunkHidPMaxDataListLength) },
        .{ "HidP_SetUsageValue", @intFromPtr(&thunkHidPSetUsageValue) },
        .{ "HidP_SetUsages", @intFromPtr(&thunkHidPSetUsages) },
        // SetupAPI (5)
        .{ "SetupDiDestroyDeviceInfoList", @intFromPtr(&thunkSetupDiDestroyDeviceInfoList) },
        .{ "SetupDiEnumDeviceInfo", @intFromPtr(&thunkSetupDiEnumDeviceInfo) },
        .{ "SetupDiEnumDeviceInterfaces", @intFromPtr(&thunkSetupDiEnumDeviceInterfaces) },
        .{ "SetupDiGetClassDevsA", @intFromPtr(&thunkSetupDiGetClassDevsA) },
        .{ "SetupDiGetDeviceInterfaceDetailW", @intFromPtr(&thunkSetupDiGetDeviceInterfaceDetailW) },
        // UIAutomationCore (7)
        .{ "UiaClientsAreListening", @intFromPtr(&thunkUiaClientsAreListening) },
        .{ "UiaHostProviderFromHwnd", @intFromPtr(&thunkUiaHostProviderFromHwnd) },
        .{ "UiaRaiseAutomationEvent", @intFromPtr(&thunkUiaRaiseAutomationEvent) },
        .{ "UiaRaiseAutomationPropertyChangedEvent", @intFromPtr(&thunkUiaRaiseAutomationPropertyChangedEvent) },
        .{ "UiaRaiseNotificationEvent", @intFromPtr(&thunkUiaRaiseNotificationEvent) },
        .{ "UiaRaiseStructureChangedEvent", @intFromPtr(&thunkUiaRaiseStructureChangedEvent) },
        .{ "UiaReturnRawElementProvider", @intFromPtr(&thunkUiaReturnRawElementProvider) },
        // WinMM (17)
        .{ "waveInAddBuffer", @intFromPtr(&thunkWaveInAddBuffer) },
        .{ "waveInClose", @intFromPtr(&thunkWaveInClose) },
        .{ "waveInGetDevCapsA", @intFromPtr(&thunkWaveInGetDevCapsA) },
        .{ "waveInGetDevCapsW", @intFromPtr(&thunkWaveInGetDevCapsW) },
        .{ "waveInGetNumDevs", @intFromPtr(&thunkWaveInGetNumDevs) },
        .{ "waveInOpen", @intFromPtr(&thunkWaveInOpen) },
        .{ "waveInPrepareHeader", @intFromPtr(&thunkWaveInPrepareHeader) },
        .{ "waveInReset", @intFromPtr(&thunkWaveInReset) },
        .{ "waveInStart", @intFromPtr(&thunkWaveInStart) },
        .{ "waveInUnprepareHeader", @intFromPtr(&thunkWaveInUnprepareHeader) },
        .{ "waveOutGetDevCapsA", @intFromPtr(&thunkWaveOutGetDevCapsA) },
        .{ "waveOutGetDevCapsW", @intFromPtr(&thunkWaveOutGetDevCapsW) },
        .{ "waveOutGetPosition", @intFromPtr(&thunkWaveOutGetPosition) },
        .{ "waveOutPrepareHeader", @intFromPtr(&thunkWaveOutPrepareHeader) },
        .{ "waveOutReset", @intFromPtr(&thunkWaveOutReset) },
        .{ "waveOutUnprepareHeader", @intFromPtr(&thunkWaveOutUnprepareHeader) },
        .{ "waveOutWrite", @intFromPtr(&thunkWaveOutWrite) },
        // WS2_32 named + ordinal helpers
        .{ "FreeAddrInfoExW", @intFromPtr(&thunkFreeAddrInfoExW) },
        .{ "GetAddrInfoExCancel", @intFromPtr(&thunkGetAddrInfoExCancel) },
        .{ "GetAddrInfoExW", @intFromPtr(&thunkGetAddrInfoExW) },
        .{ "WSACloseEvent", @intFromPtr(&thunkWSACloseEvent) },
        .{ "WSACreateEvent", @intFromPtr(&thunkWSACreateEvent) },
        .{ "WSAEnumNetworkEvents", @intFromPtr(&thunkWSAEnumNetworkEvents) },
        .{ "WSAEventSelect", @intFromPtr(&thunkWSAEventSelect) },
        .{ "WSAIoctl", @intFromPtr(&thunkWSAIoctl) },
        .{ "WSARecv", @intFromPtr(&thunkWSARecv) },
        .{ "WSARecvFrom", @intFromPtr(&thunkWSARecvFrom) },
        .{ "WSAResetEvent", @intFromPtr(&thunkWSAResetEvent) },
        .{ "WSASend", @intFromPtr(&thunkWSASend) },
        .{ "WSASendTo", @intFromPtr(&thunkWSASendTo) },
        .{ "WSASendDisconnect", @intFromPtr(&thunkWSASendDisconnect) },
        .{ "WSASocketA", @intFromPtr(&thunkWSASocketA) },
        .{ "WSASocketW", @intFromPtr(&thunkWSASocketW) },
        .{ "WSAWaitForMultipleEvents", @intFromPtr(&thunkWSAWaitForMultipleEvents) },
        .{ "freeaddrinfo", @intFromPtr(&thunkFreeaddrinfo) },
        .{ "getaddrinfo", @intFromPtr(&thunkGetaddrinfo) },
        .{ "getnameinfo", @intFromPtr(&thunkGetnameinfo) },
        .{ "inet_ntoa", @intFromPtr(&thunkInetNtoa) },
        .{ "gethostbyaddr", @intFromPtr(&thunkGethostbyaddr) },
        .{ "gethostbyname", @intFromPtr(&thunkGethostbyname) },
        .{ "getprotobyname", @intFromPtr(&thunkGetprotobyname) },
        .{ "WSAIsBlocking", @intFromPtr(&thunkWSAIsBlocking) },
        .{ "WSAUnhookBlockingHook", @intFromPtr(&thunkWSAUnhookBlockingHook) },
        .{ "__WSAFDIsSet", @intFromPtr(&thunkWSAFDIsSet) },
        // IPHLPAPI (6)
        .{ "GetAdaptersAddresses", @intFromPtr(&thunkGetAdaptersAddresses) },
        .{ "GetIfEntry", @intFromPtr(&thunkGetIfEntry) },
        .{ "GetNetworkParams", @intFromPtr(&thunkGetNetworkParams) },
        .{ "IcmpCloseHandle", @intFromPtr(&thunkIcmpCloseHandle) },
        .{ "IcmpCreateFile", @intFromPtr(&thunkIcmpCreateFile) },
        .{ "IcmpSendEcho", @intFromPtr(&thunkIcmpSendEcho) },
        // WinHTTP (2)
        .{ "WinHttpGetIEProxyConfigForCurrentUser", @intFromPtr(&thunkWinHttpGetIEProxyConfigForCurrentUser) },
        .{ "WinHttpGetProxyForUrl", @intFromPtr(&thunkWinHttpGetProxyForUrl) },
        // ComCtl32 (3)
        .{ "SetWindowSubclass", @intFromPtr(&thunkSetWindowSubclass) },
        .{ "RemoveWindowSubclass", @intFromPtr(&thunkRemoveWindowSubclass) },
        .{ "DefSubclassProc", @intFromPtr(&thunkDefSubclassProc) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, name, entry[0])) return entry[1];
    }
    return null;
}

pub fn resolveOrdinal(dll_name: []const u8, ordinal: u16) ?usize {
    const stem = normalizeDllStem(dll_name);
    if (asciiEqlIgnoreCase(stem, "ws2_32") or asciiEqlIgnoreCase(stem, "wsock32")) {
        return switch (ordinal) {
            1 => @intFromPtr(&net_input_thunks.thunkAccept),
            2 => @intFromPtr(&net_input_thunks.thunkBind),
            3 => @intFromPtr(&net_input_thunks.thunkClosesocket),
            4 => @intFromPtr(&net_input_thunks.thunkConnect),
            5 => @intFromPtr(&net_input_thunks.thunkGetpeername),
            6 => @intFromPtr(&net_input_thunks.thunkGetsockname),
            7 => @intFromPtr(&net_input_thunks.thunkGetsockopt),
            8 => @intFromPtr(&net_input_thunks.thunkHtonl),
            9 => @intFromPtr(&net_input_thunks.thunkHtons),
            10 => @intFromPtr(&net_input_thunks.thunkIoctlsocket),
            11 => @intFromPtr(&net_input_thunks.thunkInetAddr),
            12 => @intFromPtr(&thunkInetNtoa),
            13 => @intFromPtr(&net_input_thunks.thunkListen),
            14 => @intFromPtr(&net_input_thunks.thunkHtonl), // ntohl
            15 => @intFromPtr(&net_input_thunks.thunkHtons), // ntohs
            16 => @intFromPtr(&net_input_thunks.thunkRecv),
            17 => @intFromPtr(&net_input_thunks.thunkRecvfrom),
            18 => @intFromPtr(&net_input_thunks.thunkSelect),
            19 => @intFromPtr(&net_input_thunks.thunkSend),
            20 => @intFromPtr(&net_input_thunks.thunkSendto),
            21 => @intFromPtr(&net_input_thunks.thunkSetsockopt),
            22 => @intFromPtr(&net_input_thunks.thunkShutdown),
            23 => @intFromPtr(&net_input_thunks.thunkSocket),
            51 => @intFromPtr(&thunkGethostbyaddr),
            52 => @intFromPtr(&thunkGethostbyname),
            53 => @intFromPtr(&thunkGetprotobyname),
            57 => @intFromPtr(&net_input_thunks.thunkGethostname),
            103 => @intFromPtr(&thunkWSAIsBlocking),
            108 => @intFromPtr(&thunkWSAUnhookBlockingHook),
            111 => @intFromPtr(&net_input_thunks.thunkWSAGetLastError),
            112 => @intFromPtr(&net_input_thunks.thunkWSASetLastError),
            115 => @intFromPtr(&net_input_thunks.thunkWSAStartup),
            116 => @intFromPtr(&net_input_thunks.thunkWSACleanup),
            151 => @intFromPtr(&thunkWSAFDIsSet),
            else => null,
        };
    }
    if (asciiEqlIgnoreCase(stem, "comctl32")) {
        return switch (ordinal) {
            410 => @intFromPtr(&thunkSetWindowSubclass),
            412 => @intFromPtr(&thunkRemoveWindowSubclass),
            413 => @intFromPtr(&thunkDefSubclassProc),
            else => null,
        };
    }
    return null;
}

// ============================================================================
// Unit Tests
// ============================================================================

var g_test_mon_called: u32 = 0;
var g_test_mon_handle: usize = 0;
var g_test_mon_rect: Rect = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
var g_test_mon_data: isize = 0;

fn testMonitorEnumCb(hmon: usize, _: usize, rc: *Rect, data: isize) callconv(win64_cc) i32 {
    g_test_mon_called += 1;
    g_test_mon_handle = hmon;
    g_test_mon_rect = rc.*;
    g_test_mon_data = data;
    return 1;
}

var g_test_sub_log: u32 = 0;

fn testSubclassProcA(hwnd: usize, msg: u32, wp: usize, lp: isize, id: usize, ref_data: usize) callconv(win64_cc) isize {
    if (msg == 0x0455) {
        g_test_sub_log = (g_test_sub_log * 10) + @as(u32, @truncate(id));
        return thunkDefSubclassProc(hwnd, msg, wp, lp) + @as(isize, @intCast(ref_data));
    }
    return thunkDefSubclassProc(hwnd, msg, wp, lp);
}

fn testSubclassProcB(hwnd: usize, msg: u32, wp: usize, lp: isize, id: usize, ref_data: usize) callconv(win64_cc) isize {
    if (msg == 0x0455) {
        g_test_sub_log = (g_test_sub_log * 10) + @as(u32, @truncate(id));
        return thunkDefSubclassProc(hwnd, msg, wp, lp) + @as(isize, @intCast(ref_data));
    }
    return thunkDefSubclassProc(hwnd, msg, wp, lp);
}

test "resolve covers all required User32, SHCore, GDI32, DWM, GL, IMM, HID, SetupAPI, UIA, WinMM, WS2, IPHLPAPI, WinHTTP, and ComCtl32 exports" {
    const required_names = [_][]const u8{
        // User32 (69)
        "AdjustWindowRectExForDpi", "AllowSetForegroundWindow", "CloseClipboard", "CopyRect",
        "DestroyCursor", "DestroyIcon", "DialogBoxParamW", "DisplayConfigGetDeviceInfo",
        "EmptyClipboard", "EnableMouseInPointer", "EndDialog", "EnumChildWindows",
        "EnumDisplayDevicesA", "EnumDisplayMonitors", "EnumDisplaySettingsA", "EnumDisplaySettingsW",
        "EnumThreadWindows", "EnumWindows", "GetActiveWindow", "GetCaretBlinkTime",
        "GetClassNameW", "GetClipboardData", "GetDisplayConfigBufferSizes", "GetDoubleClickTime",
        "GetKeyNameTextW", "GetKeyboardLayout", "GetKeyboardLayoutNameW", "GetMessageExtraInfo",
        "GetParent", "GetPointerInfo", "GetProcessDefaultLayout", "GetRawInputBuffer",
        "GetUserObjectInformationA",
        "GetWindowPlacement", "IsClipboardFormatAvailable", "IsIconic", "IsMouseInPointerEnabled",
        "KillTimer", "LoadImageW", "MapVirtualKeyA", "MapVirtualKeyExA",
        "MapVirtualKeyW", "MonitorFromPoint", "MonitorFromRect", "MsgWaitForMultipleObjects",
        "OffsetRect", "OpenClipboard", "PtInRect", "QueryDisplayConfig",
        "RegisterClipboardFormatW", "RegisterDeviceNotificationW", "RegisterRawInputDevices", "RegisterWindowMessageA",
        "SendDlgItemMessageW", "SendMessageTimeoutA", "SendMessageTimeoutW",
        "SetClipboardData", "SetDlgItemTextA", "SetDlgItemTextW",
        "SetTimer", "ToUnicode", "TrackMouseEvent", "UnregisterDeviceNotification",
        "ValidateRect",
        // SHCore
        "GetDpiForMonitor",
        // GDI32
        "GetDeviceCaps",
        // DWMAPI
        "DwmGetWindowAttribute", "DwmSetWindowAttribute",
        // IMM32
        "ImmAssociateContext", "ImmAssociateContextEx", "ImmGetCompositionStringW", "ImmGetContext",
        "ImmGetConversionStatus", "ImmNotifyIME", "ImmReleaseContext", "ImmSetCompositionStringW",
        // HID
        "HidD_FreePreparsedData", "HidD_GetAttributes", "HidD_GetHidGuid", "HidD_GetManufacturerString",
        "HidD_GetPreparsedData", "HidD_GetProductString", "HidD_GetSerialNumberString", "HidP_GetButtonCaps",
        "HidP_GetCaps", "HidP_GetData", "HidP_GetValueCaps", "HidP_MaxDataListLength",
        "HidP_SetUsageValue", "HidP_SetUsages",
        // SetupAPI
        "SetupDiDestroyDeviceInfoList", "SetupDiEnumDeviceInfo", "SetupDiEnumDeviceInterfaces", "SetupDiGetClassDevsA",
        "SetupDiGetDeviceInterfaceDetailW",
        // UIAutomationCore
        "UiaClientsAreListening", "UiaHostProviderFromHwnd", "UiaRaiseAutomationEvent", "UiaRaiseAutomationPropertyChangedEvent",
        "UiaRaiseNotificationEvent", "UiaRaiseStructureChangedEvent", "UiaReturnRawElementProvider",
        // WinMM
        "waveInAddBuffer", "waveInClose", "waveInGetDevCapsA", "waveInGetDevCapsW",
        "waveInGetNumDevs", "waveInOpen", "waveInPrepareHeader", "waveInReset",
        "waveInStart", "waveInUnprepareHeader", "waveOutGetDevCapsA", "waveOutGetDevCapsW",
        "waveOutGetPosition", "waveOutPrepareHeader", "waveOutReset", "waveOutUnprepareHeader",
        "waveOutWrite",
        // WS2_32 named
        "FreeAddrInfoExW", "GetAddrInfoExCancel", "GetAddrInfoExW", "WSACloseEvent",
        "WSACreateEvent", "WSAEnumNetworkEvents", "WSAEventSelect", "WSAIoctl",
        "WSARecv", "WSAResetEvent", "WSASend", "WSASendDisconnect",
        "WSASocketA", "WSASocketW", "WSAWaitForMultipleEvents", "freeaddrinfo",
        "getaddrinfo", "getnameinfo",
        // IPHLPAPI
        "GetAdaptersAddresses", "GetIfEntry", "GetNetworkParams", "IcmpCloseHandle",
        "IcmpCreateFile", "IcmpSendEcho",
        // WinHTTP
        "WinHttpGetIEProxyConfigForCurrentUser", "WinHttpGetProxyForUrl",
        // ComCtl32
        "SetWindowSubclass", "RemoveWindowSubclass", "DefSubclassProc",
    };

    for (required_names) |sym| {
        try std.testing.expect(resolve(sym) != null);
    }
    try std.testing.expect(resolve("NonExistentSymbolXYZ") == null);
}

test "resolveOrdinal covers all Winsock2 and ComCtl32 ordinals case-insensitively" {
    const ws2_ordinals = [_]u16{
        1,   2,   3,   4,   5,   6,   7,   8,   9,   10,  11,  12,  13,  14,  15,  16, 17,
        18,  19,  20,  21,  22,  23,  51,  52,  53,  57,  103, 108, 111, 112, 115, 116, 151,
    };
    for (ws2_ordinals) |ord| {
        try std.testing.expect(resolveOrdinal("ws2_32.dll", ord) != null);
        try std.testing.expect(resolveOrdinal("WS2_32.DLL", ord) != null);
        try std.testing.expect(resolveOrdinal("ws2_32", ord) != null);
    }
    try std.testing.expect(resolveOrdinal("ws2_32.dll", 999) == null);

    try std.testing.expectEqual(@intFromPtr(&thunkSetWindowSubclass), resolveOrdinal("comctl32.dll", 410).?);
    try std.testing.expectEqual(@intFromPtr(&thunkRemoveWindowSubclass), resolveOrdinal("COMCTL32.DLL", 412).?);
    try std.testing.expectEqual(@intFromPtr(&thunkDefSubclassProc), resolveOrdinal("comctl32", 413).?);
    try std.testing.expect(resolveOrdinal("comctl32.dll", 411) == null);
}

test "display, monitor, geometry, DPI, GDI32, and input behavior" {
    // EnumDisplayMonitors callback
    g_test_mon_called = 0;
    try std.testing.expectEqual(@as(i32, 1), thunkEnumDisplayMonitors(0, null, @intFromPtr(&testMonitorEnumCb), 42));
    try std.testing.expectEqual(@as(u32, 1), g_test_mon_called);
    try std.testing.expectEqual(PRIMARY_HMONITOR, g_test_mon_handle);
    try std.testing.expectEqual(@as(i32, 1920), g_test_mon_rect.right);
    try std.testing.expectEqual(@as(i32, 1080), g_test_mon_rect.bottom);
    try std.testing.expectEqual(@as(isize, 42), g_test_mon_data);

    // MonitorFromPoint / MonitorFromRect
    try std.testing.expectEqual(PRIMARY_HMONITOR, thunkMonitorFromPoint((@as(u64, 200) << 32) | 100, 2));
    const probe_rc = Rect{ .left = 0, .top = 0, .right = 100, .bottom = 100 };
    try std.testing.expectEqual(PRIMARY_HMONITOR, thunkMonitorFromRect(&probe_rc, 2));

    // EnumDisplaySettingsA / W
    var dma: DevModeA = undefined;
    try std.testing.expectEqual(@as(i32, 1), thunkEnumDisplaySettingsA(null, ENUM_CURRENT_SETTINGS, &dma));
    try std.testing.expectEqual(@as(u32, 1920), dma.dmPelsWidth);
    try std.testing.expectEqual(@as(u32, 1080), dma.dmPelsHeight);
    try std.testing.expectEqual(@as(u32, 32), dma.dmBitsPerPel);
    try std.testing.expectEqual(@as(u32, 60), dma.dmDisplayFrequency);
    try std.testing.expectEqual(@as(i32, 1), thunkEnumDisplaySettingsA(null, 1, &dma));
    try std.testing.expectEqual(@as(u32, 1280), dma.dmPelsWidth);
    try std.testing.expectEqual(@as(u32, 720), dma.dmPelsHeight);
    // High refresh rate modes (90, 120, 144, 165, 240 Hz) are enumerated cleanly
    var saw_90 = false;
    var saw_120 = false;
    var saw_240 = false;
    var mi: u32 = 0;
    while (thunkEnumDisplaySettingsA(null, mi, &dma) != 0) : (mi += 1) {
        if (dma.dmPelsWidth == 1920 and dma.dmPelsHeight == 1080) {
            if (dma.dmDisplayFrequency == 90) saw_90 = true;
            if (dma.dmDisplayFrequency == 120) saw_120 = true;
            if (dma.dmDisplayFrequency == 240) saw_240 = true;
        }
    }
    try std.testing.expect(saw_90 and saw_120 and saw_240);
    try std.testing.expectEqual(@as(i32, 0), thunkEnumDisplaySettingsA(null, mi, &dma));

    var dmw: DevModeW = undefined;
    try std.testing.expectEqual(@as(i32, 1), thunkEnumDisplaySettingsW(null, 0, &dmw));
    try std.testing.expectEqual(@as(u32, 1920), dmw.dmPelsWidth);

    // EnumDisplayDevicesA
    var dd: DisplayDeviceA = std.mem.zeroes(DisplayDeviceA);
    dd.cb = @sizeOf(DisplayDeviceA);
    try std.testing.expectEqual(@as(i32, 1), thunkEnumDisplayDevicesA(null, 0, &dd, 0));
    try std.testing.expectEqualStrings("\\\\.\\DISPLAY1", std.mem.sliceTo(&dd.DeviceName, 0));
    try std.testing.expectEqual(@as(i32, 0), thunkEnumDisplayDevicesA(null, 1, &dd, 0));

    // DisplayConfig fallback
    var n_paths: u32 = 99;
    var n_modes: u32 = 99;
    try std.testing.expectEqual(ERROR_NOT_SUPPORTED, thunkGetDisplayConfigBufferSizes(0, &n_paths, &n_modes));
    try std.testing.expectEqual(ERROR_NOT_SUPPORTED, thunkQueryDisplayConfig(0, &n_paths, null, &n_modes, null, null));
    try std.testing.expectEqual(ERROR_NOT_SUPPORTED, thunkDisplayConfigGetDeviceInfo(null));

    // Rect helpers + AdjustWindowRectExForDpi
    var r1 = Rect{ .left = 10, .top = 20, .right = 110, .bottom = 220 };
    var r2: Rect = undefined;
    try std.testing.expectEqual(@as(i32, 1), thunkCopyRect(&r2, &r1));
    try std.testing.expectEqual(@as(i32, 1), thunkOffsetRect(&r2, 5, -10));
    try std.testing.expectEqual(@as(i32, 15), r2.left);
    try std.testing.expectEqual(@as(i32, 10), r2.top);
    try std.testing.expectEqual(@as(i32, 1), thunkPtInRect(&r2, (@as(u64, 10) << 32) | 15));
    try std.testing.expectEqual(@as(i32, 0), thunkPtInRect(&r2, (@as(u64, 10) << 32) | 115));

    try std.testing.expectEqual(@as(i32, 1), thunkAdjustWindowRectExForDpi(&r1, WS_CAPTION | WS_THICKFRAME, 0, 0, 96));
    try std.testing.expectEqual(@as(i32, 2), r1.left);
    try std.testing.expectEqual(@as(i32, 118), r1.right);
    try std.testing.expectEqual(@as(i32, -11), r1.top);
    try std.testing.expectEqual(@as(i32, 228), r1.bottom);

    // GetWindowPlacement
    var wp: WindowPlacement = undefined;
    try std.testing.expectEqual(@as(i32, 1), thunkGetWindowPlacement(0, &wp));
    try std.testing.expectEqual(@as(u32, 1), wp.showCmd);
    try std.testing.expectEqual(@as(i32, 1280), wp.rcNormalPosition.right);
    try std.testing.expectEqual(@as(i32, 720), wp.rcNormalPosition.bottom);

    // SHCore & GDI32
    var dx: u32 = 0;
    var dy: u32 = 0;
    try std.testing.expectEqual(S_OK, thunkGetDpiForMonitor(PRIMARY_HMONITOR, 0, &dx, &dy));
    try std.testing.expectEqual(@as(u32, 96), dx);
    try std.testing.expectEqual(@as(u32, 96), dy);
    try std.testing.expectEqual(@as(i32, 96), thunkGetDeviceCaps(0, 88));
    try std.testing.expectEqual(@as(i32, 32), thunkGetDeviceCaps(0, 12));
    try std.testing.expectEqual(@as(i32, 1920), thunkGetDeviceCaps(0, 8));
    try std.testing.expectEqual(@as(i32, 1080), thunkGetDeviceCaps(0, 10));
    try std.testing.expectEqual(@as(i32, 60), thunkGetDeviceCaps(0, 116));

    // RegisterWindowMessageA & MapVirtualKey / ToUnicode
    const m1 = thunkRegisterWindowMessageA("VodkaCustomMsg");
    const m2 = thunkRegisterWindowMessageA("vodkacustommsg");
    try std.testing.expect(m1 >= 0xC000);
    try std.testing.expectEqual(m1, m2);
    try std.testing.expectEqual(@as(u32, 0x1E), thunkMapVirtualKeyA('A', 0));
    try std.testing.expectEqual(@as(u32, 'A'), thunkMapVirtualKeyA(0x1E, 1));
    var ubuf: [4]u16 = @splat(0);
    try std.testing.expectEqual(@as(i32, 1), thunkToUnicode('A', 0, null, &ubuf, 4, 0));
    try std.testing.expectEqual(@as(u16, 'a'), ubuf[0]);
}

test "Winsock2 helpers, IPHLPAPI, WinHTTP, and ComCtl32 subclass chain" {
    // inet_ntoa, __WSAFDIsSet, getprotobyname, WSA events
    const ip_u32 = net_input_thunks.thunkInetAddr("127.0.0.1");
    const ip_str = thunkInetNtoa(ip_u32) orelse unreachable;
    try std.testing.expectEqualStrings("127.0.0.1", std.mem.span(ip_str));

    var fdset = WinFdSet{ .fd_count = 1, .fd_array = @splat(0) };
    fdset.fd_array[0] = 42;
    try std.testing.expectEqual(@as(i32, 1), thunkWSAFDIsSet(42, &fdset));
    try std.testing.expectEqual(@as(i32, 0), thunkWSAFDIsSet(99, &fdset));

    const tcp = thunkGetprotobyname("tcp") orelse unreachable;
    try std.testing.expectEqual(@as(i16, 6), tcp.p_proto);

    const ev = thunkWSACreateEvent();
    try std.testing.expect(ev != 0);
    try std.testing.expectEqual(@as(i32, 1), thunkWSAResetEvent(ev));
    try std.testing.expectEqual(@as(i32, 1), thunkWSACloseEvent(ev));

    // getaddrinfo + freeaddrinfo on numeric loopback
    var res: ?*WinAddrInfoA = null;
    try std.testing.expectEqual(@as(i32, 0), thunkGetaddrinfo("127.0.0.1", "80", null, &res));
    try std.testing.expect(res != null);
    try std.testing.expectEqual(AF_INET, res.?.ai_family);
    thunkFreeaddrinfo(res);

    // IPHLPAPI GetAdaptersAddresses probe + fetch
    var buf_sz: u32 = 0;
    try std.testing.expectEqual(ERROR_BUFFER_OVERFLOW, thunkGetAdaptersAddresses(0, 0, null, null, &buf_sz));
    try std.testing.expect(buf_sz >= ADAPTER_BUF_SIZE);
    var abuf: [ADAPTER_BUF_SIZE]u8 align(8) = @splat(0);
    try std.testing.expectEqual(ERROR_SUCCESS, thunkGetAdaptersAddresses(0, 0, null, &abuf, &buf_sz));
    const ahdr: *const IpAdapterAddressesHeader = @ptrCast(&abuf);
    try std.testing.expectEqual(@as(u32, 24), ahdr.IfType);
    try std.testing.expectEqual(@as(u32, 1), ahdr.OperStatus);

    // WinHTTP proxy config
    var ie_cfg: WinHttpCurrentUserIeProxyConfig = undefined;
    try std.testing.expectEqual(@as(i32, 1), thunkWinHttpGetIEProxyConfigForCurrentUser(&ie_cfg));
    try std.testing.expectEqual(@as(i32, 0), ie_cfg.fAutoDetect);

    // ComCtl32 subclass chain
    const hwnd = gui_thunks.thunkCreateWindowExA(0, "SubClsTest", "Sub", 0, 0, 0, 320, 240, 0, 0, 0, null);
    try std.testing.expect(hwnd != 0);
    defer _ = gui_thunks.thunkDestroyWindow(hwnd);
    g_test_sub_log = 0;
    try std.testing.expectEqual(@as(i32, 1), thunkSetWindowSubclass(hwnd, @intFromPtr(&testSubclassProcA), 1, 10));
    try std.testing.expectEqual(@as(i32, 1), thunkSetWindowSubclass(hwnd, @intFromPtr(&testSubclassProcB), 2, 20));
    try std.testing.expectEqual(@as(isize, 30), gui_thunks.thunkSendMessageW(hwnd, 0x0455, 0, 0));
    try std.testing.expectEqual(@as(u32, 21), g_test_sub_log);
    try std.testing.expectEqual(@as(i32, 1), thunkRemoveWindowSubclass(hwnd, @intFromPtr(&testSubclassProcB), 2));
    try std.testing.expectEqual(@as(i32, 1), thunkRemoveWindowSubclass(hwnd, @intFromPtr(&testSubclassProcA), 1));
}
