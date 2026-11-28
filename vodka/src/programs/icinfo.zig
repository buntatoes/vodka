// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 icinfo.exe — Installable Compression Manager (ICM/VCM) Codec Enumerator.
// Lists registered video codecs (VIDC.MSVC, VIDC.MRLE, VIDC.I420, VIDC.MJPG, VIDC.H264)
// with FourCC codes, driver DLLs, and descriptions, and supports optional registry sync.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const CodecEntry = struct {
    reg_key: []const u8,
    fourcc: [4]u8,
    driver_dll: []const u8,
    name: []const u8,
    description: []const u8,
    flags: []const u8,
};

const BUILTIN_CODECS = [_]CodecEntry{
    .{
        .reg_key = "VIDC.MSVC",
        .fourcc = .{ 'M', 'S', 'V', 'C' },
        .driver_dll = "msvidc32.dll",
        .name = "Microsoft Video 1",
        .description = "Microsoft Video 1 8/16-bit spatial-temporal video codec",
        .flags = "QUALITY | TEMPORAL | CRUNCH",
    },
    .{
        .reg_key = "VIDC.MRLE",
        .fourcc = .{ 'M', 'R', 'L', 'E' },
        .driver_dll = "msrle32.dll",
        .name = "Microsoft RLE",
        .description = "Microsoft Run-Length Encoding 4/8-bit video codec",
        .flags = "QUALITY | TEMPORAL | CRUNCH",
    },
    .{
        .reg_key = "VIDC.I420",
        .fourcc = .{ 'I', '4', '2', '0' },
        .driver_dll = "iyuv_32.dll",
        .name = "Intel IYUV / I420",
        .description = "Planar YUV 4:2:0 uncompressed video format codec",
        .flags = "FASTDECOMPRESS | FASTCOMPRESS",
    },
    .{
        .reg_key = "VIDC.MJPG",
        .fourcc = .{ 'M', 'J', 'P', 'G' },
        .driver_dll = "mjpeg32.dll",
        .name = "Motion JPEG",
        .description = "Intra-frame Motion JPEG video compressor/decompressor",
        .flags = "QUALITY | FASTDECOMPRESS",
    },
    .{
        .reg_key = "VIDC.H264",
        .fourcc = .{ 'H', '2', '6', '4' },
        .driver_dll = "vodka_h264.dll",
        .name = "H.264 / AVC",
        .description = "ISO/IEC 14496-10 MPEG-4 AVC video codec",
        .flags = "QUALITY | TEMPORAL | HARDWARE",
    },
};

const DRIVERS32_KEY = "Software\\Microsoft\\Windows NT\\CurrentVersion\\Drivers32";

fn fourccU32(fc: [4]u8) u32 {
    return @as(u32, fc[0]) |
        (@as(u32, fc[1]) << 8) |
        (@as(u32, fc[2]) << 16) |
        (@as(u32, fc[3]) << 24);
}

fn printUsage() void {
    rt.println("Installable Compression Manager Codec Enumerator (icinfo.exe)");
    rt.println("Usage: icinfo [/v] [/f <fourcc>] [/r] [/?]");
    rt.println("");
    rt.println("Options:");
    rt.println("  /v            Verbose output including driver DLL and capability flags");
    rt.println("  /f <fourcc>   Filter by 4-character FourCC (e.g., MSVC, MRLE, I420, MJPG, H264)");
    rt.println("  /r            Register default VIDC entries in HKLM Drivers32");
    rt.println("  /?            Display this help message");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();
    var verbose = false;
    var register_defaults = false;
    var filter_fcc: ?[]const u8 = null;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "/v") or rt.eqlIgnoreCase(arg, "-v") or rt.eqlIgnoreCase(arg, "--verbose")) {
            verbose = true;
        } else if (rt.eqlIgnoreCase(arg, "/r") or rt.eqlIgnoreCase(arg, "-r") or rt.eqlIgnoreCase(arg, "--register")) {
            register_defaults = true;
        } else if (rt.eqlIgnoreCase(arg, "/f") or rt.eqlIgnoreCase(arg, "-f")) {
            filter_fcc = it.next();
        }
    }

    if (register_defaults) {
        for (BUILTIN_CODECS) |c| {
            _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, DRIVERS32_KEY, c.reg_key, c.driver_dll);
        }
    }

    rt.println("Installed Video Codecs (ICM/VCM):");
    rt.println("Registry Key  FourCC  Hex         Description");
    rt.println("------------  ------  ----------  -----------------------------------------------");

    var matched: u32 = 0;
    for (BUILTIN_CODECS) |c| {
        if (filter_fcc) |flt| {
            if (!rt.eqlIgnoreCase(flt, &c.fourcc) and !rt.eqlIgnoreCase(flt, c.reg_key)) {
                continue;
            }
        }
        matched += 1;

        var reg_buf: [128]u8 = @splat(0);
        const active_dll = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, DRIVERS32_KEY, c.reg_key, &reg_buf) orelse c.driver_dll;

        rt.print(c.reg_key);
        rt.print("     ");
        rt.print(&c.fourcc);
        rt.print("    ");
        var hbuf: [16]u8 = undefined;
        const hs = std.fmt.bufPrint(&hbuf, "0x{X:0>8}", .{fourccU32(c.fourcc)}) catch "0x00000000";
        rt.print(hs);
        rt.print("  ");
        rt.println(c.description);

        if (verbose) {
            rt.print("    Name  : ");
            rt.println(c.name);
            rt.print("    Driver: ");
            rt.println(active_dll);
            rt.print("    Flags : ");
            rt.println(c.flags);
        }
    }

    if (matched == 0) {
        rt.eprintln("icinfo: no matching video codec found.");
        rt.ExitProcess(1);
    }

    rt.print("\r\nTotal video codecs enumerated: ");
    rt.printU64(matched);
    rt.println("");
    rt.ExitProcess(0);
}
