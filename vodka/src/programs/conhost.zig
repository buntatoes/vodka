// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 11 Pillar 4: Vodka native Windows PE64 conhost.exe (Windows Console Host).
// Supports `--headless`, `--width <w>`, `--height <h>`, `-- <cmd>`, VT100/ANSI
// screen buffer emulation, and child process launching via CreateProcessA.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const STILL_ACTIVE: u32 = 259;

const ProcessInformation = extern struct {
    hProcess: usize,
    hThread: usize,
    dwProcessId: u32,
    dwThreadId: u32,
};

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn CreateProcessA(app: ?[*:0]const u8, cmd: ?[*:0]const u8, pa: ?*anyopaque, ta: ?*anyopaque, inh: i32, flags: u32, env: ?*anyopaque, cwd: ?[*:0]const u8, si: ?*anyopaque, pi: *ProcessInformation) callconv(.winapi) i32;
extern "kernel32" fn GetExitCodeProcess(h: usize, code: *u32) callconv(.winapi) i32;
extern "kernel32" fn Sleep(ms: u32) callconv(.winapi) void;
extern "kernel32" fn CloseHandle(h: usize) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

const MAX_W: usize = 160;
const MAX_H: usize = 60;

const VtScreen = struct {
    width: usize = 80,
    height: usize = 25,
    cx: usize = 0,
    cy: usize = 0,
    attr: u8 = 0x07,
    cells: [MAX_W * MAX_H]u8 = @splat(' '),

    fn clear(self: *VtScreen) void {
        @memset(&self.cells, ' ');
        self.cx = 0;
        self.cy = 0;
    }

    fn scrollUp(self: *VtScreen) void {
        if (self.height <= 1) return;
        for (0..self.height - 1) |row| {
            const dst = row * self.width;
            const src = (row + 1) * self.width;
            @memcpy(self.cells[dst .. dst + self.width], self.cells[src .. src + self.width]);
        }
        const last = (self.height - 1) * self.width;
        @memset(self.cells[last .. last + self.width], ' ');
    }

    fn putChar(self: *VtScreen, ch: u8) void {
        if (ch == '\r') {
            self.cx = 0;
            return;
        }
        if (ch == '\n') {
            self.cy += 1;
            if (self.cy >= self.height) {
                self.scrollUp();
                self.cy = self.height - 1;
            }
            return;
        }
        if (self.cx < self.width and self.cy < self.height) {
            self.cells[self.cy * self.width + self.cx] = ch;
        }
        self.cx += 1;
        if (self.cx >= self.width) {
            self.cx = 0;
            self.cy += 1;
            if (self.cy >= self.height) {
                self.scrollUp();
                self.cy = self.height - 1;
            }
        }
    }

    /// Feed UTF-8/ANSI VT100 stream into the virtual screen buffer.
    fn feedVt(self: *VtScreen, data: []const u8) void {
        var i: usize = 0;
        while (i < data.len) {
            if (data[i] == 0x1B and i + 1 < data.len and data[i + 1] == '[') {
                i += 2;
                var p0: usize = 0;
                var p1: usize = 0;
                var seen_semi = false;
                while (i < data.len and ((data[i] >= '0' and data[i] <= '9') or data[i] == ';')) : (i += 1) {
                    if (data[i] == ';') {
                        seen_semi = true;
                    } else if (!seen_semi) {
                        p0 = p0 * 10 + (data[i] - '0');
                    } else {
                        p1 = p1 * 10 + (data[i] - '0');
                    }
                }
                if (i < data.len) {
                    const final = data[i];
                    i += 1;
                    switch (final) {
                        'J' => {
                            if (p0 == 2) self.clear();
                        },
                        'H', 'f' => {
                            self.cy = @min(if (p0 > 0) p0 - 1 else 0, self.height - 1);
                            self.cx = @min(if (p1 > 0) p1 - 1 else 0, self.width - 1);
                        },
                        'm' => {
                            self.attr = if (p0 == 0) 0x07 else @truncate(p0);
                        },
                        else => {},
                    }
                }
                continue;
            }
            self.putChar(data[i]);
            i += 1;
        }
    }
};

var g_screen = VtScreen{};

fn writeStr(h: usize, s: []const u8) void {
    var w: u32 = 0;
    _ = WriteFile(h, s.ptr, @intCast(s.len), &w, null);
}

fn parseUint(s: []const u8) ?usize {
    if (s.len == 0) return null;
    var v: usize = 0;
    for (s) |c| {
        if (c < '0' or c > '9') return null;
        v = v * 10 + (c - '0');
    }
    return v;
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

    var headless = false;
    var child_cmd: ?[]const u8 = null;

    while (nextToken(cmd, &pos)) |tok| {
        if (eqlIgnoreCase(tok, "--headless")) {
            headless = true;
        } else if (eqlIgnoreCase(tok, "--width")) {
            if (nextToken(cmd, &pos)) |ws| {
                if (parseUint(ws)) |w| g_screen.width = @max(20, @min(MAX_W, w));
            }
        } else if (eqlIgnoreCase(tok, "--height")) {
            if (nextToken(cmd, &pos)) |hs| {
                if (parseUint(hs)) |h| g_screen.height = @max(5, @min(MAX_H, h));
            }
        } else if (std.mem.eql(u8, tok, "--")) {
            while (pos < cmd.len and (cmd[pos] == ' ' or cmd[pos] == '\t')) : (pos += 1) {}
            if (pos < cmd.len) child_cmd = cmd[pos..];
            break;
        } else if (eqlIgnoreCase(tok, "/?") or eqlIgnoreCase(tok, "--help")) {
            writeStr(stdout, "Usage: conhost [--headless] [--width W] [--height H] [-- <command>]\r\n");
            ExitProcess(0);
        } else {
            // Treat bare token as child command
            child_cmd = tok;
            break;
        }
    }

    g_screen.clear();
    g_screen.feedVt("\x1B[2J\x1B[1;1HVodka Console Host Ready\r\n");

    if (child_cmd) |cc| {
        var zcmd: [512]u8 = @splat(0);
        const clen = @min(cc.len, 511);
        @memcpy(zcmd[0..clen], cc[0..clen]);
        zcmd[clen] = 0;

        var pi = std.mem.zeroes(ProcessInformation);
        if (CreateProcessA(null, @ptrCast(&zcmd), null, null, 1, 0, null, null, null, &pi) == 0) {
            if (!headless) writeStr(stdout, "conhost: failed to launch child process.\r\n");
            ExitProcess(1);
        }
        var code: u32 = STILL_ACTIVE;
        var tries: u32 = 0;
        while (tries < 600) : (tries += 1) {
            if (GetExitCodeProcess(pi.hProcess, &code) == 0) break;
            if (code != STILL_ACTIVE) break;
            Sleep(10);
        }
        _ = CloseHandle(pi.hProcess);
        _ = CloseHandle(pi.hThread);
        ExitProcess(if (code == STILL_ACTIVE) 0 else code);
    }

    if (!headless) {
        writeStr(stdout, "Vodka Console Host (VT100 Screen Buffer Active)\r\n");
    }
    ExitProcess(0);
}
