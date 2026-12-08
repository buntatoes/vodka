// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka freestanding ELF preloader (zero-libc Zig + inline assembly).
// Drop-in replacement for loader/preloader.c across x86_64, i386, and aarch64 Linux.
//
// Reserves Win32 virtual address space ranges before ld.so runs, maps the target
// ELF loader binary and its PT_INTERP dynamic linker, exposes GDB _r_debug hooks,
// injects vodka_r_debug and vodka_main_preload_info via DT_GNU_HASH/DT_HASH,
// rewrites the ELF auxiliary vector, shifts argv, and hands control cleanly to ld-linux.
// vector, shifts argv, and jumps cleanly to ld.so.

const builtin = @import("builtin");
const std = @import("std");
const util = @import("elf_util.zig");

// Freestanding zero-libc panic handler: traps directly without pulling in std.debug/unwind.
pub const panic = std.debug.no_panic;

const arch = builtin.cpu.arch;
const is_64bit = @sizeOf(usize) == 8;

const PT_LOAD: u32 = 1;
const PT_DYNAMIC: u32 = 2;
const PT_INTERP: u32 = 3;
const PT_PHDR: u32 = 6;

const PF_X: u32 = 1;
const PF_W: u32 = 2;
const PF_R: u32 = 4;

const ET_DYN: u16 = 3;
const EM_386: u16 = 3;
const EM_X86_64: u16 = 62;
const EM_AARCH64: u16 = 183;

const DT_NULL: isize = 0;
const DT_HASH: isize = 4;
const DT_STRTAB: isize = 5;
const DT_SYMTAB: isize = 6;
const DT_RELA: isize = 7;
const DT_RELASZ: isize = 8;
const DT_RELAENT: isize = 9;
const DT_DEBUG: isize = 21;
const DT_GNU_HASH: isize = 0x6ffffef5;

const R_X86_64_RELATIVE: usize = 8;
const R_AARCH64_RELATIVE: usize = 1027;

const ElfRela = extern struct {
    r_offset: usize,
    r_info: usize,
    r_addend: isize,
};

const STB_GLOBAL: u4 = 1;
const STT_OBJECT: u4 = 1;

const ElfEhdr = extern struct {
    e_ident: [16]u8,
    e_type: u16,
    e_machine: u16,
    e_version: u32,
    e_entry: usize,
    e_phoff: usize,
    e_shoff: usize,
    e_flags: u32,
    e_ehsize: u16,
    e_phentsize: u16,
    e_phnum: u16,
    e_shentsize: u16,
    e_shnum: u16,
    e_shstrndx: u16,
};

const ElfPhdr = if (is_64bit) extern struct {
    p_type: u32,
    p_flags: u32,
    p_offset: u64,
    p_vaddr: u64,
    p_paddr: u64,
    p_filesz: u64,
    p_memsz: u64,
    p_align: u64,
} else extern struct {
    p_type: u32,
    p_offset: u32,
    p_vaddr: u32,
    p_paddr: u32,
    p_filesz: u32,
    p_memsz: u32,
    p_flags: u32,
    p_align: u32,
};

const ElfDyn = extern struct {
    d_tag: isize,
    d_val: usize,
};

const ElfSym = if (is_64bit) extern struct {
    st_name: u32,
    st_info: u8,
    st_other: u8,
    st_shndx: u16,
    st_value: u64,
    st_size: u64,

    pub inline fn stBind(self: @This()) u4 {
        return @truncate(self.st_info >> 4);
    }
    pub inline fn stType(self: @This()) u4 {
        return @truncate(self.st_info & 0xf);
    }
} else extern struct {
    st_name: u32,
    st_value: u32,
    st_size: u32,
    st_info: u8,
    st_other: u8,
    st_shndx: u16,

    pub inline fn stBind(self: @This()) u4 {
        return @truncate(self.st_info >> 4);
    }
    pub inline fn stType(self: @This()) u4 {
        return @truncate(self.st_info & 0xf);
    }
};

const ElfAddr = usize;

const PROT_NONE: usize = 0x0;
const PROT_READ: usize = 0x1;
const PROT_WRITE: usize = 0x2;
const PROT_EXEC: usize = 0x4;

const MAP_PRIVATE: usize = 0x02;
const MAP_FIXED: usize = 0x10;
const MAP_ANONYMOUS: usize = 0x20;
const MAP_NORESERVE: usize = 0x4000;

const O_RDONLY: usize = 0;
const AT_FDCWD: isize = -100;
const PR_SET_NAME: usize = 15;

const AT_NULL: usize = 0;
const AT_PHDR: usize = 3;
const AT_PHENT: usize = 4;
const AT_PHNUM: usize = 5;
const AT_PAGESZ: usize = 6;
const AT_BASE: usize = 7;
const AT_FLAGS: usize = 8;
const AT_ENTRY: usize = 9;
const AT_SYSINFO: usize = 32;
const AT_SYSINFO_EHDR: usize = 33;

const VodkaPreloadInfo = extern struct {
    addr: usize,
    size: usize,
};

const LinkMap = struct {
    l_addr: usize = 0,
    l_ld: usize = 0,
    l_phdr: usize = 0,
    l_entry: usize = 0,
    l_ldnum: usize = 0,
    l_phnum: u16 = 0,
    l_map_start: usize = 0,
    l_map_end: usize = 0,
    l_interp: usize = 0,
};

const Auxv = extern struct {
    a_type: usize,
    a_val: usize,
};

const RDebug = extern struct {
    r_version: c_int = 0,
    r_map: ?*anyopaque = null,
    r_brk: usize = 0,
    r_state: c_int = 0,
    r_ldbase: usize = 0,
};

const RDebugExtended = extern struct {
    base: RDebug = .{},
    r_next: ?*RDebugExtended = null,
};

// GDB integration symbols (must have default visibility).
pub export fn _r_debug_state() callconv(.c) void {}
pub export var _r_debug: RDebugExtended = .{};

