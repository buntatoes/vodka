// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 oleview.exe
// OLE/COM TypeLib & CLSID Viewer validating binary MSFT (0x5446534D)
// TypeLib headers (version, LCID, SysKind, TypeInfo count) and listing
// core COM interfaces/CLSIDs with interactive GUI window presentation.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const MSFT_MAGIC: u32 = 0x5446534D; // "MSFT" little-endian
const SLTG_MAGIC: u32 = 0x47544C53; // "SLTG" little-endian

var g_tlb_buf: [65536]u8 = undefined;

const ComEntry = struct {
    name: []const u8,
    guid: []const u8,
    kind: []const u8,
};

const core_interfaces = [_]ComEntry{
    .{ .name = "IUnknown", .guid = "{00000000-0000-0000-C000-000000000046}", .kind = "Interface" },
    .{ .name = "IClassFactory", .guid = "{00000001-0000-0000-C000-000000000046}", .kind = "Interface" },
    .{ .name = "IMarshal", .guid = "{00000003-0000-0000-C000-000000000046}", .kind = "Interface" },
    .{ .name = "IStorage", .guid = "{0000000B-0000-0000-C000-000000000046}", .kind = "Interface" },
    .{ .name = "IStream", .guid = "{0000000C-0000-0000-C000-000000000046}", .kind = "Interface" },
    .{ .name = "IMoniker", .guid = "{0000000F-0000-0000-C000-000000000046}", .kind = "Interface" },
    .{ .name = "IPersist", .guid = "{0000010C-0000-0000-C000-000000000046}", .kind = "Interface" },
    .{ .name = "IOleObject", .guid = "{00000112-0000-0000-C000-000000000046}", .kind = "Interface" },
    .{ .name = "IDispatch", .guid = "{00020400-0000-0000-C000-000000000046}", .kind = "Interface" },
    .{ .name = "ITypeInfo", .guid = "{00020401-0000-0000-C000-000000000046}", .kind = "Interface" },
    .{ .name = "ITypeLib", .guid = "{00020402-0000-0000-C000-000000000046}", .kind = "Interface" },
    .{ .name = "IEnumVARIANT", .guid = "{00020404-0000-0000-C000-000000000046}", .kind = "Interface" },
    .{ .name = "IShellFolder", .guid = "{000214E6-0000-0000-C000-000000000046}", .kind = "Interface" },
    .{ .name = "StdGlobalInterfaceTable", .guid = "{00000323-0000-0000-C000-000000000046}", .kind = "CLSID" },
    .{ .name = "ShellLink", .guid = "{00021401-0000-0000-C000-000000000046}", .kind = "CLSID" },
};

fn printUsage() void {
    rt.println("Vodka OLE/COM Object Viewer");
    rt.println("Usage: oleview.exe [--list] [<file.tlb>]");
}

fn sysKindName(varflags: u32) []const u8 {
    return switch (varflags & 0x0F) {
        0 => "SYS_WIN16",
        1 => "SYS_WIN32",
        2 => "SYS_MAC",
        3 => "SYS_WIN64",
        else => "UNKNOWN",
    };
}

fn listCoreCom() void {
    rt.println("Core COM Interfaces & CLSIDs:");
    rt.println("----------------------------------------------------------------------------");
    for (core_interfaces) |entry| {
        var line_buf: [160]u8 = undefined;
        const line = std.fmt.bufPrint(&line_buf, "  {s:<10} {s:<25} {s}", .{
            entry.kind,
            entry.name,
            entry.guid,
        }) catch entry.name;
        rt.println(line);
    }
}

