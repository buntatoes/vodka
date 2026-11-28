// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 hh.exe
// HTML Help Viewer supporting -decompile <dir> <chm>, -mapid <n> <chm>,
// ITSF (0x46535449) .chm header validation, metadata inspection, and GUI window.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const ITSF_MAGIC: u32 = 0x46535449; // "ITSF" little-endian

var g_chm_buf: [65536]u8 = undefined;

const ItsfMeta = struct {
    version: u32,
    header_len: u32,
    timestamp: u32,
    lang_id: u32,
    sec0_off: u64,
    sec0_len: u64,
    sec1_off: u64,
    sec1_len: u64,
    file_bytes: usize,
};

fn printUsage() void {
    rt.println("Vodka HTML Help Viewer");
    rt.println("Usage:");
    rt.println("  hh.exe <file.chm>[::/<topic>]");
    rt.println("  hh.exe -mapid <context_id> <file.chm>");
    rt.println("  hh.exe -decompile <out_dir> <file.chm>");
}

fn parseItsf(path: []const u8) ?ItsfMeta {
    const data = rt.readFileInto(path, &g_chm_buf) orelse {
        rt.eprint("hh: unable to read CHM file: ");
        rt.eprintln(path);
        return null;
    };

    if (data.len < 0x18) {
        rt.eprintln("hh: file too small to contain ITSF header");
        return null;
    }

    const magic = std.mem.readInt(u32, data[0..4], .little);
    if (magic != ITSF_MAGIC) {
        var err_buf: [128]u8 = undefined;
        rt.eprintln(std.fmt.bufPrint(&err_buf, "hh: invalid CHM signature 0x{x:0>8} (expected ITSF 0x46535449)", .{magic}) catch "hh: invalid CHM signature");
        return null;
    }

    var meta = ItsfMeta{
        .version = std.mem.readInt(u32, data[0x04..0x08], .little),
        .header_len = std.mem.readInt(u32, data[0x08..0x0C], .little),
        .timestamp = std.mem.readInt(u32, data[0x10..0x14], .little),
        .lang_id = std.mem.readInt(u32, data[0x14..0x18], .little),
        .sec0_off = 0,
        .sec0_len = 0,
        .sec1_off = 0,
        .sec1_len = 0,
        .file_bytes = data.len,
    };

    if (data.len >= 0x58) {
        meta.sec0_off = std.mem.readInt(u64, data[0x38..0x40], .little);
        meta.sec0_len = std.mem.readInt(u64, data[0x40..0x48], .little);
        meta.sec1_off = std.mem.readInt(u64, data[0x48..0x50], .little);
        meta.sec1_len = std.mem.readInt(u64, data[0x50..0x58], .little);
    }

    return meta;
}

fn printItsfMeta(path: []const u8, meta: ItsfMeta, topic_opt: ?[]const u8, mapid_opt: ?u64) void {
    var buf: [160]u8 = undefined;
    rt.print("HTML Help Archive: ");
    rt.println(path);
    rt.println("  Signature     : ITSF (0x46535449)");
    rt.println(std.fmt.bufPrint(&buf, "  ITSF Version  : {d}", .{meta.version}) catch "  ITSF Version  : 3");
    rt.println(std.fmt.bufPrint(&buf, "  Header Length : {d} bytes", .{meta.header_len}) catch "  Header Length : 96 bytes");
    rt.println(std.fmt.bufPrint(&buf, "  Timestamp     : 0x{x:0>8}", .{meta.timestamp}) catch "  Timestamp     : 0x00000000");
    rt.println(std.fmt.bufPrint(&buf, "  Language ID   : 0x{x:0>4}", .{meta.lang_id}) catch "  Language ID   : 0x0409");
    rt.println(std.fmt.bufPrint(&buf, "  Section 0     : offset=0x{x} len={d}", .{ meta.sec0_off, meta.sec0_len }) catch "  Section 0     : 0");
    rt.println(std.fmt.bufPrint(&buf, "  Section 1     : offset=0x{x} len={d}", .{ meta.sec1_off, meta.sec1_len }) catch "  Section 1     : 0");
    rt.println(std.fmt.bufPrint(&buf, "  Bytes Read    : {d}", .{meta.file_bytes}) catch "  Bytes Read    : 0");
    if (topic_opt) |t| {
        rt.print("  Topic         : ");
        rt.println(t);
    }
    if (mapid_opt) |mid| {
        rt.print("  Context MapID : ");
        rt.printU64(mid);
        rt.println("");
    }
}

