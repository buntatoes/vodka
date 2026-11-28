// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Track 1: Vodka recursive PE64 DLL loader, module table (PEB.Ldr), DllMain invoker,
// and dynamic LoadLibraryA/W + GetModuleHandleA/W + GetProcAddress resolver.

const std = @import("std");
const builtin = @import("builtin");
const pe = @import("pe.zig");
const virtual = @import("virtual.zig");
const teb = @import("teb.zig");
const path_mod = @import("path.zig");
const os_thunks = @import("os_thunks.zig");
const proc_thunks = @import("proc_thunks.zig");
const reg_thunks = @import("reg_thunks.zig");
const vk_thunks = @import("vk_thunks.zig");
const net_input_thunks = @import("net_input_thunks.zig");
const desktop_thunks = @import("desktop_thunks.zig");
const audio_thunks = @import("audio_thunks.zig");
const kernel_rpc_thunks = @import("kernel_rpc_thunks.zig");
const dxgi_crt_thunks = @import("dxgi_crt_thunks.zig");
const crt_win32_thunks = @import("crt_win32_thunks.zig");
const win32_deep_thunks = @import("win32_deep_thunks.zig");
const seh = @import("seh.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const DLL_PROCESS_ATTACH: u64 = 1;
const O_RDONLY: c_int = 0;

extern "c" fn open(p: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;

const ImportDescriptor = extern struct {
    original_first_thunk: u32,
    time_date_stamp: u32,
    forwarder_chain: u32,
    name_rva: u32,
    first_thunk: u32,
};

pub const LoadedModule = struct {
    name: []u8,
    base: usize,
    size: usize,
    info: pe.PeImageInfo,
    is_dll: bool,
    initialized: bool = false,
};

pub const GuiResolverFn = *const fn (func_name: []const u8) ?usize;

var g_active_loader: ?*ModuleLoader = null;
var g_gui_resolver: ?GuiResolverFn = null;

pub fn registerGuiResolver(resolver: GuiResolverFn) void {
    g_gui_resolver = resolver;
}

fn cStrAt(buf: []const u8, rva: usize) []const u8 {
    if (rva >= buf.len) return "";
    var end = rva;
    while (end < buf.len and buf[end] != 0) : (end += 1) {}
    return buf[rva..end];
}

fn asciiEqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

fn sectionWinProtect(chars: u32) u32 {
    const r = (chars & pe.SCN_MEM_READ) != 0;
    const w = (chars & pe.SCN_MEM_WRITE) != 0;
    const x = (chars & pe.SCN_MEM_EXECUTE) != 0;
    if (x and w) return virtual.PAGE_EXECUTE_READWRITE;
    if (x) return virtual.PAGE_EXECUTE_READ;
    if (w) return virtual.PAGE_READWRITE;
    if (r) return virtual.PAGE_READONLY;
    return virtual.PAGE_READWRITE;
}

fn readFileIfExists(allocator: std.mem.Allocator, p: []const u8) ?[]u8 {
    const z = allocator.dupeSentinel(u8, p, 0) catch return null;
    defer allocator.free(z);
    const fd = open(z.ptr, O_RDONLY);
    if (fd < 0) return null;
    defer _ = close(fd);

    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);
    var buf: [64 * 1024]u8 = undefined;
    while (true) {
        const n = read(fd, &buf, buf.len);
        if (n < 0) return null;
        if (n == 0) break;
        out.appendSlice(allocator, buf[0..@intCast(n)]) catch return null;
    }
    return out.toOwnedSlice(allocator) catch null;
}

// Dynamic loader Win64 thunks bound into loaded PE images.
fn thunkLoadLibraryA(name_ptr: ?[*:0]const u8) callconv(win64_cc) usize {
    const ldr = g_active_loader orelse return 0;
    const n = name_ptr orelse return 0;
    const mod = ldr.loadDllByName(std.mem.span(n)) catch return 0;
    return mod.base;
}

fn thunkLoadLibraryW(name_ptr: ?[*:0]const u16) callconv(win64_cc) usize {
    const ldr = g_active_loader orelse return 0;
    const w = name_ptr orelse return 0;
    const utf8 = path_mod.utf16ZToUtf8Alloc(ldr.allocator, w) catch return 0;
    defer ldr.allocator.free(utf8);
    const mod = ldr.loadDllByName(utf8) catch return 0;
    return mod.base;
}

fn thunkGetModuleHandleA(name_ptr: ?[*:0]const u8) callconv(win64_cc) usize {
    const ldr = g_active_loader orelse return 0;
    if (name_ptr == null) {
        return if (ldr.modules.items.len > 0) ldr.modules.items[0].base else 0;
    }
    const mod = ldr.findLoaded(std.mem.span(name_ptr.?)) orelse return 0;
    return mod.base;
}

fn thunkGetModuleHandleW(name_ptr: ?[*:0]const u16) callconv(win64_cc) usize {
    const ldr = g_active_loader orelse return 0;
    if (name_ptr == null) {
        return if (ldr.modules.items.len > 0) ldr.modules.items[0].base else 0;
    }
    const utf8 = path_mod.utf16ZToUtf8Alloc(ldr.allocator, name_ptr.?) catch return 0;
    defer ldr.allocator.free(utf8);
    const mod = ldr.findLoaded(utf8) orelse return 0;
    return mod.base;
}

fn thunkGetProcAddress(module_base: usize, proc_ptr: ?[*:0]const u8) callconv(win64_cc) usize {
    const ldr = g_active_loader orelse return 0;
    const p = proc_ptr orelse return 0;
    if (@intFromPtr(p) < 0x10000) return 0; // ordinal lookup not yet wired
    return ldr.getProcAddress(module_base, std.mem.span(p)) orelse 0;
}

fn thunkLoadLibraryExA(name_ptr: ?[*:0]const u8, _: usize, _: u32) callconv(win64_cc) usize {
    return thunkLoadLibraryA(name_ptr);
}

fn thunkLoadLibraryExW(name_ptr: ?[*:0]const u16, _: usize, _: u32) callconv(win64_cc) usize {
    return thunkLoadLibraryW(name_ptr);
}

fn thunkGetModuleHandleExA(flags: u32, name_ptr: ?[*:0]const u8, out_mod: ?*usize) callconv(win64_cc) i32 {
    const out = out_mod orelse return 0;
    if ((flags & 4) != 0) { // GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS
        const ldr = g_active_loader orelse return 0;
        const addr = @intFromPtr(name_ptr);
        for (ldr.modules.items) |m| {
            if (addr >= m.base and addr < m.base + m.size) {
                out.* = m.base;
                return 1;
            }
        }
        out.* = if (ldr.modules.items.len > 0) ldr.modules.items[0].base else 0;
        return 1;
    }
    const h = thunkGetModuleHandleA(name_ptr);
    out.* = h;
    return if (h != 0) 1 else 0;
}

fn thunkGetModuleHandleExW(flags: u32, name_ptr: ?[*:0]const u16, out_mod: ?*usize) callconv(win64_cc) i32 {
    const out = out_mod orelse return 0;
    if ((flags & 4) != 0) {
        return thunkGetModuleHandleExA(flags, @ptrCast(name_ptr), out_mod);
    }
    const h = thunkGetModuleHandleW(name_ptr);
    out.* = h;
    return if (h != 0) 1 else 0;
}

fn thunkFreeLibrary(_: usize) callconv(win64_cc) i32 {
    return 1;
}

fn resolveLoaderThunk(func_name: []const u8) ?usize {
    if (std.mem.eql(u8, func_name, "LoadLibraryA")) return @intFromPtr(&thunkLoadLibraryA);
    if (std.mem.eql(u8, func_name, "LoadLibraryW")) return @intFromPtr(&thunkLoadLibraryW);
    if (std.mem.eql(u8, func_name, "LoadLibraryExA")) return @intFromPtr(&thunkLoadLibraryExA);
    if (std.mem.eql(u8, func_name, "LoadLibraryExW")) return @intFromPtr(&thunkLoadLibraryExW);
    if (std.mem.eql(u8, func_name, "GetModuleHandleA")) return @intFromPtr(&thunkGetModuleHandleA);
    if (std.mem.eql(u8, func_name, "GetModuleHandleW")) return @intFromPtr(&thunkGetModuleHandleW);
    if (std.mem.eql(u8, func_name, "GetModuleHandleExA")) return @intFromPtr(&thunkGetModuleHandleExA);
    if (std.mem.eql(u8, func_name, "GetModuleHandleExW")) return @intFromPtr(&thunkGetModuleHandleExW);
    if (std.mem.eql(u8, func_name, "GetProcAddress")) return @intFromPtr(&thunkGetProcAddress);
    if (std.mem.eql(u8, func_name, "FreeLibrary")) return @intFromPtr(&thunkFreeLibrary);
    return null;
}

pub const MAX_TLS_MODULES: usize = 256;

pub const ModuleLoader = struct {
    allocator: std.mem.Allocator,
    vm: virtual.VirtualMemory,
    modules: std.ArrayList(LoadedModule) = .empty,
    search_dirs: std.ArrayList([]u8) = .empty,
    tls_slots: [MAX_TLS_MODULES]usize = @splat(0),
    tls_blocks: std.ArrayList([]u8) = .empty,
    next_tls_index: u32 = 0,

    pub fn init(allocator: std.mem.Allocator) ModuleLoader {
        return .{
            .allocator = allocator,
            .vm = virtual.VirtualMemory.init(allocator),
        };
    }

    pub fn deinit(self: *ModuleLoader) void {
        if (g_active_loader == self) g_active_loader = null;
        for (self.tls_blocks.items) |blk| self.allocator.free(blk);
        self.tls_blocks.deinit(self.allocator);
        for (self.modules.items) |m| self.allocator.free(m.name);
        self.modules.deinit(self.allocator);
        for (self.search_dirs.items) |d| self.allocator.free(d);
        self.search_dirs.deinit(self.allocator);
        self.vm.deinit();
    }

    pub fn tlsArrayPtr(self: *ModuleLoader) u64 {
        return @intFromPtr(&self.tls_slots[0]);
    }

    fn initModuleTls(self: *ModuleLoader, mapped: []u8, info: *const pe.PeImageInfo) !void {
        const dir = info.data_dirs[pe.DIR_TLS];
        if (dir.virtual_address == 0 or dir.virtual_address + @sizeOf(pe.TlsDirectory64) > mapped.len) return;

        var tls_desc: pe.TlsDirectory64 = undefined;
        @memcpy(std.mem.asBytes(&tls_desc), mapped[dir.virtual_address .. dir.virtual_address + @sizeOf(pe.TlsDirectory64)]);

        if (self.next_tls_index >= MAX_TLS_MODULES) return error.OutOfMemory;
        const slot = self.next_tls_index;
        self.next_tls_index += 1;

        const raw_len: usize = if (tls_desc.end_address_of_raw_data > tls_desc.start_address_of_raw_data)
            @intCast(tls_desc.end_address_of_raw_data - tls_desc.start_address_of_raw_data)
        else
            0;
        const zero_len: usize = tls_desc.size_of_zero_fill;
        const alloc_len: usize = @max(@as(usize, 64), raw_len + zero_len);

        const tls_blk = try self.allocator.alloc(u8, alloc_len);
        @memset(tls_blk, 0);
        if (raw_len > 0 and tls_desc.start_address_of_raw_data != 0) {
            const src_ptr: [*]const u8 = @ptrFromInt(@as(usize, @intCast(tls_desc.start_address_of_raw_data)));
            @memcpy(tls_blk[0..raw_len], src_ptr[0..raw_len]);
        }
        try self.tls_blocks.append(self.allocator, tls_blk);
        self.tls_slots[slot] = @intFromPtr(tls_blk.ptr);

        if (tls_desc.address_of_index != 0) {
            const idx_ptr: *u32 = @ptrFromInt(@as(usize, @intCast(tls_desc.address_of_index)));
            idx_ptr.* = slot;
        }
    }

    pub fn addSearchDir(self: *ModuleLoader, dir: []const u8) !void {
        if (dir.len == 0) return;
        try self.search_dirs.append(self.allocator, try self.allocator.dupe(u8, dir));
    }

    pub fn findLoaded(self: *const ModuleLoader, name: []const u8) ?*const LoadedModule {
        for (self.modules.items) |*m| {
            if (asciiEqlIgnoreCase(m.name, name)) return m;
        }
        return null;
    }

    pub fn findByBase(self: *const ModuleLoader, base: usize) ?*const LoadedModule {
        for (self.modules.items) |*m| {
            if (m.base == base) return m;
        }
        return null;
    }

    pub fn getProcAddress(self: *const ModuleLoader, base: usize, proc_name: []const u8) ?usize {
        if (resolveLoaderThunk(proc_name)) |addr| return addr;
        if (reg_thunks.resolveRegThunk(proc_name)) |addr| return addr;
        if (vk_thunks.resolveVkThunk(proc_name)) |addr| return addr;
        if (net_input_thunks.resolveNetInputThunk(proc_name)) |addr| return addr;
        if (desktop_thunks.resolveDesktopThunk(proc_name)) |addr| return addr;
        if (audio_thunks.resolveAudioThunk(proc_name)) |addr| return addr;
        if (kernel_rpc_thunks.resolveKernelRpcThunk(proc_name)) |addr| return addr;
        if (proc_thunks.resolveProcThunk(proc_name)) |addr| return addr;
        if (g_gui_resolver) |r| {
            if (r(proc_name)) |addr| return addr;
        }
        if (dxgi_crt_thunks.resolveDxgiCrtThunk(proc_name)) |addr| return addr;
        if (seh.resolveSehThunk(proc_name)) |addr| return addr;
        if (win32_deep_thunks.resolveDeepWin32Thunk(proc_name)) |addr| return addr;
        if (crt_win32_thunks.resolveCrtWin32Thunk(proc_name)) |addr| return addr;
        if (os_thunks.resolveOsThunk(proc_name)) |addr| return addr;
        if (self.findByBase(base)) |mod| {
            const mapped: []const u8 = @as([*]const u8, @ptrFromInt(mod.base))[0..mod.size];
            if (pe.resolveExport(mapped, &mod.info, proc_name) catch null) |res| {
                switch (res) {
                    .rva => |rva| return mod.base + rva,
                    .forwarder => |fwd| {
                        if (std.mem.indexOfScalar(u8, fwd, '.')) |dot| {
                            const tgt_dll = fwd[0..dot];
                            const tgt_sym = fwd[dot + 1 ..];
                            if (@constCast(self).resolveSingleImport(tgt_dll, tgt_sym)) |addr| return addr else |_| {}
                        }
                    },
                }
            }
        }
        return null;
    }

    fn isDllDisabledByOverride(dll_name: []const u8) bool {
        const env_c = getenv("VODKADLLOVERRIDES") orelse return false;
        const raw = std.mem.span(env_c);
        const base = if (std.mem.endsWith(u8, dll_name, ".dll") or std.mem.endsWith(u8, dll_name, ".DLL"))
            dll_name[0 .. dll_name.len - 4]
        else
            dll_name;

        var rules = std.mem.tokenizeScalar(u8, raw, ';');
        while (rules.next()) |rule| {
            const eq = std.mem.indexOfScalar(u8, rule, '=') orelse continue;
            const names_part = rule[0..eq];
            const mode = std.mem.trim(u8, rule[eq + 1 ..], " \t");
            var names = std.mem.tokenizeScalar(u8, names_part, ',');
            while (names.next()) |n_raw| {
                const n = std.mem.trim(u8, n_raw, " \t");
                const n_base = if (std.mem.endsWith(u8, n, ".dll") or std.mem.endsWith(u8, n, ".DLL"))
                    n[0 .. n.len - 4]
                else
                    n;
                if (asciiEqlIgnoreCase(n_base, base)) {
                    return mode.len == 0 or std.mem.eql(u8, mode, "d") or std.mem.eql(u8, mode, "disabled");
                }
            }
        }
        return false;
    }

    fn tryLoadFromDir(self: *const ModuleLoader, dir: []const u8, orig: []const u8, lower: []const u8) ?[]u8 {
        const has_ext = std.mem.indexOfScalar(u8, lower, '.') != null;
        const c1 = std.fmt.allocPrint(self.allocator, "{s}/{s}", .{ dir, lower }) catch null;
        if (c1) |p| {
            defer self.allocator.free(p);
            if (readFileIfExists(self.allocator, p)) |bytes| return bytes;
        }
        if (!std.mem.eql(u8, orig, lower)) {
            const c_orig = std.fmt.allocPrint(self.allocator, "{s}/{s}", .{ dir, orig }) catch null;
            if (c_orig) |p| {
                defer self.allocator.free(p);
                if (readFileIfExists(self.allocator, p)) |bytes| return bytes;
            }
        }
        if (!has_ext) {
            const c2 = std.fmt.allocPrint(self.allocator, "{s}/{s}.dll", .{ dir, lower }) catch null;
            if (c2) |p| {
                defer self.allocator.free(p);
                if (readFileIfExists(self.allocator, p)) |bytes| return bytes;
            }
        }
        return null;
    }

    fn locateDllBytes(self: *const ModuleLoader, dll_name: []const u8) ?[]u8 {
        if (isDllDisabledByOverride(dll_name)) return null;

        var lower_buf: [256]u8 = undefined;
        const lower_len = @min(dll_name.len, lower_buf.len);
        for (0..lower_len) |i| lower_buf[i] = std.ascii.toLower(dll_name[i]);
        const lower = lower_buf[0..lower_len];

        for (self.search_dirs.items) |dir| {
            if (self.tryLoadFromDir(dir, dll_name, lower)) |bytes| return bytes;
        }

        if (getenv("VODKAPREFIX")) |pfx_c| {
            const sys32 = std.fmt.allocPrint(self.allocator, "{s}/drive_c/windows/system32", .{std.mem.span(pfx_c)}) catch null;
            if (sys32) |d| {
                defer self.allocator.free(d);
                if (self.tryLoadFromDir(d, dll_name, lower)) |bytes| return bytes;
            }
        }

        if (getenv("VODKADLLPATH")) |env_c| {
            var it = std.mem.tokenizeScalar(u8, std.mem.span(env_c), ':');
            while (it.next()) |dir| {
                const sub = std.fmt.allocPrint(self.allocator, "{s}/x86_64-windows", .{dir}) catch null;
                if (sub) |sd| {
                    defer self.allocator.free(sd);
                    if (self.tryLoadFromDir(sd, dll_name, lower)) |bytes| return bytes;
                }
                if (self.tryLoadFromDir(dir, dll_name, lower)) |bytes| return bytes;
            }
        }
        return null;
    }

pub const LoadError = pe.PeError || error{
    DllNotFound,
    UnsupportedPeArch,
    InvalidImport,
    UnresolvedImport,
    InvalidParameter,
    InvalidPageProtection,
    OutOfMemory,
};

    pub fn loadDllByName(self: *ModuleLoader, dll_name: []const u8) LoadError!*const LoadedModule {
        if (self.findLoaded(dll_name)) |existing| return existing;

        const raw = self.locateDllBytes(dll_name) orelse return error.DllNotFound;
        defer self.allocator.free(raw);
        return try self.mapPeImage(dll_name, raw, true);
    }

    pub fn mapPeImage(self: *ModuleLoader, name: []const u8, raw: []const u8, is_dll: bool) LoadError!*const LoadedModule {
        const info = try pe.parsePeHeaders(raw);
        if (!info.is_64bit or info.machine != pe.MACHINE_AMD64) return error.UnsupportedPeArch;

        const region = try self.vm.allocate(0, info.size_of_image, virtual.MEM_RESERVE | virtual.MEM_COMMIT, virtual.PAGE_READWRITE);
        const mapped: []u8 = @as([*]u8, @ptrFromInt(region.base))[0..info.size_of_image];
        @memset(mapped, 0);

        const hdr_copy = @min(@as(usize, info.size_of_headers), @min(raw.len, mapped.len));
        @memcpy(mapped[0..hdr_copy], raw[0..hdr_copy]);

        for (0..info.section_count) |i| {
            const sec = try pe.getSection(raw, &info, i);
            if (sec.size_of_raw_data == 0) continue;
            const dst_off: usize = sec.virtual_address;
            const src_off: usize = sec.pointer_to_raw_data;
            if (src_off >= raw.len or dst_off >= mapped.len) continue;
            const copy_len = @min(@as(usize, sec.size_of_raw_data), @min(raw.len - src_off, mapped.len - dst_off));
            @memcpy(mapped[dst_off .. dst_off + copy_len], raw[src_off .. src_off + copy_len]);
        }

        _ = try pe.applyBaseRelocations(mapped, &info, @intCast(region.base));

        const mod_idx = self.modules.items.len;
        try self.modules.append(self.allocator, .{
            .name = try self.allocator.dupe(u8, name),
            .base = region.base,
            .size = info.size_of_image,
            .info = info,
            .is_dll = is_dll,
        });
        errdefer {
            const failed = self.modules.pop().?;
            self.allocator.free(failed.name);
        }

        try self.resolveImageImports(mapped, &info);
        try self.initModuleTls(mapped, &info);
        const exc_dir = info.data_dirs[pe.DIR_EXCEPTION];
        if (exc_dir.virtual_address != 0 and exc_dir.size != 0) {
            seh.registerModuleExceptionTable(region.base, info.size_of_image, exc_dir.virtual_address, exc_dir.size);
        }

        for (0..info.section_count) |i| {
            const sec = try pe.getSection(raw, &info, i);
            const span = @max(sec.virtual_size, sec.size_of_raw_data);
            if (span == 0) continue;
            _ = self.vm.protectRegion(region.base + sec.virtual_address, span, sectionWinProtect(sec.characteristics)) catch {};
        }

        if (is_dll and info.entry_rva != 0) {
            self.modules.items[mod_idx].initialized = true;
            _ = teb.callWin64_3(region.base + info.entry_rva, @intCast(region.base), DLL_PROCESS_ATTACH, 0);
        }

        return &self.modules.items[mod_idx];
    }

    fn resolveSingleImport(self: *ModuleLoader, dll_name: []const u8, func_name: []const u8) !usize {
        // 1. Dynamic loader, Registry RPC, Vulkan ICD, Net/Input, Process, and Unix/GUI bridge thunks always have native authority.
        if (resolveLoaderThunk(func_name)) |addr| return addr;
        if (reg_thunks.resolveRegThunk(func_name)) |addr| return addr;
        if (vk_thunks.resolveVkThunk(func_name)) |addr| return addr;
        if (net_input_thunks.resolveNetInputThunk(func_name)) |addr| return addr;
        if (desktop_thunks.resolveDesktopThunk(func_name)) |addr| return addr;
        if (audio_thunks.resolveAudioThunk(func_name)) |addr| return addr;
        if (kernel_rpc_thunks.resolveKernelRpcThunk(func_name)) |addr| return addr;
        if (proc_thunks.resolveProcThunk(func_name)) |addr| return addr;
        if (g_gui_resolver) |resolver| {
            if (resolver(func_name)) |addr| return addr;
        }
        if (dxgi_crt_thunks.resolveDxgiCrtThunk(func_name)) |addr| return addr;
        if (seh.resolveSehThunk(func_name)) |addr| return addr;
        if (win32_deep_thunks.resolveDeepWin32Thunk(func_name)) |addr| return addr;
        if (crt_win32_thunks.resolveCrtWin32Thunk(func_name)) |addr| return addr;
        if (os_thunks.resolveOsThunk(func_name)) |addr| return addr;

        // 2. Map Windows API-set forwarder DLL names to their backing Vodka PE64 DLLs.
        const effective_dll: []const u8 = if (std.ascii.startsWithIgnoreCase(dll_name, "api-ms-win-crt-"))
            "ucrtbase.dll"
        else if (std.ascii.startsWithIgnoreCase(dll_name, "api-ms-win-core-"))
            "kernelbase.dll"
        else if (std.ascii.startsWithIgnoreCase(dll_name, "api-ms-win-security-"))
            "advapi32.dll"
        else
            dll_name;

        // 3. Fall back to cross-compiled Vodka PE64 DLL export (with recursive PE forwarder support) when present on disk!
        if (self.loadDllByName(effective_dll)) |mod| {
            const mapped: []const u8 = @as([*]const u8, @ptrFromInt(mod.base))[0..mod.size];
            if (pe.resolveExport(mapped, &mod.info, func_name) catch null) |res| {
                switch (res) {
                    .rva => |rva| return mod.base + rva,
                    .forwarder => |fwd| {
                        if (std.mem.indexOfScalar(u8, fwd, '.')) |dot| {
                            const tgt_dll = fwd[0..dot];
                            const tgt_sym = fwd[dot + 1 ..];
                            return self.resolveSingleImport(tgt_dll, tgt_sym);
                        }
                    },
                }
            }
        } else |_| {}

        return error.UnresolvedImport;
    }

    fn resolveImageImports(self: *ModuleLoader, mapped: []u8, info: *const pe.PeImageInfo) !void {
        const dir = info.data_dirs[pe.DIR_IMPORT];
        if (dir.virtual_address == 0 or dir.size < @sizeOf(ImportDescriptor)) return;

        var off: usize = dir.virtual_address;
        while (off + @sizeOf(ImportDescriptor) <= mapped.len) : (off += @sizeOf(ImportDescriptor)) {
            var desc: ImportDescriptor = undefined;
            @memcpy(std.mem.asBytes(&desc), mapped[off .. off + @sizeOf(ImportDescriptor)]);
            if (desc.name_rva == 0 and desc.first_thunk == 0) break;

            const dll_name = cStrAt(mapped, desc.name_rva);
            var ilt_rva: usize = if (desc.original_first_thunk != 0) desc.original_first_thunk else desc.first_thunk;
            var iat_rva: usize = desc.first_thunk;

            while (ilt_rva + 8 <= mapped.len and iat_rva + 8 <= mapped.len) : ({
                ilt_rva += 8;
                iat_rva += 8;
            }) {
                const thunk = std.mem.readInt(u64, mapped[ilt_rva..][0..8], .little);
                if (thunk == 0) break;
                if ((thunk & (@as(u64, 1) << 63)) != 0) continue;

                const hint_name_rva: usize = @intCast(thunk & 0x7fffffff);
                if (hint_name_rva + 2 >= mapped.len) return error.InvalidImport;
                const func_name = cStrAt(mapped, hint_name_rva + 2);

                const target = self.resolveSingleImport(dll_name, func_name) catch |err| {
                    if (err == error.UnresolvedImport) {
                        std.debug.print("vodka-ntdll: unresolved import {s}!{s}\n", .{ dll_name, func_name });
                    }
                    return err;
                };
                std.mem.writeInt(u64, mapped[iat_rva..][0..8], @intCast(target), .little);
            }
        }
    }

    pub fn activate(self: *ModuleLoader) void {
        g_active_loader = self;
    }
};

test "ModuleLoader resolves loader thunks and case-insensitive names" {
    try std.testing.expect(resolveLoaderThunk("LoadLibraryA") != null);
    try std.testing.expect(resolveLoaderThunk("GetProcAddress") != null);
    try std.testing.expect(asciiEqlIgnoreCase("KERNEL32.DLL", "kernel32.dll"));
}
