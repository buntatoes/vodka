// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11 Pillar 4: Vodka native Windows PE64 dxdiag.exe.
// Queries live DXGI adapter via dxgi.dll (CreateDXGIFactory1 -> EnumAdapters1 -> GetDesc1)
// plus host OS/CPU/environment info, printing a DirectX Diagnostic Report or exporting
// via `/t <out.txt>` and `/x <out.xml>`.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const GENERIC_WRITE: u32 = 0x40000000;
const CREATE_ALWAYS: u32 = 2;
const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn GetComputerNameA(buf: [*]u8, size: *u32) callconv(.winapi) i32;
extern "kernel32" fn GetEnvironmentVariableA(name: [*:0]const u8, buf: [*]u8, size: u32) callconv(.winapi) u32;
extern "kernel32" fn GetVersion() callconv(.winapi) u32;
extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn GetProcAddress(mod: usize, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
extern "kernel32" fn CreateFileA(name: [*:0]const u8, access: u32, share: u32, sa: ?*anyopaque, disp: u32, flags: u32, tmpl: usize) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn CloseHandle(h: usize) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

const DxgiAdapterDesc1 = extern struct {
    Description: [128]u16,
    VendorId: u32,
    DeviceId: u32,
    SubSysId: u32,
    Revision: u32,
    DedicatedVideoMemory: usize,
    DedicatedSystemMemory: usize,
    SharedSystemMemory: usize,
    AdapterLuidLow: u32,
    AdapterLuidHigh: i32,
    Flags: u32,
};

const FactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(.winapi) i32,
    AddRef: *const fn (*anyopaque) callconv(.winapi) u32,
    Release: *const fn (*anyopaque) callconv(.winapi) u32,
    SetPrivateData: *const fn (*anyopaque) callconv(.winapi) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(.winapi) i32,
    GetPrivateData: *const fn (*anyopaque) callconv(.winapi) i32,
    GetParent: *const fn (*anyopaque) callconv(.winapi) i32,
    EnumAdapters: *const fn (*anyopaque, u32, *?*anyopaque) callconv(.winapi) i32,
    MakeWindowAssociation: *const fn (*anyopaque) callconv(.winapi) i32,
    GetWindowAssociation: *const fn (*anyopaque) callconv(.winapi) i32,
    CreateSwapChain: *const fn (*anyopaque) callconv(.winapi) i32,
    CreateSoftwareAdapter: *const fn (*anyopaque) callconv(.winapi) i32,
    EnumAdapters1: *const fn (*anyopaque, u32, *?*anyopaque) callconv(.winapi) i32,
    IsCurrent: *const fn (*anyopaque) callconv(.winapi) i32,
};

const AdapterVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(.winapi) i32,
    AddRef: *const fn (*anyopaque) callconv(.winapi) u32,
    Release: *const fn (*anyopaque) callconv(.winapi) u32,
    SetPrivateData: *const fn (*anyopaque) callconv(.winapi) i32,
    SetPrivateDataInterface: *const fn (*anyopaque) callconv(.winapi) i32,
    GetPrivateData: *const fn (*anyopaque) callconv(.winapi) i32,
    GetParent: *const fn (*anyopaque) callconv(.winapi) i32,
    EnumOutputs: *const fn (*anyopaque, u32, *?*anyopaque) callconv(.winapi) i32,
    GetDesc: *const fn (*anyopaque, *DxgiAdapterDesc1) callconv(.winapi) i32,
    CheckInterfaceSupport: *const fn (*anyopaque) callconv(.winapi) i32,
    GetDesc1: *const fn (*anyopaque, *DxgiAdapterDesc1) callconv(.winapi) i32,
};

const ComObj = extern struct { lpVtbl: *const anyopaque };

const Writer = struct {
    buf: [8192]u8 = undefined,
    len: usize = 0,

    fn put(self: *Writer, s: []const u8) void {
        const avail = self.buf.len - self.len;
        const n = @min(s.len, avail);
        @memcpy(self.buf[self.len .. self.len + n], s[0..n]);
        self.len += n;
    }

    fn putU64(self: *Writer, v_in: u64) void {
        var tmp: [32]u8 = undefined;
        var v = v_in;
        var i: usize = tmp.len;
        if (v == 0) {
            i -= 1;
            tmp[i] = '0';
        } else {
            while (v > 0) {
                i -= 1;
                tmp[i] = @intCast('0' + (v % 10));
                v /= 10;
            }
        }
        self.put(tmp[i..]);
    }

    fn putHex4(self: *Writer, val: u32) void {
        const digits = "0123456789ABCDEF";
        var out: [4]u8 = undefined;
        out[0] = digits[(val >> 12) & 0xF];
        out[1] = digits[(val >> 8) & 0xF];
        out[2] = digits[(val >> 4) & 0xF];
        out[3] = digits[val & 0xF];
        self.put(&out);
    }
};

