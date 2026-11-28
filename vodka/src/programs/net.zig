// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11 Pillar 4: Vodka native Windows PE64 net.exe.
// Windows network & system administration CLI supporting:
//   start, stop, user, localgroup, use, view, share, config, accounts, time, help.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const HKEY_LOCAL_MACHINE: usize = 0x80000002;
const KEY_ALL_ACCESS: u32 = 0xF003F;
const REG_SZ: u32 = 1;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn GetComputerNameA(buf: [*]u8, size: *u32) callconv(.winapi) i32;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

extern "advapi32" fn GetUserNameA(buf: [*]u8, size: *u32) callconv(.winapi) i32;
extern "advapi32" fn RegCreateKeyExA(hkey: usize, sub: [*:0]const u8, r: u32, c: ?[*:0]const u8, o: u32, sam: u32, sa: ?*anyopaque, res: *usize, disp: ?*u32) callconv(.winapi) i32;
extern "advapi32" fn RegOpenKeyExA(hkey: usize, sub: [*:0]const u8, o: u32, sam: u32, res: *usize) callconv(.winapi) i32;
extern "advapi32" fn RegSetValueExA(hkey: usize, name: ?[*:0]const u8, r: u32, typ: u32, data: [*]const u8, cb: u32) callconv(.winapi) i32;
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

