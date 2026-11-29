// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka freestanding Darwin/Mach-O preloader (from-scratch Zig + inline assembly).
// Replaces loader/preloader_mac.c across x86_64, i386, and aarch64 macOS.
//
// Reserves Win32 virtual address space ranges before target main executes,
// keeping the low address space clear of Pyramid Head and uninvited dyld allocations,
// parses Mach-O load commands (LC_SEGMENT / LC_SEGMENT_64 / LC_MAIN / LC_UNIXTHREAD),
// validates VODKAPRELOADRESERVE bounds against Mach-O segments,
// fixes up the Darwin process stack and dyld4 __DATA,__program_vars, patches
// vodka_main_preload_info, and transfers control cleanly.

const builtin = @import("builtin");
const std = @import("std");
const util = @import("elf_util.zig");

pub const panic = if (builtin.os.tag == .macos and !builtin.is_test)
    std.debug.no_panic
else
    std.debug.FullPanic(std.debug.defaultPanic);

// ============================================================================
// Mach-O binary format constants and ABI structures
// ============================================================================

pub const MH_MAGIC: u32 = 0xfeedface;
pub const MH_MAGIC_64: u32 = 0xfeedfacf;

pub const CPU_TYPE_X86: i32 = 7;
pub const CPU_TYPE_X86_64: i32 = 0x01000007;
pub const CPU_TYPE_ARM64: i32 = 0x0100000c;

pub const LC_SEGMENT: u32 = 0x1;
pub const LC_UNIXTHREAD: u32 = 0x5;
pub const LC_SEGMENT_64: u32 = 0x19;
pub const LC_MAIN: u32 = 0x80000028;

pub const X86_THREAD_STATE32: u32 = 1;
pub const X86_THREAD_STATE64: u32 = 4;
pub const ARM_THREAD_STATE64: u32 = 6;

pub const MachHeader32 = extern struct {
    magic: u32,
    cputype: i32,
    cpusubtype: i32,
    filetype: u32,
    ncmds: u32,
    sizeofcmds: u32,
    flags: u32,
};

pub const MachHeader64 = extern struct {
    magic: u32,
    cputype: i32,
    cpusubtype: i32,
    filetype: u32,
    ncmds: u32,
    sizeofcmds: u32,
    flags: u32,
    reserved: u32,
};

pub const LoadCommand = extern struct {
    cmd: u32,
    cmdsize: u32,
};

pub const SegmentCommand32 = extern struct {
    cmd: u32,
    cmdsize: u32,
    segname: [16]u8,
    vmaddr: u32,
    vmsize: u32,
    fileoff: u32,
    filesize: u32,
    maxprot: i32,
    initprot: i32,
    nsects: u32,
    flags: u32,
};

pub const SegmentCommand64 = extern struct {
    cmd: u32,
    cmdsize: u32,
    segname: [16]u8,
    vmaddr: u64,
    vmsize: u64,
    fileoff: u64,
    filesize: u64,
    maxprot: i32,
    initprot: i32,
    nsects: u32,
    flags: u32,
};

pub const EntryPointCommand = extern struct {
    cmd: u32,
    cmdsize: u32,
    entryoff: u64,
    stacksize: u64,
};

pub const UnixThreadCommand = extern struct {
    cmd: u32,
    cmdsize: u32,
    flavor: u32,
    count: u32,
};

pub const I386ThreadState = extern struct {
    eax: u32 = 0,
    ebx: u32 = 0,
    ecx: u32 = 0,
    edx: u32 = 0,
    edi: u32 = 0,
    esi: u32 = 0,
    ebp: u32 = 0,
    esp: u32 = 0,
    ss: u32 = 0,
    eflags: u32 = 0,
    eip: u32 = 0,
    cs: u32 = 0,
    ds: u32 = 0,
    es: u32 = 0,
    fs: u32 = 0,
    gs: u32 = 0,
};

pub const X86ThreadState64 = extern struct {
    rax: u64 = 0,
    rbx: u64 = 0,
    rcx: u64 = 0,
    rdx: u64 = 0,
    rdi: u64 = 0,
    rsi: u64 = 0,
    rbp: u64 = 0,
    rsp: u64 = 0,
    r8: u64 = 0,
    r9: u64 = 0,
    r10: u64 = 0,
    r11: u64 = 0,
    r12: u64 = 0,
    r13: u64 = 0,
    r14: u64 = 0,
    r15: u64 = 0,
    rip: u64 = 0,
    rflags: u64 = 0,
    cs: u64 = 0,
    fs: u64 = 0,
    gs: u64 = 0,
};

pub const ArmThreadState64 = extern struct {
    x: [29]u64 = @splat(0),
    fp: u64 = 0,
    lr: u64 = 0,
    sp: u64 = 0,
    pc: u64 = 0,
    cpsr: u32 = 0,
    pad: u32 = 0,
};

/// Darwin `__DATA,__program_vars` layout required by dyld4 so libSystem initializes properly.
pub const ProgramVars = extern struct {
    mh: ?*anyopaque,
    nx_argc_ptr: *c_int,
    nx_argv_ptr: *?[*]?[*:0]const u8,
    environ_ptr: *?[*]?[*:0]const u8,
    progname_ptr: *?[*:0]const u8,
};

/// Reserved virtual address range shared with vodka-loader / libvodka_ntdll.so.
pub const PreloadRange = extern struct {
    addr: usize,
    size: usize,
};

pub const EntryPointResult = struct {
    entry: u64,
    is_unix_thread: bool,
    stack_size: u64 = 0,
};

comptime {
    if (@sizeOf(MachHeader32) != 28) @compileError("MachHeader32 size mismatch");
    if (@sizeOf(MachHeader64) != 32) @compileError("MachHeader64 size mismatch");
    if (@sizeOf(LoadCommand) != 8) @compileError("LoadCommand size mismatch");
    if (@sizeOf(SegmentCommand32) != 56) @compileError("SegmentCommand32 size mismatch");
    if (@sizeOf(SegmentCommand64) != 72) @compileError("SegmentCommand64 size mismatch");
    if (@sizeOf(EntryPointCommand) != 24) @compileError("EntryPointCommand size mismatch");
    if (@sizeOf(UnixThreadCommand) != 16) @compileError("UnixThreadCommand size mismatch");
    if (@sizeOf(I386ThreadState) != 64) @compileError("I386ThreadState size mismatch");
    if (@sizeOf(X86ThreadState64) != 168) @compileError("X86ThreadState64 size mismatch");
    if (@sizeOf(ArmThreadState64) != 272) @compileError("ArmThreadState64 size mismatch");
}

