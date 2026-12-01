// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka WinSock2 (ws2_32.dll), High-Res Multimedia Timers (winmm.dll), and
// XInput Gamepad (xinput1_4.dll -> Linux /dev/input/js*) Unix boundary thunks.

const std = @import("std");
const builtin = @import("builtin");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const CLOCK_MONOTONIC: c_int = 1;
const O_RDONLY: c_int = 0;
const O_NONBLOCK: c_int = 0o4000;
const O_CLOEXEC: c_int = 0o2000000;
const F_GETFL: c_int = 3;
const F_SETFL: c_int = 4;
const SOL_SOCKET_LINUX: c_int = 1;
const SOL_SOCKET_WIN: i32 = 0xFFFF;
const SO_REUSEADDR_WIN: i32 = 0x0004;
const SO_REUSEADDR_LINUX: c_int = 2;
const SO_RCVBUF_WIN: i32 = 0x1002;
const SO_RCVBUF_LINUX: c_int = 8;
const SO_SNDBUF_WIN: i32 = 0x1001;
const SO_SNDBUF_LINUX: c_int = 7;

const Timespec = extern struct { tv_sec: i64, tv_nsec: i64 };

pub const WsaData = extern struct {
    wVersion: u16,
    wHighVersion: u16,
    iMaxSockets: u16,
    iMaxUdpDg: u16,
    lpVendorInfo: ?[*]u8,
    szDescription: [257]u8,
    szSystemStatus: [129]u8,
};

pub const WinFdSet = extern struct {
    fd_count: u32,
    _pad: u32 = 0,
    fd_array: [64]usize,
};

pub const WinTimeval = extern struct {
    tv_sec: i32,
    tv_usec: i32,
};

pub const PollFd = extern struct {
    fd: c_int,
    events: i16,
    revents: i16,
};

pub const WsaPollFd = extern struct {
    fd: usize,
    events: i16,
    revents: i16,
};

pub const XInputGamepad = extern struct {
    wButtons: u16 = 0,
    bLeftTrigger: u8 = 0,
    bRightTrigger: u8 = 0,
    sThumbLX: i16 = 0,
    sThumbLY: i16 = 0,
    sThumbRX: i16 = 0,
    sThumbRY: i16 = 0,
};

pub const XInputState = extern struct {
    dwPacketNumber: u32 = 0,
    Gamepad: XInputGamepad = .{},
};

pub const XInputVibration = extern struct {
    wLeftMotorSpeed: u16 = 0,
    wRightMotorSpeed: u16 = 0,
};

pub const XInputCapabilities = extern struct {
    Type: u8 = 1, // XINPUT_DEVTYPE_GAMEPAD
    SubType: u8 = 1, // XINPUT_DEVSUBTYPE_GAMEPAD
    Flags: u16 = 0,
    Gamepad: XInputGamepad = .{},
    Vibration: XInputVibration = .{},
};

const JsEvent = extern struct {
    time: u32,
    value: i16,
    event_type: u8,
    number: u8,
};

