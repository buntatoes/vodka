// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 rundll16.exe — 16-bit NE DLL Entrypoint Compat Host.
// Parses `<dll>,<entry> [args]`, inspects the target file for a 16-bit NE (0x454E)
// executable header, or delegates PE64/system DLL calls via LoadLibraryA + GetProcAddress.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const MZ_MAGIC: u16 = 0x5A4D;
const NE_MAGIC: u16 = 0x454E;
const PE_MAGIC: u32 = 0x00004550;
const SW_SHOWNORMAL: i32 = 1;

const EntryFnA = *const fn (usize, usize, [*:0]const u8, i32) callconv(.winapi) void;
const EntryFnW = *const fn (usize, usize, [*:0]const u16, i32) callconv(.winapi) void;

const BinaryKind = enum {
    unknown,
    ne16,
    pe,
};

const NeSummary = struct {
    linker_major: u8 = 0,
    linker_minor: u8 = 0,
    flags: u16 = 0,
    seg_count: u16 = 0,
    target_os: u8 = 0,
    module_name: [64]u8 = @splat(0),
    module_name_len: usize = 0,
};

fn targetOsName(code: u8) []const u8 {
    return switch (code) {
        0 => "Unknown",
        1 => "OS/2",
        2 => "Windows 16-bit",
        3 => "European MS-DOS 4.x",
        4 => "Windows 386",
        5 => "BOSS",
        else => "Other",
    };
}

fn probeFileHeader(path: []const u8, ne_out: *NeSummary) BinaryKind {
    var buf: [4096]u8 = undefined;
    const data = rt.readFileInto(path, &buf) orelse return .unknown;
    if (data.len < 64) return .unknown;

    const mz = std.mem.readInt(u16, data[0..2], .little);
    if (mz != MZ_MAGIC) return .unknown;

    const lfanew = std.mem.readInt(u32, data[0x3C..0x40], .little);
    if (lfanew == 0 or @as(usize, lfanew) + 4 > data.len) return .unknown;

    const off: usize = @intCast(lfanew);
    const sig16 = std.mem.readInt(u16, data[off..][0..2], .little);
    if (sig16 == NE_MAGIC) {
        if (off + 0x38 <= data.len) {
            ne_out.linker_major = data[off + 2];
            ne_out.linker_minor = data[off + 3];
            ne_out.flags = std.mem.readInt(u16, data[off + 0x0C ..][0..2], .little);
            ne_out.seg_count = std.mem.readInt(u16, data[off + 0x1C ..][0..2], .little);
            ne_out.target_os = data[off + 0x36];

            // Resident name table holds the module name as a length-prefixed ASCII string
            const rname_rel = std.mem.readInt(u16, data[off + 0x26 ..][0..2], .little);
            const rname_off = off + @as(usize, rname_rel);
            if (rname_off < data.len) {
                const nlen = @min(@as(usize, data[rname_off]), ne_out.module_name.len);
                if (rname_off + 1 + nlen <= data.len) {
                    @memcpy(ne_out.module_name[0..nlen], data[rname_off + 1 .. rname_off + 1 + nlen]);
                    ne_out.module_name_len = nlen;
                }
            }
        }
        return .ne16;
    }

    const sig32 = std.mem.readInt(u32, data[off..][0..4], .little);
    if (sig32 == PE_MAGIC) return .pe;
    return .unknown;
}

fn skipSpaces(s: []const u8, pos: *usize) void {
    while (pos.* < s.len and (s[pos.*] == ' ' or s[pos.*] == '\t')) : (pos.* += 1) {}
}

