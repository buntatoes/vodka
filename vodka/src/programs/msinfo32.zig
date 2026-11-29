// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 msinfo32.exe — System Information Reporter.
// Queries computer name, OS version/build, environment, and live DXGI adapter
// via LoadLibraryA("dxgi.dll") + CreateDXGIFactory1 -> EnumAdapters1 -> GetDesc1.
// Supports /report <out.txt>, /nfo <out.xml>, /categories, and /showcategories.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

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

const AdapterInfo = struct {
    name: [128]u8 = @splat(0),
    name_len: usize = 0,
    vendor_id: u32 = 0,
    device_id: u32 = 0,
    subsys_id: u32 = 0,
    revision: u32 = 0,
    vram_mb: u64 = 0,
    shared_mb: u64 = 0,
    dxgi_ok: bool = false,
};

const ReportWriter = struct {
    buf: [16384]u8 = undefined,
    len: usize = 0,

    fn put(self: *ReportWriter, s: []const u8) void {
        const avail = self.buf.len - self.len;
        const n = @min(s.len, avail);
        @memcpy(self.buf[self.len .. self.len + n], s[0..n]);
        self.len += n;
    }

    fn putLine(self: *ReportWriter, s: []const u8) void {
        self.put(s);
        self.put("\r\n");
    }

    fn putU64(self: *ReportWriter, val: u64) void {
        var tmp: [32]u8 = undefined;
        const s = std.fmt.bufPrint(&tmp, "{d}", .{val}) catch return;
        self.put(s);
    }

    fn putHex4(self: *ReportWriter, val: u32) void {
        const digits = "0123456789ABCDEF";
        var out: [4]u8 = .{
            digits[(val >> 12) & 0xF],
            digits[(val >> 8) & 0xF],
            digits[(val >> 4) & 0xF],
            digits[val & 0xF],
        };
        self.put(&out);
    }

    fn putXmlEscaped(self: *ReportWriter, s: []const u8) void {
        for (s) |ch| {
            switch (ch) {
                '&' => self.put("&amp;"),
                '<' => self.put("&lt;"),
                '>' => self.put("&gt;"),
                '"' => self.put("&quot;"),
                else => {
                    const one = [1]u8{ch};
                    self.put(&one);
                },
            }
        }
    }
};

fn queryDxgiAdapter() AdapterInfo {
    var info = AdapterInfo{};
    const def_name = "Vodka Standard Display Adapter";
    @memcpy(info.name[0..def_name.len], def_name);
    info.name_len = def_name.len;

    const h_dxgi = rt.LoadLibraryA("dxgi.dll");
    if (h_dxgi == 0) return info;
    const p_fn = rt.GetProcAddress(h_dxgi, "CreateDXGIFactory1") orelse return info;
    const createFactory: *const fn (?*const anyopaque, *?*anyopaque) callconv(.winapi) i32 = @ptrCast(@alignCast(p_fn));

    var fac_ptr: ?*anyopaque = null;
    if (createFactory(null, &fac_ptr) != 0 or fac_ptr == null) return info;
    const fac: *ComObj = @ptrCast(@alignCast(fac_ptr.?));
    const fvtbl: *const FactoryVtbl = @ptrCast(@alignCast(fac.lpVtbl));
    defer _ = fvtbl.Release(fac_ptr.?);

    var adp_ptr: ?*anyopaque = null;
    if (fvtbl.EnumAdapters1(fac_ptr.?, 0, &adp_ptr) != 0 or adp_ptr == null) return info;
    const adp: *ComObj = @ptrCast(@alignCast(adp_ptr.?));
    const avtbl: *const AdapterVtbl = @ptrCast(@alignCast(adp.lpVtbl));
    defer _ = avtbl.Release(adp_ptr.?);

    var desc = std.mem.zeroes(DxgiAdapterDesc1);
    if (avtbl.GetDesc1(adp_ptr.?, &desc) != 0) return info;

    var n: usize = 0;
    while (n < 127 and desc.Description[n] != 0) : (n += 1) {
        info.name[n] = if (desc.Description[n] < 128) @intCast(desc.Description[n]) else '?';
    }
    if (n > 0) info.name_len = n;
    info.vendor_id = desc.VendorId;
    info.device_id = desc.DeviceId;
    info.subsys_id = desc.SubSysId;
    info.revision = desc.Revision;
    info.vram_mb = @as(u64, desc.DedicatedVideoMemory) / (1024 * 1024);
    info.shared_mb = @as(u64, desc.SharedSystemMemory) / (1024 * 1024);
    info.dxgi_ok = true;
    return info;
}

