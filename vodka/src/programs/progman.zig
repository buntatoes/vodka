// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 progman.exe
// Program Manager Shell supporting --list (Accessories, System Tools,
// Administration program groups), --group, --run, and GUI window presentation.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const ProgramItem = struct {
    title: []const u8,
    exe: []const u8,
    desc: []const u8,
};

const ProgramGroup = struct {
    name: []const u8,
    items: []const ProgramItem,
};

const accessories_items = [_]ProgramItem{
    .{ .title = "Notepad", .exe = "notepad.exe", .desc = "Plain text editor" },
    .{ .title = "WordPad", .exe = "wordpad.exe", .desc = "Rich Text Format (RTF) and document viewer" },
    .{ .title = "Write", .exe = "write.exe", .desc = "Classic Windows Write document launcher" },
    .{ .title = "Clock", .exe = "clock.exe", .desc = "System clock utility" },
    .{ .title = "File Explorer", .exe = "explorer.exe", .desc = "File manager and virtual desktop shell" },
};

const system_tools_items = [_]ProgramItem{
    .{ .title = "Task Manager", .exe = "taskmgr.exe", .desc = "Process and system performance summary" },
    .{ .title = "Registry Editor", .exe = "regedit.exe", .desc = "Windows registry import, export, and editor" },
    .{ .title = "Control Panel", .exe = "control.exe", .desc = "System configuration applet launcher" },
    .{ .title = "Command Prompt", .exe = "cmd.exe", .desc = "Interactive Windows command interpreter" },
};

const administration_items = [_]ProgramItem{
    .{ .title = "OLE/COM Object Viewer", .exe = "oleview.exe", .desc = "TypeLib binary inspector and COM interface viewer" },
    .{ .title = "HTML Help", .exe = "hh.exe", .desc = "Compiled HTML Help (.chm) viewer" },
    .{ .title = "Windows Help", .exe = "winhlp32.exe", .desc = "32-bit Windows Help (.hlp) viewer" },
    .{ .title = "DirectX Diagnostic Tool", .exe = "dxdiag.exe", .desc = "Graphics and system diagnostic reporter" },
};

const program_groups = [_]ProgramGroup{
    .{ .name = "Accessories", .items = &accessories_items },
    .{ .name = "System Tools", .items = &system_tools_items },
    .{ .name = "Administration", .items = &administration_items },
};

fn printUsage() void {
    rt.println("Vodka Program Manager");
    rt.println("Usage: progman.exe [--list] [--group <name>] [--run <exe>]");
}

fn listGroups(filter_opt: ?[]const u8) bool {
    var matched: usize = 0;
    rt.println("Vodka Program Manager Groups:");
    rt.println("========================================================================");
    for (program_groups) |grp| {
        if (filter_opt) |flt| {
            if (!rt.eqlIgnoreCase(grp.name, flt)) continue;
        }
        matched += 1;
        rt.print("[");
        rt.print(grp.name);
        rt.println("]");
        for (grp.items) |item| {
            var line_buf: [160]u8 = undefined;
            const line = std.fmt.bufPrint(&line_buf, "  {s:<24} {s:<15} {s}", .{
                item.title,
                item.exe,
                item.desc,
            }) catch item.title;
            rt.println(line);
        }
        rt.println("");
    }
    if (filter_opt != null and matched == 0) {
        rt.eprint("progman: unknown program group: ");
        rt.eprintln(filter_opt.?);
        return false;
    }
    return true;
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();

    var list_only = false;
    var group_filter: ?[]const u8 = null;
    var run_target: ?[]const u8 = null;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "-h")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--list") or rt.eqlIgnoreCase(arg, "/list") or rt.eqlIgnoreCase(arg, "-l")) {
            list_only = true;
        } else if (rt.eqlIgnoreCase(arg, "--group") or rt.eqlIgnoreCase(arg, "-g")) {
            group_filter = it.next();
            list_only = true;
        } else if (rt.eqlIgnoreCase(arg, "--run") or rt.eqlIgnoreCase(arg, "-r")) {
            run_target = it.next();
        }
    }

    if (run_target) |exe| {
        const rc = rt.runChildProcess(exe);
        rt.ExitProcess(rc);
    }

    if (!listGroups(group_filter)) {
        rt.ExitProcess(1);
    }

    if (!list_only) {
        _ = rt.presentGuiWindow("Program Manager", 760, 520);
    }
    rt.ExitProcess(0);
}