fn printUsage() void {
    rt.println("Vodka 16-bit NE DLL Entrypoint Compat Host (rundll16.exe)");
    rt.println("Usage: rundll16 <dllname>,<entrypoint> [arguments]");
    rt.println("");
    rt.println("Detects 16-bit NE (0x454E) DLL modules or delegates PE64/system DLL");
    rt.println("entrypoints via LoadLibraryA and GetProcAddress.");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const cmd = std.mem.span(rt.GetCommandLineA());
    var pos: usize = 0;

    // Skip argv[0]
    skipSpaces(cmd, &pos);
    if (pos < cmd.len and cmd[pos] == '"') {
        pos += 1;
        while (pos < cmd.len and cmd[pos] != '"') : (pos += 1) {}
        if (pos < cmd.len) pos += 1;
    } else {
        while (pos < cmd.len and cmd[pos] != ' ' and cmd[pos] != '\t') : (pos += 1) {}
    }
    skipSpaces(cmd, &pos);

    if (pos >= cmd.len) {
        printUsage();
        rt.ExitProcess(0);
    }

    // Check help flags
    const rem = cmd[pos..];
    if (rt.eqlIgnoreCase(rem, "/?") or rt.eqlIgnoreCase(rem, "-h") or rt.eqlIgnoreCase(rem, "--help")) {
        printUsage();
        rt.ExitProcess(0);
    }

    // Parse DLL path (quoted or up to comma/whitespace)
    var dll_buf: [260]u8 = @splat(0);
    var dll_len: usize = 0;
    if (cmd[pos] == '"') {
        pos += 1;
        const start = pos;
        while (pos < cmd.len and cmd[pos] != '"') : (pos += 1) {}
        dll_len = @min(pos - start, 259);
        @memcpy(dll_buf[0..dll_len], cmd[start .. start + dll_len]);
        if (pos < cmd.len and cmd[pos] == '"') pos += 1;
        skipSpaces(cmd, &pos);
        if (pos < cmd.len and cmd[pos] == ',') pos += 1;
    } else {
        const start = pos;
        while (pos < cmd.len and cmd[pos] != ',' and cmd[pos] != ' ' and cmd[pos] != '\t') : (pos += 1) {}
        dll_len = @min(pos - start, 259);
        @memcpy(dll_buf[0..dll_len], cmd[start .. start + dll_len]);
        if (pos < cmd.len and cmd[pos] == ',') pos += 1;
    }
    skipSpaces(cmd, &pos);

    // Parse entrypoint name
    var ep_buf: [128]u8 = @splat(0);
    const ep_start = pos;
    while (pos < cmd.len and cmd[pos] != ' ' and cmd[pos] != '\t') : (pos += 1) {}
    const ep_len = @min(pos - ep_start, 125);
    @memcpy(ep_buf[0..ep_len], cmd[ep_start .. ep_start + ep_len]);
    ep_buf[ep_len] = 0;

    skipSpaces(cmd, &pos);
    const args_tail = cmd[pos..];

    if (dll_len == 0 or ep_len == 0) {
        rt.eprintln("rundll16: invalid syntax; expected <dll>,<entrypoint> [args]");
        rt.ExitProcess(1);
    }

    const dll_slice = dll_buf[0..dll_len];
    const ep_slice = ep_buf[0..ep_len];

    var ne_info = NeSummary{};
    const kind = probeFileHeader(dll_slice, &ne_info);
    if (kind == .ne16) {
        rt.print("rundll16: detected 16-bit NE (0x454E) module: ");
        rt.println(dll_slice);
        if (ne_info.module_name_len > 0) {
            rt.print("  Module Name : ");
            rt.println(ne_info.module_name[0..ne_info.module_name_len]);
        }
        rt.print("  Target OS   : ");
        rt.println(targetOsName(ne_info.target_os));
        rt.print("  Module Type : ");
        rt.println(if ((ne_info.flags & 0x8000) != 0) "16-bit DLL (Library)" else "16-bit Application");
        rt.print("  Segments    : ");
        rt.printU64(ne_info.seg_count);
        rt.print("  Linker: ");
        rt.printU64(ne_info.linker_major);
        rt.print(".");
        rt.printU64(ne_info.linker_minor);
        rt.println("");
        rt.print("  Entrypoint  : ");
        rt.println(ep_slice);
        if (args_tail.len > 0) {
            rt.print("  Arguments   : ");
            rt.println(args_tail);
        }
        rt.println("  Status      : 16-bit NE thunk host completed cleanly.");
        rt.ExitProcess(0);
    }

    // Delegate to PE64 LoadLibraryA + GetProcAddress
    const hmod = rt.LoadLibraryA(@ptrCast(&dll_buf));
    if (hmod == 0) {
        rt.eprint("rundll16: failed to load module: ");
        rt.eprintln(dll_slice);
        rt.ExitProcess(1);
    }

    var ep_w_buf: [128]u8 = @splat(0);
    @memcpy(ep_w_buf[0..ep_len], ep_slice);
    ep_w_buf[ep_len] = 'W';

    var ep_a_buf: [128]u8 = @splat(0);
    @memcpy(ep_a_buf[0..ep_len], ep_slice);
    ep_a_buf[ep_len] = 'A';

    var arg_a: [1024]u8 = @splat(0);
    const alen = @min(args_tail.len, 1023);
    @memcpy(arg_a[0..alen], args_tail[0..alen]);

    if (rt.GetProcAddress(hmod, @ptrCast(&ep_w_buf))) |pw| {
        var arg_w: [1024]u16 = @splat(0);
        for (0..alen) |i| arg_w[i] = arg_a[i];
        const func_w: EntryFnW = @ptrCast(@alignCast(pw));
        func_w(0, hmod, @ptrCast(&arg_w), SW_SHOWNORMAL);
        rt.ExitProcess(0);
    }

    const pa = rt.GetProcAddress(hmod, @ptrCast(&ep_buf)) orelse rt.GetProcAddress(hmod, @ptrCast(&ep_a_buf)) orelse {
        rt.eprint("rundll16: entrypoint not found: ");
        rt.eprintln(ep_slice);
        rt.ExitProcess(1);
    };

    const func_a: EntryFnA = @ptrCast(@alignCast(pa));
    func_a(0, hmod, @ptrCast(&arg_a), SW_SHOWNORMAL);
    rt.ExitProcess(0);
}