// ============================================================================
// Default macOS Win32 virtual-address reservation tables
// ============================================================================

/// 32-bit i386 Darwin reservation layout (two-step low 64k for PAGEZERO, DOS, low mem, top-down).
pub const default_ranges_i386 = [_]PreloadRange{
    .{ .addr = 0x00000000, .size = 0x00001000 }, // first page (PAGEZERO)
    .{ .addr = 0x00001000, .size = 0x0000f000 }, // low 64k
    .{ .addr = 0x00010000, .size = 0x00100000 }, // DOS area
    .{ .addr = 0x00110000, .size = 0x67ef0000 }, // low memory area
    .{ .addr = 0x7f000000, .size = 0x03000000 }, // top-down allocations + shared user data + virtual heap
    .{ .addr = 0, .size = 0 }, // VODKAPRELOADRESERVE slot
    .{ .addr = 0, .size = 0 }, // sentinel
};

/// 64-bit x86_64 Darwin reservation layout (8GB low reserve via zerofill + top-down virtual heap).
pub const default_ranges_x86_64 = [_]PreloadRange{
    .{ .addr = 0x000000001000, .size = 0x1fffff000 }, // low 8GB reserve (VODKA_RESERVE)
    .{ .addr = 0x7ff000000000, .size = 0x01ff0000 }, // top-down allocations + virtual heap
    .{ .addr = 0, .size = 0 }, // VODKAPRELOADRESERVE slot
    .{ .addr = 0, .size = 0 }, // sentinel
};

/// 64-bit aarch64 Darwin (Apple Silicon) reservation layout (16KB page aligned regions).
pub const default_ranges_aarch64 = [_]PreloadRange{
    .{ .addr = 0x000000010000, .size = 0x00100000 }, // DOS area
    .{ .addr = 0x000000110000, .size = 0x67ef0000 }, // low memory area
    .{ .addr = 0x00007f000000, .size = 0x00ff0000 }, // 32-bit top-down + shared user data
    .{ .addr = 0x7ff000000000, .size = 0x01ff0000 }, // top-down allocations + virtual heap
    .{ .addr = 0, .size = 0 }, // VODKAPRELOADRESERVE slot
    .{ .addr = 0, .size = 0 }, // sentinel
};

pub fn defaultPreloadRanges(comptime target_arch: std.Target.Cpu.Arch) []const PreloadRange {
    return switch (target_arch) {
        .x86 => &default_ranges_i386,
        .x86_64 => &default_ranges_x86_64,
        .aarch64 => &default_ranges_aarch64,
        else => &default_ranges_x86_64,
    };
}

pub const darwin_dummy_env: [:0]const u8 = "VODKAPRELOADERDUMMYVAR=1";

// ============================================================================
// Pure Mach-O load-command parser, overlap checker, reserve parser & stack fixup
// ============================================================================

const ParsedMachHeader = struct {
    is_64: bool,
    cputype: i32,
    ncmds: u32,
    sizeofcmds: u32,
    cmds_offset: usize,
};

fn readStruct(comptime T: type, bytes: []const u8, offset: usize) ?T {
    if (offset > bytes.len or bytes.len - offset < @sizeOf(T)) return null;
    var value: T = undefined;
    const dst = std.mem.asBytes(&value);
    @memcpy(dst, bytes[offset .. offset + @sizeOf(T)]);
    return value;
}

fn parseMachHeader(image_bytes: []const u8) ?ParsedMachHeader {
    if (image_bytes.len < @sizeOf(MachHeader32)) return null;
    const magic = readStruct(u32, image_bytes, 0) orelse return null;
    if (magic == MH_MAGIC_64) {
        const hdr = readStruct(MachHeader64, image_bytes, 0) orelse return null;
        return .{
            .is_64 = true,
            .cputype = hdr.cputype,
            .ncmds = hdr.ncmds,
            .sizeofcmds = hdr.sizeofcmds,
            .cmds_offset = @sizeOf(MachHeader64),
        };
    } else if (magic == MH_MAGIC) {
        const hdr = readStruct(MachHeader32, image_bytes, 0) orelse return null;
        return .{
            .is_64 = false,
            .cputype = hdr.cputype,
            .ncmds = hdr.ncmds,
            .sizeofcmds = hdr.sizeofcmds,
            .cmds_offset = @sizeOf(MachHeader32),
        };
    }
    return null;
}

fn segnameIsReserved(segname: *const [16]u8) bool {
    const names = [_][]const u8{"VODKA_RESERVE"};
    for (names) |candidate| {
        if (std.mem.eql(u8, segname[0..candidate.len], candidate) and
            (candidate.len == 16 or segname[candidate.len] == 0))
        {
            return true;
        }
    }
    return false;
}

