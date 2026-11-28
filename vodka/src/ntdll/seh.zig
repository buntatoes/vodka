// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka x86_64 Structured Exception Handling (SEH), Vectored Exception Handling (VEH),
// PE64 .pdata/.xdata unwind engine (RtlLookupFunctionEntry / RtlVirtualUnwind),
// and Linux sigaction (SIGSEGV/SIGBUS/SIGFPE/SIGILL/SIGTRAP) -> Windows EXCEPTION_POINTERS
// signal translation and live execution recovery.

const std = @import("std");
const builtin = @import("builtin");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

// Standard Windows NT exception status codes
pub const EXCEPTION_ACCESS_VIOLATION: u32 = 0xC0000005;
pub const EXCEPTION_IN_PAGE_ERROR: u32 = 0xC0000006;
pub const EXCEPTION_ILLEGAL_INSTRUCTION: u32 = 0xC000001D;
pub const EXCEPTION_BREAKPOINT: u32 = 0x80000003;
pub const EXCEPTION_SINGLE_STEP: u32 = 0x80000004;
pub const EXCEPTION_INT_DIVIDE_BY_ZERO: u32 = 0xC0000094;
pub const EXCEPTION_FLT_DIVIDE_BY_ZERO: u32 = 0xC000008E;
pub const EXCEPTION_NONCONTINUABLE: u32 = 0x00000001;

// VEH return dispositions
pub const EXCEPTION_CONTINUE_EXECUTION: i32 = -1;
pub const EXCEPTION_CONTINUE_SEARCH: i32 = 0;

// Unwind flags (.xdata)
pub const UNW_FLAG_NHANDLER: u8 = 0x0;
pub const UNW_FLAG_EHANDLER: u8 = 0x1;
pub const UNW_FLAG_UHANDLER: u8 = 0x2;
pub const UNW_FLAG_CHAININFO: u8 = 0x4;

// Unwind opcodes (.xdata)
pub const UWOP_PUSH_NONVOL: u4 = 0;
pub const UWOP_ALLOC_LARGE: u4 = 1;
pub const UWOP_ALLOC_SMALL: u4 = 2;
pub const UWOP_SET_FPREG: u4 = 3;
pub const UWOP_SAVE_NONVOL: u4 = 4;
pub const UWOP_SAVE_NONVOL_FAR: u4 = 5;
pub const UWOP_EPILOG: u4 = 6;
pub const UWOP_SAVE_XMM128: u4 = 8;
pub const UWOP_SAVE_XMM128_FAR: u4 = 9;
pub const UWOP_PUSH_MACHFRAME: u4 = 10;

pub const CONTEXT_AMD64: u32 = 0x00100000;
pub const CONTEXT_CONTROL: u32 = CONTEXT_AMD64 | 0x0001;
pub const CONTEXT_INTEGER: u32 = CONTEXT_AMD64 | 0x0002;
pub const CONTEXT_SEGMENTS: u32 = CONTEXT_AMD64 | 0x0004;
pub const CONTEXT_FULL: u32 = CONTEXT_CONTROL | CONTEXT_INTEGER | CONTEXT_SEGMENTS;

pub const ExceptionRecord = extern struct {
    ExceptionCode: u32 = 0,
    ExceptionFlags: u32 = 0,
    ExceptionRecord: ?*ExceptionRecord = null,
    ExceptionAddress: usize = 0,
    NumberParameters: u32 = 0,
    _pad: u32 = 0,
    ExceptionInformation: [15]usize = @splat(0),
};

