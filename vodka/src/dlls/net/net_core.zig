// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Unified from-scratch Vodka Networking Core (net_core.zig).
// Shared non-exported behavioral engine backing 40 native Windows PE networking DLLs:
//   - Winsock 2 / WinSock 1.1 / MSWSock (socket table, loopback ring buffers, IPv4/IPv6
//     pton/ntop, WSAAddressToString/WSAStringToAddress, addrinfo/hostent/servent/protoent,
//     WSA events, WSAIoctl extension dispatch for AcceptEx/ConnectEx/DisconnectEx/TransmitFile)
//   - IP Helper / NSI / DNS / DHCP / WFP / NetProf / SENS / QWave / Traffic / WLAN / WPCAP
//   - URL Parser & Builder, WinHTTP, WinINet (with cookie jar), URLMon (with MIME sniffer),
//     HTTP.sys (sessions/URL groups/request queues), WebSocket, WebServices, JSProxy, HLink, URL
//   - NetAPI / NetUtils / SrvSvc (slab buffer allocator, user/wksta/server/share/join info,
//     NetBIOS), MPR / MprApi / DavClnt, RAS / RasDlg, WLDAP32, and DirectPlay / DirectPlay8.
//
// Portable across x86_64-windows-gnu, x86-windows-gnu, aarch64-windows-gnu, and host zig test.
// Strictly uses 32-bit atomics only for 32-bit x86 compatibility.

const std = @import("std");
const builtin = @import("builtin");

// ============================================================================
// 1. ABI, Synchronization, UTF-8/UTF-16 & COM Primitives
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
pub const E_ACCESSDENIED: i32 = @bitCast(@as(u32, 0x80070005));
pub const E_HANDLE: i32 = @bitCast(@as(u32, 0x80070006));
pub const E_OUTOFMEMORY: i32 = @bitCast(@as(u32, 0x8007000E));
pub const E_INVALIDARG: i32 = @bitCast(@as(u32, 0x80070057));
pub const CLASS_E_NOAGGREGATION: i32 = @bitCast(@as(u32, 0x80040110));
pub const CLASS_E_CLASSNOTAVAILABLE: i32 = @bitCast(@as(u32, 0x80040111));
pub const INET_E_DEFAULT_ACTION: i32 = @bitCast(@as(u32, 0x800C0011));
pub const INET_E_RESOURCE_NOT_FOUND: i32 = @bitCast(@as(u32, 0x800C0005));

pub const ERROR_SUCCESS: u32 = 0;
pub const ERROR_FILE_NOT_FOUND: u32 = 2;
pub const ERROR_ACCESS_DENIED: u32 = 5;
pub const ERROR_INVALID_HANDLE: u32 = 6;
pub const ERROR_NOT_ENOUGH_MEMORY: u32 = 8;
pub const ERROR_OUTOFMEMORY: u32 = 14;
pub const ERROR_NOT_SUPPORTED: u32 = 50;
pub const ERROR_BAD_NET_NAME: u32 = 67;
pub const ERROR_INVALID_PARAMETER: u32 = 87;
pub const ERROR_BUFFER_OVERFLOW: u32 = 111;
pub const ERROR_CALL_NOT_IMPLEMENTED: u32 = 120;
pub const ERROR_INVALID_NAME: u32 = 123;
pub const ERROR_INVALID_LEVEL: u32 = 124;
pub const ERROR_INSUFFICIENT_BUFFER: u32 = 122;
pub const ERROR_ALREADY_EXISTS: u32 = 183;
pub const ERROR_MORE_DATA: u32 = 234;
pub const ERROR_NO_MORE_ITEMS: u32 = 259;
pub const ERROR_NO_DATA: u32 = 232;
pub const ERROR_IO_PENDING: u32 = 997;
pub const ERROR_NOT_FOUND: u32 = 1168;
pub const ERROR_NO_NETWORK: u32 = 1222;
pub const ERROR_NOT_CONNECTED: u32 = 2250;
pub const ERROR_EXTENDED_ERROR: u32 = 1208;
pub const ERROR_NO_MORE_FILES: u32 = 18;

// WinHTTP / WinINet error codes
pub const ERROR_INTERNET_OUT_OF_HANDLES: u32 = 12001;
pub const ERROR_INTERNET_TIMEOUT: u32 = 12002;
pub const ERROR_INTERNET_INTERNAL_ERROR: u32 = 12004;
pub const ERROR_INTERNET_INVALID_URL: u32 = 12005;
pub const ERROR_INTERNET_UNRECOGNIZED_SCHEME: u32 = 12006;
pub const ERROR_INTERNET_NAME_NOT_RESOLVED: u32 = 12007;
pub const ERROR_INTERNET_INVALID_OPTION: u32 = 12009;
pub const ERROR_INTERNET_OPTION_NOT_SETTABLE: u32 = 12011;
pub const ERROR_INTERNET_INCORRECT_HANDLE_TYPE: u32 = 12018;
pub const ERROR_INTERNET_INCORRECT_HANDLE_STATE: u32 = 12019;
pub const ERROR_INTERNET_ITEM_NOT_FOUND: u32 = 12028;
pub const ERROR_INTERNET_CANNOT_CONNECT: u32 = 12029;
pub const ERROR_HTTP_HEADER_NOT_FOUND: u32 = 12150;
pub const ERROR_WINHTTP_AUTODETECTION_FAILED: u32 = 12180;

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

pub const Guid = extern struct {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [8]u8,

    pub fn eql(a: Guid, b: Guid) bool {
        return a.data1 == b.data1 and a.data2 == b.data2 and a.data3 == b.data3 and
            std.mem.eql(u8, &a.data4, &b.data4);
    }
};

pub const IID_IUnknown = Guid{
    .data1 = 0x00000000,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};

pub const IID_IClassFactory = Guid{
    .data1 = 0x00000001,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};

pub const IID_IDispatch = Guid{
    .data1 = 0x00020400,
    .data2 = 0x0000,
    .data3 = 0x0000,
    .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 },
};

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

pub const GenericComVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    m03: *const fn (*anyopaque) callconv(win_cc) i32,
    m04: *const fn (*anyopaque) callconv(win_cc) i32,
    m05: *const fn (*anyopaque) callconv(win_cc) i32,
    m06: *const fn (*anyopaque) callconv(win_cc) i32,
    m07: *const fn (*anyopaque) callconv(win_cc) i32,
    m08: *const fn (*anyopaque) callconv(win_cc) i32,
    m09: *const fn (*anyopaque) callconv(win_cc) i32,
    m10: *const fn (*anyopaque) callconv(win_cc) i32,
    m11: *const fn (*anyopaque) callconv(win_cc) i32,
    m12: *const fn (*anyopaque) callconv(win_cc) i32,
    m13: *const fn (*anyopaque) callconv(win_cc) i32,
    m14: *const fn (*anyopaque) callconv(win_cc) i32,
    m15: *const fn (*anyopaque) callconv(win_cc) i32,
    m16: *const fn (*anyopaque) callconv(win_cc) i32,
    m17: *const fn (*anyopaque) callconv(win_cc) i32,
    m18: *const fn (*anyopaque) callconv(win_cc) i32,
    m19: *const fn (*anyopaque) callconv(win_cc) i32,
};

fn comGenericQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    if (riid == null) {
        ppv.* = null;
        return E_POINTER;
    }
    ppv.* = self;
    return S_OK;
}

fn comGenericAddRef(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}

fn comGenericRelease(_: *anyopaque) callconv(win_cc) u32 {
    return 1;
}

fn comGenericMethodOk(_: *anyopaque) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_generic_com_vtbl = GenericComVtbl{
    .QueryInterface = comGenericQI,
    .AddRef = comGenericAddRef,
    .Release = comGenericRelease,
    .m03 = comGenericMethodOk,
    .m04 = comGenericMethodOk,
    .m05 = comGenericMethodOk,
    .m06 = comGenericMethodOk,
    .m07 = comGenericMethodOk,
    .m08 = comGenericMethodOk,
    .m09 = comGenericMethodOk,
    .m10 = comGenericMethodOk,
    .m11 = comGenericMethodOk,
    .m12 = comGenericMethodOk,
    .m13 = comGenericMethodOk,
    .m14 = comGenericMethodOk,
    .m15 = comGenericMethodOk,
    .m16 = comGenericMethodOk,
    .m17 = comGenericMethodOk,
    .m18 = comGenericMethodOk,
    .m19 = comGenericMethodOk,
};

pub var g_generic_com_object = ComObject{ .lpVtbl = &g_generic_com_vtbl };

fn comFactoryQI(self: *anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return E_POINTER;
    };
    if (id.eql(IID_IUnknown) or id.eql(IID_IClassFactory)) {
        ppv.* = self;
        return S_OK;
    }
    ppv.* = null;
    return E_NOINTERFACE;
}

fn comFactoryCreateInstance(_: *anyopaque, outer: ?*anyopaque, riid: ?*const Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
    ppv.* = null;
    if (outer != null) return CLASS_E_NOAGGREGATION;
    if (riid == null) return E_INVALIDARG;
    ppv.* = &g_generic_com_object;
    return S_OK;
}

fn comFactoryLockServer(_: *anyopaque, _: i32) callconv(win_cc) i32 {
    return S_OK;
}

pub const g_com_factory_vtbl = IClassFactoryVtbl{
    .QueryInterface = comFactoryQI,
    .AddRef = comGenericAddRef,
    .Release = comGenericRelease,
    .CreateInstance = comFactoryCreateInstance,
    .LockServer = comFactoryLockServer,
};

pub var g_com_factory = ComObject{ .lpVtbl = &g_com_factory_vtbl };

pub fn standardDllGetClassObject(rclsid: ?*const Guid, riid: ?*const Guid, ppv: ?*?*anyopaque) i32 {
    const out = ppv orelse return E_POINTER;
    out.* = null;
    if (rclsid == null or riid == null) return E_INVALIDARG;
    const iid = riid.?;
    if (iid.eql(IID_IUnknown) or iid.eql(IID_IClassFactory)) {
        out.* = &g_com_factory;
        return S_OK;
    }
    out.* = &g_generic_com_object;
    return S_OK;
}

pub fn lenA(ptr: ?[*:0]const u8) usize {
    const p = ptr orelse return 0;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {}
    return i;
}

pub fn lenW(ptr: ?[*:0]const u16) usize {
    const p = ptr orelse return 0;
    var i: usize = 0;
    while (p[i] != 0) : (i += 1) {}
    return i;
}

pub fn copyAsciiToBuf(src: []const u8, dst: []u8) usize {
    if (dst.len == 0) return 0;
    const n = @min(src.len, dst.len - 1);
    @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
    return n;
}

pub fn asciiToUtf16Buf(src: []const u8, dst: []u16) usize {
    if (dst.len == 0) return 0;
    const n = @min(src.len, dst.len - 1);
    for (0..n) |i| dst[i] = src[i];
    dst[n] = 0;
    return n;
}

pub fn utf16ToAsciiBuf(src: []const u16, dst: []u8) usize {
    if (dst.len == 0) return 0;
    const n = @min(src.len, dst.len - 1);
    for (0..n) |i| dst[i] = if (src[i] < 0x80) @truncate(src[i]) else '?';
    dst[n] = 0;
    return n;
}

pub fn eqlAsciiIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

pub fn startsWithAsciiIgnoreCase(haystack: []const u8, prefix: []const u8) bool {
    if (haystack.len < prefix.len) return false;
    return eqlAsciiIgnoreCase(haystack[0..prefix.len], prefix);
}

fn parseUint(s: []const u8) ?u32 {
    if (s.len == 0) return null;
    var v: u32 = 0;
    for (s) |c| {
        if (c < '0' or c > '9') return null;
        const d: u32 = c - '0';
        const mul = @mulWithOverflow(v, 10);
        if (mul[1] != 0) return null;
        const add = @addWithOverflow(mul[0], d);
        if (add[1] != 0) return null;
        v = add[0];
    }
    return v;
}

fn fmtU32(val: u32, buf: []u8) []const u8 {
    var tmp: [16]u8 = undefined;
    var n: usize = 0;
    var v = val;
    if (v == 0) {
        if (buf.len > 0) buf[0] = '0';
        return buf[0..@min(1, buf.len)];
    }
    while (v > 0) : (n += 1) {
        tmp[n] = @intCast('0' + (v % 10));
        v /= 10;
    }
    const out_len = @min(n, buf.len);
    for (0..out_len) |i| {
        buf[i] = tmp[n - 1 - i];
    }
    return buf[0..out_len];
}

// ============================================================================
// 2. Winsock 2 / WinSock 1.1 / MSWSock Engine
// ============================================================================

pub const SOCKET = usize;
pub const INVALID_SOCKET: SOCKET = std.math.maxInt(SOCKET);
pub const SOCKET_ERROR: i32 = -1;

pub const AF_UNSPEC: i32 = 0;
pub const AF_INET: i32 = 2;
pub const AF_INET6: i32 = 23;

pub const SOCK_STREAM: i32 = 1;
pub const SOCK_DGRAM: i32 = 2;
pub const SOCK_RAW: i32 = 3;

pub const IPPROTO_IP: i32 = 0;
pub const IPPROTO_ICMP: i32 = 1;
pub const IPPROTO_TCP: i32 = 6;
pub const IPPROTO_UDP: i32 = 17;
pub const IPPROTO_IPV6: i32 = 41;

pub const SOL_SOCKET: i32 = 0xFFFF;
pub const SO_REUSEADDR: i32 = 0x0004;
pub const SO_KEEPALIVE: i32 = 0x0008;
pub const SO_BROADCAST: i32 = 0x0020;
pub const SO_LINGER: i32 = 0x0080;
pub const SO_SNDBUF: i32 = 0x1001;
pub const SO_RCVBUF: i32 = 0x1002;
pub const SO_SNDTIMEO: i32 = 0x1005;
pub const SO_RCVTIMEO: i32 = 0x1006;
pub const SO_ERROR: i32 = 0x1007;
pub const SO_TYPE: i32 = 0x1008;
pub const TCP_NODELAY: i32 = 0x0001;
pub const IPV6_V6ONLY: i32 = 27;

pub const FIONREAD: u32 = 0x4004667F;
pub const FIONBIO: u32 = 0x8004667E;
pub const SIO_GET_EXTENSION_FUNCTION_POINTER: u32 = 0xC8000006;

pub const WSABASEERR: i32 = 10000;
pub const WSAEINTR: i32 = 10004;
pub const WSAEBADF: i32 = 10009;
pub const WSAEACCES: i32 = 10013;
pub const WSAEFAULT: i32 = 10014;
pub const WSAEINVAL: i32 = 10022;
pub const WSAEMFILE: i32 = 10024;
pub const WSAEWOULDBLOCK: i32 = 10035;
pub const WSAEINPROGRESS: i32 = 10036;
pub const WSAENOTSOCK: i32 = 10038;
pub const WSAEMSGSIZE: i32 = 10040;
pub const WSAEPROTOTYPE: i32 = 10041;
pub const WSAENOPROTOOPT: i32 = 10042;
pub const WSAEPROTONOSUPPORT: i32 = 10043;
pub const WSAESOCKTNOSUPPORT: i32 = 10044;
pub const WSAEOPNOTSUPP: i32 = 10045;
pub const WSAEAFNOSUPPORT: i32 = 10047;
pub const WSAEADDRINUSE: i32 = 10048;
pub const WSAEADDRNOTAVAIL: i32 = 10049;
pub const WSAENETUNREACH: i32 = 10051;
pub const WSAECONNRESET: i32 = 10054;
pub const WSAENOBUFS: i32 = 10055;
pub const WSAEISCONN: i32 = 10056;
pub const WSAENOTCONN: i32 = 10057;
pub const WSAESHUTDOWN: i32 = 10058;
pub const WSAETIMEDOUT: i32 = 10060;
pub const WSAECONNREFUSED: i32 = 10061;
pub const WSANOTINITIALISED: i32 = 10093;
pub const WSAHOST_NOT_FOUND: i32 = 11001;
pub const WSANO_DATA: i32 = 11004;
pub const WSA_IO_PENDING: i32 = 997;
pub const WSA_INVALID_HANDLE: i32 = 6;
pub const WSA_INVALID_PARAMETER: i32 = 87;
pub const WSA_WAIT_EVENT_0: u32 = 0;
pub const WSA_WAIT_TIMEOUT: u32 = 258;
pub const WSA_WAIT_FAILED: u32 = 0xFFFFFFFF;

pub const FD_READ_BIT: u32 = 0;
pub const FD_WRITE_BIT: u32 = 1;
pub const FD_ACCEPT_BIT: u32 = 3;
pub const FD_CONNECT_BIT: u32 = 4;
pub const FD_CLOSE_BIT: u32 = 5;
pub const FD_READ: u32 = 1 << 0;
pub const FD_WRITE: u32 = 1 << 1;
pub const FD_ACCEPT: u32 = 1 << 3;
pub const FD_CONNECT: u32 = 1 << 4;
pub const FD_CLOSE: u32 = 1 << 5;

pub const POLLRDNORM: i16 = 0x0100;
pub const POLLRDBAND: i16 = 0x0200;
pub const POLLIN: i16 = POLLRDNORM | POLLRDBAND;
pub const POLLWRNORM: i16 = 0x0010;
pub const POLLOUT: i16 = POLLWRNORM;
pub const POLLERR: i16 = 0x0001;
pub const POLLHUP: i16 = 0x0002;
pub const POLLNVAL: i16 = 0x0004;

pub const WsaData = if (@sizeOf(usize) == 8) extern struct {
    wVersion: u16,
    wHighVersion: u16,
    iMaxSockets: u16,
    iMaxUdpDg: u16,
    lpVendorInfo: ?[*]u8,
    szDescription: [257]u8,
    szSystemStatus: [129]u8,
} else extern struct {
    wVersion: u16,
    wHighVersion: u16,
    szDescription: [257]u8,
    szSystemStatus: [129]u8,
    iMaxSockets: u16,
    iMaxUdpDg: u16,
    lpVendorInfo: ?[*]u8,
};

pub const SockAddr = extern struct {
    sa_family: u16,
    sa_data: [14]u8,
};

pub const SockAddrIn = extern struct {
    sin_family: u16,
    sin_port: u16,
    sin_addr: [4]u8,
    sin_zero: [8]u8,
};

pub const SockAddrIn6 = extern struct {
    sin6_family: u16,
    sin6_port: u16,
    sin6_flowinfo: u32,
    sin6_addr: [16]u8,
    sin6_scope_id: u32,
};

pub const SockAddrStorage = extern struct {
    ss_family: u16 = 0,
    pad1: [6]u8 = @splat(0),
    align_field: i64 = 0,
    pad2: [112]u8 = @splat(0),
};

pub const WsaBuf = extern struct {
    len: u32,
    buf: ?[*]u8,
};

pub const WsaOverlapped = extern struct {
    Internal: usize,
    InternalHigh: usize,
    Offset: u32,
    OffsetHigh: u32,
    hEvent: usize,
};

pub const WsaNetworkEvents = extern struct {
    lNetworkEvents: i32,
    iErrorCode: [10]i32,
};

pub const WsaPollFd = extern struct {
    fd: SOCKET,
    events: i16,
    revents: i16,
};

pub const FdSet = extern struct {
    fd_count: u32,
    fd_array: [64]SOCKET,
};

pub const TimeVal = extern struct {
    tv_sec: i32,
    tv_usec: i32,
};

pub const Linger = extern struct {
    l_onoff: u16,
    l_linger: u16,
};

pub const HostEnt = extern struct {
    h_name: ?[*:0]u8,
    h_aliases: ?[*]?[*:0]u8,
    h_addrtype: i16,
    h_length: i16,
    h_addr_list: ?[*]?[*]u8,
};

pub const ServEnt = extern struct {
    s_name: ?[*:0]u8,
    s_aliases: ?[*]?[*:0]u8,
    s_port: i16,
    s_proto: ?[*:0]u8,
};

pub const ProtoEnt = extern struct {
    p_name: ?[*:0]u8,
    p_aliases: ?[*]?[*:0]u8,
    p_proto: i16,
};

pub const AddrInfoA = extern struct {
    ai_flags: i32,
    ai_family: i32,
    ai_socktype: i32,
    ai_protocol: i32,
    ai_addrlen: usize,
    ai_canonname: ?[*:0]u8,
    ai_addr: ?*SockAddr,
    ai_next: ?*AddrInfoA,
};

pub const AddrInfoW = extern struct {
    ai_flags: i32,
    ai_family: i32,
    ai_socktype: i32,
    ai_protocol: i32,
    ai_addrlen: usize,
    ai_canonname: ?[*:0]u16,
    ai_addr: ?*SockAddr,
    ai_next: ?*AddrInfoW,
};

pub const WsaProtocolInfoA = extern struct {
    dwServiceFlags1: u32,
    dwServiceFlags2: u32,
    dwServiceFlags3: u32,
    dwServiceFlags4: u32,
    dwProviderFlags: u32,
    ProviderId: Guid,
    dwCatalogEntryId: u32,
    ProtocolChain: extern struct {
        ChainLen: i32,
        ChainEntries: [7]u32,
    },
    iVersion: i32,
    iAddressFamily: i32,
    iMaxSockAddr: i32,
    iMinSockAddr: i32,
    iSocketType: i32,
    iProtocol: i32,
    iProtocolMaxOffset: i32,
    iNetworkByteOrder: i32,
    iSecurityScheme: i32,
    dwMessageSize: u32,
    dwProviderReserved: u32,
    szProtocol: [256]u8,
};

pub const WsaMsg = extern struct {
    name: ?*SockAddr,
    namelen: i32,
    lpBuffers: ?[*]WsaBuf,
    dwBufferCount: u32,
    Control: WsaBuf,
    dwFlags: u32,
};

// Winsock Extension Function GUIDs
pub const WSAID_ACCEPTEX = Guid{ .data1 = 0xb5367df1, .data2 = 0xcbac, .data3 = 0x11cf, .data4 = .{ 0x95, 0xca, 0x00, 0x80, 0x5f, 0x48, 0xa1, 0x92 } };
pub const WSAID_CONNECTEX = Guid{ .data1 = 0x25a207b9, .data2 = 0xddf3, .data3 = 0x4660, .data4 = .{ 0x8e, 0xe9, 0x76, 0xe5, 0x8c, 0x74, 0x06, 0x3e } };
pub const WSAID_DISCONNECTEX = Guid{ .data1 = 0x7fda2e11, .data2 = 0x8630, .data3 = 0x436f, .data4 = .{ 0xa0, 0x31, 0xf5, 0x36, 0xa6, 0xee, 0xc1, 0x57 } };
pub const WSAID_GETACCEPTEXSOCKADDRS = Guid{ .data1 = 0xb5367df2, .data2 = 0xcbac, .data3 = 0x11cf, .data4 = .{ 0x95, 0xca, 0x00, 0x80, 0x5f, 0x48, 0xa1, 0x92 } };
pub const WSAID_TRANSMITFILE = Guid{ .data1 = 0xb5367df0, .data2 = 0xcbac, .data3 = 0x11cf, .data4 = .{ 0x95, 0xca, 0x00, 0x80, 0x5f, 0x48, 0xa1, 0x92 } };
pub const WSAID_WSARECVMSG = Guid{ .data1 = 0xf689d7c8, .data2 = 0x6f1f, .data3 = 0x436b, .data4 = .{ 0x8a, 0x53, 0xe5, 0x4f, 0xe3, 0x51, 0xc3, 0x22 } };
pub const WSAID_WSASENDMSG = Guid{ .data1 = 0xa441e712, .data2 = 0x754f, .data3 = 0x43ca, .data4 = .{ 0x84, 0xa7, 0x0d, 0xee, 0x44, 0xcf, 0x60, 0x6d } };

const MAX_SOCKETS: usize = 64;
const SOCK_RING_CAP: usize = 4096;
const SOCKET_HANDLE_BASE: SOCKET = 0x100;
const MAX_WSA_EVENTS: usize = 64;
const WSA_EVENT_BASE: usize = 0xE000;
const MAX_ADDRINFO_NODES: usize = 64;

const SockState = enum(u8) {
    free = 0,
    created,
    bound,
    listening,
    connected,
    shutdown_rd,
    shutdown_wr,
    shutdown_both,
};

const SocketEntry = struct {
    state: SockState = .free,
    family: i32 = AF_INET,
    sock_type: i32 = SOCK_STREAM,
    protocol: i32 = IPPROTO_TCP,
    non_blocking: bool = false,
    reuse_addr: i32 = 0,
    keep_alive: i32 = 0,
    broadcast: i32 = 0,
    tcp_nodelay: i32 = 0,
    ipv6_v6only: i32 = 1,
    snd_buf: i32 = 65536,
    rcv_buf: i32 = 65536,
    snd_timeo: i32 = 0,
    rcv_timeo: i32 = 0,
    last_so_error: i32 = 0,
    linger: Linger = .{ .l_onoff = 0, .l_linger = 0 },
    backlog: i32 = 0,
    local_addr: SockAddrStorage = .{},
    local_len: i32 = 0,
    peer_addr: SockAddrStorage = .{},
    peer_len: i32 = 0,
    peer_slot: i16 = -1,
    pending_accept_slot: i16 = -1,
    event_handle: usize = 0,
    event_mask: u32 = 0,
    triggered_events: u32 = 0,
    rx_buf: [SOCK_RING_CAP]u8 = @splat(0),
    rx_head: usize = 0,
    rx_len: usize = 0,
    rx_from: SockAddrStorage = .{},
    rx_from_len: i32 = 0,

    fn rxAvailable(self: *const SocketEntry) usize {
        return self.rx_len;
    }

    fn rxWrite(self: *SocketEntry, data: []const u8) usize {
        const space = SOCK_RING_CAP - self.rx_len;
        const n = @min(space, data.len);
        var tail = (self.rx_head + self.rx_len) % SOCK_RING_CAP;
        for (0..n) |i| {
            self.rx_buf[tail] = data[i];
            tail = (tail + 1) % SOCK_RING_CAP;
        }
        self.rx_len += n;
        return n;
    }

    fn rxRead(self: *SocketEntry, out: []u8, peek: bool) usize {
        const n = @min(self.rx_len, out.len);
        var cur = self.rx_head;
        for (0..n) |i| {
            out[i] = self.rx_buf[cur];
            cur = (cur + 1) % SOCK_RING_CAP;
        }
        if (!peek) {
            self.rx_head = cur;
            self.rx_len -= n;
        }
        return n;
    }
};

const WsaEventSlot = struct {
    in_use: bool = false,
    signaled: bool = false,
};

const AddrInfoNodeA = struct {
    in_use: bool = false,
    info: AddrInfoA = std.mem.zeroes(AddrInfoA),
    addr: SockAddrStorage = .{},
    canon: [64]u8 = @splat(0),
};

const AddrInfoNodeW = struct {
    in_use: bool = false,
    info: AddrInfoW = std.mem.zeroes(AddrInfoW),
    addr: SockAddrStorage = .{},
    canon: [64]u16 = @splat(0),
};

