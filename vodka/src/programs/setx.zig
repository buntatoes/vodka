// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 8: Vodka native Windows PE64 setx.exe (replaces programs/setx/).
// Persists environment variables to HKCU\Environment via advapi32.dll -> vodkaserver RPC.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const HKEY_CURRENT_USER: usize = 0x80000001;
const KEY_ALL_ACCESS: u32 = 0xF003F;
const REG_SZ: u32 = 1;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn GetCommandLineA() callconv(.winapi) [*:0]const u8;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;
extern "advapi32" fn RegCreateKeyExA(h: usize, sub: [*:0]const u8, r: u32, c: ?[*:0]const u8, o: u32, sam: u32, sa: ?*anyopaque, res: *usize, disp: ?*u32) callconv(.winapi) i32;
extern "advapi32" fn RegSetValueExA(h: usize, name: [*:0]const u8, r: u32, typ: u32, data: [*]const u8, cb: u32) callconv(.winapi) i32;
extern "advapi32" fn RegCloseKey(h: usize) callconv(.winapi) i32;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    const cmd = GetCommandLineA();
    var kbuf: [128]u8 = @splat(0);
    var vbuf: [256]u8 = @splat(0);

    var i: usize = 0;
    while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t') : (i += 1) {}
    while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}
    var kl: usize = 0;
    while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t' and kl < 127) : ({
        i += 1;
        kl += 1;
    }) kbuf[kl] = cmd[i];
    while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}
    var vl: usize = 0;
    while (cmd[i] != 0 and vl < 255) : ({
        i += 1;
        vl += 1;
    }) vbuf[vl] = cmd[i];

    if (kl == 0 or vl == 0) ExitProcess(1);

    var hkey: usize = 0;
    if (RegCreateKeyExA(HKEY_CURRENT_USER, "Environment", 0, null, 0, KEY_ALL_ACCESS, null, &hkey, null) != 0) ExitProcess(1);
    const rc = RegSetValueExA(hkey, @ptrCast(&kbuf), 0, REG_SZ, &vbuf, @intCast(vl + 1));
    _ = RegCloseKey(hkey);
    if (rc != 0) ExitProcess(1);

    var w: u32 = 0;
    const msg = "SUCCESS: Specified value was saved.\r\n";
    _ = WriteFile(stdout, msg.ptr, msg.len, &w, null);
    ExitProcess(0);
}