// Use integer addresses so zero ELF relocations are generated for static-PIE.
var preload_info = switch (arch) {
    .x86, .arm => [_]VodkaPreloadInfo{
        .{ .addr = 0x00000000, .size = 0x00010000 }, // low 64k
        .{ .addr = 0x00010000, .size = 0x00100000 }, // DOS area
        .{ .addr = 0x00110000, .size = 0x67ef0000 }, // low memory area
        .{ .addr = 0x7f000000, .size = 0x03000000 }, // top-down + shared user data + virtual heap
        .{ .addr = 0, .size = 0 }, // VODKAPRELOADRESERVE slot
        .{ .addr = 0, .size = 0 }, // sentinel
    },
    else => [_]VodkaPreloadInfo{
        .{ .addr = 0x000000010000, .size = 0x00100000 }, // DOS area
        .{ .addr = 0x000000110000, .size = 0x67ef0000 }, // low memory area
        .{ .addr = 0x00007f000000, .size = 0x00ff0000 }, // 32-bit top-down + shared user data
        .{ .addr = 0x7ffffe000000, .size = 0x01ff0000 }, // top-down allocations + virtual heap
        .{ .addr = 0, .size = 0 }, // VODKAPRELOADRESERVE slot
        .{ .addr = 0, .size = 0 }, // sentinel
    },
};

var page_size: usize = 4096;
var page_mask: usize = 4095;
var preloader_start: usize = 0;
var preloader_end: usize = 0;

// Temporary TLS scratch buffer installed before calling wld_start.
pub export var vodka_thread_data: [256]usize align(16) = @splat(0);

const UserDesc = extern struct {
    entry_number: u32,
    base_addr: u32,
    limit: u32,
    flags: u32,
};

// Flags: seg_32bit=1, contents=0, read_exec_only=0, limit_in_pages=1, seg_not_present=0, usable=1
pub export var vodka_thread_ldt: UserDesc = .{
    .entry_number = 0xffffffff,
    .base_addr = 0,
    .limit = 0xfffff,
    .flags = 1 | (1 << 4) | (1 << 6),
};

// ============================================================================
// Architecture-specific naked _start entry point and raw Linux syscalls
// ============================================================================

pub export fn _start() callconv(.naked) noreturn {
    switch (arch) {
        .x86_64 => asm volatile (
            \\ .cfi_undefined %%rip
            \\ movq %%rsp, %%rax
            \\ leaq -144(%%rsp), %%rsp
            \\ movq %%rax, (%%rsp)
            \\ leaq vodka_thread_data(%%rip), %%rsi
            \\ movq $0x1002, %%rdi
            \\ movq $158, %%rax
            \\ syscall
            \\ movq %%rsp, %%rdi
            \\ call wld_start
            \\ movq (%%rsp), %%rsp
            \\ pushq %%rax
            \\ xorq %%rax, %%rax
            \\ xorq %%rcx, %%rcx
            \\ xorq %%rdx, %%rdx
            \\ xorq %%rsi, %%rsi
            \\ xorq %%rdi, %%rdi
            \\ xorq %%r8, %%r8
            \\ xorq %%r9, %%r9
            \\ xorq %%r10, %%r10
            \\ xorq %%r11, %%r11
            \\ ret
        ),
        .x86 => asm volatile (
            \\ .cfi_undefined %%eip
            \\ movl $vodka_thread_data, %%eax
            \\ movl $vodka_thread_ldt, %%ebx
            \\ movl %%eax, 4(%%ebx)
            \\ movl $243, %%eax
            \\ int $0x80
            \\ orl %%eax, %%eax
            \\ jl 1f
            \\ movl (%%ebx), %%eax
            \\ shl $3, %%eax
            \\ orl $3, %%eax
            \\ mov %%ax, %%gs
            \\ mov %%ax, %%fs
            \\1:
            \\ movl %%esp, %%eax
            \\ leal -136(%%esp), %%esp
            \\ pushl %%eax
            \\ pushl %%esp
            \\ call wld_start
            \\ popl %%ecx
            \\ popl %%esp
            \\ push %%eax
            \\ xor %%eax, %%eax
            \\ xor %%ecx, %%ecx
            \\ xor %%edx, %%edx
            \\ mov %%ax, %%gs
            \\ ret
        ),
        .aarch64 => asm volatile (
            \\ mov x0, sp
            \\ sub sp, sp, #144
            \\ str x0, [sp]
            \\ adrp x0, vodka_thread_data
            \\ add x0, x0, :lo12:vodka_thread_data
            \\ msr tpidr_el0, x0
            \\ mov x0, sp
            \\ bl wld_start
            \\ ldr x1, [sp]
            \\ mov sp, x1
            \\ mov x30, x0
            \\ mov x0, #0
            \\ mov x1, #0
            \\ mov x2, #0
            \\ mov x3, #0
            \\ mov x4, #0
            \\ mov x5, #0
            \\ mov x6, #0
            \\ mov x7, #0
            \\ mov x8, #0
            \\ mov x9, #0
            \\ mov x10, #0
            \\ mov x11, #0
            \\ mov x12, #0
            \\ mov x13, #0
            \\ mov x14, #0
            \\ mov x15, #0
            \\ mov x16, #0
            \\ mov x17, #0
            \\ mov x18, #0
            \\ ret
        ),
        else => @compileError("vodka-preloader unsupported CPU architecture"),
    }
}

fn isSyscallError(ret: usize) bool {
    return ret >= @as(usize, @bitCast(@as(isize, -4095)));
}

inline fn syscall1(nr: usize, a1: usize) usize {
    return switch (arch) {
        .x86_64 => asm volatile ("syscall"
            : [ret] "={rax}" (-> usize),
            : [nr] "{rax}" (nr),
              [a1] "{rdi}" (a1),
            : .{ .rcx = true, .r11 = true, .memory = true }),
        .x86 => asm volatile (
            \\ pushl %%ebx
            \\ movl %[a1], %%ebx
            \\ int $0x80
            \\ popl %%ebx
            : [ret] "={eax}" (-> usize),
            : [nr] "{eax}" (nr),
              [a1] "r" (a1),
            : .{ .memory = true }),
        .aarch64 => asm volatile ("svc #0"
            : [ret] "={x0}" (-> usize),
            : [nr] "{x8}" (nr),
              [a1] "{x0}" (a1),
            : .{ .memory = true }),
        else => unreachable,
    };
}

