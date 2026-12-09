// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka ntdll Unix boundary library (libvodka_ntdll.so) & PE loader/executor CLI.
// Exports vodka_main and vodka_unix_call_dispatcher; natively maps, relocates, resolves IATs,
// and executes Windows PE64 executables directly through Vodka's Zig + inline-asm engine.

const std = @import("std");
pub const pe = @import("pe.zig");
pub const virtual = @import("virtual.zig");
pub const teb = @import("teb.zig");
pub const syscall = @import("syscall.zig");
pub const path_util = @import("path.zig");
pub const rpc_client = @import("rpc_client.zig");
pub const reg_thunks = @import("reg_thunks.zig");
pub const vk_thunks = @import("vk_thunks.zig");
pub const proc_thunks = @import("proc_thunks.zig");
pub const net_input_thunks = @import("net_input_thunks.zig");
pub const desktop_thunks = @import("desktop_thunks.zig");
pub const audio_thunks = @import("audio_thunks.zig");
pub const kernel_rpc_thunks = @import("kernel_rpc_thunks.zig");
pub const dxgi_crt_thunks = @import("dxgi_crt_thunks.zig");
pub const crt_win32_thunks = @import("crt_win32_thunks.zig");
pub const seh = @import("seh.zig");
pub const wow64 = @import("wow64.zig");
pub const os_thunks = @import("os_thunks.zig");
pub const gui_thunks = @import("gui_thunks.zig");
pub const loader = @import("loader.zig");
pub const exec = @import("exec.zig");
pub const game_fixes = @import("game_fixes.zig");
pub const unix_bridge = @import("unix_bridge.zig");
pub const steam_bridge = @import("steam_bridge.zig");

const O_RDONLY: c_int = 0;
const F_OK: c_int = 0;

extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn access(path: [*:0]const u8, mode: c_int) c_int;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn realpath(path: [*:0]const u8, resolved_path: ?[*]u8) ?[*:0]u8;
extern "c" fn free(ptr: ?*anyopaque) void;
extern "c" fn execv(path: [*:0]const u8, argv: [*]const ?[*:0]const u8) c_int;
extern "c" fn _exit(status: c_int) noreturn;

var g_dispatcher: ?syscall.SyscallDispatcher = null;

fn getDispatcher() *syscall.SyscallDispatcher {
    if (g_dispatcher == null) {
        g_dispatcher = syscall.SyscallDispatcher.init(std.heap.c_allocator);
    }
    return &g_dispatcher.?;
}

fn writeFd(fd: c_int, s: []const u8) void {
    _ = write(fd, s.ptr, s.len);
}

fn readFileAlloc(allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);
    const fd = open(path_z.ptr, O_RDONLY);
    if (fd < 0) return error.OpenFailed;
    defer _ = close(fd);

    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);
    var buf: [64 * 1024]u8 = undefined;
    while (true) {
        const n = read(fd, &buf, buf.len);
        if (n < 0) return error.ReadFailed;
        if (n == 0) break;
        try out.appendSlice(allocator, buf[0..@intCast(n)]);
    }
    return try out.toOwnedSlice(allocator);
}

pub export fn vodka_unix_call_dispatcher(id: u32, arg_ptr: ?*anyopaque) callconv(.c) u32 {
    return getDispatcher().dispatch(id, arg_ptr);
}

fn dirnameOf(p: []const u8) ?[]const u8 {
    if (std.mem.lastIndexOfScalar(u8, p, '/')) |idx| {
        return if (idx == 0) "/" else p[0..idx];
    }
    return null;
}