/// Locate the Mach-O image entry point, preferring LC_MAIN over LC_UNIXTHREAD.
/// For LC_MAIN, returns `entry = entryoff` and `is_unix_thread = false`.
/// For LC_UNIXTHREAD, decodes RIP (x86_64), EIP (i386), or PC (aarch64) + `slide`
/// and sets `is_unix_thread = true`.
pub fn findEntryPoint(image_bytes: []const u8, slide: i64) ?EntryPointResult {
    const hdr = parseMachHeader(image_bytes) orelse return null;
    const cmds_end = @min(image_bytes.len, hdr.cmds_offset +| @as(usize, hdr.sizeofcmds));

    // Pass 1: LC_MAIN
    var off = hdr.cmds_offset;
    var i: u32 = 0;
    while (i < hdr.ncmds and off + @sizeOf(LoadCommand) <= cmds_end) : (i += 1) {
        const lc = readStruct(LoadCommand, image_bytes, off) orelse break;
        if (lc.cmdsize < @sizeOf(LoadCommand) or off + @as(usize, lc.cmdsize) > cmds_end) break;

        if (lc.cmd == LC_MAIN and lc.cmdsize >= @sizeOf(EntryPointCommand)) {
            const ep = readStruct(EntryPointCommand, image_bytes, off) orelse return null;
            return .{
                .entry = ep.entryoff,
                .is_unix_thread = false,
                .stack_size = ep.stacksize,
            };
        }
        off += lc.cmdsize;
    }

    // Pass 2: LC_UNIXTHREAD
    off = hdr.cmds_offset;
    i = 0;
    while (i < hdr.ncmds and off + @sizeOf(LoadCommand) <= cmds_end) : (i += 1) {
        const lc = readStruct(LoadCommand, image_bytes, off) orelse break;
        if (lc.cmdsize < @sizeOf(LoadCommand) or off + @as(usize, lc.cmdsize) > cmds_end) break;

        if (lc.cmd == LC_UNIXTHREAD and lc.cmdsize >= @sizeOf(UnixThreadCommand)) {
            const ut = readStruct(UnixThreadCommand, image_bytes, off) orelse return null;
            const state_off = off + @sizeOf(UnixThreadCommand);
            const cmd_limit = off + @as(usize, lc.cmdsize);
            const slide_u: u64 = @bitCast(slide);

            if (ut.flavor == X86_THREAD_STATE64 or (ut.flavor == 0 and hdr.cputype == CPU_TYPE_X86_64)) {
                if (state_off + @sizeOf(X86ThreadState64) > cmd_limit) return null;
                const state = readStruct(X86ThreadState64, image_bytes, state_off) orelse return null;
                return .{
                    .entry = state.rip +% slide_u,
                    .is_unix_thread = true,
                };
            } else if (ut.flavor == X86_THREAD_STATE32 or (ut.flavor == 0 and hdr.cputype == CPU_TYPE_X86)) {
                if (state_off + @sizeOf(I386ThreadState) > cmd_limit) return null;
                const state = readStruct(I386ThreadState, image_bytes, state_off) orelse return null;
                return .{
                    .entry = @as(u64, state.eip) +% slide_u,
                    .is_unix_thread = true,
                };
            } else if (ut.flavor == ARM_THREAD_STATE64 or (ut.flavor == 0 and hdr.cputype == CPU_TYPE_ARM64)) {
                if (state_off + @sizeOf(ArmThreadState64) > cmd_limit) return null;
                const state = readStruct(ArmThreadState64, image_bytes, state_off) orelse return null;
                return .{
                    .entry = state.pc +% slide_u,
                    .is_unix_thread = true,
                };
            }
            return null;
        }
        off += lc.cmdsize;
    }

    return null;
}

/// Returns true if `[start, end)` overlaps any non-reserved Mach-O segment in `image_bytes`.
/// Automatically skips `VODKA_RESERVE` zerofill reservation segments.
pub fn overlapsMachoSegments(image_bytes: []const u8, slide: i64, start: u64, end: u64) bool {
    if (end <= start) return false;
    const hdr = parseMachHeader(image_bytes) orelse return false;
    const cmds_end = @min(image_bytes.len, hdr.cmds_offset +| @as(usize, hdr.sizeofcmds));
    const slide_u: u64 = @bitCast(slide);

    var off = hdr.cmds_offset;
    var i: u32 = 0;
    while (i < hdr.ncmds and off + @sizeOf(LoadCommand) <= cmds_end) : (i += 1) {
        const lc = readStruct(LoadCommand, image_bytes, off) orelse break;
        if (lc.cmdsize < @sizeOf(LoadCommand) or off + @as(usize, lc.cmdsize) > cmds_end) break;

        if (hdr.is_64 and lc.cmd == LC_SEGMENT_64 and lc.cmdsize >= @sizeOf(SegmentCommand64)) {
            const seg = readStruct(SegmentCommand64, image_bytes, off) orelse break;
            if (!segnameIsReserved(&seg.segname) and seg.vmsize > 0) {
                const seg_start = seg.vmaddr +% slide_u;
                const seg_end = seg_start +| seg.vmsize;
                if (end > seg_start and start <= seg_end) return true;
            }
        } else if (!hdr.is_64 and lc.cmd == LC_SEGMENT and lc.cmdsize >= @sizeOf(SegmentCommand32)) {
            const seg = readStruct(SegmentCommand32, image_bytes, off) orelse break;
            if (!segnameIsReserved(&seg.segname) and seg.vmsize > 0) {
                const seg_start = @as(u64, seg.vmaddr) +% slide_u;
                const seg_end = seg_start +| @as(u64, seg.vmsize);
                if (end > seg_start and start <= seg_end) return true;
            }
        }
        off += lc.cmdsize;
    }

    return false;
}

/// Parse a `VODKAPRELOADRESERVE` string (`<hex>-<hex>` or `0`).
pub fn parseReserveRange(str: [*:0]const u8, page_mask: usize) util.ParseReserveError!?util.ReserveRange {
    return util.parsePreloadReserve(str, page_mask);
}

/// Shift Darwin initial stack words (`[argc, argv[0], argv[1], ..., NULL, env[0], ...]`)
/// to strip `argv[0]` (the preloader path) and insert a dummy env sentinel at `env_new[0]`
/// so `_NSGetEnviron()` pointing to the original `environ` pointer never drops `env[0]`.
pub fn fixupDarwinStack(stack_words: []usize) void {
    if (stack_words.len < 4) return;
    const argc = stack_words[0];
    if (argc < 2) return;
    if (stack_words.len < argc + 2) return;

    const new_argc = argc - 1;
    stack_words[0] = new_argc;

    // Move argv[1..argc] plus its trailing NULL down by one word.
    var i: usize = 0;
    while (i <= new_argc) : (i += 1) {
        stack_words[1 + i] = stack_words[2 + i];
    }

    // Place dummy variable at env_new[0] (the slot vacated by old argv[argc] == NULL).
    stack_words[2 + new_argc] = @intFromPtr(darwin_dummy_env.ptr);
}

// ============================================================================
// Darwin / macOS inline assembly syscall layer and entry trampoline
// ============================================================================

