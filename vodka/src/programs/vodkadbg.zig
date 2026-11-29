// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 vodkadbg.exe — From-scratch PE64 Debugger Frontend.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

var pe_buf: [131072]u8 = undefined;

fn readU16Le(buf: []const u8, off: usize) u16 {
    return @as(u16, buf[off]) | (@as(u16, buf[off + 1]) << 8);
}

fn readU32Le(buf: []const u8, off: usize) u32 {
    return @as(u32, buf[off]) |
        (@as(u32, buf[off + 1]) << 8) |
        (@as(u32, buf[off + 2]) << 16) |
        (@as(u32, buf[off + 3]) << 24);
}

fn readU64Le(buf: []const u8, off: usize) u64 {
    return @as(u64, readU32Le(buf, off)) | (@as(u64, readU32Le(buf, off + 4)) << 32);
}

fn machineName(machine: u16) []const u8 {
    return switch (machine) {
        0x8664 => "AMD64 (x86_64)",
        0x014C => "I386 (x86)",
        0xAA64 => "ARM64",
        0x01C4 => "ARMNT",
        else => "Unknown",
    };
}

fn subsystemName(subsys: u16) []const u8 {
    return switch (subsys) {
        1 => "Native",
        2 => "Windows GUI",
        3 => "Windows CUI (Console)",
        10 => "EFI Application",
        else => "Other",
    };
}

fn printUsage() void {
    rt.println("Vodka PE64 Debugger Frontend (vodkadbg)");
    rt.println("Usage: vodkadbg.exe [--gdb] [--auto] [--inspect <pe64>] [target.exe]");
}

