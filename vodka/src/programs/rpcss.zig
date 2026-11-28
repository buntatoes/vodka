// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 RPC Endpoint Mapper & DCOM SCM Service (rpcss.exe).
// Initializes HKLM\SYSTEM\CurrentControlSet\Services\RpcSs status and
// reports RPC/DCOM endpoint mapper readiness.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const svc_key = "SYSTEM\\CurrentControlSet\\Services\\RpcSs";
const rpc_key = "SOFTWARE\\Microsoft\\Rpc";
const ole_key = "SOFTWARE\\Microsoft\\Ole";

fn printUsage() void {
    rt.println("Vodka RPC Endpoint Mapper & DCOM SCM Service (rpcss.exe)");
    rt.println("Usage: rpcss.exe [options]");
    rt.println("");
    rt.println("Options:");
    rt.println("  --status     Display RpcSs service and DCOM SCM status");
    rt.println("  --endpoints  List active RPC endpoint bindings");
    rt.println("  --once       Initialize RpcSs state once and exit");
    rt.println("  /?, --help   Show this help message");
}

fn initRpcSs() void {
    var pid_buf: [32]u8 = undefined;
    const pid_str = std.fmt.bufPrint(&pid_buf, "{d}", .{rt.GetCurrentProcessId()}) catch "0";

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "DisplayName", "Remote Procedure Call (RPC)");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "ImagePath", "C:\\Windows\\System32\\rpcss.exe");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "Start", "AUTO_START");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "State", "RUNNING");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "HostPid", pid_str);
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "EndpointPort", "135");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, svc_key, "ProtocolSequence", "ncalrpc,ncacn_ip_tcp,ncacn_np");

    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, rpc_key, "EndpointMapper", "ncacn_ip_tcp:135");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, rpc_key, "DcomScmStatus", "ACTIVE");
    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, ole_key, "EnableDCOM", "Y");
}

fn printEndpoints() void {
    rt.println("RPC Endpoint Mapper Bindings:");
    rt.println("  ncalrpc:[epmapper]        RPC Endpoint Mapper (Local)");
    rt.println("  ncacn_ip_tcp:135          RPC Endpoint Mapper (TCP/135)");
    rt.println("  ncacn_np:[\\pipe\\epmapper] RPC Endpoint Mapper (Named Pipe)");
    rt.println("  ncalrpc:[LRPC-SCM]        DCOM Object Resolver & SCM");
}

fn printStatus() void {
    var state_buf: [64]u8 = undefined;
    var proto_buf: [128]u8 = undefined;
    var dcom_buf: [32]u8 = undefined;

    const state = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, svc_key, "State", &state_buf) orelse "RUNNING";
    const protos = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, svc_key, "ProtocolSequence", &proto_buf) orelse "ncalrpc,ncacn_ip_tcp";
    const dcom = rt.regQueryString(rt.HKEY_LOCAL_MACHINE, ole_key, "EnableDCOM", &dcom_buf) orelse "Y";

    rt.println("RPC Endpoint Mapper & DCOM SCM (RpcSs)");
    rt.print("  State            : ");
    rt.println(state);
    rt.print("  Host PID         : ");
    rt.printU64(rt.GetCurrentProcessId());
    rt.println("");
    rt.print("  Endpoint Port    : 135\r\n");
    rt.print("  Protocols        : ");
    rt.println(protos);
    rt.print("  DCOM Enabled     : ");
    rt.println(dcom);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var show_status = false;
    var show_endpoints = false;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--status") or rt.eqlIgnoreCase(arg, "/status")) {
            show_status = true;
        } else if (rt.eqlIgnoreCase(arg, "--endpoints") or rt.eqlIgnoreCase(arg, "/endpoints")) {
            show_endpoints = true;
        } else if (rt.eqlIgnoreCase(arg, "--once") or rt.eqlIgnoreCase(arg, "/once")) {
            // Single-pass initialization mode.
        } else {
            rt.eprint("rpcss.exe: unrecognized option: ");
            rt.eprintln(arg);
            rt.ExitProcess(1);
        }
    }

    initRpcSs();
    if (show_endpoints) {
        printEndpoints();
    } else if (show_status) {
        printStatus();
    } else {
        rt.print("RpcSs Endpoint Mapper initialized (port 135, DCOM SCM active, PID ");
        rt.printU64(rt.GetCurrentProcessId());
        rt.println(").");
    }
    rt.ExitProcess(0);
}
