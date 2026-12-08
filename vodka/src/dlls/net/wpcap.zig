// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch wpcap.dll (WinPcap / Npcap Packet Capture API).
// Backed by net_core.zig across x86_64, i386, and aarch64 Windows PE.

const std = @import("std");
const builtin = @import("builtin");
const net = @import("net_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = net.win_cc;
const DllBool = net.DllBool;

pub const PcapIf = extern struct {
    next: ?*PcapIf,
    name: ?[*:0]u8,
    description: ?[*:0]u8,
    addresses: ?*anyopaque,
    flags: u32,
};

pub const PcapStat = extern struct {
    ps_recv: u32,
    ps_drop: u32,
    ps_ifdrop: u32,
};

var g_lib_ver = "Vodka WinPcap 4.1.3 (from-scratch)".*;
var g_dev_name = "\\Device\\NPF_{564F444B-0002-4000-8000-000000000002}".*;
var g_dev_desc = "Vodka Virtual Ethernet".*;
var g_dlt_en10mb = "EN10MB".*;
var g_dlt_en10mb_desc = "Ethernet".*;
var g_empty_err = "".*;
var g_pcap_if = PcapIf{
    .next = null,
    .name = @ptrCast(&g_dev_name),
    .description = @ptrCast(&g_dev_desc),
    .addresses = null,
    .flags = 0x00000002, // PCAP_IF_UP
};
var g_pcap_id: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return net.dllTrue();
}

pub export fn pcap_lib_version() callconv(win_cc) [*:0]const u8 {
    return @ptrCast(&g_lib_ver);
}

pub export fn pcap_init(_: u32, errbuf: ?[*]u8) callconv(win_cc) i32 {
    if (errbuf) |e| e[0] = 0;
    return 0;
}

pub export fn pcap_wsockinit() callconv(win_cc) i32 {
    return 0;
}

pub export fn pcap_findalldevs(alldevsp: ?*?*PcapIf, errbuf: ?[*]u8) callconv(win_cc) i32 {
    if (errbuf) |e| e[0] = 0;
    const out = alldevsp orelse return -1;
    out.* = &g_pcap_if;
    return 0;
}

pub export fn pcap_findalldevs_ex(_: ?[*:0]const u8, _: ?*anyopaque, alldevsp: ?*?*PcapIf, errbuf: ?[*]u8) callconv(win_cc) i32 {
    return pcap_findalldevs(alldevsp, errbuf);
}

pub export fn pcap_freealldevs(_: ?*PcapIf) callconv(win_cc) void {}

pub export fn pcap_lookupdev(errbuf: ?[*]u8) callconv(win_cc) [*:0]u8 {
    if (errbuf) |e| e[0] = 0;
    return @ptrCast(&g_dev_name);
}

pub export fn pcap_lookupnet(_: ?[*:0]const u8, netp: ?*u32, maskp: ?*u32, errbuf: ?[*]u8) callconv(win_cc) i32 {
    if (errbuf) |e| e[0] = 0;
    if (netp) |n| n.* = 0x0002000A; // 10.0.2.0
    if (maskp) |m| m.* = 0x00FFFFFF; // 255.255.255.0
    return 0;
}

pub export fn pcap_create(_: ?[*:0]const u8, errbuf: ?[*]u8) callconv(win_cc) usize {
    if (errbuf) |e| e[0] = 0;
    return 0xC000 + g_pcap_id.fetchAdd(1, .monotonic);
}

pub export fn pcap_activate(p: usize) callconv(win_cc) i32 {
    return if (p != 0) 0 else -1;
}

pub export fn pcap_open_live(_: ?[*:0]const u8, _: i32, _: i32, _: i32, errbuf: ?[*]u8) callconv(win_cc) usize {
    if (errbuf) |e| e[0] = 0;
    return 0xC000 + g_pcap_id.fetchAdd(1, .monotonic);
}

pub export fn pcap_open(_: ?[*:0]const u8, _: i32, _: i32, _: i32, _: ?*anyopaque, errbuf: ?[*]u8) callconv(win_cc) usize {
    if (errbuf) |e| e[0] = 0;
    return 0xC000 + g_pcap_id.fetchAdd(1, .monotonic);
}

