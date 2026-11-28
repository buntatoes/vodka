// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 regasm.exe — .NET Assembly COM Registration Tool.
// Supports /codebase, /tlb[:file], /regfile:<file>, /unregister (/u), /silent,
// inspects PE DOS/NT + CLR headers of the target assembly, and writes COM
// registration entries to the Registry or an exported .reg file.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const RUNTIME_VER = "v4.0.30319";

var g_pe_buf: [8192]u8 = undefined;
var g_reg_buf: [8192]u8 = undefined;

const PeInfo = struct {
    machine: u16,
    is_pe64: bool,
    has_clr_header: bool,
    clr_rva: u32,
};

fn printHelp() void {
    rt.println("Microsoft .NET Framework Assembly Registration Utility (regasm.exe)");
    rt.println("Usage: regasm <AssemblyPath> [Options]");
    rt.println("");
    rt.println("Options:");
    rt.println("  /unregister, /u       Unregister types");
    rt.println("  /tlb[:FileName]       Export the assembly to the specified type library");
    rt.println("  /regfile:<FileName>   Generate a .reg file instead of updating the Registry");
    rt.println("  /codebase             Set the CodeBase in the Registry");
    rt.println("  /silent, /s           Silent mode; suppress success messages");
    rt.println("  /nologo               Suppress copyright banner");
    rt.println("  /verbose              Display extra information");
    rt.println("  /?, /h                Display this help message");
}

fn inspectPe(path: []const u8) union(enum) { ok: PeInfo, open_failed: void, invalid_pe: void } {
    const data = rt.readFileInto(path, &g_pe_buf) orelse return .open_failed;
    if (data.len < 64) return .invalid_pe;
    if (data[0] != 'M' or data[1] != 'Z') return .invalid_pe;
    const pe_off: usize = std.mem.readInt(u32, data[0x3C..0x40], .little);
    if (pe_off + 24 + 24 > data.len) return .invalid_pe;
    if (!std.mem.eql(u8, data[pe_off .. pe_off + 4], "PE\x00\x00")) return .invalid_pe;

    const coff = data[pe_off + 4 ..];
    const machine = std.mem.readInt(u16, coff[0..2], .little);
    const opt_size = std.mem.readInt(u16, coff[16..18], .little);
    const opt_off = pe_off + 24;
    if (opt_size < 2 or opt_off + 2 > data.len) return .invalid_pe;

    const opt_magic = std.mem.readInt(u16, data[opt_off..][0..2], .little);
    const is_pe64 = (opt_magic == 0x020B);
    if (!is_pe64 and opt_magic != 0x010B) return .invalid_pe;

    // CLR Runtime Header is DataDirectory[14]:
    // PE32:   DataDirectory starts at opt + 96  => entry 14 at opt + 96 + 112 = opt + 208
    // PE32+:  DataDirectory starts at opt + 112 => entry 14 at opt + 112 + 112 = opt + 224
    const clr_dir_off = opt_off + (if (is_pe64) @as(usize, 224) else @as(usize, 208));
    var clr_rva: u32 = 0;
    var clr_sz: u32 = 0;
    if (clr_dir_off + 8 <= data.len and clr_dir_off + 8 <= opt_off + opt_size) {
        clr_rva = std.mem.readInt(u32, data[clr_dir_off..][0..4], .little);
        clr_sz = std.mem.readInt(u32, data[clr_dir_off + 4 ..][0..4], .little);
    }

    return .{ .ok = .{
        .machine = machine,
        .is_pe64 = is_pe64,
        .has_clr_header = (clr_rva != 0 and clr_sz >= 72),
        .clr_rva = clr_rva,
    } };
}

fn baseName(path: []const u8) []const u8 {
    var start: usize = 0;
    for (path, 0..) |ch, idx| {
        if (ch == '\\' or ch == '/') start = idx + 1;
    }
    return path[start..];
}

fn stripExt(name: []const u8) []const u8 {
    var i: usize = name.len;
    while (i > 0) {
        i -= 1;
        if (name[i] == '.') return name[0..i];
    }
    return name;
}

