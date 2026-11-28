// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11 Pillar 4: Vodka native Windows PE64 sc.exe (Service Control Manager CLI).
// Supports query, qc, create, delete, start, stop, config backed by Registry
// HKLM\SYSTEM\CurrentControlSet\Services via advapi32.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const HKEY_LOCAL_MACHINE: usize = 0x80000002;
const KEY_ALL_ACCESS: u32 = 0xF003F;
const REG_SZ: u32 = 1;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

extern "advapi32" fn RegCreateKeyExA(hkey: usize, sub: [*:0]const u8, r: u32, c: ?[*:0]const u8, o: u32, sam: u32, sa: ?*anyopaque, res: *usize, disp: ?*u32) callconv(.winapi) i32;
extern "advapi32" fn RegOpenKeyExA(hkey: usize, sub: [*:0]const u8, o: u32, sam: u32, res: *usize) callconv(.winapi) i32;
extern "advapi32" fn RegSetValueExA(hkey: usize, name: ?[*:0]const u8, r: u32, typ: u32, data: [*]const u8, cb: u32) callconv(.winapi) i32;
extern "advapi32" fn RegQueryValueExA(hkey: usize, name: ?[*:0]const u8, r: ?*u32, typ: ?*u32, data: ?[*]u8, cb: ?*u32) callconv(.winapi) i32;
extern "advapi32" fn RegDeleteValueA(hkey: usize, name: [*:0]const u8) callconv(.winapi) i32;
extern "advapi32" fn RegCloseKey(hkey: usize) callconv(.winapi) i32;