inline fn syscall2(nr: usize, a1: usize, a2: usize) usize {
    return switch (arch) {
        .x86_64 => asm volatile ("syscall"
            : [ret] "={rax}" (-> usize),
            : [nr] "{rax}" (nr),
              [a1] "{rdi}" (a1),
              [a2] "{rsi}" (a2),
            : .{ .rcx = true, .r11 = true, .memory = true }),
        .x86 => asm volatile (
            \\ pushl %%ebx
            \\ movl %[a1], %%ebx
            \\ int $0x80
            \\ popl %%ebx
            : [ret] "={eax}" (-> usize),
            : [nr] "{eax}" (nr),
              [a1] "r" (a1),
              [a2] "{ecx}" (a2),
            : .{ .memory = true }),
        .aarch64 => asm volatile ("svc #0"
            : [ret] "={x0}" (-> usize),
            : [nr] "{x8}" (nr),
              [a1] "{x0}" (a1),
              [a2] "{x1}" (a2),
            : .{ .memory = true }),
        else => unreachable,
    };
}

inline fn syscall3(nr: usize, a1: usize, a2: usize, a3: usize) usize {
    return switch (arch) {
        .x86_64 => asm volatile ("syscall"
            : [ret] "={rax}" (-> usize),
            : [nr] "{rax}" (nr),
              [a1] "{rdi}" (a1),
              [a2] "{rsi}" (a2),
              [a3] "{rdx}" (a3),
            : .{ .rcx = true, .r11 = true, .memory = true }),
        .x86 => asm volatile (
            \\ pushl %%ebx
            \\ movl %[a1], %%ebx
            \\ int $0x80
            \\ popl %%ebx
            : [ret] "={eax}" (-> usize),
            : [nr] "{eax}" (nr),
              [a1] "r" (a1),
              [a2] "{ecx}" (a2),
              [a3] "{edx}" (a3),
            : .{ .memory = true }),
        .aarch64 => asm volatile ("svc #0"
            : [ret] "={x0}" (-> usize),
            : [nr] "{x8}" (nr),
              [a1] "{x0}" (a1),
              [a2] "{x1}" (a2),
              [a3] "{x2}" (a3),
            : .{ .memory = true }),
        else => unreachable,
    };
}

inline fn syscall6(nr: usize, a1: usize, a2: usize, a3: usize, a4: usize, a5: usize, a6: usize) usize {
    return switch (arch) {
        .x86_64 => asm volatile ("syscall"
            : [ret] "={rax}" (-> usize),
            : [nr] "{rax}" (nr),
              [a1] "{rdi}" (a1),
              [a2] "{rsi}" (a2),
              [a3] "{rdx}" (a3),
              [a4] "{r10}" (a4),
              [a5] "{r8}" (a5),
              [a6] "{r9}" (a6),
            : .{ .rcx = true, .r11 = true, .memory = true }),
        .x86 => blk: {
            const args = [7]u32{
                @intCast(a1),
                @intCast(a2),
                @intCast(a3),
                @intCast(a4),
                @intCast(a5),
                @intCast(a6),
                @intCast(nr),
            };
            break :blk asm volatile (
                \\ pushl %%ebp
                \\ pushl %%ebx
                \\ movl 0(%%eax), %%ebx
                \\ movl 4(%%eax), %%ecx
                \\ movl 8(%%eax), %%edx
                \\ movl 12(%%eax), %%esi
                \\ movl 16(%%eax), %%edi
                \\ movl 20(%%eax), %%ebp
                \\ movl 24(%%eax), %%eax
                \\ int $0x80
                \\ popl %%ebx
                \\ popl %%ebp
                : [ret] "={eax}" (-> usize),
                : [ptr] "{eax}" (&args),
                : .{ .ecx = true, .edx = true, .esi = true, .edi = true, .memory = true }
            );
        },
        .aarch64 => asm volatile ("svc #0"
            : [ret] "={x0}" (-> usize),
            : [nr] "{x8}" (nr),
              [a1] "{x0}" (a1),
              [a2] "{x1}" (a2),
              [a3] "{x2}" (a3),
              [a4] "{x3}" (a4),
              [a5] "{x4}" (a5),
              [a6] "{x5}" (a6),
            : .{ .memory = true }),
        else => unreachable,
    };
}

fn wldExit(code: usize) noreturn {
    const nr: usize = switch (arch) {
        .x86_64 => 60, // SYS_exit
        .x86 => 1, // SYS_exit
        .aarch64 => 93, // SYS_exit
        else => unreachable,
    };
    while (true) {
        _ = syscall1(nr, code);
    }
}

fn wldRead(fd: isize, buf: [*]u8, len: usize) isize {
    const nr: usize = switch (arch) {
        .x86_64 => 0,
        .x86 => 3,
        .aarch64 => 63,
        else => unreachable,
    };
    const r = syscall3(nr, @bitCast(fd), @intFromPtr(buf), len);
    return if (isSyscallError(r)) -1 else @bitCast(r);
}

fn wldWrite(fd: isize, buf: [*]const u8, len: usize) isize {
    const nr: usize = switch (arch) {
        .x86_64 => 1,
        .x86 => 4,
        .aarch64 => 64,
        else => unreachable,
    };
    const r = syscall3(nr, @bitCast(fd), @intFromPtr(buf), len);
    return if (isSyscallError(r)) -1 else @bitCast(r);
}

fn wldOpen(name: [*:0]const u8, flags: usize) isize {
    const r = switch (arch) {
        .x86_64 => syscall2(2, @intFromPtr(name), flags), // SYS_open
        .x86 => syscall2(5, @intFromPtr(name), flags), // SYS_open
        .aarch64 => syscall3(56, @bitCast(AT_FDCWD), @intFromPtr(name), flags), // SYS_openat
        else => unreachable,
    };
    return if (isSyscallError(r)) -1 else @bitCast(r);
}