var g_wsa_lock: SpinLock = .{};
var g_wsa_refcount: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
var g_wsa_last_error: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
var g_next_ephemeral_port: u16 = 49152;
var g_sockets: [MAX_SOCKETS]SocketEntry = @splat(.{});
var g_wsa_events: [MAX_WSA_EVENTS]WsaEventSlot = @splat(.{});
var g_ai_pool_a: [MAX_ADDRINFO_NODES]AddrInfoNodeA = @splat(.{});
var g_ai_pool_w: [MAX_ADDRINFO_NODES]AddrInfoNodeW = @splat(.{});

// Thread-safe static ring buffer for inet_ntoa & gethostbyname/getservbyname/getprotobyname
var g_ntoa_ring: [8][20]u8 = @splat(@splat(0));
var g_ntoa_idx: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);

var g_host_name_buf: [64]u8 = blk: {
    var b: [64]u8 = @splat(0);
    const s = "vodka-host";
    for (s, 0..) |c, i| b[i] = c;
    break :blk b;
};
var g_host_addr_bytes: [4]u8 = .{ 127, 0, 0, 1 };
var g_host_addr_ptrs: [2]?[*]u8 = .{ &g_host_addr_bytes, null };
var g_host_aliases: [1]?[*:0]u8 = .{null};
var g_hostent: HostEnt = .{
    .h_name = @ptrCast(&g_host_name_buf),
    .h_aliases = &g_host_aliases,
    .h_addrtype = AF_INET,
    .h_length = 4,
    .h_addr_list = &g_host_addr_ptrs,
};

var g_serv_name_buf: [32]u8 = @splat(0);
var g_serv_proto_buf: [16]u8 = @splat(0);
var g_serv_aliases: [1]?[*:0]u8 = .{null};
var g_servent: ServEnt = .{
    .s_name = @ptrCast(&g_serv_name_buf),
    .s_aliases = &g_serv_aliases,
    .s_port = 0,
    .s_proto = @ptrCast(&g_serv_proto_buf),
};

var g_proto_name_buf: [32]u8 = @splat(0);
var g_proto_aliases: [1]?[*:0]u8 = .{null};
var g_protoent: ProtoEnt = .{
    .p_name = @ptrCast(&g_proto_name_buf),
    .p_aliases = &g_proto_aliases,
    .p_proto = 0,
};

pub fn wsaSetLastError(err: i32) void {
    g_wsa_last_error.store(@bitCast(err), .release);
}

pub fn wsaGetLastError() i32 {
    return @bitCast(g_wsa_last_error.load(.acquire));
}

pub fn wsaStartup(wVersionRequested: u16, lpWSAData: ?*WsaData) i32 {
    if (lpWSAData) |d| {
        d.* = std.mem.zeroes(WsaData);
        const major = wVersionRequested & 0xFF;
        const minor = (wVersionRequested >> 8) & 0xFF;
        d.wHighVersion = 0x0202;
        if (major < 1) {
            return 10092; // WSAVERNOTSUPPORTED
        } else if (major == 1) {
            d.wVersion = if (minor >= 1) 0x0101 else 0x0001;
        } else {
            d.wVersion = 0x0202;
        }
        d.iMaxSockets = @intCast(MAX_SOCKETS);
        d.iMaxUdpDg = 65507;
        d.lpVendorInfo = null;
        _ = copyAsciiToBuf("Vodka WinSock 2.2", &d.szDescription);
        _ = copyAsciiToBuf("Running", &d.szSystemStatus);
    }
    _ = g_wsa_refcount.fetchAdd(1, .acq_rel);
    wsaSetLastError(0);
    return 0;
}

pub fn wsaCleanup() i32 {
    const cur = g_wsa_refcount.load(.acquire);
    if (cur == 0) {
        wsaSetLastError(WSANOTINITIALISED);
        return SOCKET_ERROR;
    }
    _ = g_wsa_refcount.fetchSub(1, .acq_rel);
    wsaSetLastError(0);
    return 0;
}

pub fn htonsVal(v: u16) u16 {
    return @byteSwap(v);
}

pub fn ntohsVal(v: u16) u16 {
    return @byteSwap(v);
}

pub fn htonlVal(v: u32) u32 {
    return @byteSwap(v);
}

pub fn ntohlVal(v: u32) u32 {
    return @byteSwap(v);
}

pub fn parseIpv4(str: []const u8) ?[4]u8 {
    var octets: [4]u8 = undefined;
    var count: usize = 0;
    var start: usize = 0;
    var i: usize = 0;
    while (i <= str.len) : (i += 1) {
        if (i == str.len or str[i] == '.') {
            if (count >= 4) return null;
            const part = str[start..i];
            if (part.len == 0 or part.len > 3) return null;
            if (part.len > 1 and part[0] == '0') return null;
            const v = parseUint(part) orelse return null;
            if (v > 255) return null;
            octets[count] = @intCast(v);
            count += 1;
            start = i + 1;
        }
    }
    if (count != 4) return null;
    return octets;
}

pub fn formatIpv4(addr: [4]u8, buf: []u8) ?[]const u8 {
    var tmp: [20]u8 = undefined;
    var pos: usize = 0;
    for (0..4) |i| {
        if (i > 0) {
            tmp[pos] = '.';
            pos += 1;
        }
        var num_buf: [8]u8 = undefined;
        const s = fmtU32(addr[i], &num_buf);
        @memcpy(tmp[pos .. pos + s.len], s);
        pos += s.len;
    }
    if (pos + 1 > buf.len) return null;
    @memcpy(buf[0..pos], tmp[0..pos]);
    buf[pos] = 0;
    return buf[0..pos];
}

fn parseHex16(s: []const u8) ?u16 {
    if (s.len == 0 or s.len > 4) return null;
    var v: u16 = 0;
    for (s) |c| {
        const nib: u16 = switch (c) {
            '0'...'9' => c - '0',
            'a'...'f' => 10 + (c - 'a'),
            'A'...'F' => 10 + (c - 'A'),
            else => return null,
        };
        v = (v << 4) | nib;
    }
    return v;
}

pub fn parseIpv6(str: []const u8) ?[16]u8 {
    if (str.len < 2) return null;
    // Strip optional zone ID (%...)
    var s = str;
    if (std.mem.indexOfScalar(u8, s, '%')) |pct| {
        s = s[0..pct];
    }
    var head_groups: [8]u16 = @splat(0);
    var head_len: usize = 0;
    var tail_groups: [8]u16 = @splat(0);
    var tail_len: usize = 0;
    var saw_double_colon = false;

    var i: usize = 0;
    if (s.len >= 2 and s[0] == ':' and s[1] == ':') {
        saw_double_colon = true;
        i = 2;
        if (i == s.len) {
            return @splat(0);
        }
    } else if (s[0] == ':') {
        return null;
    }

    while (i < s.len) {
        const start = i;
        while (i < s.len and s[i] != ':') : (i += 1) {}
        const token = s[start..i];
        if (token.len == 0) return null;

        // Check for embedded IPv4 tail (e.g. ::ffff:127.0.0.1)
        if (std.mem.indexOfScalar(u8, token, '.') != null) {
            if (i != s.len) return null; // must be final token
            const v4 = parseIpv4(token) orelse return null;
            const g1: u16 = (@as(u16, v4[0]) << 8) | v4[1];
            const g2: u16 = (@as(u16, v4[2]) << 8) | v4[3];
            if (!saw_double_colon) {
                if (head_len + 2 > 8) return null;
                head_groups[head_len] = g1;
                head_groups[head_len + 1] = g2;
                head_len += 2;
            } else {
                if (tail_len + 2 > 8) return null;
                tail_groups[tail_len] = g1;
                tail_groups[tail_len + 1] = g2;
                tail_len += 2;
            }
            break;
        }

        const g = parseHex16(token) orelse return null;
        if (!saw_double_colon) {
            if (head_len >= 8) return null;
            head_groups[head_len] = g;
            head_len += 1;
        } else {
            if (tail_len >= 8) return null;
            tail_groups[tail_len] = g;
            tail_len += 1;
        }

        if (i == s.len) break;
        // s[i] == ':'
        if (i + 1 < s.len and s[i + 1] == ':') {
            if (saw_double_colon) return null;
            saw_double_colon = true;
            i += 2;
            if (i == s.len) break;
        } else {
            i += 1;
            if (i == s.len) return null; // trailing single colon
        }
    }

    var groups: [8]u16 = @splat(0);
    if (!saw_double_colon) {
        if (head_len != 8) return null;
        groups = head_groups;
    } else {
        if (head_len + tail_len >= 8) return null;
        for (0..head_len) |idx| groups[idx] = head_groups[idx];
        const tail_start = 8 - tail_len;
        for (0..tail_len) |idx| groups[tail_start + idx] = tail_groups[idx];
    }

    var out: [16]u8 = undefined;
    for (0..8) |idx| {
        out[idx * 2] = @intCast((groups[idx] >> 8) & 0xFF);
        out[idx * 2 + 1] = @intCast(groups[idx] & 0xFF);
    }
    return out;
}

pub fn formatIpv6(addr: [16]u8, buf: []u8) ?[]const u8 {
    var groups: [8]u16 = undefined;
    for (0..8) |i| {
        groups[i] = (@as(u16, addr[i * 2]) << 8) | addr[i * 2 + 1];
    }
    // Find longest run of >=2 zeros (RFC 5952)
    var best_start: usize = 8;
    var best_len: usize = 0;
    var cur_start: usize = 0;
    var cur_len: usize = 0;
    for (0..8) |i| {
        if (groups[i] == 0) {
            if (cur_len == 0) cur_start = i;
            cur_len += 1;
            if (cur_len > best_len) {
                best_len = cur_len;
                best_start = cur_start;
            }
        } else {
            cur_len = 0;
        }
    }
    if (best_len < 2) {
        best_start = 8;
        best_len = 0;
    }

    var tmp: [48]u8 = undefined;
    var pos: usize = 0;
    const hex_chars = "0123456789abcdef";
    var i: usize = 0;
    while (i < 8) {
        if (i == best_start) {
            tmp[pos] = ':';
            tmp[pos + 1] = ':';
            pos += 2;
            i += best_len;
            continue;
        }
        if (i > 0 and !(best_len > 0 and i == best_start + best_len)) {
            tmp[pos] = ':';
            pos += 1;
        }
        const g = groups[i];
        var started = false;
        var shift: i32 = 12;
        while (shift >= 0) : (shift -= 4) {
            const nib: usize = @intCast((g >> @intCast(shift)) & 0xF);
            if (nib != 0 or started or shift == 0) {
                tmp[pos] = hex_chars[nib];
                pos += 1;
                started = true;
            }
        }
        i += 1;
    }
    if (pos + 1 > buf.len) return null;
    @memcpy(buf[0..pos], tmp[0..pos]);
    buf[pos] = 0;
    return buf[0..pos];
}

pub fn inetAddr(cp: ?[*:0]const u8) u32 {
    const p = cp orelse return 0xFFFFFFFF;
    const s = p[0..lenA(p)];
    if (parseIpv4(s)) |oct| {
        return @as(u32, oct[0]) | (@as(u32, oct[1]) << 8) | (@as(u32, oct[2]) << 16) | (@as(u32, oct[3]) << 24);
    }
    return 0xFFFFFFFF;
}

pub fn inetNtoa(in_addr: u32) [*:0]u8 {
    const idx = g_ntoa_idx.fetchAdd(1, .monotonic) % g_ntoa_ring.len;
    const oct: [4]u8 = .{
        @intCast(in_addr & 0xFF),
        @intCast((in_addr >> 8) & 0xFF),
        @intCast((in_addr >> 16) & 0xFF),
        @intCast((in_addr >> 24) & 0xFF),
    };
    _ = formatIpv4(oct, &g_ntoa_ring[idx]);
    return @ptrCast(&g_ntoa_ring[idx]);
}

pub fn inetPtonA(af: i32, src: ?[*:0]const u8, dst: ?*anyopaque) i32 {
    const s_ptr = src orelse {
        wsaSetLastError(WSAEFAULT);
        return -1;
    };
    const d_ptr = dst orelse {
        wsaSetLastError(WSAEFAULT);
        return -1;
    };
    const s = s_ptr[0..lenA(s_ptr)];
    if (af == AF_INET) {
        const oct = parseIpv4(s) orelse return 0;
        const out: *[4]u8 = @ptrCast(d_ptr);
        out.* = oct;
        return 1;
    } else if (af == AF_INET6) {
        const bytes = parseIpv6(s) orelse return 0;
        const out: *[16]u8 = @ptrCast(d_ptr);
        out.* = bytes;
        return 1;
    }
    wsaSetLastError(WSAEAFNOSUPPORT);
    return -1;
}

pub fn inetPtonW(af: i32, src: ?[*:0]const u16, dst: ?*anyopaque) i32 {
    const s_ptr = src orelse {
        wsaSetLastError(WSAEFAULT);
        return -1;
    };
    var abuf: [128]u8 = @splat(0);
    _ = utf16ToAsciiBuf(s_ptr[0..lenW(s_ptr)], &abuf);
    return inetPtonA(af, @ptrCast(&abuf), dst);
}

pub fn inetNtopA(af: i32, src: ?*const anyopaque, dst: ?[*]u8, size: usize) ?[*:0]const u8 {
    const s_ptr = src orelse {
        wsaSetLastError(WSAEFAULT);
        return null;
    };
    const d_ptr = dst orelse {
        wsaSetLastError(WSAEFAULT);
        return null;
    };
    if (size == 0) {
        wsaSetLastError(WSAEINVAL);
        return null;
    }
    if (af == AF_INET) {
        const bytes: *const [4]u8 = @ptrCast(s_ptr);
        _ = formatIpv4(bytes.*, d_ptr[0..size]) orelse {
            wsaSetLastError(WSAEINVAL);
            return null;
        };
        return @ptrCast(d_ptr);
    } else if (af == AF_INET6) {
        const bytes: *const [16]u8 = @ptrCast(s_ptr);
        _ = formatIpv6(bytes.*, d_ptr[0..size]) orelse {
            wsaSetLastError(WSAEINVAL);
            return null;
        };
        return @ptrCast(d_ptr);
    }
    wsaSetLastError(WSAEAFNOSUPPORT);
    return null;
}

pub fn inetNtopW(af: i32, src: ?*const anyopaque, dst: ?[*]u16, size: usize) ?[*:0]const u16 {
    const d_ptr = dst orelse {
        wsaSetLastError(WSAEFAULT);
        return null;
    };
    var abuf: [64]u8 = @splat(0);
    const res = inetNtopA(af, src, &abuf, abuf.len) orelse return null;
    const alen = lenA(res);
    if (alen + 1 > size) {
        wsaSetLastError(WSAEINVAL);
        return null;
    }
    _ = asciiToUtf16Buf(abuf[0..alen], d_ptr[0..size]);
    return @ptrCast(d_ptr);
}

pub fn wsaAddressToStringA(
    sa: ?*const SockAddr,
    sa_len: u32,
    out_buf: ?[*]u8,
    out_len: ?*u32,
) i32 {
    const addr = sa orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    const len_ptr = out_len orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    var tmp: [80]u8 = @splat(0);
    var pos: usize = 0;
    if (addr.sa_family == AF_INET and sa_len >= @sizeOf(SockAddrIn)) {
        const sin: *const SockAddrIn = @ptrCast(@alignCast(addr));
        const ip = formatIpv4(sin.sin_addr, &tmp) orelse return SOCKET_ERROR;
        pos = ip.len;
        const port = ntohsVal(sin.sin_port);
        if (port != 0) {
            tmp[pos] = ':';
            pos += 1;
            var pbuf: [8]u8 = undefined;
            const ps = fmtU32(port, &pbuf);
            @memcpy(tmp[pos .. pos + ps.len], ps);
            pos += ps.len;
        }
    } else if (addr.sa_family == AF_INET6 and sa_len >= @sizeOf(SockAddrIn6)) {
        const sin6: *const SockAddrIn6 = @ptrCast(@alignCast(addr));
        const port = ntohsVal(sin6.sin6_port);
        if (port != 0) {
            tmp[pos] = '[';
            pos += 1;
        }
        const ip = formatIpv6(sin6.sin6_addr, tmp[pos..]) orelse return SOCKET_ERROR;
        pos += ip.len;
        if (port != 0) {
            tmp[pos] = ']';
            tmp[pos + 1] = ':';
            pos += 2;
            var pbuf: [8]u8 = undefined;
            const ps = fmtU32(port, &pbuf);
            @memcpy(tmp[pos .. pos + ps.len], ps);
            pos += ps.len;
        }
    } else {
        wsaSetLastError(WSAEINVAL);
        return SOCKET_ERROR;
    }
    const needed: u32 = @intCast(pos + 1);
    if (out_buf == null or len_ptr.* < needed) {
        len_ptr.* = needed;
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    }
    @memcpy(out_buf.?[0..pos], tmp[0..pos]);
    out_buf.?[pos] = 0;
    len_ptr.* = needed;
    return 0;
}

pub fn wsaAddressToStringW(
    sa: ?*const SockAddr,
    sa_len: u32,
    out_buf: ?[*]u16,
    out_len: ?*u32,
) i32 {
    const len_ptr = out_len orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    var abuf: [80]u8 = @splat(0);
    var alen: u32 = abuf.len;
    if (wsaAddressToStringA(sa, sa_len, &abuf, &alen) != 0) return SOCKET_ERROR;
    if (out_buf == null or len_ptr.* < alen) {
        len_ptr.* = alen;
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    }
    _ = asciiToUtf16Buf(abuf[0 .. alen - 1], out_buf.?[0..len_ptr.*]);
    len_ptr.* = alen;
    return 0;
}

pub fn wsaStringToAddressA(
    addr_str: ?[*:0]const u8,
    af: i32,
    sa_out: ?*SockAddr,
    sa_len: ?*i32,
) i32 {
    const s_ptr = addr_str orelse {
        wsaSetLastError(WSAEINVAL);
        return SOCKET_ERROR;
    };
    const out = sa_out orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    const len_ptr = sa_len orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    const s = s_ptr[0..lenA(s_ptr)];
    if (af == AF_INET) {
        if (len_ptr.* < @sizeOf(SockAddrIn)) {
            len_ptr.* = @sizeOf(SockAddrIn);
            wsaSetLastError(WSAEFAULT);
            return SOCKET_ERROR;
        }
        var ip_part = s;
        var port: u16 = 0;
        if (std.mem.indexOfScalar(u8, s, ':')) |col| {
            ip_part = s[0..col];
            const pv = parseUint(s[col + 1 ..]) orelse {
                wsaSetLastError(WSAEINVAL);
                return SOCKET_ERROR;
            };
            if (pv > 65535) {
                wsaSetLastError(WSAEINVAL);
                return SOCKET_ERROR;
            }
            port = @intCast(pv);
        }
        const oct = parseIpv4(ip_part) orelse {
            wsaSetLastError(WSAEINVAL);
            return SOCKET_ERROR;
        };
        const sin: *SockAddrIn = @ptrCast(@alignCast(out));
        sin.* = std.mem.zeroes(SockAddrIn);
        sin.sin_family = AF_INET;
        sin.sin_port = htonsVal(port);
        sin.sin_addr = oct;
        len_ptr.* = @sizeOf(SockAddrIn);
        return 0;
    } else if (af == AF_INET6) {
        if (len_ptr.* < @sizeOf(SockAddrIn6)) {
            len_ptr.* = @sizeOf(SockAddrIn6);
            wsaSetLastError(WSAEFAULT);
            return SOCKET_ERROR;
        }
        var ip_part = s;
        var port: u16 = 0;
        if (s.len > 2 and s[0] == '[') {
            if (std.mem.indexOfScalar(u8, s, ']')) |rb| {
                ip_part = s[1..rb];
                if (rb + 1 < s.len and s[rb + 1] == ':') {
                    const pv = parseUint(s[rb + 2 ..]) orelse {
                        wsaSetLastError(WSAEINVAL);
                        return SOCKET_ERROR;
                    };
                    if (pv > 65535) {
                        wsaSetLastError(WSAEINVAL);
                        return SOCKET_ERROR;
                    }
                    port = @intCast(pv);
                }
            }
        }
        const bytes = parseIpv6(ip_part) orelse {
            wsaSetLastError(WSAEINVAL);
            return SOCKET_ERROR;
        };
        const sin6: *SockAddrIn6 = @ptrCast(@alignCast(out));
        sin6.* = std.mem.zeroes(SockAddrIn6);
        sin6.sin6_family = AF_INET6;
        sin6.sin6_port = htonsVal(port);
        sin6.sin6_addr = bytes;
        len_ptr.* = @sizeOf(SockAddrIn6);
        return 0;
    }
    wsaSetLastError(WSAEAFNOSUPPORT);
    return SOCKET_ERROR;
}

pub fn wsaStringToAddressW(
    addr_str: ?[*:0]const u16,
    af: i32,
    sa_out: ?*SockAddr,
    sa_len: ?*i32,
) i32 {
    const s_ptr = addr_str orelse {
        wsaSetLastError(WSAEINVAL);
        return SOCKET_ERROR;
    };
    var abuf: [128]u8 = @splat(0);
    _ = utf16ToAsciiBuf(s_ptr[0..lenW(s_ptr)], &abuf);
    return wsaStringToAddressA(@ptrCast(&abuf), af, sa_out, sa_len);
}

fn socketSlotFromHandle(s: SOCKET) ?usize {
    if (s < SOCKET_HANDLE_BASE) return null;
    const idx = s - SOCKET_HANDLE_BASE;
    if (idx >= MAX_SOCKETS) return null;
    if (g_sockets[idx].state == .free) return null;
    return idx;
}

fn allocSocketLocked(af: i32, stype: i32, proto: i32) ?usize {
    for (0..MAX_SOCKETS) |i| {
        if (g_sockets[i].state == .free) {
            g_sockets[i] = .{
                .state = .created,
                .family = af,
                .sock_type = stype,
                .protocol = if (proto != 0) proto else if (stype == SOCK_DGRAM) IPPROTO_UDP else IPPROTO_TCP,
            };
            return i;
        }
    }
    return null;
}

fn extractPort(sa: *const SockAddrStorage) u16 {
    if (sa.ss_family == AF_INET) {
        const sin: *const SockAddrIn = @ptrCast(sa);
        return ntohsVal(sin.sin_port);
    } else if (sa.ss_family == AF_INET6) {
        const sin6: *const SockAddrIn6 = @ptrCast(sa);
        return ntohsVal(sin6.sin6_port);
    }
    return 0;
}

fn assignPort(sa: *SockAddrStorage, family: i32, port: u16) void {
    if (family == AF_INET) {
        const sin: *SockAddrIn = @ptrCast(sa);
        sin.sin_family = AF_INET;
        sin.sin_port = htonsVal(port);
    } else if (family == AF_INET6) {
        const sin6: *SockAddrIn6 = @ptrCast(sa);
        sin6.sin6_family = AF_INET6;
        sin6.sin6_port = htonsVal(port);
    }
}

fn nextEphemeralPortLocked() u16 {
    const p = g_next_ephemeral_port;
    g_next_ephemeral_port = if (p >= 65000) 49152 else p + 1;
    return p;
}

fn signalSocketEventLocked(slot: usize, ev_bit: u32) void {
    g_sockets[slot].triggered_events |= ev_bit;
    const eh = g_sockets[slot].event_handle;
    if (eh >= WSA_EVENT_BASE and (g_sockets[slot].event_mask & ev_bit) != 0) {
        const eidx = eh - WSA_EVENT_BASE;
        if (eidx < MAX_WSA_EVENTS and g_wsa_events[eidx].in_use) {
            g_wsa_events[eidx].signaled = true;
        }
    }
}

pub fn wsaSocketCreate(af: i32, stype: i32, proto: i32) SOCKET {
    if (af != AF_INET and af != AF_INET6 and af != AF_UNSPEC) {
        wsaSetLastError(WSAEAFNOSUPPORT);
        return INVALID_SOCKET;
    }
    if (stype != SOCK_STREAM and stype != SOCK_DGRAM and stype != SOCK_RAW) {
        wsaSetLastError(WSAESOCKTNOSUPPORT);
        return INVALID_SOCKET;
    }
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = allocSocketLocked(if (af == AF_UNSPEC) AF_INET else af, stype, proto) orelse {
        wsaSetLastError(WSAEMFILE);
        return INVALID_SOCKET;
    };
    wsaSetLastError(0);
    return SOCKET_HANDLE_BASE + slot;
}

pub fn wsaCloseSocket(s: SOCKET) i32 {
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return SOCKET_ERROR;
    };
    const peer = g_sockets[slot].peer_slot;
    if (peer >= 0 and @as(usize, @intCast(peer)) < MAX_SOCKETS) {
        const p: usize = @intCast(peer);
        if (g_sockets[p].peer_slot == @as(i16, @intCast(slot))) {
            g_sockets[p].peer_slot = -1;
            signalSocketEventLocked(p, FD_CLOSE);
        }
    }
    g_sockets[slot] = .{};
    wsaSetLastError(0);
    return 0;
}

pub fn wsaBind(s: SOCKET, name: ?*const SockAddr, namelen: i32) i32 {
    const addr = name orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    if (namelen < @sizeOf(SockAddrIn)) {
        wsaSetLastError(WSAEINVAL);
        return SOCKET_ERROR;
    }
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return SOCKET_ERROR;
    };
    const copy_len: usize = @min(@as(usize, @intCast(namelen)), @sizeOf(SockAddrStorage));
    g_sockets[slot].local_addr = .{};
    const dst_bytes: [*]u8 = @ptrCast(&g_sockets[slot].local_addr);
    const src_bytes: [*]const u8 = @ptrCast(addr);
    @memcpy(dst_bytes[0..copy_len], src_bytes[0..copy_len]);
    g_sockets[slot].local_len = @intCast(copy_len);
    if (extractPort(&g_sockets[slot].local_addr) == 0) {
        assignPort(&g_sockets[slot].local_addr, g_sockets[slot].family, nextEphemeralPortLocked());
    }
    g_sockets[slot].state = .bound;
    wsaSetLastError(0);
    return 0;
}

pub fn wsaListen(s: SOCKET, backlog: i32) i32 {
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return SOCKET_ERROR;
    };
    if (g_sockets[slot].sock_type != SOCK_STREAM) {
        wsaSetLastError(WSAEOPNOTSUPP);
        return SOCKET_ERROR;
    }
    if (g_sockets[slot].state != .bound and g_sockets[slot].state != .listening) {
        wsaSetLastError(WSAEINVAL);
        return SOCKET_ERROR;
    }
    g_sockets[slot].backlog = if (backlog <= 0) 5 else backlog;
    g_sockets[slot].state = .listening;
    wsaSetLastError(0);
    return 0;
}