fn deriveGuid(salt: u64, seed: []const u8, out: *[38]u8) []const u8 {
    var ha: u64 = 0xcbf29ce484222325 ^ salt;
    var hb: u64 = 0x9e3779b97f4a7c15 ^ (salt *% 31);
    for (seed) |ch| {
        const lc = std.ascii.toLower(ch);
        ha = (ha ^ lc) *% 0x100000001b3;
        hb = (hb ^ (@as(u64, lc) << 5)) *% 0xbf58476d1ce4e5b9;
    }
    const p0: u32 = @truncate(ha >> 32);
    const p1: u16 = @truncate(ha >> 16);
    const p2: u16 = (@as(u16, @truncate(ha)) & 0x0FFF) | 0x4000;
    const p3: u16 = (@as(u16, @truncate(hb >> 48)) & 0x3FFF) | 0x8000;
    const p4: u48 = @truncate(hb);
    return std.fmt.bufPrint(out, "{{{X:0>8}-{X:0>4}-{X:0>4}-{X:0>4}-{X:0>12}}}", .{ p0, p1, p2, p3, p4 }) catch "{00000000-0000-4000-8000-000000000000}";
}

fn writeMinimalTlb(tlb_path: []const u8, asm_stem: []const u8) bool {
    var hdr: [128]u8 = @splat(0);
    // Standard MSFT TypeLib header magic 0x5446534D ("MSFT")
    @memcpy(hdr[0..4], "MSFT");
    std.mem.writeInt(u16, hdr[4..6], 2, .little); // Major version
    std.mem.writeInt(u16, hdr[6..8], 0, .little); // Minor version
    std.mem.writeInt(u32, hdr[12..16], 0x0409, .little); // LCID en-US
    std.mem.writeInt(u32, hdr[20..24], 3, .little); // SysKind Win64
    const n: usize = @min(asm_stem.len, 60);
    @memcpy(hdr[64 .. 64 + n], asm_stem[0..n]);
    return rt.writeFileFrom(tlb_path, &hdr);
}

