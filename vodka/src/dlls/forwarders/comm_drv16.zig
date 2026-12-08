// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Win16 Serial/Parallel Comm Driver (comm.drv16) for Vodka.
// Implements stateful COM1..COM4 and LPT1..LPT3 port table with DCB16 settings,
// buffered read/write queues, error status reporting, and queue flushing.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const IE_BADID: i16 = -1;
pub const IE_OPEN: i16 = -2;
pub const IE_NOPEN: i16 = -3;
pub const IE_MEMORY: i16 = -4;
pub const IE_DEFAULT: i16 = -5;

pub const DCB16 = extern struct {
    Id: u8,
    BaudRate: u16,
    ByteSize: u8,
    Parity: u8,
    StopBits: u8,
    RlsTimeout: u16,
    CtsTimeout: u16,
    DsrTimeout: u16,
    Flags: u16,
    XonChar: u8,
    XoffChar: u8,
    XonLim: u16,
    XoffLim: u16,
    PeChar: u8,
    EofChar: u8,
    EvtChar: u8,
    TxDelay: u16,
};

pub const COMSTAT16 = extern struct {
    Status: u8,
    cbInQue: u16,
    cbOutQue: u16,
};

const QUEUE_CAP = 256;
const PORT_NAMES = [_][]const u8{ "COM1", "COM2", "COM3", "COM4", "LPT1", "LPT2", "LPT3" };

const CommPort = struct {
    is_open: bool = false,
    dcb: DCB16 = std.mem.zeroes(DCB16),
    err_mask: i16 = 0,
    in_buf: [QUEUE_CAP]u8 = @splat(0),
    in_len: u16 = 0,
    out_buf: [QUEUE_CAP]u8 = @splat(0),
    out_len: u16 = 0,
};

var g_ports: [PORT_NAMES.len]CommPort = @splat(.{});

fn parsePortId(name_ptr: [*:0]const u8) ?usize {
    const full = std.mem.span(name_ptr);
    const trimmed = if (full.len >= 5 and full[4] == ':') full[0..4] else full;
    for (PORT_NAMES, 0..) |port_name, idx| {
        if (utf16.eqlAsciiIgnoreCase(trimmed, port_name)) return idx;
    }
    return null;
}