pub fn wsaConnect(s: SOCKET, name: ?*const SockAddr, namelen: i32) i32 {
    const addr = name orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    if (namelen < @sizeOf(SockAddrIn)) {
        wsaSetLastError(WSAEINVAL);
        return SOCKET_ERROR;
    }
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return SOCKET_ERROR;
    };
    const copy_len: usize = @min(@as(usize, @intCast(namelen)), @sizeOf(SockAddrStorage));
    g_sockets[slot].peer_addr = .{};
    const dst_bytes: [*]u8 = @ptrCast(&g_sockets[slot].peer_addr);
    const src_bytes: [*]const u8 = @ptrCast(addr);
    @memcpy(dst_bytes[0..copy_len], src_bytes[0..copy_len]);
    g_sockets[slot].peer_len = @intCast(copy_len);

    // Ensure local ephemeral port if unbound
    if (g_sockets[slot].local_len == 0) {
        if (g_sockets[slot].family == AF_INET) {
            const sin: *SockAddrIn = @ptrCast(&g_sockets[slot].local_addr);
            sin.* = std.mem.zeroes(SockAddrIn);
            sin.sin_family = AF_INET;
            sin.sin_addr = .{ 127, 0, 0, 1 };
            sin.sin_port = htonsVal(nextEphemeralPortLocked());
            g_sockets[slot].local_len = @sizeOf(SockAddrIn);
        } else {
            const sin6: *SockAddrIn6 = @ptrCast(&g_sockets[slot].local_addr);
            sin6.* = std.mem.zeroes(SockAddrIn6);
            sin6.sin6_family = AF_INET6;
            sin6.sin6_addr[15] = 1;
            sin6.sin6_port = htonsVal(nextEphemeralPortLocked());
            g_sockets[slot].local_len = @sizeOf(SockAddrIn6);
        }
    }

    const target_port = extractPort(&g_sockets[slot].peer_addr);
    if (g_sockets[slot].sock_type == SOCK_STREAM) {
        // Match a listening local socket on the target port
        for (0..MAX_SOCKETS) |i| {
            if (i != slot and g_sockets[i].state == .listening and
                g_sockets[i].family == g_sockets[slot].family and
                extractPort(&g_sockets[i].local_addr) == target_port)
            {
                const srv_conn = allocSocketLocked(g_sockets[i].family, SOCK_STREAM, g_sockets[i].protocol) orelse {
                    wsaSetLastError(WSAEMFILE);
                    return SOCKET_ERROR;
                };
                g_sockets[srv_conn].state = .connected;
                g_sockets[srv_conn].local_addr = g_sockets[i].local_addr;
                g_sockets[srv_conn].local_len = g_sockets[i].local_len;
                g_sockets[srv_conn].peer_addr = g_sockets[slot].local_addr;
                g_sockets[srv_conn].peer_len = g_sockets[slot].local_len;
                g_sockets[srv_conn].peer_slot = @intCast(slot);

                g_sockets[slot].state = .connected;
                g_sockets[slot].peer_slot = @intCast(srv_conn);
                g_sockets[i].pending_accept_slot = @intCast(srv_conn);

                signalSocketEventLocked(i, FD_ACCEPT);
                signalSocketEventLocked(slot, FD_CONNECT | FD_WRITE);
                wsaSetLastError(0);
                return 0;
            }
        }
        wsaSetLastError(WSAECONNREFUSED);
        return SOCKET_ERROR;
    }

    // UDP connected socket simply records default peer
    g_sockets[slot].state = .connected;
    signalSocketEventLocked(slot, FD_WRITE);
    wsaSetLastError(0);
    return 0;
}

pub fn wsaAccept(s: SOCKET, addr_out: ?*SockAddr, addrlen_inout: ?*i32) SOCKET {
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return INVALID_SOCKET;
    };
    if (g_sockets[slot].state != .listening) {
        wsaSetLastError(WSAEINVAL);
        return INVALID_SOCKET;
    }
    const pending = g_sockets[slot].pending_accept_slot;
    if (pending < 0 or @as(usize, @intCast(pending)) >= MAX_SOCKETS) {
        wsaSetLastError(WSAEWOULDBLOCK);
        return INVALID_SOCKET;
    }
    const acc: usize = @intCast(pending);
    g_sockets[slot].pending_accept_slot = -1;
    if (addr_out != null and addrlen_inout != null) {
        const avail = addrlen_inout.?.*;
        const copy_n: usize = @min(@as(usize, @intCast(@max(avail, 0))), @as(usize, @intCast(g_sockets[acc].peer_len)));
        const dst: [*]u8 = @ptrCast(addr_out.?);
        const src: [*]const u8 = @ptrCast(&g_sockets[acc].peer_addr);
        @memcpy(dst[0..copy_n], src[0..copy_n]);
        addrlen_inout.?.* = g_sockets[acc].peer_len;
    }
    wsaSetLastError(0);
    return SOCKET_HANDLE_BASE + acc;
}

pub fn wsaSend(s: SOCKET, buf: ?[*]const u8, len: i32, _: i32) i32 {
    if (len < 0) {
        wsaSetLastError(WSAEINVAL);
        return SOCKET_ERROR;
    }
    if (len == 0) return 0;
    const data_ptr = buf orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return SOCKET_ERROR;
    };
    if (g_sockets[slot].state == .shutdown_wr or g_sockets[slot].state == .shutdown_both) {
        wsaSetLastError(WSAESHUTDOWN);
        return SOCKET_ERROR;
    }
    const peer = g_sockets[slot].peer_slot;
    if (peer >= 0 and @as(usize, @intCast(peer)) < MAX_SOCKETS) {
        const p: usize = @intCast(peer);
        const n = g_sockets[p].rxWrite(data_ptr[0..@intCast(len)]);
        if (n == 0) {
            wsaSetLastError(WSAEWOULDBLOCK);
            return SOCKET_ERROR;
        }
        g_sockets[p].rx_from = g_sockets[slot].local_addr;
        g_sockets[p].rx_from_len = g_sockets[slot].local_len;
        signalSocketEventLocked(p, FD_READ);
        wsaSetLastError(0);
        return @intCast(n);
    }
    if (g_sockets[slot].sock_type == SOCK_DGRAM and g_sockets[slot].state == .connected) {
        const target_port = extractPort(&g_sockets[slot].peer_addr);
        for (0..MAX_SOCKETS) |i| {
            if (g_sockets[i].state != .free and g_sockets[i].sock_type == SOCK_DGRAM and
                extractPort(&g_sockets[i].local_addr) == target_port)
            {
                const n = g_sockets[i].rxWrite(data_ptr[0..@intCast(len)]);
                g_sockets[i].rx_from = g_sockets[slot].local_addr;
                g_sockets[i].rx_from_len = g_sockets[slot].local_len;
                signalSocketEventLocked(i, FD_READ);
                wsaSetLastError(0);
                return @intCast(n);
            }
        }
        return len;
    }
    wsaSetLastError(WSAENOTCONN);
    return SOCKET_ERROR;
}

pub fn wsaRecv(s: SOCKET, buf: ?[*]u8, len: i32, flags: i32) i32 {
    if (len < 0) {
        wsaSetLastError(WSAEINVAL);
        return SOCKET_ERROR;
    }
    if (len == 0) return 0;
    const out_ptr = buf orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return SOCKET_ERROR;
    };
    const peek = (flags & 0x02) != 0; // MSG_PEEK
    if (g_sockets[slot].rxAvailable() == 0) {
        if (g_sockets[slot].sock_type == SOCK_STREAM and g_sockets[slot].peer_slot < 0 and
            g_sockets[slot].state == .connected)
        {
            return 0; // graceful EOF
        }
        wsaSetLastError(WSAEWOULDBLOCK);
        return SOCKET_ERROR;
    }
    const n = g_sockets[slot].rxRead(out_ptr[0..@intCast(len)], peek);
    wsaSetLastError(0);
    return @intCast(n);
}

pub fn wsaSendTo(s: SOCKET, buf: ?[*]const u8, len: i32, flags: i32, to: ?*const SockAddr, tolen: i32) i32 {
    if (to == null) return wsaSend(s, buf, len, flags);
    if (len < 0) {
        wsaSetLastError(WSAEINVAL);
        return SOCKET_ERROR;
    }
    const data_ptr = buf orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    if (tolen < @sizeOf(SockAddrIn)) {
        wsaSetLastError(WSAEINVAL);
        return SOCKET_ERROR;
    }
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return SOCKET_ERROR;
    };
    if (g_sockets[slot].local_len == 0) {
        const sin: *SockAddrIn = @ptrCast(&g_sockets[slot].local_addr);
        sin.* = std.mem.zeroes(SockAddrIn);
        sin.sin_family = AF_INET;
        sin.sin_addr = .{ 127, 0, 0, 1 };
        sin.sin_port = htonsVal(nextEphemeralPortLocked());
        g_sockets[slot].local_len = @sizeOf(SockAddrIn);
    }
    var dst_st: SockAddrStorage = .{};
    const clen: usize = @min(@as(usize, @intCast(tolen)), @sizeOf(SockAddrStorage));
    const dst_b: [*]u8 = @ptrCast(&dst_st);
    const src_b: [*]const u8 = @ptrCast(to.?);
    @memcpy(dst_b[0..clen], src_b[0..clen]);
    const target_port = extractPort(&dst_st);

    for (0..MAX_SOCKETS) |i| {
        if (g_sockets[i].state != .free and g_sockets[i].sock_type == g_sockets[slot].sock_type and
            extractPort(&g_sockets[i].local_addr) == target_port)
        {
            const n = g_sockets[i].rxWrite(data_ptr[0..@intCast(len)]);
            g_sockets[i].rx_from = g_sockets[slot].local_addr;
            g_sockets[i].rx_from_len = g_sockets[slot].local_len;
            signalSocketEventLocked(i, FD_READ);
            wsaSetLastError(0);
            return @intCast(n);
        }
    }
    wsaSetLastError(0);
    return len;
}

pub fn wsaRecvFrom(s: SOCKET, buf: ?[*]u8, len: i32, flags: i32, from: ?*SockAddr, fromlen: ?*i32) i32 {
    if (len < 0) {
        wsaSetLastError(WSAEINVAL);
        return SOCKET_ERROR;
    }
    const out_ptr = buf orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return SOCKET_ERROR;
    };
    if (g_sockets[slot].rxAvailable() == 0) {
        wsaSetLastError(WSAEWOULDBLOCK);
        return SOCKET_ERROR;
    }
    const peek = (flags & 0x02) != 0;
    const n = g_sockets[slot].rxRead(out_ptr[0..@intCast(len)], peek);
    if (from != null and fromlen != null and g_sockets[slot].rx_from_len > 0) {
        const avail = @max(fromlen.?.*, 0);
        const cn: usize = @min(@as(usize, @intCast(avail)), @as(usize, @intCast(g_sockets[slot].rx_from_len)));
        const dst: [*]u8 = @ptrCast(from.?);
        const src: [*]const u8 = @ptrCast(&g_sockets[slot].rx_from);
        @memcpy(dst[0..cn], src[0..cn]);
        fromlen.?.* = g_sockets[slot].rx_from_len;
    }
    wsaSetLastError(0);
    return @intCast(n);
}

pub fn wsaShutdown(s: SOCKET, how: i32) i32 {
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return SOCKET_ERROR;
    };
    g_sockets[slot].state = switch (how) {
        0 => .shutdown_rd,
        1 => .shutdown_wr,
        else => .shutdown_both,
    };
    wsaSetLastError(0);
    return 0;
}

pub fn wsaIoctlSocket(s: SOCKET, cmd: u32, argp: ?*u32) i32 {
    const arg = argp orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return SOCKET_ERROR;
    };
    if (cmd == FIONBIO) {
        g_sockets[slot].non_blocking = (arg.* != 0);
        wsaSetLastError(0);
        return 0;
    } else if (cmd == FIONREAD) {
        arg.* = @intCast(g_sockets[slot].rxAvailable());
        wsaSetLastError(0);
        return 0;
    }
    wsaSetLastError(WSAEINVAL);
    return SOCKET_ERROR;
}

pub fn wsaSetSockOpt(s: SOCKET, level: i32, optname: i32, optval: ?[*]const u8, optlen: i32) i32 {
    const val = optval orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return SOCKET_ERROR;
    };
    if (level == SOL_SOCKET) {
        if (optname == SO_LINGER and optlen >= @sizeOf(Linger)) {
            const lg: *const Linger = @ptrCast(@alignCast(val));
            g_sockets[slot].linger = lg.*;
            return 0;
        }
        if (optlen < 4) {
            wsaSetLastError(WSAEINVAL);
            return SOCKET_ERROR;
        }
        const iv = std.mem.readInt(i32, val[0..4], .little);
        switch (optname) {
            SO_REUSEADDR => g_sockets[slot].reuse_addr = iv,
            SO_KEEPALIVE => g_sockets[slot].keep_alive = iv,
            SO_BROADCAST => g_sockets[slot].broadcast = iv,
            SO_SNDBUF => g_sockets[slot].snd_buf = iv,
            SO_RCVBUF => g_sockets[slot].rcv_buf = iv,
            SO_SNDTIMEO => g_sockets[slot].snd_timeo = iv,
            SO_RCVTIMEO => g_sockets[slot].rcv_timeo = iv,
            else => {},
        }
        wsaSetLastError(0);
        return 0;
    } else if (level == IPPROTO_TCP and optname == TCP_NODELAY and optlen >= 4) {
        g_sockets[slot].tcp_nodelay = std.mem.readInt(i32, val[0..4], .little);
        wsaSetLastError(0);
        return 0;
    } else if (level == IPPROTO_IPV6 and optname == IPV6_V6ONLY and optlen >= 4) {
        g_sockets[slot].ipv6_v6only = std.mem.readInt(i32, val[0..4], .little);
        wsaSetLastError(0);
        return 0;
    }
    wsaSetLastError(0);
    return 0;
}

pub fn wsaGetSockOpt(s: SOCKET, level: i32, optname: i32, optval: ?[*]u8, optlen: ?*i32) i32 {
    const val = optval orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    const lptr = optlen orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return SOCKET_ERROR;
    };
    if (level == SOL_SOCKET and optname == SO_LINGER) {
        if (lptr.* < @sizeOf(Linger)) {
            wsaSetLastError(WSAEFAULT);
            return SOCKET_ERROR;
        }
        const dst: *Linger = @ptrCast(@alignCast(val));
        dst.* = g_sockets[slot].linger;
        lptr.* = @sizeOf(Linger);
        return 0;
    }
    if (lptr.* < 4) {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    }
    var out_v: i32 = 0;
    if (level == SOL_SOCKET) {
        out_v = switch (optname) {
            SO_REUSEADDR => g_sockets[slot].reuse_addr,
            SO_KEEPALIVE => g_sockets[slot].keep_alive,
            SO_BROADCAST => g_sockets[slot].broadcast,
            SO_SNDBUF => g_sockets[slot].snd_buf,
            SO_RCVBUF => g_sockets[slot].rcv_buf,
            SO_SNDTIMEO => g_sockets[slot].snd_timeo,
            SO_RCVTIMEO => g_sockets[slot].rcv_timeo,
            SO_ERROR => blk: {
                const e = g_sockets[slot].last_so_error;
                g_sockets[slot].last_so_error = 0;
                break :blk e;
            },
            SO_TYPE => g_sockets[slot].sock_type,
            else => 0,
        };
    } else if (level == IPPROTO_TCP and optname == TCP_NODELAY) {
        out_v = g_sockets[slot].tcp_nodelay;
    } else if (level == IPPROTO_IPV6 and optname == IPV6_V6ONLY) {
        out_v = g_sockets[slot].ipv6_v6only;
    }
    std.mem.writeInt(i32, val[0..4], out_v, .little);
    lptr.* = 4;
    wsaSetLastError(0);
    return 0;
}

pub fn wsaGetSockName(s: SOCKET, name: ?*SockAddr, namelen: ?*i32) i32 {
    const out = name orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    const lptr = namelen orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return SOCKET_ERROR;
    };
    if (g_sockets[slot].local_len == 0) {
        wsaSetLastError(WSAEINVAL);
        return SOCKET_ERROR;
    }
    const cn: usize = @min(@as(usize, @intCast(@max(lptr.*, 0))), @as(usize, @intCast(g_sockets[slot].local_len)));
    const dst: [*]u8 = @ptrCast(out);
    const src: [*]const u8 = @ptrCast(&g_sockets[slot].local_addr);
    @memcpy(dst[0..cn], src[0..cn]);
    lptr.* = g_sockets[slot].local_len;
    wsaSetLastError(0);
    return 0;
}

pub fn wsaGetPeerName(s: SOCKET, name: ?*SockAddr, namelen: ?*i32) i32 {
    const out = name orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    const lptr = namelen orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return SOCKET_ERROR;
    };
    if (g_sockets[slot].peer_len == 0) {
        wsaSetLastError(WSAENOTCONN);
        return SOCKET_ERROR;
    }
    const cn: usize = @min(@as(usize, @intCast(@max(lptr.*, 0))), @as(usize, @intCast(g_sockets[slot].peer_len)));
    const dst: [*]u8 = @ptrCast(out);
    const src: [*]const u8 = @ptrCast(&g_sockets[slot].peer_addr);
    @memcpy(dst[0..cn], src[0..cn]);
    lptr.* = g_sockets[slot].peer_len;
    wsaSetLastError(0);
    return 0;
}

pub fn wsaSelect(_: i32, readfds: ?*FdSet, writefds: ?*FdSet, exceptfds: ?*FdSet, _: ?*const TimeVal) i32 {
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    var ready: i32 = 0;

    if (readfds) |rfs| {
        var out_count: u32 = 0;
        const cnt = @min(rfs.fd_count, 64);
        for (0..cnt) |i| {
            const h = rfs.fd_array[i];
            if (socketSlotFromHandle(h)) |slot| {
                const is_ready = g_sockets[slot].rxAvailable() > 0 or g_sockets[slot].pending_accept_slot >= 0;
                if (is_ready) {
                    rfs.fd_array[out_count] = h;
                    out_count += 1;
                    ready += 1;
                }
            }
        }
        rfs.fd_count = out_count;
    }
    if (writefds) |wfs| {
        var out_count: u32 = 0;
        const cnt = @min(wfs.fd_count, 64);
        for (0..cnt) |i| {
            const h = wfs.fd_array[i];
            if (socketSlotFromHandle(h)) |slot| {
                const is_ready = g_sockets[slot].state == .connected or g_sockets[slot].sock_type == SOCK_DGRAM;
                if (is_ready) {
                    wfs.fd_array[out_count] = h;
                    out_count += 1;
                    ready += 1;
                }
            }
        }
        wfs.fd_count = out_count;
    }
    if (exceptfds) |efs| {
        efs.fd_count = 0;
    }
    wsaSetLastError(0);
    return ready;
}

pub fn wsaPoll(fds: ?[*]WsaPollFd, nfds: u32, _: i32) i32 {
    const arr = fds orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    var count: i32 = 0;
    for (0..nfds) |i| {
        arr[i].revents = 0;
        if (socketSlotFromHandle(arr[i].fd)) |slot| {
            if ((arr[i].events & POLLRDNORM) != 0 and (g_sockets[slot].rxAvailable() > 0 or g_sockets[slot].pending_accept_slot >= 0)) {
                arr[i].revents |= POLLRDNORM;
            }
            if ((arr[i].events & POLLWRNORM) != 0 and (g_sockets[slot].state == .connected or g_sockets[slot].sock_type == SOCK_DGRAM)) {
                arr[i].revents |= POLLWRNORM;
            }
        } else {
            arr[i].revents = POLLNVAL;
        }
        if (arr[i].revents != 0) count += 1;
    }
    wsaSetLastError(0);
    return count;
}

pub fn wsaFdIsSet(fd: SOCKET, set: ?*const FdSet) i32 {
    const fs = set orelse return 0;
    const cnt = @min(fs.fd_count, 64);
    for (0..cnt) |i| {
        if (fs.fd_array[i] == fd) return 1;
    }
    return 0;
}

// WSA Events
pub fn wsaCreateEvent() usize {
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    for (0..MAX_WSA_EVENTS) |i| {
        if (!g_wsa_events[i].in_use) {
            g_wsa_events[i] = .{ .in_use = true, .signaled = false };
            wsaSetLastError(0);
            return WSA_EVENT_BASE + i;
        }
    }
    wsaSetLastError(WSAENOBUFS);
    return 0;
}

pub fn wsaCloseEvent(h: usize) i32 {
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    if (h < WSA_EVENT_BASE) {
        wsaSetLastError(WSA_INVALID_HANDLE);
        return 0;
    }
    const idx = h - WSA_EVENT_BASE;
    if (idx >= MAX_WSA_EVENTS or !g_wsa_events[idx].in_use) {
        wsaSetLastError(WSA_INVALID_HANDLE);
        return 0;
    }
    g_wsa_events[idx] = .{};
    return 1;
}

pub fn wsaSetEvent(h: usize) i32 {
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    if (h < WSA_EVENT_BASE or h - WSA_EVENT_BASE >= MAX_WSA_EVENTS or !g_wsa_events[h - WSA_EVENT_BASE].in_use) {
        wsaSetLastError(WSA_INVALID_HANDLE);
        return 0;
    }
    g_wsa_events[h - WSA_EVENT_BASE].signaled = true;
    return 1;
}

pub fn wsaResetEvent(h: usize) i32 {
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    if (h < WSA_EVENT_BASE or h - WSA_EVENT_BASE >= MAX_WSA_EVENTS or !g_wsa_events[h - WSA_EVENT_BASE].in_use) {
        wsaSetLastError(WSA_INVALID_HANDLE);
        return 0;
    }
    g_wsa_events[h - WSA_EVENT_BASE].signaled = false;
    return 1;
}

pub fn wsaEventSelect(s: SOCKET, ev: usize, mask: i32) i32 {
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return SOCKET_ERROR;
    };
    g_sockets[slot].event_handle = ev;
    g_sockets[slot].event_mask = @bitCast(mask);
    if (mask != 0) g_sockets[slot].non_blocking = true;
    wsaSetLastError(0);
    return 0;
}

pub fn wsaEnumNetworkEvents(s: SOCKET, ev: usize, out: ?*WsaNetworkEvents) i32 {
    const ne = out orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    const slot = socketSlotFromHandle(s) orelse {
        wsaSetLastError(WSAENOTSOCK);
        return SOCKET_ERROR;
    };
    ne.* = std.mem.zeroes(WsaNetworkEvents);
    ne.lNetworkEvents = @bitCast(g_sockets[slot].triggered_events);
    g_sockets[slot].triggered_events = 0;
    if (ev >= WSA_EVENT_BASE and ev - WSA_EVENT_BASE < MAX_WSA_EVENTS) {
        g_wsa_events[ev - WSA_EVENT_BASE].signaled = false;
    }
    wsaSetLastError(0);
    return 0;
}

pub fn wsaWaitForMultipleEvents(count: u32, events: ?[*]const usize, wait_all: i32, _: u32, _: i32) u32 {
    const evs = events orelse {
        wsaSetLastError(WSA_INVALID_PARAMETER);
        return WSA_WAIT_FAILED;
    };
    if (count == 0 or count > 64) {
        wsaSetLastError(WSA_INVALID_PARAMETER);
        return WSA_WAIT_FAILED;
    }
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    if (wait_all != 0) {
        for (0..count) |i| {
            const h = evs[i];
            if (h < WSA_EVENT_BASE or h - WSA_EVENT_BASE >= MAX_WSA_EVENTS or !g_wsa_events[h - WSA_EVENT_BASE].signaled) {
                return WSA_WAIT_TIMEOUT;
            }
        }
        return WSA_WAIT_EVENT_0;
    }
    for (0..count) |i| {
        const h = evs[i];
        if (h >= WSA_EVENT_BASE and h - WSA_EVENT_BASE < MAX_WSA_EVENTS and g_wsa_events[h - WSA_EVENT_BASE].signaled) {
            return WSA_WAIT_EVENT_0 + @as(u32, @intCast(i));
        }
    }
    return WSA_WAIT_TIMEOUT;
}

pub fn wsaGetOverlappedResult(s: SOCKET, ov: ?*const WsaOverlapped, cb: ?*u32, _: i32, flags: ?*u32) i32 {
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    if (socketSlotFromHandle(s) == null) {
        wsaSetLastError(WSAENOTSOCK);
        return 0;
    }
    const o = ov orelse {
        wsaSetLastError(WSA_INVALID_PARAMETER);
        return 0;
    };
    if (cb) |c| c.* = @truncate(o.InternalHigh);
    if (flags) |f| f.* = 0;
    wsaSetLastError(0);
    return 1;
}

// Winsock Extension Functions (MSWSock & WSAIoctl)
pub fn extAcceptEx(
    listen_sock: SOCKET,
    accept_sock: SOCKET,
    out_buf: ?[*]u8,
    recv_len: u32,
    local_addr_len: u32,
    remote_addr_len: u32,
    bytes_received: ?*u32,
    ov: ?*WsaOverlapped,
) callconv(win_cc) i32 {
    _ = accept_sock;
    var remote: SockAddrStorage = .{};
    var rlen: i32 = @sizeOf(SockAddrStorage);
    const acc = wsaAccept(listen_sock, @ptrCast(&remote), &rlen);
    if (acc == INVALID_SOCKET) return 0;
    if (out_buf) |b| {
        const off_local: usize = recv_len;
        const off_remote: usize = recv_len + local_addr_len;
        var local: SockAddrStorage = .{};
        var llen: i32 = @sizeOf(SockAddrStorage);
        _ = wsaGetSockName(listen_sock, @ptrCast(&local), &llen);
        const lc = @min(@as(usize, local_addr_len), @as(usize, @intCast(@max(llen, 0))));
        const rc = @min(@as(usize, remote_addr_len), @as(usize, @intCast(@max(rlen, 0))));
        const lb: [*]const u8 = @ptrCast(&local);
        const rb: [*]const u8 = @ptrCast(&remote);
        @memcpy(b[off_local .. off_local + lc], lb[0..lc]);
        @memcpy(b[off_remote .. off_remote + rc], rb[0..rc]);
    }
    _ = wsaCloseSocket(acc);
    if (bytes_received) |br| br.* = 0;
    if (ov) |o| {
        o.Internal = 0;
        o.InternalHigh = 0;
    }
    return 1;
}

pub fn extConnectEx(
    s: SOCKET,
    name: ?*const SockAddr,
    namelen: i32,
    send_buf: ?[*]const u8,
    send_len: u32,
    bytes_sent: ?*u32,
    ov: ?*WsaOverlapped,
) callconv(win_cc) i32 {
    if (wsaConnect(s, name, namelen) != 0) return 0;
    var sent: u32 = 0;
    if (send_buf != null and send_len > 0) {
        const r = wsaSend(s, send_buf, @intCast(send_len), 0);
        if (r > 0) sent = @intCast(r);
    }
    if (bytes_sent) |bs| bs.* = sent;
    if (ov) |o| {
        o.Internal = 0;
        o.InternalHigh = sent;
    }
    return 1;
}

pub fn extDisconnectEx(s: SOCKET, ov: ?*WsaOverlapped, _: u32, _: u32) callconv(win_cc) i32 {
    if (wsaShutdown(s, 2) != 0) return 0;
    if (ov) |o| {
        o.Internal = 0;
        o.InternalHigh = 0;
    }
    return 1;
}

pub fn extGetAcceptExSockaddrs(
    out_buf: ?[*]u8,
    recv_len: u32,
    local_len: u32,
    remote_len: u32,
    local_sa: ?*?*SockAddr,
    local_sa_len: ?*i32,
    remote_sa: ?*?*SockAddr,
    remote_sa_len: ?*i32,
) callconv(win_cc) void {
    const b = out_buf orelse return;
    if (local_sa) |p| p.* = @ptrCast(@alignCast(b + recv_len));
    if (local_sa_len) |p| p.* = @intCast(local_len);
    if (remote_sa) |p| p.* = @ptrCast(@alignCast(b + recv_len + local_len));
    if (remote_sa_len) |p| p.* = @intCast(remote_len);
}

