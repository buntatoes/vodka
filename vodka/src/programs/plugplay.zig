// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 Plug and Play Device Manager Service (plugplay.exe).
// Initializes HKLM\SYSTEM\CurrentControlSet\Services\PlugPlay and populates/enumerates
// virtual PCI, Display, Audio, and HID PnP device nodes.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const svc_key = "SYSTEM\\CurrentControlSet\\Services\\PlugPlay";

const PnpNode = struct {
    bus: []const u8,
    instance_id: []const u8,
    class_name: []const u8,
    desc: []const u8,
    mfg: []const u8,
    hw_id: []const u8,
};

const pnp_nodes = [_]PnpNode{
    .{
        .bus = "PCI",
        .instance_id = "PCI\\VEN_1AF4&DEV_1000\\0000",
        .class_name = "System",
        .desc = "Vodka Virtual PCI Host Bridge",
        .mfg = "Vodka Virtual Hardware",
        .hw_id = "PCI\\VEN_1AF4&DEV_1000&REV_01",
    },
    .{
        .bus = "DISPLAY",
        .instance_id = "PCI\\VEN_1AF4&DEV_1050\\0001",
        .class_name = "Display",
        .desc = "Vodka Vulkan/DXGI Virtual Display Adapter",
        .mfg = "Vodka Graphics",
        .hw_id = "PCI\\VEN_1AF4&DEV_1050&CC_0300",
    },
    .{
        .bus = "HDAUDIO",
        .instance_id = "HDAUDIO\\FUNC_01&VEN_1AF4&DEV_0010\\0001",
        .class_name = "MEDIA",
        .desc = "Vodka High Definition Audio Endpoint",
        .mfg = "Vodka Audio",
        .hw_id = "HDAUDIO\\FUNC_01&VEN_1AF4&DEV_0010",
    },
    .{
        .bus = "HID",
        .instance_id = "HID\\VID_1AF4&PID_0001\\0001",
        .class_name = "Keyboard",
        .desc = "Vodka HID Virtual Keyboard",
        .mfg = "Vodka Input",
        .hw_id = "HID\\VID_1AF4&PID_0001",
    },
    .{
        .bus = "HID",
        .instance_id = "HID\\VID_1AF4&PID_0002\\0001",
        .class_name = "Mouse",
        .desc = "Vodka HID Virtual Pointer",
        .mfg = "Vodka Input",
        .hw_id = "HID\\VID_1AF4&PID_0002",
    },
    .{
        .bus = "HID",
        .instance_id = "HID\\VID_1AF4&PID_0003\\0001",
        .class_name = "HIDClass",
        .desc = "Vodka XInput/HID Game Controller",
        .mfg = "Vodka Input",
        .hw_id = "HID\\VID_1AF4&PID_0003",
    },
};

fn printUsage() void {
    rt.println("Vodka Plug and Play Service (plugplay.exe)");
    rt.println("Usage: plugplay.exe [options]");
    rt.println("");
    rt.println("Options:");
    rt.println("  --status    Display Plug and Play service status");
    rt.println("  --enum      Enumerate virtual PCI/Display/Audio/HID PnP device nodes");
    rt.println("  --once      Initialize PnP device tree once and exit");
    rt.println("  /?, --help  Show this help message");
}

fn initPlugPlay() void {
    var pid_buf: [32]u8 = undefined;
    const pid_str = std.fmt.bufPrint(&pid_buf, "{d}", .{rt.GetCurrentProcessId()}) catch "0";
    var cnt_buf: [32]u8 = undefined;
    const cnt_str = std.fmt.bufPrint(&cnt_buf, "{d}", .{pnp_nodes.len}) catch "0";

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "DisplayName", "Plug and Play");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "ImagePath", "C:\\Windows\\System32\\plugplay.exe");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "Start", "AUTO_START");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "State", "RUNNING");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "HostPid", pid_str);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "ActiveNodes", cnt_str);

    for (pnp_nodes) |node| {
        var key_buf: [320]u8 = undefined;
        const enum_key = std.fmt.bufPrint(&key_buf, "SYSTEM\\CurrentControlSet\\Enum\\{s}", .{node.instance_id}) catch continue;
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, enum_key, "DeviceDesc", node.desc);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, enum_key, "Class", node.class_name);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, enum_key, "Mfg", node.mfg);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, enum_key, "HardwareID", node.hw_id);
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, enum_key, "Status", "Started");
    }
}

fn enumDevices() void {
    rt.println("Plug and Play Device Tree (Virtual Hardware Bus):");
    for (pnp_nodes) |node| {
        rt.print("  [");
        rt.print(node.bus);
        rt.print("] ");
        rt.println(node.desc);
        rt.print("      Instance : ");
        rt.println(node.instance_id);
        rt.print("      Class    : ");
        rt.print(node.class_name);
        rt.print("  |  HWID: ");
        rt.print(node.hw_id);
        rt.println("  |  Status: Started");
    }
    rt.print("\r\nTotal PnP device nodes: ");
    rt.printU64(pnp_nodes.len);
    rt.println("");
}

fn showStatus() void {
    var st_buf: [64]u8 = undefined;
    const state = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, svc_key, "State", &st_buf) orelse "RUNNING";
    rt.println("Plug and Play Manager (plugplay.exe)");
    rt.print("  State        : ");
    rt.println(state);
    rt.print("  Host PID     : ");
    rt.printU64(rt.GetCurrentProcessId());
    rt.println("");
    rt.print("  Buses        : PCI, DISPLAY, HDAUDIO, HID\r\n");
    rt.print("  Device Nodes : ");
    rt.printU64(pnp_nodes.len);
    rt.println(" started");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var mode_status = false;
    var mode_enum = false;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--status") or rt.eqlIgnoreCase(arg, "/status")) {
            mode_status = true;
        } else if (rt.eqlIgnoreCase(arg, "--enum") or rt.eqlIgnoreCase(arg, "/enum")) {
            mode_enum = true;
        } else if (rt.eqlIgnoreCase(arg, "--once") or rt.eqlIgnoreCase(arg, "/once")) {
            // Single-pass initialization mode.
        } else {
            rt.eprint("plugplay.exe: unrecognized option: ");
            rt.eprintln(arg);
            rt.ExitProcess(1);
        }
    }

    initPlugPlay();
    if (mode_enum) {
        enumDevices();
    } else if (mode_status) {
        showStatus();
    } else {
        rt.print("Plug and Play Manager initialized (");
        rt.printU64(pnp_nodes.len);
        rt.print(" device nodes active, PID ");
        rt.printU64(rt.GetCurrentProcessId());
        rt.println(").");
    }
    rt.ExitProcess(0);
}
