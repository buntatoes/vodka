// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 getminidump.exe — Windows MDMP Minidump Generator & Inspector.
// -p <pid> -o <out.dmp> writes a valid binary MDMP (0x504D444D) file containing
// MINIDUMP_HEADER, MINIDUMP_DIRECTORY, MINIDUMP_SYSTEM_INFO, and MINIDUMP_MISC_INFO streams.
// -i <file.dmp> parses and validates an existing MDMP minidump file.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const MDMP_SIGNATURE: u32 = 0x504D444D; // 'MDMP' little-endian
const MDMP_VERSION: u32 = 0x0000A793; // Standard Windows Minidump version (42899)

const STREAM_THREAD_LIST: u32 = 3;
const STREAM_MODULE_LIST: u32 = 4;
const STREAM_MEMORY_LIST: u32 = 5;
const STREAM_EXCEPTION: u32 = 6;
const STREAM_SYSTEM_INFO: u32 = 7;
const STREAM_THREAD_EX_LIST: u32 = 8;
const STREAM_MEMORY64_LIST: u32 = 9;
const STREAM_COMMENT_A: u32 = 10;
const STREAM_HANDLE_DATA: u32 = 12;
const STREAM_MISC_INFO: u32 = 15;

const MINIDUMP_HEADER_SIZE: usize = 32;
const MINIDUMP_DIRECTORY_SIZE: usize = 12;
const MINIDUMP_SYSTEM_INFO_SIZE: usize = 56;
const MINIDUMP_MISC_INFO_SIZE: usize = 24;

fn streamTypeName(st: u32) []const u8 {
    return switch (st) {
        STREAM_THREAD_LIST => "ThreadListStream",
        STREAM_MODULE_LIST => "ModuleListStream",
        STREAM_MEMORY_LIST => "MemoryListStream",
        STREAM_EXCEPTION => "ExceptionStream",
        STREAM_SYSTEM_INFO => "SystemInfoStream",
        STREAM_THREAD_EX_LIST => "ThreadExListStream",
        STREAM_MEMORY64_LIST => "Memory64ListStream",
        STREAM_COMMENT_A => "CommentStreamA",
        STREAM_HANDLE_DATA => "HandleDataStream",
        STREAM_MISC_INFO => "MiscInfoStream",
        else => "OtherStream",
    };
}

fn archName(arch: u16) []const u8 {
    return switch (arch) {
        0 => "INTEL x86",
        5 => "ARM",
        6 => "IA64",
        9 => "AMD64 (x86_64)",
        12 => "ARM64",
        else => "Unknown",
    };
}