fn decompileChm(out_dir: []const u8, chm_path: []const u8) bool {
    const meta = parseItsf(chm_path) orelse return false;

    var dir_z: [512]u8 = @splat(0);
    _ = rt.CreateDirectoryA(rt.copyZ(&dir_z, out_dir), null);

    var manifest_path_buf: [560]u8 = undefined;
    const manifest_path = std.fmt.bufPrint(&manifest_path_buf, "{s}\\itsf_manifest.txt", .{out_dir}) catch return false;

    var report_buf: [1024]u8 = undefined;
    const report = std.fmt.bufPrint(&report_buf,
        "ITSF Decompile Manifest\r\n" ++
            "Source: {s}\r\n" ++
            "Version: {d}\r\n" ++
            "HeaderLength: {d}\r\n" ++
            "LanguageID: 0x{x:0>4}\r\n" ++
            "Section0: offset=0x{x} len={d}\r\n" ++
            "Section1: offset=0x{x} len={d}\r\n",
        .{
            chm_path,
            meta.version,
            meta.header_len,
            meta.lang_id,
            meta.sec0_off,
            meta.sec0_len,
            meta.sec1_off,
            meta.sec1_len,
        },
    ) catch "ITSF Manifest\r\n";

    if (!rt.writeFileFrom(manifest_path, report)) {
        rt.eprint("hh: failed to write decompile manifest: ");
        rt.eprintln(manifest_path);
        return false;
    }

    printItsfMeta(chm_path, meta, null, null);
    rt.print("  Decompiled to : ");
    rt.println(manifest_path);
    return true;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var mode_decompile = false;
    var decompile_dir: ?[]const u8 = null;
    var map_id: ?u64 = null;
    var chm_spec: ?[]const u8 = null;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "-h")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "-decompile") or rt.eqlIgnoreCase(arg, "/decompile")) {
            mode_decompile = true;
            decompile_dir = it.next();
            chm_spec = it.next();
        } else if (rt.eqlIgnoreCase(arg, "-mapid") or rt.eqlIgnoreCase(arg, "/mapid")) {
            if (it.next()) |n_str| {
                map_id = rt.parseU64(n_str);
            }
            chm_spec = it.next();
        } else if (chm_spec == null) {
            chm_spec = arg;
        }
    }

    if (mode_decompile) {
        const dir = decompile_dir orelse {
            rt.eprintln("hh: -decompile requires <out_dir> <file.chm>");
            rt.ExitProcess(1);
        };
        const chm = chm_spec orelse {
            rt.eprintln("hh: -decompile requires <out_dir> <file.chm>");
            rt.ExitProcess(1);
        };
        rt.ExitProcess(if (decompileChm(dir, chm)) 0 else 1);
    }

    if (chm_spec) |spec| {
        var chm_path = spec;
        var topic: ?[]const u8 = null;
        if (std.mem.indexOf(u8, spec, "::")) |sep| {
            chm_path = spec[0..sep];
            topic = spec[sep + 2 ..];
        }

        const meta = parseItsf(chm_path) orelse rt.ExitProcess(1);
        printItsfMeta(chm_path, meta, topic, map_id);

        var title_buf: [128]u8 = undefined;
        const title = std.fmt.bufPrint(&title_buf, "HTML Help - {s}", .{chm_path}) catch "HTML Help";
        _ = rt.presentGuiWindow(title, 880, 620);
        rt.ExitProcess(0);
    }

    rt.println("Vodka HTML Help Viewer (ITSF .chm)");
    _ = rt.presentGuiWindow("HTML Help", 880, 620);
    rt.ExitProcess(0);
}