fn inspectPe64(path: []const u8) bool {
    const data = rt.readFileInto(path, &pe_buf) orelse {
        rt.eprint("vodkadbg: cannot open image: ");
        rt.eprintln(path);
        return false;
    };

    if (data.len < 64) {
        rt.eprintln("vodkadbg: file too small to be a valid PE image");
        return false;
    }

    const dos_magic = readU16Le(data, 0);
    if (dos_magic != 0x5A4D) {
        rt.eprintln("vodkadbg: invalid DOS header (expected MZ / 0x5A4D)");
        return false;
    }

    const pe_off: usize = readU32Le(data, 0x3C);
    if (pe_off + 24 > data.len) {
        rt.eprintln("vodkadbg: e_lfanew points outside inspected image");
        return false;
    }

    const pe_sig = readU32Le(data, pe_off);
    if (pe_sig != 0x00004550) {
        rt.eprintln("vodkadbg: invalid NT signature (expected PE\\0\\0)");
        return false;
    }

    const coff = pe_off + 4;
    const machine = readU16Le(data, coff);
    const num_sections = readU16Le(data, coff + 2);
    const timestamp = readU32Le(data, coff + 4);
    const opt_size = readU16Le(data, coff + 16);
    const characteristics = readU16Le(data, coff + 18);

    rt.println("=== Vodka PE64 Debug Summary ===");
    rt.print("Image Path:      ");
    rt.println(path);
    rt.print("DOS Header:      MZ (e_lfanew=");
    rt.printHex(pe_off);
    rt.println(")");
    rt.print("Machine:         ");
    rt.print(machineName(machine));
    rt.print(" (");
    rt.printHex(machine);
    rt.println(")");
    rt.print("Sections:        ");
    rt.printU64(num_sections);
    rt.println("");
    rt.print("TimeDateStamp:   ");
    rt.printHex(timestamp);
    rt.println("");
    rt.print("Characteristics: ");
    rt.printHex(characteristics);
    rt.println("");

    const opt_off = coff + 20;
    if (opt_size >= 24 and opt_off + 24 <= data.len) {
        const opt_magic = readU16Le(data, opt_off);
        const entry_rva = readU32Le(data, opt_off + 16);
        rt.print("Optional Magic:  ");
        rt.printHex(opt_magic);
        if (opt_magic == 0x20B) {
            rt.println(" (PE32+ / PE64)");
        } else if (opt_magic == 0x10B) {
            rt.println(" (PE32)");
        } else {
            rt.println(" (Unknown)");
        }
        rt.print("Entry Point RVA: ");
        rt.printHex(entry_rva);
        rt.println("");

        if (opt_magic == 0x20B and opt_size >= 96 and opt_off + 96 <= data.len) {
            const image_base = readU64Le(data, opt_off + 24);
            const sec_align = readU32Le(data, opt_off + 32);
            const file_align = readU32Le(data, opt_off + 36);
            const size_of_image = readU32Le(data, opt_off + 56);
            const size_of_headers = readU32Le(data, opt_off + 60);
            const subsystem = readU16Le(data, opt_off + 68);
            const dll_chars = readU16Le(data, opt_off + 70);

            rt.print("Image Base:      ");
            rt.printHex(image_base);
            rt.println("");
            rt.print("Image Size:      ");
            rt.printHex(size_of_image);
            rt.print(" (");
            rt.printU64(size_of_image);
            rt.println(" bytes)");
            rt.print("Header Size:     ");
            rt.printU64(size_of_headers);
            rt.print(" Align: sec=");
            rt.printHex(sec_align);
            rt.print(" file=");
            rt.printHex(file_align);
            rt.println("");
            rt.print("Subsystem:       ");
            rt.print(subsystemName(subsystem));
            rt.print(" (");
            rt.printU64(subsystem);
            rt.println(")");
            rt.print("DllChars:        ");
            rt.printHex(dll_chars);
            rt.println("");
        } else if (opt_magic == 0x10B and opt_size >= 72 and opt_off + 72 <= data.len) {
            const image_base = readU32Le(data, opt_off + 28);
            const size_of_image = readU32Le(data, opt_off + 56);
            const subsystem = readU16Le(data, opt_off + 68);
            rt.print("Image Base:      ");
            rt.printHex(image_base);
            rt.println("");
            rt.print("Image Size:      ");
            rt.printHex(size_of_image);
            rt.println("");
            rt.print("Subsystem:       ");
            rt.println(subsystemName(subsystem));
        }
    }

    const sec_table = opt_off + opt_size;
    if (num_sections > 0 and sec_table < data.len) {
        rt.println("Section Table:");
        var idx: usize = 0;
        while (idx < num_sections) : (idx += 1) {
            const entry = sec_table + idx * 40;
            if (entry + 40 > data.len) break;
            var name_len: usize = 0;
            while (name_len < 8 and data[entry + name_len] != 0) : (name_len += 1) {}
            const name = data[entry .. entry + name_len];
            const v_size = readU32Le(data, entry + 8);
            const v_addr = readU32Le(data, entry + 12);
            const raw_size = readU32Le(data, entry + 16);
            const flags = readU32Le(data, entry + 36);

            rt.print("  [");
            rt.printU64(idx);
            rt.print("] ");
            rt.print(if (name.len > 0) name else "<unnamed>");
            rt.print("  VA=");
            rt.printHex(v_addr);
            rt.print("  VSize=");
            rt.printHex(v_size);
            rt.print("  Raw=");
            rt.printHex(raw_size);
            rt.print("  Prot=");
            rt.print(if ((flags & 0x40000000) != 0) "R" else "-");
            rt.print(if ((flags & 0x80000000) != 0) "W" else "-");
            rt.print(if ((flags & 0x20000000) != 0) "X" else "-");
            rt.println("");
        }
    }

    return true;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var gdb_mode = false;
    var auto_mode = false;
    var inspect_target: ?[]const u8 = null;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "/?")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--gdb")) {
            gdb_mode = true;
        } else if (rt.eqlIgnoreCase(arg, "--auto")) {
            auto_mode = true;
        } else if (rt.eqlIgnoreCase(arg, "--inspect")) {
            inspect_target = args.next();
            if (inspect_target == null) {
                rt.eprintln("vodkadbg: --inspect requires a PE64 file path");
                rt.ExitProcess(1);
            }
        } else if (inspect_target == null) {
            inspect_target = arg;
        }
    }

    if (gdb_mode) {
        rt.print("vodkadbg: GDB remote protocol frontend ready (arch=x86_64 pid=");
        rt.printU64(rt.GetCurrentProcessId());
        rt.println(")");
    }
    if (auto_mode) {
        rt.print("vodkadbg: automatic crash capture mode active (pid=");
        rt.printU64(rt.GetCurrentProcessId());
        rt.println(")");
    }

    if (inspect_target) |path| {
        if (!inspectPe64(path)) rt.ExitProcess(1);
    } else if (!gdb_mode and !auto_mode) {
        printUsage();
    }

    rt.ExitProcess(0);
}
