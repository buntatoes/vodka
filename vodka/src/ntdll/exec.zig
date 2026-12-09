// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Unified PE64 execution engine: delegates recursive DLL loading, IAT resolution,
// DllMain invocation, TEB64/GS setup, and entry point execution to ModuleLoader.

const std = @import("std");
const builtin = @import("builtin");
const teb = @import("teb.zig");
const loader = @import("loader.zig");
const gui_thunks = @import("gui_thunks.zig");
const os_thunks = @import("os_thunks.zig");
const crt_win32_thunks = @import("crt_win32_thunks.zig");
const cpu_topology = @import("cpu_topology.zig");
const seh = @import("seh.zig");
const pe = @import("pe.zig");
const wow64 = @import("wow64.zig");
const kuser_shared_data = @import("kuser_shared_data.zig");

extern "c" fn realpath(path: [*:0]const u8, resolved_path: ?[*]u8) ?[*:0]u8;
extern "c" fn free(ptr: ?*anyopaque) void;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn getpid() c_int;
extern var environ: [*:null]?[*:0]u8;

fn buildUtf16EnvBlockAlloc(allocator: std.mem.Allocator) ![]u16 {
    var out: std.ArrayList(u16) = .empty;
    errdefer out.deinit(allocator);
    var idx: usize = 0;
    while (environ[idx]) |entry_z| : (idx += 1) {
        const s = std.mem.span(entry_z);
        for (s) |ch| try out.append(allocator, ch);
        try out.append(allocator, 0);
    }
    if (out.items.len == 0) try out.append(allocator, 0);
    try out.append(allocator, 0);
    return try out.toOwnedSlice(allocator);
}

fn utf16SpanLen(ptr: [*:0]const u16) usize {
    var n: usize = 0;
    while (ptr[n] != 0) : (n += 1) {}
    return n;
}

fn selfExeDirAlloc(allocator: std.mem.Allocator) ?[]u8 {
    var self_buf: [4096]u8 = undefined;
    if (os_thunks.selfExePathZ(&self_buf)) |p| {
        return allocator.dupe(u8, p) catch null;
    }
    if (builtin.os.tag != .linux) return null;
    const p = realpath("/proc/self/exe", null) orelse return null;
    defer free(@ptrCast(p));
    const span = std.mem.span(p);
    const idx = std.mem.lastIndexOfScalar(u8, span, '/') orelse return null;
    const dir = if (idx == 0) "/" else span[0..idx];
    return allocator.dupe(u8, dir) catch null;
}

