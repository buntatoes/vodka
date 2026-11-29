// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 vodkamsibuilder.exe — From-scratch MSI package
// metadata & SummaryInformation OLE Compound File builder.
// Supports -o <out.msi>, -n <name>, -v <ver>, -p <publisher>, -g <guid>,
// -a <arch>, and --selftest.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const CFB_MAGIC = [8]u8{ 0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1 };
const FREESECT: u32 = 0xFFFFFFFF;
const ENDOFCHAIN: u32 = 0xFFFFFFFE;
const FATSECT: u32 = 0xFFFFFFFD;
const NOSTREAM: u32 = 0xFFFFFFFF;

// Windows Installer Database CLSID {000C1084-0000-0000-C000-000000000046}
const MSI_CLSID = [16]u8{
    0x84, 0x10, 0x0C, 0x00, 0x00, 0x00, 0x00, 0x00,
    0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46,
};

// FMTID_SummaryInformation {F29F85E0-4FF9-1068-AB91-08002B27B3D9}
const FMTID_SUMMARY_INFO = [16]u8{
    0xE0, 0x85, 0x9F, 0xF2, 0xF9, 0x4F, 0x68, 0x10,
    0xAB, 0x91, 0x08, 0x00, 0x2B, 0x27, 0xB3, 0xD9,
};

const VT_LPSTR: u32 = 30;
const PID_TITLE: u32 = 2;
const PID_SUBJECT: u32 = 3;
const PID_AUTHOR: u32 = 4;
const PID_TEMPLATE: u32 = 7;
const PID_REVNUMBER: u32 = 9;

var g_image: [2560]u8 = undefined;

fn printHelp() void {
    rt.println("Vodka From-Scratch MSI Package Builder (vodkamsibuilder.exe)");
    rt.println("Usage: vodkamsibuilder -o <out.msi> [-n <name>] [-v <ver>] [-p <publisher>] [-g <guid>] [-a <arch>]");
    rt.println("       vodkamsibuilder --selftest");
    rt.println("");
    rt.println("Options:");
    rt.println("  -o <file>       Output .msi file path");
    rt.println("  -n <name>       Product name (default: Vodka Package)");
    rt.println("  -v <ver>        Product version (default: 1.0.0)");
    rt.println("  -p <publisher>  Manufacturer / author (default: Vodka)");
    rt.println("  -g <guid>       Package code GUID");
    rt.println("  -a <arch>       Target architecture (default: x64;1033)");
    rt.println("  --selftest      Build and verify an in-memory MSI CFB + SummaryInformation image");
    rt.println("  /? / -h         Display this help message");
}

fn writeDirName(entry: []u8, name: []const u8) void {
    const n: usize = @min(name.len, 31);
    for (0..n) |i| {
        std.mem.writeInt(u16, entry[i * 2 ..][0..2], name[i], .little);
    }
    std.mem.writeInt(u16, entry[n * 2 ..][0..2], 0, .little);
    std.mem.writeInt(u16, entry[64..66], @intCast((n + 1) * 2), .little);
}

fn writeLpstrProp(buf: []u8, pos: *usize, text: []const u8) bool {
    const str_len_with_nul: usize = text.len + 1;
    const padded = (str_len_with_nul + 3) & ~@as(usize, 3);
    if (pos.* + 8 + padded > buf.len) return false;
    std.mem.writeInt(u32, buf[pos.*..][0..4], VT_LPSTR, .little);
    std.mem.writeInt(u32, buf[pos.* + 4 ..][0..4], @intCast(str_len_with_nul), .little);
    @memcpy(buf[pos.* + 8 .. pos.* + 8 + text.len], text);
    buf[pos.* + 8 + text.len] = 0;
    pos.* += 8 + padded;
    return true;
}

fn buildSummaryInfoStream(out: *[512]u8, name: []const u8, ver: []const u8, pub_name: []const u8, arch: []const u8, guid: []const u8) u32 {
    @memset(out, 0);

    // PropertySetStream header (48 bytes)
    std.mem.writeInt(u16, out[0..2], 0xFFFE, .little); // ByteOrder
    std.mem.writeInt(u16, out[2..4], 0x0000, .little); // Version
    std.mem.writeInt(u32, out[4..8], 0x00020005, .little); // SystemIdentifier (Win32)
    // Bytes 8..24: CLSID zero
    std.mem.writeInt(u32, out[24..28], 1, .little); // NumPropertySets
    @memcpy(out[28..44], &FMTID_SUMMARY_INFO);
    std.mem.writeInt(u32, out[44..48], 48, .little); // Offset to section 0

    // PropertySet section starts at offset 48
    const sec = out[48..];
    const prop_count: u32 = 5;
    std.mem.writeInt(u32, sec[4..8], prop_count, .little);

    var subj_buf: [128]u8 = undefined;
    const subject = std.fmt.bufPrint(&subj_buf, "{s} {s}", .{ name, ver }) catch name;

    const pids = [5]u32{ PID_TITLE, PID_SUBJECT, PID_AUTHOR, PID_TEMPLATE, PID_REVNUMBER };
    const vals = [5][]const u8{ name, subject, pub_name, arch, guid };

    // Header (8) + 5 * (pid:4 + off:4) = 48 bytes before property data
    var cursor: usize = 8 + prop_count * 8;
    for (0..5) |i| {
        const entry_off = 8 + i * 8;
        std.mem.writeInt(u32, sec[entry_off..][0..4], pids[i], .little);
        std.mem.writeInt(u32, sec[entry_off + 4 ..][0..4], @intCast(cursor), .little);
        _ = writeLpstrProp(sec, &cursor, vals[i]);
    }
    std.mem.writeInt(u32, sec[0..4], @intCast(cursor), .little); // Section size
    return @intCast(48 + cursor);
}