extern "c" fn clock_gettime(clk_id: c_int, tp: *Timespec) c_int;
extern "c" fn socket(domain: c_int, sock_type: c_int, protocol: c_int) c_int;
extern "c" fn bind(fd: c_int, addr: *const anyopaque, len: u32) c_int;
extern "c" fn listen(fd: c_int, backlog: c_int) c_int;
extern "c" fn accept(fd: c_int, addr: ?*anyopaque, addrlen: ?*u32) c_int;
extern "c" fn connect(fd: c_int, addr: *const anyopaque, len: u32) c_int;
extern "c" fn send(fd: c_int, buf: [*]const u8, len: usize, flags: c_int) isize;
extern "c" fn recv(fd: c_int, buf: [*]u8, len: usize, flags: c_int) isize;
extern "c" fn sendto(fd: c_int, buf: [*]const u8, len: usize, flags: c_int, addr: ?*const anyopaque, addrlen: u32) isize;
extern "c" fn recvfrom(fd: c_int, buf: [*]u8, len: usize, flags: c_int, addr: ?*anyopaque, addrlen: ?*u32) isize;
extern "c" fn setsockopt(fd: c_int, level: c_int, optname: c_int, optval: ?*const anyopaque, optlen: u32) c_int;
extern "c" fn getsockopt(fd: c_int, level: c_int, optname: c_int, optval: ?*anyopaque, optlen: ?*u32) c_int;
extern "c" fn getsockname(fd: c_int, addr: *anyopaque, addrlen: *u32) c_int;
extern "c" fn getpeername(fd: c_int, addr: *anyopaque, addrlen: *u32) c_int;
extern "c" fn shutdown(fd: c_int, how: c_int) c_int;
extern "c" fn poll(fds: [*]PollFd, nfds: usize, timeout: c_int) c_int;
extern "c" fn fcntl(fd: c_int, cmd: c_int, ...) c_int;
extern "c" fn gethostname(name: [*]u8, len: usize) c_int;
extern "c" fn inet_addr(cp: [*:0]const u8) u32;
extern "c" fn inet_pton(af: c_int, src: [*:0]const u8, dst: *anyopaque) c_int;
extern "c" fn inet_ntop(af: c_int, src: *const anyopaque, dst: [*]u8, size: u32) ?[*:0]const u8;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;

var g_wsa_last_error: i32 = 0;
var g_timer_period_ms: u32 = 1;
var g_js_fds: [4]c_int = .{ -1, -1, -1, -1 };
var g_js_states: [4]XInputState = @splat(.{});

fn mapWinSockLevel(level: i32) c_int {
    return if (level == SOL_SOCKET_WIN) SOL_SOCKET_LINUX else level;
}

fn mapWinSockOpt(level: i32, opt: i32) c_int {
    if (level == SOL_SOCKET_WIN) {
        return switch (opt) {
            SO_REUSEADDR_WIN => SO_REUSEADDR_LINUX,
            SO_RCVBUF_WIN => SO_RCVBUF_LINUX,
            SO_SNDBUF_WIN => SO_SNDBUF_LINUX,
            else => opt,
        };
    }
    return opt;
}

// ---- WinSock2 ----
pub fn thunkWSAStartup(version: u16, wsa_data: ?*WsaData) callconv(win64_cc) i32 {
    if (wsa_data) |wd| {
        wd.* = std.mem.zeroes(WsaData);
        wd.wVersion = version;
        wd.wHighVersion = 0x0202;
        const desc = "Vodka WinSock 2.2";
        @memcpy(wd.szDescription[0..desc.len], desc);
        const stat = "Running";
        @memcpy(wd.szSystemStatus[0..stat.len], stat);
    }
    g_wsa_last_error = 0;
    return 0;
}

pub fn thunkWSACleanup() callconv(win64_cc) i32 {
    return 0;
}

pub fn thunkWSAGetLastError() callconv(win64_cc) i32 {
    return g_wsa_last_error;
}

pub fn thunkWSASetLastError(err: i32) callconv(win64_cc) void {
    g_wsa_last_error = err;
}

pub fn thunkSocket(af: i32, stype: i32, proto: i32) callconv(win64_cc) usize {
    const fd = socket(af, stype, proto);
    if (fd < 0) {
        g_wsa_last_error = 10022;
        return std.math.maxInt(usize);
    }
    return @intCast(fd);
}

pub fn thunkBind(s: usize, addr: ?*const anyopaque, len: i32) callconv(win64_cc) i32 {
    const a = addr orelse return -1;
    return if (bind(@intCast(s), a, @intCast(len)) == 0) 0 else -1;
}

pub fn thunkListen(s: usize, backlog: i32) callconv(win64_cc) i32 {
    return if (listen(@intCast(s), backlog) == 0) 0 else -1;
}