pub const darwin = if (builtin.os.tag == .macos) struct {
    const arch = builtin.cpu.arch;

    pub const SYS_exit: usize = 1;
    pub const SYS_write: usize = 4;
    pub const SYS_munmap: usize = 73;
    pub const SYS_mmap: usize = 197;
    pub const SYSCALL_CLASS_UNIX: usize = 0x2000000;

    pub const PROT_NONE: usize = 0x0;
    pub const MAP_PRIVATE: usize = 0x0002;
    pub const MAP_FIXED: usize = 0x0010;
    pub const MAP_ANON: usize = 0x1000;
    pub const RTLD_NOW: c_int = 2;
    pub const MAP_FAILED: usize = std.math.maxInt(usize);

    const page_mask: usize = switch (arch) {
        .aarch64 => 0x3fff, // 16KB pages on Apple Silicon
        else => 0xfff,
    };

    // Reserve low 8GB via a zero-fill section on x86_64 macOS so system frameworks
    // cannot claim addresses below 0x200000000 before the preloader executes.
    comptime {
        if (arch == .x86_64) {
            asm (".zerofill VODKA_RESERVE,VODKA_RESERVE,___vodka_reserve,0x1fffff000");
        }
    }

    // Dyld4 __DATA,__program_vars support.
    pub export var NXArgc: c_int = 0;
    pub export var NXArgv: ?[*]?[*:0]const u8 = null;
    pub export var environ: ?[*]?[*:0]const u8 = null;
    pub export var __progname: ?[*:0]const u8 = null;

    extern var __dso_handle: u8;
    extern const _mh_execute_header: if (arch == .x86) MachHeader32 else MachHeader64;
    extern fn _dyld_func_lookup(dyld_func_name: [*:0]const u8, address: *?*anyopaque) c_int;

    pub export var vodka_program_vars: ProgramVars linksection("__DATA,__program_vars") = .{
        .mh = @ptrCast(&__dso_handle),
        .nx_argc_ptr = &NXArgc,
        .nx_argv_ptr = &NXArgv,
        .environ_ptr = &environ,
        .progname_ptr = &__progname,
    };

    var preload_info = switch (arch) {
        .x86 => default_ranges_i386,
        .aarch64 => default_ranges_aarch64,
        else => default_ranges_x86_64,
    };

    const DlInfo = extern struct {
        dli_fname: ?[*:0]const u8 = null,
        dli_fbase: ?*anyopaque = null,
        dli_sname: ?[*:0]const u8 = null,
        dli_saddr: ?*anyopaque = null,
    };

    const DlopenFn = *const fn ([*:0]const u8, c_int) callconv(.c) ?*anyopaque;
    const DlsymFn = *const fn (?*anyopaque, [*:0]const u8) callconv(.c) ?*anyopaque;
    const DladdrFn = *const fn (?*const anyopaque, *DlInfo) callconv(.c) c_int;
    const GetSlideFn = *const fn (*const anyopaque) callconv(.c) isize;

    var p_dlopen: ?DlopenFn = null;
    var p_dlsym: ?DlsymFn = null;
    var p_dladdr: ?DladdrFn = null;
    var p_get_image_slide: ?GetSlideFn = null;

    pub export fn vodka_darwin_exit(code: usize) callconv(.c) noreturn {
        while (true) {
            switch (arch) {
                .x86_64 => _ = asm volatile ("syscall"
                    : [ret] "={rax}" (-> usize),
                    : [nr] "{rax}" (SYSCALL_CLASS_UNIX | SYS_exit),
                      [a1] "{rdi}" (code),
                    : .{ .rcx = true, .r11 = true, .memory = true }),
                .x86 => _ = asm volatile (
                    \\ pushl %[a1]
                    \\ pushl $0
                    \\ int $0x80
                    \\ addl $8, %%esp
                    : [ret] "={eax}" (-> usize),
                    : [nr] "{eax}" (SYS_exit),
                      [a1] "r" (code),
                    : .{ .memory = true }),
                .aarch64 => _ = asm volatile ("svc #0x80"
                    : [ret] "={x0}" (-> usize),
                    : [nr] "{x16}" (SYS_exit),
                      [a1] "{x0}" (code),
                    : .{ .memory = true }),
                else => unreachable,
            }
        }
    }

    pub fn darwinWrite(fd: isize, buf: [*]const u8, len: usize) isize {
        return switch (arch) {
            .x86_64 => asm volatile (
                \\ syscall
                \\ jnc 1f
                \\ movq $-1, %%rax
                \\1:
                : [ret] "={rax}" (-> isize),
                : [nr] "{rax}" (SYSCALL_CLASS_UNIX | SYS_write),
                  [a1] "{rdi}" (fd),
                  [a2] "{rsi}" (buf),
                  [a3] "{rdx}" (len),
                : .{ .rcx = true, .r11 = true, .memory = true }),
            .x86 => asm volatile (
                \\ pushl %[a3]
                \\ pushl %[a2]
                \\ pushl %[a1]
                \\ pushl $0
                \\ int $0x80
                \\ addl $16, %%esp
                \\ jnc 1f
                \\ movl $-1, %%eax
                \\1:
                : [ret] "={eax}" (-> isize),
                : [nr] "{eax}" (SYS_write),
                  [a1] "r" (fd),
                  [a2] "r" (buf),
                  [a3] "r" (len),
                : .{ .memory = true }),
            .aarch64 => asm volatile (
                \\ svc #0x80
                \\ b.cc 1f
                \\ mov x0, #-1
                \\1:
                : [ret] "={x0}" (-> isize),
                : [nr] "{x16}" (SYS_write),
                  [a1] "{x0}" (fd),
                  [a2] "{x1}" (buf),
                  [a3] "{x2}" (len),
                : .{ .memory = true }),
            else => unreachable,
        };
    }

    pub fn darwinMmap(addr: usize, len: usize, prot: usize, flags: usize, fd: isize, offset: usize) usize {
        return switch (arch) {
            .x86_64 => asm volatile (
                \\ syscall
                \\ jnc 1f
                \\ movq $-1, %%rax
                \\1:
                : [ret] "={rax}" (-> usize),
                : [nr] "{rax}" (SYSCALL_CLASS_UNIX | SYS_mmap),
                  [a1] "{rdi}" (addr),
                  [a2] "{rsi}" (len),
                  [a3] "{rdx}" (prot),
                  [a4] "{r10}" (flags),
                  [a5] "{r8}" (fd),
                  [a6] "{r9}" (offset),
                : .{ .rcx = true, .r11 = true, .memory = true }),
            .x86 => asm volatile (
                \\ pushl $0
                \\ pushl %[a6]
                \\ pushl %[a5]
                \\ pushl %[a4]
                \\ pushl %[a3]
                \\ pushl %[a2]
                \\ pushl %[a1]
                \\ pushl $0
                \\ int $0x80
                \\ addl $32, %%esp
                \\ jnc 1f
                \\ movl $-1, %%eax
                \\1:
                : [ret] "={eax}" (-> usize),
                : [nr] "{eax}" (SYS_mmap),
                  [a1] "r" (addr),
                  [a2] "r" (len),
                  [a3] "r" (prot),
                  [a4] "r" (flags),
                  [a5] "r" (fd),
                  [a6] "r" (offset),
                : .{ .memory = true }),
            .aarch64 => asm volatile (
                \\ svc #0x80
                \\ b.cc 1f
                \\ mov x0, #-1
                \\1:
                : [ret] "={x0}" (-> usize),
                : [nr] "{x16}" (SYS_mmap),
                  [a1] "{x0}" (addr),
                  [a2] "{x1}" (len),
                  [a3] "{x2}" (prot),
                  [a4] "{x3}" (flags),
                  [a5] "{x4}" (fd),
                  [a6] "{x5}" (offset),
                : .{ .memory = true }),
            else => unreachable,
        };
    }

    pub fn darwinMunmap(addr: usize, len: usize) isize {
        return switch (arch) {
            .x86_64 => asm volatile (
                \\ syscall
                \\ jnc 1f
                \\ movq $-1, %%rax
                \\1:
                : [ret] "={rax}" (-> isize),
                : [nr] "{rax}" (SYSCALL_CLASS_UNIX | SYS_munmap),
                  [a1] "{rdi}" (addr),
                  [a2] "{rsi}" (len),
                : .{ .rcx = true, .r11 = true, .memory = true }),
            .x86 => asm volatile (
                \\ pushl %[a2]
                \\ pushl %[a1]
                \\ pushl $0
                \\ int $0x80
                \\ addl $12, %%esp
                \\ jnc 1f
                \\ movl $-1, %%eax
                \\1:
                : [ret] "={eax}" (-> isize),
                : [nr] "{eax}" (SYS_munmap),
                  [a1] "r" (addr),
                  [a2] "r" (len),
                : .{ .memory = true }),
            .aarch64 => asm volatile (
                \\ svc #0x80
                \\ b.cc 1f
                \\ mov x0, #-1
                \\1:
                : [ret] "={x0}" (-> isize),
                : [nr] "{x16}" (SYS_munmap),
                  [a1] "{x0}" (addr),
                  [a2] "{x1}" (len),
                : .{ .memory = true }),
            else => unreachable,
        };
    }

    /// Naked Darwin `start` trampoline invoking `vodka_macho_start` and branching cleanly
    /// between `LC_MAIN` (`main(argc, argv, env, apple)`) and `LC_UNIXTHREAD` (raw entry jump).
    pub export fn start() callconv(.naked) noreturn {
        switch (arch) {
            .x86_64 => asm volatile (
                \\ pushq $0
                \\ movq %%rsp, %%rbp
                \\ andq $-16, %%rsp
                \\ subq $16, %%rsp
                \\ leaq 8(%%rbp), %%rdi
                \\ movq %%rsp, %%rsi
                \\ movq $0, (%%rsi)
                \\ call _vodka_macho_start
                \\ cmpl $0, 0(%%rsp)
                \\ jne 2f
                \\ movq 8(%%rbp), %%rdi
                \\ leaq 16(%%rbp), %%rsi
                \\ leaq 8(%%rsi,%%rdi,8), %%rdx
                \\ movq %%rdx, %%rcx
                \\1:
                \\ movq (%%rcx), %%r8
                \\ addq $8, %%rcx
                \\ orq %%r8, %%r8
                \\ jnz 1b
                \\ addq $16, %%rsp
                \\ call *%%rax
                \\ movq %%rax, %%rdi
                \\ call _vodka_darwin_exit
                \\ hlt
                \\2:
                \\ movq %%rbp, %%rsp
                \\ addq $8, %%rsp
                \\ movq $0, %%rbp
                \\ jmpq *%%rax
            ),
            .x86 => asm volatile (
                \\ pushl $0
                \\ movl %%esp, %%ebp
                \\ andl $-16, %%esp
                \\ subl $16, %%esp
                \\ leal 4(%%ebp), %%eax
                \\ movl %%eax, 0(%%esp)
                \\ leal 8(%%esp), %%eax
                \\ movl %%eax, 4(%%esp)
                \\ movl $0, (%%eax)
                \\ call _vodka_macho_start
                \\ cmpl $0, 8(%%esp)
                \\ jne 2f
                \\ movl 4(%%ebp), %%edi
                \\ leal 8(%%ebp), %%esi
                \\ leal 4(%%esi,%%edi,4), %%edx
                \\ movl %%edx, %%ecx
                \\1:
                \\ movl (%%ecx), %%ebx
                \\ addl $4, %%ecx
                \\ orl %%ebx, %%ebx
                \\ jnz 1b
                \\ movl %%edi, 0(%%esp)
                \\ movl %%esi, 4(%%esp)
                \\ movl %%edx, 8(%%esp)
                \\ movl %%ecx, 12(%%esp)
                \\ call *%%eax
                \\ movl %%eax, 0(%%esp)
                \\ call _vodka_darwin_exit
                \\ hlt
                \\2:
                \\ movl %%ebp, %%esp
                \\ addl $4, %%esp
                \\ movl $0, %%ebp
                \\ jmpl *%%eax
            ),
            .aarch64 => asm volatile (
                \\ mov x29, sp
                \\ sub sp, sp, #16
                \\ str xzr, [sp]
                \\ mov x0, x29
                \\ mov x1, sp
                \\ bl _vodka_macho_start
                \\ mov x19, x0
                \\ ldr w9, [sp]
                \\ cbnz w9, 2f
                \\ ldr x0, [x29]
                \\ add x1, x29, #8
                \\ add x2, x1, x0, lsl #3
                \\ add x2, x2, #8
                \\ mov x3, x2
                \\1:
                \\ ldr x10, [x3], #8
                \\ cbnz x10, 1b
                \\ add sp, sp, #16
                \\ blr x19
                \\ bl _vodka_darwin_exit
                \\ brk #0
                \\2:
                \\ mov sp, x29
                \\ mov x29, #0
                \\ br x19
            ),
            else => @compileError("vodka macho preloader unsupported Darwin CPU architecture"),
        }
    }

    fn writeErr(msg: []const u8) void {
        _ = darwinWrite(2, msg.ptr, msg.len);
    }

    fn fatal(msg: []const u8) noreturn {
        writeErr("vodka-preloader-mac: ");
        writeErr(msg);
        writeErr("\n");
        vodka_darwin_exit(1);
    }

    fn lookupDyld(name: [*:0]const u8) *anyopaque {
        var ptr: ?*anyopaque = null;
        _ = _dyld_func_lookup(name, &ptr);
        return ptr orelse fatal("failed to resolve dyld helper symbol");
    }

    fn mapRegion(info: *const PreloadRange) bool {
        var flags: usize = MAP_PRIVATE | MAP_ANON;
        if (info.addr == 0 or (arch == .x86_64 and info.addr == 0x1000 and info.size == 0x1fffff000)) {
            flags |= MAP_FIXED;
        }
        const ret = darwinMmap(info.addr, info.size, PROT_NONE, flags, -1, 0);
        if (ret == info.addr) return true;
        if (ret != MAP_FAILED) _ = darwinMunmap(ret, info.size);
        return false;
    }

    fn removeRange(idx: usize) void {
        var i = idx;
        while (preload_info[i].size != 0) : (i += 1) {
            preload_info[i] = preload_info[i + 1];
        }
    }

    pub export fn vodka_macho_start(stack: [*]usize, is_unix_thread: *c_int) callconv(.c) usize {
        std.mem.doNotOptimizeAway(&vodka_program_vars);
        const argc = stack[0];
        if (argc < 2) fatal("Usage: vodka-preloader vodka_binary [args]");

        const raw_ptrs: [*]?[*:0]const u8 = @ptrFromInt(@intFromPtr(stack) + @sizeOf(usize));
        var env_idx: usize = argc + 1;
        var vodka_res: ?[*:0]const u8 = null;
        while (raw_ptrs[env_idx]) |env_str| : (env_idx += 1) {
            const vp = "VODKAPRELOADRESERVE=";
            if (util.cStrStartsWith(env_str, vp)) {
                vodka_res = env_str + vp.len;
            }
        }

        p_dlopen = @ptrCast(@alignCast(lookupDyld("__dyld_dlopen")));
        p_dlsym = @ptrCast(@alignCast(lookupDyld("__dyld_dlsym")));
        p_dladdr = @ptrCast(@alignCast(lookupDyld("__dyld_dladdr")));
        p_get_image_slide = @ptrCast(@alignCast(lookupDyld("__dyld_get_image_slide")));

        if (vodka_res) |res_str| {
            const parsed = parseReserveRange(res_str, page_mask) catch fatal("invalid VODKAPRELOADRESERVE range");
            if (parsed) |r| {
                const self_hdr_bytes: [*]const u8 = @ptrCast(&_mh_execute_header);
                const self_size = @sizeOf(@TypeOf(_mh_execute_header)) + _mh_execute_header.sizeofcmds;
                const self_slide: i64 = @intCast(p_get_image_slide.?(@ptrCast(&_mh_execute_header)));
                if (!overlapsMachoSegments(self_hdr_bytes[0..self_size], self_slide, r.start, r.end)) {
                    var i: usize = 0;
                    while (preload_info[i].size != 0) : (i += 1) {}
                    if (i + 1 < preload_info.len) {
                        preload_info[i] = .{ .addr = r.start, .size = r.end - r.start };
                    }
                }
            }
        }

        var i: usize = 0;
        while (preload_info[i].size != 0) {
            if (!mapRegion(&preload_info[i])) {
                removeRange(i);
                continue;
            }
            i += 1;
        }

        const target_bin = raw_ptrs[1] orelse fatal("missing target binary argument");
        const mod = p_dlopen.?(target_bin, RTLD_NOW) orelse fatal("could not load target Mach-O binary");

        const v_sym = p_dlsym.?(mod, "vodka_main_preload_info");
        if (v_sym) |ptr| {
            const dst: *[*]const PreloadRange = @ptrCast(@alignCast(ptr));
            dst.* = &preload_info;
        }

        const anchor = v_sym orelse fatal("vodka_main_preload_info symbol not found in target binary");
        var info: DlInfo = .{};
        if (p_dladdr.?(anchor, &info) == 0 or info.dli_fbase == null) {
            fatal("could not resolve target Mach-O header");
        }

        const mh_ptr: [*]const u8 = @ptrCast(info.dli_fbase.?);
        const mh_hdr = parseMachHeader(mh_ptr[0..@sizeOf(MachHeader64)]) orelse fatal("invalid Mach-O header");
        const mh_span = mh_ptr[0 .. mh_hdr.cmds_offset + mh_hdr.sizeofcmds];
        const slide: i64 = @intCast(p_get_image_slide.?(info.dli_fbase.?));

        const ep = findEntryPoint(mh_span, slide) orelse fatal("could not locate Mach-O entry point");
        is_unix_thread.* = if (ep.is_unix_thread) 1 else 0;
        const entry_addr: usize = if (ep.is_unix_thread)
            @intCast(ep.entry)
        else
            @intFromPtr(mh_ptr) +% @as(usize, @intCast(ep.entry));

        // Fix up stack (strip argv[0], install dummy env sentinel) and populate ProgramVars.
        fixupDarwinStack(stack[0 .. argc + 3]);

        const new_argc: c_int = @intCast(stack[0]);
        const new_argv: [*]?[*:0]const u8 = @ptrFromInt(@intFromPtr(stack) + @sizeOf(usize));
        const new_env: [*]?[*:0]const u8 = @ptrFromInt(@intFromPtr(stack) + (@as(usize, @intCast(new_argc)) + 2) * @sizeOf(usize));

        if (p_dlsym.?(mod, "NXArgc")) |p| {
            const dst: *c_int = @ptrCast(@alignCast(p));
            dst.* = new_argc;
        }
        if (p_dlsym.?(mod, "NXArgv")) |p| {
            const dst: *?[*]?[*:0]const u8 = @ptrCast(@alignCast(p));
            dst.* = new_argv;
        }
        if (p_dlsym.?(mod, "environ")) |p| {
            const dst: *?[*]?[*:0]const u8 = @ptrCast(@alignCast(p));
            dst.* = new_env;
        }
        NXArgc = new_argc;
        NXArgv = new_argv;
        environ = new_env;

        return entry_addr;
    }
} else struct {};