pub fn joinArgsAlloc(allocator: std.mem.Allocator, argv: []const [*:0]const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);
    for (argv, 0..) |a, idx| {
        if (idx > 0) try out.append(allocator, ' ');
        const s = std.mem.span(a);
        const needs_quote = s.len == 0 or std.mem.indexOfAny(u8, s, " \t\"") != null;
        if (!needs_quote) {
            try out.appendSlice(allocator, s);
            continue;
        }
        try out.append(allocator, '"');
        var backslashes: usize = 0;
        for (s) |c| {
            if (c == '\\') {
                backslashes += 1;
            } else if (c == '"') {
                try out.appendNTimes(allocator, '\\', backslashes * 2 + 1);
                try out.append(allocator, '"');
                backslashes = 0;
            } else {
                if (backslashes > 0) {
                    try out.appendNTimes(allocator, '\\', backslashes);
                    backslashes = 0;
                }
                try out.append(allocator, c);
            }
        }
        if (backslashes > 0) {
            try out.appendNTimes(allocator, '\\', backslashes * 2);
        }
        try out.append(allocator, '"');
    }
    return try out.toOwnedSlice(allocator);
}

fn pathExists(allocator: std.mem.Allocator, p: []const u8) bool {
    const z = allocator.dupeSentinel(u8, p, 0) catch return false;
    defer allocator.free(z);
    return access(z.ptr, F_OK) == 0;
}

fn selfBinDirAlloc(allocator: std.mem.Allocator) ?[]u8 {
    var self_buf: [4096]u8 = undefined;
    if (os_thunks.selfExePathZ(&self_buf)) |se| {
        const dir = std.fs.path.dirname(se) orelse ".";
        return allocator.dupe(u8, dir) catch null;
    }
    const p = realpath("/proc/self/exe", null) orelse return null;
    defer free(@ptrCast(p));
    const span = std.mem.span(p);
    const d = dirnameOf(span) orelse return null;
    return allocator.dupe(u8, d) catch null;
}

