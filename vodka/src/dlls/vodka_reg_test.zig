// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 5 live PE64 verification binary (vodka_reg_test.exe).
// Exercises advapi32.dll Registry APIs (RegCreateKeyExA, RegSetValueExA, RegQueryValueExA,
// RegFlushKey, RegDeleteValueA, RegCloseKey, GetUserNameA) over live vodkaserver AF_UNIX RPC.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;
const HKEY_LOCAL_MACHINE: usize = 0x80000002;
const KEY_ALL_ACCESS: u32 = 0xF003F;
const REG_SZ: u32 = 1;
const REG_DWORD: u32 = 4;
const ERROR_SUCCESS: i32 = 0;
const ERROR_FILE_NOT_FOUND: i32 = 2;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

extern "advapi32" fn RegCreateKeyExA(
    hkey: usize,
    subkey: [*:0]const u8,
    reserved: u32,
    class_name: ?[*:0]const u8,
    options: u32,
    sam: u32,
    sa: ?*anyopaque,
    result: *usize,
    disposition: ?*u32,
) callconv(.winapi) i32;
extern "advapi32" fn RegOpenKeyExA(hkey: usize, subkey: [*:0]const u8, options: u32, sam: u32, result: *usize) callconv(.winapi) i32;
extern "advapi32" fn RegSetValueExA(hkey: usize, name: ?[*:0]const u8, reserved: u32, val_type: u32, data: [*]const u8, cb_data: u32) callconv(.winapi) i32;
extern "advapi32" fn RegQueryValueExA(hkey: usize, name: ?[*:0]const u8, reserved: ?*u32, val_type: ?*u32, data: ?[*]u8, cb_data: ?*u32) callconv(.winapi) i32;
extern "advapi32" fn RegDeleteValueA(hkey: usize, name: [*:0]const u8) callconv(.winapi) i32;
extern "advapi32" fn RegFlushKey(hkey: usize) callconv(.winapi) i32;
extern "advapi32" fn RegCloseKey(hkey: usize) callconv(.winapi) i32;
extern "advapi32" fn GetUserNameA(buf: [*]u8, len: *u32) callconv(.winapi) i32;

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    const stdout = GetStdHandle(STD_OUTPUT_HANDLE);
    var written: u32 = 0;

    var key: usize = 0;
    var disp: u32 = 0;
    if (RegCreateKeyExA(HKEY_LOCAL_MACHINE, "Software\\Vodka\\Wave5", 0, null, 0, KEY_ALL_ACCESS, null, &key, &disp) != ERROR_SUCCESS) {
        ExitProcess(30);
    }

    const sz_val = "VodkaLiveRpc";
    if (RegSetValueExA(key, "Engine", 0, REG_SZ, sz_val.ptr, sz_val.len + 1) != ERROR_SUCCESS) {
        ExitProcess(31);
    }

    var dw_in: [4]u8 = .{ 0x05, 0x00, 0x00, 0x00 };
    if (RegSetValueExA(key, "Wave", 0, REG_DWORD, &dw_in, 4) != ERROR_SUCCESS) {
        ExitProcess(32);
    }

    if (RegFlushKey(key) != ERROR_SUCCESS) ExitProcess(33);
    _ = RegCloseKey(key);

    // Re-open and query both values
    var key2: usize = 0;
    if (RegOpenKeyExA(HKEY_LOCAL_MACHINE, "Software\\Vodka\\Wave5", 0, KEY_ALL_ACCESS, &key2) != ERROR_SUCCESS) {
        ExitProcess(34);
    }

    var out_buf: [64]u8 = @splat(0);
    var out_len: u32 = out_buf.len;
    var out_type: u32 = 0;
    if (RegQueryValueExA(key2, "Engine", null, &out_type, &out_buf, &out_len) != ERROR_SUCCESS) {
        ExitProcess(35);
    }
    if (out_buf[0] != 'V' or out_buf[5] != 'L') ExitProcess(36);

    // Delete and confirm gone
    if (RegDeleteValueA(key2, "Wave") != ERROR_SUCCESS) ExitProcess(37);
    var probe_len: u32 = 4;
    var probe_buf: [4]u8 = @splat(0);
    if (RegQueryValueExA(key2, "Wave", null, null, &probe_buf, &probe_len) != ERROR_FILE_NOT_FOUND) {
        ExitProcess(38);
    }
    _ = RegCloseKey(key2);

    // Verify GetUserNameA
    var user_buf: [64]u8 = @splat(0);
    var user_len: u32 = user_buf.len;
    if (GetUserNameA(&user_buf, &user_len) == 0 or user_len < 2) ExitProcess(39);

    const ok = "VODKA_REGISTRY_RPC_OK (advapi32.dll -> libvodka_ntdll.so -> vodkaserver)\n";
    _ = WriteFile(stdout, ok.ptr, ok.len, &written, null);
    ExitProcess(0);
}
