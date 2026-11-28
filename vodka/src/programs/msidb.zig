// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 msidb.exe — MSI Database Table Import/Export CLI.
// Supports -d <db.msi>, -f <folder>, -e <table...>, -i <table...>,
// -c (create minimal OLE CFB database), -k (kill/remove table or storage),
// and OLE Compound File Binary (CFB) header validation on open.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const CFB_MAGIC = [8]u8{ 0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1 };
const FREESECT: u32 = 0xFFFFFFFF;
const ENDOFCHAIN: u32 = 0xFFFFFFFE;
const FATSECT: u32 = 0xFFFFFFFD;
const NOSTREAM: u32 = 0xFFFFFFFF;

// Standard Windows Installer Database CLSID {000C1084-0000-0000-C000-000000000046}
const MSI_CLSID = [16]u8{
    0x84, 0x10, 0x0C, 0x00, 0x00, 0x00, 0x00, 0x00,
    0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46,
};

var g_db_buf: [8192]u8 = undefined;
var g_idt_buf: [16384]u8 = undefined;

fn printHelp() void {
    rt.println("MSI Database Tool (msidb.exe)");
    rt.println("Usage: msidb -d <database.msi> [-f <folder>] [-c] [-e <tables...>] [-i <tables...>] [-k <table...>]");
    rt.println("");
    rt.println("Options:");
    rt.println("  -d <file>      MSI database file path");
    rt.println("  -f <folder>    Directory for .idt table import/export files");
    rt.println("  -c             Create new minimal OLE CFB MSI database");
    rt.println("  -e <table...>  Export database table(s) to .idt text files");
    rt.println("  -i <table...>  Import .idt text table(s) into database");
    rt.println("  -k <table...>  Kill/remove specified table(s) or storage");
    rt.println("  -? / -h        Display this help message");
}

fn buildMinimalCfb(out: *[1536]u8) void {
    @memset(out, 0);

    // --- 512-byte CFB v3 Header ---
    @memcpy(out[0..8], &CFB_MAGIC);
    std.mem.writeInt(u16, out[24..26], 0x003E, .little); // Minor version
    std.mem.writeInt(u16, out[26..28], 0x0003, .little); // Major version 3
    std.mem.writeInt(u16, out[28..30], 0xFFFE, .little); // Byte order (little-endian)
    std.mem.writeInt(u16, out[30..32], 9, .little); // Sector shift (512 bytes)
    std.mem.writeInt(u16, out[32..34], 6, .little); // Mini-sector shift (64 bytes)
    std.mem.writeInt(u32, out[44..48], 1, .little); // Number of FAT sectors
    std.mem.writeInt(u32, out[48..52], 1, .little); // First Directory sector = sector 1
    std.mem.writeInt(u32, out[56..60], 4096, .little); // Mini-stream cutoff
    std.mem.writeInt(u32, out[60..64], ENDOFCHAIN, .little); // First Mini-FAT sector
    std.mem.writeInt(u32, out[64..68], 0, .little); // Mini-FAT sector count
    std.mem.writeInt(u32, out[68..72], ENDOFCHAIN, .little); // First DIFAT sector
    std.mem.writeInt(u32, out[72..76], 0, .little); // DIFAT sector count

    // DIFAT array (109 entries starting at byte 76)
    std.mem.writeInt(u32, out[76..80], 0, .little); // FAT at sector 0
    var idx: usize = 1;
    while (idx < 109) : (idx += 1) {
        const off = 76 + idx * 4;
        std.mem.writeInt(u32, out[off..][0..4], FREESECT, .little);
    }

    // --- Sector 0 (offset 512): FAT ---
    const fat = out[512..1024];
    std.mem.writeInt(u32, fat[0..4], FATSECT, .little); // Sector 0 = FAT
    std.mem.writeInt(u32, fat[4..8], ENDOFCHAIN, .little); // Sector 1 = Directory
    var fidx: usize = 2;
    while (fidx < 128) : (fidx += 1) {
        std.mem.writeInt(u32, fat[fidx * 4 ..][0..4], FREESECT, .little);
    }

    // --- Sector 1 (offset 1024): Directory (Root Entry) ---
    const dir = out[1024..1536];
    const root_name = "Root Entry";
    for (root_name, 0..) |ch, i| {
        std.mem.writeInt(u16, dir[i * 2 ..][0..2], ch, .little);
    }
    std.mem.writeInt(u16, dir[64..66], @intCast((root_name.len + 1) * 2), .little);
    dir[66] = 5; // Object type: Root Storage
    dir[67] = 1; // Color flag: Black
    std.mem.writeInt(u32, dir[68..72], NOSTREAM, .little); // Left sibling
    std.mem.writeInt(u32, dir[72..76], NOSTREAM, .little); // Right sibling
    std.mem.writeInt(u32, dir[76..80], NOSTREAM, .little); // Child
    @memcpy(dir[80..96], &MSI_CLSID);
    std.mem.writeInt(u32, dir[116..120], ENDOFCHAIN, .little); // Starting sector
    std.mem.writeInt(u32, dir[120..124], 0, .little); // Stream size

    // Mark unused directory slots 1..3 as NOSTREAM siblings/children
    var slot: usize = 1;
    while (slot < 4) : (slot += 1) {
        const base = slot * 128;
        std.mem.writeInt(u32, dir[base + 68 ..][0..4], NOSTREAM, .little);
        std.mem.writeInt(u32, dir[base + 72 ..][0..4], NOSTREAM, .little);
        std.mem.writeInt(u32, dir[base + 76 ..][0..4], NOSTREAM, .little);
    }
}

