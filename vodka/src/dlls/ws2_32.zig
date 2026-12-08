// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch ws2_32.dll (Windows Sockets 2.2 API).
// Backed by net/net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net/net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

// Lifecycle & error state
pub export fn WSAStartup(ver: u16, data: ?*net.WsaData) callconv(win_cc) i32 {
    return net.wsaStartup(ver, data);
}

pub export fn WSACleanup() callconv(win_cc) i32 {
    return net.wsaCleanup();
}

pub export fn WSAGetLastError() callconv(win_cc) i32 {
    return net.wsaGetLastError();
}

pub export fn WSASetLastError(err: i32) callconv(win_cc) void {
    net.wsaSetLastError(err);
}

pub export fn WSAIsBlocking() callconv(win_cc) i32 {
    return 0;
}

pub export fn WSACancelBlockingCall() callconv(win_cc) i32 {
    return 0;
}

// Byte order
pub export fn htons(v: u16) callconv(win_cc) u16 {
    return net.htonsVal(v);
}

pub export fn ntohs(v: u16) callconv(win_cc) u16 {
    return net.ntohsVal(v);
}

pub export fn htonl(v: u32) callconv(win_cc) u32 {
    return net.htonlVal(v);
}

pub export fn ntohl(v: u32) callconv(win_cc) u32 {
    return net.ntohlVal(v);
}

pub export fn WSAHtons(_: net.SOCKET, hostshort: u16, netshort: ?*u16) callconv(win_cc) i32 {
    const out = netshort orelse {
        net.wsaSetLastError(net.WSAEFAULT);
        return net.SOCKET_ERROR;
    };
    out.* = net.htonsVal(hostshort);
    return 0;
}

pub export fn WSANtohs(_: net.SOCKET, netshort: u16, hostshort: ?*u16) callconv(win_cc) i32 {
    const out = hostshort orelse {
        net.wsaSetLastError(net.WSAEFAULT);
        return net.SOCKET_ERROR;
    };
    out.* = net.ntohsVal(netshort);
    return 0;
}

pub export fn WSAHtonl(_: net.SOCKET, hostlong: u32, netlong: ?*u32) callconv(win_cc) i32 {
    const out = netlong orelse {
        net.wsaSetLastError(net.WSAEFAULT);
        return net.SOCKET_ERROR;
    };
    out.* = net.htonlVal(hostlong);
    return 0;
}

pub export fn WSANtohl(_: net.SOCKET, netlong: u32, hostlong: ?*u32) callconv(win_cc) i32 {
    const out = hostlong orelse {
        net.wsaSetLastError(net.WSAEFAULT);
        return net.SOCKET_ERROR;
    };
    out.* = net.ntohlVal(netlong);
    return 0;
}

// Address parsing & formatting
pub export fn inet_addr(cp: ?[*:0]const u8) callconv(win_cc) u32 {
    return net.inetAddr(cp);
}

pub export fn inet_ntoa(in_addr: u32) callconv(win_cc) [*:0]u8 {
    return net.inetNtoa(in_addr);
}

pub export fn inet_pton(af: i32, src: ?[*:0]const u8, dst: ?*anyopaque) callconv(win_cc) i32 {
    return net.inetPtonA(af, src, dst);
}

pub export fn InetPtonW(af: i32, src: ?[*:0]const u16, dst: ?*anyopaque) callconv(win_cc) i32 {
    return net.inetPtonW(af, src, dst);
}

pub export fn inet_ntop(af: i32, src: ?*const anyopaque, dst: ?[*]u8, size: usize) callconv(win_cc) ?[*:0]const u8 {
    return net.inetNtopA(af, src, dst, size);
}

pub export fn InetNtopW(af: i32, src: ?*const anyopaque, dst: ?[*]u16, size: usize) callconv(win_cc) ?[*:0]const u16 {
    return net.inetNtopW(af, src, dst, size);
}

pub export fn WSAAddressToStringA(sa: ?*const net.SockAddr, salen: u32, _: ?*anyopaque, out: ?[*]u8, outlen: ?*u32) callconv(win_cc) i32 {
    return net.wsaAddressToStringA(sa, salen, out, outlen);
}

pub export fn WSAAddressToStringW(sa: ?*const net.SockAddr, salen: u32, _: ?*anyopaque, out: ?[*]u16, outlen: ?*u32) callconv(win_cc) i32 {
    return net.wsaAddressToStringW(sa, salen, out, outlen);
}