fn eqlIgnoreCaseAscii(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

fn tryCandidateExe(allocator: std.mem.Allocator, dir: []const u8, name: []const u8) ?[]u8 {
    var lower_buf: [256]u8 = undefined;
    const n = @min(name.len, lower_buf.len);
    for (0..n) |i| lower_buf[i] = std.ascii.toLower(name[i]);
    const lower = lower_buf[0..n];
    const has_exe = std.mem.endsWith(u8, lower, ".exe");

    var tries = [_]?[]u8{
        std.fmt.allocPrint(allocator, "{s}/{s}", .{ dir, name }) catch null,
        std.fmt.allocPrint(allocator, "{s}/{s}", .{ dir, lower }) catch null,
        if (!has_exe) (std.fmt.allocPrint(allocator, "{s}/{s}.exe", .{ dir, lower }) catch null) else null,
    };
    for (tries, 0..) |maybe_cand, idx| {
        const cand = maybe_cand orelse continue;
        if (pathExists(allocator, cand)) {
            for (tries, 0..) |other_opt, j| {
                if (j != idx) {
                    if (other_opt) |o| allocator.free(o);
                }
            }
            return cand;
        }
        allocator.free(cand);
        tries[idx] = null;
    }
    return null;
}

/// Resolve Windows drive paths (`C:\windows\system32\steam.exe`), `Z:\...`, or bare
/// executable names (`cmd`, `hostname.exe`) to a host POSIX file path.
fn resolveWindowsExePath(allocator: std.mem.Allocator, raw_arg: []const u8) ![]u8 {
    if (pathExists(allocator, raw_arg)) return try allocator.dupe(u8, raw_arg);

    // Normalize backslashes to forward slashes
    const norm = try allocator.dupe(u8, raw_arg);
    defer allocator.free(norm);
    for (norm) |*c| {
        if (c.* == '\\') c.* = '/';
    }

    // Drive-letter path: Z:/... -> /..., C:/... -> $VODKAPREFIX/drive_c/...
    if (norm.len >= 3 and std.ascii.isAlphabetic(norm[0]) and norm[1] == ':' and norm[2] == '/') {
        const drive = std.ascii.toLower(norm[0]);
        const rest = norm[3..];
        if (drive == 'z') {
            const host_p = try std.fmt.allocPrint(allocator, "/{s}", .{rest});
            if (pathExists(allocator, host_p)) return host_p;
            allocator.free(host_p);
        }
        const pfx = path_util.getPrefixDir();
        if (pfx.len > 0) {
            const drive_dir: []const u8 = if (drive == 'c') "drive_c" else "dosdevices";
            const p1 = if (drive == 'c')
                try std.fmt.allocPrint(allocator, "{s}/{s}/{s}", .{ pfx, drive_dir, rest })
            else
                try std.fmt.allocPrint(allocator, "{s}/{s}/{c}:/{s}", .{ pfx, drive_dir, drive, rest });
            if (pathExists(allocator, p1)) return p1;
            allocator.free(p1);

            // Lowercase relative fallback for case-sensitive Linux filesystems
            const lower_rest = try allocator.dupe(u8, rest);
            defer allocator.free(lower_rest);
            for (lower_rest) |*c| c.* = std.ascii.toLower(c.*);
            if (drive == 'c') {
                const p2 = try std.fmt.allocPrint(allocator, "{s}/drive_c/{s}", .{ pfx, lower_rest });
                if (pathExists(allocator, p2)) return p2;
                allocator.free(p2);
            }
        }
        // Fallback: look up basename in runtime system32 / x86_64-windows directories
        const base = if (std.mem.lastIndexOfScalar(u8, rest, '/')) |idx| rest[idx + 1 ..] else rest;
        if (base.len > 0) {
            return resolveBareExeName(allocator, base) orelse error.FileNotFound;
        }
    }

    return resolveBareExeName(allocator, norm) orelse error.FileNotFound;
}

fn resolveBareExeName(allocator: std.mem.Allocator, name: []const u8) ?[]u8 {
    if (getenv("VODKAPREFIX")) |pfx_c| {
        const sys32 = std.fmt.allocPrint(allocator, "{s}/drive_c/windows/system32", .{std.mem.span(pfx_c)}) catch null;
        if (sys32) |d| {
            defer allocator.free(d);
            if (tryCandidateExe(allocator, d, name)) |p| return p;
        }
    }
    if (getenv("VODKADLLPATH")) |env_c| {
        var it = std.mem.tokenizeScalar(u8, std.mem.span(env_c), ':');
        while (it.next()) |dir| {
            const sub = std.fmt.allocPrint(allocator, "{s}/x86_64-windows", .{dir}) catch null;
            if (sub) |sd| {
                defer allocator.free(sd);
                if (tryCandidateExe(allocator, sd, name)) |p| return p;
            }
            if (tryCandidateExe(allocator, dir, name)) |p| return p;
        }
    }
    if (selfBinDirAlloc(allocator)) |bd| {
        defer allocator.free(bd);
        const rels = [_][]const u8{
            "../lib/vodka/x86_64-windows",
            "../x86_64-windows",
        };
        for (rels) |rel| {
            const d = std.fmt.allocPrint(allocator, "{s}/{s}", .{ bd, rel }) catch continue;
            defer allocator.free(d);
            if (tryCandidateExe(allocator, d, name)) |p| return p;
        }
    }
    if (tryCandidateExe(allocator, "zig-out/lib/vodka/x86_64-windows", name)) |p| return p;
    return null;
}

fn maybeExecVodkaTool(allocator: std.mem.Allocator, argc: c_int, argv: [*]const [*:0]const u8) void {
    const arg1 = std.mem.span(argv[1]);
    const tool_name: []const u8 = if (eqlIgnoreCaseAscii(arg1, "vodkaboot") or
        eqlIgnoreCaseAscii(arg1, "vodkaboot.exe") or
        eqlIgnoreCaseAscii(arg1, "vodka-boot") or
        eqlIgnoreCaseAscii(arg1, "c:\\windows\\system32\\vodkaboot.exe"))
        "vodkaboot"
    else if (eqlIgnoreCaseAscii(arg1, "vodkapath") or
        eqlIgnoreCaseAscii(arg1, "vodkapath.exe") or
        eqlIgnoreCaseAscii(arg1, "vodka-path") or
        eqlIgnoreCaseAscii(arg1, "c:\\windows\\system32\\vodkapath.exe") or
        eqlIgnoreCaseAscii(arg1, "winepath") or
        eqlIgnoreCaseAscii(arg1, "winepath.exe") or
        eqlIgnoreCaseAscii(arg1, "c:\\windows\\system32\\winepath.exe"))
        "vodkapath"
    else
        return;

    var tool_path: ?[]u8 = null;
    if (selfBinDirAlloc(allocator)) |bd| {
        defer allocator.free(bd);
        var cands = [_]?[]u8{
            std.fmt.allocPrint(allocator, "{s}/{s}", .{ bd, tool_name }) catch null,
            std.fmt.allocPrint(allocator, "{s}/../../bin/{s}", .{ bd, tool_name }) catch null,
        };
        for (cands, 0..) |maybe_c, idx| {
            const c = maybe_c orelse continue;
            if (pathExists(allocator, c)) {
                tool_path = c;
                cands[idx] = null;
                break;
            }
        }
        for (cands) |rem| {
            if (rem) |r| allocator.free(r);
        }
    }
    const dev_cand = std.fmt.allocPrint(allocator, "zig-out/bin/{s}", .{tool_name}) catch null;
    defer if (dev_cand) |dc| allocator.free(dc);
    if (tool_path == null and dev_cand != null and pathExists(allocator, dev_cand.?)) {
        tool_path = allocator.dupe(u8, dev_cand.?) catch null;
    }

    if (tool_path) |tp| {
        const tp_z = allocator.dupeSentinel(u8, tp, 0) catch return;
        const n_args: usize = @intCast(argc);
        var exec_argv = allocator.alloc(?[*:0]const u8, n_args + 1) catch return;
        exec_argv[0] = tp_z.ptr;
        var out_idx: usize = 1;
        var i: usize = 2;
        while (i < n_args) : (i += 1) {
            exec_argv[out_idx] = argv[i];
            out_idx += 1;
        }
        exec_argv[out_idx] = null;
        _ = execv(tp_z.ptr, exec_argv.ptr);
    }
}

pub export fn vodka_main(argc: c_int, argv: [*]const [*:0]const u8) callconv(.c) void {
    const allocator = std.heap.c_allocator;
    if (argc < 2) {
        writeFd(2, "Usage: vodka <program.exe|--version>\n");
        _exit(1);
    }
    const arg1 = std.mem.span(argv[1]);
    if (std.mem.eql(u8, arg1, "--version")) {
        writeFd(1, "vodka-0.1\n");
        _exit(0);
    }

    maybeExecVodkaTool(allocator, argc, argv);

    const arg_slice = argv[1..@intCast(argc)];
    crt_win32_thunks.setProcessArgv(arg_slice);
    if (joinArgsAlloc(allocator, arg_slice)) |cmdline| {
        defer allocator.free(cmdline);
        os_thunks.setProcessCommandLine(cmdline);
    } else |_| {}

    const resolved = resolveWindowsExePath(allocator, arg1) catch {
        writeFd(2, "vodka-ntdll: failed to resolve executable: ");
        writeFd(2, arg1);
        writeFd(2, "\n");
        _exit(1);
    };
    defer allocator.free(resolved);
    crt_win32_thunks.setModuleFileName(resolved);
    game_fixes.setActiveExecutable(resolved);

    const raw = readFileAlloc(allocator, resolved) catch {
        writeFd(2, "vodka-ntdll: failed to open executable\n");
        _exit(1);
    };
    defer allocator.free(raw);

    const rc = exec.executePe64Image(allocator, raw, dirnameOf(resolved)) catch |err| {
        const msg = std.fmt.allocPrint(allocator, "vodka-ntdll: PE64 execution failed ({s})\n", .{@errorName(err)}) catch "vodka-ntdll: execution failed\n";
        writeFd(2, msg);
        os_thunks.runExitCleanup();
        _exit(1);
    };
    os_thunks.runExitCleanup();
    _exit(@intCast(rc & 0xff));
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const args = init.minimal.args.vector;
    if (args.len < 2) {
        writeFd(2, "Usage: vodka-pe [--run] <windows.exe|dll> [export_name]\n");
        return 1;
    }

    const first = std.mem.span(args[1]);
    if (std.mem.eql(u8, first, "--run")) {
        if (args.len < 3) return 1;
        const exe_path = std.mem.span(args[2]);
        crt_win32_thunks.setModuleFileName(exe_path);
        game_fixes.setActiveExecutable(exe_path);
        if (joinArgsAlloc(allocator, args[2..])) |cmdline| {
            defer allocator.free(cmdline);
            os_thunks.setProcessCommandLine(cmdline);
        } else |_| {}
        const raw = readFileAlloc(allocator, exe_path) catch {
            writeFd(2, "vodka-pe: failed to read PE file\n");
            return 1;
        };
        defer allocator.free(raw);
        const rc = exec.executePe64Image(allocator, raw, dirnameOf(exe_path)) catch |err| {
            const msg = try std.fmt.allocPrint(allocator, "vodka-pe: exec error ({s})\n", .{@errorName(err)});
            defer allocator.free(msg);
            writeFd(2, msg);
            os_thunks.runExitCleanup();
            _exit(1);
        };
        os_thunks.runExitCleanup();
        _exit(@intCast(rc & 0xff));
    }

    const path = first;
    const raw = readFileAlloc(allocator, path) catch {
        writeFd(2, "vodka-pe: failed to read input file\n");
        return 1;
    };
    defer allocator.free(raw);

    const info = pe.parsePeHeaders(raw) catch |err| {
        const msg = try std.fmt.allocPrint(allocator, "vodka-pe: invalid PE image ({s})\n", .{@errorName(err)});
        defer allocator.free(msg);
        writeFd(2, msg);
        return 1;
    };

    const arch_str = switch (info.machine) {
        pe.MACHINE_AMD64 => "x86_64",
        pe.MACHINE_I386 => "i386",
        pe.MACHINE_ARM64 => "aarch64",
        else => "unknown",
    };

    const summary = try std.fmt.allocPrint(
        allocator,
        "vodka-pe: {s} PE{d} ({s}) base=0x{x} entry=0x{x} image_size=0x{x} sections={d}\n",
        .{
            path,
            @as(u8, if (info.is_64bit) 64 else 32),
            arch_str,
            info.image_base,
            info.entry_rva,
            info.size_of_image,
            info.section_count,
        },
    );
    defer allocator.free(summary);
    writeFd(1, summary);

    if (args.len >= 3) {
        const sym = std.mem.span(args[2]);
        const mapped = try pe.mapIntoBuffer(allocator, raw, &info);
        defer allocator.free(mapped);
        if (try pe.findExportRva(mapped, &info, sym)) |rva| {
            const line = try std.fmt.allocPrint(allocator, "vodka-pe: export '{s}' -> RVA 0x{x}\n", .{ sym, rva });
            defer allocator.free(line);
            writeFd(1, line);
        } else {
            const line = try std.fmt.allocPrint(allocator, "vodka-pe: export '{s}' not found\n", .{sym});
            defer allocator.free(line);
            writeFd(2, line);
            return 1;
        }
    }
    return 0;
}

test "import all vodka-ntdll subsystem unit tests" {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(pe);
    std.testing.refAllDecls(virtual);
    std.testing.refAllDecls(teb);
    std.testing.refAllDecls(syscall);
    std.testing.refAllDecls(path_util);
    std.testing.refAllDecls(os_thunks);
    std.testing.refAllDecls(gui_thunks);
    std.testing.refAllDecls(kernel_rpc_thunks);
    std.testing.refAllDecls(dxgi_crt_thunks);
    std.testing.refAllDecls(crt_win32_thunks);
    std.testing.refAllDecls(seh);
    std.testing.refAllDecls(loader);
    std.testing.refAllDecls(exec);
    std.testing.refAllDecls(game_fixes);
    std.testing.refAllDecls(@import("dll_domain.zig"));
    std.testing.refAllDecls(@import("dll_dispatch.zig"));
    std.testing.refAllDecls(@import("user32/lifecycle.zig"));
    std.testing.refAllDecls(@import("user32/cursor.zig"));
    std.testing.refAllDecls(@import("host/window_icon.zig"));
    std.testing.refAllDecls(@import("contracts_test.zig"));
}