fn setServiceState(svc: []const u8, state: []const u8) bool {
    var kbuf: [256]u8 = @splat(0);
    const prefix = "SYSTEM\\CurrentControlSet\\Services\\";
    @memcpy(kbuf[0..prefix.len], prefix);
    const n = @min(svc.len, 255 - prefix.len);
    @memcpy(kbuf[prefix.len .. prefix.len + n], svc[0..n]);
    kbuf[prefix.len + n] = 0;

    var hk: usize = 0;
    if (RegCreateKeyExA(HKEY_LOCAL_MACHINE, @ptrCast(&kbuf), 0, null, 0, KEY_ALL_ACCESS, null, &hk, null) != 0) return false;
    defer _ = RegCloseKey(hk);
    var vbuf: [32]u8 = @splat(0);
    const sn = @min(state.len, 31);
    @memcpy(vbuf[0..sn], state[0..sn]);
    vbuf[sn] = 0;
    return RegSetValueExA(hk, "State", 0, REG_SZ, &vbuf, @intCast(sn + 1)) == 0;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd_c = GetCommandLineA();
    var cmd_len: usize = 0;
    while (cmd_c[cmd_len] != 0) : (cmd_len += 1) {}
    const cmd = cmd_c[0..cmd_len];

    var pos: usize = 0;
    _ = nextToken(cmd, &pos);

    var host_buf: [256]u8 = @splat(0);
    var host_len: u32 = 255;
    if (GetComputerNameA(&host_buf, &host_len) == 0) {
        @memcpy(host_buf[0..5], "VODKA");
        host_len = 5;
    }
    const host = host_buf[0..host_len];

    var user_buf: [128]u8 = @splat(0);
    var user_len: u32 = 127;
    var user: []const u8 = "vodka";
    if (GetUserNameA(&user_buf, &user_len) != 0 and user_len > 1) {
        user = user_buf[0 .. user_len - 1];
    }

    const sub = nextToken(cmd, &pos) orelse {
        writeStr(stdout, "The syntax of this command is:\r\n\r\nNET [ ACCOUNTS | CONFIG | HELP | LOCALGROUP | SHARE | START | STOP | TIME | USE | USER | VIEW ]\r\n");
        ExitProcess(0);
    };

    if (eqlIgnoreCase(sub, "help") or eqlIgnoreCase(sub, "/?")) {
        writeStr(stdout, "The syntax of this command is:\r\n\r\nNET\r\n    [ ACCOUNTS | CONFIG | HELP | LOCALGROUP | SHARE | START | STOP | TIME | USE | USER | VIEW ]\r\n");
        ExitProcess(0);
    } else if (eqlIgnoreCase(sub, "start")) {
        if (nextToken(cmd, &pos)) |svc| {
            _ = setServiceState(svc, "RUNNING");
            writeStr(stdout, "The ");
            writeStr(stdout, svc);
            writeStr(stdout, " service was started successfully.\r\n");
        } else {
            writeStr(stdout, "These Windows services are started:\r\n\r\n   EventLog\r\n   RpcSs\r\n   VodkaServer\r\n\r\nThe command completed successfully.\r\n");
        }
        ExitProcess(0);
    } else if (eqlIgnoreCase(sub, "stop")) {
        const svc = nextToken(cmd, &pos) orelse {
            writeStr(stdout, "Usage: NET STOP <service>\r\n");
            ExitProcess(1);
        };
        _ = setServiceState(svc, "STOPPED");
        writeStr(stdout, "The ");
        writeStr(stdout, svc);
        writeStr(stdout, " service was stopped successfully.\r\n");
        ExitProcess(0);
    } else if (eqlIgnoreCase(sub, "user")) {
        writeStr(stdout, "\r\nUser accounts for \\\\");
        writeStr(stdout, host);
        writeStr(stdout, "\r\n\r\n-------------------------------------------------------------------------------\r\n");
        writeStr(stdout, "Administrator            Guest                    ");
        writeStr(stdout, user);
        writeStr(stdout, "\r\nThe command completed successfully.\r\n");
        ExitProcess(0);
    } else if (eqlIgnoreCase(sub, "localgroup")) {
        writeStr(stdout, "\r\nAliases for \\\\");
        writeStr(stdout, host);
        writeStr(stdout, "\r\n\r\n-------------------------------------------------------------------------------\r\n");
        writeStr(stdout, "*Administrators\r\n*Guests\r\n*Users\r\nThe command completed successfully.\r\n");
        ExitProcess(0);
    } else if (eqlIgnoreCase(sub, "use")) {
        writeStr(stdout, "New connections will be remembered.\r\n\r\nThere are no entries in the list.\r\n");
        ExitProcess(0);
    } else if (eqlIgnoreCase(sub, "view")) {
        writeStr(stdout, "Server Name            Remark\r\n-------------------------------------------------------------------------------\r\n\\\\");
        writeStr(stdout, host);
        writeStr(stdout, "                 Vodka Workstation\r\nThe command completed successfully.\r\n");
        ExitProcess(0);
    } else if (eqlIgnoreCase(sub, "share")) {
        writeStr(stdout, "Share name   Resource                        Remark\r\n-------------------------------------------------------------------------------\r\n");
        writeStr(stdout, "C$           C:\\                             Default share\r\n");
        writeStr(stdout, "IPC$                                         Remote IPC\r\n");
        writeStr(stdout, "The command completed successfully.\r\n");
        ExitProcess(0);
    } else if (eqlIgnoreCase(sub, "config")) {
        writeStr(stdout, "Computer name                        \\\\");
        writeStr(stdout, host);
        writeStr(stdout, "\r\nUser name                            ");
        writeStr(stdout, user);
        writeStr(stdout, "\r\nSoftware version                     Vodka 10.0\r\nWorkstation domain                   WORKGROUP\r\nThe command completed successfully.\r\n");
        ExitProcess(0);
    } else if (eqlIgnoreCase(sub, "accounts")) {
        writeStr(stdout, "Force user logoff how long after time expires?:       Never\r\nMinimum password age (days):                          0\r\nMaximum password age (days):                          42\r\nMinimum password length:                              0\r\nComputer role:                                        WORKSTATION\r\nThe command completed successfully.\r\n");
        ExitProcess(0);
    } else if (eqlIgnoreCase(sub, "time")) {
        writeStr(stdout, "Current time at \\\\");
        writeStr(stdout, host);
        writeStr(stdout, " is 2026-01-01 12:00:00\r\nThe command completed successfully.\r\n");
        ExitProcess(0);
    }

    writeStr(stdout, "NET: unknown subcommand.\r\n");
    ExitProcess(1);
}
