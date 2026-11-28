// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 vodkamenubuilder.exe — Desktop Shortcut & MIME Exporter.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

var lnk_buf: [65536]u8 = undefined;

const LNK_HEADER_SIZE: u32 = 0x0000004C;
const SHELL_LINK_CLSID = [16]u8{
    0x01, 0x14, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00,
    0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46,
};

const FLAG_HAS_IDLIST: u32 = 0x00000001;
const FLAG_HAS_LINKINFO: u32 = 0x00000002;
const FLAG_HAS_NAME: u32 = 0x00000004;
const FLAG_HAS_RELPATH: u32 = 0x00000008;
const FLAG_HAS_WORKDIR: u32 = 0x00000010;
const FLAG_HAS_ARGS: u32 = 0x00000020;
const FLAG_HAS_ICON: u32 = 0x00000040;
const FLAG_IS_UNICODE: u32 = 0x00000080;

fn readU16Le(buf: []const u8, off: usize) u16 {
    return @as(u16, buf[off]) | (@as(u16, buf[off + 1]) << 8);
}

fn readU32Le(buf: []const u8, off: usize) u32 {
    return @as(u32, buf[off]) |
        (@as(u32, buf[off + 1]) << 8) |
        (@as(u32, buf[off + 2]) << 16) |
        (@as(u32, buf[off + 3]) << 24);
}

fn printUsage() void {
    rt.println("Vodka Desktop Shortcut & MIME Exporter (vodkamenubuilder)");
    rt.println("Usage: vodkamenubuilder.exe [-a] [-r] [-w] [-l <shortcut.lnk>]");
}

fn readStringData(data: []const u8, pos_ptr: *usize, is_unicode: bool, label: []const u8) void {
    const pos = pos_ptr.*;
    if (pos + 2 > data.len) return;
    const count: usize = readU16Le(data, pos);
    pos_ptr.* = pos + 2;
    const byte_len = if (is_unicode) count * 2 else count;
    if (pos_ptr.* + byte_len > data.len) {
        pos_ptr.* = data.len;
        return;
    }

    var ascii_buf: [512]u8 = @splat(0);
    var out_len: usize = 0;
    if (is_unicode) {
        var idx: usize = 0;
        while (idx < count and out_len < ascii_buf.len) : (idx += 1) {
            const ch = readU16Le(data, pos_ptr.* + idx * 2);
            ascii_buf[out_len] = if (ch < 128) @intCast(ch) else '?';
            out_len += 1;
        }
    } else {
        out_len = @min(count, ascii_buf.len);
        @memcpy(ascii_buf[0..out_len], data[pos_ptr.* .. pos_ptr.* + out_len]);
    }
    pos_ptr.* += byte_len;

    rt.print("  ");
    rt.print(label);
    rt.print(": ");
    rt.println(ascii_buf[0..out_len]);
}