pub export fn WSAStringToAddressA(str: ?[*:0]const u8, af: i32, _: ?*anyopaque, out: ?*net.SockAddr, outlen: ?*i32) callconv(win_cc) i32 {
    return net.wsaStringToAddressA(str, af, out, outlen);
}

pub export fn WSAStringToAddressW(str: ?[*:0]const u16, af: i32, _: ?*anyopaque, out: ?*net.SockAddr, outlen: ?*i32) callconv(win_cc) i32 {
    return net.wsaStringToAddressW(str, af, out, outlen);
}

// Socket operations
pub export fn socket(af: i32, stype: i32, proto: i32) callconv(win_cc) net.SOCKET {
    return net.wsaSocketCreate(af, stype, proto);
}

pub export fn WSASocketA(af: i32, stype: i32, proto: i32, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) net.SOCKET {
    return net.wsaSocketCreate(af, stype, proto);
}

pub export fn WSASocketW(af: i32, stype: i32, proto: i32, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) net.SOCKET {
    return net.wsaSocketCreate(af, stype, proto);
}

pub export fn closesocket(s: net.SOCKET) callconv(win_cc) i32 {
    return net.wsaCloseSocket(s);
}

pub export fn bind(s: net.SOCKET, name: ?*const net.SockAddr, namelen: i32) callconv(win_cc) i32 {
    return net.wsaBind(s, name, namelen);
}

pub export fn listen(s: net.SOCKET, backlog: i32) callconv(win_cc) i32 {
    return net.wsaListen(s, backlog);
}

pub export fn accept(s: net.SOCKET, addr: ?*net.SockAddr, addrlen: ?*i32) callconv(win_cc) net.SOCKET {
    return net.wsaAccept(s, addr, addrlen);
}

pub export fn WSAAccept(s: net.SOCKET, addr: ?*net.SockAddr, addrlen: ?*i32, _: ?*const anyopaque, _: usize) callconv(win_cc) net.SOCKET {
    return net.wsaAccept(s, addr, addrlen);
}

pub export fn connect(s: net.SOCKET, name: ?*const net.SockAddr, namelen: i32) callconv(win_cc) i32 {
    return net.wsaConnect(s, name, namelen);
}

pub export fn WSAConnect(s: net.SOCKET, name: ?*const net.SockAddr, namelen: i32, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return net.wsaConnect(s, name, namelen);
}

pub export fn send(s: net.SOCKET, buf: ?[*]const u8, len: i32, flags: i32) callconv(win_cc) i32 {
    return net.wsaSend(s, buf, len, flags);
}

pub export fn recv(s: net.SOCKET, buf: ?[*]u8, len: i32, flags: i32) callconv(win_cc) i32 {
    return net.wsaRecv(s, buf, len, flags);
}

pub export fn sendto(s: net.SOCKET, buf: ?[*]const u8, len: i32, flags: i32, to: ?*const net.SockAddr, tolen: i32) callconv(win_cc) i32 {
    return net.wsaSendTo(s, buf, len, flags, to, tolen);
}

pub export fn recvfrom(s: net.SOCKET, buf: ?[*]u8, len: i32, flags: i32, from: ?*net.SockAddr, fromlen: ?*i32) callconv(win_cc) i32 {
    return net.wsaRecvFrom(s, buf, len, flags, from, fromlen);
}

pub export fn WSASend(
    s: net.SOCKET,
    bufs: ?[*]const net.WsaBuf,
    buf_count: u32,
    bytes_sent: ?*u32,
    flags: u32,
    ov: ?*net.WsaOverlapped,
    _: ?*const anyopaque,
) callconv(win_cc) i32 {
    const arr = bufs orelse {
        net.wsaSetLastError(net.WSAEFAULT);
        return net.SOCKET_ERROR;
    };
    var total: u32 = 0;
    for (0..buf_count) |i| {
        const r = net.wsaSend(s, arr[i].buf, @intCast(arr[i].len), @bitCast(flags));
        if (r < 0) return net.SOCKET_ERROR;
        total += @intCast(r);
    }
    if (bytes_sent) |p| p.* = total;
    if (ov) |o| {
        o.Internal = 0;
        o.InternalHigh = total;
    }
    return 0;
}