pub fn extTransmitFile(
    s: SOCKET,
    _: usize,
    _: u32,
    _: u32,
    ov: ?*WsaOverlapped,
    _: ?*anyopaque,
    _: u32,
) callconv(win_cc) i32 {
    g_wsa_lock.lock();
    const valid = socketSlotFromHandle(s) != null;
    g_wsa_lock.unlock();
    if (!valid) {
        wsaSetLastError(WSAENOTSOCK);
        return 0;
    }
    if (ov) |o| {
        o.Internal = 0;
        o.InternalHigh = 0;
    }
    return 1;
}

pub fn extWsaRecvMsg(
    s: SOCKET,
    msg: ?*WsaMsg,
    bytes_recvd: ?*u32,
    ov: ?*WsaOverlapped,
    _: ?*const anyopaque,
) callconv(win_cc) i32 {
    const m = msg orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    var total: u32 = 0;
    if (m.lpBuffers) |bufs| {
        for (0..m.dwBufferCount) |i| {
            var from_len = m.namelen;
            const r = wsaRecvFrom(s, bufs[i].buf, @intCast(bufs[i].len), @bitCast(m.dwFlags), m.name, if (m.name != null) &from_len else null);
            if (r < 0) {
                if (total > 0) break;
                return SOCKET_ERROR;
            }
            if (m.name != null) m.namelen = from_len;
            total += @intCast(r);
            if (r < @as(i32, @intCast(bufs[i].len))) break;
        }
    }
    if (bytes_recvd) |br| br.* = total;
    if (ov) |o| {
        o.Internal = 0;
        o.InternalHigh = total;
    }
    return 0;
}

pub fn extWsaSendMsg(
    s: SOCKET,
    msg: ?*const WsaMsg,
    flags: u32,
    bytes_sent: ?*u32,
    ov: ?*WsaOverlapped,
    _: ?*const anyopaque,
) callconv(win_cc) i32 {
    const m = msg orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    var total: u32 = 0;
    if (m.lpBuffers) |bufs| {
        for (0..m.dwBufferCount) |i| {
            const r = wsaSendTo(s, bufs[i].buf, @intCast(bufs[i].len), @bitCast(flags), m.name, m.namelen);
            if (r < 0) return SOCKET_ERROR;
            total += @intCast(r);
        }
    }
    if (bytes_sent) |bs| bs.* = total;
    if (ov) |o| {
        o.Internal = 0;
        o.InternalHigh = total;
    }
    return 0;
}

pub fn wsaIoctl(
    s: SOCKET,
    code: u32,
    in_buf: ?*const anyopaque,
    in_len: u32,
    out_buf: ?*anyopaque,
    out_len: u32,
    bytes_ret: ?*u32,
) i32 {
    if (code == SIO_GET_EXTENSION_FUNCTION_POINTER) {
        if (in_buf == null or in_len < @sizeOf(Guid) or out_buf == null or out_len < @sizeOf(usize)) {
            wsaSetLastError(WSAEFAULT);
            return SOCKET_ERROR;
        }
        const g: *const Guid = @ptrCast(@alignCast(in_buf.?));
        const fn_ptr: ?*const anyopaque = if (g.eql(WSAID_ACCEPTEX))
            @ptrCast(&extAcceptEx)
        else if (g.eql(WSAID_CONNECTEX))
            @ptrCast(&extConnectEx)
        else if (g.eql(WSAID_DISCONNECTEX))
            @ptrCast(&extDisconnectEx)
        else if (g.eql(WSAID_GETACCEPTEXSOCKADDRS))
            @ptrCast(&extGetAcceptExSockaddrs)
        else if (g.eql(WSAID_TRANSMITFILE))
            @ptrCast(&extTransmitFile)
        else if (g.eql(WSAID_WSARECVMSG))
            @ptrCast(&extWsaRecvMsg)
        else if (g.eql(WSAID_WSASENDMSG))
            @ptrCast(&extWsaSendMsg)
        else
            null;
        if (fn_ptr) |fp| {
            const dst: *usize = @ptrCast(@alignCast(out_buf.?));
            dst.* = @intFromPtr(fp);
            if (bytes_ret) |br| br.* = @sizeOf(usize);
            wsaSetLastError(0);
            return 0;
        }
        wsaSetLastError(WSAEOPNOTSUPP);
        return SOCKET_ERROR;
    }
    if (code == FIONBIO or code == FIONREAD) {
        if (code == FIONBIO and in_buf != null and in_len >= 4) {
            var v: u32 = @as(*const u32, @ptrCast(@alignCast(in_buf.?))).*;
            return wsaIoctlSocket(s, FIONBIO, &v);
        }
        if (code == FIONREAD and out_buf != null and out_len >= 4) {
            const p: *u32 = @ptrCast(@alignCast(out_buf.?));
            const r = wsaIoctlSocket(s, FIONREAD, p);
            if (r == 0 and bytes_ret != null) bytes_ret.?.* = 4;
            return r;
        }
    }
    if (bytes_ret) |br| br.* = 0;
    wsaSetLastError(0);
    return 0;
}

// Name Resolution
pub fn wsaGetHostNameA(name: ?[*]u8, namelen: i32) i32 {
    const buf = name orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    const host = "vodka-host";
    if (namelen <= @as(i32, @intCast(host.len))) {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    }
    _ = copyAsciiToBuf(host, buf[0..@intCast(namelen)]);
    return 0;
}

pub fn wsaGetHostNameW(name: ?[*]u16, namelen: i32) i32 {
    const buf = name orelse {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    };
    const host = "vodka-host";
    if (namelen <= @as(i32, @intCast(host.len))) {
        wsaSetLastError(WSAEFAULT);
        return SOCKET_ERROR;
    }
    _ = asciiToUtf16Buf(host, buf[0..@intCast(namelen)]);
    return 0;
}

fn resolveHostIpv4(name: []const u8) ?[4]u8 {
    if (name.len == 0 or eqlAsciiIgnoreCase(name, "localhost") or eqlAsciiIgnoreCase(name, "localhost.")) {
        return .{ 127, 0, 0, 1 };
    }
    if (eqlAsciiIgnoreCase(name, "vodka-host") or eqlAsciiIgnoreCase(name, "vodka-host.local")) {
        return .{ 10, 0, 2, 15 };
    }
    return parseIpv4(name);
}

fn resolveServicePort(svc: []const u8) ?u16 {
    if (svc.len == 0) return 0;
    if (parseUint(svc)) |p| {
        if (p <= 65535) return @intCast(p);
        return null;
    }
    if (eqlAsciiIgnoreCase(svc, "http") or eqlAsciiIgnoreCase(svc, "www")) return 80;
    if (eqlAsciiIgnoreCase(svc, "https")) return 443;
    if (eqlAsciiIgnoreCase(svc, "ftp")) return 21;
    if (eqlAsciiIgnoreCase(svc, "ssh")) return 22;
    if (eqlAsciiIgnoreCase(svc, "telnet")) return 23;
    if (eqlAsciiIgnoreCase(svc, "smtp")) return 25;
    if (eqlAsciiIgnoreCase(svc, "domain") or eqlAsciiIgnoreCase(svc, "dns")) return 53;
    if (eqlAsciiIgnoreCase(svc, "pop3")) return 110;
    if (eqlAsciiIgnoreCase(svc, "ntp")) return 123;
    if (eqlAsciiIgnoreCase(svc, "imap")) return 143;
    if (eqlAsciiIgnoreCase(svc, "ldap")) return 389;
    if (eqlAsciiIgnoreCase(svc, "ldaps")) return 636;
    if (eqlAsciiIgnoreCase(svc, "smb") or eqlAsciiIgnoreCase(svc, "microsoft-ds")) return 445;
    return null;
}

pub fn wsaGetHostByName(name: ?[*:0]const u8) ?*HostEnt {
    const s = if (name) |p| p[0..lenA(p)] else "vodka-host";
    const ip = resolveHostIpv4(s) orelse {
        wsaSetLastError(WSAHOST_NOT_FOUND);
        return null;
    };
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    _ = copyAsciiToBuf(if (s.len > 0) s else "vodka-host", &g_host_name_buf);
    g_host_addr_bytes = ip;
    g_host_addr_ptrs[0] = &g_host_addr_bytes;
    g_host_addr_ptrs[1] = null;
    g_hostent.h_name = @ptrCast(&g_host_name_buf);
    g_hostent.h_addrtype = AF_INET;
    g_hostent.h_length = 4;
    g_hostent.h_addr_list = &g_host_addr_ptrs;
    wsaSetLastError(0);
    return &g_hostent;
}

pub fn wsaGetHostByAddr(addr: ?[*]const u8, len: i32, af: i32) ?*HostEnt {
    const p = addr orelse {
        wsaSetLastError(WSAEFAULT);
        return null;
    };
    if (af != AF_INET or len != 4) {
        wsaSetLastError(WSAHOST_NOT_FOUND);
        return null;
    }
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    g_host_addr_bytes = .{ p[0], p[1], p[2], p[3] };
    const hname = if (p[0] == 127 and p[3] == 1) "localhost" else "vodka-host";
    _ = copyAsciiToBuf(hname, &g_host_name_buf);
    wsaSetLastError(0);
    return &g_hostent;
}

pub fn wsaGetServByName(name: ?[*:0]const u8, proto: ?[*:0]const u8) ?*ServEnt {
    const n = name orelse {
        wsaSetLastError(WSANO_DATA);
        return null;
    };
    const ns = n[0..lenA(n)];
    const port = resolveServicePort(ns) orelse {
        wsaSetLastError(WSANO_DATA);
        return null;
    };
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    _ = copyAsciiToBuf(ns, &g_serv_name_buf);
    _ = copyAsciiToBuf(if (proto) |pp| pp[0..lenA(pp)] else "tcp", &g_serv_proto_buf);
    g_servent.s_port = @bitCast(htonsVal(port));
    wsaSetLastError(0);
    return &g_servent;
}

pub fn wsaGetServByPort(port_net: i32, proto: ?[*:0]const u8) ?*ServEnt {
    const port = ntohsVal(@truncate(@as(u32, @bitCast(port_net))));
    const sname: []const u8 = switch (port) {
        80 => "http",
        443 => "https",
        53 => "domain",
        21 => "ftp",
        22 => "ssh",
        25 => "smtp",
        389 => "ldap",
        636 => "ldaps",
        else => {
            wsaSetLastError(WSANO_DATA);
            return null;
        },
    };
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    _ = copyAsciiToBuf(sname, &g_serv_name_buf);
    _ = copyAsciiToBuf(if (proto) |pp| pp[0..lenA(pp)] else "tcp", &g_serv_proto_buf);
    g_servent.s_port = @bitCast(htonsVal(port));
    return &g_servent;
}

pub fn wsaGetProtoByName(name: ?[*:0]const u8) ?*ProtoEnt {
    const n = name orelse return null;
    const ns = n[0..lenA(n)];
    const num: i16 = if (eqlAsciiIgnoreCase(ns, "tcp"))
        6
    else if (eqlAsciiIgnoreCase(ns, "udp"))
        17
    else if (eqlAsciiIgnoreCase(ns, "icmp"))
        1
    else if (eqlAsciiIgnoreCase(ns, "ip"))
        0
    else if (eqlAsciiIgnoreCase(ns, "ipv6"))
        41
    else {
        wsaSetLastError(WSANO_DATA);
        return null;
    };
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    _ = copyAsciiToBuf(ns, &g_proto_name_buf);
    g_protoent.p_proto = num;
    return &g_protoent;
}

pub fn wsaGetProtoByNumber(num: i32) ?*ProtoEnt {
    const name: []const u8 = switch (num) {
        0 => "ip",
        1 => "icmp",
        6 => "tcp",
        17 => "udp",
        41 => "ipv6",
        else => {
            wsaSetLastError(WSANO_DATA);
            return null;
        },
    };
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    _ = copyAsciiToBuf(name, &g_proto_name_buf);
    g_protoent.p_proto = @intCast(num);
    return &g_protoent;
}

pub fn wsaGetAddrInfoA(
    node: ?[*:0]const u8,
    service: ?[*:0]const u8,
    hints: ?*const AddrInfoA,
    res: ?*?*AddrInfoA,
) i32 {
    const out = res orelse return WSAEFAULT;
    out.* = null;
    const node_s = if (node) |p| p[0..lenA(p)] else "";
    const svc_s = if (service) |p| p[0..lenA(p)] else "";
    const port = resolveServicePort(svc_s) orelse return 10109; // WSATYPE_NOT_FOUND
    const want_family = if (hints) |h| h.ai_family else AF_UNSPEC;
    const socktype = if (hints) |h| (if (h.ai_socktype != 0) h.ai_socktype else SOCK_STREAM) else SOCK_STREAM;
    const proto = if (hints) |h| (if (h.ai_protocol != 0) h.ai_protocol else if (socktype == SOCK_DGRAM) IPPROTO_UDP else IPPROTO_TCP) else IPPROTO_TCP;
    const passive = if (hints) |h| (h.ai_flags & 1) != 0 else false;

    var family: i32 = AF_INET;
    var ip4: [4]u8 = .{ 127, 0, 0, 1 };
    var ip6: [16]u8 = .{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1 };

    if (node_s.len == 0) {
        if (want_family == AF_INET6) {
            family = AF_INET6;
            if (passive) ip6 = @splat(0);
        } else {
            family = AF_INET;
            if (passive) ip4 = .{ 0, 0, 0, 0 };
        }
    } else if (parseIpv6(node_s)) |v6| {
        if (want_family == AF_INET) return WSAHOST_NOT_FOUND;
        family = AF_INET6;
        ip6 = v6;
    } else if (resolveHostIpv4(node_s)) |v4| {
        if (want_family == AF_INET6) {
            family = AF_INET6;
            if (!(v4[0] == 127 and v4[3] == 1)) {
                ip6 = .{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF, v4[0], v4[1], v4[2], v4[3] };
            }
        } else {
            family = AF_INET;
            ip4 = v4;
        }
    } else {
        return WSAHOST_NOT_FOUND;
    }

    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    for (0..MAX_ADDRINFO_NODES) |i| {
        if (!g_ai_pool_a[i].in_use) {
            g_ai_pool_a[i] = .{ .in_use = true };
            var n = &g_ai_pool_a[i];
            if (family == AF_INET) {
                const sin: *SockAddrIn = @ptrCast(&n.addr);
                sin.* = std.mem.zeroes(SockAddrIn);
                sin.sin_family = AF_INET;
                sin.sin_port = htonsVal(port);
                sin.sin_addr = ip4;
                n.info.ai_addrlen = @sizeOf(SockAddrIn);
            } else {
                const sin6: *SockAddrIn6 = @ptrCast(&n.addr);
                sin6.* = std.mem.zeroes(SockAddrIn6);
                sin6.sin6_family = AF_INET6;
                sin6.sin6_port = htonsVal(port);
                sin6.sin6_addr = ip6;
                n.info.ai_addrlen = @sizeOf(SockAddrIn6);
            }
            _ = copyAsciiToBuf(if (node_s.len > 0) node_s else "localhost", &n.canon);
            n.info.ai_family = family;
            n.info.ai_socktype = socktype;
            n.info.ai_protocol = proto;
            n.info.ai_addr = @ptrCast(&n.addr);
            n.info.ai_canonname = @ptrCast(&n.canon);
            n.info.ai_next = null;
            out.* = &n.info;
            return 0;
        }
    }
    return WSAENOBUFS;
}

pub fn wsaFreeAddrInfoA(ai: ?*AddrInfoA) void {
    const p = ai orelse return;
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    var cur: ?*AddrInfoA = p;
    while (cur) |node| {
        const next = node.ai_next;
        for (0..MAX_ADDRINFO_NODES) |i| {
            if (&g_ai_pool_a[i].info == node) {
                g_ai_pool_a[i].in_use = false;
                break;
            }
        }
        cur = next;
    }
}

pub fn wsaGetAddrInfoW(
    node: ?[*:0]const u16,
    service: ?[*:0]const u16,
    hints: ?*const AddrInfoW,
    res: ?*?*AddrInfoW,
) i32 {
    const out = res orelse return WSAEFAULT;
    out.* = null;
    var nbuf: [128]u8 = @splat(0);
    var sbuf: [64]u8 = @splat(0);
    const nptr: ?[*:0]const u8 = if (node) |np| blk: {
        _ = utf16ToAsciiBuf(np[0..lenW(np)], &nbuf);
        break :blk @ptrCast(&nbuf);
    } else null;
    const sptr: ?[*:0]const u8 = if (service) |sp| blk: {
        _ = utf16ToAsciiBuf(sp[0..lenW(sp)], &sbuf);
        break :blk @ptrCast(&sbuf);
    } else null;
    var ha: AddrInfoA = std.mem.zeroes(AddrInfoA);
    if (hints) |h| {
        ha.ai_flags = h.ai_flags;
        ha.ai_family = h.ai_family;
        ha.ai_socktype = h.ai_socktype;
        ha.ai_protocol = h.ai_protocol;
    }
    var ra: ?*AddrInfoA = null;
    const rc = wsaGetAddrInfoA(nptr, sptr, if (hints != null) &ha else null, &ra);
    if (rc != 0 or ra == null) return rc;
    defer wsaFreeAddrInfoA(ra);

    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    for (0..MAX_ADDRINFO_NODES) |i| {
        if (!g_ai_pool_w[i].in_use) {
            g_ai_pool_w[i] = .{ .in_use = true };
            var n = &g_ai_pool_w[i];
            const src = ra.?;
            const sa_dst: [*]u8 = @ptrCast(&n.addr);
            const sa_src: [*]const u8 = @ptrCast(src.ai_addr.?);
            @memcpy(sa_dst[0..src.ai_addrlen], sa_src[0..src.ai_addrlen]);
            if (src.ai_canonname) |cn| {
                _ = asciiToUtf16Buf(cn[0..lenA(cn)], &n.canon);
            }
            n.info.ai_family = src.ai_family;
            n.info.ai_socktype = src.ai_socktype;
            n.info.ai_protocol = src.ai_protocol;
            n.info.ai_addrlen = src.ai_addrlen;
            n.info.ai_addr = @ptrCast(&n.addr);
            n.info.ai_canonname = @ptrCast(&n.canon);
            n.info.ai_next = null;
            out.* = &n.info;
            return 0;
        }
    }
    return WSAENOBUFS;
}

pub fn wsaFreeAddrInfoW(ai: ?*AddrInfoW) void {
    const p = ai orelse return;
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    var cur: ?*AddrInfoW = p;
    while (cur) |node| {
        const next = node.ai_next;
        for (0..MAX_ADDRINFO_NODES) |i| {
            if (&g_ai_pool_w[i].info == node) {
                g_ai_pool_w[i].in_use = false;
                break;
            }
        }
        cur = next;
    }
}

pub fn wsaGetNameInfoA(
    sa: ?*const SockAddr,
    salen: i32,
    host: ?[*]u8,
    hostlen: u32,
    serv: ?[*]u8,
    servlen: u32,
    _: i32,
) i32 {
    const addr = sa orelse return WSAEFAULT;
    var port: u16 = 0;
    if (addr.sa_family == AF_INET and salen >= @sizeOf(SockAddrIn)) {
        const sin: *const SockAddrIn = @ptrCast(@alignCast(addr));
        port = ntohsVal(sin.sin_port);
        if (host != null and hostlen > 0) {
            _ = formatIpv4(sin.sin_addr, host.?[0..hostlen]) orelse return WSAEFAULT;
        }
    } else if (addr.sa_family == AF_INET6 and salen >= @sizeOf(SockAddrIn6)) {
        const sin6: *const SockAddrIn6 = @ptrCast(@alignCast(addr));
        port = ntohsVal(sin6.sin6_port);
        if (host != null and hostlen > 0) {
            _ = formatIpv6(sin6.sin6_addr, host.?[0..hostlen]) orelse return WSAEFAULT;
        }
    } else {
        return WSAEAFNOSUPPORT;
    }
    if (serv != null and servlen > 0) {
        var pbuf: [8]u8 = undefined;
        const ps = fmtU32(port, &pbuf);
        if (ps.len + 1 > servlen) return WSAEFAULT;
        _ = copyAsciiToBuf(ps, serv.?[0..servlen]);
    }
    return 0;
}

pub fn wsaGetNameInfoW(
    sa: ?*const SockAddr,
    salen: i32,
    host: ?[*]u16,
    hostlen: u32,
    serv: ?[*]u16,
    servlen: u32,
    flags: i32,
) i32 {
    var hbuf: [64]u8 = @splat(0);
    var sbuf: [32]u8 = @splat(0);
    const rc = wsaGetNameInfoA(
        sa,
        salen,
        if (host != null) &hbuf else null,
        if (host != null) hbuf.len else 0,
        if (serv != null) &sbuf else null,
        if (serv != null) sbuf.len else 0,
        flags,
    );
    if (rc != 0) return rc;
    if (host) |h| {
        const hl = lenA(@ptrCast(&hbuf));
        if (hl + 1 > hostlen) return WSAEFAULT;
        _ = asciiToUtf16Buf(hbuf[0..hl], h[0..hostlen]);
    }
    if (serv) |s| {
        const sl = lenA(@ptrCast(&sbuf));
        if (sl + 1 > servlen) return WSAEFAULT;
        _ = asciiToUtf16Buf(sbuf[0..sl], s[0..servlen]);
    }
    return 0;
}

// ============================================================================
// 3. IP Helper, NSI, DNS, DHCP, WFP, WLAN & WPCAP Engine
// ============================================================================

pub const IF_TYPE_ETHERNET_CSMACD: u32 = 6;
pub const IF_TYPE_SOFTWARE_LOOPBACK: u32 = 24;
pub const IF_OPER_STATUS_UP: u32 = 1;

pub const Luid = extern struct {
    value: u64,
};

pub const IpAddressString = extern struct {
    string: [16]u8,
};

pub const IpAddrString = extern struct {
    next: ?*IpAddrString,
    ip_address: IpAddressString,
    ip_mask: IpAddressString,
    context: u32,
};