pub fn thunkAccept(s: usize, addr: ?*anyopaque, addrlen: ?*i32) callconv(win64_cc) usize {
    var ulen: u32 = if (addrlen) |al| @intCast(@max(al.*, 0)) else 0;
    const cfd = accept(@intCast(s), addr, if (addrlen != null) &ulen else null);
    if (cfd < 0) {
        g_wsa_last_error = 10035;
        return std.math.maxInt(usize);
    }
    if (addrlen) |al| al.* = @intCast(ulen);
    return @intCast(cfd);
}

pub fn thunkConnect(s: usize, addr: ?*const anyopaque, len: i32) callconv(win64_cc) i32 {
    const a = addr orelse return -1;
    return if (connect(@intCast(s), a, @intCast(len)) == 0) 0 else -1;
}

pub fn thunkSend(s: usize, buf: ?[*]const u8, len: i32, flags: i32) callconv(win64_cc) i32 {
    const b = buf orelse return -1;
    if (len < 0) return -1;
    return @intCast(send(@intCast(s), b, @intCast(len), flags));
}

pub fn thunkRecv(s: usize, buf: ?[*]u8, len: i32, flags: i32) callconv(win64_cc) i32 {
    const b = buf orelse return -1;
    if (len < 0) return -1;
    return @intCast(recv(@intCast(s), b, @intCast(len), flags));
}

pub fn thunkSendto(s: usize, buf: ?[*]const u8, len: i32, flags: i32, addr: ?*const anyopaque, addrlen: i32) callconv(win64_cc) i32 {
    const b = buf orelse return -1;
    if (len < 0) return -1;
    return @intCast(sendto(@intCast(s), b, @intCast(len), flags, addr, @intCast(@max(addrlen, 0))));
}

pub fn thunkRecvfrom(s: usize, buf: ?[*]u8, len: i32, flags: i32, addr: ?*anyopaque, addrlen: ?*i32) callconv(win64_cc) i32 {
    const b = buf orelse return -1;
    if (len < 0) return -1;
    var ulen: u32 = if (addrlen) |al| @intCast(@max(al.*, 0)) else 0;
    const n = recvfrom(@intCast(s), b, @intCast(len), flags, addr, if (addrlen != null) &ulen else null);
    if (addrlen) |al| al.* = @intCast(ulen);
    return @intCast(n);
}

pub fn thunkSetsockopt(s: usize, level: i32, optname: i32, optval: ?*const anyopaque, optlen: i32) callconv(win64_cc) i32 {
    return if (setsockopt(@intCast(s), mapWinSockLevel(level), mapWinSockOpt(level, optname), optval, @intCast(@max(optlen, 0))) == 0) 0 else -1;
}

pub fn thunkGetsockopt(s: usize, level: i32, optname: i32, optval: ?*anyopaque, optlen: ?*i32) callconv(win64_cc) i32 {
    var ulen: u32 = if (optlen) |ol| @intCast(@max(ol.*, 0)) else 0;
    const r = getsockopt(@intCast(s), mapWinSockLevel(level), mapWinSockOpt(level, optname), optval, if (optlen != null) &ulen else null);
    if (optlen) |ol| ol.* = @intCast(ulen);
    return if (r == 0) 0 else -1;
}

pub fn thunkGetsockname(s: usize, addr: ?*anyopaque, addrlen: ?*i32) callconv(win64_cc) i32 {
    const a = addr orelse return -1;
    const al = addrlen orelse return -1;
    var ulen: u32 = @intCast(@max(al.*, 0));
    const r = getsockname(@intCast(s), a, &ulen);
    al.* = @intCast(ulen);
    return if (r == 0) 0 else -1;
}

pub fn thunkGetpeername(s: usize, addr: ?*anyopaque, addrlen: ?*i32) callconv(win64_cc) i32 {
    const a = addr orelse return -1;
    const al = addrlen orelse return -1;
    var ulen: u32 = @intCast(@max(al.*, 0));
    const r = getpeername(@intCast(s), a, &ulen);
    al.* = @intCast(ulen);
    return if (r == 0) 0 else -1;
}

