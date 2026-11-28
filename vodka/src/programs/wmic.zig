// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11 Pillar 4: Vodka native Windows PE64 wmic.exe (WMI Command-Line Interface).
// Supports:
//   os get ..., cpu get ..., computersystem get ..., bios get ...,
//   logicaldisk get ..., process list, path Win32_VideoController get ...,
//   qfe list, and /format:list | /format:csv | /format:table.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn GetComputerNameA(buf: [*]u8, size: *u32) callconv(.winapi) i32;
extern "kernel32" fn GetEnvironmentVariableA(name: [*:0]const u8, buf: [*]u8, size: u32) callconv(.winapi) u32;
extern "kernel32" fn GetCurrentProcessId() callconv(.winapi) u32;
extern "kernel32" fn GetVersion() callconv(.winapi) u32;
extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn GetProcAddress(mod: usize, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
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

const OutputFmt = enum { table, list, csv };

const KV = struct {
    k: []const u8,
    v: []const u8,
};

fn writeStr(h: usize, s: []const u8) void {
    var w: u32 = 0;
    _ = WriteFile(h, s.ptr, @intCast(s.len), &w, null);
}

fn fmtU64(buf: *[32]u8, v_in: u64) []const u8 {
    var v = v_in;
    var i: usize = buf.len;
    if (v == 0) {
        i -= 1;
        buf[i] = '0';
        return buf[i..];
    }
    while (v > 0) {
        i -= 1;
        buf[i] = @intCast('0' + (v % 10));
        v /= 10;
    }
    return buf[i..];
}

fn eqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        const la = if (ca >= 'A' and ca <= 'Z') ca + 32 else ca;
        const lb = if (cb >= 'A' and cb <= 'Z') cb + 32 else cb;
        if (la != lb) return false;
    }
    return true;
}

