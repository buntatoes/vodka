// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 vodkavdm.exe — From-Scratch 16-bit DOS MZ / Win16 NE
// Virtual DOS Machine Launcher.
// Inspects MZ (0x5A4D), NE (0x454E), and PE (0x00004550) binary headers,
// forwards PE executables directly to rt.runChildProcess, or reports NE/MZ layout cleanly.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const MZ_MAGIC: u16 = 0x5A4D;
const NE_MAGIC: u16 = 0x454E;
const LE_MAGIC: u16 = 0x454C;
const LX_MAGIC: u16 = 0x584C;
const PE_MAGIC: u32 = 0x00004550;

fn machineName(machine: u16) []const u8 {
    return switch (machine) {
        0x014C => "x86 (IMAGE_FILE_MACHINE_I386)",
        0x8664 => "x86_64 (IMAGE_FILE_MACHINE_AMD64)",
        0xAA64 => "ARM64 (IMAGE_FILE_MACHINE_ARM64)",
        else => "Unknown",
    };
}

fn targetOsName(code: u8) []const u8 {
    return switch (code) {
        0 => "Unknown",
        1 => "OS/2",
        2 => "Windows 16-bit",
        3 => "European MS-DOS 4.x",
        4 => "Windows 386",
        else => "Other",
    };
}

fn appendStr(buf: []u8, len: *usize, s: []const u8) void {
    const avail = buf.len - len.*;
    const n = @min(s.len, avail);
    @memcpy(buf[len.* .. len.* + n], s[0..n]);
    len.* += n;
}

fn appendQuotedIfNeeded(buf: []u8, len: *usize, arg: []const u8) void {
    var needs_quote = false;
    for (arg) |c| {
        if (c == ' ' or c == '\t') {
            needs_quote = true;
            break;
        }
    }
    if (needs_quote) appendStr(buf, len, "\"");
    appendStr(buf, len, arg);
    if (needs_quote) appendStr(buf, len, "\"");
}