fn writeRegFile(reg_path: []const u8, prog_id: []const u8, clsid: []const u8, asm_stem: []const u8, asm_path: []const u8, codebase: bool) bool {
    var escaped_path: [512]u8 = undefined;
    var elen: usize = 0;
    for (asm_path) |ch| {
        if (elen + 2 >= escaped_path.len) break;
        if (ch == '\\') {
            escaped_path[elen] = '\\';
            escaped_path[elen + 1] = '\\';
            elen += 2;
        } else {
            escaped_path[elen] = ch;
            elen += 1;
        }
    }
    const esc = escaped_path[0..elen];

    const body = if (codebase)
        std.fmt.bufPrint(
            &g_reg_buf,
            "Windows Registry Editor Version 5.00\r\n\r\n" ++
                "[HKEY_CLASSES_ROOT\\{s}]\r\n" ++
                "@=\"{s}\"\r\n\r\n" ++
                "[HKEY_CLASSES_ROOT\\{s}\\CLSID]\r\n" ++
                "@=\"{s}\"\r\n\r\n" ++
                "[HKEY_CLASSES_ROOT\\CLSID\\{s}]\r\n" ++
                "@=\"{s}\"\r\n\r\n" ++
                "[HKEY_CLASSES_ROOT\\CLSID\\{s}\\InprocServer32]\r\n" ++
                "@=\"mscoree.dll\"\r\n" ++
                "\"ThreadingModel\"=\"Both\"\r\n" ++
                "\"Class\"=\"{s}\"\r\n" ++
                "\"Assembly\"=\"{s}, Version=1.0.0.0, Culture=neutral, PublicKeyToken=null\"\r\n" ++
                "\"RuntimeVersion\"=\"{s}\"\r\n" ++
                "\"CodeBase\"=\"file:///{s}\"\r\n",
            .{ prog_id, prog_id, prog_id, clsid, clsid, prog_id, clsid, prog_id, asm_stem, RUNTIME_VER, esc },
        ) catch return false
    else
        std.fmt.bufPrint(
            &g_reg_buf,
            "Windows Registry Editor Version 5.00\r\n\r\n" ++
                "[HKEY_CLASSES_ROOT\\{s}]\r\n" ++
                "@=\"{s}\"\r\n\r\n" ++
                "[HKEY_CLASSES_ROOT\\{s}\\CLSID]\r\n" ++
                "@=\"{s}\"\r\n\r\n" ++
                "[HKEY_CLASSES_ROOT\\CLSID\\{s}]\r\n" ++
                "@=\"{s}\"\r\n\r\n" ++
                "[HKEY_CLASSES_ROOT\\CLSID\\{s}\\InprocServer32]\r\n" ++
                "@=\"mscoree.dll\"\r\n" ++
                "\"ThreadingModel\"=\"Both\"\r\n" ++
                "\"Class\"=\"{s}\"\r\n" ++
                "\"Assembly\"=\"{s}, Version=1.0.0.0, Culture=neutral, PublicKeyToken=null\"\r\n" ++
                "\"RuntimeVersion\"=\"{s}\"\r\n",
            .{ prog_id, prog_id, prog_id, clsid, clsid, prog_id, clsid, prog_id, asm_stem, RUNTIME_VER },
        ) catch return false;

    return rt.writeFileFrom(reg_path, body);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var asm_path: ?[]const u8 = null;
    var codebase = false;
    var unregister = false;
    var silent = false;
    var nologo = false;
    var verbose = false;
    var export_tlb = false;
    var tlb_path: ?[]const u8 = null;
    var regfile_path: ?[]const u8 = null;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-?") or rt.eqlIgnoreCase(arg, "/h") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printHelp();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "/codebase") or rt.eqlIgnoreCase(arg, "-codebase")) {
            codebase = true;
        } else if (rt.eqlIgnoreCase(arg, "/unregister") or rt.eqlIgnoreCase(arg, "-unregister") or rt.eqlIgnoreCase(arg, "/u") or rt.eqlIgnoreCase(arg, "-u")) {
            unregister = true;
        } else if (rt.eqlIgnoreCase(arg, "/silent") or rt.eqlIgnoreCase(arg, "-silent") or rt.eqlIgnoreCase(arg, "/s") or rt.eqlIgnoreCase(arg, "-s")) {
            silent = true;
        } else if (rt.eqlIgnoreCase(arg, "/nologo") or rt.eqlIgnoreCase(arg, "-nologo")) {
            nologo = true;
        } else if (rt.eqlIgnoreCase(arg, "/verbose") or rt.eqlIgnoreCase(arg, "-verbose")) {
            verbose = true;
        } else if (rt.eqlIgnoreCase(arg, "/tlb") or rt.eqlIgnoreCase(arg, "-tlb")) {
            export_tlb = true;
        } else if (rt.startsWithIgnoreCase(arg, "/tlb:") or rt.startsWithIgnoreCase(arg, "-tlb:")) {
            export_tlb = true;
            tlb_path = arg[5..];
        } else if (rt.startsWithIgnoreCase(arg, "/regfile:") or rt.startsWithIgnoreCase(arg, "-regfile:")) {
            regfile_path = arg[9..];
        } else if (rt.eqlIgnoreCase(arg, "/regfile")) {
            regfile_path = it.next();
        } else if (arg.len > 0 and arg[0] != '/' and arg[0] != '-' and asm_path == null) {
            asm_path = arg;
        }
    }

    if (!nologo and !silent) {
        rt.println("Microsoft .NET Framework Assembly Registration Utility version 4.8.4084.0");
    }

    const target = asm_path orelse {
        printHelp();
        rt.ExitProcess(100);
    };

    const pe_info = switch (inspectPe(target)) {
        .open_failed => {
            rt.eprint("RegAsm : error RA0000 : Unable to locate input assembly '");
            rt.eprint(target);
            rt.eprintln("'.");
            rt.ExitProcess(100);
        },
        .invalid_pe => {
            rt.eprint("RegAsm : error RA0000 : Failed to load '");
            rt.eprint(target);
            rt.eprintln("' because it is not a valid PE assembly.");
            rt.ExitProcess(100);
        },
        .ok => |info| info,
    };

    if (verbose and !silent) {
        rt.print("PE Image: ");
        rt.print(if (pe_info.is_pe64) "PE32+ (64-bit)" else "PE32 (32-bit)");
        rt.print(", Machine=");
        rt.printHex(pe_info.machine);
        rt.print(", CLR=");
        rt.println(if (pe_info.has_clr_header) "Present" else "Native/None");
    }

    const stem = stripExt(baseName(target));
    var clsid_buf: [38]u8 = undefined;
    var tlb_guid_buf: [38]u8 = undefined;
    const clsid = deriveGuid(0x52454741, stem, &clsid_buf);
    const tlb_guid = deriveGuid(0x544C4231, stem, &tlb_guid_buf);

    var progid_buf: [256]u8 = undefined;
    const prog_id = std.fmt.bufPrint(&progid_buf, "{s}.ComClass", .{stem}) catch stem;

    var asm_full_buf: [300]u8 = undefined;
    const asm_full = std.fmt.bufPrint(&asm_full_buf, "{s}, Version=1.0.0.0, Culture=neutral, PublicKeyToken=null", .{stem}) catch stem;

    var codebase_buf: [540]u8 = undefined;
    const codebase_uri = std.fmt.bufPrint(&codebase_buf, "file:///{s}", .{target}) catch target;

    if (regfile_path) |rf| {
        if (!writeRegFile(rf, prog_id, clsid, stem, target, codebase)) {
            rt.eprint("RegAsm : error RA0000 : Failed to write regfile '");
            rt.eprint(rf);
            rt.eprintln("'.");
            rt.ExitProcess(100);
        }
        if (!silent) {
            rt.print("Registry script '");
            rt.print(rf);
            rt.println("' generated successfully");
        }
        rt.ExitProcess(0);
    }

    var clsid_key_buf: [256]u8 = undefined;
    var inproc_key_buf: [256]u8 = undefined;
    var progid_clsid_buf: [256]u8 = undefined;
    const clsid_key = std.fmt.bufPrint(&clsid_key_buf, "CLSID\\{s}", .{clsid}) catch "CLSID";
    const inproc_key = std.fmt.bufPrint(&inproc_key_buf, "CLSID\\{s}\\InprocServer32", .{clsid}) catch "CLSID";
    const progid_clsid_key = std.fmt.bufPrint(&progid_clsid_buf, "{s}\\CLSID", .{prog_id}) catch prog_id;

    if (unregister) {
        _ = rt.regDeleteValue(rt.HKEY_CLASSES_ROOT, inproc_key, "Class");
        _ = rt.regDeleteValue(rt.HKEY_CLASSES_ROOT, inproc_key, "Assembly");
        _ = rt.regDeleteValue(rt.HKEY_CLASSES_ROOT, inproc_key, "RuntimeVersion");
        _ = rt.regDeleteValue(rt.HKEY_CLASSES_ROOT, inproc_key, "CodeBase");
        _ = rt.regDeleteValue(rt.HKEY_CLASSES_ROOT, inproc_key, "ThreadingModel");
        _ = rt.regDeleteValue(rt.HKEY_CLASSES_ROOT, clsid_key, "");
        _ = rt.regDeleteValue(rt.HKEY_CLASSES_ROOT, progid_clsid_key, "");
        if (!silent) rt.println("Types un-registered successfully");
    } else {
        _ = rt.regSetString(rt.HKEY_CLASSES_ROOT, prog_id, "", prog_id);
        _ = rt.regSetString(rt.HKEY_CLASSES_ROOT, progid_clsid_key, "", clsid);
        _ = rt.regSetString(rt.HKEY_CLASSES_ROOT, clsid_key, "", prog_id);
        _ = rt.regSetString(rt.HKEY_CLASSES_ROOT, inproc_key, "", "mscoree.dll");
        _ = rt.regSetString(rt.HKEY_CLASSES_ROOT, inproc_key, "ThreadingModel", "Both");
        _ = rt.regSetString(rt.HKEY_CLASSES_ROOT, inproc_key, "Class", prog_id);
        _ = rt.regSetString(rt.HKEY_CLASSES_ROOT, inproc_key, "Assembly", asm_full);
        _ = rt.regSetString(rt.HKEY_CLASSES_ROOT, inproc_key, "RuntimeVersion", RUNTIME_VER);
        if (codebase) {
            _ = rt.regSetString(rt.HKEY_CLASSES_ROOT, inproc_key, "CodeBase", codebase_uri);
        }
        if (!silent) rt.println("Types registered successfully");

        if (export_tlb) {
            var def_tlb_buf: [512]u8 = undefined;
            const out_tlb = tlb_path orelse (std.fmt.bufPrint(&def_tlb_buf, "{s}.tlb", .{stripExt(target)}) catch "out.tlb");
            if (!writeMinimalTlb(out_tlb, stem)) {
                rt.eprint("RegAsm : error RA0000 : Failed to export TypeLib '");
                rt.eprint(out_tlb);
                rt.eprintln("'.");
                rt.ExitProcess(100);
            }
            var tlb_key_buf: [256]u8 = undefined;
            const tlb_key = std.fmt.bufPrint(&tlb_key_buf, "TypeLib\\{s}\\1.0\\0\\win64", .{tlb_guid}) catch "TypeLib";
            _ = rt.regSetString(rt.HKEY_CLASSES_ROOT, tlb_key, "", out_tlb);
            if (!silent) {
                rt.print("Assembly exported to '");
                rt.print(out_tlb);
                rt.println("', and the type library was registered successfully");
            }
        }
    }

    rt.ExitProcess(0);
}