fn inspectTypeLib(path: []const u8) bool {
    const data = rt.readFileInto(path, &g_tlb_buf) orelse {
        rt.eprint("oleview: unable to read TypeLib file: ");
        rt.eprintln(path);
        return false;
    };

    if (data.len < 4) {
        rt.eprintln("oleview: file too small to contain TypeLib header");
        return false;
    }

    const magic = std.mem.readInt(u32, data[0..4], .little);
    var line_buf: [160]u8 = undefined;

    if (magic == MSFT_MAGIC) {
        if (data.len < 0x38) {
            rt.eprintln("oleview: truncated MSFT TypeLib header (expected >= 56 bytes)");
            return false;
        }
        const fmt_ver = std.mem.readInt(u32, data[0x04..0x08], .little);
        const guid_off = std.mem.readInt(u32, data[0x08..0x0C], .little);
        const lcid = std.mem.readInt(u32, data[0x0C..0x10], .little);
        const lcid2 = std.mem.readInt(u32, data[0x10..0x14], .little);
        const varflags = std.mem.readInt(u32, data[0x14..0x18], .little);
        const lib_ver = std.mem.readInt(u32, data[0x18..0x1C], .little);
        const lib_flags = std.mem.readInt(u32, data[0x1C..0x20], .little);
        const nr_typeinfos = std.mem.readInt(u32, data[0x20..0x24], .little);
        const nametable_count = std.mem.readInt(u32, data[0x30..0x34], .little);

        const lib_major: u32 = lib_ver & 0xFFFF;
        const lib_minor: u32 = (lib_ver >> 16) & 0xFFFF;

        rt.print("TypeLib File: ");
        rt.println(path);
        rt.println(std.fmt.bufPrint(&line_buf, "  Signature      : MSFT (0x{x:0>8})", .{magic}) catch "  Signature      : MSFT");
        rt.println(std.fmt.bufPrint(&line_buf, "  Format Version : 0x{x:0>8}", .{fmt_ver}) catch "  Format Version : 0");
        rt.println(std.fmt.bufPrint(&line_buf, "  TypeLib Version: {d}.{d}", .{ lib_major, lib_minor }) catch "  TypeLib Version: 0.0");
        rt.println(std.fmt.bufPrint(&line_buf, "  LCID           : 0x{x:0>4} (Alt: 0x{x:0>4})", .{ lcid, lcid2 }) catch "  LCID           : 0x0000");
        rt.println(std.fmt.bufPrint(&line_buf, "  SysKind        : {s} (varflags=0x{x:0>8})", .{ sysKindName(varflags), varflags }) catch "  SysKind        : SYS_WIN32");
        rt.println(std.fmt.bufPrint(&line_buf, "  Flags          : 0x{x:0>8}", .{lib_flags}) catch "  Flags          : 0x00000000");
        rt.println(std.fmt.bufPrint(&line_buf, "  TypeInfo Count : {d}", .{nr_typeinfos}) catch "  TypeInfo Count : 0");
        rt.println(std.fmt.bufPrint(&line_buf, "  NameTable Count: {d}", .{nametable_count}) catch "  NameTable Count: 0");
        rt.println(std.fmt.bufPrint(&line_buf, "  GUID Offset    : 0x{x}", .{guid_off}) catch "  GUID Offset    : 0x0");
        rt.println(std.fmt.bufPrint(&line_buf, "  Bytes Read     : {d}", .{data.len}) catch "  Bytes Read     : 0");
        return true;
    }

    if (magic == SLTG_MAGIC) {
        rt.print("TypeLib File: ");
        rt.println(path);
        rt.println(std.fmt.bufPrint(&line_buf, "  Signature      : SLTG Legacy TypeLib (0x{x:0>8})", .{magic}) catch "  Signature      : SLTG");
        rt.println(std.fmt.bufPrint(&line_buf, "  Bytes Read     : {d}", .{data.len}) catch "  Bytes Read     : 0");
        return true;
    }

    rt.eprintln(std.fmt.bufPrint(&line_buf, "oleview: invalid TypeLib magic 0x{x:0>8} (expected MSFT 0x5446534D)", .{magic}) catch "oleview: invalid TypeLib magic");
    return false;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var list_only = false;
    var tlb_path: ?[]const u8 = null;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "-h")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--list") or rt.eqlIgnoreCase(arg, "/list") or rt.eqlIgnoreCase(arg, "-l")) {
            list_only = true;
        } else if (rt.eqlIgnoreCase(arg, "--inspect")) {
            tlb_path = it.next();
        } else if (tlb_path == null) {
            tlb_path = arg;
        }
    }

    if (tlb_path) |path| {
        if (!inspectTypeLib(path)) {
            rt.ExitProcess(1);
        }
        var title_buf: [128]u8 = undefined;
        const title = std.fmt.bufPrint(&title_buf, "OLE/COM Object Viewer - {s}", .{path}) catch "OLE/COM Object Viewer";
        _ = rt.presentGuiWindow(title, 920, 640);
        rt.ExitProcess(0);
    }

    listCoreCom();
    if (!list_only) {
        _ = rt.presentGuiWindow("OLE/COM Object Viewer", 920, 640);
    }
    rt.ExitProcess(0);
}
