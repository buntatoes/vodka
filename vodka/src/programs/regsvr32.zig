// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11 Pillar 4: Vodka native Windows PE64 regsvr32.exe.
// Parses `/s` (silent), `/u` (unregister), `/n` (no DllRegisterServer),
// `/i[:cmdline]` (DllInstall), and `<dll>`, invoking the DLL's COM registration
// entry points and reporting HRESULT status.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn GetProcAddress(mod: usize, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
extern "kernel32" fn FreeLibrary(mod: usize) callconv(.winapi) i32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

const DllRegFn = *const fn () callconv(.winapi) i32;
const DllInstallFn = *const fn (i32, ?[*:0]const u16) callconv(.winapi) i32;

fn writeStr(h: usize, s: []const u8) void {
    var w: u32 = 0;
    _ = WriteFile(h, s.ptr, @intCast(s.len), &w, null);
}

fn writeHex8(h: usize, val: u32) void {
    const digits = "0123456789ABCDEF";
    var buf: [10]u8 = undefined;
    buf[0] = '0';
    buf[1] = 'x';
    for (0..8) |i| {
        const shift: u5 = @intCast((7 - i) * 4);
        buf[2 + i] = digits[(val >> shift) & 0xF];
    }
    writeStr(h, &buf);
}

fn eqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        const la = if (ca >= 'A' and ca <= 'Z') ca + 32 else ca;
        const lb = if (cb >= 'A' and cb <= 'Z') cb + 32 else cb;
        if (la != lb) return false;
    }
    return true;
}

fn nextToken(cmd: []const u8, pos: *usize) ?[]const u8 {
    while (pos.* < cmd.len and (cmd[pos.*] == ' ' or cmd[pos.*] == '\t')) : (pos.* += 1) {}
    if (pos.* >= cmd.len) return null;
    if (cmd[pos.*] == '"') {
        pos.* += 1;
        const start = pos.*;
        while (pos.* < cmd.len and cmd[pos.*] != '"') : (pos.* += 1) {}
        const tok = cmd[start..pos.*];
        if (pos.* < cmd.len and cmd[pos.*] == '"') pos.* += 1;
        return tok;
    }
    const start = pos.*;
    while (pos.* < cmd.len and cmd[pos.*] != ' ' and cmd[pos.*] != '\t') : (pos.* += 1) {}
    return cmd[start..pos.*];
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd_c = GetCommandLineA();
    var cmd_len: usize = 0;
    while (cmd_c[cmd_len] != 0) : (cmd_len += 1) {}
    const cmd = cmd_c[0..cmd_len];

    var pos: usize = 0;
    _ = nextToken(cmd, &pos);

    var silent = false;
    var unregister = false;
    var no_register = false;
    var call_install = false;
    var install_cmd: ?[]const u8 = null;
    var dll_opt: ?[]const u8 = null;

    while (nextToken(cmd, &pos)) |tok| {
        if (eqlIgnoreCase(tok, "/s") or eqlIgnoreCase(tok, "-s")) {
            silent = true;
        } else if (eqlIgnoreCase(tok, "/u") or eqlIgnoreCase(tok, "-u")) {
            unregister = true;
        } else if (eqlIgnoreCase(tok, "/n") or eqlIgnoreCase(tok, "-n")) {
            no_register = true;
        } else if (eqlIgnoreCase(tok, "/i") or eqlIgnoreCase(tok, "-i")) {
            call_install = true;
        } else if (tok.len >= 3 and (tok[0] == '/' or tok[0] == '-') and (tok[1] == 'i' or tok[1] == 'I') and tok[2] == ':') {
            call_install = true;
            install_cmd = tok[3..];
        } else if (eqlIgnoreCase(tok, "/?") or eqlIgnoreCase(tok, "-h")) {
            writeStr(stdout, "Usage: regsvr32 [/u] [/s] [/n] [/i[:cmdline]] <dllname>\r\n");
            ExitProcess(0);
        } else if (dll_opt == null) {
            dll_opt = tok;
        }
    }

    const dll_name = dll_opt orelse {
        if (!silent) writeStr(stdout, "Usage: regsvr32 [/u] [/s] [/n] [/i[:cmdline]] <dllname>\r\n");
        ExitProcess(1);
    };

    var zdll: [260]u8 = @splat(0);
    const dlen = @min(dll_name.len, 259);
    @memcpy(zdll[0..dlen], dll_name[0..dlen]);
    zdll[dlen] = 0;

    const hmod = LoadLibraryA(@ptrCast(&zdll));
    if (hmod == 0) {
        if (!silent) {
            writeStr(stdout, "RegSvr32: The module \"");
            writeStr(stdout, dll_name);
            writeStr(stdout, "\" failed to load.\r\n");
        }
        ExitProcess(3);
    }
    defer _ = FreeLibrary(hmod);

    if (!no_register) {
        const entry_name: [*:0]const u8 = if (unregister) "DllUnregisterServer" else "DllRegisterServer";
        const pfn = GetProcAddress(hmod, entry_name) orelse {
            if (!silent) {
                writeStr(stdout, "RegSvr32: Entry point ");
                writeStr(stdout, std.mem.span(entry_name));
                writeStr(stdout, " was not found in ");
                writeStr(stdout, dll_name);
                writeStr(stdout, ".\r\n");
            }
            ExitProcess(4);
        };
        const reg_fn: DllRegFn = @ptrCast(@alignCast(pfn));
        const hr = reg_fn();
        if (hr < 0) {
            if (!silent) {
                writeStr(stdout, "RegSvr32: ");
                writeStr(stdout, std.mem.span(entry_name));
                writeStr(stdout, " failed with HRESULT ");
                writeHex8(stdout, @bitCast(hr));
                writeStr(stdout, ".\r\n");
            }
            ExitProcess(5);
        }
        if (!silent) {
            writeStr(stdout, "RegSvr32: ");
            writeStr(stdout, std.mem.span(entry_name));
            writeStr(stdout, " in ");
            writeStr(stdout, dll_name);
            writeStr(stdout, " succeeded.\r\n");
        }
    }

    if (call_install) {
        const pfn = GetProcAddress(hmod, "DllInstall") orelse {
            if (!silent) writeStr(stdout, "RegSvr32: DllInstall was not found.\r\n");
            ExitProcess(4);
        };
        const inst_fn: DllInstallFn = @ptrCast(@alignCast(pfn));
        var wcmd: [256]u16 = @splat(0);
        const wptr: ?[*:0]const u16 = if (install_cmd) |ic| blk: {
            const n = @min(ic.len, 255);
            for (0..n) |i| wcmd[i] = ic[i];
            wcmd[n] = 0;
            break :blk @ptrCast(&wcmd);
        } else null;
        const hr = inst_fn(if (unregister) 0 else 1, wptr);
        if (hr < 0) {
            if (!silent) {
                writeStr(stdout, "RegSvr32: DllInstall failed with HRESULT ");
                writeHex8(stdout, @bitCast(hr));
                writeStr(stdout, ".\r\n");
            }
            ExitProcess(5);
        }
        if (!silent) {
            writeStr(stdout, "RegSvr32: DllInstall in ");
            writeStr(stdout, dll_name);
            writeStr(stdout, " succeeded.\r\n");
        }
    }

    ExitProcess(0);
}