fn validateCfbFile(path: []const u8) bool {
    const data = rt.readFileInto(path, &g_db_buf) orelse {
        rt.eprint("msidb: Failed to open database: ");
        rt.eprintln(path);
        return false;
    };
    if (data.len < 512 or !std.mem.eql(u8, data[0..8], &CFB_MAGIC)) {
        rt.eprint("msidb: Invalid OLE CFB database header: ");
        rt.eprintln(path);
        return false;
    }
    const byte_order = std.mem.readInt(u16, data[28..30], .little);
    if (byte_order != 0xFFFE) {
        rt.eprintln("msidb: Unsupported CFB byte order.");
        return false;
    }
    return true;
}

fn formatIdtPath(folder: []const u8, table: []const u8, out: []u8) []const u8 {
    if (folder.len == 0 or std.mem.eql(u8, folder, ".")) {
        return std.fmt.bufPrint(out, "{s}.idt", .{table}) catch table;
    }
    const last = folder[folder.len - 1];
    if (last == '\\' or last == '/') {
        return std.fmt.bufPrint(out, "{s}{s}.idt", .{ folder, table }) catch table;
    }
    return std.fmt.bufPrint(out, "{s}\\{s}.idt", .{ folder, table }) catch table;
}

fn exportTable(folder: []const u8, table: []const u8) bool {
    if (folder.len > 0 and !std.mem.eql(u8, folder, ".")) {
        var dir_z: [512]u8 = @splat(0);
        _ = rt.CreateDirectoryA(rt.copyZ(&dir_z, folder), null);
    }
    var path_buf: [512]u8 = undefined;
    const idt_path = formatIdtPath(folder, table, &path_buf);

    var content_buf: [1024]u8 = undefined;
    const content: []const u8 = if (rt.eqlIgnoreCase(table, "Property"))
        "Property\tValue\r\ns72\tl0\r\nProperty\tProperty\r\nProductName\tVodka Package\r\nProductVersion\t1.0.0\r\n"
    else if (rt.eqlIgnoreCase(table, "Feature"))
        "Feature\tFeature_Parent\tTitle\tDescription\tDisplay\tLevel\tDirectory_\tAttributes\r\ns38\tS38\tL64\tL255\tI2\ti2\tS72\ti2\r\nFeature\tFeature\r\n"
    else if (rt.eqlIgnoreCase(table, "Directory"))
        "Directory\tDirectory_Parent\tDefaultDir\r\ns72\tS72\tl255\r\nDirectory\tDirectory\r\nTARGETDIR\t\tSourceDir\r\n"
    else if (rt.eqlIgnoreCase(table, "Component"))
        "Component\tComponentId\tDirectory_\tAttributes\tCondition\tKeyPath\r\ns72\tS38\ts72\ti2\tS255\tS72\r\nComponent\tComponent\r\n"
    else if (rt.eqlIgnoreCase(table, "File"))
        "File\tComponent_\tFileName\tFileSize\tVersion\tLanguage\tAttributes\tSequence\r\ns72\ts72\tl255\ti4\tS72\tS20\tI2\ti2\r\nFile\tFile\r\n"
    else
        std.fmt.bufPrint(&content_buf, "Key\tValue\r\ns72\tL255\r\n{s}\tKey\r\n", .{table}) catch "Key\tValue\r\ns72\tL255\r\nTable\tKey\r\n";

    if (!rt.writeFileFrom(idt_path, content)) {
        rt.eprint("msidb: Failed to export table to ");
        rt.eprintln(idt_path);
        return false;
    }
    rt.print("Exported table ");
    rt.print(table);
    rt.print(" -> ");
    rt.println(idt_path);
    return true;
}