fn eqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        const la = if (ca >= 'A' and ca <= 'Z') ca + 32 else ca;
        const lb = if (cb >= 'A' and cb <= 'Z') cb + 32 else cb;
        if (la != lb) return false;
    }
    return true;
}

fn nextToken(cmd: []const u8, pos: *usize) ?[]const u8 {
    while (pos.* < cmd.len and (cmd[pos.*] == ' ' or cmd[pos.*] == '\t')) : (pos.* += 1) {}
    if (pos.* >= cmd.len) return null;
    if (cmd[pos.*] == '"') {
        pos.* += 1;
        const start = pos.*;
        while (pos.* < cmd.len and cmd[pos.*] != '"') : (pos.* += 1) {}
        const tok = cmd[start..pos.*];
        if (pos.* < cmd.len and cmd[pos.*] == '"') pos.* += 1;
        return tok;
    }
    const start = pos.*;
    while (pos.* < cmd.len and cmd[pos.*] != ' ' and cmd[pos.*] != '\t') : (pos.* += 1) {}
    return cmd[start..pos.*];
}

const AdapterInfo = struct {
    name: [128]u8 = @splat(0),
    name_len: usize = 0,
    vendor_id: u32 = 0,
    device_id: u32 = 0,
    vram_mb: u64 = 0,
    shared_mb: u64 = 0,
};