comptime {
    if (builtin.os.tag == .macos and !builtin.is_test) {
        _ = &darwin.start;
        _ = &darwin.vodka_macho_start;
        _ = &darwin.vodka_darwin_exit;
        _ = &darwin.vodka_program_vars;
    }
}

// ============================================================================
// Unit Tests (runnable on Linux host and macOS)
// ============================================================================

fn appendStruct(list: *std.ArrayList(u8), allocator: std.mem.Allocator, val: anytype) !void {
    try list.appendSlice(allocator, std.mem.asBytes(&val));
}

fn makeSegName(name: []const u8) [16]u8 {
    var out: [16]u8 = @splat(0);
    const n = @min(name.len, 16);
    @memcpy(out[0..n], name[0..n]);
    return out;
}

test "defaultPreloadRanges provides macOS Win32 reservation tables for x86_64, i386, aarch64" {
    const r64 = defaultPreloadRanges(.x86_64);
    try std.testing.expectEqual(@as(usize, 0x000000001000), r64[0].addr);
    try std.testing.expectEqual(@as(usize, 0x1fffff000), r64[0].size);
    try std.testing.expectEqual(@as(usize, 0x7ff000000000), r64[1].addr);
    try std.testing.expectEqual(@as(usize, 0), r64[r64.len - 1].size);

    const r32 = defaultPreloadRanges(.x86);
    try std.testing.expectEqual(@as(usize, 0x00000000), r32[0].addr);
    try std.testing.expectEqual(@as(usize, 0x00001000), r32[0].size);
    try std.testing.expectEqual(@as(usize, 0x00010000), r32[2].addr);
    try std.testing.expectEqual(@as(usize, 0x00100000), r32[2].size);

    const rarm = defaultPreloadRanges(.aarch64);
    try std.testing.expectEqual(@as(usize, 0x000000010000), rarm[0].addr);
    try std.testing.expectEqual(@as(usize, 0x7ff000000000), rarm[3].addr);
}

