// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch native Windows PE pwrshplugin.dll (PowerShell WSMan Plugin).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const MAX_PLUGINS = 8;
const MAX_SHELLS = 16;
const MAX_COMMANDS = 16;

const PluginContext = struct {
    active: bool = false,
    flags: u32 = 0,
};

const ShellContext = struct {
    active: bool = false,
    plugin: ?*PluginContext = null,
    bytes_sent: usize = 0,
    bytes_recv: usize = 0,
};

const CommandContext = struct {
    active: bool = false,
    shell: ?*ShellContext = null,
    bytes_sent: usize = 0,
    bytes_recv: usize = 0,
};

var g_plugins: [MAX_PLUGINS]PluginContext = @splat(.{});
var g_shells: [MAX_SHELLS]ShellContext = @splat(.{});
var g_commands: [MAX_COMMANDS]CommandContext = @splat(.{});

fn findPlugin(ptr: ?*anyopaque) ?*PluginContext {
    const p = ptr orelse return null;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_plugins[0]);
    const end = base + @sizeOf(@TypeOf(g_plugins));
    if (addr < base or addr >= end or (addr - base) % @sizeOf(PluginContext) != 0) return null;
    const ctx: *PluginContext = @ptrCast(@alignCast(p));
    return if (ctx.active) ctx else null;
}

fn findShell(ptr: ?*anyopaque) ?*ShellContext {
    const p = ptr orelse return null;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_shells[0]);
    const end = base + @sizeOf(@TypeOf(g_shells));
    if (addr < base or addr >= end or (addr - base) % @sizeOf(ShellContext) != 0) return null;
    const ctx: *ShellContext = @ptrCast(@alignCast(p));
    return if (ctx.active) ctx else null;
}

fn findCommand(ptr: ?*anyopaque) ?*CommandContext {
    const p = ptr orelse return null;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_commands[0]);
    const end = base + @sizeOf(@TypeOf(g_commands));
    if (addr < base or addr >= end or (addr - base) % @sizeOf(CommandContext) != 0) return null;
    const ctx: *CommandContext = @ptrCast(@alignCast(p));
    return if (ctx.active) ctx else null;
}

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn WSManPluginStartup(
    flags: u32,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    pluginContext: ?*?*anyopaque,
) callconv(abi.win_cc) u32 {
    const out = pluginContext orelse return abi.ERROR_INVALID_PARAMETER;
    out.* = null;
    for (&g_plugins) |*p| {
        if (!p.active) {
            p.* = .{ .active = true, .flags = flags };
            out.* = p;
            return abi.ERROR_SUCCESS;
        }
    }
    return abi.ERROR_NOT_ENOUGH_MEMORY;
}

pub export fn WSManPluginShutdown(
    pluginContext: ?*anyopaque,
    _: u32,
    _: u32,
) callconv(abi.win_cc) u32 {
    const ctx = findPlugin(pluginContext) orelse return abi.ERROR_INVALID_HANDLE;
    for (&g_shells) |*sh| {
        if (sh.active and sh.plugin == ctx) {
            for (&g_commands) |*cmd| {
                if (cmd.active and cmd.shell == sh) cmd.active = false;
            }
            sh.active = false;
        }
    }
    ctx.active = false;
    return abi.ERROR_SUCCESS;
}

pub export fn WSManPluginShell(
    pluginContext: ?*anyopaque,
    _: ?*anyopaque,
    _: u32,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*anyopaque,
) callconv(abi.win_cc) void {
    const ctx = findPlugin(pluginContext) orelse return;
    for (&g_shells) |*sh| {
        if (!sh.active) {
            sh.* = .{ .active = true, .plugin = ctx };
            return;
        }
    }
}

pub export fn WSManPluginReleaseShellContext(shellContext: ?*anyopaque) callconv(abi.win_cc) void {
    const sh = findShell(shellContext) orelse return;
    for (&g_commands) |*cmd| {
        if (cmd.active and cmd.shell == sh) cmd.active = false;
    }
    sh.active = false;
}

pub export fn WSManPluginCommand(
    _: ?*anyopaque,
    _: u32,
    shellContext: ?*anyopaque,
    _: ?[*:0]const u16,
    _: ?*anyopaque,
) callconv(abi.win_cc) void {
    const sh = findShell(shellContext) orelse return;
    for (&g_commands) |*cmd| {
        if (!cmd.active) {
            cmd.* = .{ .active = true, .shell = sh };
            return;
        }
    }
}

pub export fn WSManPluginReleaseCommandContext(
    shellContext: ?*anyopaque,
    commandContext: ?*anyopaque,
) callconv(abi.win_cc) void {
    _ = shellContext;
    const cmd = findCommand(commandContext) orelse return;
    cmd.active = false;
}

pub export fn WSManPluginSend(
    _: ?*anyopaque,
    _: u32,
    shellContext: ?*anyopaque,
    commandContext: ?*anyopaque,
    _: ?[*:0]const u16,
    _: ?*anyopaque,
) callconv(abi.win_cc) void {
    if (findCommand(commandContext)) |cmd| {
        cmd.bytes_sent += 1;
    } else if (findShell(shellContext)) |sh| {
        sh.bytes_sent += 1;
    }
}

pub export fn WSManPluginReceive(
    _: ?*anyopaque,
    _: u32,
    shellContext: ?*anyopaque,
    commandContext: ?*anyopaque,
    _: ?*anyopaque,
) callconv(abi.win_cc) void {
    if (findCommand(commandContext)) |cmd| {
        cmd.bytes_recv += 1;
    } else if (findShell(shellContext)) |sh| {
        sh.bytes_recv += 1;
    }
}

test "pwrshplugin startup, shell/command tracking, send/receive, and shutdown" {
    var plugin_ctx: ?*anyopaque = null;
    try std.testing.expectEqual(abi.ERROR_SUCCESS, WSManPluginStartup(0, null, null, &plugin_ctx));
    try std.testing.expect(plugin_ctx != null);

    WSManPluginShell(plugin_ctx, null, 0, null, null, null);
    var shell_ptr: ?*ShellContext = null;
    for (&g_shells) |*sh| {
        if (sh.active and @intFromPtr(sh.plugin.?) == @intFromPtr(plugin_ctx.?)) {
            shell_ptr = sh;
            break;
        }
    }
    try std.testing.expect(shell_ptr != null);

    WSManPluginCommand(null, 0, shell_ptr.?, null, null);
    WSManPluginSend(null, 0, shell_ptr.?, null, null, null);
    WSManPluginReceive(null, 0, shell_ptr.?, null, null);
    try std.testing.expectEqual(@as(usize, 1), shell_ptr.?.bytes_sent);
    try std.testing.expectEqual(@as(usize, 1), shell_ptr.?.bytes_recv);

    WSManPluginReleaseShellContext(shell_ptr.?);
    try std.testing.expect(!shell_ptr.?.active);

    try std.testing.expectEqual(abi.ERROR_SUCCESS, WSManPluginShutdown(plugin_ctx, 0, 0));
    try std.testing.expectEqual(abi.ERROR_INVALID_HANDLE, WSManPluginShutdown(plugin_ctx, 0, 0));
}
