// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 winhelp16.exe — 16-bit Windows Help (.hlp) Compat Viewer.
// Validates WinHelp 3.x/4.x binary header magic (0x00035F3F), directory offset,
// free block pointer, declared vs actual file size, and internal B+ tree header.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const WINHELP_MAGIC: u32 = 0x00035F3F; // Little-endian: 3F 5F 03 00
const BTREE_MAGIC: u16 = 0x293B; // Little-endian: ";)"
const HELP_HEADER_SIZE: usize = 16;

fn printUsage() void {
    rt.println("Vodka 16-bit Windows Help Compat Viewer (winhelp16.exe)");
    rt.println("Usage: winhelp16 [options] <file.hlp>");
    rt.println("");
    rt.println("Options:");
    rt.println("  -i <topic>      Jump to topic context string");
    rt.println("  -k <keyword>    Search for help keyword");
    rt.println("  -n <context>    Jump to numeric context ID");
    rt.println("  --info          Display detailed WinHelp header & B+ tree metadata");
    rt.println("  /?              Display this help message");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();
    var hlp_path: ?[]const u8 = null;
    var topic: ?[]const u8 = null;
    var keyword: ?[]const u8 = null;
    var context_id: ?[]const u8 = null;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "-i") or rt.eqlIgnoreCase(arg, "/i")) {
            topic = it.next();
        } else if (rt.eqlIgnoreCase(arg, "-k") or rt.eqlIgnoreCase(arg, "/k")) {
            keyword = it.next();
        } else if (rt.eqlIgnoreCase(arg, "-n") or rt.eqlIgnoreCase(arg, "/n")) {
            context_id = it.next();
        } else if (rt.eqlIgnoreCase(arg, "--info") or rt.eqlIgnoreCase(arg, "-info")) {
            // Detailed header info is printed by default
        } else if (arg.len > 0 and arg[0] != '-') {
            hlp_path = arg;
        }
    }

    const path = hlp_path orelse {
        printUsage();
        rt.ExitProcess(0);
    };

    var file_buf: [262144]u8 = undefined;
    const data = rt.readFileInto(path, &file_buf) orelse {
        rt.eprint("winhelp16: cannot open help file: ");
        rt.eprintln(path);
        rt.ExitProcess(1);
    };

    if (data.len < HELP_HEADER_SIZE) {
        rt.eprintln("winhelp16: file is too small to contain a 16-byte WinHelp header.");
        rt.ExitProcess(1);
    }

    const magic = std.mem.readInt(u32, data[0..4], .little);
    const dir_start = std.mem.readInt(u32, data[4..8], .little);
    const first_free = std.mem.readInt(u32, data[8..12], .little);
    const declared_size = std.mem.readInt(u32, data[12..16], .little);

    if (magic != WINHELP_MAGIC) {
        rt.eprint("winhelp16: invalid WinHelp magic ");
        var hbuf: [16]u8 = undefined;
        const hs = std.fmt.bufPrint(&hbuf, "0x{X:0>8}", .{magic}) catch "?";
        rt.eprint(hs);
        rt.eprintln(" (expected 0x00035F3F)");
        rt.ExitProcess(1);
    }

    if (dir_start < HELP_HEADER_SIZE or dir_start >= declared_size) {
        rt.eprintln("winhelp16: invalid directory offset in WinHelp header.");
        rt.ExitProcess(1);
    }

    if (declared_size < HELP_HEADER_SIZE) {
        rt.eprintln("winhelp16: declared file size is invalid.");
        rt.ExitProcess(1);
    }

    rt.print("WinHelp File: ");
    rt.println(path);
    rt.print("  Magic            : 0x00035F3F (Valid WinHelp)\r\n");
    rt.print("  Directory Offset : ");
    rt.printU64(dir_start);
    rt.print(" (");
    rt.printHex(dir_start);
    rt.println(")");
    rt.print("  First Free Block : ");
    if (first_free == 0xFFFFFFFF) {
        rt.println("None (0xFFFFFFFF)");
    } else {
        rt.printHex(first_free);
        rt.println("");
    }
    rt.print("  Declared Size    : ");
    rt.printU64(declared_size);
    rt.println(" bytes");
    rt.print("  Read Size        : ");
    rt.printU64(data.len);
    rt.println(" bytes");

    if (data.len < declared_size and data.len < file_buf.len) {
        rt.eprintln("winhelp16: warning — file is truncated relative to header EntireFileSize.");
        rt.ExitProcess(1);
    }

    // Inspect internal directory file header (9 bytes) + B+ tree header (38 bytes) if buffered
    const dir_off: usize = @intCast(dir_start);
    if (dir_off + 9 <= data.len) {
        const res_space = std.mem.readInt(u32, data[dir_off..][0..4], .little);
        const used_space = std.mem.readInt(u32, data[dir_off + 4 ..][0..4], .little);
        const file_flags = data[dir_off + 8];
        rt.print("  Dir File Header  : reserved=");
        rt.printU64(res_space);
        rt.print(" used=");
        rt.printU64(used_space);
        rt.print(" flags=");
        rt.printHex(file_flags);
        rt.println("");

        const bt_off = dir_off + 9;
        if (bt_off + 38 <= data.len) {
            const bt_magic = std.mem.readInt(u16, data[bt_off..][0..2], .little);
            if (bt_magic == BTREE_MAGIC) {
                const page_size = std.mem.readInt(u16, data[bt_off + 4 ..][0..2], .little);
                const total_pages = std.mem.readInt(u16, data[bt_off + 32 ..][0..2], .little);
                const total_entries = std.mem.readInt(u32, data[bt_off + 34 ..][0..4], .little);
                rt.print("  Directory B+Tree : magic=0x293B pageSize=");
                rt.printU64(page_size);
                rt.print(" pages=");
                rt.printU64(total_pages);
                rt.print(" entries=");
                rt.printU64(total_entries);
                rt.println("");
            }
        }
    }

    if (topic) |t| {
        rt.print("  Requested Topic  : ");
        rt.println(t);
    }
    if (keyword) |k| {
        rt.print("  Search Keyword   : ");
        rt.println(k);
    }
    if (context_id) |cid| {
        rt.print("  Context ID       : ");
        rt.println(cid);
    }

    rt.println("Validation: OK");
    rt.ExitProcess(0);
}