test "findEntryPoint parses 64-bit Mach-O LC_MAIN and prefers it over LC_UNIXTHREAD" {
    const allocator = std.testing.allocator;
    var buf: std.ArrayList(u8) = .empty;
    defer buf.deinit(allocator);

    const ep_cmd = EntryPointCommand{
        .cmd = LC_MAIN,
        .cmdsize = @sizeOf(EntryPointCommand),
        .entryoff = 0x4320,
        .stacksize = 0x800000,
    };
    const ut_cmd = UnixThreadCommand{
        .cmd = LC_UNIXTHREAD,
        .cmdsize = @sizeOf(UnixThreadCommand) + @sizeOf(X86ThreadState64),
        .flavor = X86_THREAD_STATE64,
        .count = @sizeOf(X86ThreadState64) / 4,
    };
    const state64 = X86ThreadState64{ .rip = 0x100001000 };

    const hdr = MachHeader64{
        .magic = MH_MAGIC_64,
        .cputype = CPU_TYPE_X86_64,
        .cpusubtype = 3,
        .filetype = 2,
        .ncmds = 2,
        .sizeofcmds = ut_cmd.cmdsize + ep_cmd.cmdsize,
        .flags = 0,
        .reserved = 0,
    };
    try appendStruct(&buf, allocator, hdr);
    try appendStruct(&buf, allocator, ut_cmd);
    try appendStruct(&buf, allocator, state64);
    try appendStruct(&buf, allocator, ep_cmd);

    const res = findEntryPoint(buf.items, 0x20000).?;
    try std.testing.expect(!res.is_unix_thread);
    try std.testing.expectEqual(@as(u64, 0x4320), res.entry);
    try std.testing.expectEqual(@as(u64, 0x800000), res.stack_size);
}