fn wldClose(fd: isize) isize {
    const nr: usize = switch (arch) {
        .x86_64 => 3,
        .x86 => 6,
        .aarch64 => 57,
        else => unreachable,
    };
    const r = syscall1(nr, @bitCast(fd));
    return if (isSyscallError(r)) -1 else @bitCast(r);
}

const MAP_FAILED: usize = std.math.maxInt(usize);

fn wldMmap(start: usize, len: usize, prot: usize, flags: usize, fd: isize, offset: usize) usize {
    const r = switch (arch) {
        .x86_64 => syscall6(9, start, len, prot, flags, @bitCast(fd), offset), // SYS_mmap
        .x86 => syscall6(192, start, len, prot, flags, @bitCast(fd), offset >> 12), // SYS_mmap2
        .aarch64 => syscall6(222, start, len, prot, flags, @bitCast(fd), offset), // SYS_mmap
        else => unreachable,
    };
    return if (isSyscallError(r)) MAP_FAILED else r;
}

fn wldMprotect(addr: usize, len: usize, prot: usize) isize {
    const nr: usize = switch (arch) {
        .x86_64 => 10,
        .x86 => 125,
        .aarch64 => 226,
        else => unreachable,
    };
    const r = syscall3(nr, addr, len, prot);
    return if (isSyscallError(r)) -1 else @bitCast(r);
}

fn wldPrctl(code: usize, arg: usize) isize {
    const nr: usize = switch (arch) {
        .x86_64 => 157,
        .x86 => 172,
        .aarch64 => 167,
        else => unreachable,
    };
    const r = syscall2(nr, code, arg);
    return if (isSyscallError(r)) -1 else @bitCast(r);
}

// ============================================================================
// Minimal zero-libc stderr diagnostics and memory helpers
// ============================================================================

fn writeErr(s: []const u8) void {
    _ = wldWrite(2, s.ptr, s.len);
}

fn writeErrZ(s: [*:0]const u8) void {
    _ = wldWrite(2, s, util.cStrLen(s));
}

fn writeErrHex(val: usize) void {
    const hex = "0123456789abcdef";
    var buf: [@sizeOf(usize) * 2]u8 = undefined;
    var i: usize = buf.len;
    var v = val;
    while (i > 0) {
        i -= 1;
        buf[i] = hex[v & 0xf];
        v >>= 4;
    }
    writeErr(&buf);
}

fn fatal(msg: []const u8) noreturn {
    writeErr("vodka-preloader: ");
    writeErr(msg);
    writeErr("\n");
    wldExit(1);
}

fn fatalWithName(name: [*:0]const u8, msg: []const u8) noreturn {
    writeErrZ(name);
    writeErr(": ");
    writeErr(msg);
    writeErr("\n");
    wldExit(1);
}

fn zeroBytes(ptr: usize, len: usize) void {
    const dst: [*]volatile u8 = @ptrFromInt(ptr);
    for (0..len) |i| {
        dst[i] = 0;
    }
}

// ============================================================================
// ELF auxiliary vector helpers
// ============================================================================

fn getAuxiliary(av: [*]Auxv, kind: usize, default_val: usize) usize {
    var i: usize = 0;
    while (av[i].a_type != AT_NULL) : (i += 1) {
        if (av[i].a_type == kind) return av[i].a_val;
    }
    return default_val;
}

fn setAuxiliaryValues(
    av_in: [*]Auxv,
    new_av: []const Auxv,
    delete_types: []const usize,
    stack_ptr: *usize,
) void {
    var av = av_in;
    var av_count: usize = 0;
    while (av[av_count].a_type != AT_NULL) : (av_count += 1) {}

    var delete_count: usize = 0;
    for (delete_types) |del_type| {
        var i: usize = 0;
        while (i < av_count) : (i += 1) {
            if (av[i].a_type == del_type) {
                av[i] = av[av_count - 1];
                av_count -= 1;
                av[av_count].a_type = AT_NULL;
                delete_count += 1;
                break;
            }
        }
    }

    var new_count: usize = 0;
    for (new_av) |entry| {
        var found = false;
        for (0..av_count) |i| {
            if (av[i].a_type == entry.a_type) {
                found = true;
                break;
            }
        }
        if (!found) new_count += 1;
    }

    const src_addr = stack_ptr.*;
    const delta_entries: isize = @as(isize, @intCast(new_count)) - @as(isize, @intCast(delete_count));
    const delta_bytes: isize = delta_entries * @as(isize, @intCast(@sizeOf(Auxv)));
    const unaligned_dst: usize = @bitCast(@as(isize, @bitCast(src_addr)) - delta_bytes);
    const dst_addr: usize = unaligned_dst & ~@as(usize, 15);

    const av_end_addr = @intFromPtr(&av[av_count + 1]);
    const copy_len = av_end_addr - src_addr;
    const src_bytes: [*]u8 = @ptrFromInt(src_addr);
    const dst_bytes: [*]u8 = @ptrFromInt(dst_addr);

    if (dst_addr < src_addr) {
        for (0..copy_len) |i| dst_bytes[i] = src_bytes[i];
    } else if (dst_addr > src_addr) {
        var i: usize = copy_len;
        while (i > 0) {
            i -= 1;
            dst_bytes[i] = src_bytes[i];
        }
    }

    stack_ptr.* = dst_addr;
    const av_addr = @intFromPtr(av);
    const shifted_av_addr: usize = @bitCast(@as(isize, @bitCast(av_addr)) + (@as(isize, @bitCast(dst_addr)) - @as(isize, @bitCast(src_addr))));
    av = @ptrFromInt(shifted_av_addr);

    for (new_av) |entry| {
        var idx: usize = 0;
        while (idx < av_count and av[idx].a_type != entry.a_type) : (idx += 1) {}
        if (idx < av_count) {
            av[idx].a_val = entry.a_val;
        } else {
            av[av_count] = entry;
            av_count += 1;
        }
    }
    av[av_count] = .{ .a_type = AT_NULL, .a_val = 0 };
}

// ============================================================================
// ELF segment mapping and symbol resolution
// ============================================================================

const LoadCmd = struct {
    mapstart: usize = 0,
    mapend: usize = 0,
    dataend: usize = 0,
    allocend: usize = 0,
    mapoff: usize = 0,
    prot: usize = 0,
};

