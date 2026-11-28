// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 wmplayer.exe — Windows Media Player & Container Inspector.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

var media_buf: [65536]u8 = undefined;

fn readU16Le(buf: []const u8, off: usize) u16 {
    return @as(u16, buf[off]) | (@as(u16, buf[off + 1]) << 8);
}

fn readU32Le(buf: []const u8, off: usize) u32 {
    return @as(u32, buf[off]) |
        (@as(u32, buf[off + 1]) << 8) |
        (@as(u32, buf[off + 2]) << 16) |
        (@as(u32, buf[off + 3]) << 24);
}

fn readU32Be(buf: []const u8, off: usize) u32 {
    return (@as(u32, buf[off]) << 24) |
        (@as(u32, buf[off + 1]) << 16) |
        (@as(u32, buf[off + 2]) << 8) |
        @as(u32, buf[off + 3]);
}

fn printUsage() void {
    rt.println("Vodka Windows Media Player");
    rt.println("Usage: wmplayer.exe [--info <file>] [/play] [/fullscreen] [media_file]");
}

fn inspectWave(data: []const u8) void {
    const riff_sz = readU32Le(data, 4);
    rt.print("Container: RIFF/WAVE (RIFF size=");
    rt.printU64(riff_sz);
    rt.println(" bytes)");

    var pos: usize = 12;
    var sample_rate: u32 = 0;
    var channels: u16 = 0;
    var bits_per_sample: u16 = 0;
    var byte_rate: u32 = 0;
    var data_size: u32 = 0;

    while (pos + 8 <= data.len) {
        const tag = data[pos .. pos + 4];
        const chunk_sz = readU32Le(data, pos + 4);
        const body = pos + 8;
        if (std.mem.eql(u8, tag, "fmt ") and body + 16 <= data.len) {
            const audio_fmt = readU16Le(data, body);
            channels = readU16Le(data, body + 2);
            sample_rate = readU32Le(data, body + 4);
            byte_rate = readU32Le(data, body + 8);
            bits_per_sample = readU16Le(data, body + 14);
            rt.print("Audio Format: tag=");
            rt.printU64(audio_fmt);
            if (audio_fmt == 1) rt.print(" (PCM)") else if (audio_fmt == 3) rt.print(" (IEEE Float)");
            rt.print(" channels=");
            rt.printU64(channels);
            rt.print(" rate=");
            rt.printU64(sample_rate);
            rt.print("Hz bits=");
            rt.printU64(bits_per_sample);
            rt.println("");
        } else if (std.mem.eql(u8, tag, "data")) {
            data_size = chunk_sz;
        }
        const advance: usize = @as(usize, chunk_sz) + (chunk_sz & 1);
        if (body + advance <= pos or body + advance > data.len) break;
        pos = body + advance;
    }

    if (byte_rate > 0 and data_size > 0) {
        const dur_ms: u64 = (@as(u64, data_size) * 1000) / byte_rate;
        rt.print("Data Payload: ");
        rt.printU64(data_size);
        rt.print(" bytes (~");
        rt.printU64(dur_ms);
        rt.println(" ms)");
    }
}

fn inspectFlac(data: []const u8) void {
    rt.println("Container: fLaC (FLAC Lossless Audio)");
    if (data.len >= 42 and (data[4] & 0x7F) == 0) {
        // STREAMINFO block starts at offset 8
        const sr_hi: u32 = @as(u32, data[18]) << 12;
        const sr_mid: u32 = @as(u32, data[19]) << 4;
        const sr_lo: u32 = @as(u32, data[20] >> 4);
        const sample_rate = sr_hi | sr_mid | sr_lo;
        const channels: u32 = ((@as(u32, data[20]) >> 1) & 0x07) + 1;
        const bps: u32 = (((@as(u32, data[20]) & 1) << 4) | (@as(u32, data[21]) >> 4)) + 1;
        rt.print("Stream Info: rate=");
        rt.printU64(sample_rate);
        rt.print("Hz channels=");
        rt.printU64(channels);
        rt.print(" bits=");
        rt.printU64(bps);
        rt.println("");
    }
}