pub fn thunkShutdown(s: usize, how: i32) callconv(win64_cc) i32 {
    return if (shutdown(@intCast(s), how) == 0) 0 else -1;
}

pub fn thunkIoctlsocket(s: usize, cmd: i32, argp: ?*u32) callconv(win64_cc) i32 {
    const a = argp orelse return -1;
    if (@as(u32, @bitCast(cmd)) == 0x8004667E) { // FIONBIO
        const cur = fcntl(@intCast(s), F_GETFL, @as(c_int, 0));
        if (cur < 0) return -1;
        const next = if (a.* != 0) (cur | O_NONBLOCK) else (cur & ~O_NONBLOCK);
        return if (fcntl(@intCast(s), F_SETFL, next) == 0) 0 else -1;
    }
    return 0;
}

pub fn thunkSelect(_: i32, readfds: ?*WinFdSet, writefds: ?*WinFdSet, _: ?*WinFdSet, tv_opt: ?*const WinTimeval) callconv(win64_cc) i32 {
    var pfds: [128]PollFd = undefined;
    var n: usize = 0;
    if (readfds) |rf| {
        const cnt = @min(@as(usize, rf.fd_count), 64);
        for (0..cnt) |i| {
            pfds[n] = .{ .fd = @intCast(rf.fd_array[i]), .events = 0x0001, .revents = 0 }; // POLLIN
            n += 1;
        }
    }
    if (writefds) |wf| {
        const cnt = @min(@as(usize, wf.fd_count), 64);
        for (0..cnt) |i| {
            pfds[n] = .{ .fd = @intCast(wf.fd_array[i]), .events = 0x0004, .revents = 0 }; // POLLOUT
            n += 1;
        }
    }
    const timeout_ms: c_int = if (tv_opt) |tv|
        @intCast(@min(@as(i64, tv.tv_sec) * 1000 + @divTrunc(tv.tv_usec, 1000), std.math.maxInt(c_int)))
    else
        -1;
    const rc = poll(&pfds, n, timeout_ms);
    if (rc < 0) return -1;

    var p_idx: usize = 0;
    if (readfds) |rf| {
        const cnt = @min(@as(usize, rf.fd_count), 64);
        var out_n: u32 = 0;
        for (0..cnt) |i| {
            if ((pfds[p_idx].revents & 0x0001) != 0) {
                rf.fd_array[out_n] = rf.fd_array[i];
                out_n += 1;
            }
            p_idx += 1;
        }
        rf.fd_count = out_n;
    }
    if (writefds) |wf| {
        const cnt = @min(@as(usize, wf.fd_count), 64);
        var out_n: u32 = 0;
        for (0..cnt) |i| {
            if ((pfds[p_idx].revents & 0x0004) != 0) {
                wf.fd_array[out_n] = wf.fd_array[i];
                out_n += 1;
            }
            p_idx += 1;
        }
        wf.fd_count = out_n;
    }
    return rc;
}

pub fn thunkWSAPoll(fds_opt: ?[*]WsaPollFd, count: u32, timeout_ms: i32) callconv(win64_cc) i32 {
    const fds = fds_opt orelse return -1;
    const n = @min(@as(usize, count), 128);
    var pfds: [128]PollFd = undefined;
    for (0..n) |i| {
        pfds[i] = .{ .fd = @intCast(fds[i].fd), .events = fds[i].events, .revents = 0 };
    }
    const rc = poll(&pfds, n, timeout_ms);
    if (rc >= 0) {
        for (0..n) |i| fds[i].revents = pfds[i].revents;
    }
    return rc;
}