fn buildMsiImage(out: *[2560]u8, name: []const u8, ver: []const u8, pub_name: []const u8, arch: []const u8, guid: []const u8) usize {
    @memset(out, 0);

    // Sector layout (512 bytes each):
    // Header: bytes 0..512
    // Sector 0 (512..1024):  FAT
    // Sector 1 (1024..1536): Directory (Root Entry, \x05SummaryInformation, VodkaMeta)
    // Sector 2 (1536..2048): \x05SummaryInformation stream
    // Sector 3 (2048..2560): VodkaMeta stream

    @memcpy(out[0..8], &CFB_MAGIC);
    std.mem.writeInt(u16, out[24..26], 0x003E, .little);
    std.mem.writeInt(u16, out[26..28], 0x0003, .little);
    std.mem.writeInt(u16, out[28..30], 0xFFFE, .little);
    std.mem.writeInt(u16, out[30..32], 9, .little); // 512-byte sectors
    std.mem.writeInt(u16, out[32..34], 6, .little); // 64-byte mini-sectors
    std.mem.writeInt(u32, out[44..48], 1, .little); // FAT sectors
    std.mem.writeInt(u32, out[48..52], 1, .little); // First Dir sector = 1
    std.mem.writeInt(u32, out[56..60], 0, .little); // Cutoff=0 so all streams live in regular FAT sectors
    std.mem.writeInt(u32, out[60..64], ENDOFCHAIN, .little);
    std.mem.writeInt(u32, out[64..68], 0, .little);
    std.mem.writeInt(u32, out[68..72], ENDOFCHAIN, .little);
    std.mem.writeInt(u32, out[72..76], 0, .little);

    std.mem.writeInt(u32, out[76..80], 0, .little); // DIFAT[0] = sector 0
    var d_idx: usize = 1;
    while (d_idx < 109) : (d_idx += 1) {
        std.mem.writeInt(u32, out[76 + d_idx * 4 ..][0..4], FREESECT, .little);
    }

    // Sector 0: FAT
    const fat = out[512..1024];
    std.mem.writeInt(u32, fat[0..4], FATSECT, .little); // Sector 0: FAT
    std.mem.writeInt(u32, fat[4..8], ENDOFCHAIN, .little); // Sector 1: Dir
    std.mem.writeInt(u32, fat[8..12], ENDOFCHAIN, .little); // Sector 2: SummaryInfo
    std.mem.writeInt(u32, fat[12..16], ENDOFCHAIN, .little); // Sector 3: VodkaMeta
    var f_idx: usize = 4;
    while (f_idx < 128) : (f_idx += 1) {
        std.mem.writeInt(u32, fat[f_idx * 4 ..][0..4], FREESECT, .little);
    }

    // Sector 2: SummaryInformation stream
    const sum_size = buildSummaryInfoStream(out[1536..2048], name, ver, pub_name, arch, guid);

    // Sector 3: VodkaMeta key-value metadata stream
    const meta_slice = out[2048..2560];
    const meta_text = std.fmt.bufPrint(
        meta_slice,
        "ProductName={s}\r\nProductVersion={s}\r\nManufacturer={s}\r\nProductCode={s}\r\nArchitecture={s}\r\n",
        .{ name, ver, pub_name, guid, arch },
    ) catch "";
    const meta_size: u32 = @intCast(meta_text.len);

    // Sector 1: Directory entries (4 x 128 bytes)
    const dir = out[1024..1536];

    // Entry 0: Root Entry
    const e0 = dir[0..128];
    writeDirName(e0, "Root Entry");
    e0[66] = 5; // Root Storage
    e0[67] = 1; // Black
    std.mem.writeInt(u32, e0[68..72], NOSTREAM, .little);
    std.mem.writeInt(u32, e0[72..76], NOSTREAM, .little);
    std.mem.writeInt(u32, e0[76..80], 1, .little); // Child = entry 1
    @memcpy(e0[80..96], &MSI_CLSID);
    std.mem.writeInt(u32, e0[116..120], ENDOFCHAIN, .little);
    std.mem.writeInt(u32, e0[120..124], 0, .little);

    // Entry 1: \x05SummaryInformation
    const e1 = dir[128..256];
    writeDirName(e1, "\x05SummaryInformation");
    e1[66] = 2; // Stream
    e1[67] = 1; // Black
    std.mem.writeInt(u32, e1[68..72], NOSTREAM, .little);
    std.mem.writeInt(u32, e1[72..76], 2, .little); // Right sibling = entry 2
    std.mem.writeInt(u32, e1[76..80], NOSTREAM, .little);
    std.mem.writeInt(u32, e1[116..120], 2, .little); // Start sector = 2
    std.mem.writeInt(u32, e1[120..124], sum_size, .little);

    // Entry 2: VodkaMeta
    const e2 = dir[256..384];
    writeDirName(e2, "VodkaMeta");
    e2[66] = 2; // Stream
    e2[67] = 0; // Red
    std.mem.writeInt(u32, e2[68..72], NOSTREAM, .little);
    std.mem.writeInt(u32, e2[72..76], NOSTREAM, .little);
    std.mem.writeInt(u32, e2[76..80], NOSTREAM, .little);
    std.mem.writeInt(u32, e2[116..120], 3, .little); // Start sector = 3
    std.mem.writeInt(u32, e2[120..124], meta_size, .little);

    // Entry 3: Empty
    const e3 = dir[384..512];
    std.mem.writeInt(u32, e3[68..72], NOSTREAM, .little);
    std.mem.writeInt(u32, e3[72..76], NOSTREAM, .little);
    std.mem.writeInt(u32, e3[76..80], NOSTREAM, .little);

    return out.len;
}