fn writeStr(h: usize, s: []const u8) void {
    var w: u32 = 0;
    _ = WriteFile(h, s.ptr, @intCast(s.len), &w, null);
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

fn makeSvcKeyPath(buf: *[256]u8, svc: []const u8) [*:0]const u8 {
    const prefix = "SYSTEM\\CurrentControlSet\\Services\\";
    @memcpy(buf[0..prefix.len], prefix);
    const n = @min(svc.len, 255 - prefix.len);
    @memcpy(buf[prefix.len .. prefix.len + n], svc[0..n]);
    buf[prefix.len + n] = 0;
    return @ptrCast(buf);
}

fn setRegStr(hkey: usize, name: [*:0]const u8, val: []const u8) void {
    var buf: [256]u8 = @splat(0);
    const n = @min(val.len, 255);
    @memcpy(buf[0..n], val[0..n]);
    buf[n] = 0;
    _ = RegSetValueExA(hkey, name, 0, REG_SZ, &buf, @intCast(n + 1));
}

fn queryRegStr(hkey: usize, name: [*:0]const u8, out: *[256]u8) ?[]const u8 {
    var sz: u32 = 255;
    if (RegQueryValueExA(hkey, name, null, null, out, &sz) != 0) return null;
    var n: usize = 0;
    while (n < sz and out[n] != 0) : (n += 1) {}
    return out[0..n];
}

fn printServiceStatus(stdout: usize, svc: []const u8, state_str: []const u8) void {
    writeStr(stdout, "\r\nSERVICE_NAME: ");
    writeStr(stdout, svc);
    writeStr(stdout, "\r\n        TYPE               : 10  WIN32_OWN_PROCESS\r\n");
    writeStr(stdout, "        STATE              : ");
    if (eqlIgnoreCase(state_str, "RUNNING")) {
        writeStr(stdout, "4  RUNNING\r\n");
    } else {
        writeStr(stdout, "1  STOPPED\r\n");
    }
    writeStr(stdout, "        WIN32_EXIT_CODE    : 0  (0x0)\r\n");
    writeStr(stdout, "        SERVICE_EXIT_CODE  : 0  (0x0)\r\n");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd_c = GetCommandLineA();
    var cmd_len: usize = 0;
    while (cmd_c[cmd_len] != 0) : (cmd_len += 1) {}
    const cmd = cmd_c[0..cmd_len];

    var pos: usize = 0;
    _ = nextToken(cmd, &pos);

    const verb = nextToken(cmd, &pos) orelse {
        writeStr(stdout, "DESCRIPTION:\r\n        SC is a command line program used for communicating with the\r\n        Service Control Manager and services.\r\nUSAGE:\r\n        sc <query|qc|create|delete|start|stop|config> [service name] [options...]\r\n");
        ExitProcess(0);
    };

    if (eqlIgnoreCase(verb, "query")) {
        const svc_opt = nextToken(cmd, &pos);
        if (svc_opt) |svc| {
            var kbuf: [256]u8 = @splat(0);
            var hk: usize = 0;
            if (RegOpenKeyExA(HKEY_LOCAL_MACHINE, makeSvcKeyPath(&kbuf, svc), 0, KEY_ALL_ACCESS, &hk) != 0) {
                writeStr(stdout, "[SC] EnumQueryServicesStatus:OpenService FAILED 1060:\r\nThe specified service does not exist as an installed service.\r\n");
                ExitProcess(1060);
            }
            defer _ = RegCloseKey(hk);
            var st_buf: [256]u8 = @splat(0);
            const state = queryRegStr(hk, "State", &st_buf) orelse "STOPPED";
            printServiceStatus(stdout, svc, state);
            ExitProcess(0);
        } else {
            printServiceStatus(stdout, "RpcSs", "RUNNING");
            printServiceStatus(stdout, "EventLog", "RUNNING");
            printServiceStatus(stdout, "VodkaServer", "RUNNING");
            ExitProcess(0);
        }
    } else if (eqlIgnoreCase(verb, "qc")) {
        const svc = nextToken(cmd, &pos) orelse ExitProcess(1);
        var kbuf: [256]u8 = @splat(0);
        var hk: usize = 0;
        if (RegOpenKeyExA(HKEY_LOCAL_MACHINE, makeSvcKeyPath(&kbuf, svc), 0, KEY_ALL_ACCESS, &hk) != 0) {
            writeStr(stdout, "[SC] OpenService FAILED 1060: service not found.\r\n");
            ExitProcess(1060);
        }
        defer _ = RegCloseKey(hk);
        var ip_buf: [256]u8 = @splat(0);
        var dn_buf: [256]u8 = @splat(0);
        var st_buf: [256]u8 = @splat(0);
        const img = queryRegStr(hk, "ImagePath", &ip_buf) orelse "";
        const dname = queryRegStr(hk, "DisplayName", &dn_buf) orelse svc;
        const start_mode = queryRegStr(hk, "Start", &st_buf) orelse "demand";

        writeStr(stdout, "[SC] QueryServiceConfig SUCCESS\r\n\r\nSERVICE_NAME: ");
        writeStr(stdout, svc);
        writeStr(stdout, "\r\n        TYPE               : 10  WIN32_OWN_PROCESS\r\n        START_TYPE         : ");
        writeStr(stdout, start_mode);
        writeStr(stdout, "\r\n        BINARY_PATH_NAME   : ");
        writeStr(stdout, img);
        writeStr(stdout, "\r\n        DISPLAY_NAME       : ");
        writeStr(stdout, dname);
        writeStr(stdout, "\r\n");
        ExitProcess(0);
    } else if (eqlIgnoreCase(verb, "create") or eqlIgnoreCase(verb, "config")) {
        const svc = nextToken(cmd, &pos) orelse ExitProcess(1);
        var kbuf: [256]u8 = @splat(0);
        var hk: usize = 0;
        if (RegCreateKeyExA(HKEY_LOCAL_MACHINE, makeSvcKeyPath(&kbuf, svc), 0, null, 0, KEY_ALL_ACCESS, null, &hk, null) != 0) {
            writeStr(stdout, "[SC] CreateService/ChangeServiceConfig FAILED.\r\n");
            ExitProcess(1);
        }
        defer _ = RegCloseKey(hk);

        if (eqlIgnoreCase(verb, "create")) {
            setRegStr(hk, "DisplayName", svc);
            setRegStr(hk, "State", "STOPPED");
            setRegStr(hk, "Start", "demand");
        }

        while (nextToken(cmd, &pos)) |tok| {
            if (eqlIgnoreCase(tok, "binPath=")) {
                if (nextToken(cmd, &pos)) |val| setRegStr(hk, "ImagePath", val);
            } else if (eqlIgnoreCase(tok, "DisplayName=")) {
                if (nextToken(cmd, &pos)) |val| setRegStr(hk, "DisplayName", val);
            } else if (eqlIgnoreCase(tok, "start=")) {
                if (nextToken(cmd, &pos)) |val| setRegStr(hk, "Start", val);
            }
        }
        if (eqlIgnoreCase(verb, "create")) {
            writeStr(stdout, "[SC] CreateService SUCCESS\r\n");
        } else {
            writeStr(stdout, "[SC] ChangeServiceConfig SUCCESS\r\n");
        }
        ExitProcess(0);
    } else if (eqlIgnoreCase(verb, "start") or eqlIgnoreCase(verb, "stop")) {
        const svc = nextToken(cmd, &pos) orelse ExitProcess(1);
        var kbuf: [256]u8 = @splat(0);
        var hk: usize = 0;
        if (RegOpenKeyExA(HKEY_LOCAL_MACHINE, makeSvcKeyPath(&kbuf, svc), 0, KEY_ALL_ACCESS, &hk) != 0) {
            writeStr(stdout, "[SC] OpenService FAILED 1060: service not found.\r\n");
            ExitProcess(1060);
        }
        defer _ = RegCloseKey(hk);
        const new_state = if (eqlIgnoreCase(verb, "start")) "RUNNING" else "STOPPED";
        setRegStr(hk, "State", new_state);
        printServiceStatus(stdout, svc, new_state);
        ExitProcess(0);
    } else if (eqlIgnoreCase(verb, "delete")) {
        const svc = nextToken(cmd, &pos) orelse ExitProcess(1);
        var kbuf: [256]u8 = @splat(0);
        var hk: usize = 0;
        if (RegOpenKeyExA(HKEY_LOCAL_MACHINE, makeSvcKeyPath(&kbuf, svc), 0, KEY_ALL_ACCESS, &hk) != 0) {
            writeStr(stdout, "[SC] OpenService FAILED 1060: service not found.\r\n");
            ExitProcess(1060);
        }
        _ = RegDeleteValueA(hk, "ImagePath");
        _ = RegDeleteValueA(hk, "DisplayName");
        _ = RegDeleteValueA(hk, "State");
        _ = RegDeleteValueA(hk, "Start");
        _ = RegCloseKey(hk);
        writeStr(stdout, "[SC] DeleteService SUCCESS\r\n");
        ExitProcess(0);
    }

    writeStr(stdout, "SC: unrecognized command.\r\n");
    ExitProcess(1);
}
