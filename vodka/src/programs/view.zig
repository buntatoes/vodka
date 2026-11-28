// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 view.exe — Enhanced & Placeable Metafile Viewer.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

var meta_buf: [65536]u8 = undefined;

const EMF_SIGNATURE: u32 = 0x464D4520; // " EMF"
const WMF_PLACEABLE_KEY: u32 = 0x9AC6CDD7;

fn readU16Le(buf: []const u8, off: usize) u16 {
    return @as(u16, buf[off]) | (@as(u16, buf[off + 1]) << 8);
}

fn readI16Le(buf: []const u8, off: usize) i16 {
    return @bitCast(readU16Le(buf, off));
}

fn readU32Le(buf: []const u8, off: usize) u32 {
    return @as(u32, buf[off]) |
        (@as(u32, buf[off + 1]) << 8) |
        (@as(u32, buf[off + 2]) << 16) |
        (@as(u32, buf[off + 3]) << 24);
}

fn readI32Le(buf: []const u8, off: usize) i32 {
    return @bitCast(readU32Le(buf, off));
}

fn printI32(val: i32) void {
    var buf: [24]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, "{d}", .{val}) catch return;
    rt.print(s);
}

fn printUsage() void {
    rt.println("Vodka Windows Metafile Viewer");
    rt.println("Usage: view.exe [file.emf | file.wmf]");
}

fn validateMetafile(path: []const u8) bool {
    const data = rt.readFileInto(path, &meta_buf) orelse {
        rt.eprint("view: cannot open file: ");
        rt.eprintln(path);
        return false;
    };

    rt.print("Metafile: ");
    rt.print(path);
    rt.print(" (");
    rt.printU64(data.len);
    rt.println(" bytes read)");

    // Check Enhanced Metafile (EMF): header >= 88 bytes, iType == 1, dSignature at offset 40 == 0x464D4520
    if (data.len >= 88 and readU32Le(data, 0) == 1 and readU32Le(data, 40) == EMF_SIGNATURE) {
        const hdr_size = readU32Le(data, 4);
        const b_left = readI32Le(data, 8);
        const b_top = readI32Le(data, 12);
        const b_right = readI32Le(data, 16);
        const b_bottom = readI32Le(data, 20);
        const version = readU32Le(data, 44);
        const total_bytes = readU32Le(data, 48);
        const records = readU32Le(data, 52);
        const handles = readU16Le(data, 56);

        rt.println("Format: Enhanced Metafile (EMF) [VALID signature 0x464D4520]");
        rt.print("Header Size: ");
        rt.printU64(hdr_size);
        rt.print(" Version: ");
        rt.printHex(version);
        rt.println("");
        rt.print("Bounds: (");
        printI32(b_left);
        rt.print(", ");
        printI32(b_top);
        rt.print(") - (");
        printI32(b_right);
        rt.print(", ");
        printI32(b_bottom);
        rt.println(")");
        rt.print("Total Bytes: ");
        rt.printU64(total_bytes);
        rt.print(" Records: ");
        rt.printU64(records);
        rt.print(" Handles: ");
        rt.printU64(handles);
        rt.println("");
        return true;
    }

    // Check Placeable WMF (Aldus Placeable Metafile): key 0x9AC6CDD7 at offset 0
    if (data.len >= 22 and readU32Le(data, 0) == WMF_PLACEABLE_KEY) {
        const left = readI16Le(data, 6);
        const top = readI16Le(data, 8);
        const right = readI16Le(data, 10);
        const bottom = readI16Le(data, 12);
        const inch = readU16Le(data, 14);
        const stored_cksum = readU16Le(data, 20);
        var calc_cksum: u16 = 0;
        var word_idx: usize = 0;
        while (word_idx < 10) : (word_idx += 1) {
            calc_cksum ^= readU16Le(data, word_idx * 2);
        }

        rt.println("Format: Placeable Windows Metafile (WMF) [VALID key 0x9AC6CDD7]");
        rt.print("Bounds: (");
        printI32(left);
        rt.print(", ");
        printI32(top);
        rt.print(") - (");
        printI32(right);
        rt.print(", ");
        printI32(bottom);
        rt.print(") Units/Inch: ");
        rt.printU64(inch);
        rt.println("");
        rt.print("Checksum: ");
        rt.printHex(stored_cksum);
        if (calc_cksum == stored_cksum) {
            rt.println(" (OK)");
        } else {
            rt.print(" (mismatch, expected ");
            rt.printHex(calc_cksum);
            rt.println(")");
        }

        if (data.len >= 40) {
            const wmf_type = readU16Le(data, 22);
            const wmf_hdr_sz = readU16Le(data, 24);
            const wmf_ver = readU16Le(data, 26);
            const wmf_words = readU32Le(data, 28);
            rt.print("Inner WMF: type=");
            rt.printU64(wmf_type);
            rt.print(" hdr_words=");
            rt.printU64(wmf_hdr_sz);
            rt.print(" version=");
            rt.printHex(wmf_ver);
            rt.print(" size_words=");
            rt.printU64(wmf_words);
            rt.println("");
        }
        return true;
    }

    // Check Standard (non-placeable) WMF header: 18 bytes
    if (data.len >= 18) {
        const wmf_type = readU16Le(data, 0);
        const hdr_words = readU16Le(data, 2);
        const version = readU16Le(data, 4);
        if ((wmf_type == 1 or wmf_type == 2) and hdr_words == 9 and (version == 0x0300 or version == 0x0100)) {
            const size_words = readU32Le(data, 6);
            const objects = readU16Le(data, 10);
            const max_rec = readU32Le(data, 12);
            rt.println("Format: Standard Windows Metafile (WMF)");
            rt.print("Version: ");
            rt.printHex(version);
            rt.print(" Size(words): ");
            rt.printU64(size_words);
            rt.print(" Objects: ");
            rt.printU64(objects);
            rt.print(" MaxRecord: ");
            rt.printU64(max_rec);
            rt.println("");
            return true;
        }
    }

    rt.eprintln("view: invalid or unrecognized EMF/WMF metafile header");
    return false;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var file_path: ?[]const u8 = null;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "/?")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (file_path == null) {
            file_path = arg;
        }
    }

    if (file_path) |path| {
        if (!validateMetafile(path)) rt.ExitProcess(1);
    } else {
        rt.println("Metafile Viewer ready (pass a .emf or .wmf file to inspect).");
    }

    _ = rt.presentGuiWindow("Metafile Viewer", 800, 600);
    rt.ExitProcess(0);
}
