// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka WinSock2 (ws2_32.dll), High-Res Multimedia Timers (winmm.dll), and
// XInput Gamepad (xinput1_4.dll -> Linux /dev/input/event* evdev + FF_RUMBLE
// with /dev/input/js* fallback) Unix boundary thunks.

const std = @import("std");
const builtin = @import("builtin");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const CLOCK_MONOTONIC: c_int = 1;
const O_RDONLY: c_int = 0;
const O_RDWR: c_int = 2;
const O_NONBLOCK: c_int = 0o4000;
const O_CLOEXEC: c_int = 0o2000000;
const F_GETFL: c_int = 3;
const F_SETFL: c_int = 4;
// Linux says SOL_SOCKET is 1; Windows says it's 0xFFFF because Microsoft apparently picked socket constants by throwing darts at a flaming bingo wheel.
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

// Linux evdev ABI constants & structures
pub const EV_KEY: u16 = 0x01;
pub const EV_ABS: u16 = 0x03;
pub const EV_FF: u16 = 0x15;

pub const BTN_SOUTH: u16 = 0x130;
pub const BTN_EAST: u16 = 0x131;
pub const BTN_NORTH: u16 = 0x133;
pub const BTN_WEST: u16 = 0x134;
pub const BTN_TL: u16 = 0x136;
pub const BTN_TR: u16 = 0x137;
pub const BTN_TL2: u16 = 0x138;
pub const BTN_TR2: u16 = 0x139;
pub const BTN_SELECT: u16 = 0x13A;
pub const BTN_START: u16 = 0x13B;
pub const BTN_THUMBL: u16 = 0x13D;
pub const BTN_THUMBR: u16 = 0x13E;
pub const BTN_DPAD_UP: u16 = 0x220;
pub const BTN_DPAD_DOWN: u16 = 0x221;
pub const BTN_DPAD_LEFT: u16 = 0x222;
pub const BTN_DPAD_RIGHT: u16 = 0x223;

pub const ABS_X: u16 = 0x00;
pub const ABS_Y: u16 = 0x01;
pub const ABS_Z: u16 = 0x02;
pub const ABS_RX: u16 = 0x03;
pub const ABS_RY: u16 = 0x04;
pub const ABS_RZ: u16 = 0x05;
pub const ABS_HAT0X: u16 = 0x10;
pub const ABS_HAT0Y: u16 = 0x11;

pub const FF_RUMBLE: u16 = 0x50;

pub const XINPUT_GAMEPAD_DPAD_UP: u16 = 0x0001;
pub const XINPUT_GAMEPAD_DPAD_DOWN: u16 = 0x0002;
pub const XINPUT_GAMEPAD_DPAD_LEFT: u16 = 0x0004;
pub const XINPUT_GAMEPAD_DPAD_RIGHT: u16 = 0x0008;
pub const XINPUT_GAMEPAD_START: u16 = 0x0010;
pub const XINPUT_GAMEPAD_BACK: u16 = 0x0020;
pub const XINPUT_GAMEPAD_LEFT_THUMB: u16 = 0x0040;
pub const XINPUT_GAMEPAD_RIGHT_THUMB: u16 = 0x0080;
pub const XINPUT_GAMEPAD_LEFT_SHOULDER: u16 = 0x0100;
pub const XINPUT_GAMEPAD_RIGHT_SHOULDER: u16 = 0x0200;
pub const XINPUT_GAMEPAD_A: u16 = 0x1000;
pub const XINPUT_GAMEPAD_B: u16 = 0x2000;
pub const XINPUT_GAMEPAD_X: u16 = 0x4000;
pub const XINPUT_GAMEPAD_Y: u16 = 0x8000;
pub const XINPUT_CAPS_FFB_SUPPORTED: u16 = 0x0004;

pub const InputEvent = extern struct {
    tv_sec: isize = 0,
    tv_usec: isize = 0,
    event_type: u16 = 0,
    code: u16 = 0,
    value: i32 = 0,
};

pub const InputAbsInfo = extern struct {
    value: i32 = 0,
    minimum: i32 = -32768,
    maximum: i32 = 32767,
    fuzz: i32 = 0,
    flat: i32 = 0,
    resolution: i32 = 0,
};

pub const FfTrigger = extern struct {
    button: u16 = 0,
    interval: u16 = 0,
};

pub const FfReplay = extern struct {
    length: u16 = 0,
    delay: u16 = 0,
};