test "findEntryPoint parses LC_UNIXTHREAD for x86_64, i386, and aarch64 with ASLR slide" {
    const allocator = std.testing.allocator;

    // 1. x86_64 LC_UNIXTHREAD
    {
        var buf: std.ArrayList(u8) = .empty;
        defer buf.deinit(allocator);
        const ut = UnixThreadCommand{
            .cmd = LC_UNIXTHREAD,
            .cmdsize = @sizeOf(UnixThreadCommand) + @sizeOf(X86ThreadState64),
            .flavor = X86_THREAD_STATE64,
            .count = @sizeOf(X86ThreadState64) / 4,
        };
        const hdr = MachHeader64{
            .magic = MH_MAGIC_64,
            .cputype = CPU_TYPE_X86_64,
            .cpusubtype = 3,
            .filetype = 2,
            .ncmds = 1,
            .sizeofcmds = ut.cmdsize,
            .flags = 0,
            .reserved = 0,
        };
        try appendStruct(&buf, allocator, hdr);
        try appendStruct(&buf, allocator, ut);
        try appendStruct(&buf, allocator, X86ThreadState64{ .rip = 0x100004000 });

        const res = findEntryPoint(buf.items, 0x00100000).?;
        try std.testing.expect(res.is_unix_thread);
        try std.testing.expectEqual(@as(u64, 0x100104000), res.entry);
    }

    // 2. i386 32-bit Mach-O LC_UNIXTHREAD
    {
        var buf: std.ArrayList(u8) = .empty;
        defer buf.deinit(allocator);
        const ut = UnixThreadCommand{
            .cmd = LC_UNIXTHREAD,
            .cmdsize = @sizeOf(UnixThreadCommand) + @sizeOf(I386ThreadState),
            .flavor = X86_THREAD_STATE32,
            .count = @sizeOf(I386ThreadState) / 4,
        };
        const hdr = MachHeader32{
            .magic = MH_MAGIC,
            .cputype = CPU_TYPE_X86,
            .cpusubtype = 3,
            .filetype = 2,
            .ncmds = 1,
            .sizeofcmds = ut.cmdsize,
            .flags = 0,
        };
        try appendStruct(&buf, allocator, hdr);
        try appendStruct(&buf, allocator, ut);
        try appendStruct(&buf, allocator, I386ThreadState{ .eip = 0x00002000 });

        const res = findEntryPoint(buf.items, 0x5000).?;
        try std.testing.expect(res.is_unix_thread);
        try std.testing.expectEqual(@as(u64, 0x00007000), res.entry);
    }

    // 3. aarch64 64-bit Mach-O LC_UNIXTHREAD
    {
        var buf: std.ArrayList(u8) = .empty;
        defer buf.deinit(allocator);
        const ut = UnixThreadCommand{
            .cmd = LC_UNIXTHREAD,
            .cmdsize = @sizeOf(UnixThreadCommand) + @sizeOf(ArmThreadState64),
            .flavor = ARM_THREAD_STATE64,
            .count = @sizeOf(ArmThreadState64) / 4,
        };
        const hdr = MachHeader64{
            .magic = MH_MAGIC_64,
            .cputype = CPU_TYPE_ARM64,
            .cpusubtype = 0,
            .filetype = 2,
            .ncmds = 1,
            .sizeofcmds = ut.cmdsize,
            .flags = 0,
            .reserved = 0,
        };
        try appendStruct(&buf, allocator, hdr);
        try appendStruct(&buf, allocator, ut);
        try appendStruct(&buf, allocator, ArmThreadState64{ .pc = 0x100008000 });

        const res = findEntryPoint(buf.items, -0x4000).?;
        try std.testing.expect(res.is_unix_thread);
        try std.testing.expectEqual(@as(u64, 0x100004000), res.entry);
    }
}