pub const IpAdapterInfo = extern struct {
    next: ?*IpAdapterInfo,
    combo_index: u32,
    adapter_name: [260]u8,
    description: [132]u8,
    address_length: u32,
    address: [8]u8,
    index: u32,
    adapter_type: u32,
    dhcp_enabled: u32,
    current_ip_address: ?*IpAddrString,
    ip_address_list: IpAddrString,
    gateway_list: IpAddrString,
    dhcp_server: IpAddrString,
    have_wins: i32,
    primary_wins_server: IpAddrString,
    secondary_wins_server: IpAddrString,
    lease_obtained: usize,
    lease_expires: usize,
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

pub const MibIfTable = extern struct {
    dwNumEntries: u32,
    table: [2]MibIfRow,
};

pub const MibIfRow2 = extern struct {
    InterfaceLuid: Luid,
    InterfaceIndex: u32,
    InterfaceGuid: Guid,
    Alias: [257]u16,
    Description: [257]u16,
    PhysicalAddressLength: u32,
    PhysicalAddress: [32]u8,
    PermanentPhysicalAddress: [32]u8,
    Mtu: u32,
    Type: u32,
    TunnelType: u32,
    MediaType: u32,
    PhysicalMediumType: u32,
    AccessType: u32,
    DirectionType: u32,
    InterfaceAndOperStatusFlags: u8,
    OperStatus: u32,
    AdminStatus: u32,
    MediaConnectState: u32,
    NetworkGuid: Guid,
    ConnectionType: u32,
    TransmitLinkSpeed: u64,
    ReceiveLinkSpeed: u64,
    InOctets: u64,
    InUcastPkts: u64,
    InNUcastPkts: u64,
    InDiscards: u64,
    InErrors: u64,
    InUnknownProtos: u64,
    InUcastOctets: u64,
    InMulticastOctets: u64,
    InBroadcastOctets: u64,
    OutOctets: u64,
    OutUcastPkts: u64,
    OutNUcastPkts: u64,
    OutDiscards: u64,
    OutErrors: u64,
    OutUcastOctets: u64,
    OutMulticastOctets: u64,
    OutBroadcastOctets: u64,
    OutQLen: u64,
};

pub const MibIfTable2 = extern struct {
    NumEntries: u32,
    Table: [2]MibIfRow2,
};

pub const MibIpAddrRow = extern struct {
    dwAddr: u32,
    dwIndex: u32,
    dwMask: u32,
    dwBCastAddr: u32,
    dwReasmSize: u32,
    unused1: u16,
    wType: u16,
};

pub const MibIpAddrTable = extern struct {
    dwNumEntries: u32,
    table: [2]MibIpAddrRow,
};

pub const MibIpForwardRow = extern struct {
    dwForwardDest: u32,
    dwForwardMask: u32,
    dwForwardPolicy: u32,
    dwForwardNextHop: u32,
    dwForwardIfIndex: u32,
    dwForwardType: u32,
    dwForwardProto: u32,
    dwForwardAge: u32,
    dwForwardNextHopAS: u32,
    dwForwardMetric1: u32,
    dwForwardMetric2: u32,
    dwForwardMetric3: u32,
    dwForwardMetric4: u32,
    dwForwardMetric5: u32,
};

pub const MibIpForwardTable = extern struct {
    dwNumEntries: u32,
    table: [2]MibIpForwardRow,
};

pub const MibTcpRow = extern struct {
    dwState: u32,
    dwLocalAddr: u32,
    dwLocalPort: u32,
    dwRemoteAddr: u32,
    dwRemotePort: u32,
};

pub const MibTcpRow2 = extern struct {
    dwState: u32,
    dwLocalAddr: u32,
    dwLocalPort: u32,
    dwRemoteAddr: u32,
    dwRemotePort: u32,
    dwOwningPid: u32,
    dwOffloadState: u32,
};

pub const MibUdpRow = extern struct {
    dwLocalAddr: u32,
    dwLocalPort: u32,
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

pub const SocketAddress = extern struct {
    lpSockaddr: ?*SockAddr,
    iSockaddrLength: i32,
};

pub const IpAdapterUnicastAddress = extern struct {
    Length: u32,
    Flags: u32,
    Next: ?*IpAdapterUnicastAddress,
    Address: SocketAddress,
    PrefixOrigin: u32,
    SuffixOrigin: u32,
    DadState: u32,
    ValidLifetime: u32,
    PreferredLifetime: u32,
    LeaseLifetime: u32,
    OnLinkPrefixLength: u8,
};

pub const IpAdapterAddresses = extern struct {
    Length: u32,
    IfIndex: u32,
    Next: ?*IpAdapterAddresses,
    AdapterName: ?[*:0]u8,
    FirstUnicastAddress: ?*IpAdapterUnicastAddress,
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
    FirstWinsServerAddress: ?*anyopaque,
    FirstGatewayAddress: ?*anyopaque,
    Ipv4Metric: u32,
    Ipv6Metric: u32,
    Luid: Luid,
};

pub const IcmpEchoReply = extern struct {
    Address: u32,
    Status: u32,
    RoundTripTime: u32,
    DataSize: u16,
    Reserved: u16,
    Data: ?*anyopaque,
    Options: extern struct {
        Ttl: u8,
        Tos: u8,
        Flags: u8,
        OptionsSize: u8,
        OptionsData: ?[*]u8,
    },
};

const LOOPBACK_LUID: u64 = (@as(u64, IF_TYPE_SOFTWARE_LOOPBACK) << 48) | 1;
const ETH_LUID: u64 = (@as(u64, IF_TYPE_ETHERNET_CSMACD) << 48) | 2;
const LOOPBACK_GUID = Guid{ .data1 = 0x564F444B, .data2 = 0x0001, .data3 = 0x4000, .data4 = .{ 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01 } };
const ETH_GUID = Guid{ .data1 = 0x564F444B, .data2 = 0x0002, .data3 = 0x4000, .data4 = .{ 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02 } };

var g_mib_if_table2: MibIfTable2 = std.mem.zeroes(MibIfTable2);
var g_static_eth_name_a = "ethernet_0".*;
var g_static_lo_name_a = "loopback_0".*;
var g_static_eth_desc_w: [32]u16 = blk: {
    var b: [32]u16 = @splat(0);
    const s = "Vodka Virtual Ethernet";
    for (s, 0..) |c, i| b[i] = c;
    break :blk b;
};
var g_static_eth_friendly_w: [16]u16 = blk: {
    var b: [16]u16 = @splat(0);
    const s = "Ethernet";
    for (s, 0..) |c, i| b[i] = c;
    break :blk b;
};
var g_static_lo_desc_w: [32]u16 = blk: {
    var b: [32]u16 = @splat(0);
    const s = "Software Loopback Interface 1";
    for (s, 0..) |c, i| b[i] = c;
    break :blk b;
};
var g_static_lo_friendly_w: [32]u16 = blk: {
    var b: [32]u16 = @splat(0);
    const s = "Loopback Pseudo-Interface 1";
    for (s, 0..) |c, i| b[i] = c;
    break :blk b;
};
var g_static_dns_suffix_w: [1]u16 = .{0};

fn fillMibIfRow(row: *MibIfRow, idx: u32) void {
    row.* = std.mem.zeroes(MibIfRow);
    row.dwIndex = idx;
    row.dwAdminStatus = 1;
    row.dwOperStatus = 5; // IF_OPER_STATUS_OPERATIONAL
    if (idx == 1) {
        _ = asciiToUtf16Buf("loopback_0", &row.wszName);
        row.dwType = IF_TYPE_SOFTWARE_LOOPBACK;
        row.dwMtu = 65536;
        row.dwSpeed = 1073741824;
        row.dwPhysAddrLen = 0;
        const d = "Software Loopback Interface 1";
        _ = copyAsciiToBuf(d, &row.bDescr);
        row.dwDescrLen = d.len;
    } else {
        _ = asciiToUtf16Buf("ethernet_0", &row.wszName);
        row.dwType = IF_TYPE_ETHERNET_CSMACD;
        row.dwMtu = 1500;
        row.dwSpeed = 1000000000;
        row.dwPhysAddrLen = 6;
        row.bPhysAddr = .{ 0x02, 0x56, 0x4F, 0x44, 0x4B, 0x01, 0, 0 };
        const d = "Vodka Virtual Ethernet";
        _ = copyAsciiToBuf(d, &row.bDescr);
        row.dwDescrLen = d.len;
    }
}

fn fillMibIfRow2(row: *MibIfRow2, idx: u32) void {
    row.* = std.mem.zeroes(MibIfRow2);
    row.InterfaceIndex = idx;
    row.OperStatus = IF_OPER_STATUS_UP;
    row.AdminStatus = 1;
    row.MediaConnectState = 1;
    if (idx == 1) {
        row.InterfaceLuid = .{ .value = LOOPBACK_LUID };
        row.InterfaceGuid = LOOPBACK_GUID;
        _ = asciiToUtf16Buf("Loopback Pseudo-Interface 1", &row.Alias);
        _ = asciiToUtf16Buf("Software Loopback Interface 1", &row.Description);
        row.Mtu = 65536;
        row.Type = IF_TYPE_SOFTWARE_LOOPBACK;
        row.TransmitLinkSpeed = 1_073_741_824;
        row.ReceiveLinkSpeed = 1_073_741_824;
    } else {
        row.InterfaceLuid = .{ .value = ETH_LUID };
        row.InterfaceGuid = ETH_GUID;
        _ = asciiToUtf16Buf("Ethernet", &row.Alias);
        _ = asciiToUtf16Buf("Vodka Virtual Ethernet", &row.Description);
        row.PhysicalAddressLength = 6;
        row.PhysicalAddress[0..6].* = .{ 0x02, 0x56, 0x4F, 0x44, 0x4B, 0x01 };
        row.PermanentPhysicalAddress[0..6].* = .{ 0x02, 0x56, 0x4F, 0x44, 0x4B, 0x01 };
        row.Mtu = 1500;
        row.Type = IF_TYPE_ETHERNET_CSMACD;
        row.TransmitLinkSpeed = 1_000_000_000;
        row.ReceiveLinkSpeed = 1_000_000_000;
    }
}

pub fn iphGetNumberOfInterfaces(out: ?*u32) u32 {
    const p = out orelse return ERROR_INVALID_PARAMETER;
    p.* = 2;
    return ERROR_SUCCESS;
}

pub fn iphGetBestInterface(dest_ip: u32, idx_out: ?*u32) u32 {
    const p = idx_out orelse return ERROR_INVALID_PARAMETER;
    // Loopback 127.x.x.x (in network byte order, low byte is 127) -> index 1
    if ((dest_ip & 0xFF) == 127 or dest_ip == 0) {
        p.* = 1;
    } else {
        p.* = 2;
    }
    return ERROR_SUCCESS;
}

pub fn iphGetBestInterfaceEx(dest: ?*const SockAddr, idx_out: ?*u32) u32 {
    const p = idx_out orelse return ERROR_INVALID_PARAMETER;
    const sa = dest orelse return ERROR_INVALID_PARAMETER;
    if (sa.sa_family == AF_INET) {
        const sin: *const SockAddrIn = @ptrCast(@alignCast(sa));
        const ip = @as(u32, sin.sin_addr[0]) | (@as(u32, sin.sin_addr[1]) << 8) |
            (@as(u32, sin.sin_addr[2]) << 16) | (@as(u32, sin.sin_addr[3]) << 24);
        return iphGetBestInterface(ip, p);
    }
    p.* = 1;
    return ERROR_SUCCESS;
}

pub fn iphGetBestRoute(dest_ip: u32, _: u32, route_out: ?*MibIpForwardRow) u32 {
    const r = route_out orelse return ERROR_INVALID_PARAMETER;
    r.* = std.mem.zeroes(MibIpForwardRow);
    if ((dest_ip & 0xFF) == 127) {
        r.dwForwardDest = 0x0000007F;
        r.dwForwardMask = 0x000000FF;
        r.dwForwardNextHop = 0x0100007F;
        r.dwForwardIfIndex = 1;
        r.dwForwardType = 3;
        r.dwForwardProto = 2;
        r.dwForwardMetric1 = 1;
    } else {
        r.dwForwardDest = 0;
        r.dwForwardMask = 0;
        r.dwForwardNextHop = 0x0202000A; // 10.0.2.2
        r.dwForwardIfIndex = 2;
        r.dwForwardType = 4;
        r.dwForwardProto = 3;
        r.dwForwardMetric1 = 25;
    }
    return ERROR_SUCCESS;
}

pub fn iphGetAdaptersInfo(buf: ?*IpAdapterInfo, size_ptr: ?*u32) u32 {
    const sp = size_ptr orelse return ERROR_INVALID_PARAMETER;
    const needed: u32 = @sizeOf(IpAdapterInfo);
    if (buf == null or sp.* < needed) {
        sp.* = needed;
        return ERROR_BUFFER_OVERFLOW;
    }
    const info = buf.?;
    info.* = std.mem.zeroes(IpAdapterInfo);
    info.next = null;
    info.combo_index = 2;
    _ = copyAsciiToBuf("{564F444B-0002-4000-8000-000000000002}", &info.adapter_name);
    _ = copyAsciiToBuf("Vodka Virtual Ethernet", &info.description);
    info.address_length = 6;
    info.address = .{ 0x02, 0x56, 0x4F, 0x44, 0x4B, 0x01, 0, 0 };
    info.index = 2;
    info.adapter_type = IF_TYPE_ETHERNET_CSMACD;
    info.dhcp_enabled = 1;
    _ = copyAsciiToBuf("10.0.2.15", &info.ip_address_list.ip_address.string);
    _ = copyAsciiToBuf("255.255.255.0", &info.ip_address_list.ip_mask.string);
    _ = copyAsciiToBuf("10.0.2.2", &info.gateway_list.ip_address.string);
    _ = copyAsciiToBuf("255.255.255.255", &info.gateway_list.ip_mask.string);
    _ = copyAsciiToBuf("10.0.2.2", &info.dhcp_server.ip_address.string);
    info.current_ip_address = &info.ip_address_list;
    sp.* = needed;
    return ERROR_SUCCESS;
}

const AdapterAddressesPack = extern struct {
    eth: IpAdapterAddresses,
    eth_ua: IpAdapterUnicastAddress,
    eth_sa: SockAddrIn,
    lo: IpAdapterAddresses,
    lo_ua: IpAdapterUnicastAddress,
    lo_sa: SockAddrIn,
};

pub fn iphGetAdaptersAddresses(_: u32, _: u32, buf: ?*anyopaque, size_ptr: ?*u32) u32 {
    const sp = size_ptr orelse return ERROR_INVALID_PARAMETER;
    const needed: u32 = @sizeOf(AdapterAddressesPack);
    if (buf == null or sp.* < needed) {
        sp.* = needed;
        return ERROR_BUFFER_OVERFLOW;
    }
    const pack: *AdapterAddressesPack = @ptrCast(@alignCast(buf.?));
    pack.* = std.mem.zeroes(AdapterAddressesPack);

    pack.eth_sa = .{ .sin_family = AF_INET, .sin_port = 0, .sin_addr = .{ 10, 0, 2, 15 }, .sin_zero = @splat(0) };
    pack.eth_ua = std.mem.zeroes(IpAdapterUnicastAddress);
    pack.eth_ua.Length = @sizeOf(IpAdapterUnicastAddress);
    pack.eth_ua.Address = .{ .lpSockaddr = @ptrCast(&pack.eth_sa), .iSockaddrLength = @sizeOf(SockAddrIn) };
    pack.eth_ua.OnLinkPrefixLength = 24;

    pack.eth.Length = @sizeOf(IpAdapterAddresses);
    pack.eth.IfIndex = 2;
    pack.eth.Next = &pack.lo;
    pack.eth.AdapterName = @ptrCast(&g_static_eth_name_a);
    pack.eth.FirstUnicastAddress = &pack.eth_ua;
    pack.eth.DnsSuffix = @ptrCast(&g_static_dns_suffix_w);
    pack.eth.Description = @ptrCast(&g_static_eth_desc_w);
    pack.eth.FriendlyName = @ptrCast(&g_static_eth_friendly_w);
    pack.eth.PhysicalAddress = .{ 0x02, 0x56, 0x4F, 0x44, 0x4B, 0x01, 0, 0 };
    pack.eth.PhysicalAddressLength = 6;
    pack.eth.Mtu = 1500;
    pack.eth.IfType = IF_TYPE_ETHERNET_CSMACD;
    pack.eth.OperStatus = IF_OPER_STATUS_UP;
    pack.eth.Ipv6IfIndex = 2;
    pack.eth.TransmitLinkSpeed = 1_000_000_000;
    pack.eth.ReceiveLinkSpeed = 1_000_000_000;
    pack.eth.Luid = .{ .value = ETH_LUID };

    pack.lo_sa = .{ .sin_family = AF_INET, .sin_port = 0, .sin_addr = .{ 127, 0, 0, 1 }, .sin_zero = @splat(0) };
    pack.lo_ua = std.mem.zeroes(IpAdapterUnicastAddress);
    pack.lo_ua.Length = @sizeOf(IpAdapterUnicastAddress);
    pack.lo_ua.Address = .{ .lpSockaddr = @ptrCast(&pack.lo_sa), .iSockaddrLength = @sizeOf(SockAddrIn) };
    pack.lo_ua.OnLinkPrefixLength = 8;

    pack.lo.Length = @sizeOf(IpAdapterAddresses);
    pack.lo.IfIndex = 1;
    pack.lo.Next = null;
    pack.lo.AdapterName = @ptrCast(&g_static_lo_name_a);
    pack.lo.FirstUnicastAddress = &pack.lo_ua;
    pack.lo.DnsSuffix = @ptrCast(&g_static_dns_suffix_w);
    pack.lo.Description = @ptrCast(&g_static_lo_desc_w);
    pack.lo.FriendlyName = @ptrCast(&g_static_lo_friendly_w);
    pack.lo.Mtu = 65536;
    pack.lo.IfType = IF_TYPE_SOFTWARE_LOOPBACK;
    pack.lo.OperStatus = IF_OPER_STATUS_UP;
    pack.lo.Ipv6IfIndex = 1;
    pack.lo.TransmitLinkSpeed = 1_073_741_824;
    pack.lo.ReceiveLinkSpeed = 1_073_741_824;
    pack.lo.Luid = .{ .value = LOOPBACK_LUID };

    sp.* = needed;
    return ERROR_SUCCESS;
}

pub fn iphGetIpAddrTable(tbl: ?*MibIpAddrTable, size_ptr: ?*u32) u32 {
    const sp = size_ptr orelse return ERROR_INVALID_PARAMETER;
    const needed: u32 = @sizeOf(MibIpAddrTable);
    if (tbl == null or sp.* < needed) {
        sp.* = needed;
        return ERROR_INSUFFICIENT_BUFFER;
    }
    const t = tbl.?;
    t.dwNumEntries = 2;
    t.table[0] = .{ .dwAddr = 0x0100007F, .dwIndex = 1, .dwMask = 0x000000FF, .dwBCastAddr = 1, .dwReasmSize = 65535, .unused1 = 0, .wType = 1 };
    t.table[1] = .{ .dwAddr = 0x0F02000A, .dwIndex = 2, .dwMask = 0x00FFFFFF, .dwBCastAddr = 1, .dwReasmSize = 65535, .unused1 = 0, .wType = 1 };
    sp.* = needed;
    return ERROR_SUCCESS;
}

pub fn iphGetIfTable(tbl: ?*MibIfTable, size_ptr: ?*u32) u32 {
    const sp = size_ptr orelse return ERROR_INVALID_PARAMETER;
    const needed: u32 = @sizeOf(MibIfTable);
    if (tbl == null or sp.* < needed) {
        sp.* = needed;
        return ERROR_INSUFFICIENT_BUFFER;
    }
    tbl.?.dwNumEntries = 2;
    fillMibIfRow(&tbl.?.table[0], 1);
    fillMibIfRow(&tbl.?.table[1], 2);
    sp.* = needed;
    return ERROR_SUCCESS;
}

pub fn iphGetIfEntry(row: ?*MibIfRow) u32 {
    const r = row orelse return ERROR_INVALID_PARAMETER;
    if (r.dwIndex != 1 and r.dwIndex != 2) return ERROR_FILE_NOT_FOUND;
    fillMibIfRow(r, r.dwIndex);
    return ERROR_SUCCESS;
}

pub fn iphGetIfEntry2(row: ?*MibIfRow2) u32 {
    const r = row orelse return ERROR_INVALID_PARAMETER;
    const idx: u32 = if (r.InterfaceIndex == 1 or r.InterfaceLuid.value == LOOPBACK_LUID)
        1
    else if (r.InterfaceIndex == 2 or r.InterfaceLuid.value == ETH_LUID)
        2
    else
        return ERROR_FILE_NOT_FOUND;
    fillMibIfRow2(r, idx);
    return ERROR_SUCCESS;
}

pub fn iphGetIfTable2(tbl_out: ?*?*MibIfTable2) u32 {
    const out = tbl_out orelse return ERROR_INVALID_PARAMETER;
    g_mib_if_table2.NumEntries = 2;
    fillMibIfRow2(&g_mib_if_table2.Table[0], 1);
    fillMibIfRow2(&g_mib_if_table2.Table[1], 2);
    out.* = &g_mib_if_table2;
    return ERROR_SUCCESS;
}

pub fn iphGetNetworkParams(fi: ?*FixedInfo, size_ptr: ?*u32) u32 {
    const sp = size_ptr orelse return ERROR_INVALID_PARAMETER;
    const needed: u32 = @sizeOf(FixedInfo);
    if (fi == null or sp.* < needed) {
        sp.* = needed;
        return ERROR_BUFFER_OVERFLOW;
    }
    const f = fi.?;
    f.* = std.mem.zeroes(FixedInfo);
    _ = copyAsciiToBuf("vodka-host", &f.HostName);
    _ = copyAsciiToBuf("local", &f.DomainName);
    _ = copyAsciiToBuf("10.0.2.3", &f.DnsServerList.ip_address.string);
    f.CurrentDnsServer = &f.DnsServerList;
    f.NodeType = 1; // BROADCAST_NODETYPE
    f.EnableDns = 1;
    sp.* = needed;
    return ERROR_SUCCESS;
}

pub fn iphGetIpForwardTable(tbl: ?*MibIpForwardTable, size_ptr: ?*u32) u32 {
    const sp = size_ptr orelse return ERROR_INVALID_PARAMETER;
    const needed: u32 = @sizeOf(MibIpForwardTable);
    if (tbl == null or sp.* < needed) {
        sp.* = needed;
        return ERROR_INSUFFICIENT_BUFFER;
    }
    tbl.?.dwNumEntries = 2;
    _ = iphGetBestRoute(0x0100007F, 0, &tbl.?.table[0]);
    _ = iphGetBestRoute(0x08080808, 0, &tbl.?.table[1]);
    sp.* = needed;
    return ERROR_SUCCESS;
}

pub fn iphGetTcpTable(buf: ?[*]u8, size_ptr: ?*u32) u32 {
    const sp = size_ptr orelse return ERROR_INVALID_PARAMETER;
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    var count: u32 = 0;
    for (g_sockets) |s| {
        if (s.state != .free and s.sock_type == SOCK_STREAM and s.family == AF_INET and s.local_len >= @sizeOf(SockAddrIn)) {
            count += 1;
        }
    }
    const needed: u32 = 4 + count * @sizeOf(MibTcpRow);
    if (buf == null or sp.* < needed) {
        sp.* = needed;
        return ERROR_INSUFFICIENT_BUFFER;
    }
    const dst = buf.?;
    std.mem.writeInt(u32, dst[0..4], count, .little);
    var idx: usize = 0;
    for (g_sockets) |s| {
        if (s.state != .free and s.sock_type == SOCK_STREAM and s.family == AF_INET and s.local_len >= @sizeOf(SockAddrIn)) {
            const lsin: *const SockAddrIn = @ptrCast(&s.local_addr);
            const psin: *const SockAddrIn = @ptrCast(&s.peer_addr);
            var row: MibTcpRow = .{
                .dwState = switch (s.state) {
                    .listening => 2,
                    .connected => 5,
                    else => 1,
                },
                .dwLocalAddr = @as(u32, lsin.sin_addr[0]) | (@as(u32, lsin.sin_addr[1]) << 8) | (@as(u32, lsin.sin_addr[2]) << 16) | (@as(u32, lsin.sin_addr[3]) << 24),
                .dwLocalPort = lsin.sin_port,
                .dwRemoteAddr = if (s.peer_len >= @sizeOf(SockAddrIn)) (@as(u32, psin.sin_addr[0]) | (@as(u32, psin.sin_addr[1]) << 8) | (@as(u32, psin.sin_addr[2]) << 16) | (@as(u32, psin.sin_addr[3]) << 24)) else 0,
                .dwRemotePort = if (s.peer_len >= @sizeOf(SockAddrIn)) psin.sin_port else 0,
            };
            const off = 4 + idx * @sizeOf(MibTcpRow);
            const rb: [*]const u8 = @ptrCast(&row);
            @memcpy(dst[off .. off + @sizeOf(MibTcpRow)], rb[0..@sizeOf(MibTcpRow)]);
            idx += 1;
        }
    }
    sp.* = needed;
    return ERROR_SUCCESS;
}

pub fn iphGetUdpTable(buf: ?[*]u8, size_ptr: ?*u32) u32 {
    const sp = size_ptr orelse return ERROR_INVALID_PARAMETER;
    g_wsa_lock.lock();
    defer g_wsa_lock.unlock();
    var count: u32 = 0;
    for (g_sockets) |s| {
        if (s.state != .free and s.sock_type == SOCK_DGRAM and s.family == AF_INET and s.local_len >= @sizeOf(SockAddrIn)) {
            count += 1;
        }
    }
    const needed: u32 = 4 + count * @sizeOf(MibUdpRow);
    if (buf == null or sp.* < needed) {
        sp.* = needed;
        return ERROR_INSUFFICIENT_BUFFER;
    }
    const dst = buf.?;
    std.mem.writeInt(u32, dst[0..4], count, .little);
    var idx: usize = 0;
    for (g_sockets) |s| {
        if (s.state != .free and s.sock_type == SOCK_DGRAM and s.family == AF_INET and s.local_len >= @sizeOf(SockAddrIn)) {
            const lsin: *const SockAddrIn = @ptrCast(&s.local_addr);
            var row: MibUdpRow = .{
                .dwLocalAddr = @as(u32, lsin.sin_addr[0]) | (@as(u32, lsin.sin_addr[1]) << 8) | (@as(u32, lsin.sin_addr[2]) << 16) | (@as(u32, lsin.sin_addr[3]) << 24),
                .dwLocalPort = lsin.sin_port,
            };
            const off = 4 + idx * @sizeOf(MibUdpRow);
            const rb: [*]const u8 = @ptrCast(&row);
            @memcpy(dst[off .. off + @sizeOf(MibUdpRow)], rb[0..@sizeOf(MibUdpRow)]);
            idx += 1;
        }
    }
    sp.* = needed;
    return ERROR_SUCCESS;
}

pub fn iphConvertIndexToLuid(idx: u32, luid_out: ?*Luid) u32 {
    const out = luid_out orelse return ERROR_INVALID_PARAMETER;
    if (idx == 1) {
        out.value = LOOPBACK_LUID;
        return ERROR_SUCCESS;
    } else if (idx == 2) {
        out.value = ETH_LUID;
        return ERROR_SUCCESS;
    }
    return ERROR_FILE_NOT_FOUND;
}

pub fn iphConvertLuidToIndex(luid: ?*const Luid, idx_out: ?*u32) u32 {
    const l = luid orelse return ERROR_INVALID_PARAMETER;
    const out = idx_out orelse return ERROR_INVALID_PARAMETER;
    if (l.value == LOOPBACK_LUID) {
        out.* = 1;
        return ERROR_SUCCESS;
    } else if (l.value == ETH_LUID) {
        out.* = 2;
        return ERROR_SUCCESS;
    }
    return ERROR_FILE_NOT_FOUND;
}

pub fn iphConvertLuidToNameA(luid: ?*const Luid, name: ?[*]u8, len: usize) u32 {
    const l = luid orelse return ERROR_INVALID_PARAMETER;
    const dst = name orelse return ERROR_INVALID_PARAMETER;
    const src: []const u8 = if (l.value == LOOPBACK_LUID) "loopback_0" else if (l.value == ETH_LUID) "ethernet_0" else return ERROR_FILE_NOT_FOUND;
    if (len <= src.len) return ERROR_NOT_ENOUGH_MEMORY;
    _ = copyAsciiToBuf(src, dst[0..len]);
    return ERROR_SUCCESS;
}

pub fn iphConvertLuidToNameW(luid: ?*const Luid, name: ?[*]u16, len: usize) u32 {
    const l = luid orelse return ERROR_INVALID_PARAMETER;
    const dst = name orelse return ERROR_INVALID_PARAMETER;
    const src: []const u8 = if (l.value == LOOPBACK_LUID) "loopback_0" else if (l.value == ETH_LUID) "ethernet_0" else return ERROR_FILE_NOT_FOUND;
    if (len <= src.len) return ERROR_NOT_ENOUGH_MEMORY;
    _ = asciiToUtf16Buf(src, dst[0..len]);
    return ERROR_SUCCESS;
}

pub fn iphConvertNameToLuidA(name: ?[*:0]const u8, luid_out: ?*Luid) u32 {
    const n = name orelse return ERROR_INVALID_PARAMETER;
    const out = luid_out orelse return ERROR_INVALID_PARAMETER;
    const s = n[0..lenA(n)];
    if (eqlAsciiIgnoreCase(s, "loopback_0")) {
        out.value = LOOPBACK_LUID;
        return ERROR_SUCCESS;
    } else if (eqlAsciiIgnoreCase(s, "ethernet_0")) {
        out.value = ETH_LUID;
        return ERROR_SUCCESS;
    }
    return ERROR_INVALID_NAME;
}

pub fn iphConvertNameToLuidW(name: ?[*:0]const u16, luid_out: ?*Luid) u32 {
    const n = name orelse return ERROR_INVALID_PARAMETER;
    var abuf: [64]u8 = @splat(0);
    _ = utf16ToAsciiBuf(n[0..lenW(n)], &abuf);
    return iphConvertNameToLuidA(@ptrCast(&abuf), luid_out);
}

pub fn iphConvertLuidToGuid(luid: ?*const Luid, guid_out: ?*Guid) u32 {
    const l = luid orelse return ERROR_INVALID_PARAMETER;
    const out = guid_out orelse return ERROR_INVALID_PARAMETER;
    if (l.value == LOOPBACK_LUID) {
        out.* = LOOPBACK_GUID;
        return ERROR_SUCCESS;
    } else if (l.value == ETH_LUID) {
        out.* = ETH_GUID;
        return ERROR_SUCCESS;
    }
    return ERROR_FILE_NOT_FOUND;
}

pub fn iphConvertLengthToIpv4Mask(mask_len: u32, mask_out: ?*u32) u32 {
    const out = mask_out orelse return ERROR_INVALID_PARAMETER;
    if (mask_len > 32) {
        out.* = 0xFFFFFFFF;
        return ERROR_INVALID_PARAMETER;
    }
    if (mask_len == 0) {
        out.* = 0;
        return ERROR_SUCCESS;
    }
    const host_mask: u32 = @as(u32, 0xFFFFFFFF) << @intCast(32 - mask_len);
    out.* = htonlVal(host_mask);
    return ERROR_SUCCESS;
}

pub fn iphIcmpSendEcho(
    icmp_handle: usize,
    dest_addr: u32,
    req_data: ?[*]const u8,
    req_size: u16,
    reply_buf: ?[*]u8,
    reply_size: u32,
) u32 {
    if (icmp_handle == 0 or reply_buf == null or reply_size < @sizeOf(IcmpEchoReply) + req_size) {
        return 0;
    }
    const rep: *IcmpEchoReply = @ptrCast(@alignCast(reply_buf.?));
    rep.* = std.mem.zeroes(IcmpEchoReply);
    rep.Address = dest_addr;
    rep.Status = 0;
    rep.RoundTripTime = 0;
    rep.DataSize = req_size;
    rep.Options.Ttl = 64;
    if (req_data != null and req_size > 0) {
        const payload_dst = reply_buf.? + @sizeOf(IcmpEchoReply);
        @memcpy(payload_dst[0..req_size], req_data.?[0..req_size]);
        rep.Data = @ptrCast(payload_dst);
    }
    return 1;
}

// DNS API Engine
pub const DNS_TYPE_A: u16 = 0x0001;
pub const DNS_TYPE_CNAME: u16 = 0x0005;
pub const DNS_TYPE_PTR: u16 = 0x000C;
pub const DNS_TYPE_TXT: u16 = 0x0010;
pub const DNS_TYPE_AAAA: u16 = 0x001C;
pub const DNS_TYPE_SRV: u16 = 0x0021;

pub const DNS_ERROR_RCODE_NAME_ERROR: i32 = 9003;
pub const DNS_INFO_NO_RECORDS: i32 = 9501;
pub const DNS_ERROR_INVALID_NAME: i32 = 123;

pub const DnsRecordA = extern struct {
    pNext: ?*DnsRecordA,
    pName: ?[*:0]u8,
    wType: u16,
    wDataLength: u16,
    Flags: u32,
    dwTtl: u32,
    dwReserved: u32,
    Data: [16]u8,
};

pub const DnsRecordW = extern struct {
    pNext: ?*DnsRecordW,
    pName: ?[*:0]u16,
    wType: u16,
    wDataLength: u16,
    Flags: u32,
    dwTtl: u32,
    dwReserved: u32,
    Data: [16]u8,
};

const MAX_DNS_RECORDS: usize = 32;
const DnsSlotA = struct {
    in_use: bool = false,
    rec: DnsRecordA = std.mem.zeroes(DnsRecordA),
    name: [128]u8 = @splat(0),
};
const DnsSlotW = struct {
    in_use: bool = false,
    rec: DnsRecordW = std.mem.zeroes(DnsRecordW),
    name: [128]u16 = @splat(0),
};

var g_dns_lock: SpinLock = .{};
var g_dns_pool_a: [MAX_DNS_RECORDS]DnsSlotA = @splat(.{});
var g_dns_pool_w: [MAX_DNS_RECORDS]DnsSlotW = @splat(.{});

pub fn dnsValidateNameAscii(name: []const u8) u32 {
    if (name.len == 0 or name.len > 255) return ERROR_INVALID_NAME;
    var label_len: usize = 0;
    for (name, 0..) |c, i| {
        if (c == '.') {
            if (label_len == 0 and i != name.len - 1) return ERROR_INVALID_NAME;
            if (label_len > 63) return ERROR_INVALID_NAME;
            label_len = 0;
            continue;
        }
        const ok = (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or
            (c >= '0' and c <= '9') or c == '-' or c == '_';
        if (!ok) return ERROR_INVALID_NAME;
        if (label_len == 0 and c == '-') return ERROR_INVALID_NAME;
        label_len += 1;
        if (label_len > 63) return ERROR_INVALID_NAME;
    }
    return ERROR_SUCCESS;
}

pub fn dnsNameCompareAscii(a: []const u8, b: []const u8) i32 {
    var sa = a;
    var sb = b;
    while (sa.len > 0 and sa[sa.len - 1] == '.') sa = sa[0 .. sa.len - 1];
    while (sb.len > 0 and sb[sb.len - 1] == '.') sb = sb[0 .. sb.len - 1];
    return if (eqlAsciiIgnoreCase(sa, sb)) 1 else 0;
}

pub fn dnsQueryA(name: ?[*:0]const u8, wtype: u16, out: ?*?*DnsRecordA) i32 {
    const res = out orelse return @intCast(ERROR_INVALID_PARAMETER);
    res.* = null;
    const n = name orelse return @intCast(ERROR_INVALID_PARAMETER);
    const ns = n[0..lenA(n)];
    if (ns.len == 0) return DNS_ERROR_INVALID_NAME;

    var data: [16]u8 = @splat(0);
    var dlen: u16 = 0;
    if (wtype == DNS_TYPE_A) {
        const ip = resolveHostIpv4(ns) orelse return DNS_ERROR_RCODE_NAME_ERROR;
        data[0..4].* = ip;
        dlen = 4;
    } else if (wtype == DNS_TYPE_AAAA) {
        if (eqlAsciiIgnoreCase(ns, "localhost") or eqlAsciiIgnoreCase(ns, "localhost.")) {
            data[15] = 1;
            dlen = 16;
        } else if (parseIpv6(ns)) |v6| {
            data = v6;
            dlen = 16;
        } else {
            return DNS_ERROR_RCODE_NAME_ERROR;
        }
    } else {
        return DNS_INFO_NO_RECORDS;
    }

    g_dns_lock.lock();
    defer g_dns_lock.unlock();
    for (0..MAX_DNS_RECORDS) |i| {
        if (!g_dns_pool_a[i].in_use) {
            g_dns_pool_a[i] = .{ .in_use = true };
            _ = copyAsciiToBuf(ns, &g_dns_pool_a[i].name);
            g_dns_pool_a[i].rec = .{
                .pNext = null,
                .pName = @ptrCast(&g_dns_pool_a[i].name),
                .wType = wtype,
                .wDataLength = dlen,
                .Flags = 0x00002009, // Answer section, ANSI
                .dwTtl = 300,
                .dwReserved = 0,
                .Data = data,
            };
            res.* = &g_dns_pool_a[i].rec;
            return 0;
        }
    }
    return @intCast(ERROR_NOT_ENOUGH_MEMORY);
}

pub fn dnsQueryW(name: ?[*:0]const u16, wtype: u16, out: ?*?*DnsRecordW) i32 {
    const res = out orelse return @intCast(ERROR_INVALID_PARAMETER);
    res.* = null;
    const n = name orelse return @intCast(ERROR_INVALID_PARAMETER);
    var abuf: [128]u8 = @splat(0);
    const alen = utf16ToAsciiBuf(n[0..lenW(n)], &abuf);
    var ra: ?*DnsRecordA = null;
    const rc = dnsQueryA(@ptrCast(&abuf), wtype, &ra);
    if (rc != 0 or ra == null) return rc;
    defer dnsFreeRecordList(@ptrCast(ra));

    g_dns_lock.lock();
    defer g_dns_lock.unlock();
    for (0..MAX_DNS_RECORDS) |i| {
        if (!g_dns_pool_w[i].in_use) {
            g_dns_pool_w[i] = .{ .in_use = true };
            _ = asciiToUtf16Buf(abuf[0..alen], &g_dns_pool_w[i].name);
            g_dns_pool_w[i].rec = .{
                .pNext = null,
                .pName = @ptrCast(&g_dns_pool_w[i].name),
                .wType = ra.?.wType,
                .wDataLength = ra.?.wDataLength,
                .Flags = 0x00002001, // Answer section, Unicode
                .dwTtl = ra.?.dwTtl,
                .dwReserved = 0,
                .Data = ra.?.Data,
            };
            res.* = &g_dns_pool_w[i].rec;
            return 0;
        }
    }
    return @intCast(ERROR_NOT_ENOUGH_MEMORY);
}

pub fn dnsFreeRecordList(ptr: ?*anyopaque) void {
    const p = ptr orelse return;
    const addr = @intFromPtr(p);
    g_dns_lock.lock();
    defer g_dns_lock.unlock();
    for (0..MAX_DNS_RECORDS) |i| {
        if (@intFromPtr(&g_dns_pool_a[i].rec) == addr) {
            g_dns_pool_a[i].in_use = false;
            return;
        }
        if (@intFromPtr(&g_dns_pool_w[i].rec) == addr) {
            g_dns_pool_w[i].in_use = false;
            return;
        }
    }
}

// ============================================================================
// 4. URL Parser/Builder, WinHTTP, WinINet, URLMon, HTTP.sys & WebSocket
// ============================================================================

pub const INTERNET_SCHEME_DEFAULT: i32 = 0;
pub const INTERNET_SCHEME_FTP: i32 = 1;
pub const INTERNET_SCHEME_HTTP: i32 = 3;
pub const INTERNET_SCHEME_HTTPS: i32 = 4;
pub const INTERNET_SCHEME_FILE: i32 = 5;

pub const UrlComponentsA = extern struct {
    dwStructSize: u32,
    lpszScheme: ?[*]u8,
    dwSchemeLength: u32,
    nScheme: i32,
    lpszHostName: ?[*]u8,
    dwHostNameLength: u32,
    nPort: u16,
    lpszUserName: ?[*]u8,
    dwUserNameLength: u32,
    lpszPassword: ?[*]u8,
    dwPasswordLength: u32,
    lpszUrlPath: ?[*]u8,
    dwUrlPathLength: u32,
    lpszExtraInfo: ?[*]u8,
    dwExtraInfoLength: u32,
};

pub const UrlComponentsW = extern struct {
    dwStructSize: u32,
    lpszScheme: ?[*]u16,
    dwSchemeLength: u32,
    nScheme: i32,
    lpszHostName: ?[*]u16,
    dwHostNameLength: u32,
    nPort: u16,
    lpszUserName: ?[*]u16,
    dwUserNameLength: u32,
    lpszPassword: ?[*]u16,
    dwPasswordLength: u32,
    lpszUrlPath: ?[*]u16,
    dwUrlPathLength: u32,
    lpszExtraInfo: ?[*]u16,
    dwExtraInfoLength: u32,
};

pub const ParsedUrlSpan = struct {
    scheme_start: usize = 0,
    scheme_len: usize = 0,
    scheme_id: i32 = INTERNET_SCHEME_HTTP,
    user_start: usize = 0,
    user_len: usize = 0,
    pass_start: usize = 0,
    pass_len: usize = 0,
    host_start: usize = 0,
    host_len: usize = 0,
    port: u16 = 80,
    path_start: usize = 0,
    path_len: usize = 0,
    extra_start: usize = 0,
    extra_len: usize = 0,
};

pub fn parseUrlSpans(url: []const u8) ?ParsedUrlSpan {
    if (url.len == 0) return null;
    const sep = std.mem.indexOf(u8, url, "://") orelse return null;
    if (sep == 0) return null;

    var res = ParsedUrlSpan{};
    res.scheme_start = 0;
    res.scheme_len = sep;
    const scheme = url[0..sep];
    if (eqlAsciiIgnoreCase(scheme, "http") or eqlAsciiIgnoreCase(scheme, "ws")) {
        res.scheme_id = INTERNET_SCHEME_HTTP;
        res.port = 80;
    } else if (eqlAsciiIgnoreCase(scheme, "https") or eqlAsciiIgnoreCase(scheme, "wss")) {
        res.scheme_id = INTERNET_SCHEME_HTTPS;
        res.port = 443;
    } else if (eqlAsciiIgnoreCase(scheme, "ftp")) {
        res.scheme_id = INTERNET_SCHEME_FTP;
        res.port = 21;
    } else if (eqlAsciiIgnoreCase(scheme, "file")) {
        res.scheme_id = INTERNET_SCHEME_FILE;
        res.port = 0;
    } else {
        res.scheme_id = INTERNET_SCHEME_DEFAULT;
        res.port = 0;
    }

    const auth_start = sep + 3;
    var path_pos = url.len;
    for (auth_start..url.len) |i| {
        if (url[i] == '/' or url[i] == '?' or url[i] == '#') {
            path_pos = i;
            break;
        }
    }

    var host_begin = auth_start;
    const authority = url[auth_start..path_pos];
    if (std.mem.indexOfScalar(u8, authority, '@')) |at_rel| {
        const userinfo = authority[0..at_rel];
        if (std.mem.indexOfScalar(u8, userinfo, ':')) |col_rel| {
            res.user_start = auth_start;
            res.user_len = col_rel;
            res.pass_start = auth_start + col_rel + 1;
            res.pass_len = at_rel - (col_rel + 1);
        } else {
            res.user_start = auth_start;
            res.user_len = at_rel;
        }
        host_begin = auth_start + at_rel + 1;
    }

    // Host and optional :port (handling IPv6 [::1]:port)
    const hostport = url[host_begin..path_pos];
    if (hostport.len > 0 and hostport[0] == '[') {
        const rb = std.mem.indexOfScalar(u8, hostport, ']') orelse return null;
        res.host_start = host_begin;
        res.host_len = rb + 1;
        if (rb + 1 < hostport.len) {
            if (hostport[rb + 1] != ':') return null;
            const pv = parseUint(hostport[rb + 2 ..]) orelse return null;
            if (pv > 65535) return null;
            res.port = @intCast(pv);
        }
    } else if (std.mem.lastIndexOfScalar(u8, hostport, ':')) |col_rel| {
        res.host_start = host_begin;
        res.host_len = col_rel;
        const pv = parseUint(hostport[col_rel + 1 ..]) orelse return null;
        if (pv > 65535) return null;
        res.port = @intCast(pv);
    } else {
        res.host_start = host_begin;
        res.host_len = hostport.len;
    }

    // Path and ExtraInfo (?query or #fragment)
    if (path_pos < url.len) {
        var extra_pos = url.len;
        for (path_pos..url.len) |i| {
            if (url[i] == '?' or url[i] == '#') {
                extra_pos = i;
                break;
            }
        }
        res.path_start = path_pos;
        res.path_len = extra_pos - path_pos;
        if (extra_pos < url.len) {
            res.extra_start = extra_pos;
            res.extra_len = url.len - extra_pos;
        }
    }

    return res;
}

fn fillUrlCompFieldA(
    url_ptr: [*]const u8,
    start: usize,
    flen: usize,
    dst_ptr: *?[*]u8,
    dst_len: *u32,
) bool {
    if (dst_ptr.* == null) {
        if (dst_len.* != 0) {
            dst_ptr.* = if (flen > 0) @constCast(url_ptr + start) else null;
            dst_len.* = @intCast(flen);
        }
        return true;
    }
    if (dst_len.* <= flen) {
        dst_len.* = @intCast(flen + 1);
        return false;
    }
    if (flen > 0) @memcpy(dst_ptr.*.?[0..flen], url_ptr[start .. start + flen]);
    dst_ptr.*.?[flen] = 0;
    dst_len.* = @intCast(flen);
    return true;
}

fn fillUrlCompFieldW(
    url_ptr: [*]const u16,
    start: usize,
    flen: usize,
    dst_ptr: *?[*]u16,
    dst_len: *u32,
) bool {
    if (dst_ptr.* == null) {
        if (dst_len.* != 0) {
            dst_ptr.* = if (flen > 0) @constCast(url_ptr + start) else null;
            dst_len.* = @intCast(flen);
        }
        return true;
    }
    if (dst_len.* <= flen) {
        dst_len.* = @intCast(flen + 1);
        return false;
    }
    if (flen > 0) @memcpy(dst_ptr.*.?[0..flen], url_ptr[start .. start + flen]);
    dst_ptr.*.?[flen] = 0;
    dst_len.* = @intCast(flen);
    return true;
}

pub fn crackUrlA(url: ?[*:0]const u8, url_len: u32, comps: ?*UrlComponentsA) i32 {
    const u = url orelse return 0;
    const c = comps orelse return 0;
    const slice = if (url_len == 0) u[0..lenA(u)] else u[0..url_len];
    const parsed = parseUrlSpans(slice) orelse return 0;
    c.nScheme = parsed.scheme_id;
    c.nPort = parsed.port;
    if (!fillUrlCompFieldA(u, parsed.scheme_start, parsed.scheme_len, &c.lpszScheme, &c.dwSchemeLength)) return 0;
    if (!fillUrlCompFieldA(u, parsed.host_start, parsed.host_len, &c.lpszHostName, &c.dwHostNameLength)) return 0;
    if (!fillUrlCompFieldA(u, parsed.user_start, parsed.user_len, &c.lpszUserName, &c.dwUserNameLength)) return 0;
    if (!fillUrlCompFieldA(u, parsed.pass_start, parsed.pass_len, &c.lpszPassword, &c.dwPasswordLength)) return 0;
    if (!fillUrlCompFieldA(u, parsed.path_start, parsed.path_len, &c.lpszUrlPath, &c.dwUrlPathLength)) return 0;
    if (!fillUrlCompFieldA(u, parsed.extra_start, parsed.extra_len, &c.lpszExtraInfo, &c.dwExtraInfoLength)) return 0;
    return 1;
}

pub fn crackUrlW(url: ?[*:0]const u16, url_len: u32, comps: ?*UrlComponentsW) i32 {
    const u = url orelse return 0;
    const c = comps orelse return 0;
    const wlen = if (url_len == 0) lenW(u) else url_len;
    var abuf: [1024]u8 = @splat(0);
    const alen = utf16ToAsciiBuf(u[0..@min(wlen, abuf.len - 1)], &abuf);
    const parsed = parseUrlSpans(abuf[0..alen]) orelse return 0;
    c.nScheme = parsed.scheme_id;
    c.nPort = parsed.port;
    if (!fillUrlCompFieldW(u, parsed.scheme_start, parsed.scheme_len, &c.lpszScheme, &c.dwSchemeLength)) return 0;
    if (!fillUrlCompFieldW(u, parsed.host_start, parsed.host_len, &c.lpszHostName, &c.dwHostNameLength)) return 0;
    if (!fillUrlCompFieldW(u, parsed.user_start, parsed.user_len, &c.lpszUserName, &c.dwUserNameLength)) return 0;
    if (!fillUrlCompFieldW(u, parsed.pass_start, parsed.pass_len, &c.lpszPassword, &c.dwPasswordLength)) return 0;
    if (!fillUrlCompFieldW(u, parsed.path_start, parsed.path_len, &c.lpszUrlPath, &c.dwUrlPathLength)) return 0;
    if (!fillUrlCompFieldW(u, parsed.extra_start, parsed.extra_len, &c.lpszExtraInfo, &c.dwExtraInfoLength)) return 0;
    return 1;
}

fn sliceFromCompA(ptr: ?[*]u8, flen: u32) []const u8 {
    const p = ptr orelse return "";
    if (flen != 0) return p[0..flen];
    return p[0..lenA(@ptrCast(p))];
}

pub fn createUrlA(comps: ?*const UrlComponentsA, out_buf: ?[*]u8, out_len: ?*u32) i32 {
    const c = comps orelse return 0;
    const lp = out_len orelse return 0;
    var tmp: [1024]u8 = @splat(0);
    var pos: usize = 0;

    const scheme = blk: {
        const s = sliceFromCompA(c.lpszScheme, c.dwSchemeLength);
        if (s.len > 0) break :blk s;
        break :blk switch (c.nScheme) {
            INTERNET_SCHEME_HTTPS => "https",
            INTERNET_SCHEME_FTP => "ftp",
            INTERNET_SCHEME_FILE => "file",
            else => "http",
        };
    };
    const host = sliceFromCompA(c.lpszHostName, c.dwHostNameLength);
    const user = sliceFromCompA(c.lpszUserName, c.dwUserNameLength);
    const pass = sliceFromCompA(c.lpszPassword, c.dwPasswordLength);
    const path = sliceFromCompA(c.lpszUrlPath, c.dwUrlPathLength);
    const extra = sliceFromCompA(c.lpszExtraInfo, c.dwExtraInfoLength);

    const append = struct {
        fn run(dst: []u8, p: *usize, s: []const u8) bool {
            if (p.* + s.len >= dst.len) return false;
            @memcpy(dst[p.* .. p.* + s.len], s);
            p.* += s.len;
            return true;
        }
    }.run;

    if (!append(&tmp, &pos, scheme)) return 0;
    if (!append(&tmp, &pos, "://")) return 0;
    if (user.len > 0) {
        if (!append(&tmp, &pos, user)) return 0;
        if (pass.len > 0) {
            if (!append(&tmp, &pos, ":")) return 0;
            if (!append(&tmp, &pos, pass)) return 0;
        }
        if (!append(&tmp, &pos, "@")) return 0;
    }
    if (!append(&tmp, &pos, host)) return 0;
    const def_port: u16 = if (eqlAsciiIgnoreCase(scheme, "https")) 443 else if (eqlAsciiIgnoreCase(scheme, "ftp")) 21 else 80;
    if (c.nPort != 0 and c.nPort != def_port) {
        var pbuf: [8]u8 = undefined;
        if (!append(&tmp, &pos, ":")) return 0;
        if (!append(&tmp, &pos, fmtU32(c.nPort, &pbuf))) return 0;
    }
    if (path.len > 0) {
        if (path[0] != '/') {
            if (!append(&tmp, &pos, "/")) return 0;
        }
        if (!append(&tmp, &pos, path)) return 0;
    }
    if (extra.len > 0) {
        if (!append(&tmp, &pos, extra)) return 0;
    }

    if (out_buf == null or lp.* <= pos) {
        lp.* = @intCast(pos + 1);
        return 0;
    }
    @memcpy(out_buf.?[0..pos], tmp[0..pos]);
    out_buf.?[pos] = 0;
    lp.* = @intCast(pos);
    return 1;
}

pub fn createUrlW(comps: ?*const UrlComponentsW, out_buf: ?[*]u16, out_len: ?*u32) i32 {
    const c = comps orelse return 0;
    const lp = out_len orelse return 0;
    var s_a: [32]u8 = @splat(0);
    var h_a: [256]u8 = @splat(0);
    var u_a: [64]u8 = @splat(0);
    var pw_a: [64]u8 = @splat(0);
    var pt_a: [512]u8 = @splat(0);
    var ex_a: [256]u8 = @splat(0);

    const conv = struct {
        fn f(w: ?[*]u16, wl: u32, dst: []u8) struct { p: ?[*]u8, l: u32 } {
            const ptr = w orelse return .{ .p = null, .l = 0 };
            const n = if (wl != 0) wl else @as(u32, @intCast(lenW(@ptrCast(ptr))));
            const al = utf16ToAsciiBuf(ptr[0..@min(n, dst.len - 1)], dst);
            return .{ .p = dst.ptr, .l = @intCast(al) };
        }
    }.f;

    const sc = conv(c.lpszScheme, c.dwSchemeLength, &s_a);
    const hc = conv(c.lpszHostName, c.dwHostNameLength, &h_a);
    const uc = conv(c.lpszUserName, c.dwUserNameLength, &u_a);
    const pwc = conv(c.lpszPassword, c.dwPasswordLength, &pw_a);
    const ptc = conv(c.lpszUrlPath, c.dwUrlPathLength, &pt_a);
    const exc = conv(c.lpszExtraInfo, c.dwExtraInfoLength, &ex_a);

    const ca = UrlComponentsA{
        .dwStructSize = @sizeOf(UrlComponentsA),
        .lpszScheme = sc.p,
        .dwSchemeLength = sc.l,
        .nScheme = c.nScheme,
        .lpszHostName = hc.p,
        .dwHostNameLength = hc.l,
        .nPort = c.nPort,
        .lpszUserName = uc.p,
        .dwUserNameLength = uc.l,
        .lpszPassword = pwc.p,
        .dwPasswordLength = pwc.l,
        .lpszUrlPath = ptc.p,
        .dwUrlPathLength = ptc.l,
        .lpszExtraInfo = exc.p,
        .dwExtraInfoLength = exc.l,
    };
    var abuf: [1024]u8 = @splat(0);
    var alen: u32 = abuf.len;
    if (createUrlA(&ca, &abuf, &alen) == 0) return 0;
    if (out_buf == null or lp.* <= alen) {
        lp.* = alen + 1;
        return 0;
    }
    _ = asciiToUtf16Buf(abuf[0..alen], out_buf.?[0..lp.*]);
    lp.* = alen;
    return 1;
}

// Unified HTTP Handle Table (used by both WinHTTP and WinINet)
pub const HttpHandleKind = enum(u8) {
    free = 0,
    session,
    connect,
    request,
    websocket,
};

const MAX_HTTP_HANDLES: usize = 64;
const HTTP_HANDLE_BASE: usize = 0x4800;

const HttpHandle = struct {
    kind: HttpHandleKind = .free,
    parent: usize = 0,
    port: u16 = 80,
    flags: u32 = 0,
    status_code: u32 = 200,
    resolve_timeout: i32 = 0,
    connect_timeout: i32 = 60000,
    send_timeout: i32 = 30000,
    receive_timeout: i32 = 30000,
    context: usize = 0,
    callback: usize = 0,
    response_ready: bool = false,
    user_agent: [128]u8 = @splat(0),
    host: [128]u8 = @splat(0),
    verb: [16]u8 = @splat(0),
    path: [256]u8 = @splat(0),
    req_headers: [512]u8 = @splat(0),
    req_headers_len: usize = 0,
    resp_body: [512]u8 = @splat(0),
    resp_body_len: usize = 0,
    resp_read_pos: usize = 0,
    ws_closed: bool = false,
    ws_close_status: u16 = 1000,
};

const MAX_COOKIES: usize = 32;
const CookieEntry = struct {
    in_use: bool = false,
    domain: [128]u8 = @splat(0),
    name: [64]u8 = @splat(0),
    value: [192]u8 = @splat(0),
};

var g_http_lock: SpinLock = .{};
var g_http_handles: [MAX_HTTP_HANDLES]HttpHandle = @splat(.{});
var g_cookies: [MAX_COOKIES]CookieEntry = @splat(.{});

fn httpSlot(h: usize) ?usize {
    if (h < HTTP_HANDLE_BASE) return null;
    const idx = h - HTTP_HANDLE_BASE;
    if (idx >= MAX_HTTP_HANDLES) return null;
    if (g_http_handles[idx].kind == .free) return null;
    return idx;
}

fn allocHttpHandleLocked(kind: HttpHandleKind) ?usize {
    for (0..MAX_HTTP_HANDLES) |i| {
        if (g_http_handles[i].kind == .free) {
            g_http_handles[i] = .{ .kind = kind };
            return i;
        }
    }
    return null;
}

pub fn httpOpenSession(agent: []const u8, flags: u32) usize {
    g_http_lock.lock();
    defer g_http_lock.unlock();
    const idx = allocHttpHandleLocked(.session) orelse return 0;
    _ = copyAsciiToBuf(if (agent.len > 0) agent else "VodkaHTTP/1.0", &g_http_handles[idx].user_agent);
    g_http_handles[idx].flags = flags;
    return HTTP_HANDLE_BASE + idx;
}

pub fn httpConnect(session: usize, host: []const u8, port: u16, flags: u32) usize {
    g_http_lock.lock();
    defer g_http_lock.unlock();
    if (httpSlot(session) == null) return 0;
    const idx = allocHttpHandleLocked(.connect) orelse return 0;
    g_http_handles[idx].parent = session;
    g_http_handles[idx].port = if (port != 0) port else 80;
    g_http_handles[idx].flags = flags;
    _ = copyAsciiToBuf(host, &g_http_handles[idx].host);
    return HTTP_HANDLE_BASE + idx;
}

pub fn httpOpenRequest(conn: usize, verb: []const u8, path: []const u8, flags: u32) usize {
    g_http_lock.lock();
    defer g_http_lock.unlock();
    if (httpSlot(conn) == null) return 0;
    const idx = allocHttpHandleLocked(.request) orelse return 0;
    g_http_handles[idx].parent = conn;
    g_http_handles[idx].flags = flags;
    _ = copyAsciiToBuf(if (verb.len > 0) verb else "GET", &g_http_handles[idx].verb);
    _ = copyAsciiToBuf(if (path.len > 0) path else "/", &g_http_handles[idx].path);
    return HTTP_HANDLE_BASE + idx;
}

pub fn httpAddHeaders(req: usize, headers: []const u8) i32 {
    g_http_lock.lock();
    defer g_http_lock.unlock();
    const idx = httpSlot(req) orelse return 0;
    var h = &g_http_handles[idx];
    const space = h.req_headers.len - 1 - h.req_headers_len;
    const n = @min(space, headers.len);
    @memcpy(h.req_headers[h.req_headers_len .. h.req_headers_len + n], headers[0..n]);
    h.req_headers_len += n;
    h.req_headers[h.req_headers_len] = 0;
    return 1;
}

pub fn httpSendRequest(req: usize, headers: []const u8, optional_body: []const u8) i32 {
    if (headers.len > 0) _ = httpAddHeaders(req, headers);
    g_http_lock.lock();
    defer g_http_lock.unlock();
    const idx = httpSlot(req) orelse return 0;
    var h = &g_http_handles[idx];
    h.status_code = 200;
    h.response_ready = true;
    h.resp_read_pos = 0;
    // Echo optional payload or keep clean empty 200 OK body
    const n = @min(optional_body.len, h.resp_body.len);
    if (n > 0) @memcpy(h.resp_body[0..n], optional_body[0..n]);
    h.resp_body_len = n;
    return 1;
}

pub fn httpReceiveResponse(req: usize) i32 {
    g_http_lock.lock();
    defer g_http_lock.unlock();
    const idx = httpSlot(req) orelse return 0;
    g_http_handles[idx].response_ready = true;
    return 1;
}

pub fn httpQueryHeaderInfo(req: usize, info_level: u32, buf: ?[*]u8, buf_len: ?*u32, is_wide: bool) i32 {
    const lp = buf_len orelse return 0;
    g_http_lock.lock();
    defer g_http_lock.unlock();
    const idx = httpSlot(req) orelse return 0;
    const h = &g_http_handles[idx];
    const query_id = info_level & 0xFFFF;
    const as_number = (info_level & 0x20000000) != 0;

    if (as_number) {
        const val: u32 = switch (query_id) {
            19 => h.status_code, // HTTP_QUERY_STATUS_CODE
            5 => @intCast(h.resp_body_len), // HTTP_QUERY_CONTENT_LENGTH
            else => 0,
        };
        if (buf == null or lp.* < 4) {
            lp.* = 4;
            return 0;
        }
        std.mem.writeInt(u32, buf.?[0..4], val, .little);
        lp.* = 4;
        return 1;
    }

    var text_buf: [256]u8 = @splat(0);
    const text: []const u8 = switch (query_id) {
        19 => fmtU32(h.status_code, &text_buf), // STATUS_CODE
        20 => "OK", // STATUS_TEXT
        5 => fmtU32(@intCast(h.resp_body_len), &text_buf), // CONTENT_LENGTH
        1 => "text/plain", // CONTENT_TYPE
        21, 22 => "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n\r\n", // RAW_HEADERS / CRLF
        else => "",
    };

    if (is_wide) {
        const needed: u32 = @intCast((text.len + 1) * 2);
        if (buf == null or lp.* < needed) {
            lp.* = needed;
            return 0;
        }
        const wdst: [*]u16 = @ptrCast(@alignCast(buf.?));
        _ = asciiToUtf16Buf(text, wdst[0 .. lp.* / 2]);
        lp.* = @intCast(text.len * 2);
    } else {
        const needed: u32 = @intCast(text.len + 1);
        if (buf == null or lp.* < needed) {
            lp.* = needed;
            return 0;
        }
        _ = copyAsciiToBuf(text, buf.?[0..lp.*]);
        lp.* = @intCast(text.len);
    }
    return 1;
}

pub fn httpQueryDataAvailable(req: usize, avail_out: ?*u32) i32 {
    g_http_lock.lock();
    defer g_http_lock.unlock();
    const idx = httpSlot(req) orelse return 0;
    const rem = g_http_handles[idx].resp_body_len - g_http_handles[idx].resp_read_pos;
    if (avail_out) |p| p.* = @intCast(rem);
    return 1;
}

pub fn httpReadData(req: usize, buf: ?[*]u8, to_read: u32, read_out: ?*u32) i32 {
    g_http_lock.lock();
    defer g_http_lock.unlock();
    const idx = httpSlot(req) orelse return 0;
    var h = &g_http_handles[idx];
    const rem = h.resp_body_len - h.resp_read_pos;
    const n = @min(rem, @as(usize, to_read));
    if (n > 0 and buf != null) {
        @memcpy(buf.?[0..n], h.resp_body[h.resp_read_pos .. h.resp_read_pos + n]);
        h.resp_read_pos += n;
    }
    if (read_out) |p| p.* = @intCast(n);
    return 1;
}

pub fn httpWriteData(req: usize, data: ?[*]const u8, to_write: u32, written_out: ?*u32) i32 {
    g_http_lock.lock();
    defer g_http_lock.unlock();
    const idx = httpSlot(req) orelse return 0;
    var h = &g_http_handles[idx];
    const space = h.resp_body.len - h.resp_body_len;
    const n = @min(space, @as(usize, to_write));
    if (n > 0 and data != null) {
        @memcpy(h.resp_body[h.resp_body_len .. h.resp_body_len + n], data.?[0..n]);
        h.resp_body_len += n;
    }
    if (written_out) |p| p.* = to_write;
    return 1;
}

pub fn httpCloseHandle(h: usize) i32 {
    g_http_lock.lock();
    defer g_http_lock.unlock();
    const idx = httpSlot(h) orelse return 0;
    g_http_handles[idx] = .{};
    return 1;
}

pub fn httpSetTimeouts(h: usize, resolve: i32, connect: i32, send_t: i32, recv_t: i32) i32 {
    g_http_lock.lock();
    defer g_http_lock.unlock();
    const idx = httpSlot(h) orelse return 0;
    g_http_handles[idx].resolve_timeout = resolve;
    g_http_handles[idx].connect_timeout = connect;
    g_http_handles[idx].send_timeout = send_t;
    g_http_handles[idx].receive_timeout = recv_t;
    return 1;
}

pub fn httpSetOption(h: usize, opt: u32, buf: ?*const anyopaque, len: u32) i32 {
    g_http_lock.lock();
    defer g_http_lock.unlock();
    if (h != 0) {
        const idx = httpSlot(h) orelse return 0;
        if (opt == 45 and buf != null and len >= @sizeOf(usize)) { // CONTEXT_VALUE
            g_http_handles[idx].context = @as(*const usize, @ptrCast(@alignCast(buf.?))).*;
        }
    }
    return 1;
}

pub fn httpQueryOption(h: usize, opt: u32, buf: ?[*]u8, len_ptr: ?*u32) i32 {
    const lp = len_ptr orelse return 0;
    g_http_lock.lock();
    defer g_http_lock.unlock();
    if (h != 0) {
        const idx = httpSlot(h) orelse return 0;
        if (opt == 9) { // HANDLE_TYPE
            if (buf == null or lp.* < 4) {
                lp.* = 4;
                return 0;
            }
            const t: u32 = switch (g_http_handles[idx].kind) {
                .session => 1,
                .connect => 2,
                .request => 3,
                else => 0,
            };
            std.mem.writeInt(u32, buf.?[0..4], t, .little);
            lp.* = 4;
            return 1;
        }
        if (opt == 45) { // CONTEXT_VALUE
            if (buf == null or lp.* < @sizeOf(usize)) {
                lp.* = @sizeOf(usize);
                return 0;
            }
            const dst: *usize = @ptrCast(@alignCast(buf.?));
            dst.* = g_http_handles[idx].context;
            lp.* = @sizeOf(usize);
            return 1;
        }
    }
    if (buf != null and lp.* >= 4) {
        std.mem.writeInt(u32, buf.?[0..4], 0, .little);
        lp.* = 4;
        return 1;
    }
    lp.* = 4;
    return 0;
}

pub fn httpSetStatusCallback(h: usize, cb: usize) usize {
    g_http_lock.lock();
    defer g_http_lock.unlock();
    const idx = httpSlot(h) orelse return std.math.maxInt(usize);
    const prev = g_http_handles[idx].callback;
    g_http_handles[idx].callback = cb;
    return prev;
}

pub fn httpWebSocketUpgrade(req: usize, context: usize) usize {
    g_http_lock.lock();
    defer g_http_lock.unlock();
    if (httpSlot(req) == null) return 0;
    const idx = allocHttpHandleLocked(.websocket) orelse return 0;
    g_http_handles[idx].parent = req;
    g_http_handles[idx].context = context;
    return HTTP_HANDLE_BASE + idx;
}

pub fn httpWebSocketSend(ws: usize, data: ?[*]const u8, len: u32) u32 {
    g_http_lock.lock();
    defer g_http_lock.unlock();
    const idx = httpSlot(ws) orelse return ERROR_INVALID_HANDLE;
    if (g_http_handles[idx].ws_closed) return ERROR_INTERNET_INCORRECT_HANDLE_STATE;
    const n = @min(g_http_handles[idx].resp_body.len - g_http_handles[idx].resp_body_len, @as(usize, len));
    if (n > 0 and data != null) {
        @memcpy(g_http_handles[idx].resp_body[g_http_handles[idx].resp_body_len .. g_http_handles[idx].resp_body_len + n], data.?[0..n]);
        g_http_handles[idx].resp_body_len += n;
    }
    return ERROR_SUCCESS;
}

pub fn httpWebSocketReceive(ws: usize, buf: ?[*]u8, len: u32, read_out: ?*u32, buf_type: ?*u32) u32 {
    g_http_lock.lock();
    defer g_http_lock.unlock();
    const idx = httpSlot(ws) orelse return ERROR_INVALID_HANDLE;
    var h = &g_http_handles[idx];
    const rem = h.resp_body_len - h.resp_read_pos;
    const n = @min(rem, @as(usize, len));
    if (n > 0 and buf != null) {
        @memcpy(buf.?[0..n], h.resp_body[h.resp_read_pos .. h.resp_read_pos + n]);
        h.resp_read_pos += n;
    }
    if (read_out) |p| p.* = @intCast(n);
    if (buf_type) |p| p.* = if (n == 0 and h.ws_closed) 4 else 2; // CLOSE or UTF8_MESSAGE
    return ERROR_SUCCESS;
}

pub fn httpWebSocketClose(ws: usize, status: u16) u32 {
    g_http_lock.lock();
    defer g_http_lock.unlock();
    const idx = httpSlot(ws) orelse return ERROR_INVALID_HANDLE;
    g_http_handles[idx].ws_closed = true;
    g_http_handles[idx].ws_close_status = status;
    return ERROR_SUCCESS;
}

// WinINet Cookie Jar
fn extractDomainFromUrl(url: []const u8) []const u8 {
    if (parseUrlSpans(url)) |sp| {
        if (sp.host_len > 0) return url[sp.host_start .. sp.host_start + sp.host_len];
    }
    return url;
}

pub fn internetSetCookie(url: []const u8, name_opt: []const u8, data: []const u8) i32 {
    if (url.len == 0 or data.len == 0) return 0;
    const domain = extractDomainFromUrl(url);
    var cname = name_opt;
    var cval = data;
    // Strip attributes after ';'
    if (std.mem.indexOfScalar(u8, cval, ';')) |semi| {
        cval = std.mem.trim(u8, cval[0..semi], " \t");
    }
    if (cname.len == 0) {
        if (std.mem.indexOfScalar(u8, cval, '=')) |eq| {
            cname = std.mem.trim(u8, cval[0..eq], " \t");
            cval = std.mem.trim(u8, cval[eq + 1 ..], " \t");
        } else {
            cname = "cookie";
        }
    }
    g_http_lock.lock();
    defer g_http_lock.unlock();
    var free_idx: ?usize = null;
    for (0..MAX_COOKIES) |i| {
        if (g_cookies[i].in_use) {
            const ed = g_cookies[i].domain[0..lenA(@ptrCast(&g_cookies[i].domain))];
            const en = g_cookies[i].name[0..lenA(@ptrCast(&g_cookies[i].name))];
            if (eqlAsciiIgnoreCase(ed, domain) and std.mem.eql(u8, en, cname)) {
                _ = copyAsciiToBuf(cval, &g_cookies[i].value);
                return 1;
            }
        } else if (free_idx == null) {
            free_idx = i;
        }
    }
    if (free_idx) |idx| {
        g_cookies[idx] = .{ .in_use = true };
        _ = copyAsciiToBuf(domain, &g_cookies[idx].domain);
        _ = copyAsciiToBuf(cname, &g_cookies[idx].name);
        _ = copyAsciiToBuf(cval, &g_cookies[idx].value);
        return 1;
    }
    return 0;
}

pub fn internetGetCookie(url: []const u8, name_opt: []const u8, out_buf: []u8) ?usize {
    const domain = extractDomainFromUrl(url);
    g_http_lock.lock();
    defer g_http_lock.unlock();
    var pos: usize = 0;
    var found: usize = 0;
    for (g_cookies) |c| {
        if (!c.in_use) continue;
        const ed = c.domain[0..lenA(@ptrCast(&c.domain))];
        if (!eqlAsciiIgnoreCase(ed, domain)) continue;
        const en = c.name[0..lenA(@ptrCast(&c.name))];
        if (name_opt.len > 0 and !std.mem.eql(u8, en, name_opt)) continue;
        const ev = c.value[0..lenA(@ptrCast(&c.value))];
        if (found > 0) {
            if (pos + 2 < out_buf.len) {
                out_buf[pos] = ';';
                out_buf[pos + 1] = ' ';
                pos += 2;
            }
        }
        const need = en.len + 1 + ev.len;
        if (pos + need < out_buf.len) {
            @memcpy(out_buf[pos .. pos + en.len], en);
            pos += en.len;
            out_buf[pos] = '=';
            pos += 1;
            @memcpy(out_buf[pos .. pos + ev.len], ev);
            pos += ev.len;
        }
        found += 1;
    }
    if (found == 0) return null;
    if (pos < out_buf.len) out_buf[pos] = 0;
    return pos;
}

// URLMon MIME Sniffer
pub fn sniffMimeType(url_opt: []const u8, data: []const u8) []const u8 {
    if (data.len >= 8 and std.mem.eql(u8, data[0..8], "\x89PNG\r\n\x1a\n")) return "image/png";
    if (data.len >= 3 and data[0] == 0xFF and data[1] == 0xD8 and data[2] == 0xFF) return "image/jpeg";
    if (data.len >= 6 and (std.mem.eql(u8, data[0..6], "GIF87a") or std.mem.eql(u8, data[0..6], "GIF89a"))) return "image/gif";
    if (data.len >= 4 and std.mem.eql(u8, data[0..4], "%PDF")) return "application/pdf";
    if (data.len >= 4 and std.mem.eql(u8, data[0..4], "PK\x03\x04")) return "application/zip";
    if (data.len >= 5 and (startsWithAsciiIgnoreCase(data, "<!doc") or startsWithAsciiIgnoreCase(data, "<html"))) return "text/html";
    if (data.len >= 5 and startsWithAsciiIgnoreCase(data, "<?xml")) return "text/xml";

    if (url_opt.len > 0) {
        if (std.mem.lastIndexOfScalar(u8, url_opt, '.')) |dot| {
            const ext = url_opt[dot + 1 ..];
            if (eqlAsciiIgnoreCase(ext, "html") or eqlAsciiIgnoreCase(ext, "htm")) return "text/html";
            if (eqlAsciiIgnoreCase(ext, "css")) return "text/css";
            if (eqlAsciiIgnoreCase(ext, "js")) return "application/javascript";
            if (eqlAsciiIgnoreCase(ext, "json")) return "application/json";
            if (eqlAsciiIgnoreCase(ext, "xml")) return "text/xml";
            if (eqlAsciiIgnoreCase(ext, "png")) return "image/png";
            if (eqlAsciiIgnoreCase(ext, "jpg") or eqlAsciiIgnoreCase(ext, "jpeg")) return "image/jpeg";
            if (eqlAsciiIgnoreCase(ext, "gif")) return "image/gif";
            if (eqlAsciiIgnoreCase(ext, "pdf")) return "application/pdf";
            if (eqlAsciiIgnoreCase(ext, "txt")) return "text/plain";
        }
    }
    if (data.len > 0) {
        var ascii_only = true;
        for (data[0..@min(data.len, 64)]) |b| {
            if (b == 0 or (b < 0x09) or (b > 0x0D and b < 0x20)) {
                ascii_only = false;
                break;
            }
        }
        if (ascii_only) return "text/plain";
    }
    return "application/octet-stream";
}

// HTTP.sys Server Session / URL Group / Request Queue Table
const MAX_HTTPAPI_SESSIONS: usize = 16;
const MAX_HTTPAPI_GROUPS: usize = 16;
const MAX_HTTPAPI_QUEUES: usize = 16;

const HttpUrlGroup = struct {
    in_use: bool = false,
    session_id: u64 = 0,
    url_count: u32 = 0,
    last_url: [128]u8 = @splat(0),
};

var g_httpapi_lock: SpinLock = .{};
var g_httpapi_init: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
var g_httpapi_sessions: [MAX_HTTPAPI_SESSIONS]bool = @splat(false);
var g_httpapi_groups: [MAX_HTTPAPI_GROUPS]HttpUrlGroup = @splat(.{});
var g_httpapi_queues: [MAX_HTTPAPI_QUEUES]bool = @splat(false);

pub fn httpApiInitialize() u32 {
    _ = g_httpapi_init.fetchAdd(1, .acq_rel);
    return ERROR_SUCCESS;
}

pub fn httpApiTerminate() u32 {
    if (g_httpapi_init.load(.acquire) > 0) {
        _ = g_httpapi_init.fetchSub(1, .acq_rel);
    }
    return ERROR_SUCCESS;
}

pub fn httpApiCreateServerSession(id_out: ?*u64) u32 {
    const out = id_out orelse return ERROR_INVALID_PARAMETER;
    g_httpapi_lock.lock();
    defer g_httpapi_lock.unlock();
    for (0..MAX_HTTPAPI_SESSIONS) |i| {
        if (!g_httpapi_sessions[i]) {
            g_httpapi_sessions[i] = true;
            out.* = 0x5000 + @as(u64, i);
            return ERROR_SUCCESS;
        }
    }
    return ERROR_NOT_ENOUGH_MEMORY;
}

pub fn httpApiCloseServerSession(id: u64) u32 {
    if (id < 0x5000 or id >= 0x5000 + MAX_HTTPAPI_SESSIONS) return ERROR_INVALID_PARAMETER;
    g_httpapi_lock.lock();
    defer g_httpapi_lock.unlock();
    const idx: usize = @intCast(id - 0x5000);
    if (!g_httpapi_sessions[idx]) return ERROR_INVALID_PARAMETER;
    g_httpapi_sessions[idx] = false;
    return ERROR_SUCCESS;
}

pub fn httpApiCreateUrlGroup(session_id: u64, group_out: ?*u64) u32 {
    const out = group_out orelse return ERROR_INVALID_PARAMETER;
    if (session_id < 0x5000 or session_id >= 0x5000 + MAX_HTTPAPI_SESSIONS) return ERROR_INVALID_PARAMETER;
    g_httpapi_lock.lock();
    defer g_httpapi_lock.unlock();
    if (!g_httpapi_sessions[@intCast(session_id - 0x5000)]) return ERROR_INVALID_PARAMETER;
    for (0..MAX_HTTPAPI_GROUPS) |i| {
        if (!g_httpapi_groups[i].in_use) {
            g_httpapi_groups[i] = .{ .in_use = true, .session_id = session_id };
            out.* = 0x6000 + @as(u64, i);
            return ERROR_SUCCESS;
        }
    }
    return ERROR_NOT_ENOUGH_MEMORY;
}

pub fn httpApiCloseUrlGroup(group_id: u64) u32 {
    if (group_id < 0x6000 or group_id >= 0x6000 + MAX_HTTPAPI_GROUPS) return ERROR_INVALID_PARAMETER;
    g_httpapi_lock.lock();
    defer g_httpapi_lock.unlock();
    const idx: usize = @intCast(group_id - 0x6000);
    if (!g_httpapi_groups[idx].in_use) return ERROR_INVALID_PARAMETER;
    g_httpapi_groups[idx] = .{};
    return ERROR_SUCCESS;
}

pub fn httpApiAddUrlToGroup(group_id: u64, url_w: ?[*:0]const u16) u32 {
    const u = url_w orelse return ERROR_INVALID_PARAMETER;
    if (group_id < 0x6000 or group_id >= 0x6000 + MAX_HTTPAPI_GROUPS) return ERROR_INVALID_PARAMETER;
    g_httpapi_lock.lock();
    defer g_httpapi_lock.unlock();
    const idx: usize = @intCast(group_id - 0x6000);
    if (!g_httpapi_groups[idx].in_use) return ERROR_INVALID_PARAMETER;
    _ = utf16ToAsciiBuf(u[0..lenW(u)], &g_httpapi_groups[idx].last_url);
    g_httpapi_groups[idx].url_count += 1;
    return ERROR_SUCCESS;
}

pub fn httpApiRemoveUrlFromGroup(group_id: u64) u32 {
    if (group_id < 0x6000 or group_id >= 0x6000 + MAX_HTTPAPI_GROUPS) return ERROR_INVALID_PARAMETER;
    g_httpapi_lock.lock();
    defer g_httpapi_lock.unlock();
    const idx: usize = @intCast(group_id - 0x6000);
    if (!g_httpapi_groups[idx].in_use) return ERROR_INVALID_PARAMETER;
    if (g_httpapi_groups[idx].url_count > 0) g_httpapi_groups[idx].url_count -= 1;
    return ERROR_SUCCESS;
}

pub fn httpApiCreateRequestQueue(handle_out: ?*usize) u32 {
    const out = handle_out orelse return ERROR_INVALID_PARAMETER;
    g_httpapi_lock.lock();
    defer g_httpapi_lock.unlock();
    for (0..MAX_HTTPAPI_QUEUES) |i| {
        if (!g_httpapi_queues[i]) {
            g_httpapi_queues[i] = true;
            out.* = 0x7000 + i;
            return ERROR_SUCCESS;
        }
    }
    return ERROR_NOT_ENOUGH_MEMORY;
}

pub fn httpApiCloseRequestQueue(handle: usize) u32 {
    if (handle < 0x7000 or handle >= 0x7000 + MAX_HTTPAPI_QUEUES) return ERROR_INVALID_HANDLE;
    g_httpapi_lock.lock();
    defer g_httpapi_lock.unlock();
    const idx = handle - 0x7000;
    if (!g_httpapi_queues[idx]) return ERROR_INVALID_HANDLE;
    g_httpapi_queues[idx] = false;
    return ERROR_SUCCESS;
}

// ============================================================================
// 5. NetAPI Slab Allocator, NetInfo, MPR, RAS, WLDAP32 & DirectPlay
// ============================================================================

const MAX_NETAPI_BUFS: usize = 64;
const NETAPI_BUF_CAP: usize = 2048;

const NetApiSlab = struct {
    in_use: bool = false,
    req_size: u32 = 0,
    data: [NETAPI_BUF_CAP]u8 align(16) = @splat(0),
};

var g_netapi_lock: SpinLock = .{};
var g_netapi_slabs: [MAX_NETAPI_BUFS]NetApiSlab = @splat(.{});

pub fn netApiBufferAllocate(byte_count: u32, buf_out: ?*?*anyopaque) u32 {
    const out = buf_out orelse return ERROR_INVALID_PARAMETER;
    out.* = null;
    if (byte_count > NETAPI_BUF_CAP) return ERROR_NOT_ENOUGH_MEMORY;
    g_netapi_lock.lock();
    defer g_netapi_lock.unlock();
    for (0..MAX_NETAPI_BUFS) |i| {
        if (!g_netapi_slabs[i].in_use) {
            g_netapi_slabs[i].in_use = true;
            g_netapi_slabs[i].req_size = byte_count;
            @memset(g_netapi_slabs[i].data[0..byte_count], 0);
            out.* = @ptrCast(&g_netapi_slabs[i].data);
            return ERROR_SUCCESS;
        }
    }
    return ERROR_NOT_ENOUGH_MEMORY;
}

pub fn netApiBufferFree(buf: ?*anyopaque) u32 {
    const p = buf orelse return ERROR_SUCCESS;
    const addr = @intFromPtr(p);
    g_netapi_lock.lock();
    defer g_netapi_lock.unlock();
    for (0..MAX_NETAPI_BUFS) |i| {
        if (@intFromPtr(&g_netapi_slabs[i].data) == addr) {
            g_netapi_slabs[i].in_use = false;
            g_netapi_slabs[i].req_size = 0;
            return ERROR_SUCCESS;
        }
    }
    return ERROR_INVALID_PARAMETER;
}

pub fn netApiBufferSize(buf: ?*anyopaque, size_out: ?*u32) u32 {
    const out = size_out orelse return ERROR_INVALID_PARAMETER;
    const p = buf orelse return ERROR_INVALID_PARAMETER;
    const addr = @intFromPtr(p);
    g_netapi_lock.lock();
    defer g_netapi_lock.unlock();
    for (0..MAX_NETAPI_BUFS) |i| {
        if (g_netapi_slabs[i].in_use and @intFromPtr(&g_netapi_slabs[i].data) == addr) {
            out.* = g_netapi_slabs[i].req_size;
            return ERROR_SUCCESS;
        }
    }
    return ERROR_INVALID_PARAMETER;
}

pub fn netApiBufferReallocate(old_buf: ?*anyopaque, new_size: u32, buf_out: ?*?*anyopaque) u32 {
    const out = buf_out orelse return ERROR_INVALID_PARAMETER;
    if (old_buf == null) return netApiBufferAllocate(new_size, out);
    if (new_size > NETAPI_BUF_CAP) return ERROR_NOT_ENOUGH_MEMORY;
    const addr = @intFromPtr(old_buf.?);
    g_netapi_lock.lock();
    defer g_netapi_lock.unlock();
    for (0..MAX_NETAPI_BUFS) |i| {
        if (g_netapi_slabs[i].in_use and @intFromPtr(&g_netapi_slabs[i].data) == addr) {
            if (new_size > g_netapi_slabs[i].req_size) {
                @memset(g_netapi_slabs[i].data[g_netapi_slabs[i].req_size..new_size], 0);
            }
            g_netapi_slabs[i].req_size = new_size;
            out.* = old_buf;
            return ERROR_SUCCESS;
        }
    }
    return ERROR_INVALID_PARAMETER;
}

pub const WkstaInfo100 = extern struct {
    wki100_platform_id: u32,
    wki100_computername: ?[*:0]u16,
    wki100_langroup: ?[*:0]u16,
    wki100_ver_major: u32,
    wki100_ver_minor: u32,
};

pub const WkstaUserInfo0 = extern struct {
    wkui0_username: ?[*:0]u16,
};

pub const WkstaUserInfo1 = extern struct {
    wkui1_username: ?[*:0]u16,
    wkui1_logon_domain: ?[*:0]u16,
    wkui1_oth_domains: ?[*:0]u16,
    wkui1_logon_server: ?[*:0]u16,
};

pub const UserInfo0 = extern struct {
    usri0_name: ?[*:0]u16,
};

pub const UserInfo1 = extern struct {
    usri1_name: ?[*:0]u16,
    usri1_password: ?[*:0]u16,
    usri1_password_age: u32,
    usri1_priv: u32,
    usri1_home_dir: ?[*:0]u16,
    usri1_comment: ?[*:0]u16,
    usri1_flags: u32,
    usri1_script_path: ?[*:0]u16,
};

pub const ServerInfo100 = extern struct {
    sv100_platform_id: u32,
    sv100_name: ?[*:0]u16,
};

pub const ServerInfo101 = extern struct {
    sv101_platform_id: u32,
    sv101_name: ?[*:0]u16,
    sv101_version_major: u32,
    sv101_version_minor: u32,
    sv101_type: u32,
    sv101_comment: ?[*:0]u16,
};

pub const ShareInfo1 = extern struct {
    shi1_netname: ?[*:0]u16,
    shi1_type: u32,
    shi1_remark: ?[*:0]u16,
};

fn placeUtf16InSlab(base: [*]u8, offset: *usize, s: []const u8) [*:0]u16 {
    const aligned = (offset.* + 1) & ~@as(usize, 1);
    const wptr: [*]u16 = @ptrCast(@alignCast(base + aligned));
    _ = asciiToUtf16Buf(s, wptr[0 .. s.len + 1]);
    offset.* = aligned + (s.len + 1) * 2;
    return @ptrCast(wptr);
}

pub fn netWkstaGetInfo(level: u32, buf_out: ?*?*anyopaque) u32 {
    const out = buf_out orelse return ERROR_INVALID_PARAMETER;
    if (level != 100 and level != 101 and level != 102) return ERROR_INVALID_LEVEL;
    var raw: ?*anyopaque = null;
    const rc = netApiBufferAllocate(256, &raw);
    if (rc != ERROR_SUCCESS) return rc;
    const base: [*]u8 = @ptrCast(raw.?);
    const info: *WkstaInfo100 = @ptrCast(@alignCast(base));
    var off: usize = 64;
    info.wki100_platform_id = 500; // PLATFORM_ID_NT
    info.wki100_computername = placeUtf16InSlab(base, &off, "VODKA-HOST");
    info.wki100_langroup = placeUtf16InSlab(base, &off, "WORKGROUP");
    info.wki100_ver_major = 10;
    info.wki100_ver_minor = 0;
    out.* = raw;
    return ERROR_SUCCESS;
}

pub fn netWkstaUserGetInfo(level: u32, buf_out: ?*?*anyopaque) u32 {
    const out = buf_out orelse return ERROR_INVALID_PARAMETER;
    if (level != 0 and level != 1) return ERROR_INVALID_LEVEL;
    var raw: ?*anyopaque = null;
    const rc = netApiBufferAllocate(256, &raw);
    if (rc != ERROR_SUCCESS) return rc;
    const base: [*]u8 = @ptrCast(raw.?);
    var off: usize = 64;
    if (level == 0) {
        const info: *WkstaUserInfo0 = @ptrCast(@alignCast(base));
        info.wkui0_username = placeUtf16InSlab(base, &off, "vodka");
    } else {
        const info: *WkstaUserInfo1 = @ptrCast(@alignCast(base));
        info.wkui1_username = placeUtf16InSlab(base, &off, "vodka");
        info.wkui1_logon_domain = placeUtf16InSlab(base, &off, "VODKA-HOST");
        info.wkui1_oth_domains = placeUtf16InSlab(base, &off, "");
        info.wkui1_logon_server = placeUtf16InSlab(base, &off, "VODKA-HOST");
    }
    out.* = raw;
    return ERROR_SUCCESS;
}

pub fn netUserGetInfo(username: ?[*:0]const u16, level: u32, buf_out: ?*?*anyopaque) u32 {
    const out = buf_out orelse return ERROR_INVALID_PARAMETER;
    if (level != 0 and level != 1 and level != 2 and level != 3 and level != 10 and level != 11 and level != 20) {
        return ERROR_INVALID_LEVEL;
    }
    var raw: ?*anyopaque = null;
    const rc = netApiBufferAllocate(384, &raw);
    if (rc != ERROR_SUCCESS) return rc;
    const base: [*]u8 = @ptrCast(raw.?);
    var uname_a: [64]u8 = @splat(0);
    const uname: []const u8 = if (username) |u| blk: {
        const n = utf16ToAsciiBuf(u[0..lenW(u)], &uname_a);
        break :blk if (n > 0) uname_a[0..n] else "vodka";
    } else "vodka";
    var off: usize = 128;
    const name_w = placeUtf16InSlab(base, &off, uname);
    if (level == 0) {
        const info: *UserInfo0 = @ptrCast(@alignCast(base));
        info.usri0_name = name_w;
    } else {
        const info: *UserInfo1 = @ptrCast(@alignCast(base));
        info.usri1_name = name_w;
        info.usri1_password = null;
        info.usri1_password_age = 0;
        info.usri1_priv = 2; // USER_PRIV_ADMIN
        info.usri1_home_dir = placeUtf16InSlab(base, &off, "C:\\Users\\vodka");
        info.usri1_comment = placeUtf16InSlab(base, &off, "Vodka Local Account");
        info.usri1_flags = 0x0201; // UF_SCRIPT | UF_NORMAL_ACCOUNT
        info.usri1_script_path = placeUtf16InSlab(base, &off, "");
    }
    out.* = raw;
    return ERROR_SUCCESS;
}

pub fn netServerGetInfo(level: u32, buf_out: ?*?*anyopaque) u32 {
    const out = buf_out orelse return ERROR_INVALID_PARAMETER;
    if (level != 100 and level != 101 and level != 102) return ERROR_INVALID_LEVEL;
    var raw: ?*anyopaque = null;
    const rc = netApiBufferAllocate(256, &raw);
    if (rc != ERROR_SUCCESS) return rc;
    const base: [*]u8 = @ptrCast(raw.?);
    var off: usize = 64;
    if (level == 100) {
        const info: *ServerInfo100 = @ptrCast(@alignCast(base));
        info.sv100_platform_id = 500;
        info.sv100_name = placeUtf16InSlab(base, &off, "VODKA-HOST");
    } else {
        const info: *ServerInfo101 = @ptrCast(@alignCast(base));
        info.sv101_platform_id = 500;
        info.sv101_name = placeUtf16InSlab(base, &off, "VODKA-HOST");
        info.sv101_version_major = 10;
        info.sv101_version_minor = 0;
        info.sv101_type = 0x00001003; // SV_TYPE_WORKSTATION | SV_TYPE_SERVER | SV_TYPE_NT
        info.sv101_comment = placeUtf16InSlab(base, &off, "Vodka Workstation");
    }
    out.* = raw;
    return ERROR_SUCCESS;
}

pub fn netShareEnum(level: u32, buf_out: ?*?*anyopaque, entries_read: ?*u32, total_entries: ?*u32) u32 {
    const out = buf_out orelse return ERROR_INVALID_PARAMETER;
    if (level != 0 and level != 1 and level != 2) return ERROR_INVALID_LEVEL;
    var raw: ?*anyopaque = null;
    const rc = netApiBufferAllocate(256, &raw);
    if (rc != ERROR_SUCCESS) return rc;
    const base: [*]u8 = @ptrCast(raw.?);
    var off: usize = 96;
    const info: *ShareInfo1 = @ptrCast(@alignCast(base));
    info.shi1_netname = placeUtf16InSlab(base, &off, "IPC$");
    info.shi1_type = 0x80000003; // STYPE_IPC | STYPE_SPECIAL
    info.shi1_remark = placeUtf16InSlab(base, &off, "Remote IPC");
    out.* = raw;
    if (entries_read) |p| p.* = 1;
    if (total_entries) |p| p.* = 1;
    return ERROR_SUCCESS;
}

pub fn netGetJoinInformation(name_out: ?*?[*:0]u16, status_out: ?*u32) u32 {
    const no = name_out orelse return ERROR_INVALID_PARAMETER;
    const so = status_out orelse return ERROR_INVALID_PARAMETER;
    var raw: ?*anyopaque = null;
    const rc = netApiBufferAllocate(64, &raw);
    if (rc != ERROR_SUCCESS) return rc;
    const wptr: [*]u16 = @ptrCast(@alignCast(raw.?));
    _ = asciiToUtf16Buf("WORKGROUP", wptr[0..32]);
    no.* = @ptrCast(wptr);
    so.* = 2; // NetSetupWorkgroupName
    return ERROR_SUCCESS;
}

// MPR Connection Table
const MAX_WNET_CONNS: usize = 16;
const WNetConn = struct {
    in_use: bool = false,
    local_name: [32]u8 = @splat(0),
    remote_name: [256]u8 = @splat(0),
};
var g_wnet_lock: SpinLock = .{};
var g_wnet_conns: [MAX_WNET_CONNS]WNetConn = @splat(.{});

pub fn wnetAddConnection(local: []const u8, remote: []const u8) u32 {
    if (remote.len == 0) return ERROR_BAD_NET_NAME;
    g_wnet_lock.lock();
    defer g_wnet_lock.unlock();
    var free_idx: ?usize = null;
    for (0..MAX_WNET_CONNS) |i| {
        if (g_wnet_conns[i].in_use) {
            if (local.len > 0 and eqlAsciiIgnoreCase(g_wnet_conns[i].local_name[0..lenA(@ptrCast(&g_wnet_conns[i].local_name))], local)) {
                _ = copyAsciiToBuf(remote, &g_wnet_conns[i].remote_name);
                return ERROR_SUCCESS;
            }
        } else if (free_idx == null) {
            free_idx = i;
        }
    }
    if (free_idx) |idx| {
        g_wnet_conns[idx] = .{ .in_use = true };
        _ = copyAsciiToBuf(local, &g_wnet_conns[idx].local_name);
        _ = copyAsciiToBuf(remote, &g_wnet_conns[idx].remote_name);
        return ERROR_SUCCESS;
    }
    return ERROR_NOT_ENOUGH_MEMORY;
}

pub fn wnetCancelConnection(name: []const u8) u32 {
    g_wnet_lock.lock();
    defer g_wnet_lock.unlock();
    for (0..MAX_WNET_CONNS) |i| {
        if (!g_wnet_conns[i].in_use) continue;
        const ln = g_wnet_conns[i].local_name[0..lenA(@ptrCast(&g_wnet_conns[i].local_name))];
        const rn = g_wnet_conns[i].remote_name[0..lenA(@ptrCast(&g_wnet_conns[i].remote_name))];
        if (eqlAsciiIgnoreCase(ln, name) or eqlAsciiIgnoreCase(rn, name)) {
            g_wnet_conns[i] = .{};
            return ERROR_SUCCESS;
        }
    }
    return ERROR_NOT_CONNECTED;
}

pub fn wnetGetConnection(local: []const u8, out_buf: []u8) ?usize {
    g_wnet_lock.lock();
    defer g_wnet_lock.unlock();
    for (g_wnet_conns) |c| {
        if (!c.in_use) continue;
        const ln = c.local_name[0..lenA(@ptrCast(&c.local_name))];
        if (eqlAsciiIgnoreCase(ln, local)) {
            const rn = c.remote_name[0..lenA(@ptrCast(&c.remote_name))];
            if (out_buf.len <= rn.len) return rn.len + 1;
            _ = copyAsciiToBuf(rn, out_buf);
            return rn.len;
        }
    }
    return null;
}

// LDAP Handle Table
const MAX_LDAP_CONNS: usize = 16;
pub const LdapSession = extern struct {
    in_use: u32 = 0,
    port: u32 = 389,
    protocol_version: u32 = 3,
    is_ssl: u32 = 0,
    is_bound: u32 = 0,
    last_error: u32 = 0,
    host: [128]u8 = @splat(0),
    bind_dn: [128]u8 = @splat(0),
};

var g_ldap_lock: SpinLock = .{};
var g_ldap_sessions: [MAX_LDAP_CONNS]LdapSession = @splat(.{});
var g_ldap_last_error: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);

pub fn ldapAllocSession(host: []const u8, port: u32, is_ssl: bool) ?*LdapSession {
    g_ldap_lock.lock();
    defer g_ldap_lock.unlock();
    for (0..MAX_LDAP_CONNS) |i| {
        if (g_ldap_sessions[i].in_use == 0) {
            g_ldap_sessions[i] = .{
                .in_use = 1,
                .port = if (port != 0) port else (if (is_ssl) 636 else 389),
                .protocol_version = 3,
                .is_ssl = if (is_ssl) 1 else 0,
                .is_bound = 0,
                .last_error = 0,
            };
            _ = copyAsciiToBuf(if (host.len > 0) host else "localhost", &g_ldap_sessions[i].host);
            g_ldap_last_error.store(0, .release);
            return &g_ldap_sessions[i];
        }
    }
    g_ldap_last_error.store(0x5A, .release); // LDAP_NO_MEMORY
    return null;
}

pub fn ldapFreeSession(ld: ?*LdapSession) u32 {
    const p = ld orelse return 0x59; // LDAP_PARAM_ERROR
    g_ldap_lock.lock();
    defer g_ldap_lock.unlock();
    p.* = .{};
    return 0; // LDAP_SUCCESS
}

pub fn ldapGetLastErr() u32 {
    return g_ldap_last_error.load(.acquire);
}

pub fn ldapSetLastErr(err: u32) void {
    g_ldap_last_error.store(err, .release);
}

// ============================================================================
// 6. Comprehensive Unit Tests (host zig test)
// ============================================================================

test "Winsock byte order, IPv4/IPv6 pton/ntop, WSAAddressToString/WSAStringToAddress" {
    try std.testing.expectEqual(@as(u16, 0x5000), htonsVal(80));
    try std.testing.expectEqual(@as(u16, 80), ntohsVal(htonsVal(80)));
    try std.testing.expectEqual(@as(u32, 0x0100007F), htonlVal(0x7F000001));
    try std.testing.expectEqual(@as(u32, 0x0100007F), inetAddr("127.0.0.1"));
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), inetAddr("999.0.0.1"));

    const s_ntoa = inetNtoa(0x0100007F);
    try std.testing.expectEqualStrings("127.0.0.1", s_ntoa[0..lenA(s_ntoa)]);

    var ip4: [4]u8 = undefined;
    try std.testing.expectEqual(@as(i32, 1), inetPtonA(AF_INET, "10.0.2.15", &ip4));
    try std.testing.expectEqualSlices(u8, &.{ 10, 0, 2, 15 }, &ip4);
    var out4: [32]u8 = @splat(0);
    const p4 = inetNtopA(AF_INET, &ip4, &out4, out4.len).?;
    try std.testing.expectEqualStrings("10.0.2.15", p4[0..lenA(p4)]);

    var ip6: [16]u8 = undefined;
    try std.testing.expectEqual(@as(i32, 1), inetPtonA(AF_INET6, "2001:db8::1", &ip6));
    try std.testing.expectEqual(@as(u8, 0x20), ip6[0]);
    try std.testing.expectEqual(@as(u8, 0x01), ip6[1]);
    try std.testing.expectEqual(@as(u8, 0x0d), ip6[2]);
    try std.testing.expectEqual(@as(u8, 0xb8), ip6[3]);
    try std.testing.expectEqual(@as(u8, 0x01), ip6[15]);

    var out6: [64]u8 = @splat(0);
    const p6 = inetNtopA(AF_INET6, &ip6, &out6, out6.len).?;
    try std.testing.expectEqualStrings("2001:db8::1", p6[0..lenA(p6)]);

    var mapped6: [16]u8 = undefined;
    try std.testing.expectEqual(@as(i32, 1), inetPtonA(AF_INET6, "::ffff:127.0.0.1", &mapped6));
    try std.testing.expectEqual(@as(u8, 0xFF), mapped6[10]);
    try std.testing.expectEqual(@as(u8, 127), mapped6[12]);

    // Round-trip WSAStringToAddressA -> WSAAddressToStringA
    var sa_in = std.mem.zeroes(SockAddrIn);
    var salen: i32 = @sizeOf(SockAddrIn);
    try std.testing.expectEqual(@as(i32, 0), wsaStringToAddressA("127.0.0.1:8080", AF_INET, @ptrCast(&sa_in), &salen));
    try std.testing.expectEqual(@as(u16, 8080), ntohsVal(sa_in.sin_port));
    var str_buf: [64]u8 = @splat(0);
    var str_len: u32 = str_buf.len;
    try std.testing.expectEqual(@as(i32, 0), wsaAddressToStringA(@ptrCast(&sa_in), @sizeOf(SockAddrIn), &str_buf, &str_len));
    try std.testing.expectEqualStrings("127.0.0.1:8080", str_buf[0 .. str_len - 1]);
}