pub export fn pcap_close(_: usize) callconv(win_cc) void {}

pub export fn pcap_datalink(_: usize) callconv(win_cc) i32 {
    return 1; // DLT_EN10MB
}

pub export fn pcap_set_datalink(_: usize, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn pcap_datalink_name_to_val(name: ?[*:0]const u8) callconv(win_cc) i32 {
    const n = name orelse return -1;
    if (net.eqlAsciiIgnoreCase(n[0..net.lenA(n)], "EN10MB")) return 1;
    return -1;
}

pub export fn pcap_datalink_val_to_name(dlt: i32) callconv(win_cc) ?[*:0]const u8 {
    return if (dlt == 1) @ptrCast(&g_dlt_en10mb) else null;
}

pub export fn pcap_datalink_val_to_description(dlt: i32) callconv(win_cc) ?[*:0]const u8 {
    return if (dlt == 1) @ptrCast(&g_dlt_en10mb_desc) else null;
}

pub export fn pcap_snapshot(_: usize) callconv(win_cc) i32 {
    return 65535;
}

pub export fn pcap_set_snaplen(_: usize, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn pcap_set_promisc(_: usize, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn pcap_set_timeout(_: usize, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn pcap_set_buffer_size(_: usize, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn pcap_setbuff(_: usize, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn pcap_set_immediate_mode(_: usize, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn pcap_set_rfmon(_: usize, _: i32) callconv(win_cc) i32 {
    return 0;
}

pub export fn pcap_can_set_rfmon(_: usize) callconv(win_cc) i32 {
    return 0;
}

pub export fn pcap_compile(_: usize, _: ?*anyopaque, _: ?[*:0]const u8, _: i32, _: u32) callconv(win_cc) i32 {
    return 0;
}

pub export fn pcap_setfilter(_: usize, _: ?*anyopaque) callconv(win_cc) i32 {
    return 0;
}

pub export fn pcap_freecode(_: ?*anyopaque) callconv(win_cc) void {}

pub export fn pcap_next(_: usize, _: ?*anyopaque) callconv(win_cc) ?[*]const u8 {
    return null;
}

pub export fn pcap_next_ex(_: usize, _: ?*?*anyopaque, _: ?*?[*]const u8) callconv(win_cc) i32 {
    return 0; // timeout, no packet
}

pub export fn pcap_dispatch(_: usize, _: i32, _: ?*const anyopaque, _: ?*u8) callconv(win_cc) i32 {
    return 0;
}

pub export fn pcap_loop(_: usize, _: i32, _: ?*const anyopaque, _: ?*u8) callconv(win_cc) i32 {
    return 0;
}

pub export fn pcap_breakloop(_: usize) callconv(win_cc) void {}

pub export fn pcap_sendpacket(p: usize, _: ?[*]const u8, _: i32) callconv(win_cc) i32 {
    return if (p != 0) 0 else -1;
}

pub export fn pcap_stats(_: usize, ps: ?*PcapStat) callconv(win_cc) i32 {
    if (ps) |s| s.* = .{ .ps_recv = 0, .ps_drop = 0, .ps_ifdrop = 0 };
    return 0;
}

pub export fn pcap_geterr(_: usize) callconv(win_cc) [*:0]u8 {
    return @ptrCast(&g_empty_err);
}

pub export fn pcap_strerror(_: i32) callconv(win_cc) [*:0]const u8 {
    return @ptrCast(&g_empty_err);
}

pub export fn pcap_statustostr(_: i32) callconv(win_cc) [*:0]const u8 {
    return @ptrCast(&g_empty_err);
}

pub export fn pcap_getnonblock(_: usize, errbuf: ?[*]u8) callconv(win_cc) i32 {
    if (errbuf) |e| e[0] = 0;
    return 0;
}

pub export fn pcap_setnonblock(_: usize, _: i32, errbuf: ?[*]u8) callconv(win_cc) i32 {
    if (errbuf) |e| e[0] = 0;
    return 0;
}

pub export fn pcap_major_version(_: usize) callconv(win_cc) i32 {
    return 2;
}

pub export fn pcap_minor_version(_: usize) callconv(win_cc) i32 {
    return 4;
}