test "overlapsMachoSegments detects real segments and skips VODKA_RESERVE" {
    const allocator = std.testing.allocator;

    // 64-bit Mach-O image with VODKA_RESERVE and __TEXT
    {
        var buf: std.ArrayList(u8) = .empty;
        defer buf.deinit(allocator);

        const seg_vodka = SegmentCommand64{
            .cmd = LC_SEGMENT_64,
            .cmdsize = @sizeOf(SegmentCommand64),
            .segname = makeSegName("VODKA_RESERVE"),
            .vmaddr = 0x00001000,
            .vmsize = 0x1fffff000,
            .fileoff = 0,
            .filesize = 0,
            .maxprot = 0,
            .initprot = 0,
            .nsects = 0,
            .flags = 0,
        };
        const seg_text = SegmentCommand64{
            .cmd = LC_SEGMENT_64,
            .cmdsize = @sizeOf(SegmentCommand64),
            .segname = makeSegName("__TEXT"),
            .vmaddr = 0x7ff100000000,
            .vmsize = 0x20000,
            .fileoff = 0,
            .filesize = 0x20000,
            .maxprot = 7,
            .initprot = 5,
            .nsects = 0,
            .flags = 0,
        };
        const hdr = MachHeader64{
            .magic = MH_MAGIC_64,
            .cputype = CPU_TYPE_X86_64,
            .cpusubtype = 3,
            .filetype = 2,
            .ncmds = 2,
            .sizeofcmds = seg_vodka.cmdsize + seg_text.cmdsize,
            .flags = 0,
            .reserved = 0,
        };
        try appendStruct(&buf, allocator, hdr);
        try appendStruct(&buf, allocator, seg_vodka);
        try appendStruct(&buf, allocator, seg_text);

        // Ranges inside VODKA_RESERVE must NOT report overlap
        try std.testing.expect(!overlapsMachoSegments(buf.items, 0, 0x00400000, 0x00800000));

        // Range overlapping slid __TEXT (0x7ff100010000..0x7ff100030000) MUST report overlap
        try std.testing.expect(overlapsMachoSegments(buf.items, 0x10000, 0x7ff100015000, 0x7ff100025000));
        // Non-overlapping range above __TEXT
        try std.testing.expect(!overlapsMachoSegments(buf.items, 0x10000, 0x7ff100040000, 0x7ff100050000));
    }

    // 32-bit Mach-O image
    {
        var buf: std.ArrayList(u8) = .empty;
        defer buf.deinit(allocator);

        const seg_data = SegmentCommand32{
            .cmd = LC_SEGMENT,
            .cmdsize = @sizeOf(SegmentCommand32),
            .segname = makeSegName("__DATA"),
            .vmaddr = 0x7d400000,
            .vmsize = 0x10000,
            .fileoff = 0,
            .filesize = 0x10000,
            .maxprot = 3,
            .initprot = 3,
            .nsects = 0,
            .flags = 0,
        };
        const hdr = MachHeader32{
            .magic = MH_MAGIC,
            .cputype = CPU_TYPE_X86,
            .cpusubtype = 3,
            .filetype = 2,
            .ncmds = 1,
            .sizeofcmds = seg_data.cmdsize,
            .flags = 0,
        };
        try appendStruct(&buf, allocator, hdr);
        try appendStruct(&buf, allocator, seg_data);

        try std.testing.expect(overlapsMachoSegments(buf.items, 0, 0x7d3f0000, 0x7d401000));
        try std.testing.expect(!overlapsMachoSegments(buf.items, 0, 0x7d500000, 0x7d600000));
    }
}

test "parseReserveRange handles VODKAPRELOADRESERVE hex ranges, zero, and syntax errors" {
    const mask: usize = 4096 - 1;
    const range = (try parseReserveRange("140000000-140012345", mask)).?;
    try std.testing.expectEqual(@as(usize, 0x140000000), range.start);
    try std.testing.expectEqual(@as(usize, 0x140013000), range.end);

    try std.testing.expect((try parseReserveRange("0", mask)) == null);
    try std.testing.expectError(error.InvalidSyntax, parseReserveRange("bad-range", mask));
}

test "fixupDarwinStack shifts argc/argv and preserves original environ via dummy sentinel" {
    const arg0: [:0]const u8 = "vodka-preloader";
    const arg1: [:0]const u8 = "vodka-loader";
    const arg2: [:0]const u8 = "game.exe";
    const env0: [:0]const u8 = "VODKAPREFIX=/tmp/pfx";
    const env1: [:0]const u8 = "PATH=/usr/bin";

    var stack = [_]usize{
        3, // argc
        @intFromPtr(arg0.ptr),
        @intFromPtr(arg1.ptr),
        @intFromPtr(arg2.ptr),
        0, // argv NULL terminator
        @intFromPtr(env0.ptr),
        @intFromPtr(env1.ptr),
        0, // envp NULL terminator
    };

    fixupDarwinStack(&stack);

    try std.testing.expectEqual(@as(usize, 2), stack[0]);
    try std.testing.expectEqual(@intFromPtr(arg1.ptr), stack[1]);
    try std.testing.expectEqual(@intFromPtr(arg2.ptr), stack[2]);
    try std.testing.expectEqual(@as(usize, 0), stack[3]);
    try std.testing.expectEqual(@intFromPtr(darwin_dummy_env.ptr), stack[4]);
    // Original env0 and env1 stay untouched at stack[5] and stack[6] for _NSGetEnviron().
    try std.testing.expectEqual(@intFromPtr(env0.ptr), stack[5]);
    try std.testing.expectEqual(@intFromPtr(env1.ptr), stack[6]);
    try std.testing.expectEqual(@as(usize, 0), stack[7]);
}