pub fn thunkHtons(v: u16) callconv(win64_cc) u16 {
    return @byteSwap(v);
}
pub fn thunkHtonl(v: u32) callconv(win64_cc) u32 {
    return @byteSwap(v);
}
pub fn thunkInetAddr(cp: ?[*:0]const u8) callconv(win64_cc) u32 {
    return inet_addr(cp orelse return 0xFFFFFFFF);
}
pub fn thunkInetPton(af: i32, src: ?[*:0]const u8, dst: ?*anyopaque) callconv(win64_cc) i32 {
    return inet_pton(af, src orelse return -1, dst orelse return -1);
}
pub fn thunkInetNtop(af: i32, src: ?*const anyopaque, dst: ?[*]u8, size: usize) callconv(win64_cc) ?[*:0]const u8 {
    return inet_ntop(af, src orelse return null, dst orelse return null, @intCast(size));
}
pub fn thunkGethostname(buf: ?[*]u8, len: i32) callconv(win64_cc) i32 {
    const b = buf orelse return -1;
    if (len <= 0) return -1;
    return if (gethostname(b, @intCast(len)) == 0) 0 else -1;
}

pub fn thunkClosesocket(s: usize) callconv(win64_cc) i32 {
    return if (close(@intCast(s)) == 0) 0 else -1;
}

// ---- WinMM High-Res Timers ----
pub fn thunkTimeGetTime() callconv(win64_cc) u32 {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(CLOCK_MONOTONIC, &ts);
    const ms: u64 = @as(u64, @intCast(@max(ts.tv_sec, 0))) * 1000 + @as(u64, @intCast(@max(ts.tv_nsec, 0))) / 1_000_000;
    return @truncate(ms);
}

pub fn thunkTimeBeginPeriod(period: u32) callconv(win64_cc) u32 {
    if (period == 0) return 97; // TIMERR_NOCANDO
    g_timer_period_ms = period;
    return 0;
}

pub fn thunkTimeEndPeriod(_: u32) callconv(win64_cc) u32 {
    return 0;
}

// ---- XInput (Linux /dev/input/js0..js3) ----
pub fn thunkXInputGetState(user_index: u32, out_state: ?*XInputState) callconv(win64_cc) u32 {
    const st = out_state orelse return 87; // ERROR_INVALID_PARAMETER
    if (user_index >= 4) return 1167; // ERROR_DEVICE_NOT_CONNECTED

    if (g_js_fds[user_index] < 0) {
        var dev_path: [32]u8 = @splat(0);
        _ = std.fmt.bufPrint(dev_path[0 .. dev_path.len - 1], "/dev/input/js{d}", .{user_index}) catch return 1167;
        const fd = open(@ptrCast(&dev_path), O_RDONLY | O_NONBLOCK | O_CLOEXEC);
        if (fd < 0) return 1167; // ERROR_DEVICE_NOT_CONNECTED
        g_js_fds[user_index] = fd;
    }

    var ev: JsEvent = undefined;
    while (read(g_js_fds[user_index], std.mem.asBytes(&ev).ptr, @sizeOf(JsEvent)) == @sizeOf(JsEvent)) {
        const et = ev.event_type & 0x7f;
        if (et == 1) {
            const bit: u16 = switch (ev.number) {
                0 => 0x1000, // A
                1 => 0x2000, // B
                2 => 0x4000, // X
                3 => 0x8000, // Y
                4 => 0x0100, // LB
                5 => 0x0200, // RB
                6 => 0x0020, // Back
                7 => 0x0010, // Start
                else => 0,
            };
            if (ev.value != 0) {
                g_js_states[user_index].Gamepad.wButtons |= bit;
            } else {
                g_js_states[user_index].Gamepad.wButtons &= ~bit;
            }
            g_js_states[user_index].dwPacketNumber +%= 1;
        } else if (et == 2) {
            switch (ev.number) {
                0 => g_js_states[user_index].Gamepad.sThumbLX = ev.value,
                1 => g_js_states[user_index].Gamepad.sThumbLY = @as(i16, 0) -| ev.value,
                3 => g_js_states[user_index].Gamepad.sThumbRX = ev.value,
                4 => g_js_states[user_index].Gamepad.sThumbRY = @as(i16, 0) -| ev.value,
                else => {},
            }
            g_js_states[user_index].dwPacketNumber +%= 1;
        }
    }
    st.* = g_js_states[user_index];
    return 0; // ERROR_SUCCESS
}