fn mapSoLib(name: [*:0]const u8, l: *LinkMap) void {
    const fd = wldOpen(name, O_RDONLY);
    if (fd < 0) fatalWithName(name, "could not open");

    var buf: [0x800]u8 align(@alignOf(ElfEhdr)) = undefined;
    if (wldRead(fd, &buf, buf.len) != @as(isize, @intCast(buf.len))) {
        fatalWithName(name, "failed to read ELF header");
    }

    const header: *const ElfEhdr = @ptrCast(&buf);
    if (header.e_ident[0] != 0x7f or
        header.e_ident[1] != 'E' or
        header.e_ident[2] != 'L' or
        header.e_ident[3] != 'F')
    {
        fatalWithName(name, "not an ELF binary");
    }

    const expected_machine: u16 = switch (arch) {
        .x86_64 => EM_X86_64,
        .x86 => EM_386,
        .aarch64 => EM_AARCH64,
        else => unreachable,
    };
    if (header.e_machine != expected_machine) {
        fatalWithName(name, "ELF architecture mismatch");
    }

    var loadcmds: [16]LoadCmd = undefined;
    var nloadcmds: usize = 0;

    if (header.e_phnum > loadcmds.len) {
        fatalWithName(name, "too many ELF program headers");
    }
    const ph_table_size = @as(usize, header.e_phnum) * @sizeOf(ElfPhdr);
    if (header.e_phoff + ph_table_size > buf.len) {
        fatalWithName(name, "ELF program headers exceed read buffer");
    }

    const phdrs: [*]const ElfPhdr = @ptrCast(@alignCast(&buf[header.e_phoff]));

    l.* = .{
        .l_phnum = header.e_phnum,
        .l_entry = header.e_entry,
    };

    for (0..header.e_phnum) |i| {
        const ph = phdrs[i];
        switch (ph.p_type) {
            PT_DYNAMIC => {
                l.l_ld = ph.p_vaddr;
                l.l_ldnum = ph.p_memsz / @sizeOf(ElfDyn);
            },
            PT_PHDR => {
                l.l_phdr = ph.p_vaddr;
            },
            PT_INTERP => {
                l.l_interp = ph.p_vaddr;
            },
            PT_LOAD => {
                const align_val: usize = if (ph.p_align > 0) ph.p_align else page_size;
                if ((align_val & page_mask) != 0) {
                    fatalWithName(name, "ELF PT_LOAD alignment not page-aligned");
                }
                if (((ph.p_vaddr -% ph.p_offset) & (align_val - 1)) != 0) {
                    fatalWithName(name, "ELF PT_LOAD vaddr/offset misaligned");
                }

                var prot: usize = 0;
                if ((ph.p_flags & PF_R) != 0) prot |= PROT_READ;
                if ((ph.p_flags & PF_W) != 0) prot |= PROT_WRITE;
                if ((ph.p_flags & PF_X) != 0) prot |= PROT_EXEC;

                loadcmds[nloadcmds] = .{
                    .mapstart = ph.p_vaddr & ~(align_val - 1),
                    .mapend = (ph.p_vaddr + ph.p_filesz + page_mask) & ~page_mask,
                    .dataend = ph.p_vaddr + ph.p_filesz,
                    .allocend = ph.p_vaddr + ph.p_memsz,
                    .mapoff = ph.p_offset & ~(align_val - 1),
                    .prot = prot,
                };
                nloadcmds += 1;
            },
            else => {},
        }
    }

    if (nloadcmds == 0) fatalWithName(name, "no PT_LOAD segments");

    const maplength = loadcmds[nloadcmds - 1].allocend - loadcmds[0].mapstart;
    var first_already_mapped = false;

    if (header.e_type == ET_DYN) {
        const mapped = wldMmap(loadcmds[0].mapstart, maplength, loadcmds[0].prot, MAP_PRIVATE, fd, loadcmds[0].mapoff);
        if (mapped == MAP_FAILED) fatalWithName(name, "failed to mmap ET_DYN image");

        l.l_map_start = mapped;
        l.l_map_end = mapped + maplength;
        l.l_addr = mapped -% loadcmds[0].mapstart;

        if (loadcmds[nloadcmds - 1].allocend > loadcmds[0].mapend) {
            _ = wldMprotect(
                l.l_addr +% loadcmds[0].mapend,
                loadcmds[nloadcmds - 1].allocend - loadcmds[0].mapend,
                PROT_NONE,
            );
        }
        first_already_mapped = true;
    } else {
        if (loadcmds[0].mapstart + maplength > preloader_start and loadcmds[0].mapstart <= preloader_end) {
            fatalWithName(name, "binary overlaps vodka-preloader");
        }
        l.l_map_start = loadcmds[0].mapstart;
        l.l_map_end = l.l_map_start + maplength;
        l.l_addr = 0;
    }

    for (0..nloadcmds) |idx| {
        const c = loadcmds[idx];
        if (!(idx == 0 and first_already_mapped)) {
            if (c.mapend > c.mapstart) {
                const res = wldMmap(
                    l.l_addr +% c.mapstart,
                    c.mapend - c.mapstart,
                    c.prot,
                    MAP_FIXED | MAP_PRIVATE,
                    fd,
                    c.mapoff,
                );
                if (res == MAP_FAILED) fatalWithName(name, "failed to mmap PT_LOAD segment");
            }
        }

        if (l.l_phdr == 0 and
            c.mapoff <= header.e_phoff and
            (c.mapend - c.mapstart + c.mapoff) >= (header.e_phoff + ph_table_size))
        {
            l.l_phdr = c.mapstart + header.e_phoff - c.mapoff;
        }

        if (c.allocend > c.dataend) {
            const zero = l.l_addr +% c.dataend;
            const zeroend = (l.l_addr +% c.allocend + page_mask) & ~page_mask;
            var zeropage = (zero + page_mask) & ~page_mask;
            if (zeroend < zeropage) zeropage = zeroend;

            if (zeropage > zero) {
                if ((c.prot & PROT_WRITE) == 0) {
                    _ = wldMprotect(zero & ~page_mask, page_size, c.prot | PROT_WRITE);
                }
                zeroBytes(zero, zeropage - zero);
                if ((c.prot & PROT_WRITE) == 0) {
                    _ = wldMprotect(zero & ~page_mask, page_size, c.prot);
                }
            }

            if (zeroend > zeropage) {
                _ = wldMmap(
                    zeropage,
                    zeroend - zeropage,
                    c.prot,
                    MAP_ANONYMOUS | MAP_PRIVATE | MAP_FIXED,
                    -1,
                    0,
                );
            }
        }
    }

    if (l.l_phdr == 0) fatalWithName(name, "no program header mapped");

    l.l_phdr +%= l.l_addr;
    l.l_entry +%= l.l_addr;
    _ = wldClose(fd);
}

