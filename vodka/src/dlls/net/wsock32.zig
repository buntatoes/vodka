// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch wsock32.dll (WinSock 1.1 compatibility + MSWSock extensions).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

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
pub export fn WSAAsyncSelect(_: net.SOCKET, _: usize, _: u32, _: i32) callconv(win_cc) i32 {
    return 0;
}
pub export fn __WSAFDIsSet(fd: net.SOCKET, set: ?*const net.FdSet) callconv(win_cc) i32 {
    return net.wsaFdIsSet(fd, set);
}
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
pub export fn inet_addr(cp: ?[*:0]const u8) callconv(win_cc) u32 {
    return net.inetAddr(cp);
}
pub export fn inet_ntoa(in_addr: u32) callconv(win_cc) [*:0]u8 {
    return net.inetNtoa(in_addr);
}
pub export fn inet_network(cp: ?[*:0]const u8) callconv(win_cc) u32 {
    const v = net.inetAddr(cp);
    return if (v == 0xFFFFFFFF) v else net.ntohlVal(v);
}
pub export fn socket(af: i32, stype: i32, proto: i32) callconv(win_cc) net.SOCKET {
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
pub export fn connect(s: net.SOCKET, name: ?*const net.SockAddr, namelen: i32) callconv(win_cc) i32 {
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
pub export fn shutdown(s: net.SOCKET, how: i32) callconv(win_cc) i32 {
    return net.wsaShutdown(s, how);
}
pub export fn select(nfds: i32, rfds: ?*net.FdSet, wfds: ?*net.FdSet, efds: ?*net.FdSet, tv: ?*const net.TimeVal) callconv(win_cc) i32 {
    return net.wsaSelect(nfds, rfds, wfds, efds, tv);
}
pub export fn ioctlsocket(s: net.SOCKET, cmd: u32, argp: ?*u32) callconv(win_cc) i32 {
    return net.wsaIoctlSocket(s, cmd, argp);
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
pub export fn gethostname(name: ?[*]u8, namelen: i32) callconv(win_cc) i32 {
    return net.wsaGetHostNameA(name, namelen);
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
pub export fn WSARecvEx(s: net.SOCKET, buf: ?[*]u8, len: i32, flags: ?*i32) callconv(win_cc) i32 {
    const fl = if (flags) |f| f.* else 0;
    return net.wsaRecv(s, buf, len, fl);
}
pub export fn AcceptEx(ls: net.SOCKET, as: net.SOCKET, ob: ?[*]u8, rl: u32, ll: u32, reml: u32, br: ?*u32, ov: ?*net.WsaOverlapped) callconv(win_cc) i32 {
    return net.extAcceptEx(ls, as, ob, rl, ll, reml, br, ov);
}
pub export fn GetAcceptExSockaddrs(ob: ?[*]u8, rl: u32, ll: u32, reml: u32, lsa: ?*?*net.SockAddr, lsal: ?*i32, rsa: ?*?*net.SockAddr, rsal: ?*i32) callconv(win_cc) void {
    net.extGetAcceptExSockaddrs(ob, rl, ll, reml, lsa, lsal, rsa, rsal);
}
pub export fn TransmitFile(s: net.SOCKET, fh: usize, nb: u32, nps: u32, ov: ?*net.WsaOverlapped, tb: ?*anyopaque, fl: u32) callconv(win_cc) i32 {
    return net.extTransmitFile(s, fh, nb, nps, ov, tb, fl);
}
pub export fn EnumProtocolsA(_: ?*const i32, _: ?*anyopaque, buf_len: ?*u32) callconv(win_cc) i32 {
    if (buf_len) |b| b.* = 0;
    return 0;
}
pub export fn EnumProtocolsW(_: ?*const i32, _: ?*anyopaque, buf_len: ?*u32) callconv(win_cc) i32 {
    if (buf_len) |b| b.* = 0;
    return 0;
}
pub export fn WEP() callconv(win_cc) i32 {
    return 1;
}