pub const FfEnvelope = extern struct {
    attack_length: u16 = 0,
    attack_level: u16 = 0,
    fade_length: u16 = 0,
    fade_level: u16 = 0,
};

pub const FfPeriodicEffect = extern struct {
    waveform: u16 = 0,
    period: u16 = 0,
    magnitude: i16 = 0,
    offset: i16 = 0,
    phase: u16 = 0,
    envelope: FfEnvelope = .{},
    custom_len: u32 = 0,
    custom_data: ?*i16 = null,
};

pub const FfRumbleEffect = extern struct {
    strong_magnitude: u16 = 0,
    weak_magnitude: u16 = 0,
};

pub const FfEffectUnion = extern union {
    periodic: FfPeriodicEffect,
    rumble: FfRumbleEffect,
};

pub const FfEffect = extern struct {
    effect_type: u16 = FF_RUMBLE,
    id: i16 = -1,
    direction: u16 = 0,
    trigger: FfTrigger = .{},
    replay: FfReplay = .{},
    u: FfEffectUnion = .{ .rumble = .{} },
};

fn linuxIoc(dir: u32, ioc_type: u8, nr: u32, size: u32) c_ulong {
    return @as(c_ulong, (dir << 30) | (size << 16) | (@as(u32, ioc_type) << 8) | nr);
}

fn eviocgbit(ev: u32, len: u32) c_ulong {
    return linuxIoc(2, 'E', 0x20 + ev, len);
}

fn eviocgabs(abs_code: u32) c_ulong {
    return linuxIoc(2, 'E', 0x40 + abs_code, @sizeOf(InputAbsInfo));
}

const EVIOCSFF: c_ulong = linuxIoc(1, 'E', 0x80, @sizeOf(FfEffect));

pub const GamepadBackend = enum(u8) { none, evdev, js };