fn findSymbol(map: *const LinkMap, name: [*:0]const u8, sym_type: u4) ?usize {
    const phdrs: [*]const ElfPhdr = @ptrFromInt(map.l_phdr);
    var dyn_addr: usize = 0;
    for (0..map.l_phnum) |i| {
        if (phdrs[i].p_type == PT_DYNAMIC) {
            dyn_addr = phdrs[i].p_vaddr +% map.l_addr;
            break;
        }
    }
    if (dyn_addr == 0) return null;

    var strings: ?[*]const u8 = null;
    var symtab: ?[*]const ElfSym = null;
    var hashtab: ?[*]const u32 = null;
    var gnu_hashtab: ?[*]const u32 = null;

    const dyn: [*]const ElfDyn = @ptrFromInt(dyn_addr);
    var di: usize = 0;
    while (dyn[di].d_tag != DT_NULL) : (di += 1) {
        const tag = dyn[di].d_tag;
        const val = dyn[di].d_val;
        if (tag == DT_STRTAB) {
            strings = @ptrFromInt(val +% map.l_addr);
        } else if (tag == DT_SYMTAB) {
            symtab = @ptrFromInt(val +% map.l_addr);
        } else if (tag == DT_HASH) {
            hashtab = @ptrFromInt(val +% map.l_addr);
        } else if (tag == DT_GNU_HASH) {
            gnu_hashtab = @ptrFromInt(val +% map.l_addr);
        }
    }

    const strs = strings orelse return null;
    const syms = symtab orelse return null;

    if (gnu_hashtab) |gh| {
        const hash = util.gnuHash(name);
        const nbuckets = gh[0];
        const symbias = gh[1];
        const nwords = gh[2];
        if (nbuckets == 0) return null;

        const bitmask_addr = @intFromPtr(&gh[4]);
        const buckets_addr = bitmask_addr + @as(usize, nwords) * @sizeOf(ElfAddr);
        const buckets: [*]const u32 = @ptrFromInt(buckets_addr);
        const chains_base_addr = buckets_addr + @as(usize, nbuckets) * @sizeOf(u32);

        var idx = buckets[hash % nbuckets];
        if (idx == 0) return null;
        while (true) : (idx += 1) {
            const chain_ptr: *const u32 = @ptrFromInt(chains_base_addr + (@as(usize, idx - symbias) * @sizeOf(u32)));
            const chain_val = chain_ptr.*;
            if ((chain_val & ~@as(u32, 1)) == (hash & ~@as(u32, 1)) and
                syms[idx].stBind() == STB_GLOBAL and
                syms[idx].stType() == sym_type)
            {
                const sym_name: [*:0]const u8 = @ptrCast(&strs[syms[idx].st_name]);
                if (util.cStrEql(sym_name, name)) {
                    return syms[idx].st_value +% map.l_addr;
                }
            }
            if ((chain_val & 1) != 0) break;
        }
    } else if (hashtab) |ht| {
        const hash = util.elfHash(name);
        const nbuckets = ht[0];
        if (nbuckets == 0) return null;
        const buckets: [*]const u32 = ht + 2;
        const chains: [*]const u32 = buckets + nbuckets;

        var idx = buckets[hash % nbuckets];
        while (idx != 0) : (idx = chains[idx]) {
            if (syms[idx].stBind() == STB_GLOBAL and
                syms[idx].stType() == sym_type)
            {
                const sym_name: [*:0]const u8 = @ptrCast(&strs[syms[idx].st_name]);
                if (util.cStrEql(sym_name, name)) {
                    return syms[idx].st_value +% map.l_addr;
                }
            }
        }
    }

    return null;
}

// ============================================================================
// Address reservation & process naming
// ============================================================================

fn computePreloaderBounds(av: [*]Auxv) void {
    const phnum = getAuxiliary(av, AT_PHNUM, 0);
    const phdr_addr = getAuxiliary(av, AT_PHDR, 0);
    if (phnum != 0 and phdr_addr != 0) {
        const phdrs: [*]const ElfPhdr = @ptrFromInt(phdr_addr);
        // On ET_DYN static-PIE, load bias is phdr_addr - e_phoff (usually sizeof(ElfEhdr)).
        var bias: usize = 0;
        for (0..phnum) |i| {
            if (phdrs[i].p_type == PT_PHDR) {
                bias = phdr_addr -% phdrs[i].p_vaddr;
                break;
            }
        }
        var lo: usize = std.math.maxInt(usize);
        var hi: usize = 0;
        for (0..phnum) |i| {
            if (phdrs[i].p_type == PT_LOAD) {
                const seg_lo = (bias +% phdrs[i].p_vaddr) & ~page_mask;
                const seg_hi = (bias +% phdrs[i].p_vaddr +% phdrs[i].p_memsz +% page_mask) & ~page_mask;
                if (seg_lo < lo) lo = seg_lo;
                if (seg_hi > hi) hi = seg_hi;
            }
        }
        if (lo < hi) {
            preloader_start = lo;
            preloader_end = hi;
            return;
        }
    }
    preloader_start = @intFromPtr(&_start) & ~page_mask;
    preloader_end = preloader_start + 0x40000;
}