fn writeMinidump(pid: u32, out_path: []const u8) u32 {
    const stream_count: u32 = 2;
    const dir_rva: u32 = MINIDUMP_HEADER_SIZE;
    const sysinfo_rva: u32 = dir_rva + stream_count * MINIDUMP_DIRECTORY_SIZE; // 32 + 24 = 56
    const misc_rva: u32 = sysinfo_rva + MINIDUMP_SYSTEM_INFO_SIZE; // 56 + 56 = 112
    const total_size: usize = misc_rva + MINIDUMP_MISC_INFO_SIZE; // 136 bytes

    var buf: [total_size]u8 = @splat(0);

    // MINIDUMP_HEADER (32 bytes)
    std.mem.writeInt(u32, buf[0..4], MDMP_SIGNATURE, .little);
    std.mem.writeInt(u32, buf[4..8], MDMP_VERSION, .little);
    std.mem.writeInt(u32, buf[8..12], stream_count, .little);
    std.mem.writeInt(u32, buf[12..16], dir_rva, .little);
    std.mem.writeInt(u32, buf[16..20], 0, .little); // CheckSum
    std.mem.writeInt(u32, buf[20..24], 0x69290000, .little); // TimeDateStamp
    std.mem.writeInt(u64, buf[24..32], 0, .little); // Flags (MiniDumpNormal)

    // MINIDUMP_DIRECTORY[0] — SystemInfoStream
    std.mem.writeInt(u32, buf[32..36], STREAM_SYSTEM_INFO, .little);
    std.mem.writeInt(u32, buf[36..40], MINIDUMP_SYSTEM_INFO_SIZE, .little);
    std.mem.writeInt(u32, buf[40..44], sysinfo_rva, .little);

    // MINIDUMP_DIRECTORY[1] — MiscInfoStream
    std.mem.writeInt(u32, buf[44..48], STREAM_MISC_INFO, .little);
    std.mem.writeInt(u32, buf[48..52], MINIDUMP_MISC_INFO_SIZE, .little);
    std.mem.writeInt(u32, buf[52..56], misc_rva, .little);

    // MINIDUMP_SYSTEM_INFO (56 bytes at offset 56)
    const ver = rt.GetVersion();
    const major: u32 = ver & 0xFF;
    const minor: u32 = (ver >> 8) & 0xFF;
    const build: u32 = (ver >> 16) & 0xFFFF;

    var cpu_env: [16]u8 = @splat(0);
    const cpu_len = rt.GetEnvironmentVariableA("NUMBER_OF_PROCESSORS", &cpu_env, 15);
    var num_cpus: u8 = 4;
    if (cpu_len > 0) {
        if (rt.parseU64(cpu_env[0..cpu_len])) |v| {
            num_cpus = @intCast(@min(@max(v, 1), 255));
        }
    }

    const s = buf[sysinfo_rva..];
    std.mem.writeInt(u16, s[0..2], 9, .little); // PROCESSOR_ARCHITECTURE_AMD64
    std.mem.writeInt(u16, s[2..4], 6, .little); // ProcessorLevel
    std.mem.writeInt(u16, s[4..6], 0x0100, .little); // ProcessorRevision
    s[6] = num_cpus; // NumberOfProcessors
    s[7] = 1; // VER_NT_WORKSTATION
    std.mem.writeInt(u32, s[8..12], major, .little);
    std.mem.writeInt(u32, s[12..16], minor, .little);
    std.mem.writeInt(u32, s[16..20], build, .little);
    std.mem.writeInt(u32, s[20..24], 2, .little); // VER_PLATFORM_WIN32_NT
    std.mem.writeInt(u32, s[24..28], 0, .little); // CSDVersionRva
    std.mem.writeInt(u16, s[28..30], 0x0100, .little); // SuiteMask
    std.mem.writeInt(u16, s[30..32], 0, .little); // Reserved2
    // CPU_INFORMATION (24 bytes): VendorId (12 bytes) + VersionInfo + FeatureInfo + AMDExt
    @memcpy(s[32..44], "VodkaCPUx64\x00");
    std.mem.writeInt(u32, s[44..48], 0x00000600, .little);
    std.mem.writeInt(u32, s[48..52], 0x178BFBFF, .little);
    std.mem.writeInt(u32, s[52..56], 0, .little);

    // MINIDUMP_MISC_INFO (24 bytes at offset 112)
    const m = buf[misc_rva..];
    std.mem.writeInt(u32, m[0..4], MINIDUMP_MISC_INFO_SIZE, .little); // SizeOfInfo
    std.mem.writeInt(u32, m[4..8], 1, .little); // MINIDUMP_MISC1_PROCESS_ID
    std.mem.writeInt(u32, m[8..12], pid, .little); // ProcessId
    std.mem.writeInt(u32, m[12..16], 0, .little); // ProcessCreateTime
    std.mem.writeInt(u32, m[16..20], 0, .little); // ProcessUserTime
    std.mem.writeInt(u32, m[20..24], 0, .little); // ProcessKernelTime

    if (!rt.writeFileFrom(out_path, &buf)) {
        rt.eprint("getminidump: failed to write dump file: ");
        rt.eprintln(out_path);
        return 1;
    }

    rt.print("Minidump written: ");
    rt.println(out_path);
    rt.print("  Target PID   : ");
    rt.printU64(pid);
    rt.println("");
    rt.print("  Streams      : ");
    rt.printU64(stream_count);
    rt.println(" (SystemInfoStream, MiscInfoStream)");
    rt.print("  Total Bytes  : ");
    rt.printU64(total_size);
    rt.println("");
    return 0;
}