pub export fn WSARecv(
    s: net.SOCKET,
    bufs: ?[*]net.WsaBuf,
    buf_count: u32,
    bytes_recvd: ?*u32,
    flags: ?*u32,
    ov: ?*net.WsaOverlapped,
    _: ?*const anyopaque,
) callconv(win_cc) i32 {
    const arr = bufs orelse {
        net.wsaSetLastError(net.WSAEFAULT);
        return net.SOCKET_ERROR;
    };
    const fl: i32 = if (flags) |f| @bitCast(f.*) else 0;
    var total: u32 = 0;
    for (0..buf_count) |i| {
        const r = net.wsaRecv(s, arr[i].buf, @intCast(arr[i].len), fl);
        if (r < 0) {
            if (total > 0) break;
            return net.SOCKET_ERROR;
        }
        total += @intCast(r);
        if (r < @as(i32, @intCast(arr[i].len))) break;
    }
    if (bytes_recvd) |p| p.* = total;
    if (ov) |o| {
        o.Internal = 0;
        o.InternalHigh = total;
    }
    return 0;
}

pub export fn WSASendTo(
    s: net.SOCKET,
    bufs: ?[*]const net.WsaBuf,
    buf_count: u32,
    bytes_sent: ?*u32,
    flags: u32,
    to: ?*const net.SockAddr,
    tolen: i32,
    ov: ?*net.WsaOverlapped,
    _: ?*const anyopaque,
) callconv(win_cc) i32 {
    const arr = bufs orelse {
        net.wsaSetLastError(net.WSAEFAULT);
        return net.SOCKET_ERROR;
    };
    var total: u32 = 0;
    for (0..buf_count) |i| {
        const r = net.wsaSendTo(s, arr[i].buf, @intCast(arr[i].len), @bitCast(flags), to, tolen);
        if (r < 0) return net.SOCKET_ERROR;
        total += @intCast(r);
    }
    if (bytes_sent) |p| p.* = total;
    if (ov) |o| {
        o.Internal = 0;
        o.InternalHigh = total;
    }
    return 0;
}

pub export fn WSARecvFrom(
    s: net.SOCKET,
    bufs: ?[*]net.WsaBuf,
    buf_count: u32,
    bytes_recvd: ?*u32,
    flags: ?*u32,
    from: ?*net.SockAddr,
    fromlen: ?*i32,
    ov: ?*net.WsaOverlapped,
    _: ?*const anyopaque,
) callconv(win_cc) i32 {
    const arr = bufs orelse {
        net.wsaSetLastError(net.WSAEFAULT);
        return net.SOCKET_ERROR;
    };
    const fl: i32 = if (flags) |f| @bitCast(f.*) else 0;
    var total: u32 = 0;
    for (0..buf_count) |i| {
        const r = net.wsaRecvFrom(s, arr[i].buf, @intCast(arr[i].len), fl, from, fromlen);
        if (r < 0) {
            if (total > 0) break;
            return net.SOCKET_ERROR;
        }
        total += @intCast(r);
        if (r < @as(i32, @intCast(arr[i].len))) break;
    }
    if (bytes_recvd) |p| p.* = total;
    if (ov) |o| {
        o.Internal = 0;
        o.InternalHigh = total;
    }
    return 0;
}

pub export fn WSASendMsg(s: net.SOCKET, msg: ?*const net.WsaMsg, flags: u32, sent: ?*u32, ov: ?*net.WsaOverlapped, cb: ?*const anyopaque) callconv(win_cc) i32 {
    return net.extWsaSendMsg(s, msg, flags, sent, ov, cb);
}

pub export fn shutdown(s: net.SOCKET, how: i32) callconv(win_cc) i32 {
    return net.wsaShutdown(s, how);
}

pub export fn WSASendDisconnect(s: net.SOCKET, _: ?*anyopaque) callconv(win_cc) i32 {
    return net.wsaShutdown(s, 1);
}

pub export fn WSARecvDisconnect(s: net.SOCKET, _: ?*anyopaque) callconv(win_cc) i32 {
    return net.wsaShutdown(s, 0);
}

pub export fn select(nfds: i32, rfds: ?*net.FdSet, wfds: ?*net.FdSet, efds: ?*net.FdSet, tv: ?*const net.TimeVal) callconv(win_cc) i32 {
    return net.wsaSelect(nfds, rfds, wfds, efds, tv);
}

pub export fn WSAPoll(fds: ?[*]net.WsaPollFd, nfds: u32, timeout: i32) callconv(win_cc) i32 {
    return net.wsaPoll(fds, nfds, timeout);
}

pub export fn __WSAFDIsSet(fd: net.SOCKET, set: ?*const net.FdSet) callconv(win_cc) i32 {
    return net.wsaFdIsSet(fd, set);
}

pub export fn ioctlsocket(s: net.SOCKET, cmd: u32, argp: ?*u32) callconv(win_cc) i32 {
    return net.wsaIoctlSocket(s, cmd, argp);
}