fn validOpenPort(cid: i16) ?*CommPort {
    if (cid < 0) return null;
    const idx: usize = @intCast(cid);
    if (idx >= g_ports.len) return null;
    if (!g_ports[idx].is_open) return null;
    return &g_ports[idx];
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn OpenComm16(lpszDevControl: ?[*:0]const u8, _: u16, _: u16) callconv(abi.win_cc) i16 {
    const dev = lpszDevControl orelse return IE_BADID;
    const idx = parsePortId(dev) orelse return IE_BADID;
    if (g_ports[idx].is_open) return IE_OPEN;

    var dcb = std.mem.zeroes(DCB16);
    dcb.Id = @intCast(idx);
    dcb.BaudRate = 9600;
    dcb.ByteSize = 8;
    dcb.Parity = 0;
    dcb.StopBits = 0;
    dcb.XonChar = 0x11;
    dcb.XoffChar = 0x13;

    g_ports[idx] = .{
        .is_open = true,
        .dcb = dcb,
        .err_mask = 0,
        .in_len = 0,
        .out_len = 0,
    };
    return @intCast(idx);
}

pub export fn CloseComm16(cid: i16) callconv(abi.win_cc) i16 {
    const port = validOpenPort(cid) orelse return IE_BADID;
    port.is_open = false;
    port.in_len = 0;
    port.out_len = 0;
    port.err_mask = 0;
    return 0;
}

pub export fn ReadComm16(cid: i16, lpvBuf: ?[*]u8, cbRead: i16) callconv(abi.win_cc) i16 {
    const port = validOpenPort(cid) orelse return IE_BADID;
    const dst = lpvBuf orelse return 0;
    if (cbRead <= 0 or port.in_len == 0) return 0;

    const req: usize = @intCast(cbRead);
    const avail: usize = port.in_len;
    const take = @min(req, avail);
    @memcpy(dst[0..take], port.in_buf[0..take]);
    const rem = avail - take;
    if (rem > 0) {
        std.mem.copyForwards(u8, port.in_buf[0..rem], port.in_buf[take..avail]);
    }
    port.in_len = @intCast(rem);
    return @intCast(take);
}

pub export fn WriteComm16(cid: i16, lpvBuf: ?[*]const u8, cbWrite: i16) callconv(abi.win_cc) i16 {
    const port = validOpenPort(cid) orelse return IE_BADID;
    const src = lpvBuf orelse return 0;
    if (cbWrite <= 0) return 0;

    const req: usize = @intCast(cbWrite);
    const space = QUEUE_CAP - @as(usize, port.out_len);
    const put = @min(req, space);
    if (put > 0) {
        @memcpy(port.out_buf[port.out_len..][0..put], src[0..put]);
        port.out_len += @intCast(put);
    }
    return @intCast(put);
}

pub export fn GetCommState16(cid: i16, lpDCB: ?*DCB16) callconv(abi.win_cc) i16 {
    const port = validOpenPort(cid) orelse return IE_BADID;
    const out = lpDCB orelse return IE_DEFAULT;
    out.* = port.dcb;
    return 0;
}

pub export fn SetCommState16(lpDCB: ?*const DCB16) callconv(abi.win_cc) i16 {
    const dcb = lpDCB orelse return IE_DEFAULT;
    const port = validOpenPort(@intCast(dcb.Id)) orelse return IE_BADID;
    port.dcb = dcb.*;
    return 0;
}

pub export fn GetCommError16(cid: i16, lpStat: ?*COMSTAT16) callconv(abi.win_cc) i16 {
    const port = validOpenPort(cid) orelse return IE_BADID;
    if (lpStat) |st| {
        st.* = .{
            .Status = 0,
            .cbInQue = port.in_len,
            .cbOutQue = port.out_len,
        };
    }
    const err = port.err_mask;
    port.err_mask = 0;
    return err;
}

pub export fn FlushComm16(cid: i16, fnQueue: i16) callconv(abi.win_cc) i16 {
    const port = validOpenPort(cid) orelse return IE_BADID;
    if (fnQueue == 0) {
        port.out_len = 0;
    } else if (fnQueue == 1) {
        port.in_len = 0;
    } else {
        return IE_DEFAULT;
    }
    return 0;
}

test "comm_drv16 stateful port open, DCB config, write/flush, and close" {
    const cid = OpenComm16("COM1:", 256, 256);
    try std.testing.expect(cid >= 0);
    try std.testing.expectEqual(IE_OPEN, OpenComm16("COM1", 256, 256));
    try std.testing.expectEqual(IE_BADID, OpenComm16("COM9", 256, 256));

    var dcb: DCB16 = undefined;
    try std.testing.expectEqual(@as(i16, 0), GetCommState16(cid, &dcb));
    try std.testing.expectEqual(@as(u16, 9600), dcb.BaudRate);
    dcb.BaudRate = 38400;
    try std.testing.expectEqual(@as(i16, 0), SetCommState16(&dcb));

    var dcb2: DCB16 = undefined;
    try std.testing.expectEqual(@as(i16, 0), GetCommState16(cid, &dcb2));
    try std.testing.expectEqual(@as(u16, 38400), dcb2.BaudRate);

    const tx = "ATZ\r\n";
    try std.testing.expectEqual(@as(i16, 5), WriteComm16(cid, tx.ptr, 5));

    var stat: COMSTAT16 = undefined;
    try std.testing.expectEqual(@as(i16, 0), GetCommError16(cid, &stat));
    try std.testing.expectEqual(@as(u16, 5), stat.cbOutQue);

    try std.testing.expectEqual(@as(i16, 0), FlushComm16(cid, 0));
    try std.testing.expectEqual(@as(i16, 0), GetCommError16(cid, &stat));
    try std.testing.expectEqual(@as(u16, 0), stat.cbOutQue);

    try std.testing.expectEqual(@as(i16, 0), CloseComm16(cid));
    try std.testing.expectEqual(IE_BADID, CloseComm16(cid));
}