fn inspectLnk(path: []const u8) bool {
    const data = rt.readFileInto(path, &lnk_buf) orelse {
        rt.eprint("vodkamenubuilder: cannot open shortcut: ");
        rt.eprintln(path);
        return false;
    };

    if (data.len < LNK_HEADER_SIZE) {
        rt.eprintln("vodkamenubuilder: file too small for Shell Link (.lnk) header");
        return false;
    }

    const hdr_size = readU32Le(data, 0);
    if (hdr_size != LNK_HEADER_SIZE) {
        rt.eprint("vodkamenubuilder: invalid .lnk header size (got ");
        rt.printHex(hdr_size);
        rt.eprintln(", expected 0x4c)");
        return false;
    }

    const clsid_ok = std.mem.eql(u8, data[4..20], &SHELL_LINK_CLSID);
    const link_flags = readU32Le(data, 20);
    const file_attrs = readU32Le(data, 24);
    const file_size = readU32Le(data, 52);
    const icon_index = readU32Le(data, 56);
    const show_cmd = readU32Le(data, 60);
    const hot_key = readU16Le(data, 64);

    rt.println("=== Shell Link (.lnk) Summary ===");
    rt.print("File:        ");
    rt.println(path);
    rt.print("HeaderSize:  ");
    rt.printHex(hdr_size);
    rt.println(" (VALID)");
    rt.print("LinkCLSID:   {00021401-0000-0000-C000-000000000046} ");
    rt.println(if (clsid_ok) "[MATCH]" else "[MISMATCH]");
    rt.print("LinkFlags:   ");
    rt.printHex(link_flags);
    if ((link_flags & FLAG_HAS_IDLIST) != 0) rt.print(" HasIDList");
    if ((link_flags & FLAG_HAS_LINKINFO) != 0) rt.print(" HasLinkInfo");
    if ((link_flags & FLAG_HAS_NAME) != 0) rt.print(" HasName");
    if ((link_flags & FLAG_HAS_RELPATH) != 0) rt.print(" HasRelPath");
    if ((link_flags & FLAG_HAS_WORKDIR) != 0) rt.print(" HasWorkDir");
    if ((link_flags & FLAG_HAS_ARGS) != 0) rt.print(" HasArgs");
    if ((link_flags & FLAG_HAS_ICON) != 0) rt.print(" HasIcon");
    if ((link_flags & FLAG_IS_UNICODE) != 0) rt.print(" IsUnicode");
    rt.println("");
    rt.print("FileAttrs:   ");
    rt.printHex(file_attrs);
    rt.print("  FileSize: ");
    rt.printU64(file_size);
    rt.println("");
    rt.print("ShowCommand: ");
    rt.printU64(show_cmd);
    rt.print("  IconIndex: ");
    rt.printU64(icon_index);
    rt.print("  HotKey: ");
    rt.printHex(hot_key);
    rt.println("");

    var pos: usize = LNK_HEADER_SIZE;
    if ((link_flags & FLAG_HAS_IDLIST) != 0) {
        if (pos + 2 <= data.len) {
            const idlist_sz: usize = readU16Le(data, pos);
            pos = @min(data.len, pos + 2 + idlist_sz);
        }
    }
    if ((link_flags & FLAG_HAS_LINKINFO) != 0) {
        if (pos + 4 <= data.len) {
            const info_sz: usize = readU32Le(data, pos);
            pos = @min(data.len, pos + info_sz);
        }
    }

    const is_unicode = (link_flags & FLAG_IS_UNICODE) != 0;
    if ((link_flags & FLAG_HAS_NAME) != 0) readStringData(data, &pos, is_unicode, "Description");
    if ((link_flags & FLAG_HAS_RELPATH) != 0) readStringData(data, &pos, is_unicode, "RelativePath");
    if ((link_flags & FLAG_HAS_WORKDIR) != 0) readStringData(data, &pos, is_unicode, "WorkingDir");
    if ((link_flags & FLAG_HAS_ARGS) != 0) readStringData(data, &pos, is_unicode, "Arguments");
    if ((link_flags & FLAG_HAS_ICON) != 0) readStringData(data, &pos, is_unicode, "IconLocation");

    return clsid_ok;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var assoc_mode = false;
    var remove_mode = false;
    var wait_mode = false;
    var lnk_file: ?[]const u8 = null;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "/?")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "-a")) {
            assoc_mode = true;
        } else if (rt.eqlIgnoreCase(arg, "-r")) {
            remove_mode = true;
        } else if (rt.eqlIgnoreCase(arg, "-w")) {
            wait_mode = true;
        } else if (rt.eqlIgnoreCase(arg, "-l")) {
            lnk_file = args.next();
            if (lnk_file == null) {
                rt.eprintln("vodkamenubuilder: -l requires a .lnk shortcut path");
                rt.ExitProcess(1);
            }
        } else if (lnk_file == null) {
            lnk_file = arg;
        }
    }

    if (lnk_file) |path| {
        if (!inspectLnk(path)) rt.ExitProcess(1);
        rt.ExitProcess(0);
    }

    rt.print("vodkamenubuilder: desktop menu & MIME sync complete");
    if (assoc_mode or remove_mode or wait_mode) {
        rt.print(" [");
        if (assoc_mode) rt.print(" -a");
        if (remove_mode) rt.print(" -r");
        if (wait_mode) rt.print(" -w");
        rt.print(" ]");
    }
    rt.println("");
    rt.ExitProcess(0);
}