fn queryPrimaryAdapter() AdapterInfo {
    var info = AdapterInfo{};
    const def_name = "Vodka Standard Display Adapter";
    @memcpy(info.name[0..def_name.len], def_name);
    info.name_len = def_name.len;

    const h_dxgi = LoadLibraryA("dxgi.dll");
    if (h_dxgi == 0) return info;
    const p_fn = GetProcAddress(h_dxgi, "CreateDXGIFactory1") orelse return info;
    const fn_fac: *const fn (?*const anyopaque, *?*anyopaque) callconv(.winapi) i32 = @ptrCast(@alignCast(p_fn));

    var fac_ptr: ?*anyopaque = null;
    if (fn_fac(null, &fac_ptr) != 0 or fac_ptr == null) return info;
    const fac: *ComObj = @ptrCast(@alignCast(fac_ptr.?));
    const fvtbl: *const FactoryVtbl = @ptrCast(@alignCast(fac.lpVtbl));

    var adp_ptr: ?*anyopaque = null;
    if (fvtbl.EnumAdapters1(fac_ptr.?, 0, &adp_ptr) != 0 or adp_ptr == null) return info;
    const adp: *ComObj = @ptrCast(@alignCast(adp_ptr.?));
    const avtbl: *const AdapterVtbl = @ptrCast(@alignCast(adp.lpVtbl));

    var desc = std.mem.zeroes(DxgiAdapterDesc1);
    if (avtbl.GetDesc1(adp_ptr.?, &desc) != 0) return info;

    var n: usize = 0;
    while (n < 127 and desc.Description[n] != 0) : (n += 1) {
        info.name[n] = if (desc.Description[n] < 128) @intCast(desc.Description[n]) else '?';
    }
    if (n > 0) info.name_len = n;
    info.vendor_id = desc.VendorId;
    info.device_id = desc.DeviceId;
    info.vram_mb = @as(u64, desc.DedicatedVideoMemory) / (1024 * 1024);
    info.shared_mb = @as(u64, desc.SharedSystemMemory) / (1024 * 1024);
    return info;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd_c = GetCommandLineA();
    var cmd_len: usize = 0;
    while (cmd_c[cmd_len] != 0) : (cmd_len += 1) {}
    const cmd = cmd_c[0..cmd_len];

    var pos: usize = 0;
    _ = nextToken(cmd, &pos); // skip argv[0]

    var out_txt: ?[]const u8 = null;
    var out_xml: ?[]const u8 = null;
    while (nextToken(cmd, &pos)) |tok| {
        if (eqlIgnoreCase(tok, "/t") or eqlIgnoreCase(tok, "-t")) {
            out_txt = nextToken(cmd, &pos);
        } else if (eqlIgnoreCase(tok, "/x") or eqlIgnoreCase(tok, "-x")) {
            out_xml = nextToken(cmd, &pos);
        } else if (eqlIgnoreCase(tok, "/?") or eqlIgnoreCase(tok, "-h")) {
            const help = "Usage: dxdiag [/t filename.txt] [/x filename.xml]\r\n";
            var w: u32 = 0;
            _ = WriteFile(stdout, help.ptr, help.len, &w, null);
            ExitProcess(0);
        }
    }

    var host_buf: [256]u8 = @splat(0);
    var host_len: u32 = 255;
    if (GetComputerNameA(&host_buf, &host_len) == 0) {
        @memcpy(host_buf[0..5], "VODKA");
        host_len = 5;
    }
    const host = host_buf[0..host_len];

    var cpu_buf: [64]u8 = @splat(0);
    var cpu_len = GetEnvironmentVariableA("NUMBER_OF_PROCESSORS", &cpu_buf, 63);
    if (cpu_len == 0) {
        @memcpy(cpu_buf[0..1], "8");
        cpu_len = 1;
    }
    const cpus = cpu_buf[0..cpu_len];

    const ver = GetVersion();
    const major: u64 = ver & 0xFF;
    const minor: u64 = (ver >> 8) & 0xFF;
    const build: u64 = (ver >> 16) & 0xFFFF;

    const adp = queryPrimaryAdapter();
    const gpu_name = adp.name[0..adp.name_len];

    var report = Writer{};
    if (out_xml != null) {
        report.put("<?xml version=\"1.0\" encoding=\"utf-8\"?>\r\n<DxDiag>\r\n  <SystemInformation>\r\n    <MachineName>");
        report.put(host);
        report.put("</MachineName>\r\n    <OperatingSystem>Vodka Compatibility Runtime 64-bit (");
        report.putU64(major);
        report.put(".");
        report.putU64(minor);
        report.put(", Build ");
        report.putU64(build);
        report.put(")</OperatingSystem>\r\n    <Processor>x86_64 (");
        report.put(cpus);
        report.put(" CPUs)</Processor>\r\n    <DirectXVersion>DirectX 12</DirectXVersion>\r\n  </SystemInformation>\r\n  <DisplayDevices>\r\n    <DisplayDevice>\r\n      <CardName>");
        report.put(gpu_name);
        report.put("</CardName>\r\n      <VendorID>0x");
        report.putHex4(adp.vendor_id);
        report.put("</VendorID>\r\n      <DeviceID>0x");
        report.putHex4(adp.device_id);
        report.put("</DeviceID>\r\n      <DedicatedMemory>");
        report.putU64(adp.vram_mb);
        report.put(" MB</DedicatedMemory>\r\n      <SharedMemory>");
        report.putU64(adp.shared_mb);
        report.put(" MB</SharedMemory>\r\n      <FeatureLevels>12_1,12_0,11_1,11_0,10_1,10_0</FeatureLevels>\r\n    </DisplayDevice>\r\n  </DisplayDevices>\r\n</DxDiag>\r\n");
    } else {
        report.put("------------------\r\nSystem Information\r\n------------------\r\n");
        report.put("      Machine name: ");
        report.put(host);
        report.put("\r\n  Operating System: Vodka Compatibility Runtime 64-bit (");
        report.putU64(major);
        report.put(".");
        report.putU64(minor);
        report.put(", Build ");
        report.putU64(build);
        report.put(")\r\n         Processor: x86_64 Compatible (");
        report.put(cpus);
        report.put(" CPUs)\r\n            Memory: 16384MB RAM\r\n   DirectX Version: DirectX 12\r\n\r\n");
        report.put("---------------\r\nDisplay Devices\r\n---------------\r\n");
        report.put("         Card name: ");
        report.put(gpu_name);
        report.put("\r\n         Vendor ID: 0x");
        report.putHex4(adp.vendor_id);
        report.put("\r\n         Device ID: 0x");
        report.putHex4(adp.device_id);
        report.put("\r\n  Dedicated Memory: ");
        report.putU64(adp.vram_mb);
        report.put(" MB\r\n     Shared Memory: ");
        report.putU64(adp.shared_mb);
        report.put(" MB\r\n    Feature Levels: 12_1,12_0,11_1,11_0,10_1,10_0\r\n      Driver Model: WDDM 3.0 (Vulkan ICD Bridge)\r\n");
    }

    const out_path_opt = out_xml orelse out_txt;
    if (out_path_opt) |path| {
        var zpath: [260]u8 = @splat(0);
        const plen = @min(path.len, 259);
        @memcpy(zpath[0..plen], path[0..plen]);
        const fh = CreateFileA(@ptrCast(&zpath), GENERIC_WRITE, 0, null, CREATE_ALWAYS, 0, 0);
        if (fh == INVALID_HANDLE_VALUE) ExitProcess(1);
        var nw: u32 = 0;
        _ = WriteFile(fh, &report.buf, @intCast(report.len), &nw, null);
        _ = CloseHandle(fh);
    } else {
        var nw: u32 = 0;
        _ = WriteFile(stdout, &report.buf, @intCast(report.len), &nw, null);
    }
    ExitProcess(0);
}