test "Winsock full TCP loopback lifecycle, select, poll, events, and WSAIoctl extensions" {
    var wd: WsaData = undefined;
    try std.testing.expectEqual(@as(i32, 0), wsaStartup(0x0202, &wd));
    defer _ = wsaCleanup();

    const srv = wsaSocketCreate(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    try std.testing.expect(srv != INVALID_SOCKET);
    defer _ = wsaCloseSocket(srv);

    var bind_addr = SockAddrIn{
        .sin_family = AF_INET,
        .sin_port = htonsVal(18080),
        .sin_addr = .{ 127, 0, 0, 1 },
        .sin_zero = @splat(0),
    };
    try std.testing.expectEqual(@as(i32, 0), wsaBind(srv, @ptrCast(&bind_addr), @sizeOf(SockAddrIn)));
    try std.testing.expectEqual(@as(i32, 0), wsaListen(srv, 4));

    const cli = wsaSocketCreate(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    try std.testing.expect(cli != INVALID_SOCKET);
    defer _ = wsaCloseSocket(cli);

    try std.testing.expectEqual(@as(i32, 0), wsaConnect(cli, @ptrCast(&bind_addr), @sizeOf(SockAddrIn)));

    // Verify select sees srv ready for accept
    var rfds = std.mem.zeroes(FdSet);
    rfds.fd_count = 1;
    rfds.fd_array[0] = srv;
    try std.testing.expectEqual(@as(i32, 1), wsaSelect(0, &rfds, null, null, null));
    try std.testing.expectEqual(@as(i32, 1), wsaFdIsSet(srv, &rfds));

    const acc = wsaAccept(srv, null, null);
    try std.testing.expect(acc != INVALID_SOCKET);
    defer _ = wsaCloseSocket(acc);

    // Send client -> server and verify FIONREAD + recv
    const msg = "HELLO_VODKA_NET";
    try std.testing.expectEqual(@as(i32, msg.len), wsaSend(cli, msg.ptr, msg.len, 0));
    var avail: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), wsaIoctlSocket(acc, FIONREAD, &avail));
    try std.testing.expectEqual(@as(u32, msg.len), avail);

    var rbuf: [32]u8 = @splat(0);
    const n = wsaRecv(acc, &rbuf, rbuf.len, 0);
    try std.testing.expectEqual(@as(i32, msg.len), n);
    try std.testing.expectEqualStrings(msg, rbuf[0..@intCast(n)]);

    // Verify WSAIoctl returns real AcceptEx/ConnectEx function pointers
    var ext_ptr: usize = 0;
    var ret_bytes: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), wsaIoctl(srv, SIO_GET_EXTENSION_FUNCTION_POINTER, &WSAID_ACCEPTEX, @sizeOf(Guid), &ext_ptr, @sizeOf(usize), &ret_bytes));
    try std.testing.expect(ext_ptr == @intFromPtr(&extAcceptEx));

    // Verify getaddrinfo / freeaddrinfo
    var ai: ?*AddrInfoA = null;
    try std.testing.expectEqual(@as(i32, 0), wsaGetAddrInfoA("localhost", "https", null, &ai));
    try std.testing.expect(ai != null);
    const sin: *const SockAddrIn = @ptrCast(@alignCast(ai.?.ai_addr.?));
    try std.testing.expectEqual(@as(u16, 443), ntohsVal(sin.sin_port));
    wsaFreeAddrInfoA(ai);
}