fn printUsage() void {
    rt.println("Vodka Virtual DOS Machine Launcher (vodkavdm.exe)");
    rt.println("Usage: vodkavdm [--app-name <name>] [--inspect] <executable> [args...]");
    rt.println("");
    rt.println("Options:");
    rt.println("  --app-name <name>   Specify application display name");
    rt.println("  --inspect           Inspect MZ/NE/PE headers only without executing");
    rt.println("  --version           Display launcher version");
    rt.println("  /?                  Display this help message");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();
    var app_name: ?[]const u8 = null;
    var inspect_only = false;
    var target_exe: ?[]const u8 = null;
    var args_tail: []const u8 = "";

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--version") or rt.eqlIgnoreCase(arg, "-v")) {
            rt.println("vodkavdm.exe 1.0.0 — Vodka From-Scratch DOS MZ / Win16 NE Launcher");
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--app-name") or rt.eqlIgnoreCase(arg, "-a")) {
            app_name = it.next();
        } else if (rt.eqlIgnoreCase(arg, "--inspect") or rt.eqlIgnoreCase(arg, "-i")) {
            inspect_only = true;
        } else {
            target_exe = arg;
            args_tail = it.rest();
            break;
        }
    }

    const exe = target_exe orelse {
        printUsage();
        rt.ExitProcess(0);
    };

    var hdr_buf: [4096]u8 = undefined;
    const data = rt.readFileInto(exe, &hdr_buf) orelse {
        rt.eprint("vodkavdm: cannot open executable: ");
        rt.eprintln(exe);
        rt.ExitProcess(1);
    };

    if (data.len < 28) {
        rt.eprintln("vodkavdm: file is too small to be a valid DOS/Windows executable.");
        rt.ExitProcess(1);
    }

    const mz_magic = std.mem.readInt(u16, data[0..2], .little);
    if (mz_magic != MZ_MAGIC) {
        rt.eprint("vodkavdm: invalid MZ signature ");
        var hbuf: [16]u8 = undefined;
        const hs = std.fmt.bufPrint(&hbuf, "0x{X:0>4}", .{mz_magic}) catch "?";
        rt.eprint(hs);
        rt.eprintln(" (expected 0x5A4D)");
        rt.ExitProcess(1);
    }

    const e_cblp = std.mem.readInt(u16, data[2..4], .little);
    const e_cp = std.mem.readInt(u16, data[4..6], .little);
    const e_crlc = std.mem.readInt(u16, data[6..8], .little);
    const e_cparhdr = std.mem.readInt(u16, data[8..10], .little);
    const e_ss = std.mem.readInt(u16, data[14..16], .little);
    const e_sp = std.mem.readInt(u16, data[16..18], .little);
    const e_ip = std.mem.readInt(u16, data[20..22], .little);
    const e_cs = std.mem.readInt(u16, data[22..24], .little);

    const lfanew: u32 = if (data.len >= 64) std.mem.readInt(u32, data[0x3C..0x40], .little) else 0;

    // Check extended PE/NE/LE header if lfanew points inside the file
    if (lfanew >= 0x40 and @as(usize, lfanew) + 4 <= data.len) {
        const off: usize = @intCast(lfanew);
        const sig32 = std.mem.readInt(u32, data[off..][0..4], .little);
        const sig16 = std.mem.readInt(u16, data[off..][0..2], .little);

        if (sig32 == PE_MAGIC) {
            if (!inspect_only) {
                var cmd_buf: [1024]u8 = @splat(0);
                var cmd_len: usize = 0;
                appendQuotedIfNeeded(&cmd_buf, &cmd_len, exe);
                if (args_tail.len > 0) {
                    appendStr(&cmd_buf, &cmd_len, " ");
                    appendStr(&cmd_buf, &cmd_len, args_tail);
                }
                const code = rt.runChildProcess(cmd_buf[0..cmd_len]);
                rt.ExitProcess(code);
            }

            rt.print("vodkavdm: PE Executable: ");
            rt.println(app_name orelse exe);
            rt.print("  MZ Header     : 0x5A4D (e_lfanew=");
            rt.printHex(lfanew);
            rt.println(")");
            rt.println("  Extended Sig  : PE\\0\\0 (0x00004550)");
            if (off + 24 <= data.len) {
                const machine = std.mem.readInt(u16, data[off + 4 ..][0..2], .little);
                const sections = std.mem.readInt(u16, data[off + 6 ..][0..2], .little);
                const chars = std.mem.readInt(u16, data[off + 22 ..][0..2], .little);
                rt.print("  Machine       : ");
                rt.println(machineName(machine));
                rt.print("  Sections      : ");
                rt.printU64(sections);
                rt.print("  Characteristics: ");
                rt.printHex(chars);
                rt.println("");
            }
            rt.ExitProcess(0);
        }

        if (sig16 == NE_MAGIC) {
            rt.print("vodkavdm: Win16 NE Executable: ");
            rt.println(app_name orelse exe);
            rt.print("  MZ Header     : 0x5A4D (e_lfanew=");
            rt.printHex(lfanew);
            rt.println(")");
            rt.println("  Extended Sig  : NE (0x454E) — 16-bit New Executable");
            if (off + 0x40 <= data.len) {
                const lver = data[off + 2];
                const lrev = data[off + 3];
                const flags = std.mem.readInt(u16, data[off + 0x0C ..][0..2], .little);
                const init_ip = std.mem.readInt(u16, data[off + 0x14 ..][0..2], .little);
                const init_cs = std.mem.readInt(u16, data[off + 0x16 ..][0..2], .little);
                const init_sp = std.mem.readInt(u16, data[off + 0x18 ..][0..2], .little);
                const init_ss = std.mem.readInt(u16, data[off + 0x1A ..][0..2], .little);
                const segs = std.mem.readInt(u16, data[off + 0x1C ..][0..2], .little);
                const target_os = data[off + 0x36];
                const exp_min = data[off + 0x3E];
                const exp_maj = data[off + 0x3F];

                rt.print("  Target OS     : ");
                rt.println(targetOsName(target_os));
                rt.print("  Linker        : ");
                rt.printU64(lver);
                rt.print(".");
                rt.printU64(lrev);
                rt.print("  Expected WinVer: ");
                rt.printU64(exp_maj);
                rt.print(".");
                rt.printU64(exp_min);
                rt.println("");
                rt.print("  Module Flags  : ");
                rt.printHex(flags);
                rt.println(if ((flags & 0x8000) != 0) " (DLL)" else " (Application)");
                rt.print("  Segments      : ");
                rt.printU64(segs);
                rt.println("");
                rt.print("  Entry CS:IP   : ");
                rt.printHex(init_cs);
                rt.print(":");
                rt.printHex(init_ip);
                rt.print("  Stack SS:SP: ");
                rt.printHex(init_ss);
                rt.print(":");
                rt.printHex(init_sp);
                rt.println("");
            }
            rt.ExitProcess(0);
        }

        if (sig16 == LE_MAGIC or sig16 == LX_MAGIC) {
            rt.print("vodkavdm: 32-bit Linear Executable (");
            rt.print(if (sig16 == LE_MAGIC) "LE" else "LX");
            rt.print("): ");
            rt.println(app_name orelse exe);
            rt.print("  e_lfanew      : ");
            rt.printHex(lfanew);
            rt.println("");
            rt.ExitProcess(0);
        }
    }

    // Pure 16-bit DOS MZ executable
    const image_bytes: u64 = if (e_cp > 0)
        (@as(u64, e_cp - 1) * 512) + (if (e_cblp == 0) @as(u64, 512) else @as(u64, e_cblp))
    else
        0;
    const hdr_bytes: u64 = @as(u64, e_cparhdr) * 16;

    rt.print("vodkavdm: 16-bit DOS MZ Executable: ");
    rt.println(app_name orelse exe);
    rt.println("  Signature     : MZ (0x5A4D)");
    rt.print("  Header Size   : ");
    rt.printU64(hdr_bytes);
    rt.print(" bytes (");
    rt.printU64(e_cparhdr);
    rt.println(" paragraphs)");
    rt.print("  Image Size    : ");
    rt.printU64(image_bytes);
    rt.print(" bytes (");
    rt.printU64(e_cp);
    rt.println(" pages)");
    rt.print("  Relocations   : ");
    rt.printU64(e_crlc);
    rt.println("");
    rt.print("  Initial CS:IP : ");
    rt.printHex(e_cs);
    rt.print(":");
    rt.printHex(e_ip);
    rt.print("  SS:SP: ");
    rt.printHex(e_ss);
    rt.print(":");
    rt.printHex(e_sp);
    rt.println("");
    rt.ExitProcess(0);
}