pub fn thunkXInputSetState(user_index: u32, _: ?*const XInputVibration) callconv(win64_cc) u32 {
    if (user_index >= 4 or g_js_fds[user_index] < 0) return 1167;
    return 0;
}

pub fn thunkXInputGetCapabilities(user_index: u32, _: u32, out_caps: ?*XInputCapabilities) callconv(win64_cc) u32 {
    const caps = out_caps orelse return 87;
    var tmp: XInputState = .{};
    if (thunkXInputGetState(user_index, &tmp) != 0) return 1167;
    caps.* = .{};
    return 0;
}

const dll_domain = @import("dll_domain.zig");

pub fn resolveForDomain(domain: dll_domain.DllDomain, func_name: []const u8) ?usize {
    switch (domain) {
        .audio_mm => {
            if (std.mem.eql(u8, func_name, "timeGetTime")) return @intFromPtr(&thunkTimeGetTime);
            if (std.mem.eql(u8, func_name, "timeBeginPeriod")) return @intFromPtr(&thunkTimeBeginPeriod);
            if (std.mem.eql(u8, func_name, "timeEndPeriod")) return @intFromPtr(&thunkTimeEndPeriod);
            return null;
        },
        .xinput_hid => {
            if (std.mem.eql(u8, func_name, "XInputGetState")) return @intFromPtr(&thunkXInputGetState);
            if (std.mem.eql(u8, func_name, "XInputSetState")) return @intFromPtr(&thunkXInputSetState);
            if (std.mem.eql(u8, func_name, "XInputGetCapabilities")) return @intFromPtr(&thunkXInputGetCapabilities);
            return null;
        },
        .winsock_net => {
            if (std.mem.eql(u8, func_name, "timeGetTime") or
                std.mem.eql(u8, func_name, "timeBeginPeriod") or
                std.mem.eql(u8, func_name, "timeEndPeriod") or
                std.mem.startsWith(u8, func_name, "XInput")) return null;
            return resolveNetInputThunk(func_name);
        },
        else => return null,
    }
}