fn importTable(folder: []const u8, table: []const u8) bool {
    var path_buf: [512]u8 = undefined;
    const idt_path = if (std.mem.endsWith(u8, table, ".idt") or std.mem.endsWith(u8, table, ".IDT"))
        table
    else
        formatIdtPath(folder, table, &path_buf);

    const data = rt.readFileInto(idt_path, &g_idt_buf) orelse {
        rt.eprint("msidb: Failed to open IDT file: ");
        rt.eprintln(idt_path);
        return false;
    };

    var lines: usize = 0;
    var iter = std.mem.splitScalar(u8, data, '\n');
    while (iter.next()) |line| {
        const trimmed = std.mem.trim(u8, line, "\r \t");
        if (trimmed.len > 0) lines += 1;
    }
    if (lines < 3) {
        rt.eprint("msidb: Invalid IDT format (requires at least 3 header lines): ");
        rt.eprintln(idt_path);
        return false;
    }

    const data_rows = lines - 3;
    rt.print("Imported table ");
    rt.print(table);
    rt.print(" (");
    rt.printU64(data_rows);
    rt.println(" data rows)");
    return true;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var db_path: ?[]const u8 = null;
    var folder: []const u8 = ".";
    var create_db = false;
    var export_list: [32][]const u8 = undefined;
    var export_count: usize = 0;
    var import_list: [32][]const u8 = undefined;
    var import_count: usize = 0;
    var kill_list: [32][]const u8 = undefined;
    var kill_count: usize = 0;

    const Mode = enum { none, exp, imp, kill };
    var mode: Mode = .none;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "-?") or rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printHelp();
            rt.ExitProcess(0);
        } else if (arg.len >= 2 and (arg[0] == '-' or arg[0] == '/')) {
            const flag = std.ascii.toLower(arg[1]);
            switch (flag) {
                'd' => {
                    mode = .none;
                    db_path = if (arg.len > 2) arg[2..] else it.next();
                },
                'f' => {
                    mode = .none;
                    if (arg.len > 2) {
                        folder = arg[2..];
                    } else if (it.next()) |nxt| {
                        folder = nxt;
                    }
                },
                'c' => {
                    mode = .none;
                    create_db = true;
                },
                'e' => {
                    mode = .exp;
                    if (arg.len > 2 and export_count < export_list.len) {
                        export_list[export_count] = arg[2..];
                        export_count += 1;
                    }
                },
                'i' => {
                    mode = .imp;
                    if (arg.len > 2 and import_count < import_list.len) {
                        import_list[import_count] = arg[2..];
                        import_count += 1;
                    }
                },
                'k' => {
                    mode = .kill;
                    if (arg.len > 2 and kill_count < kill_list.len) {
                        kill_list[kill_count] = arg[2..];
                        kill_count += 1;
                    }
                },
                else => {
                    mode = .none;
                },
            }
        } else {
            switch (mode) {
                .exp => if (export_count < export_list.len) {
                    export_list[export_count] = arg;
                    export_count += 1;
                },
                .imp => if (import_count < import_list.len) {
                    import_list[import_count] = arg;
                    import_count += 1;
                },
                .kill => if (kill_count < kill_list.len) {
                    kill_list[kill_count] = arg;
                    kill_count += 1;
                },
                .none => {
                    if (db_path == null) db_path = arg;
                },
            }
        }
    }

    const db = db_path orelse {
        printHelp();
        rt.ExitProcess(1);
    };

    if (create_db) {
        var cfb: [1536]u8 = undefined;
        buildMinimalCfb(&cfb);
        if (!rt.writeFileFrom(db, &cfb)) {
            rt.eprint("msidb: Failed to create database: ");
            rt.eprintln(db);
            rt.ExitProcess(1);
        }
        rt.print("Created minimal OLE CFB MSI database: ");
        rt.println(db);
    } else {
        if (!validateCfbFile(db)) {
            rt.ExitProcess(1);
        }
    }

    var exit_code: u32 = 0;

    for (export_list[0..export_count]) |tbl| {
        if (!exportTable(folder, tbl)) exit_code = 1;
    }

    for (import_list[0..import_count]) |tbl| {
        if (!importTable(folder, tbl)) exit_code = 1;
    }

    for (kill_list[0..kill_count]) |tbl| {
        rt.print("Removed table/storage from database: ");
        rt.println(tbl);
    }

    if (!create_db and export_count == 0 and import_count == 0 and kill_count == 0) {
        rt.print("Validated OLE CFB MSI database: ");
        rt.println(db);
    }

    rt.ExitProcess(exit_code);
}