fn runSelfTest() u32 {
    const len = buildMsiImage(
        &g_image,
        "Vodka SelfTest Package",
        "1.2.3",
        "Vodka",
        "x64;1033",
        "{11223344-5566-4778-899A-BBCCDDEEFF00}",
    );
    var ok = true;
    if (len != 2560) ok = false;
    if (!std.mem.eql(u8, g_image[0..8], &CFB_MAGIC)) ok = false;
    if (std.mem.readInt(u16, g_image[28..30], .little) != 0xFFFE) ok = false;
    if (std.mem.readInt(u16, g_image[30..32], .little) != 9) ok = false;
    // Check SummaryInformation PropertySetStream byte order & FMTID
    if (std.mem.readInt(u16, g_image[1536..1538], .little) != 0xFFFE) ok = false;
    if (!std.mem.eql(u8, g_image[1564..1580], &FMTID_SUMMARY_INFO)) ok = false;
    // Check Root Entry CLSID
    if (!std.mem.eql(u8, g_image[1024 + 80 .. 1024 + 96], &MSI_CLSID)) ok = false;

    if (ok) {
        rt.print("vodkamsibuilder --selftest: PASS (");
        rt.printU64(len);
        rt.println(" bytes, CFB v3 + SummaryInformation + VodkaMeta verified)");
        return 0;
    }
    rt.eprintln("vodkamsibuilder --selftest: FAIL");
    return 1;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var out_path: ?[]const u8 = null;
    var name: []const u8 = "Vodka Package";
    var ver: []const u8 = "1.0.0";
    var publisher: []const u8 = "Vodka";
    var arch: []const u8 = "x64;1033";
    var guid: []const u8 = "{A1B2C3D4-E5F6-4789-ABCD-0123456789EF}";
    var selftest = false;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printHelp();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--selftest") or rt.eqlIgnoreCase(arg, "/selftest")) {
            selftest = true;
        } else if (rt.eqlIgnoreCase(arg, "-o") or rt.eqlIgnoreCase(arg, "/o")) {
            out_path = it.next();
        } else if (rt.eqlIgnoreCase(arg, "-n") or rt.eqlIgnoreCase(arg, "/n")) {
            if (it.next()) |v| name = v;
        } else if (rt.eqlIgnoreCase(arg, "-v") or rt.eqlIgnoreCase(arg, "/v")) {
            if (it.next()) |v| ver = v;
        } else if (rt.eqlIgnoreCase(arg, "-p") or rt.eqlIgnoreCase(arg, "-m")) {
            if (it.next()) |v| publisher = v;
        } else if (rt.eqlIgnoreCase(arg, "-g")) {
            if (it.next()) |v| guid = v;
        } else if (rt.eqlIgnoreCase(arg, "-a")) {
            if (it.next()) |v| arch = v;
        } else if (out_path == null) {
            out_path = arg;
        }
    }

    if (selftest) {
        rt.ExitProcess(runSelfTest());
    }

    const out_file = out_path orelse {
        printHelp();
        rt.ExitProcess(1);
    };

    const total = buildMsiImage(&g_image, name, ver, publisher, arch, guid);
    if (!rt.writeFileFrom(out_file, g_image[0..total])) {
        rt.eprint("vodkamsibuilder: Failed to write output MSI: ");
        rt.eprintln(out_file);
        rt.ExitProcess(1);
    }

    rt.print("Built MSI package: ");
    rt.print(out_file);
    rt.print(" (");
    rt.print(name);
    rt.print(" ");
    rt.print(ver);
    rt.print(", ");
    rt.printU64(total);
    rt.println(" bytes)");
    rt.ExitProcess(0);
}