/// Exact Microsoft x64 CONTEXT structure layout (1232 bytes, 16-byte aligned).
pub const Context64 = extern struct {
    P1Home: u64 = 0, // 0x00
    P2Home: u64 = 0, // 0x08
    P3Home: u64 = 0, // 0x10
    P4Home: u64 = 0, // 0x18
    P5Home: u64 = 0, // 0x20
    P6Home: u64 = 0, // 0x28
    ContextFlags: u32 = CONTEXT_FULL, // 0x30
    MxCsr: u32 = 0x1F80, // 0x34
    SegCs: u16 = 0x33, // 0x38
    SegDs: u16 = 0x2B, // 0x3A
    SegEs: u16 = 0x2B, // 0x3C
    SegFs: u16 = 0x53, // 0x3E
    SegGs: u16 = 0x2B, // 0x40
    SegSs: u16 = 0x2B, // 0x42
    EFlags: u32 = 0x202, // 0x44
    Dr0: u64 = 0, // 0x48
    Dr1: u64 = 0, // 0x50
    Dr2: u64 = 0, // 0x58
    Dr3: u64 = 0, // 0x60
    Dr6: u64 = 0, // 0x68
    Dr7: u64 = 0, // 0x70
    Rax: u64 = 0, // 0x78
    Rcx: u64 = 0, // 0x80
    Rdx: u64 = 0, // 0x88
    Rbx: u64 = 0, // 0x90
    Rsp: u64 = 0, // 0x98
    Rbp: u64 = 0, // 0xA0
    Rsi: u64 = 0, // 0xA8
    Rdi: u64 = 0, // 0xB0
    R8: u64 = 0, // 0xB8
    R9: u64 = 0, // 0xC0
    R10: u64 = 0, // 0xC8
    R11: u64 = 0, // 0xD0
    R12: u64 = 0, // 0xD8
    R13: u64 = 0, // 0xE0
    R14: u64 = 0, // 0xE8
    R15: u64 = 0, // 0xF0
    Rip: u64 = 0, // 0xF8
    FltSave: [512]u8 = @splat(0), // 0x100 .. 0x300
    VectorRegister: [26 * 16]u8 = @splat(0), // 0x300 .. 0x4A0
    VectorControl: u64 = 0, // 0x4A0
    DebugControl: u64 = 0, // 0x4A8
    LastBranchToRip: u64 = 0, // 0x4B0
    LastBranchFromRip: u64 = 0, // 0x4B8
    LastExceptionToRip: u64 = 0, // 0x4C0
    LastExceptionFromRip: u64 = 0, // 0x4C8

    pub fn gpRegPtr(self: *Context64, reg_idx: u4) *u64 {
        return switch (reg_idx) {
            0 => &self.Rax,
            1 => &self.Rcx,
            2 => &self.Rdx,
            3 => &self.Rbx,
            4 => &self.Rsp,
            5 => &self.Rbp,
            6 => &self.Rsi,
            7 => &self.Rdi,
            8 => &self.R8,
            9 => &self.R9,
            10 => &self.R10,
            11 => &self.R11,
            12 => &self.R12,
            13 => &self.R13,
            14 => &self.R14,
            15 => &self.R15,
        };
    }
};

comptime {
    if (@offsetOf(Context64, "ContextFlags") != 0x30) @compileError("Context64.ContextFlags offset mismatch");
    if (@offsetOf(Context64, "Rax") != 0x78) @compileError("Context64.Rax offset mismatch");
    if (@offsetOf(Context64, "Rsp") != 0x98) @compileError("Context64.Rsp offset mismatch");
    if (@offsetOf(Context64, "Rip") != 0xF8) @compileError("Context64.Rip offset mismatch");
    if (@sizeOf(Context64) != 1232) @compileError("Context64 total size must be 1232 bytes");
}

pub const ExceptionPointers = extern struct {
    ExceptionRecord: *ExceptionRecord,
    ContextRecord: *Context64,
};

pub const RuntimeFunction = extern struct {
    BeginAddress: u32,
    EndAddress: u32,
    UnwindData: u32,
};

pub const UnwindInfoHeader = extern struct {
    version_and_flags: u8,
    size_of_prolog: u8,
    count_of_codes: u8,
    frame_register_and_offset: u8,

    pub fn version(self: UnwindInfoHeader) u3 {
        return @truncate(self.version_and_flags & 0x7);
    }
    pub fn flags(self: UnwindInfoHeader) u5 {
        return @truncate(self.version_and_flags >> 3);
    }
    pub fn frameRegister(self: UnwindInfoHeader) u4 {
        return @truncate(self.frame_register_and_offset & 0xF);
    }
    pub fn frameOffset(self: UnwindInfoHeader) u4 {
        return @truncate(self.frame_register_and_offset >> 4);
    }
};