fn preloadReserve(str: [*:0]const u8) void {
    const parsed = util.parsePreloadReserve(str, page_mask) catch {
        writeErr("vodka-preloader: invalid VODKAPRELOADRESERVE value '");
        writeErrZ(str);
        writeErr("'\n");
        wldExit(1);
    };

    var start: usize = 0;
    var end: usize = 0;
    if (parsed) |r| {
        start = r.start;
        end = r.end;
    }

    if (end > start and end > preloader_start and start <= preloader_end) {
        writeErr("vodka-preloader: VODKAPRELOADRESERVE range ");
        writeErrHex(start);
        writeErr("-");
        writeErrHex(end);
        writeErr(" overlaps preloader\n");
        start = 0;
        end = 0;
    }

    var i: usize = 0;
    while (preload_info[i].size != 0) : (i += 1) {
        if (preload_info[i].addr > 0x00110000) break;
        const range_end = preload_info[i].addr + preload_info[i].size;
        if (end <= range_end) {
            start = 0;
            end = 0;
            break;
        }
        if (start < range_end) start = range_end;
    }

    while (preload_info[i].size != 0) : (i += 1) {}
    if (i + 1 < preload_info.len and end > start) {
        preload_info[i] = .{ .addr = start, .size = end - start };
    }
}

fn isAddrReserved(addr: usize) bool {
    var i: usize = 0;
    while (preload_info[i].size != 0) : (i += 1) {
        if (addr >= preload_info[i].addr and addr < preload_info[i].addr + preload_info[i].size) {
            return true;
        }
    }
    return false;
}

fn removePreloadRange(start_idx: usize) void {
    var i = start_idx;
    while (preload_info[i].size != 0) : (i += 1) {
        preload_info[i] = preload_info[i + 1];
    }
}

fn isInPreloadRange(av: [*]Auxv, kind: usize) bool {
    var i: usize = 0;
    while (av[i].a_type != AT_NULL) : (i += 1) {
        if (av[i].a_type == kind) return isAddrReserved(av[i].a_val);
    }
    return false;
}

fn setProcessName(argc: usize, argv: [*][*:0]u8) void {
    var name: [*:0]u8 = argv[1];
    var p = name;
    while (p[0] != 0) : (p += 1) {
        if (p[0] == '/' and p[1] != 0) name = p + 1;
    }
    if (wldPrctl(PR_SET_NAME, @intFromPtr(name)) == -1) return;

    const a0 = @intFromPtr(argv[0]);
    const a1 = @intFromPtr(argv[1]);
    if (a1 <= a0) return;
    const off = a1 - a0;

    const last = argv[argc - 1];
    const end_addr = @intFromPtr(last) + util.cStrLen(last);
    if (end_addr < a1) return;

    var cur = a1;
    while (cur <= end_addr) : (cur += 1) {
        const src: *const u8 = @ptrFromInt(cur);
        const dst: *u8 = @ptrFromInt(cur - off);
        dst.* = src.*;
    }
    zeroBytes(end_addr - off + 1, off - 1);

    for (1..argc) |i| {
        const old_addr = @intFromPtr(argv[i]);
        argv[i] = @ptrFromInt(old_addr - off);
    }
}

fn applySelfRelocations(av: [*]Auxv) void {
    if (!is_64bit) return;
    const phnum = getAuxiliary(av, AT_PHNUM, 0);
    const phdr_addr = getAuxiliary(av, AT_PHDR, 0);
    if (phnum == 0 or phdr_addr == 0) return;

    const phdrs: [*]const ElfPhdr = @ptrFromInt(phdr_addr);
    var bias: usize = phdr_addr -% @sizeOf(ElfEhdr);
    var dyn_vaddr: usize = 0;
    var has_dyn = false;
    for (0..phnum) |i| {
        if (phdrs[i].p_type == PT_PHDR) {
            bias = phdr_addr -% phdrs[i].p_vaddr;
        } else if (phdrs[i].p_type == PT_DYNAMIC) {
            dyn_vaddr = phdrs[i].p_vaddr;
            has_dyn = true;
        }
    }
    if (!has_dyn or bias == 0) return;

    const dyn: [*]const ElfDyn = @ptrFromInt(dyn_vaddr +% bias);
    var rela_addr: usize = 0;
    var rela_sz: usize = 0;
    var rela_ent: usize = @sizeOf(ElfRela);
    var i: usize = 0;
    while (dyn[i].d_tag != DT_NULL) : (i += 1) {
        if (dyn[i].d_tag == DT_RELA) rela_addr = dyn[i].d_val +% bias;
        if (dyn[i].d_tag == DT_RELASZ) rela_sz = dyn[i].d_val;
        if (dyn[i].d_tag == DT_RELAENT and dyn[i].d_val != 0) rela_ent = dyn[i].d_val;
    }
    if (rela_addr == 0 or rela_sz == 0) return;

    const expected_reloc: usize = switch (arch) {
        .x86_64 => R_X86_64_RELATIVE,
        .aarch64 => R_AARCH64_RELATIVE,
        else => return,
    };
    var off: usize = 0;
    while (off + @sizeOf(ElfRela) <= rela_sz) : (off += rela_ent) {
        const rel: *const ElfRela = @ptrFromInt(rela_addr + off);
        const r_type: usize = rel.r_info & 0xffffffff;
        if (r_type == expected_reloc) {
            const slot: *usize = @ptrFromInt(bias +% rel.r_offset);
            const val: usize = @bitCast(@as(isize, @bitCast(bias)) +% rel.r_addend);
            slot.* = val;
        }
    }
}

fn initRDebug(av: [*]Auxv) void {
    _r_debug.base.r_version = 2;
    _r_debug.base.r_brk = @intFromPtr(&_r_debug_state);

    const phnum = getAuxiliary(av, AT_PHNUM, 0);
    const phdr_addr = getAuxiliary(av, AT_PHDR, 0);
    if (phnum == 0 or phdr_addr == 0) return;

    const l_addr = phdr_addr -% @sizeOf(ElfEhdr);
    _r_debug.base.r_ldbase = l_addr;

    const phdrs: [*]const ElfPhdr = @ptrFromInt(phdr_addr);
    var dyn_vaddr: usize = 0;
    var found = false;
    for (0..phnum) |i| {
        if (phdrs[i].p_type == PT_DYNAMIC) {
            dyn_vaddr = phdrs[i].p_vaddr;
            found = true;
            break;
        }
    }
    if (!found) return;

    const dyn: [*]ElfDyn = @ptrFromInt(dyn_vaddr +% l_addr);
    var i: usize = 0;
    while (dyn[i].d_tag != DT_NULL) : (i += 1) {
        if (dyn[i].d_tag == DT_DEBUG) {
            dyn[i].d_val = @intFromPtr(&_r_debug);
            break;
        }
    }
}