fn getEnvOrDefault(name: [*:0]const u8, buf: []u8, fallback: []const u8) []const u8 {
    const got = rt.GetEnvironmentVariableA(name, buf.ptr, @intCast(buf.len - 1));
    if (got > 0 and got < buf.len) return buf[0..got];
    const n = @min(fallback.len, buf.len - 1);
    @memcpy(buf[0..n], fallback[0..n]);
    return buf[0..n];
}

fn printUsage() void {
    rt.println("System Information (msinfo32.exe - Vodka From-Scratch)");
    rt.println("Usage: msinfo32 [/report <file.txt>] [/nfo <file.xml>] [/categories <list>] [/showcategories]");
    rt.println("");
    rt.println("Options:");
    rt.println("  /report <path>       Save plain-text system information report");
    rt.println("  /nfo <path>          Save structured XML system information file");
    rt.println("  /categories <list>   Filter categories (SystemSummary, ComponentsDisplay, SWEnv)");
    rt.println("  /showcategories      List all available category IDs");
    rt.println("  /?                   Display this help message");
}

fn showCategories() void {
    rt.println("Available System Information Categories:");
    rt.println("  SystemSummary        System Summary");
    rt.println("  Resources            Hardware Resources");
    rt.println("  Components           Hardware Components");
    rt.println("  ComponentsDisplay    Components - Display (DXGI)");
    rt.println("  SWEnv                Software Environment");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();
    var out_txt: ?[]const u8 = null;
    var out_nfo: ?[]const u8 = null;
    var cat_filter: ?[]const u8 = null;
    var list_cats = false;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "/report") or rt.eqlIgnoreCase(arg, "-report")) {
            out_txt = it.next();
        } else if (rt.eqlIgnoreCase(arg, "/nfo") or rt.eqlIgnoreCase(arg, "-nfo")) {
            out_nfo = it.next();
        } else if (rt.eqlIgnoreCase(arg, "/categories") or rt.eqlIgnoreCase(arg, "-categories") or rt.eqlIgnoreCase(arg, "/category")) {
            if (it.next()) |c| {
                cat_filter = c;
            } else {
                list_cats = true;
            }
        } else if (rt.eqlIgnoreCase(arg, "/showcategories") or rt.eqlIgnoreCase(arg, "-showcategories")) {
            list_cats = true;
        }
    }

    if (list_cats) {
        showCategories();
        rt.ExitProcess(0);
    }

    var host_buf: [256]u8 = @splat(0);
    var host_len: u32 = 255;
    if (rt.GetComputerNameA(&host_buf, &host_len) == 0) {
        @memcpy(host_buf[0..5], "VODKA");
        host_len = 5;
    }
    const host = host_buf[0..host_len];

    var cpu_buf: [32]u8 = @splat(0);
    const cpus = getEnvOrDefault("NUMBER_OF_PROCESSORS", &cpu_buf, "8");
    var arch_buf: [64]u8 = @splat(0);
    const arch = getEnvOrDefault("PROCESSOR_ARCHITECTURE", &arch_buf, "AMD64");
    var user_buf: [128]u8 = @splat(0);
    const user = getEnvOrDefault("USERNAME", &user_buf, "User");
    var win_buf: [256]u8 = @splat(0);
    const windir = getEnvOrDefault("SYSTEMROOT", &win_buf, "C:\\Windows");

    const ver = rt.GetVersion();
    const major: u64 = ver & 0xFF;
    const minor: u64 = (ver >> 8) & 0xFF;
    const build: u64 = (ver >> 16) & 0xFFFF;
    const pid = rt.GetCurrentProcessId();

    const adp = queryDxgiAdapter();
    const gpu_name = adp.name[0..adp.name_len];

    const inc_summary = (cat_filter == null) or rt.containsIgnoreCase(cat_filter.?, "SystemSummary") or rt.containsIgnoreCase(cat_filter.?, "all");
    const inc_display = (cat_filter == null) or rt.containsIgnoreCase(cat_filter.?, "Display") or rt.containsIgnoreCase(cat_filter.?, "Components") or rt.containsIgnoreCase(cat_filter.?, "all");
    const inc_swenv = (cat_filter == null) or rt.containsIgnoreCase(cat_filter.?, "SWEnv") or rt.containsIgnoreCase(cat_filter.?, "all");

    var report = ReportWriter{};

    if (out_nfo != null) {
        report.putLine("<?xml version=\"1.0\" encoding=\"utf-8\"?>");
        report.putLine("<MsInfo>");
        report.putLine("  <Metadata>");
        report.put("    <Version>10.0</Version><ProcessId>");
        report.putU64(pid);
        report.putLine("</ProcessId>");
        report.putLine("  </Metadata>");
        if (inc_summary) {
            report.putLine("  <Category name=\"System Summary\">");
            report.put("    <Data><Item>OS Name</Item><Value>Vodka Windows Compatibility Runtime 64-bit</Value></Data>\r\n");
            report.put("    <Data><Item>Version</Item><Value>");
            report.putU64(major);
            report.put(".");
            report.putU64(minor);
            report.put(".");
            report.putU64(build);
            report.putLine("</Value></Data>");
            report.put("    <Data><Item>System Name</Item><Value>");
            report.putXmlEscaped(host);
            report.putLine("</Value></Data>");
            report.put("    <Data><Item>System Type</Item><Value>");
            report.putXmlEscaped(arch);
            report.put("-based PC (");
            report.putXmlEscaped(cpus);
            report.putLine(" logical processors)</Value></Data>");
            report.put("    <Data><Item>Windows Directory</Item><Value>");
            report.putXmlEscaped(windir);
            report.putLine("</Value></Data>");
            report.putLine("  </Category>");
        }
        if (inc_display) {
            report.putLine("  <Category name=\"Display\">");
            report.put("    <Data><Item>Name</Item><Value>");
            report.putXmlEscaped(gpu_name);
            report.putLine("</Value></Data>");
            report.put("    <Data><Item>Vendor ID</Item><Value>0x");
            report.putHex4(adp.vendor_id);
            report.putLine("</Value></Data>");
            report.put("    <Data><Item>Device ID</Item><Value>0x");
            report.putHex4(adp.device_id);
            report.putLine("</Value></Data>");
            report.put("    <Data><Item>Adapter RAM</Item><Value>");
            report.putU64(adp.vram_mb);
            report.putLine(" MB</Value></Data>");
            report.put("    <Data><Item>Shared System Memory</Item><Value>");
            report.putU64(adp.shared_mb);
            report.putLine(" MB</Value></Data>");
            report.putLine("  </Category>");
        }
        if (inc_swenv) {
            report.putLine("  <Category name=\"Software Environment\">");
            report.put("    <Data><Item>User Name</Item><Value>");
            report.putXmlEscaped(user);
            report.putLine("</Value></Data>");
            report.putLine("    <Data><Item>DXGI Enumeration</Item><Value>Active</Value></Data>");
            report.putLine("  </Category>");
        }
        report.putLine("</MsInfo>");
    } else {
        report.putLine("System Information report written by Vodka msinfo32");
        if (inc_summary) {
            report.putLine("");
            report.putLine("[System Summary]");
            report.putLine("Item\tValue");
            report.putLine("OS Name\tVodka Windows Compatibility Runtime 64-bit");
            report.put("Version\t");
            report.putU64(major);
            report.put(".");
            report.putU64(minor);
            report.put(".");
            report.putU64(build);
            report.put(" Build ");
            report.putU64(build);
            report.putLine("");
            report.put("System Name\t");
            report.putLine(host);
            report.put("System Type\t");
            report.put(arch);
            report.putLine("-based PC");
            report.put("Processor\tx86_64 Compatible (");
            report.put(cpus);
            report.putLine(" Logical Processors)");
            report.put("Windows Directory\t");
            report.putLine(windir);
            report.put("User Name\t");
            report.putLine(user);
        }
        if (inc_display) {
            report.putLine("");
            report.putLine("[Display]");
            report.putLine("Item\tValue");
            report.put("Name\t");
            report.putLine(gpu_name);
            report.put("PNP Device ID\tPCI\\VEN_");
            report.putHex4(adp.vendor_id);
            report.put("&DEV_");
            report.putHex4(adp.device_id);
            report.putLine("");
            report.put("Dedicated Video Memory\t");
            report.putU64(adp.vram_mb);
            report.putLine(" MB");
            report.put("Shared System Memory\t");
            report.putU64(adp.shared_mb);
            report.putLine(" MB");
            report.put("DXGI Query Status\t");
            report.putLine(if (adp.dxgi_ok) "Live DXGI Adapter Enumerated" else "Fallback Adapter Descriptor");
        }
        if (inc_swenv) {
            report.putLine("");
            report.putLine("[Software Environment]");
            report.putLine("Item\tValue");
            report.put("Reporter PID\t");
            report.putU64(pid);
            report.putLine("");
            report.put("SystemRoot\t");
            report.putLine(windir);
        }
    }

    const data = report.buf[0..report.len];
    if (out_nfo orelse out_txt) |path| {
        if (!rt.writeFileFrom(path, data)) {
            rt.eprint("msinfo32: failed to write output file: ");
            rt.eprintln(path);
            rt.ExitProcess(1);
        }
        rt.print("System information report written to ");
        rt.println(path);
    } else {
        rt.print(data);
    }
    rt.ExitProcess(0);
}