test "URL cracking and rebuilding (ANSI and UTF-16)" {
    var comps = std.mem.zeroes(UrlComponentsA);
    comps.dwStructSize = @sizeOf(UrlComponentsA);
    var scheme: [16]u8 = @splat(0);
    var host: [64]u8 = @splat(0);
    var user: [32]u8 = @splat(0);
    var pass: [32]u8 = @splat(0);
    var path: [64]u8 = @splat(0);
    var extra: [64]u8 = @splat(0);
    comps.lpszScheme = &scheme;
    comps.dwSchemeLength = scheme.len;
    comps.lpszHostName = &host;
    comps.dwHostNameLength = host.len;
    comps.lpszUserName = &user;
    comps.dwUserNameLength = user.len;
    comps.lpszPassword = &pass;
    comps.dwPasswordLength = pass.len;
    comps.lpszUrlPath = &path;
    comps.dwUrlPathLength = path.len;
    comps.lpszExtraInfo = &extra;
    comps.dwExtraInfoLength = extra.len;

    const url = "https://alice:secret@example.org:8443/api/v1/status?ok=1#top";
    try std.testing.expectEqual(@as(i32, 1), crackUrlA(url, 0, &comps));
    try std.testing.expectEqual(INTERNET_SCHEME_HTTPS, comps.nScheme);
    try std.testing.expectEqual(@as(u16, 8443), comps.nPort);
    try std.testing.expectEqualStrings("https", scheme[0..comps.dwSchemeLength]);
    try std.testing.expectEqualStrings("example.org", host[0..comps.dwHostNameLength]);
    try std.testing.expectEqualStrings("alice", user[0..comps.dwUserNameLength]);
    try std.testing.expectEqualStrings("secret", pass[0..comps.dwPasswordLength]);
    try std.testing.expectEqualStrings("/api/v1/status", path[0..comps.dwUrlPathLength]);
    try std.testing.expectEqualStrings("?ok=1#top", extra[0..comps.dwExtraInfoLength]);

    var rebuilt: [256]u8 = @splat(0);
    var rlen: u32 = rebuilt.len;
    try std.testing.expectEqual(@as(i32, 1), createUrlA(&comps, &rebuilt, &rlen));
    try std.testing.expectEqualStrings(url, rebuilt[0..rlen]);
}