// ============================================================================
// Main preloader entry called from naked _start
// ============================================================================

export fn wld_start(stack_slot: *usize) callconv(.c) usize {
    const pargc: [*]usize = @ptrFromInt(stack_slot.*);
    const argc = pargc[0];
    const argv: [*][*:0]u8 = @ptrFromInt(@intFromPtr(pargc) + @sizeOf(usize));

    if (argc < 2) {
        writeErr("Usage: ");
        writeErrZ(argv[0]);
        writeErr(" vodka_binary [args]\n");
        wldExit(1);
    }

    // Walk past argv[0..argc] and NULL terminator to envp.
    var env_idx: usize = argc + 1;
    const raw_ptrs: [*]?[*:0]u8 = @ptrFromInt(@intFromPtr(argv));
    var reserve: ?[*:0]const u8 = null;
    while (raw_ptrs[env_idx]) |env_str| : (env_idx += 1) {
        const vodka_prefix = "VODKAPRELOADRESERVE=";
        if (util.cStrStartsWith(env_str, vodka_prefix)) {
            reserve = env_str + vodka_prefix.len;
        }
    }

    const av: [*]Auxv = @ptrFromInt(@intFromPtr(&raw_ptrs[env_idx + 1]));
    applySelfRelocations(av);
    page_size = getAuxiliary(av, AT_PAGESZ, 4096);
    page_mask = page_size - 1;
    computePreloaderBounds(av);
    initRDebug(av);

    if (reserve) |res_str| preloadReserve(res_str);

    // Reserve Win32 address-space regions.
    var i: usize = 0;
    while (preload_info[i].size != 0) {
        const range_start = preload_info[i].addr;
        const range_end = range_start + preload_info[i].size;
        const stack_lo = @intFromPtr(pargc);
        const stack_hi = @intFromPtr(av);

        if (stack_hi >= range_start and stack_lo <= range_end) {
            removePreloadRange(i);
            continue;
        }

        const mapped = wldMmap(
            range_start,
            preload_info[i].size,
            PROT_NONE,
            MAP_FIXED | MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE,
            -1,
            0,
        );
        if (mapped == MAP_FAILED) {
            const should_warn = switch (arch) {
                .aarch64 => range_start >= 0x10000 and range_start < 0x7fffffffff,
                else => range_start >= 0x10000,
            };
            if (should_warn) {
                writeErr("vodka-preloader: Warning: failed to reserve range ");
                writeErrHex(range_start);
                writeErr("-");
                writeErrHex(range_end);
                writeErr("\n");
            }
            removePreloadRange(i);
            continue;
        }
        i += 1;
    }

    // Add an executable page at 0x80000000 - page_size (exec-shield guard).
    if (isAddrReserved(0x80000000 - page_size)) {
        _ = wldMprotect(0x80000000 - page_size, page_size, PROT_EXEC | PROT_READ);
    }

    // Load the target ELF loader binary (e.g. vodka-loader / vodka64).
    var main_map: LinkMap = .{};
    mapSoLib(argv[1], &main_map);

    if (main_map.l_interp == 0) {
        fatalWithName(argv[1], "no PT_INTERP dynamic linker segment");
    }

    // Load the ELF interpreter (ld-linux).
    const interp_path: [*:0]const u8 = @ptrFromInt(main_map.l_addr +% main_map.l_interp);
    var ld_map: LinkMap = .{};
    mapSoLib(interp_path, &ld_map);

    // Expose ld.so _r_debug as a separate namespace in _r_debug.r_next.
    if (findSymbol(&ld_map, "_r_debug", STT_OBJECT)) |ld_r_debug| {
        _r_debug.r_next = @ptrFromInt(ld_r_debug);
    }
    _r_debug_state();

    // Inject _r_debug and preload_info pointers into Vodka globals.
    if (findSymbol(&main_map, "vodka_r_debug", STT_OBJECT)) |sym_addr| {
        const dst: **RDebug = @ptrFromInt(sym_addr);
        dst.* = &_r_debug.base;
    }
    if (findSymbol(&main_map, "vodka_main_preload_info", STT_OBJECT)) |sym_addr| {
        const dst: *[*]const VodkaPreloadInfo = @ptrFromInt(sym_addr);
        dst.* = &preload_info;
    }

    const new_av = [_]Auxv{
        .{ .a_type = AT_PHDR, .a_val = main_map.l_phdr },
        .{ .a_type = AT_PHENT, .a_val = @sizeOf(ElfPhdr) },
        .{ .a_type = AT_PHNUM, .a_val = main_map.l_phnum },
        .{ .a_type = AT_PAGESZ, .a_val = page_size },
        .{ .a_type = AT_BASE, .a_val = ld_map.l_addr },
        .{ .a_type = AT_FLAGS, .a_val = getAuxiliary(av, AT_FLAGS, 0) },
        .{ .a_type = AT_ENTRY, .a_val = main_map.l_entry },
    };

    var delete_buf: [2]usize = undefined;
    var delete_len: usize = 0;
    if (isInPreloadRange(av, AT_SYSINFO) or isInPreloadRange(av, AT_SYSINFO_EHDR)) {
        delete_buf[0] = AT_SYSINFO;
        delete_buf[1] = AT_SYSINFO_EHDR;
        delete_len = 2;
    }

    // Shift argv down and strip argv[0] (vodka-preloader itself).
    setProcessName(argc, argv);
    pargc[1] = argc - 1;
    stack_slot.* = @intFromPtr(&pargc[1]);

    setAuxiliaryValues(av, &new_av, delete_buf[0..delete_len], stack_slot);
    return ld_map.l_entry;
}