pub const UnwindCode = extern struct {
    code_offset: u8,
    op_and_info: u8,

    pub fn op(self: UnwindCode) u4 {
        return @truncate(self.op_and_info & 0xF);
    }
    pub fn info(self: UnwindCode) u4 {
        return @truncate(self.op_and_info >> 4);
    }
};

pub const VectoredHandlerFn = *const fn (*ExceptionPointers) callconv(win64_cc) i32;

// ============================================================================
// Registered PE64 .pdata Tables & Dynamic Function Tables
// ============================================================================

const FunctionTableEntry = struct {
    in_use: bool = false,
    image_base: usize = 0,
    image_size: usize = 0,
    entries_ptr: ?[*]const RuntimeFunction = null,
    entry_count: usize = 0,
};

const MAX_FUNC_TABLES: usize = 256;
var g_func_tables: [MAX_FUNC_TABLES]FunctionTableEntry = @splat(.{});
var g_table_lock: std.atomic.Mutex = .unlocked;

pub fn registerModuleExceptionTable(image_base: usize, image_size: usize, pdata_rva: u32, pdata_size: u32) void {
    if (pdata_rva == 0 or pdata_size < @sizeOf(RuntimeFunction)) return;
    const count = pdata_size / @sizeOf(RuntimeFunction);
    const ptr: [*]const RuntimeFunction = @ptrFromInt(image_base + pdata_rva);

    while (!g_table_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_table_lock.unlock();

    for (&g_func_tables) |*slot| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .image_base = image_base,
                .image_size = image_size,
                .entries_ptr = ptr,
                .entry_count = count,
            };
            return;
        }
    }
}

pub fn thunkRtlAddFunctionTable(table: ?[*]const RuntimeFunction, entry_count: u32, base_addr: usize) callconv(win64_cc) u8 {
    const t = table orelse return 0;
    if (entry_count == 0) return 0;
    while (!g_table_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_table_lock.unlock();

    for (&g_func_tables) |*slot| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .image_base = base_addr,
                .image_size = std.math.maxInt(usize) - base_addr,
                .entries_ptr = t,
                .entry_count = entry_count,
            };
            return 1;
        }
    }
    return 0;
}

