// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 tabtip.exe — Touch Keyboard & Handwriting Panel Host.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const TABTIP_KEY = "Software\\Microsoft\\TabletTip\\1.7";

fn printUsage() void {
    rt.println("Vodka Touch Keyboard & Handwriting Panel (TabTip)");
    rt.println("Usage: tabtip.exe [--show | --hide | --status]");
}

fn showStatus() void {
    var vis_buf: [64]u8 = @splat(0);
    var dock_buf: [64]u8 = @splat(0);
    const vis = rt.regQueryString(rt.HKEY_CURRENT_USER, TABTIP_KEY, "TipbandDesiredVisibility", &vis_buf) orelse "0";
    const dock = rt.regQueryString(rt.HKEY_CURRENT_USER, TABTIP_KEY, "EdgeTargetDockedState", &dock_buf) orelse "1";

    rt.print("TabTip Registry Key: HKCU\\");
    rt.println(TABTIP_KEY);
    rt.print("Visibility: ");
    if (std.mem.eql(u8, vis, "1")) {
        rt.println("visible (1)");
    } else {
        rt.println("hidden (0)");
    }
    rt.print("Docked State: ");
    rt.println(dock);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var mode: enum { show, hide, status } = .show;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "/?")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--show") or rt.eqlIgnoreCase(arg, "/show")) {
            mode = .show;
        } else if (rt.eqlIgnoreCase(arg, "--hide") or rt.eqlIgnoreCase(arg, "/hide")) {
            mode = .hide;
        } else if (rt.eqlIgnoreCase(arg, "--status") or rt.eqlIgnoreCase(arg, "/status")) {
            mode = .status;
        }
    }

    switch (mode) {
        .show => {
            const ok1 = rt.regSetString(rt.HKEY_CURRENT_USER, TABTIP_KEY, "TipbandDesiredVisibility", "1");
            const ok2 = rt.regSetString(rt.HKEY_CURRENT_USER, TABTIP_KEY, "EdgeTargetDockedState", "1");
            rt.print("TabTip: Touch Keyboard shown (registry=");
            rt.print(if (ok1 and ok2) "updated" else "unavailable");
            rt.println(")");
            _ = rt.presentGuiWindow("Touch Keyboard", 900, 320);
        },
        .hide => {
            const ok = rt.regSetString(rt.HKEY_CURRENT_USER, TABTIP_KEY, "TipbandDesiredVisibility", "0");
            rt.print("TabTip: Touch Keyboard hidden (registry=");
            rt.print(if (ok) "updated" else "unavailable");
            rt.println(")");
        },
        .status => {
            showStatus();
        },
    }

    rt.ExitProcess(0);
}
