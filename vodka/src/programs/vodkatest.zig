// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 vodkatest.exe — Win32 Conformance Self-Test Runner.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

fn printUsage() void {
    rt.println("Vodka Win32 Conformance Test Runner (vodkatest)");
    rt.println("Usage: vodkatest.exe [-q] [-c] [-n]");
    rt.println("  -q   Quiet mode (only print final summary)");
    rt.println("  -c   Compact output mode");
    rt.println("  -n   Non-interactive batch mode");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var quiet = false;
    var compact = false;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "/?")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "-q")) {
            quiet = true;
        } else if (rt.eqlIgnoreCase(arg, "-c")) {
            compact = true;
        } else if (rt.eqlIgnoreCase(arg, "-n")) {
            // non-interactive mode (default safe behavior)
        }
    }

    var passed: u32 = 0;
    var failed: u32 = 0;

    if (!quiet and !compact) {
        rt.println("=== Vodka Win32 Conformance Self-Test ===");
    }

    // Test 1: GetCurrentProcessId
    const pid = rt.GetCurrentProcessId();
    if (pid != 0) {
        passed += 1;
        if (!quiet) {
            rt.print("[PASS] GetCurrentProcessId -> ");
            rt.printU64(pid);
            rt.println("");
        }
    } else {
        failed += 1;
        if (!quiet) rt.println("[FAIL] GetCurrentProcessId returned 0");
    }

    // Test 2: GetVersion
    const ver = rt.GetVersion();
    const major = ver & 0xFF;
    const minor = (ver >> 8) & 0xFF;
    const build = (ver >> 16) & 0xFFFF;
    if (ver != 0 and major > 0) {
        passed += 1;
        if (!quiet) {
            rt.print("[PASS] GetVersion -> ");
            rt.printU64(major);
            rt.print(".");
            rt.printU64(minor);
            rt.print(" build ");
            rt.printU64(build);
            rt.println("");
        }
    } else {
        failed += 1;
        if (!quiet) rt.println("[FAIL] GetVersion returned invalid value");
    }

    // Test 3: GetCurrentDirectoryA
    var cwd_buf: [512]u8 = @splat(0);
    const cwd_len = rt.GetCurrentDirectoryA(cwd_buf.len, &cwd_buf);
    if (cwd_len > 0 and cwd_len < cwd_buf.len) {
        passed += 1;
        if (!quiet) {
            rt.print("[PASS] GetCurrentDirectoryA -> ");
            rt.println(cwd_buf[0..cwd_len]);
        }
    } else {
        failed += 1;
        if (!quiet) rt.println("[FAIL] GetCurrentDirectoryA failed");
    }

    // Test 4: SetEnvironmentVariableA / GetEnvironmentVariableA round-trip
    const env_name: [*:0]const u8 = "VODKATEST_PROBE_VAR";
    const env_expected = "vodka_conformance_ok";
    const set_ok = rt.SetEnvironmentVariableA(env_name, "vodka_conformance_ok") != 0;
    var env_buf: [128]u8 = @splat(0);
    const env_len = rt.GetEnvironmentVariableA(env_name, &env_buf, env_buf.len);
    _ = rt.SetEnvironmentVariableA(env_name, null);
    if (set_ok and env_len == env_expected.len and std.mem.eql(u8, env_buf[0..env_len], env_expected)) {
        passed += 1;
        if (!quiet) rt.println("[PASS] SetEnvironmentVariableA / GetEnvironmentVariableA round-trip");
    } else {
        failed += 1;
        if (!quiet) rt.println("[FAIL] SetEnvironmentVariableA / GetEnvironmentVariableA round-trip");
    }

    // Test 5: LoadLibraryA("dxgi.dll")
    const dxgi_mod = rt.LoadLibraryA("dxgi.dll");
    if (dxgi_mod != 0) {
        passed += 1;
        if (!quiet) {
            rt.print("[PASS] LoadLibraryA(\"dxgi.dll\") -> ");
            rt.printHex(dxgi_mod);
            rt.println("");
        }
    } else {
        failed += 1;
        if (!quiet) rt.println("[FAIL] LoadLibraryA(\"dxgi.dll\") returned NULL");
    }

    if (!quiet) {
        rt.print("Results: ");
        rt.printU64(passed);
        rt.print(" passed, ");
        rt.printU64(failed);
        rt.println(" failed");
    }

    if (failed == 0) {
        rt.println("VODKATEST_OK");
        rt.ExitProcess(0);
    } else {
        rt.println("VODKATEST_FAIL");
        rt.ExitProcess(1);
    }
}