pub fn thunkRtlDeleteFunctionTable(table: ?[*]const RuntimeFunction) callconv(win64_cc) u8 {
    const t = table orelse return 0;
    while (!g_table_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_table_lock.unlock();

    for (&g_func_tables) |*slot| {
        if (slot.in_use and slot.entries_ptr == t) {
            slot.in_use = false;
            return 1;
        }
    }
    return 0;
}

pub fn thunkRtlLookupFunctionEntry(control_pc: usize, image_base_out: ?*usize, _: ?*anyopaque) callconv(win64_cc) ?*const RuntimeFunction {
    while (!g_table_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_table_lock.unlock();

    for (&g_func_tables) |*slot| {
        if (!slot.in_use) continue;
        if (control_pc < slot.image_base) continue;
        const rva_usize = control_pc - slot.image_base;
        if (rva_usize > std.math.maxInt(u32)) continue;
        const rva: u32 = @intCast(rva_usize);
        const entries = slot.entries_ptr orelse continue;

        // Binary search sorted .pdata RuntimeFunction table
        var lo: usize = 0;
        var hi: usize = slot.entry_count;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const rf = &entries[mid];
            if (rva < rf.BeginAddress) {
                hi = mid;
            } else if (rva >= rf.EndAddress) {
                lo = mid + 1;
            } else {
                if (image_base_out) |out| out.* = slot.image_base;
                return rf;
            }
        }
    }
    if (image_base_out) |out| out.* = 0;
    return null;
}

/// Real Windows x64 RtlVirtualUnwind decoding .xdata UNWIND_INFO opcodes.
pub fn thunkRtlVirtualUnwind(
    handler_type: u32,
    image_base: usize,
    control_pc: usize,
    func_entry_opt: ?*const RuntimeFunction,
    ctx_opt: ?*Context64,
    handler_data_out: ?*?*anyopaque,
    establisher_frame_out: ?*usize,
    _: ?*anyopaque,
) callconv(win64_cc) ?*anyopaque {
    const ctx = ctx_opt orelse return null;
    const fe = func_entry_opt orelse return null;

    const uw_addr = image_base + fe.UnwindData;
    const hdr: *const UnwindInfoHeader = @ptrFromInt(uw_addr);
    const codes: [*]const UnwindCode = @ptrFromInt(uw_addr + @sizeOf(UnwindInfoHeader));

    const func_offset = control_pc -| (image_base + fe.BeginAddress);
    const frame_reg = hdr.frameRegister();
    const establisher: u64 = if (frame_reg != 0)
        ctx.gpRegPtr(frame_reg).* -% (@as(u64, hdr.frameOffset()) * 16)
    else
        ctx.Rsp;

    if (establisher_frame_out) |ef| ef.* = @intCast(establisher);

    var i: usize = 0;
    while (i < hdr.count_of_codes) {
        const code = codes[i];
        const op = code.op();
        const info = code.info();
        const in_prolog_executed = func_offset >= code.code_offset;

        switch (op) {
            UWOP_PUSH_NONVOL => {
                if (in_prolog_executed) {
                    const val: *const u64 = @ptrFromInt(@as(usize, @intCast(ctx.Rsp)));
                    ctx.gpRegPtr(info).* = val.*;
                    ctx.Rsp +%= 8;
                }
                i += 1;
            },
            UWOP_ALLOC_LARGE => {
                if (info == 0 and i + 1 < hdr.count_of_codes) {
                    const slots: *const align(1) u16 = @ptrCast(&codes[i + 1]);
                    if (in_prolog_executed) ctx.Rsp +%= @as(u64, slots.*) * 8;
                    i += 2;
                } else if (info == 1 and i + 2 < hdr.count_of_codes) {
                    const bytes: *const align(1) u32 = @ptrCast(&codes[i + 1]);
                    if (in_prolog_executed) ctx.Rsp +%= bytes.*;
                    i += 3;
                } else {
                    i += 1;
                }
            },
            UWOP_ALLOC_SMALL => {
                if (in_prolog_executed) ctx.Rsp +%= (@as(u64, info) + 1) * 8;
                i += 1;
            },
            UWOP_SET_FPREG => {
                if (in_prolog_executed and frame_reg != 0) {
                    ctx.Rsp = ctx.gpRegPtr(frame_reg).* -% (@as(u64, hdr.frameOffset()) * 16);
                }
                i += 1;
            },
            UWOP_SAVE_NONVOL => {
                if (i + 1 < hdr.count_of_codes) {
                    if (in_prolog_executed) {
                        const off_slots: *const align(1) u16 = @ptrCast(&codes[i + 1]);
                        const addr: usize = @intCast(establisher +% @as(u64, off_slots.*) * 8);
                        const val: *const u64 = @ptrFromInt(addr);
                        ctx.gpRegPtr(info).* = val.*;
                    }
                    i += 2;
                } else i += 1;
            },
            UWOP_SAVE_NONVOL_FAR => {
                if (i + 2 < hdr.count_of_codes) {
                    if (in_prolog_executed) {
                        const off_bytes: *const align(1) u32 = @ptrCast(&codes[i + 1]);
                        const addr: usize = @intCast(establisher +% off_bytes.*);
                        const val: *const u64 = @ptrFromInt(addr);
                        ctx.gpRegPtr(info).* = val.*;
                    }
                    i += 3;
                } else i += 1;
            },
            UWOP_SAVE_XMM128 => i += 2,
            UWOP_SAVE_XMM128_FAR => i += 3,
            UWOP_PUSH_MACHFRAME => {
                if (in_prolog_executed) {
                    const err_off: u64 = if (info != 0) 8 else 0;
                    const frame_ptr: usize = @intCast(ctx.Rsp +% err_off);
                    const rip_p: *const u64 = @ptrFromInt(frame_ptr);
                    const rsp_p: *const u64 = @ptrFromInt(frame_ptr + 24);
                    ctx.Rip = rip_p.*;
                    ctx.Rsp = rsp_p.*;
                }
                i += 1;
                return null;
            },
            else => i += 1,
        }
    }

    // Pop return address from unwound stack
    const ret_ptr: *const u64 = @ptrFromInt(@as(usize, @intCast(ctx.Rsp)));
    ctx.Rip = ret_ptr.*;
    ctx.Rsp +%= 8;

    const padded_codes = (hdr.count_of_codes + 1) & ~@as(usize, 1);
    const handler_rva_addr = uw_addr + @sizeOf(UnwindInfoHeader) + padded_codes * @sizeOf(UnwindCode);
    const fl = hdr.flags();
    const want_handler = ((handler_type & UNW_FLAG_EHANDLER) != 0 and (fl & UNW_FLAG_EHANDLER) != 0) or
        ((handler_type & UNW_FLAG_UHANDLER) != 0 and (fl & UNW_FLAG_UHANDLER) != 0);

    if (want_handler) {
        const handler_rva: *const align(1) u32 = @ptrFromInt(handler_rva_addr);
        if (handler_data_out) |hd| hd.* = @ptrFromInt(handler_rva_addr + 4);
        if (handler_rva.* != 0) return @ptrFromInt(image_base + handler_rva.*);
    }
    if (handler_data_out) |hd| hd.* = null;
    return null;
}

// ============================================================================
// Vectored Exception Handler (VEH) Registry & RaiseException
// ============================================================================

const VehEntry = struct {
    in_use: bool = false,
    handler: ?VectoredHandlerFn = null,
    cookie: usize = 0,
};

const MAX_VEH: usize = 32;
var g_veh_list: [MAX_VEH]VehEntry = @splat(.{});
var g_veh_count: usize = 0;
var g_next_veh_cookie: usize = 0x7E00_0001;
var g_veh_lock: std.atomic.Mutex = .unlocked;

pub fn thunkAddVectoredExceptionHandler(first: u32, handler: ?VectoredHandlerFn) callconv(win64_cc) usize {
    const h = handler orelse return 0;
    while (!g_veh_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_veh_lock.unlock();

    if (g_veh_count >= MAX_VEH) return 0;
    const cookie = g_next_veh_cookie;
    g_next_veh_cookie += 1;

    if (first != 0 and g_veh_count > 0) {
        var idx = g_veh_count;
        while (idx > 0) : (idx -= 1) {
            g_veh_list[idx] = g_veh_list[idx - 1];
        }
        g_veh_list[0] = .{ .in_use = true, .handler = h, .cookie = cookie };
    } else {
        g_veh_list[g_veh_count] = .{ .in_use = true, .handler = h, .cookie = cookie };
    }
    g_veh_count += 1;
    return cookie;
}

pub fn thunkRemoveVectoredExceptionHandler(cookie: usize) callconv(win64_cc) u32 {
    while (!g_veh_lock.tryLock()) std.atomic.spinLoopHint();
    defer g_veh_lock.unlock();

    for (0..g_veh_count) |i| {
        if (g_veh_list[i].in_use and g_veh_list[i].cookie == cookie) {
            var j = i;
            while (j + 1 < g_veh_count) : (j += 1) {
                g_veh_list[j] = g_veh_list[j + 1];
            }
            g_veh_count -= 1;
            g_veh_list[g_veh_count] = .{};
            return 1;
        }
    }
    return 0;
}

pub fn dispatchException(rec: *ExceptionRecord, ctx: *Context64) bool {
    var ptrs = ExceptionPointers{
        .ExceptionRecord = rec,
        .ContextRecord = ctx,
    };

    // Snapshot handlers to avoid holding lock during Win64 callback
    var snap: [MAX_VEH]?VectoredHandlerFn = @splat(null);
    var n: usize = 0;
    while (!g_veh_lock.tryLock()) std.atomic.spinLoopHint();
    for (0..g_veh_count) |i| {
        if (g_veh_list[i].in_use) {
            snap[n] = g_veh_list[i].handler;
            n += 1;
        }
    }
    g_veh_lock.unlock();

    for (0..n) |i| {
        if (snap[i]) |handler| {
            const disp = handler(&ptrs);
            if (disp == EXCEPTION_CONTINUE_EXECUTION) return true;
        }
    }
    return false;
}

pub fn thunkRaiseException(code: u32, flags: u32, num_args: u32, args: ?[*]const usize) callconv(win64_cc) void {
    var rec = ExceptionRecord{
        .ExceptionCode = code,
        .ExceptionFlags = flags,
        .ExceptionAddress = @returnAddress(),
        .NumberParameters = @min(num_args, 15),
    };
    if (args) |a| {
        for (0..rec.NumberParameters) |i| rec.ExceptionInformation[i] = a[i];
    }
    var ctx = Context64{};
    ctx.Rip = @returnAddress();
    _ = dispatchException(&rec, &ctx);
}

// ============================================================================
// Linux x86_64 sigaction (SA_SIGINFO) -> Windows SEH/VEH Signal Bridge
// ============================================================================

const SIGILL: c_int = 4;
const SIGTRAP: c_int = 5;
const SIGBUS: c_int = 7;
const SIGFPE: c_int = 8;
const SIGSEGV: c_int = 11;
const SA_SIGINFO: c_int = 4;
const SA_NODEFER: c_int = 0x40000000;

const SigSet = extern struct { val: [16]u64 = @splat(0) };

const SigInfo = extern struct {
    si_signo: c_int,
    si_errno: c_int,
    si_code: c_int,
    _pad0: c_int,
    si_addr: ?*anyopaque,
    _rest: [104]u8,
};

// Linux x86_64 glibc ucontext_t mcontext.gregs offset = 40 bytes (uc_flags=8, uc_link=8, uc_stack=24)
const LinuxUContext64 = extern struct {
    uc_flags: u64,
    uc_link: ?*anyopaque,
    ss_sp: ?*anyopaque,
    ss_flags: c_int,
    _pad0: c_int,
    ss_size: usize,
    gregs: [23]i64, // REG_R8..REG_CR2
};

// Linux x86_64 gregset_t indices
const REG_R8 = 0;
const REG_R9 = 1;
const REG_R10 = 2;
const REG_R11 = 3;
const REG_R12 = 4;
const REG_R13 = 5;
const REG_R14 = 6;
const REG_R15 = 7;
const REG_RDI = 8;
const REG_RSI = 9;
const REG_RBP = 10;
const REG_RBX = 11;
const REG_RDX = 12;
const REG_RAX = 13;
const REG_RCX = 14;
const REG_RSP = 15;
const REG_RIP = 16;
const REG_EFL = 17;

const SigAction = extern struct {
    sa_sigaction: ?*const fn (c_int, *SigInfo, ?*anyopaque) callconv(.c) void = null,
    sa_mask: SigSet = .{},
    sa_flags: c_int = 0,
    sa_restorer: ?*const fn () callconv(.c) void = null,
};

extern "c" fn sigaction(signum: c_int, act: ?*const SigAction, oldact: ?*SigAction) c_int;
extern "c" fn _exit(status: c_int) noreturn;

var g_signals_installed: bool = false;

fn linuxSignalHandler(sig: c_int, info: *SigInfo, uctx_raw: ?*anyopaque) callconv(.c) void {
    if (builtin.cpu.arch != .x86_64 or uctx_raw == null) _exit(128 + sig);
    const uc: *LinuxUContext64 = @ptrCast(@alignCast(uctx_raw.?));

    const win_code: u32 = switch (sig) {
        SIGSEGV, SIGBUS => EXCEPTION_ACCESS_VIOLATION,
        SIGFPE => EXCEPTION_INT_DIVIDE_BY_ZERO,
        SIGILL => EXCEPTION_ILLEGAL_INSTRUCTION,
        SIGTRAP => EXCEPTION_BREAKPOINT,
        else => EXCEPTION_ACCESS_VIOLATION,
    };

    var ctx = Context64{
        .Rax = @bitCast(uc.gregs[REG_RAX]),
        .Rcx = @bitCast(uc.gregs[REG_RCX]),
        .Rdx = @bitCast(uc.gregs[REG_RDX]),
        .Rbx = @bitCast(uc.gregs[REG_RBX]),
        .Rsp = @bitCast(uc.gregs[REG_RSP]),
        .Rbp = @bitCast(uc.gregs[REG_RBP]),
        .Rsi = @bitCast(uc.gregs[REG_RSI]),
        .Rdi = @bitCast(uc.gregs[REG_RDI]),
        .R8 = @bitCast(uc.gregs[REG_R8]),
        .R9 = @bitCast(uc.gregs[REG_R9]),
        .R10 = @bitCast(uc.gregs[REG_R10]),
        .R11 = @bitCast(uc.gregs[REG_R11]),
        .R12 = @bitCast(uc.gregs[REG_R12]),
        .R13 = @bitCast(uc.gregs[REG_R13]),
        .R14 = @bitCast(uc.gregs[REG_R14]),
        .R15 = @bitCast(uc.gregs[REG_R15]),
        .Rip = @bitCast(uc.gregs[REG_RIP]),
        .EFlags = @truncate(@as(u64, @bitCast(uc.gregs[REG_EFL]))),
    };

    var rec = ExceptionRecord{
        .ExceptionCode = win_code,
        .ExceptionFlags = 0,
        .ExceptionAddress = @intCast(ctx.Rip),
        .NumberParameters = if (sig == SIGSEGV or sig == SIGBUS) 2 else 0,
    };
    if (sig == SIGSEGV or sig == SIGBUS) {
        rec.ExceptionInformation[0] = 0; // read violation default
        rec.ExceptionInformation[1] = if (info.si_addr) |a| @intFromPtr(a) else 0;
    }

    if (dispatchException(&rec, &ctx)) {
        uc.gregs[REG_RAX] = @bitCast(ctx.Rax);
        uc.gregs[REG_RCX] = @bitCast(ctx.Rcx);
        uc.gregs[REG_RDX] = @bitCast(ctx.Rdx);
        uc.gregs[REG_RBX] = @bitCast(ctx.Rbx);
        uc.gregs[REG_RSP] = @bitCast(ctx.Rsp);
        uc.gregs[REG_RBP] = @bitCast(ctx.Rbp);
        uc.gregs[REG_RSI] = @bitCast(ctx.Rsi);
        uc.gregs[REG_RDI] = @bitCast(ctx.Rdi);
        uc.gregs[REG_R8] = @bitCast(ctx.R8);
        uc.gregs[REG_R9] = @bitCast(ctx.R9);
        uc.gregs[REG_R10] = @bitCast(ctx.R10);
        uc.gregs[REG_R11] = @bitCast(ctx.R11);
        uc.gregs[REG_R12] = @bitCast(ctx.R12);
        uc.gregs[REG_R13] = @bitCast(ctx.R13);
        uc.gregs[REG_R14] = @bitCast(ctx.R14);
        uc.gregs[REG_R15] = @bitCast(ctx.R15);
        uc.gregs[REG_RIP] = @bitCast(ctx.Rip);
        uc.gregs[REG_EFL] = @intCast(ctx.EFlags);
        return;
    }

    // Unhandled Windows exception: restore default handler so crash diagnostics/core work cleanly.
    var dfl = SigAction{ .sa_sigaction = null, .sa_flags = 0 };
    _ = sigaction(sig, &dfl, null);
}

pub fn installSignalHandlers() void {
    if (builtin.os.tag != .linux or builtin.cpu.arch != .x86_64) return;
    if (g_signals_installed) return;
    g_signals_installed = true;

    const sa = SigAction{
        .sa_sigaction = &linuxSignalHandler,
        .sa_flags = SA_SIGINFO | SA_NODEFER,
    };
    const sigs = [_]c_int{ SIGSEGV, SIGBUS, SIGFPE, SIGILL, SIGTRAP };
    for (sigs) |s| _ = sigaction(s, &sa, null);
}

pub fn resolveSehThunk(func_name: []const u8) ?usize {
    const map = .{
        .{ "RtlAddVectoredExceptionHandler", @intFromPtr(&thunkAddVectoredExceptionHandler) },
        .{ "AddVectoredExceptionHandler", @intFromPtr(&thunkAddVectoredExceptionHandler) },
        .{ "RtlRemoveVectoredExceptionHandler", @intFromPtr(&thunkRemoveVectoredExceptionHandler) },
        .{ "RemoveVectoredExceptionHandler", @intFromPtr(&thunkRemoveVectoredExceptionHandler) },
        .{ "RtlLookupFunctionEntry", @intFromPtr(&thunkRtlLookupFunctionEntry) },
        .{ "RtlAddFunctionTable", @intFromPtr(&thunkRtlAddFunctionTable) },
        .{ "RtlDeleteFunctionTable", @intFromPtr(&thunkRtlDeleteFunctionTable) },
        .{ "RtlVirtualUnwind", @intFromPtr(&thunkRtlVirtualUnwind) },
        .{ "RaiseException", @intFromPtr(&thunkRaiseException) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }
    return null;
}

// ============================================================================
// Unit Tests (including LIVE SIGSEGV -> Windows VEH hardware recovery!)
// ============================================================================

var g_test_veh_caught_code: u32 = 0;
var g_test_veh_fault_addr: usize = 0;
var g_test_recovery_addr: u64 = 0;

fn testVehHandler(ep: *ExceptionPointers) callconv(win64_cc) i32 {
    g_test_veh_caught_code = ep.ExceptionRecord.ExceptionCode;
    if (ep.ExceptionRecord.ExceptionCode == EXCEPTION_ACCESS_VIOLATION) {
        g_test_veh_fault_addr = ep.ExceptionRecord.ExceptionInformation[1];
        ep.ContextRecord.Rip = g_test_recovery_addr;
        ep.ContextRecord.Rax = 0x564F444B;
        return EXCEPTION_CONTINUE_EXECUTION;
    }
    return EXCEPTION_CONTINUE_SEARCH;
}

test "SEH .pdata binary search, RtlVirtualUnwind, RaiseException, and live SIGSEGV VEH recovery" {
    // 1. .pdata lookup
    const base: usize = 0x140000000;
    const funcs = [_]RuntimeFunction{
        .{ .BeginAddress = 0x1000, .EndAddress = 0x1080, .UnwindData = 0x2000 },
        .{ .BeginAddress = 0x1100, .EndAddress = 0x1200, .UnwindData = 0x2020 },
    };
    try std.testing.expectEqual(@as(u8, 1), thunkRtlAddFunctionTable(&funcs, funcs.len, base));
    var out_base: usize = 0;
    const found = thunkRtlLookupFunctionEntry(base + 0x1140, &out_base, null);
    try std.testing.expect(found != null);
    try std.testing.expectEqual(base, out_base);
    try std.testing.expectEqual(@as(u32, 0x1100), found.?.BeginAddress);
    try std.testing.expectEqual(@as(u8, 1), thunkRtlDeleteFunctionTable(&funcs));

    // 2. RaiseException -> VEH callback
    g_test_veh_caught_code = 0;
    const cookie = thunkAddVectoredExceptionHandler(1, &testVehHandler);
    try std.testing.expect(cookie != 0);
    defer _ = thunkRemoveVectoredExceptionHandler(cookie);

    thunkRaiseException(0xE06D7363, 0, 0, null); // MSVC C++ exception code
    try std.testing.expectEqual(@as(u32, 0xE06D7363), g_test_veh_caught_code);

    // 3. Live hardware SIGSEGV -> Windows EXCEPTION_ACCESS_VIOLATION -> Rip redirect & recovery!
    if (builtin.os.tag == .linux and builtin.cpu.arch == .x86_64) {
        installSignalHandlers();
        g_test_veh_caught_code = 0;
        g_test_veh_fault_addr = 0;
        const recovered: u64 = asm volatile (
            \\ leaq 1f(%%rip), %%rdx
            \\ movq %%rdx, (%%r8)
            \\ xorq %%rax, %%rax
            \\ movq 0x42(%%rax), %%rcx
            \\ 1:
            : [ret] "={rax}" (-> u64),
            : [rec_ptr] "{r8}" (&g_test_recovery_addr),
            : .{ .rcx = true, .rdx = true, .memory = true });
        try std.testing.expectEqual(EXCEPTION_ACCESS_VIOLATION, g_test_veh_caught_code);
        try std.testing.expectEqual(@as(usize, 0x42), g_test_veh_fault_addr);
        try std.testing.expectEqual(@as(u64, 0x564F444B), recovered);
    }
}