pub const GamepadSlot = struct {
    backend: GamepadBackend = .none,
    fd: c_int = -1,
    event_node: i32 = -1,
    can_write: bool = false,
    has_rumble: bool = false,
    ff_effect_id: i16 = -1,
    abs_x: InputAbsInfo = .{},
    abs_y: InputAbsInfo = .{},
    abs_z: InputAbsInfo = .{ .minimum = 0, .maximum = 255 },
    abs_rx: InputAbsInfo = .{},
    abs_ry: InputAbsInfo = .{},
    abs_rz: InputAbsInfo = .{ .minimum = 0, .maximum = 255 },
    state: XInputState = .{},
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
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn ioctl(fd: c_int, request: c_ulong, ...) c_int;

var g_wsa_last_error: i32 = 0;
var g_timer_period_ms: u32 = 1;
var g_gamepads: [4]GamepadSlot = @splat(.{});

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

fn socketToFd(s: usize) ?c_int {
    if (s == std.math.maxInt(usize) or s > @as(usize, std.math.maxInt(c_int))) {
        g_wsa_last_error = 10038; // WSAENOTSOCK
        return null;
    }
    return @intCast(s);
}

fn socketToPollFd(s: usize) c_int {
    if (s == std.math.maxInt(usize) or s > @as(usize, std.math.maxInt(c_int))) return -1;
    return @intCast(s);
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
    const fd = socketToFd(s) orelse return -1;
    const a = addr orelse return -1;
    if (len < 0) return -1;
    return if (bind(fd, a, @intCast(len)) == 0) 0 else -1;
}

pub fn thunkListen(s: usize, backlog: i32) callconv(win64_cc) i32 {
    const fd = socketToFd(s) orelse return -1;
    return if (listen(fd, backlog) == 0) 0 else -1;
}

pub fn thunkAccept(s: usize, addr: ?*anyopaque, addrlen: ?*i32) callconv(win64_cc) usize {
    const fd = socketToFd(s) orelse return std.math.maxInt(usize);
    var ulen: u32 = if (addrlen) |al| @intCast(@max(al.*, 0)) else 0;
    const cfd = accept(fd, addr, if (addrlen != null) &ulen else null);
    if (cfd < 0) {
        g_wsa_last_error = 10035;
        return std.math.maxInt(usize);
    }
    if (addrlen) |al| al.* = @intCast(@min(ulen, @as(u32, std.math.maxInt(i32))));
    return @intCast(cfd);
}

pub fn thunkConnect(s: usize, addr: ?*const anyopaque, len: i32) callconv(win64_cc) i32 {
    const fd = socketToFd(s) orelse return -1;
    const a = addr orelse return -1;
    if (len < 0) return -1;
    return if (connect(fd, a, @intCast(len)) == 0) 0 else -1;
}

pub fn thunkSend(s: usize, buf: ?[*]const u8, len: i32, flags: i32) callconv(win64_cc) i32 {
    const fd = socketToFd(s) orelse return -1;
    const b = buf orelse return -1;
    if (len < 0) return -1;
    return @intCast(send(fd, b, @intCast(len), flags));
}

pub fn thunkRecv(s: usize, buf: ?[*]u8, len: i32, flags: i32) callconv(win64_cc) i32 {
    const fd = socketToFd(s) orelse return -1;
    const b = buf orelse return -1;
    if (len < 0) return -1;
    return @intCast(recv(fd, b, @intCast(len), flags));
}

pub fn thunkSendto(s: usize, buf: ?[*]const u8, len: i32, flags: i32, addr: ?*const anyopaque, addrlen: i32) callconv(win64_cc) i32 {
    const fd = socketToFd(s) orelse return -1;
    const b = buf orelse return -1;
    if (len < 0) return -1;
    return @intCast(sendto(fd, b, @intCast(len), flags, addr, @intCast(@max(addrlen, 0))));
}

pub fn thunkRecvfrom(s: usize, buf: ?[*]u8, len: i32, flags: i32, addr: ?*anyopaque, addrlen: ?*i32) callconv(win64_cc) i32 {
    const fd = socketToFd(s) orelse return -1;
    const b = buf orelse return -1;
    if (len < 0) return -1;
    var ulen: u32 = if (addrlen) |al| @intCast(@max(al.*, 0)) else 0;
    const n = recvfrom(fd, b, @intCast(len), flags, addr, if (addrlen != null) &ulen else null);
    if (addrlen) |al| al.* = @intCast(@min(ulen, @as(u32, std.math.maxInt(i32))));
    return @intCast(n);
}

pub fn thunkSetsockopt(s: usize, level: i32, optname: i32, optval: ?*const anyopaque, optlen: i32) callconv(win64_cc) i32 {
    const fd = socketToFd(s) orelse return -1;
    return if (setsockopt(fd, mapWinSockLevel(level), mapWinSockOpt(level, optname), optval, @intCast(@max(optlen, 0))) == 0) 0 else -1;
}

pub fn thunkGetsockopt(s: usize, level: i32, optname: i32, optval: ?*anyopaque, optlen: ?*i32) callconv(win64_cc) i32 {
    const fd = socketToFd(s) orelse return -1;
    var ulen: u32 = if (optlen) |ol| @intCast(@max(ol.*, 0)) else 0;
    const r = getsockopt(fd, mapWinSockLevel(level), mapWinSockOpt(level, optname), optval, if (optlen != null) &ulen else null);
    if (optlen) |ol| ol.* = @intCast(@min(ulen, @as(u32, std.math.maxInt(i32))));
    return if (r == 0) 0 else -1;
}

pub fn thunkGetsockname(s: usize, addr: ?*anyopaque, addrlen: ?*i32) callconv(win64_cc) i32 {
    const fd = socketToFd(s) orelse return -1;
    const a = addr orelse return -1;
    const al = addrlen orelse return -1;
    var ulen: u32 = @intCast(@max(al.*, 0));
    const r = getsockname(fd, a, &ulen);
    al.* = @intCast(@min(ulen, @as(u32, std.math.maxInt(i32))));
    return if (r == 0) 0 else -1;
}

pub fn thunkGetpeername(s: usize, addr: ?*anyopaque, addrlen: ?*i32) callconv(win64_cc) i32 {
    const fd = socketToFd(s) orelse return -1;
    const a = addr orelse return -1;
    const al = addrlen orelse return -1;
    var ulen: u32 = @intCast(@max(al.*, 0));
    const r = getpeername(fd, a, &ulen);
    al.* = @intCast(@min(ulen, @as(u32, std.math.maxInt(i32))));
    return if (r == 0) 0 else -1;
}

pub fn thunkShutdown(s: usize, how: i32) callconv(win64_cc) i32 {
    const fd = socketToFd(s) orelse return -1;
    return if (shutdown(fd, how) == 0) 0 else -1;
}

pub fn thunkIoctlsocket(s: usize, cmd: i32, argp: ?*u32) callconv(win64_cc) i32 {
    const fd = socketToFd(s) orelse return -1;
    const a = argp orelse return -1;
    if (@as(u32, @bitCast(cmd)) == 0x8004667E) { // FIONBIO
        const cur = fcntl(fd, F_GETFL, @as(c_int, 0));
        if (cur < 0) return -1;
        const next = if (a.* != 0) (cur | O_NONBLOCK) else (cur & ~O_NONBLOCK);
        return if (fcntl(fd, F_SETFL, next) == 0) 0 else -1;
    }
    return 0;
}

pub fn thunkSelect(_: i32, readfds: ?*WinFdSet, writefds: ?*WinFdSet, _: ?*WinFdSet, tv_opt: ?*const WinTimeval) callconv(win64_cc) i32 {
    var pfds: [128]PollFd = undefined;
    var n: usize = 0;
    if (readfds) |rf| {
        const cnt = @min(@as(usize, rf.fd_count), 64);
        for (0..cnt) |i| {
            pfds[n] = .{ .fd = socketToPollFd(rf.fd_array[i]), .events = 0x0001, .revents = 0 }; // POLLIN
            n += 1;
        }
    }
    if (writefds) |wf| {
        const cnt = @min(@as(usize, wf.fd_count), 64);
        for (0..cnt) |i| {
            pfds[n] = .{ .fd = socketToPollFd(wf.fd_array[i]), .events = 0x0004, .revents = 0 }; // POLLOUT
            n += 1;
        }
    }
    const timeout_ms: c_int = if (tv_opt) |tv| blk: {
        const ms64 = @as(i64, tv.tv_sec) *| 1000 +| @divTrunc(@as(i64, tv.tv_usec), 1000);
        break :blk @intCast(std.math.clamp(ms64, 0, std.math.maxInt(c_int)));
    } else -1;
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
        pfds[i] = .{ .fd = socketToPollFd(fds[i].fd), .events = fds[i].events, .revents = 0 };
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
    return inet_ntop(af, src orelse return null, dst orelse return null, @intCast(@min(size, std.math.maxInt(u32))));
}
pub fn thunkGethostname(buf: ?[*]u8, len: i32) callconv(win64_cc) i32 {
    const b = buf orelse return -1;
    if (len <= 0) return -1;
    return if (gethostname(b, @intCast(len)) == 0) 0 else -1;
}

pub fn thunkClosesocket(s: usize) callconv(win64_cc) i32 {
    const fd = socketToFd(s) orelse return -1;
    return if (close(fd) == 0) 0 else -1;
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

// ---- XInput (Linux /dev/input/event* evdev + FF_RUMBLE with /dev/input/js* fallback) ----

fn testBit(bits: []const u8, bit: usize) bool {
    const byte_idx = bit / 8;
    if (byte_idx >= bits.len) return false;
    return (bits[byte_idx] & (@as(u8, 1) << @intCast(bit % 8))) != 0;
}

pub fn normalizeStickAxis(value: i32, info: InputAbsInfo, invert: bool) i16 {
    const min_v: i64 = info.minimum;
    const max_v: i64 = info.maximum;
    if (max_v <= min_v) return 0;
    const clamped: i64 = @max(min_v, @min(max_v, @as(i64, value)));
    const span: i64 = max_v - min_v;
    const rel: i64 = clamped - min_v;
    // Map [0, span] -> [-32768, 32767]
    var scaled: i64 = @divTrunc(rel * 65535, span) - 32768;
    if (invert) {
        scaled = -scaled;
        if (scaled > 32767) scaled = 32767;
        if (scaled < -32768) scaled = -32768;
    }
    return @intCast(@max(-32768, @min(32767, scaled)));
}

pub fn normalizeTriggerAxis(value: i32, info: InputAbsInfo) u8 {
    const min_v: i64 = info.minimum;
    const max_v: i64 = info.maximum;
    if (max_v <= min_v) return 0;
    const clamped: i64 = @max(min_v, @min(max_v, @as(i64, value)));
    const scaled: i64 = @divTrunc((clamped - min_v) * 255, max_v - min_v);
    return @intCast(@max(0, @min(255, scaled)));
}

pub fn buildRumbleEffect(effect_id: i16, vib: XInputVibration) FfEffect {
    const active = vib.wLeftMotorSpeed != 0 or vib.wRightMotorSpeed != 0;
    return .{
        .effect_type = FF_RUMBLE,
        .id = effect_id,
        .direction = 0,
        .trigger = .{},
        .replay = .{ .length = if (active) 0xFFFF else 0, .delay = 0 },
        .u = .{ .rumble = .{
            .strong_magnitude = vib.wLeftMotorSpeed,
            .weak_magnitude = vib.wRightMotorSpeed,
        } },
    };
}

pub fn buildRumblePlayEvent(effect_id: i16, active: bool) InputEvent {
    return .{
        .tv_sec = 0,
        .tv_usec = 0,
        .event_type = EV_FF,
        .code = @bitCast(effect_id),
        .value = if (active) 1 else 0,
    };
}

// Map evdev buttons and FF_RUMBLE cleanly so a DualSense stops pretending to be a haunted flight stick from 1997 when all you wanted to do was press X and feel the goddamn controller vibrate.
pub fn applyEvdevEvent(slot: *GamepadSlot, ev: InputEvent) void {
    if (ev.event_type == EV_KEY) {
        if (ev.code == BTN_TL2) {
            slot.state.Gamepad.bLeftTrigger = if (ev.value != 0) 255 else 0;
            slot.state.dwPacketNumber +%= 1;
            return;
        }
        if (ev.code == BTN_TR2) {
            slot.state.Gamepad.bRightTrigger = if (ev.value != 0) 255 else 0;
            slot.state.dwPacketNumber +%= 1;
            return;
        }
        const bit: u16 = switch (ev.code) {
            BTN_SOUTH => XINPUT_GAMEPAD_A,
            BTN_EAST => XINPUT_GAMEPAD_B,
            BTN_WEST => XINPUT_GAMEPAD_X,
            BTN_NORTH => XINPUT_GAMEPAD_Y,
            BTN_TL => XINPUT_GAMEPAD_LEFT_SHOULDER,
            BTN_TR => XINPUT_GAMEPAD_RIGHT_SHOULDER,
            BTN_SELECT => XINPUT_GAMEPAD_BACK,
            BTN_START => XINPUT_GAMEPAD_START,
            BTN_THUMBL => XINPUT_GAMEPAD_LEFT_THUMB,
            BTN_THUMBR => XINPUT_GAMEPAD_RIGHT_THUMB,
            BTN_DPAD_UP => XINPUT_GAMEPAD_DPAD_UP,
            BTN_DPAD_DOWN => XINPUT_GAMEPAD_DPAD_DOWN,
            BTN_DPAD_LEFT => XINPUT_GAMEPAD_DPAD_LEFT,
            BTN_DPAD_RIGHT => XINPUT_GAMEPAD_DPAD_RIGHT,
            else => 0,
        };
        if (bit != 0) {
            if (ev.value != 0) {
                slot.state.Gamepad.wButtons |= bit;
            } else {
                slot.state.Gamepad.wButtons &= ~bit;
            }
            slot.state.dwPacketNumber +%= 1;
        }
    } else if (ev.event_type == EV_ABS) {
        switch (ev.code) {
            ABS_X => slot.state.Gamepad.sThumbLX = normalizeStickAxis(ev.value, slot.abs_x, false),
            ABS_Y => slot.state.Gamepad.sThumbLY = normalizeStickAxis(ev.value, slot.abs_y, true),
            ABS_Z => slot.state.Gamepad.bLeftTrigger = normalizeTriggerAxis(ev.value, slot.abs_z),
            ABS_RX => slot.state.Gamepad.sThumbRX = normalizeStickAxis(ev.value, slot.abs_rx, false),
            ABS_RY => slot.state.Gamepad.sThumbRY = normalizeStickAxis(ev.value, slot.abs_ry, true),
            ABS_RZ => slot.state.Gamepad.bRightTrigger = normalizeTriggerAxis(ev.value, slot.abs_rz),
            ABS_HAT0X => {
                slot.state.Gamepad.wButtons &= ~(XINPUT_GAMEPAD_DPAD_LEFT | XINPUT_GAMEPAD_DPAD_RIGHT);
                if (ev.value < 0) slot.state.Gamepad.wButtons |= XINPUT_GAMEPAD_DPAD_LEFT;
                if (ev.value > 0) slot.state.Gamepad.wButtons |= XINPUT_GAMEPAD_DPAD_RIGHT;
            },
            ABS_HAT0Y => {
                slot.state.Gamepad.wButtons &= ~(XINPUT_GAMEPAD_DPAD_UP | XINPUT_GAMEPAD_DPAD_DOWN);
                if (ev.value < 0) slot.state.Gamepad.wButtons |= XINPUT_GAMEPAD_DPAD_UP;
                if (ev.value > 0) slot.state.Gamepad.wButtons |= XINPUT_GAMEPAD_DPAD_DOWN;
            },
            else => return,
        }
        slot.state.dwPacketNumber +%= 1;
    }
}

fn isEventNodeClaimed(node_idx: i32) bool {
    for (g_gamepads) |slot| {
        if (slot.backend == .evdev and slot.fd >= 0 and slot.event_node == node_idx) return true;
    }
    return false;
}

fn tryOpenEvdevSlot(slot: *GamepadSlot) bool {
    if (builtin.os.tag != .linux) return false;
    var path_buf: [32]u8 = @splat(0);
    var ev_idx: i32 = 0;
    while (ev_idx < 64) : (ev_idx += 1) {
        if (isEventNodeClaimed(ev_idx)) continue;
        @memset(&path_buf, 0);
        _ = std.fmt.bufPrint(path_buf[0 .. path_buf.len - 1], "/dev/input/event{d}", .{ev_idx}) catch continue;

        var can_write = true;
        var fd = open(@ptrCast(&path_buf), O_RDWR | O_NONBLOCK | O_CLOEXEC);
        if (fd < 0) {
            can_write = false;
            fd = open(@ptrCast(&path_buf), O_RDONLY | O_NONBLOCK | O_CLOEXEC);
        }
        if (fd < 0) continue;

        var ev_bits: [4]u8 = @splat(0);
        var key_bits: [96]u8 = @splat(0);
        const ok_ev = ioctl(fd, eviocgbit(0, ev_bits.len), &ev_bits) >= 0;
        const ok_key = ioctl(fd, eviocgbit(EV_KEY, key_bits.len), &key_bits) >= 0;
        if (!ok_ev or !ok_key or !testBit(&ev_bits, EV_KEY) or !testBit(&ev_bits, EV_ABS) or !testBit(&key_bits, BTN_SOUTH)) {
            _ = close(fd);
            continue;
        }

        var ff_bits: [16]u8 = @splat(0);
        const has_rumble = testBit(&ev_bits, EV_FF) and
            ioctl(fd, eviocgbit(EV_FF, ff_bits.len), &ff_bits) >= 0 and
            testBit(&ff_bits, FF_RUMBLE);

        var s = GamepadSlot{
            .backend = .evdev,
            .fd = fd,
            .event_node = ev_idx,
            .can_write = can_write,
            .has_rumble = has_rumble,
        };
        _ = ioctl(fd, eviocgabs(ABS_X), &s.abs_x);
        _ = ioctl(fd, eviocgabs(ABS_Y), &s.abs_y);
        _ = ioctl(fd, eviocgabs(ABS_Z), &s.abs_z);
        _ = ioctl(fd, eviocgabs(ABS_RX), &s.abs_rx);
        _ = ioctl(fd, eviocgabs(ABS_RY), &s.abs_ry);
        _ = ioctl(fd, eviocgabs(ABS_RZ), &s.abs_rz);
        slot.* = s;
        return true;
    }
    return false;
}

fn ensureGamepadOpen(user_index: u32) bool {
    const slot = &g_gamepads[user_index];
    if (slot.fd >= 0 and slot.backend != .none) return true;
    if (tryOpenEvdevSlot(slot)) return true;

    // Fallback to legacy /dev/input/jsN interface
    var dev_path: [32]u8 = @splat(0);
    _ = std.fmt.bufPrint(dev_path[0 .. dev_path.len - 1], "/dev/input/js{d}", .{user_index}) catch return false;
    const fd = open(@ptrCast(&dev_path), O_RDONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return false;
    slot.* = .{ .backend = .js, .fd = fd };
    return true;
}

pub fn thunkXInputGetState(user_index: u32, out_state: ?*XInputState) callconv(win64_cc) u32 {
    const st = out_state orelse return 87; // ERROR_INVALID_PARAMETER
    if (user_index >= 4) return 1167; // ERROR_DEVICE_NOT_CONNECTED

    if (!ensureGamepadOpen(user_index)) return 1167;
    const slot = &g_gamepads[user_index];

    if (slot.backend == .evdev) {
        var ev: InputEvent = undefined;
        while (read(slot.fd, std.mem.asBytes(&ev).ptr, @sizeOf(InputEvent)) == @sizeOf(InputEvent)) {
            applyEvdevEvent(slot, ev);
        }
    } else if (slot.backend == .js) {
        var ev: JsEvent = undefined;
        while (read(slot.fd, std.mem.asBytes(&ev).ptr, @sizeOf(JsEvent)) == @sizeOf(JsEvent)) {
            const et = ev.event_type & 0x7f;
            if (et == 1) {
                const bit: u16 = switch (ev.number) {
                    0 => XINPUT_GAMEPAD_A,
                    1 => XINPUT_GAMEPAD_B,
                    2 => XINPUT_GAMEPAD_X,
                    3 => XINPUT_GAMEPAD_Y,
                    4 => XINPUT_GAMEPAD_LEFT_SHOULDER,
                    5 => XINPUT_GAMEPAD_RIGHT_SHOULDER,
                    6 => XINPUT_GAMEPAD_BACK,
                    7 => XINPUT_GAMEPAD_START,
                    else => 0,
                };
                if (ev.value != 0) {
                    slot.state.Gamepad.wButtons |= bit;
                } else {
                    slot.state.Gamepad.wButtons &= ~bit;
                }
                slot.state.dwPacketNumber +%= 1;
            } else if (et == 2) {
                switch (ev.number) {
                    0 => slot.state.Gamepad.sThumbLX = ev.value,
                    1 => slot.state.Gamepad.sThumbLY = @as(i16, 0) -| ev.value,
                    3 => slot.state.Gamepad.sThumbRX = ev.value,
                    4 => slot.state.Gamepad.sThumbRY = @as(i16, 0) -| ev.value,
                    else => {},
                }
                slot.state.dwPacketNumber +%= 1;
            }
        }
    }
    st.* = slot.state;
    return 0; // ERROR_SUCCESS
}

pub fn thunkXInputSetState(user_index: u32, vib_opt: ?*const XInputVibration) callconv(win64_cc) u32 {
    if (user_index >= 4) return 1167;
    const slot = &g_gamepads[user_index];
    if (slot.fd < 0 or slot.backend == .none) return 1167;
    const vib = vib_opt orelse return 87;

    if (slot.backend == .evdev and slot.has_rumble and slot.can_write) {
        var eff = buildRumbleEffect(slot.ff_effect_id, vib.*);
        if (ioctl(slot.fd, EVIOCSFF, &eff) >= 0) {
            slot.ff_effect_id = eff.id;
            const active = vib.wLeftMotorSpeed != 0 or vib.wRightMotorSpeed != 0;
            const play_ev = buildRumblePlayEvent(eff.id, active);
            _ = write(slot.fd, std.mem.asBytes(&play_ev).ptr, @sizeOf(InputEvent));
        }
    }
    return 0;
}

pub fn thunkXInputGetCapabilities(user_index: u32, _: u32, out_caps: ?*XInputCapabilities) callconv(win64_cc) u32 {
    const caps = out_caps orelse return 87;
    var tmp: XInputState = .{};
    if (thunkXInputGetState(user_index, &tmp) != 0) return 1167;
    const slot = &g_gamepads[user_index];
    caps.* = .{
        .Type = 1,
        .SubType = 1,
        .Flags = if (slot.has_rumble) XINPUT_CAPS_FFB_SUPPORTED else 0,
        .Gamepad = .{
            .wButtons = 0xF3FF,
            .bLeftTrigger = 0xFF,
            .bRightTrigger = 0xFF,
            .sThumbLX = -64,
            .sThumbLY = -64,
            .sThumbRX = -64,
            .sThumbRY = -64,
        },
        .Vibration = if (slot.has_rumble)
            .{ .wLeftMotorSpeed = 0xFFFF, .wRightMotorSpeed = 0xFFFF }
        else
            .{},
    };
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

test "net_input_thunks evdev DualSense, Xbox, Switch Pro mapping and FF_RUMBLE ioctl structs" {
    if (@sizeOf(usize) == 8) {
        try std.testing.expectEqual(@as(usize, 24), @sizeOf(InputEvent));
        try std.testing.expectEqual(@as(usize, 48), @sizeOf(FfEffect));
    }

    // 1. Sony DualSense / DualShock 4 profile (unsigned 0..255 axes)
    var dualsense = GamepadSlot{
        .backend = .evdev,
        .has_rumble = true,
        .abs_x = .{ .minimum = 0, .maximum = 255 },
        .abs_y = .{ .minimum = 0, .maximum = 255 },
        .abs_z = .{ .minimum = 0, .maximum = 255 },
        .abs_rx = .{ .minimum = 0, .maximum = 255 },
        .abs_ry = .{ .minimum = 0, .maximum = 255 },
        .abs_rz = .{ .minimum = 0, .maximum = 255 },
    };
    applyEvdevEvent(&dualsense, .{ .event_type = EV_KEY, .code = BTN_SOUTH, .value = 1 }); // Cross -> A
    applyEvdevEvent(&dualsense, .{ .event_type = EV_KEY, .code = BTN_WEST, .value = 1 }); // Square -> X
    applyEvdevEvent(&dualsense, .{ .event_type = EV_KEY, .code = BTN_NORTH, .value = 1 }); // Triangle -> Y
    applyEvdevEvent(&dualsense, .{ .event_type = EV_KEY, .code = BTN_TL, .value = 1 }); // L1 -> LB
    applyEvdevEvent(&dualsense, .{ .event_type = EV_ABS, .code = ABS_X, .value = 255 }); // Full right
    applyEvdevEvent(&dualsense, .{ .event_type = EV_ABS, .code = ABS_Y, .value = 0 }); // Full up (inverted -> +32767)
    applyEvdevEvent(&dualsense, .{ .event_type = EV_ABS, .code = ABS_RZ, .value = 255 }); // Full R2
    applyEvdevEvent(&dualsense, .{ .event_type = EV_ABS, .code = ABS_HAT0Y, .value = -1 }); // D-pad up

    try std.testing.expectEqual(
        XINPUT_GAMEPAD_A | XINPUT_GAMEPAD_X | XINPUT_GAMEPAD_Y | XINPUT_GAMEPAD_LEFT_SHOULDER | XINPUT_GAMEPAD_DPAD_UP,
        dualsense.state.Gamepad.wButtons,
    );
    try std.testing.expectEqual(@as(i16, 32767), dualsense.state.Gamepad.sThumbLX);
    try std.testing.expectEqual(@as(i16, 32767), dualsense.state.Gamepad.sThumbLY);
    try std.testing.expectEqual(@as(u8, 255), dualsense.state.Gamepad.bRightTrigger);
    try std.testing.expect(dualsense.state.dwPacketNumber >= 8);

    // Release D-pad and button
    applyEvdevEvent(&dualsense, .{ .event_type = EV_ABS, .code = ABS_HAT0Y, .value = 0 });
    applyEvdevEvent(&dualsense, .{ .event_type = EV_KEY, .code = BTN_SOUTH, .value = 0 });
    try std.testing.expectEqual(@as(u16, 0), dualsense.state.Gamepad.wButtons & (XINPUT_GAMEPAD_A | XINPUT_GAMEPAD_DPAD_UP));

    // 2. Xbox Series/One (10-bit 0..1023 triggers, signed 16-bit sticks) + Switch Pro digital ZL/ZR
    var xbox = GamepadSlot{
        .backend = .evdev,
        .abs_x = .{ .minimum = -32768, .maximum = 32767 },
        .abs_y = .{ .minimum = -32768, .maximum = 32767 },
        .abs_z = .{ .minimum = 0, .maximum = 1023 },
        .abs_rz = .{ .minimum = 0, .maximum = 1023 },
    };
    applyEvdevEvent(&xbox, .{ .event_type = EV_ABS, .code = ABS_Z, .value = 512 });
    try std.testing.expect(xbox.state.Gamepad.bLeftTrigger >= 126 and xbox.state.Gamepad.bLeftTrigger <= 129);
    applyEvdevEvent(&xbox, .{ .event_type = EV_KEY, .code = BTN_TR2, .value = 1 }); // Digital ZR fallback
    try std.testing.expectEqual(@as(u8, 255), xbox.state.Gamepad.bRightTrigger);

    // 3. FF_RUMBLE effect & EV_FF playback encoding
    const eff = buildRumbleEffect(-1, .{ .wLeftMotorSpeed = 0xC000, .wRightMotorSpeed = 0x4000 });
    try std.testing.expectEqual(FF_RUMBLE, eff.effect_type);
    try std.testing.expectEqual(@as(i16, -1), eff.id);
    try std.testing.expectEqual(@as(u16, 0xFFFF), eff.replay.length);
    try std.testing.expectEqual(@as(u16, 0xC000), eff.u.rumble.strong_magnitude);
    try std.testing.expectEqual(@as(u16, 0x4000), eff.u.rumble.weak_magnitude);

    const play = buildRumblePlayEvent(3, true);
    try std.testing.expectEqual(EV_FF, play.event_type);
    try std.testing.expectEqual(@as(u16, 3), play.code);
    try std.testing.expectEqual(@as(i32, 1), play.value);

    const stop_eff = buildRumbleEffect(3, .{ .wLeftMotorSpeed = 0, .wRightMotorSpeed = 0 });
    try std.testing.expectEqual(@as(u16, 0), stop_eff.replay.length);
}