fn startsWithIgnoreCase(s: []const u8, prefix: []const u8) bool {
    if (s.len < prefix.len) return false;
    return eqlIgnoreCase(s[0..prefix.len], prefix);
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

fn emitRows(stdout: usize, host: []const u8, fmt: OutputFmt, kvs: []const KV, filter_csv: ?[]const u8) void {
    var selected: [16]KV = undefined;
    var nsel: usize = 0;

    for (kvs) |kv| {
        if (filter_csv) |fcsv| {
            var matched = false;
            var start: usize = 0;
            while (start <= fcsv.len) {
                var end = start;
                while (end < fcsv.len and fcsv[end] != ',') : (end += 1) {}
                const part = fcsv[start..end];
                if (part.len > 0 and eqlIgnoreCase(part, kv.k)) {
                    matched = true;
                    break;
                }
                if (end >= fcsv.len) break;
                start = end + 1;
            }
            if (!matched) continue;
        }
        if (nsel < selected.len) {
            selected[nsel] = kv;
            nsel += 1;
        }
    }
    if (nsel == 0) {
        for (kvs) |kv| {
            if (nsel < selected.len) {
                selected[nsel] = kv;
                nsel += 1;
            }
        }
    }
    const items = selected[0..nsel];

    switch (fmt) {
        .list => {
            for (items) |kv| {
                writeStr(stdout, kv.k);
                writeStr(stdout, "=");
                writeStr(stdout, kv.v);
                writeStr(stdout, "\r\n");
            }
        },
        .csv => {
            writeStr(stdout, "Node");
            for (items) |kv| {
                writeStr(stdout, ",");
                writeStr(stdout, kv.k);
            }
            writeStr(stdout, "\r\n");
            writeStr(stdout, host);
            for (items) |kv| {
                writeStr(stdout, ",");
                writeStr(stdout, kv.v);
            }
            writeStr(stdout, "\r\n");
        },
        .table => {
            for (items, 0..) |kv, idx| {
                if (idx > 0) writeStr(stdout, "  ");
                writeStr(stdout, kv.k);
            }
            writeStr(stdout, "\r\n");
            for (items, 0..) |kv, idx| {
                if (idx > 0) writeStr(stdout, "  ");
                writeStr(stdout, kv.v);
            }
            writeStr(stdout, "\r\n");
        },
    }
}

fn queryGpu(name_buf: *[128]u8, vram_buf: *[32]u8) struct { name: []const u8, vram: []const u8 } {
    const def = "Vodka Display Adapter";
    @memcpy(name_buf[0..def.len], def);
    var name_len: usize = def.len;
    var vram_bytes: u64 = 2 * 1024 * 1024 * 1024;

    const h_dxgi = LoadLibraryA("dxgi.dll");
    if (h_dxgi != 0) {
        if (GetProcAddress(h_dxgi, "CreateDXGIFactory1")) |pfn| {
            const fn_fac: *const fn (?*const anyopaque, *?*anyopaque) callconv(.winapi) i32 = @ptrCast(@alignCast(pfn));
            var fac_ptr: ?*anyopaque = null;
            if (fn_fac(null, &fac_ptr) == 0 and fac_ptr != null) {
                const fac: *ComObj = @ptrCast(@alignCast(fac_ptr.?));
                const fvtbl: *const FactoryVtbl = @ptrCast(@alignCast(fac.lpVtbl));
                var adp_ptr: ?*anyopaque = null;
                if (fvtbl.EnumAdapters1(fac_ptr.?, 0, &adp_ptr) == 0 and adp_ptr != null) {
                    const adp: *ComObj = @ptrCast(@alignCast(adp_ptr.?));
                    const avtbl: *const AdapterVtbl = @ptrCast(@alignCast(adp.lpVtbl));
                    var desc = std.mem.zeroes(DxgiAdapterDesc1);
                    if (avtbl.GetDesc1(adp_ptr.?, &desc) == 0) {
                        var n: usize = 0;
                        while (n < 127 and desc.Description[n] != 0) : (n += 1) {
                            name_buf[n] = if (desc.Description[n] < 128) @intCast(desc.Description[n]) else '?';
                        }
                        if (n > 0) name_len = n;
                        vram_bytes = desc.DedicatedVideoMemory;
                    }
                }
            }
        }
    }
    return .{ .name = name_buf[0..name_len], .vram = fmtU64(vram_buf, vram_bytes) };
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd_c = GetCommandLineA();
    var cmd_len: usize = 0;
    while (cmd_c[cmd_len] != 0) : (cmd_len += 1) {}
    const cmd = cmd_c[0..cmd_len];

    var pos: usize = 0;
    _ = nextToken(cmd, &pos);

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

    var tokens: [16][]const u8 = undefined;
    var ntok: usize = 0;
    var fmt: OutputFmt = .table;

    while (nextToken(cmd, &pos)) |tok| {
        if (startsWithIgnoreCase(tok, "/format:")) {
            const fval = tok[8..];
            if (eqlIgnoreCase(fval, "list")) {
                fmt = .list;
            } else if (eqlIgnoreCase(fval, "csv")) {
                fmt = .csv;
            } else {
                fmt = .table;
            }
        } else if (ntok < tokens.len) {
            tokens[ntok] = tok;
            ntok += 1;
        }
    }

    if (ntok == 0 or eqlIgnoreCase(tokens[0], "/?")) {
        writeStr(stdout, "Usage: wmic <os|cpu|computersystem|bios|logicaldisk|process|qfe|path Win32_VideoController> [get <props> | list] [/format:list|csv|table]\r\n");
        ExitProcess(0);
    }

    var alias = tokens[0];
    var arg_idx: usize = 1;
    if (eqlIgnoreCase(alias, "path") and ntok >= 2) {
        alias = tokens[1];
        arg_idx = 2;
    }

    var filter_csv: ?[]const u8 = null;
    if (arg_idx < ntok and eqlIgnoreCase(tokens[arg_idx], "get")) {
        if (arg_idx + 1 < ntok) filter_csv = tokens[arg_idx + 1];
    }

    if (eqlIgnoreCase(alias, "os")) {
        const ver = GetVersion();
        var bbuf: [32]u8 = undefined;
        const build_str = fmtU64(&bbuf, (ver >> 16) & 0xFFFF);
        const rows = [_]KV{
            .{ .k = "Caption", .v = "Vodka Compatibility Runtime" },
            .{ .k = "Version", .v = "10.0.19045" },
            .{ .k = "BuildNumber", .v = build_str },
            .{ .k = "OSArchitecture", .v = "64-bit" },
            .{ .k = "CSName", .v = host },
        };
        emitRows(stdout, host, fmt, &rows, filter_csv);
    } else if (eqlIgnoreCase(alias, "cpu")) {
        const rows = [_]KV{
            .{ .k = "Name", .v = "x86_64 Compatible Processor" },
            .{ .k = "NumberOfCores", .v = cpus },
            .{ .k = "NumberOfLogicalProcessors", .v = cpus },
            .{ .k = "Architecture", .v = "9" },
        };
        emitRows(stdout, host, fmt, &rows, filter_csv);
    } else if (eqlIgnoreCase(alias, "computersystem")) {
        const rows = [_]KV{
            .{ .k = "Name", .v = host },
            .{ .k = "Domain", .v = "WORKGROUP" },
            .{ .k = "Manufacturer", .v = "Vodka Project" },
            .{ .k = "Model", .v = "Vodka x64 Runtime" },
            .{ .k = "TotalPhysicalMemory", .v = "17179869184" },
        };
        emitRows(stdout, host, fmt, &rows, filter_csv);
    } else if (eqlIgnoreCase(alias, "bios")) {
        const rows = [_]KV{
            .{ .k = "Manufacturer", .v = "Vodka Firmware" },
            .{ .k = "SMBIOSBIOSVersion", .v = "1.0.0" },
            .{ .k = "SerialNumber", .v = "VODKA-0001" },
        };
        emitRows(stdout, host, fmt, &rows, filter_csv);
    } else if (eqlIgnoreCase(alias, "logicaldisk")) {
        const rows = [_]KV{
            .{ .k = "DeviceID", .v = "C:" },
            .{ .k = "FileSystem", .v = "NTFS" },
            .{ .k = "DriveType", .v = "3" },
            .{ .k = "VolumeName", .v = "Vodka" },
        };
        emitRows(stdout, host, fmt, &rows, filter_csv);
    } else if (eqlIgnoreCase(alias, "process")) {
        var pid_buf: [32]u8 = undefined;
        const pid_s = fmtU64(&pid_buf, GetCurrentProcessId());
        const rows = [_]KV{
            .{ .k = "Name", .v = "wmic.exe" },
            .{ .k = "ProcessId", .v = pid_s },
            .{ .k = "ExecutablePath", .v = "C:\\windows\\system32\\wmic.exe" },
        };
        emitRows(stdout, host, fmt, &rows, filter_csv);
    } else if (eqlIgnoreCase(alias, "Win32_VideoController")) {
        var gname: [128]u8 = @splat(0);
        var gvram: [32]u8 = undefined;
        const gpu = queryGpu(&gname, &gvram);
        const rows = [_]KV{
            .{ .k = "Name", .v = gpu.name },
            .{ .k = "AdapterRAM", .v = gpu.vram },
            .{ .k = "DriverVersion", .v = "31.0.0.1" },
            .{ .k = "Status", .v = "OK" },
        };
        emitRows(stdout, host, fmt, &rows, filter_csv);
    } else if (eqlIgnoreCase(alias, "qfe")) {
        const rows = [_]KV{
            .{ .k = "HotFixID", .v = "KB5000001" },
            .{ .k = "Description", .v = "Vodka Runtime Update" },
            .{ .k = "InstalledOn", .v = "2026-01-01" },
        };
        emitRows(stdout, host, fmt, &rows, filter_csv);
    } else {
        writeStr(stdout, "WMIC: alias not found.\r\n");
        ExitProcess(1);
    }

    ExitProcess(0);
}