fn inspectMinidump(path: []const u8) u32 {
    var buf: [262144]u8 = undefined;
    const data = rt.readFileInto(path, &buf) orelse {
        rt.eprint("getminidump: cannot open dump file: ");
        rt.eprintln(path);
        return 1;
    };

    if (data.len < MINIDUMP_HEADER_SIZE) {
        rt.eprintln("getminidump: invalid file (smaller than 32-byte MINIDUMP_HEADER)");
        return 1;
    }

    const sig = std.mem.readInt(u32, data[0..4], .little);
    if (sig != MDMP_SIGNATURE) {
        rt.eprint("getminidump: invalid signature ");
        var hbuf: [16]u8 = undefined;
        const hs = std.fmt.bufPrint(&hbuf, "0x{x}", .{sig}) catch "?";
        rt.eprint(hs);
        rt.eprintln(" (expected 0x504d444d 'MDMP')");
        return 1;
    }

    const version = std.mem.readInt(u32, data[4..8], .little);
    const num_streams = std.mem.readInt(u32, data[8..12], .little);
    const dir_rva = std.mem.readInt(u32, data[12..16], .little);
    const checksum = std.mem.readInt(u32, data[16..20], .little);
    const timestamp = std.mem.readInt(u32, data[20..24], .little);
    const flags = std.mem.readInt(u64, data[24..32], .little);

    const dir_bytes: u64 = @as(u64, num_streams) * MINIDUMP_DIRECTORY_SIZE;
    if (@as(u64, dir_rva) + dir_bytes > data.len) {
        rt.eprintln("getminidump: stream directory extends past end of file");
        return 1;
    }

    rt.print("MDMP Minidump Inspection: ");
    rt.println(path);
    rt.print("  Signature   : MDMP (");
    rt.printHex(sig);
    rt.println(")");
    rt.print("  Version     : ");
    rt.printHex(version & 0xFFFF);
    rt.println("");
    rt.print("  Streams     : ");
    rt.printU64(num_streams);
    rt.println("");
    rt.print("  Dir RVA     : ");
    rt.printU64(dir_rva);
    rt.print("  Checksum: ");
    rt.printHex(checksum);
    rt.print("  Timestamp: ");
    rt.printHex(timestamp);
    rt.print("  Flags: ");
    rt.printHex(flags);
    rt.println("");
    rt.print("  File Size   : ");
    rt.printU64(data.len);
    rt.println(" bytes");
    rt.println("");
    rt.println("Stream Directory:");

    var idx: u32 = 0;
    while (idx < num_streams) : (idx += 1) {
        const off: usize = @intCast(dir_rva + idx * MINIDUMP_DIRECTORY_SIZE);
        const stype = std.mem.readInt(u32, data[off..][0..4], .little);
        const dsize = std.mem.readInt(u32, data[off + 4 ..][0..4], .little);
        const drva = std.mem.readInt(u32, data[off + 8 ..][0..4], .little);

        if (@as(u64, drva) + @as(u64, dsize) > data.len) {
            rt.eprintln("getminidump: stream payload extends past end of file");
            return 1;
        }

        rt.print("  [");
        rt.printU64(idx);
        rt.print("] ");
        rt.print(streamTypeName(stype));
        rt.print(" (type=");
        rt.printU64(stype);
        rt.print(", rva=");
        rt.printU64(drva);
        rt.print(", size=");
        rt.printU64(dsize);
        rt.println(")");

        if (stype == STREAM_SYSTEM_INFO and dsize >= MINIDUMP_SYSTEM_INFO_SIZE) {
            const si = data[drva..];
            const arch = std.mem.readInt(u16, si[0..2], .little);
            const cpus = si[6];
            const maj = std.mem.readInt(u32, si[8..12], .little);
            const min = std.mem.readInt(u32, si[12..16], .little);
            const bld = std.mem.readInt(u32, si[16..20], .little);
            rt.print("      Arch: ");
            rt.print(archName(arch));
            rt.print(", CPUs: ");
            rt.printU64(cpus);
            rt.print(", OS: ");
            rt.printU64(maj);
            rt.print(".");
            rt.printU64(min);
            rt.print(" Build ");
            rt.printU64(bld);
            rt.println("");
        } else if (stype == STREAM_MISC_INFO and dsize >= 12) {
            const mi = data[drva..];
            const mflags = std.mem.readInt(u32, mi[4..8], .little);
            const mpid = std.mem.readInt(u32, mi[8..12], .little);
            if ((mflags & 1) != 0) {
                rt.print("      ProcessId: ");
                rt.printU64(mpid);
                rt.println("");
            }
        }
    }

    rt.println("Validation: OK");
    return 0;
}

fn printUsage() void {
    rt.println("Vodka Windows Minidump Generator & Inspector (getminidump.exe)");
    rt.println("Usage:");
    rt.println("  getminidump -p <pid> -o <out.dmp>   Write binary MDMP minidump");
    rt.println("  getminidump -i <file.dmp>           Parse and validate an MDMP file");
    rt.println("  getminidump /?                      Display this help message");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();
    var target_pid: ?u32 = null;
    var out_path: ?[]const u8 = null;
    var inspect_path: ?[]const u8 = null;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "-p") or rt.eqlIgnoreCase(arg, "/p") or rt.eqlIgnoreCase(arg, "--pid")) {
            if (it.next()) |pstr| {
                if (rt.parseU64(pstr)) |v| {
                    target_pid = @intCast(@min(v, 0xFFFFFFFF));
                } else {
                    rt.eprintln("getminidump: invalid PID value");
                    rt.ExitProcess(1);
                }
            }
        } else if (rt.eqlIgnoreCase(arg, "-o") or rt.eqlIgnoreCase(arg, "/o") or rt.eqlIgnoreCase(arg, "--out")) {
            out_path = it.next();
        } else if (rt.eqlIgnoreCase(arg, "-i") or rt.eqlIgnoreCase(arg, "/i") or rt.eqlIgnoreCase(arg, "--inspect")) {
            inspect_path = it.next();
        }
    }

    if (inspect_path) |path| {
        rt.ExitProcess(inspectMinidump(path));
    }

    if (out_path) |path| {
        const pid = target_pid orelse rt.GetCurrentProcessId();
        rt.ExitProcess(writeMinidump(pid, path));
    }

    printUsage();
    rt.ExitProcess(0);
}