fn inspectMedia(path: []const u8) bool {
    const data = rt.readFileInto(path, &media_buf) orelse {
        rt.eprint("wmplayer: cannot open file: ");
        rt.eprintln(path);
        return false;
    };

    rt.print("File: ");
    rt.print(path);
    rt.print(" (");
    rt.printU64(data.len);
    rt.println(" bytes inspected)");

    if (data.len >= 12 and std.mem.eql(u8, data[0..4], "RIFF")) {
        if (std.mem.eql(u8, data[8..12], "WAVE")) {
            inspectWave(data);
            return true;
        }
        if (std.mem.eql(u8, data[8..12], "AVI ")) {
            rt.print("Container: RIFF/AVI (size=");
            rt.printU64(readU32Le(data, 4));
            rt.println(" bytes)");
            return true;
        }
        rt.print("Container: RIFF/");
        rt.println(data[8..12]);
        return true;
    }

    if (data.len >= 10 and std.mem.eql(u8, data[0..3], "ID3")) {
        rt.print("Container: MP3 / ID3v2.");
        rt.printU64(data[3]);
        rt.print(".");
        rt.printU64(data[4]);
        rt.println("");
        return true;
    }

    if (data.len >= 2 and data[0] == 0xFF and (data[1] & 0xE0) == 0xE0) {
        rt.println("Container: MPEG Audio / MP3 raw frame stream");
        return true;
    }

    if (data.len >= 4 and std.mem.eql(u8, data[0..4], "OggS")) {
        rt.print("Container: OggS");
        if (rt.containsIgnoreCase(data[0..@min(data.len, 128)], "OpusHead")) {
            rt.println(" (Opus)");
        } else if (rt.containsIgnoreCase(data[0..@min(data.len, 128)], "vorbis")) {
            rt.println(" (Vorbis)");
        } else if (rt.containsIgnoreCase(data[0..@min(data.len, 128)], "theora")) {
            rt.println(" (Theora)");
        } else {
            rt.println(" (Ogg stream)");
        }
        return true;
    }

    if (data.len >= 4 and std.mem.eql(u8, data[0..4], "fLaC")) {
        inspectFlac(data);
        return true;
    }

    if (data.len >= 12 and std.mem.eql(u8, data[4..8], "ftyp")) {
        const box_size = readU32Be(data, 0);
        rt.print("Container: ISO-BMFF / MP4 (ftyp brand='");
        rt.print(data[8..12]);
        rt.print("' box_size=");
        rt.printU64(box_size);
        rt.println(")");
        return true;
    }

    if (data.len >= 4 and data[0] == 0x1A and data[1] == 0x45 and data[2] == 0xDF and data[3] == 0xA3) {
        const probe = data[0..@min(data.len, 64)];
        if (rt.containsIgnoreCase(probe, "webm")) {
            rt.println("Container: EBML / WebM");
        } else if (rt.containsIgnoreCase(probe, "matroska")) {
            rt.println("Container: EBML / Matroska (MKV)");
        } else {
            rt.println("Container: EBML (WebM/MKV)");
        }
        return true;
    }

    if (data.len >= 8 and data[0] == 0x30 and data[1] == 0x26 and data[2] == 0xB2 and data[3] == 0x75) {
        rt.println("Container: Microsoft ASF / WMV / WMA");
        return true;
    }

    rt.println("Container: Unknown or raw binary media format");
    return true;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var info_only = false;
    var fullscreen = false;
    var file_arg: ?[]const u8 = null;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "/?")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--info") or rt.eqlIgnoreCase(arg, "-info")) {
            info_only = true;
            if (args.next()) |path| file_arg = path;
        } else if (rt.eqlIgnoreCase(arg, "/fullscreen") or rt.eqlIgnoreCase(arg, "--fullscreen")) {
            fullscreen = true;
        } else if (rt.eqlIgnoreCase(arg, "/play") or rt.eqlIgnoreCase(arg, "/close")) {
            // accepted playback control flags
        } else if (file_arg == null) {
            file_arg = arg;
        }
    }

    if (file_arg) |path| {
        if (!inspectMedia(path)) rt.ExitProcess(1);
    } else if (info_only) {
        rt.eprintln("wmplayer: --info requires a file path");
        rt.ExitProcess(1);
    } else {
        rt.println("Windows Media Player ready.");
    }

    const w: i32 = if (fullscreen) 1280 else 800;
    const h: i32 = if (fullscreen) 720 else 600;
    _ = rt.presentGuiWindow("Windows Media Player", w, h);
    rt.ExitProcess(0);
}