/// Map, recursively load PE64 (or PE32 via native WoW64 CS=0x23) dependencies, bind IATs,
/// install TEB/PEB/SEH, and execute natively.
pub fn executePe64Image(allocator: std.mem.Allocator, raw: []const u8, exe_dir: ?[]const u8) !u32 {
    if (builtin.cpu.arch != .x86_64) return error.UnsupportedArchitecture;

    // Auto-dispatch 32-bit x86 (i386) PE32 binaries to Vodka's native hardware WoW64 engine!
    if (pe.parsePeHeaders(raw)) |hdr_info| {
        if (!hdr_info.is_64bit and hdr_info.machine == pe.MACHINE_I386) {
            return try wow64.executePe32Image(allocator, raw);
        }
    } else |_| {}

    loader.registerGuiResolver(gui_thunks.resolveGuiThunk);

    var mod_loader = loader.ModuleLoader.init(allocator);
    // Only tear down mapped PE modules on startup error; on normal entry return,
    // detached Win32 background threads may still be executing until _exit().
    errdefer mod_loader.deinit();
    mod_loader.activate();

    if (exe_dir) |d| try mod_loader.addSearchDir(d);
    {
        const pfx = @import("path.zig").getPrefixDir();
        if (pfx.len > 0) {
            const sys32 = try std.fmt.allocPrint(allocator, "{s}/drive_c/windows/system32", .{pfx});
            defer allocator.free(sys32);
            try mod_loader.addSearchDir(sys32);
        }
    }
    if (selfExeDirAlloc(allocator)) |self_dir| {
        defer allocator.free(self_dir);
        const rels = [_][]const u8{
            "../lib/vodka/x86_64-windows",
            "../x86_64-windows",
            "../../lib/vodka/x86_64-windows",
        };
        for (rels) |rel| {
            const cand = try std.fmt.allocPrint(allocator, "{s}/{s}", .{ self_dir, rel });
            defer allocator.free(cand);
            try mod_loader.addSearchDir(cand);
        }
    }
    try mod_loader.addSearchDir("zig-out/lib/vodka/x86_64-windows");
    try mod_loader.addSearchDir("../x86_64-windows");

    // Pre-initialize full PEB64 + RTL_USER_PROCESS_PARAMETERS + PEB_LDR_DATA + TEB64 + GS base before DllMain runs.
    const env_w = try buildUtf16EnvBlockAlloc(allocator);
    defer allocator.free(env_w);

    const cmd_w = os_thunks.thunkGetCommandLineW();
    const cmd_chars = utf16SpanLen(cmd_w);
    const img_w = crt_win32_thunks.getModuleFileNameWPtr();
    const img_chars = utf16SpanLen(img_w);
    var cwd_w = [_:0]u16{ 'C', ':', '\\', 'w', 'i', 'n', 'd', 'o', 'w', 's', '\\', 's', 'y', 's', 't', 'e', 'm', '3', '2', '\\' };

    var ldr_data = teb.PebLdrData64{};
    ldr_data.in_load_order_module_list = .{
        .flink = @intFromPtr(&ldr_data.in_load_order_module_list),
        .blink = @intFromPtr(&ldr_data.in_load_order_module_list),
    };
    ldr_data.in_memory_order_module_list = .{
        .flink = @intFromPtr(&ldr_data.in_memory_order_module_list),
        .blink = @intFromPtr(&ldr_data.in_memory_order_module_list),
    };
    ldr_data.in_initialization_order_module_list = .{
        .flink = @intFromPtr(&ldr_data.in_initialization_order_module_list),
        .blink = @intFromPtr(&ldr_data.in_initialization_order_module_list),
    };

    var proc_params = teb.RtlUserProcessParameters64{
        .standard_input = 0x100,
        .standard_output = 0x101,
        .standard_error = 0x102,
        .current_directory_path = .{
            .length = @intCast(cwd_w.len * 2),
            .maximum_length = @intCast((cwd_w.len + 1) * 2),
            .buffer = @intFromPtr(&cwd_w),
        },
        .image_path_name = .{
            .length = @intCast(img_chars * 2),
            .maximum_length = @intCast((img_chars + 1) * 2),
            .buffer = @intFromPtr(img_w),
        },
        .command_line = .{
            .length = @intCast(cmd_chars * 2),
            .maximum_length = @intCast((cmd_chars + 1) * 2),
            .buffer = @intFromPtr(cmd_w),
        },
        .environment = @intFromPtr(env_w.ptr),
        .environment_size = env_w.len * @sizeOf(u16),
    };

    const host_topo = cpu_topology.getHostTopology();
    const host_ncpu: u32 = if (host_topo.logical_count > 0) host_topo.logical_count else 4;
    _ = kuser_shared_data.ensureMapped(host_ncpu);
    var fast_peb_lock = teb.RtlCriticalSection64{};
    var peb_inst = teb.Peb64{
        .ldr = @intFromPtr(&ldr_data),
        .process_parameters = @intFromPtr(&proc_params),
        .process_heap = teb.defaultProcessHeapHandle(),
        .fast_peb_lock = @intFromPtr(&fast_peb_lock),
        .number_of_processors = host_ncpu,
        .number_of_heaps = 1,
        .maximum_number_of_heaps = 16,
        .process_heaps = teb.defaultProcessHeapsPtr(),
    };
    crt_win32_thunks.setCurrentPeb(@intFromPtr(&peb_inst));
    crt_win32_thunks.setImageBaseLookup(loader.ModuleLoader.findLoadedImageBase);
    os_thunks.setThreadInheritPebTls(@intFromPtr(&peb_inst), mod_loader.tlsArrayPtr());
    os_thunks.setThreadTlsAllocator(loader.ModuleLoader.allocPerThreadTlsArray);
    os_thunks.setThreadLifecycleCallbacks(loader.ModuleLoader.notifyThreadAttach, loader.ModuleLoader.notifyThreadDetach);
    seh.installSignalHandlers();

    var stack_anchor: usize = 0;
    const sp_approx = @intFromPtr(&stack_anchor);
    const stack_top = (sp_approx + 0xFFF) & ~@as(usize, 0xFFF);
    const main_tid = os_thunks.allocThreadId();
    os_thunks.setCurrentThreadId(main_tid);
    os_thunks.setMainThreadStackTop(stack_top);
    var teb_inst = teb.Teb64{
        .tib = .{
            .stack_base = stack_top,
            .stack_limit = if (stack_top > 0x100000) stack_top - 0x100000 else 0x1000,
        },
        .client_id = .{
            .unique_process = @intCast(@max(getpid(), 1)),
            .unique_thread = main_tid,
        },
        .thread_local_storage_pointer = mod_loader.tlsArrayPtr(),
        .peb = @intFromPtr(&peb_inst),
    };
    teb_inst.tib.self = @intFromPtr(&teb_inst);
    _ = teb.setUserGsBase(&teb_inst);

    const main_mod = try mod_loader.mapPeImage("main.exe", raw, false);
    peb_inst.image_base_address = @intCast(main_mod.base);
    os_thunks.setMainImageBase(main_mod.base);

    const entry_addr = main_mod.base + main_mod.info.entry_rva;
    const rc = teb.callWin64_2(entry_addr, @intFromPtr(&peb_inst), 0);
    return @truncate(rc);
}

test "executePe64Image compiles and links ModuleLoader + GUI resolver" {
    loader.registerGuiResolver(gui_thunks.resolveGuiThunk);
}