test "WinHTTP/WinINet handle lifecycle, cookies, and MIME sniffer" {
    const sess = httpOpenSession("VodkaTest/1.0", 0);
    try std.testing.expect(sess != 0);
    const conn = httpConnect(sess, "example.org", 443, 0);
    try std.testing.expect(conn != 0);
    const req = httpOpenRequest(conn, "POST", "/echo", 0);
    try std.testing.expect(req != 0);
    try std.testing.expectEqual(@as(i32, 1), httpSendRequest(req, "X-Test: 1\r\n", "payload42"));
    try std.testing.expectEqual(@as(i32, 1), httpReceiveResponse(req));

    var status: u32 = 0;
    var slen: u32 = 4;
    try std.testing.expectEqual(@as(i32, 1), httpQueryHeaderInfo(req, 19 | 0x20000000, @ptrCast(&status), &slen, false));
    try std.testing.expectEqual(@as(u32, 200), status);

    var avail: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), httpQueryDataAvailable(req, &avail));
    try std.testing.expectEqual(@as(u32, 9), avail);

    var body: [16]u8 = @splat(0);
    var read_n: u32 = 0;
    try std.testing.expectEqual(@as(i32, 1), httpReadData(req, &body, 16, &read_n));
    try std.testing.expectEqualStrings("payload42", body[0..read_n]);

    try std.testing.expectEqual(@as(i32, 1), httpCloseHandle(req));
    try std.testing.expectEqual(@as(i32, 1), httpCloseHandle(conn));
    try std.testing.expectEqual(@as(i32, 1), httpCloseHandle(sess));

    // Cookie jar
    try std.testing.expectEqual(@as(i32, 1), internetSetCookie("https://example.org/app", "sid", "abc123; Path=/"));
    var cbuf: [128]u8 = @splat(0);
    const clen = internetGetCookie("https://example.org/other", "", &cbuf).?;
    try std.testing.expectEqualStrings("sid=abc123", cbuf[0..clen]);

    // MIME sniffer
    try std.testing.expectEqualStrings("image/png", sniffMimeType("", "\x89PNG\r\n\x1a\nxxxx"));
    try std.testing.expectEqualStrings("application/json", sniffMimeType("https://a/b.json", ""));
}

test "IPHelper adapters, LUID conversion, DNS validation/query, and NetApi buffers" {
    var nif: u32 = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, iphGetNumberOfInterfaces(&nif));
    try std.testing.expectEqual(@as(u32, 2), nif);

    var best: u32 = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, iphGetBestInterface(0x0100007F, &best));
    try std.testing.expectEqual(@as(u32, 1), best);
    try std.testing.expectEqual(ERROR_SUCCESS, iphGetBestInterface(0x08080808, &best));
    try std.testing.expectEqual(@as(u32, 2), best);

    var luid: Luid = .{ .value = 0 };
    try std.testing.expectEqual(ERROR_SUCCESS, iphConvertIndexToLuid(2, &luid));
    var name: [32]u8 = @splat(0);
    try std.testing.expectEqual(ERROR_SUCCESS, iphConvertLuidToNameA(&luid, &name, name.len));
    try std.testing.expectEqualStrings("ethernet_0", name[0..lenA(@ptrCast(&name))]);

    var mask: u32 = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, iphConvertLengthToIpv4Mask(24, &mask));
    try std.testing.expectEqual(@as(u32, 0x00FFFFFF), mask);

    // DNS
    try std.testing.expectEqual(ERROR_SUCCESS, dnsValidateNameAscii("api.example.org"));
    try std.testing.expectEqual(ERROR_INVALID_NAME, dnsValidateNameAscii("-bad.example"));
    try std.testing.expectEqual(@as(i32, 1), dnsNameCompareAscii("LOCALHOST.", "localhost"));
    var drec: ?*DnsRecordA = null;
    try std.testing.expectEqual(@as(i32, 0), dnsQueryA("localhost", DNS_TYPE_A, &drec));
    try std.testing.expect(drec != null);
    try std.testing.expectEqualSlices(u8, &.{ 127, 0, 0, 1 }, drec.?.Data[0..4]);
    dnsFreeRecordList(@ptrCast(drec));

    // NetAPI buffer allocator + WkstaInfo
    var p: ?*anyopaque = null;
    try std.testing.expectEqual(ERROR_SUCCESS, netApiBufferAllocate(128, &p));
    var sz: u32 = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, netApiBufferSize(p, &sz));
    try std.testing.expectEqual(@as(u32, 128), sz);
    try std.testing.expectEqual(ERROR_SUCCESS, netApiBufferReallocate(p, 256, &p));
    try std.testing.expectEqual(ERROR_SUCCESS, netApiBufferSize(p, &sz));
    try std.testing.expectEqual(@as(u32, 256), sz);
    try std.testing.expectEqual(ERROR_SUCCESS, netApiBufferFree(p));

    var wk: ?*anyopaque = null;
    try std.testing.expectEqual(ERROR_SUCCESS, netWkstaGetInfo(100, &wk));
    const info: *const WkstaInfo100 = @ptrCast(@alignCast(wk.?));
    try std.testing.expectEqual(@as(u32, 500), info.wki100_platform_id);
    try std.testing.expectEqual(ERROR_SUCCESS, netApiBufferFree(wk));
}