pub fn resolveNetInputThunk(func_name: []const u8) ?usize {
    const map = .{
        .{ "WSAStartup", @intFromPtr(&thunkWSAStartup) },
        .{ "WSACleanup", @intFromPtr(&thunkWSACleanup) },
        .{ "WSAGetLastError", @intFromPtr(&thunkWSAGetLastError) },
        .{ "WSASetLastError", @intFromPtr(&thunkWSASetLastError) },
        .{ "socket", @intFromPtr(&thunkSocket) },
        .{ "bind", @intFromPtr(&thunkBind) },
        .{ "listen", @intFromPtr(&thunkListen) },
        .{ "accept", @intFromPtr(&thunkAccept) },
        .{ "connect", @intFromPtr(&thunkConnect) },
        .{ "send", @intFromPtr(&thunkSend) },
        .{ "recv", @intFromPtr(&thunkRecv) },
        .{ "sendto", @intFromPtr(&thunkSendto) },
        .{ "recvfrom", @intFromPtr(&thunkRecvfrom) },
        .{ "setsockopt", @intFromPtr(&thunkSetsockopt) },
        .{ "getsockopt", @intFromPtr(&thunkGetsockopt) },
        .{ "getsockname", @intFromPtr(&thunkGetsockname) },
        .{ "getpeername", @intFromPtr(&thunkGetpeername) },
        .{ "shutdown", @intFromPtr(&thunkShutdown) },
        .{ "ioctlsocket", @intFromPtr(&thunkIoctlsocket) },
        .{ "select", @intFromPtr(&thunkSelect) },
        .{ "WSAPoll", @intFromPtr(&thunkWSAPoll) },
        .{ "htons", @intFromPtr(&thunkHtons) },
        .{ "ntohs", @intFromPtr(&thunkHtons) },
        .{ "htonl", @intFromPtr(&thunkHtonl) },
        .{ "ntohl", @intFromPtr(&thunkHtonl) },
        .{ "inet_addr", @intFromPtr(&thunkInetAddr) },
        .{ "inet_pton", @intFromPtr(&thunkInetPton) },
        .{ "inet_ntop", @intFromPtr(&thunkInetNtop) },
        .{ "gethostname", @intFromPtr(&thunkGethostname) },
        .{ "closesocket", @intFromPtr(&thunkClosesocket) },
        .{ "timeGetTime", @intFromPtr(&thunkTimeGetTime) },
        .{ "timeBeginPeriod", @intFromPtr(&thunkTimeBeginPeriod) },
        .{ "timeEndPeriod", @intFromPtr(&thunkTimeEndPeriod) },
        .{ "XInputGetState", @intFromPtr(&thunkXInputGetState) },
        .{ "XInputSetState", @intFromPtr(&thunkXInputSetState) },
        .{ "XInputGetCapabilities", @intFromPtr(&thunkXInputGetCapabilities) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }
    return null;
}

test "net_input_thunks live loopback TCP socket, select, WinMM timers, and XInput bounds" {
    var wd: WsaData = undefined;
    try std.testing.expectEqual(@as(i32, 0), thunkWSAStartup(0x0202, &wd));
    try std.testing.expectEqual(@as(u16, 0x0202), wd.wHighVersion);
    try std.testing.expectEqual(@as(u32, 0), thunkTimeBeginPeriod(1));
    _ = thunkTimeGetTime();
    var st: XInputState = .{};
    try std.testing.expectEqual(@as(u32, 1167), thunkXInputGetState(5, &st));

    // Real TCP loopback test: socket -> bind(ephemeral) -> listen -> connect -> accept -> send -> select -> recv
    const SockAddrIn = extern struct { family: u16, port: u16, addr: u32, zero: [8]u8 = @splat(0) };
    const srv = thunkSocket(2, 1, 0); // AF_INET, SOCK_STREAM
    if (srv != std.math.maxInt(usize)) {
        defer _ = thunkClosesocket(srv);
        var reuse: i32 = 1;
        _ = thunkSetsockopt(srv, SOL_SOCKET_WIN, SO_REUSEADDR_WIN, &reuse, @sizeOf(i32));
        var sin = SockAddrIn{ .family = 2, .port = 0, .addr = thunkInetAddr("127.0.0.1") };
        if (thunkBind(srv, &sin, @sizeOf(SockAddrIn)) == 0 and thunkListen(srv, 4) == 0) {
            var slen: i32 = @sizeOf(SockAddrIn);
            try std.testing.expectEqual(@as(i32, 0), thunkGetsockname(srv, &sin, &slen));
            const cli = thunkSocket(2, 1, 0);
            defer _ = thunkClosesocket(cli);
            try std.testing.expectEqual(@as(i32, 0), thunkConnect(cli, &sin, @sizeOf(SockAddrIn)));
            const acc = thunkAccept(srv, null, null);
            try std.testing.expect(acc != std.math.maxInt(usize));
            defer _ = thunkClosesocket(acc);

            const msg = "VODKA_NET_OK";
            try std.testing.expectEqual(@as(i32, msg.len), thunkSend(cli, msg.ptr, msg.len, 0));
            var rfds = WinFdSet{ .fd_count = 1, .fd_array = @splat(0) };
            rfds.fd_array[0] = acc;
            const tv = WinTimeval{ .tv_sec = 1, .tv_usec = 0 };
            try std.testing.expectEqual(@as(i32, 1), thunkSelect(0, &rfds, null, null, &tv));
            var rbuf: [32]u8 = @splat(0);
            try std.testing.expectEqual(@as(i32, msg.len), thunkRecv(acc, &rbuf, 32, 0));
            try std.testing.expectEqualStrings(msg, rbuf[0..msg.len]);
        }
    }
}