pub export fn WSAIoctl(
    s: net.SOCKET,
    code: u32,
    in_buf: ?*const anyopaque,
    in_len: u32,
    out_buf: ?*anyopaque,
    out_len: u32,
    bytes_ret: ?*u32,
    _: ?*net.WsaOverlapped,
    _: ?*const anyopaque,
) callconv(win_cc) i32 {
    return net.wsaIoctl(s, code, in_buf, in_len, out_buf, out_len, bytes_ret);
}

pub export fn setsockopt(s: net.SOCKET, level: i32, optname: i32, optval: ?[*]const u8, optlen: i32) callconv(win_cc) i32 {
    return net.wsaSetSockOpt(s, level, optname, optval, optlen);
}

pub export fn getsockopt(s: net.SOCKET, level: i32, optname: i32, optval: ?[*]u8, optlen: ?*i32) callconv(win_cc) i32 {
    return net.wsaGetSockOpt(s, level, optname, optval, optlen);
}

pub export fn getsockname(s: net.SOCKET, name: ?*net.SockAddr, namelen: ?*i32) callconv(win_cc) i32 {
    return net.wsaGetSockName(s, name, namelen);
}

pub export fn getpeername(s: net.SOCKET, name: ?*net.SockAddr, namelen: ?*i32) callconv(win_cc) i32 {
    return net.wsaGetPeerName(s, name, namelen);
}

// Name resolution
pub export fn gethostname(name: ?[*]u8, namelen: i32) callconv(win_cc) i32 {
    return net.wsaGetHostNameA(name, namelen);
}

pub export fn GetHostNameW(name: ?[*]u16, namelen: i32) callconv(win_cc) i32 {
    return net.wsaGetHostNameW(name, namelen);
}

pub export fn gethostbyname(name: ?[*:0]const u8) callconv(win_cc) ?*net.HostEnt {
    return net.wsaGetHostByName(name);
}

pub export fn gethostbyaddr(addr: ?[*]const u8, len: i32, af: i32) callconv(win_cc) ?*net.HostEnt {
    return net.wsaGetHostByAddr(addr, len, af);
}

pub export fn getservbyname(name: ?[*:0]const u8, proto: ?[*:0]const u8) callconv(win_cc) ?*net.ServEnt {
    return net.wsaGetServByName(name, proto);
}

pub export fn getservbyport(port: i32, proto: ?[*:0]const u8) callconv(win_cc) ?*net.ServEnt {
    return net.wsaGetServByPort(port, proto);
}

pub export fn getprotobyname(name: ?[*:0]const u8) callconv(win_cc) ?*net.ProtoEnt {
    return net.wsaGetProtoByName(name);
}

pub export fn getprotobynumber(num: i32) callconv(win_cc) ?*net.ProtoEnt {
    return net.wsaGetProtoByNumber(num);
}

pub export fn getaddrinfo(node: ?[*:0]const u8, svc: ?[*:0]const u8, hints: ?*const net.AddrInfoA, res: ?*?*net.AddrInfoA) callconv(win_cc) i32 {
    return net.wsaGetAddrInfoA(node, svc, hints, res);
}

pub export fn freeaddrinfo(ai: ?*net.AddrInfoA) callconv(win_cc) void {
    net.wsaFreeAddrInfoA(ai);
}

pub export fn GetAddrInfoW(node: ?[*:0]const u16, svc: ?[*:0]const u16, hints: ?*const net.AddrInfoW, res: ?*?*net.AddrInfoW) callconv(win_cc) i32 {
    return net.wsaGetAddrInfoW(node, svc, hints, res);
}

pub export fn FreeAddrInfoW(ai: ?*net.AddrInfoW) callconv(win_cc) void {
    net.wsaFreeAddrInfoW(ai);
}

pub export fn GetAddrInfoExW(
    name: ?[*:0]const u16,
    svc: ?[*:0]const u16,
    _: u32,
    _: ?*const net.Guid,
    hints: ?*const net.AddrInfoW,
    res: ?*?*net.AddrInfoW,
    _: ?*anyopaque,
    _: ?*net.WsaOverlapped,
    _: ?*const anyopaque,
    _: ?*usize,
) callconv(win_cc) i32 {
    return net.wsaGetAddrInfoW(name, svc, hints, res);
}

pub export fn FreeAddrInfoEx(ai: ?*net.AddrInfoA) callconv(win_cc) void {
    net.wsaFreeAddrInfoA(ai);
}

pub export fn FreeAddrInfoExW(ai: ?*net.AddrInfoW) callconv(win_cc) void {
    net.wsaFreeAddrInfoW(ai);
}

pub export fn getnameinfo(sa: ?*const net.SockAddr, salen: i32, host: ?[*]u8, hlen: u32, serv: ?[*]u8, slen: u32, flags: i32) callconv(win_cc) i32 {
    return net.wsaGetNameInfoA(sa, salen, host, hlen, serv, slen, flags);
}

pub export fn GetNameInfoW(sa: ?*const net.SockAddr, salen: i32, host: ?[*]u16, hlen: u32, serv: ?[*]u16, slen: u32, flags: i32) callconv(win_cc) i32 {
    return net.wsaGetNameInfoW(sa, salen, host, hlen, serv, slen, flags);
}

// WSA Events & Overlapped
pub export fn WSACreateEvent() callconv(win_cc) usize {
    return net.wsaCreateEvent();
}

pub export fn WSACloseEvent(h: usize) callconv(win_cc) i32 {
    return net.wsaCloseEvent(h);
}

pub export fn WSASetEvent(h: usize) callconv(win_cc) i32 {
    return net.wsaSetEvent(h);
}

pub export fn WSAResetEvent(h: usize) callconv(win_cc) i32 {
    return net.wsaResetEvent(h);
}

pub export fn WSAEventSelect(s: net.SOCKET, ev: usize, mask: i32) callconv(win_cc) i32 {
    return net.wsaEventSelect(s, ev, mask);
}

pub export fn WSAEnumNetworkEvents(s: net.SOCKET, ev: usize, out: ?*net.WsaNetworkEvents) callconv(win_cc) i32 {
    return net.wsaEnumNetworkEvents(s, ev, out);
}

pub export fn WSAWaitForMultipleEvents(count: u32, evs: ?[*]const usize, wait_all: i32, timeout: u32, alertable: i32) callconv(win_cc) u32 {
    return net.wsaWaitForMultipleEvents(count, evs, wait_all, timeout, alertable);
}

pub export fn WSAGetOverlappedResult(s: net.SOCKET, ov: ?*const net.WsaOverlapped, cb: ?*u32, wait: i32, flags: ?*u32) callconv(win_cc) i32 {
    return net.wsaGetOverlappedResult(s, ov, cb, wait, flags);
}

pub export fn WSAAsyncSelect(_: net.SOCKET, _: usize, _: u32, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn WSADuplicateSocketA(_: net.SOCKET, _: u32, info: ?*net.WsaProtocolInfoA) callconv(win_cc) i32 {
    if (info) |p| p.* = std.mem.zeroes(net.WsaProtocolInfoA);
    return 0;
}

pub export fn WSADuplicateSocketW(_: net.SOCKET, _: u32, info: ?*anyopaque) callconv(win_cc) i32 {
    _ = info;
    return 0;
}

pub export fn WSAEnumProtocolsA(_: ?*const i32, _: ?*net.WsaProtocolInfoA, buf_len: ?*u32) callconv(win_cc) i32 {
    if (buf_len) |b| b.* = 0;
    return 0;
}

pub export fn WSAEnumProtocolsW(_: ?*const i32, _: ?*anyopaque, buf_len: ?*u32) callconv(win_cc) i32 {
    if (buf_len) |b| b.* = 0;
    return 0;
}

pub export fn WSAEnumNameSpaceProvidersA(buf_len: ?*u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (buf_len) |b| b.* = 0;
    return 0;
}

pub export fn WSAEnumNameSpaceProvidersW(buf_len: ?*u32, _: ?*anyopaque) callconv(win_cc) i32 {
    if (buf_len) |b| b.* = 0;
    return 0;
}

test "Vodka PE ws2_32 exports" {
    try std.testing.expectEqual(@as(u16, 0x5000), htons(80));
    try std.testing.expectEqual(@as(u16, 80), ntohs(htons(80)));
    try std.testing.expectEqual(@as(u32, 0x0100007F), htonl(0x7F000001));
    var wd: net.WsaData = undefined;
    try std.testing.expectEqual(@as(i32, 0), WSAStartup(0x0202, &wd));
    const s = socket(net.AF_INET, net.SOCK_STREAM, net.IPPROTO_TCP);
    try std.testing.expect(s != net.INVALID_SOCKET);
    try std.testing.expectEqual(@as(i32, 0), closesocket(s));
    try std.testing.expectEqual(@as(i32, 0), WSACleanup());
}
