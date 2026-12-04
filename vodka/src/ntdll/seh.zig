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
// Catching raw Linux SIGSEGV and dressing it up in a crisp Windows EXCEPTION_POINTERS tuxedo so .pdata unwind handlers don't immediately shit the bed and die.
pub const EXCEPTION_ACCESS_VIOLATION: u32 = 0xC0000005;
pub const EXCEPTION_IN_PAGE_ERROR: u32 = 0xC0000006;
pub const EXCEPTION_ILLEGAL_INSTRUCTION: u32 = 0xC000001D;
pub const EXCEPTION_BREAKPOINT: u32 = 0x80000003;
pub const EXCEPTION_SINGLE_STEP: u32 = 0x80000004;
pub const EXCEPTION_INT_DIVIDE_BY_ZERO: u32 = 0xC0000094;
pub const EXCEPTION_FLT_DIVIDE_BY_ZERO: u32 = 0xC000008E;
pub const EXCEPTION_NONCONTINUABLE: u32 = 0x00000001;
pub const EXCEPTION_UNWINDING: u32 = 0x00000002;
pub const EXCEPTION_EXIT_UNWIND: u32 = 0x00000004;
pub const EXCEPTION_TARGET_UNWIND: u32 = 0x00000040;
pub const STATUS_UNWIND: u32 = 0xC0000027;
pub const STATUS_LONGJUMP: u32 = 0x80000026;
pub const STATUS_UNWIND_CONSOLIDATE: u32 = 0x80000029;

pub const ExceptionContinueExecution: u32 = 0;
pub const ExceptionContinueSearch: u32 = 1;
pub const ExceptionNestedException: u32 = 2;
pub const ExceptionCollidedUnwind: u32 = 3;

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
pub const CONTEXT_FLOATING_POINT: u32 = CONTEXT_AMD64 | 0x0008;
pub const CONTEXT_DEBUG_REGISTERS: u32 = CONTEXT_AMD64 | 0x0010;
pub const CONTEXT_FULL: u32 = CONTEXT_CONTROL | CONTEXT_INTEGER | CONTEXT_FLOATING_POINT;

pub const ExceptionRecord = extern struct {
    ExceptionCode: u32 = 0,
    ExceptionFlags: u32 = 0,
    ExceptionRecord: ?*ExceptionRecord = null,
    ExceptionAddress: usize = 0,
    NumberParameters: u32 = 0,
    _pad: u32 = 0,
    ExceptionInformation: [15]usize = @splat(0),
};

/// Exact Microsoft Windows x64 _JUMP_BUFFER layout (256 bytes, passed via
/// ExceptionInformation[0] for STATUS_LONGJUMP).
pub const JumpBuffer64 = extern struct {
    Frame: u64 = 0, // 0x00
    Rbx: u64 = 0, // 0x08
    Rsp: u64 = 0, // 0x10
    Rbp: u64 = 0, // 0x18
    Rsi: u64 = 0, // 0x20
    Rdi: u64 = 0, // 0x28
    R12: u64 = 0, // 0x30
    R13: u64 = 0, // 0x38
    R14: u64 = 0, // 0x40
    R15: u64 = 0, // 0x48
    Rip: u64 = 0, // 0x50
    MxCsr: u32 = 0x1F80, // 0x58
    FpCsr: u16 = 0x027F, // 0x5C
    Spare: u16 = 0, // 0x5E
    Xmm6_15: [10 * 16]u8 = @splat(0), // 0x60 .. 0x100
};

comptime {
    if (@offsetOf(JumpBuffer64, "Frame") != 0x00) @compileError("JumpBuffer64.Frame offset mismatch");
    if (@offsetOf(JumpBuffer64, "Rip") != 0x50) @compileError("JumpBuffer64.Rip offset mismatch");
    if (@offsetOf(JumpBuffer64, "MxCsr") != 0x58) @compileError("JumpBuffer64.MxCsr offset mismatch");
    if (@offsetOf(JumpBuffer64, "Xmm6_15") != 0x60) @compileError("JumpBuffer64.Xmm6_15 offset mismatch");
    if (@sizeOf(JumpBuffer64) != 0x100) @compileError("JumpBuffer64 size mismatch");
}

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
    if (@offsetOf(Context64, "EFlags") != 0x44) @compileError("Context64.EFlags offset mismatch");
    if (@offsetOf(Context64, "Rax") != 0x78) @compileError("Context64.Rax offset mismatch");
    if (@offsetOf(Context64, "Rsp") != 0x98) @compileError("Context64.Rsp offset mismatch");
    if (@offsetOf(Context64, "Rip") != 0xF8) @compileError("Context64.Rip offset mismatch");
    if (@offsetOf(Context64, "FltSave") != 0x100) @compileError("Context64.FltSave offset mismatch");
    if (@sizeOf(Context64) != 1232) @compileError("Context64 total size must be 1232 bytes");
}

pub const DispatcherContext = extern struct {
    ControlPc: u64 = 0,
    ImageBase: u64 = 0,
    FunctionEntry: ?*const RuntimeFunction = null,
    EstablisherFrame: u64 = 0,
    TargetIp: u64 = 0,
    ContextRecord: ?*Context64 = null,
    LanguageHandler: ?*const anyopaque = null,
    HandlerData: ?*anyopaque = null,
    HistoryTable: ?*anyopaque = null,
    ScopeIndex: u32 = 0,
    Fill0: u32 = 0,
};

comptime {
    if (@sizeOf(DispatcherContext) != 0x50) @compileError("DispatcherContext size mismatch");
}

pub const ExceptionRoutineFn = *const fn (
    *ExceptionRecord,
    u64,
    *Context64,
    *DispatcherContext,
) callconv(win64_cc) u32;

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

/// Real Windows x64 RtlVirtualUnwind decoding .xdata UNWIND_INFO opcodes (including XMM128 & CHAININFO).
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
    var fe = func_entry_opt orelse return null;
    if (image_base < 0x10000 or @intFromPtr(fe) < 0x10000 or ctx.Rsp < 0x10000) {
        ctx.Rip = 0;
        return null;
    }

    var primary_hdr: *const UnwindInfoHeader = @ptrFromInt(image_base + (fe.UnwindData & ~@as(u32, 1)));
    var primary_uw_addr: usize = image_base + (fe.UnwindData & ~@as(u32, 1));
    var establisher_set = false;
    var establisher: u64 = ctx.Rsp;
    var is_chained = false;
    var chain_depth: usize = 0;

    while (chain_depth < 16) : (chain_depth += 1) {
        const uw_addr = image_base + (fe.UnwindData & ~@as(u32, 1));
        const hdr: *const UnwindInfoHeader = @ptrFromInt(uw_addr);
        const codes: [*]const UnwindCode = @ptrFromInt(uw_addr + @sizeOf(UnwindInfoHeader));
        if (!is_chained) {
            primary_hdr = hdr;
            primary_uw_addr = uw_addr;
        }

        const func_offset: usize = if (is_chained) std.math.maxInt(usize) else (control_pc -| (image_base + fe.BeginAddress));
        const frame_reg = hdr.frameRegister();
        const cur_establisher: u64 = if (frame_reg != 0)
            ctx.gpRegPtr(frame_reg).* -% (@as(u64, hdr.frameOffset()) * 16)
        else
            ctx.Rsp;
        if (!establisher_set) {
            establisher = cur_establisher;
            establisher_set = true;
        }

        var i: usize = 0;
        while (i < hdr.count_of_codes) {
            const code = codes[i];
            const op = code.op();
            const info = code.info();
            const in_prolog_executed = func_offset >= code.code_offset;

            switch (op) {
                UWOP_PUSH_NONVOL => {
                    if (in_prolog_executed) {
                        if (ctx.Rsp < 0x10000) {
                            ctx.Rip = 0;
                            return null;
                        }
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
                            const addr: usize = @intCast(ctx.Rsp +% @as(u64, off_slots.*) * 8);
                            if (addr >= 0x10000) {
                                const val: *const u64 = @ptrFromInt(addr);
                                ctx.gpRegPtr(info).* = val.*;
                            }
                        }
                        i += 2;
                    } else i += 1;
                },
                UWOP_SAVE_NONVOL_FAR => {
                    if (i + 2 < hdr.count_of_codes) {
                        if (in_prolog_executed) {
                            const off_bytes: *const align(1) u32 = @ptrCast(&codes[i + 1]);
                            const addr: usize = @intCast(ctx.Rsp +% off_bytes.*);
                            if (addr >= 0x10000) {
                                const val: *const u64 = @ptrFromInt(addr);
                                ctx.gpRegPtr(info).* = val.*;
                            }
                        }
                        i += 3;
                    } else i += 1;
                },
                UWOP_SAVE_XMM128 => {
                    if (i + 1 < hdr.count_of_codes) {
                        if (in_prolog_executed) {
                            const off_slots: *const align(1) u16 = @ptrCast(&codes[i + 1]);
                            const addr: usize = @intCast(ctx.Rsp +% @as(u64, off_slots.*) * 16);
                            if (addr >= 0x10000) {
                                const src: [*]const u8 = @ptrFromInt(addr);
                                @memcpy(ctx.FltSave[0xA0 + @as(usize, info) * 16 ..][0..16], src[0..16]);
                            }
                        }
                        i += 2;
                    } else i += 1;
                },
                UWOP_SAVE_XMM128_FAR => {
                    if (i + 2 < hdr.count_of_codes) {
                        if (in_prolog_executed) {
                            const off_bytes: *const align(1) u32 = @ptrCast(&codes[i + 1]);
                            const addr: usize = @intCast(ctx.Rsp +% off_bytes.*);
                            if (addr >= 0x10000) {
                                const src: [*]const u8 = @ptrFromInt(addr);
                                @memcpy(ctx.FltSave[0xA0 + @as(usize, info) * 16 ..][0..16], src[0..16]);
                            }
                        }
                        i += 3;
                    } else i += 1;
                },
                UWOP_PUSH_MACHFRAME => {
                    if (in_prolog_executed) {
                        const err_off: u64 = if (info != 0) 8 else 0;
                        const frame_ptr: usize = @intCast(ctx.Rsp +% err_off);
                        const rip_p: *const u64 = @ptrFromInt(frame_ptr);
                        const rsp_p: *const u64 = @ptrFromInt(frame_ptr + 24);
                        ctx.Rip = rip_p.*;
                        ctx.Rsp = rsp_p.*;
                    }
                    if (establisher_frame_out) |ef| ef.* = @intCast(establisher);
                    if (handler_data_out) |hd| hd.* = null;
                    return null;
                },
                else => i += 1,
            }
        }

        const padded_codes = (hdr.count_of_codes + 1) & ~@as(usize, 1);
        const tail_addr = uw_addr + @sizeOf(UnwindInfoHeader) + padded_codes * @sizeOf(UnwindCode);
        if ((hdr.flags() & UNW_FLAG_CHAININFO) != 0) {
            fe = @ptrFromInt(tail_addr);
            is_chained = true;
            continue;
        }
        primary_hdr = hdr;
        primary_uw_addr = uw_addr;
        break;
    }

    if (establisher_frame_out) |ef| ef.* = @intCast(establisher);

    // Pop return address from unwound stack
    if (ctx.Rsp < 0x10000) {
        ctx.Rip = 0;
        return null;
    }
    const ret_ptr: *const u64 = @ptrFromInt(@as(usize, @intCast(ctx.Rsp)));
    ctx.Rip = ret_ptr.*;
    ctx.Rsp +%= 8;

    const padded_codes = (primary_hdr.count_of_codes + 1) & ~@as(usize, 1);
    const handler_rva_addr = primary_uw_addr + @sizeOf(UnwindInfoHeader) + padded_codes * @sizeOf(UnwindCode);
    const fl = primary_hdr.flags();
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

threadlocal var tls_active_exc_ctx: ?*const Context64 = null;
threadlocal var tls_consolidate_stack: [8]Context64 = undefined;
threadlocal var tls_consolidate_depth: usize = 0;

/// Restore full Win64 x86_64 register context (GP + XMM0..15 + RSP + RIP) and jump directly to ctx.Rip.
fn vodkaRestoreContextAsm(ctx: *const Context64) callconv(.c) noreturn {
    if (builtin.cpu.arch == .x86_64) {
        asm volatile (
            \\ movups 0x1A0(%%rdi), %%xmm0
            \\ movups 0x1B0(%%rdi), %%xmm1
            \\ movups 0x1C0(%%rdi), %%xmm2
            \\ movups 0x1D0(%%rdi), %%xmm3
            \\ movups 0x1E0(%%rdi), %%xmm4
            \\ movups 0x1F0(%%rdi), %%xmm5
            \\ movups 0x200(%%rdi), %%xmm6
            \\ movups 0x210(%%rdi), %%xmm7
            \\ movups 0x220(%%rdi), %%xmm8
            \\ movups 0x230(%%rdi), %%xmm9
            \\ movups 0x240(%%rdi), %%xmm10
            \\ movups 0x250(%%rdi), %%xmm11
            \\ movups 0x260(%%rdi), %%xmm12
            \\ movups 0x270(%%rdi), %%xmm13
            \\ movups 0x280(%%rdi), %%xmm14
            \\ movups 0x290(%%rdi), %%xmm15
            \\ movq 0x78(%%rdi), %%rax
            \\ movq 0x80(%%rdi), %%rcx
            \\ movq 0x88(%%rdi), %%rdx
            \\ movq 0x90(%%rdi), %%rbx
            \\ movq 0xA0(%%rdi), %%rbp
            \\ movq 0xA8(%%rdi), %%rsi
            \\ movq 0xB8(%%rdi), %%r8
            \\ movq 0xC0(%%rdi), %%r9
            \\ movq 0xC8(%%rdi), %%r10
            \\ movq 0xD0(%%rdi), %%r11
            \\ movq 0xD8(%%rdi), %%r12
            \\ movq 0xE0(%%rdi), %%r13
            \\ movq 0xE8(%%rdi), %%r14
            \\ movq 0xF0(%%rdi), %%r15
            \\ movq 0x98(%%rdi), %%rsp
            \\ pushq 0xF8(%%rdi)
            \\ movq 0xB0(%%rdi), %%rdi
            \\ ret
            :
            : [ctx] "{rdi}" (ctx),
            : .{ .memory = true });
    }
    _exit(127);
}

pub fn thunkRtlRestoreContext(ctx_opt: ?*Context64, exc_opt: ?*ExceptionRecord) callconv(win64_cc) void {
    const ctx = ctx_opt orelse return;
    tls_active_exc_ctx = null;
    if (exc_opt) |er| {
        if (er.ExceptionCode == STATUS_LONGJUMP and er.NumberParameters >= 1 and er.ExceptionInformation[0] != 0) {
            const jb: *const JumpBuffer64 = @ptrFromInt(er.ExceptionInformation[0]);
            ctx.Rbx = jb.Rbx;
            ctx.Rsp = jb.Rsp;
            ctx.Rbp = jb.Rbp;
            ctx.Rsi = jb.Rsi;
            ctx.Rdi = jb.Rdi;
            ctx.R12 = jb.R12;
            ctx.R13 = jb.R13;
            ctx.R14 = jb.R14;
            ctx.R15 = jb.R15;
            ctx.Rip = jb.Rip;
            ctx.MxCsr = jb.MxCsr;
            @memcpy(ctx.FltSave[0x100..0x1A0], &jb.Xmm6_15);
        } else if (er.ExceptionCode == STATUS_UNWIND_CONSOLIDATE and er.NumberParameters >= 1 and er.ExceptionInformation[0] != 0) {
            const ConsolidateFn = *const fn (*ExceptionRecord) callconv(win64_cc) u64;
            const cb: ConsolidateFn = @ptrFromInt(er.ExceptionInformation[0]);
            const pushed = tls_consolidate_depth < tls_consolidate_stack.len;
            if (pushed) {
                tls_consolidate_stack[tls_consolidate_depth] = ctx.*;
                tls_consolidate_depth += 1;
            }
            defer if (pushed and tls_consolidate_depth > 0) {
                tls_consolidate_depth -= 1;
            };
            const next_rip = cb(er);
            ctx.Rip = next_rip;
        }
    }
    while (tls_consolidate_depth > 0 and tls_consolidate_stack[tls_consolidate_depth - 1].Rsp <= ctx.Rsp) {
        tls_consolidate_depth -= 1;
    }
    if (builtin.cpu.arch == .x86_64) {
        vodkaRestoreContextAsm(ctx);
    }
}

/// Real x86_64 Windows RtlCaptureContext (Win64 naked entry: rcx = *Context64).
pub fn thunkRtlCaptureContextEntry() callconv(.naked) void {
    if (builtin.cpu.arch == .x86_64) {
        asm volatile (
            \\ movq %%rax, 0x78(%%rcx)
            \\ movq %%rcx, 0x80(%%rcx)
            \\ movq %%rdx, 0x88(%%rcx)
            \\ movq %%rbx, 0x90(%%rcx)
            \\ leaq 8(%%rsp), %%rax
            \\ movq %%rax, 0x98(%%rcx)
            \\ movq %%rbp, 0xA0(%%rcx)
            \\ movq %%rsi, 0xA8(%%rcx)
            \\ movq %%rdi, 0xB0(%%rcx)
            \\ movq %%r8,  0xB8(%%rcx)
            \\ movq %%r9,  0xC0(%%rcx)
            \\ movq %%r10, 0xC8(%%rcx)
            \\ movq %%r11, 0xD0(%%rcx)
            \\ movq %%r12, 0xD8(%%rcx)
            \\ movq %%r13, 0xE0(%%rcx)
            \\ movq %%r14, 0xE8(%%rcx)
            \\ movq %%r15, 0xF0(%%rcx)
            \\ movq (%%rsp), %%rax
            \\ movq %%rax, 0xF8(%%rcx)
            \\ pushfq
            \\ popq %%rax
            \\ movl %%eax, 0x44(%%rcx)
            \\ movl $0x0010000F, 0x30(%%rcx)
            \\ movups %%xmm0,  0x1A0(%%rcx)
            \\ movups %%xmm1,  0x1B0(%%rcx)
            \\ movups %%xmm2,  0x1C0(%%rcx)
            \\ movups %%xmm3,  0x1D0(%%rcx)
            \\ movups %%xmm4,  0x1E0(%%rcx)
            \\ movups %%xmm5,  0x1F0(%%rcx)
            \\ movups %%xmm6,  0x200(%%rcx)
            \\ movups %%xmm7,  0x210(%%rcx)
            \\ movups %%xmm8,  0x220(%%rcx)
            \\ movups %%xmm9,  0x230(%%rcx)
            \\ movups %%xmm10, 0x240(%%rcx)
            \\ movups %%xmm11, 0x250(%%rcx)
            \\ movups %%xmm12, 0x260(%%rcx)
            \\ movups %%xmm13, 0x270(%%rcx)
            \\ movups %%xmm14, 0x280(%%rcx)
            \\ movups %%xmm15, 0x290(%%rcx)
            \\ movq 0x78(%%rcx), %%rax
            \\ ret
        );
    } else {
        unreachable;
    }
}

/// Frame-based Windows x64 SEH dispatch (walks .pdata/.xdata invoking __CxxFrameHandler3/4 / __C_specific_handler).
pub fn rtlDispatchException(rec: *ExceptionRecord, orig_ctx: *Context64) bool {
    const prev_active = tls_active_exc_ctx;
    tls_active_exc_ctx = orig_ctx;
    defer tls_active_exc_ctx = prev_active;

    var walk_ctx = orig_ctx.*;
    var cons_idx: usize = tls_consolidate_depth;
    var depth: usize = 0;
    while (depth < 256) : (depth += 1) {
        if (walk_ctx.Rip < 0x10000 or walk_ctx.Rsp < 0x10000) break;
        var img_base: usize = 0;
        const frame_pc: usize = @intCast(walk_ctx.Rip);
        const rf = thunkRtlLookupFunctionEntry(frame_pc, &img_base, null);
        if (rf == null) {
            if (cons_idx > 0) {
                cons_idx -= 1;
                walk_ctx = tls_consolidate_stack[cons_idx];
                continue;
            }
            const ret_ptr: *const u64 = @ptrFromInt(@as(usize, @intCast(walk_ctx.Rsp)));
            walk_ctx.Rip = ret_ptr.*;
            walk_ctx.Rsp +%= 8;
            continue;
        }
        var handler_data: ?*anyopaque = null;
        var establisher: usize = 0;
        const handler_raw = thunkRtlVirtualUnwind(
            UNW_FLAG_EHANDLER,
            img_base,
            frame_pc,
            rf,
            &walk_ctx,
            &handler_data,
            &establisher,
            null,
        );
        if (handler_raw) |hptr| {
            var dc = DispatcherContext{
                .ControlPc = frame_pc,
                .ImageBase = img_base,
                .FunctionEntry = rf,
                .EstablisherFrame = establisher,
                .TargetIp = 0,
                .ContextRecord = &walk_ctx,
                .LanguageHandler = hptr,
                .HandlerData = handler_data,
                .HistoryTable = null,
                .ScopeIndex = 0,
            };
            const routine: ExceptionRoutineFn = @ptrCast(@alignCast(hptr));
            const disp = routine(rec, establisher, orig_ctx, &dc);
            if (disp == ExceptionContinueExecution) {
                return true;
            }
        }
    }
    return false;
}

const UnwindExArgs = extern struct {
    target_frame: u64,
    target_ip: u64,
    exc_rec: ?*ExceptionRecord,
    return_value: u64,
    ctx_rec: ?*Context64,
    history_table: ?*anyopaque,
};

export fn vodkaRtlUnwindExImpl(args: *const UnwindExArgs, captured_ctx: *Context64) callconv(.c) void {
    var local_rec = ExceptionRecord{
        .ExceptionCode = STATUS_UNWIND,
        .ExceptionFlags = 0,
        .ExceptionAddress = @intCast(captured_ctx.Rip),
        .NumberParameters = 0,
    };
    const rec = args.exc_rec orelse &local_rec;
    rec.ExceptionFlags |= EXCEPTION_UNWINDING;
    if (args.target_frame == 0) rec.ExceptionFlags |= EXCEPTION_EXIT_UNWIND;

    var cur_ctx = captured_ctx.*;
    var bridged_to_exc = false;
    var cons_idx: usize = tls_consolidate_depth;
    var depth: usize = 0;

    while (depth < 256) : (depth += 1) {
        if (cur_ctx.Rip < 0x10000 or cur_ctx.Rsp < 0x10000) break;
        var img_base: usize = 0;
        const frame_pc: usize = @intCast(cur_ctx.Rip);
        const rf = thunkRtlLookupFunctionEntry(frame_pc, &img_base, args.history_table);
        if (rf == null) {
            // Seamlessly bridge across ntdll.so ELF dispatch frames back to the captured PE64 context!
            if (!bridged_to_exc) {
                if (tls_active_exc_ctx) |exc_ctx| {
                    cur_ctx = exc_ctx.*;
                    bridged_to_exc = true;
                    continue;
                }
            }
            if (cons_idx > 0) {
                cons_idx -= 1;
                cur_ctx = tls_consolidate_stack[cons_idx];
                continue;
            }
            if (args.target_frame != 0 and cur_ctx.Rsp >= args.target_frame) break;
            const ret_ptr: *const u64 = @ptrFromInt(@as(usize, @intCast(cur_ctx.Rsp)));
            cur_ctx.Rip = ret_ptr.*;
            cur_ctx.Rsp +%= 8;
            continue;
        }

        var next_ctx = cur_ctx;
        var handler_data: ?*anyopaque = null;
        var establisher: usize = 0;
        const handler_raw = thunkRtlVirtualUnwind(
            UNW_FLAG_UHANDLER,
            img_base,
            frame_pc,
            rf,
            &next_ctx,
            &handler_data,
            &establisher,
            null,
        );

        if (args.target_frame != 0 and establisher > args.target_frame) break;
        const is_target = args.target_frame != 0 and establisher == args.target_frame;
        if (is_target) {
            rec.ExceptionFlags |= EXCEPTION_TARGET_UNWIND;
        }

        if (handler_raw) |hptr| {
            var dc = DispatcherContext{
                .ControlPc = frame_pc,
                .ImageBase = img_base,
                .FunctionEntry = rf,
                .EstablisherFrame = establisher,
                .TargetIp = args.target_ip,
                .ContextRecord = if (is_target) &cur_ctx else &next_ctx,
                .LanguageHandler = hptr,
                .HandlerData = handler_data,
                .HistoryTable = args.history_table,
                .ScopeIndex = 0,
            };
            const routine: ExceptionRoutineFn = @ptrCast(@alignCast(hptr));
            _ = routine(rec, establisher, if (is_target) &cur_ctx else &next_ctx, &dc);
        }

        if (is_target) {
            var restore_ctx = cur_ctx;
            restore_ctx.Rax = args.return_value;
            if (rec.ExceptionCode != STATUS_UNWIND_CONSOLIDATE) {
                restore_ctx.Rip = args.target_ip;
            }
            if (args.ctx_rec) |out_c| out_c.* = restore_ctx;
            thunkRtlRestoreContext(if (args.ctx_rec) |out_c| out_c else &restore_ctx, rec);
            return;
        }

        cur_ctx = next_ctx;
    }

    // Fallback: restore directly if target_frame wasn't matched.
    cur_ctx.Rax = args.return_value;
    if (rec.ExceptionCode != STATUS_UNWIND_CONSOLIDATE and args.target_ip != 0) {
        cur_ctx.Rip = args.target_ip;
    }
    if (args.ctx_rec) |out_c| out_c.* = cur_ctx;
    thunkRtlRestoreContext(if (args.ctx_rec) |out_c| out_c else &cur_ctx, rec);
}

/// Real x86_64 Windows RtlUnwindEx (Win64 naked entry capturing exact caller registers).
pub fn thunkRtlUnwindExEntry() callconv(.naked) void {
    if (builtin.cpu.arch == .x86_64) {
        asm volatile (
            \\ subq $0x538, %%rsp
            \\ movq %%rcx, 0x00(%%rsp)
            \\ movq %%rdx, 0x08(%%rsp)
            \\ movq %%r8,  0x10(%%rsp)
            \\ movq %%r9,  0x18(%%rsp)
            \\ movq 0x560(%%rsp), %%rax
            \\ movq %%rax, 0x20(%%rsp)
            \\ movq 0x568(%%rsp), %%rax
            \\ movq %%rax, 0x28(%%rsp)
            \\ movq %%rax, 0xA8(%%rsp)
            \\ movq %%rcx, 0xB0(%%rsp)
            \\ movq %%rdx, 0xB8(%%rsp)
            \\ movq %%rbx, 0xC0(%%rsp)
            \\ leaq 0x540(%%rsp), %%rax
            \\ movq %%rax, 0xC8(%%rsp)
            \\ movq %%rbp, 0xD0(%%rsp)
            \\ movq %%rsi, 0xD8(%%rsp)
            \\ movq %%rdi, 0xE0(%%rsp)
            \\ movq %%r8,  0xE8(%%rsp)
            \\ movq %%r9,  0xF0(%%rsp)
            \\ movq %%r10, 0xF8(%%rsp)
            \\ movq %%r11, 0x100(%%rsp)
            \\ movq %%r12, 0x108(%%rsp)
            \\ movq %%r13, 0x110(%%rsp)
            \\ movq %%r14, 0x118(%%rsp)
            \\ movq %%r15, 0x120(%%rsp)
            \\ movq 0x538(%%rsp), %%rax
            \\ movq %%rax, 0x128(%%rsp)
            \\ pushfq
            \\ popq %%rax
            \\ movl %%eax, 0x74(%%rsp)
            \\ movl $0x0010000F, 0x60(%%rsp)
            \\ movups %%xmm0,  0x1D0(%%rsp)
            \\ movups %%xmm1,  0x1E0(%%rsp)
            \\ movups %%xmm2,  0x1F0(%%rsp)
            \\ movups %%xmm3,  0x200(%%rsp)
            \\ movups %%xmm4,  0x210(%%rsp)
            \\ movups %%xmm5,  0x220(%%rsp)
            \\ movups %%xmm6,  0x230(%%rsp)
            \\ movups %%xmm7,  0x240(%%rsp)
            \\ movups %%xmm8,  0x250(%%rsp)
            \\ movups %%xmm9,  0x260(%%rsp)
            \\ movups %%xmm10, 0x270(%%rsp)
            \\ movups %%xmm11, 0x280(%%rsp)
            \\ movups %%xmm12, 0x290(%%rsp)
            \\ movups %%xmm13, 0x2A0(%%rsp)
            \\ movups %%xmm14, 0x2B0(%%rsp)
            \\ movups %%xmm15, 0x2C0(%%rsp)
            \\ movq %%rsp, %%rdi
            \\ leaq 0x30(%%rsp), %%rsi
            \\ call vodkaRtlUnwindExImpl@PLT
            \\ movq 0xC0(%%rsp), %%rbx
            \\ movq 0xD0(%%rsp), %%rbp
            \\ movq 0xD8(%%rsp), %%rsi
            \\ movq 0xE0(%%rsp), %%rdi
            \\ movq 0x108(%%rsp), %%r12
            \\ movq 0x110(%%rsp), %%r13
            \\ movq 0x118(%%rsp), %%r14
            \\ movq 0x120(%%rsp), %%r15
            \\ movups 0x230(%%rsp), %%xmm6
            \\ movups 0x240(%%rsp), %%xmm7
            \\ movups 0x250(%%rsp), %%xmm8
            \\ movups 0x260(%%rsp), %%xmm9
            \\ movups 0x270(%%rsp), %%xmm10
            \\ movups 0x280(%%rsp), %%xmm11
            \\ movups 0x290(%%rsp), %%xmm12
            \\ movups 0x2A0(%%rsp), %%xmm13
            \\ movups 0x2B0(%%rsp), %%xmm14
            \\ movups 0x2C0(%%rsp), %%xmm15
            \\ addq $0x538, %%rsp
            \\ ret
        );
    } else {
        unreachable;
    }
}

/// Real x86_64 Windows RtlUnwind (4-arg Win64 naked entry capturing exact caller registers).
/// Delegates directly to vodkaRtlUnwindExImpl with ctx_rec=null and history_table=null.
pub fn thunkRtlUnwindEntry() callconv(.naked) void {
    if (builtin.cpu.arch == .x86_64) {
        asm volatile (
            \\ subq $0x538, %%rsp
            \\ movq %%rcx, 0x00(%%rsp)
            \\ movq %%rdx, 0x08(%%rsp)
            \\ movq %%r8,  0x10(%%rsp)
            \\ movq %%r9,  0x18(%%rsp)
            \\ movq $0,    0x20(%%rsp)
            \\ movq $0,    0x28(%%rsp)
            \\ movq %%rax, 0xA8(%%rsp)
            \\ movq %%rcx, 0xB0(%%rsp)
            \\ movq %%rdx, 0xB8(%%rsp)
            \\ movq %%rbx, 0xC0(%%rsp)
            \\ leaq 0x540(%%rsp), %%rax
            \\ movq %%rax, 0xC8(%%rsp)
            \\ movq %%rbp, 0xD0(%%rsp)
            \\ movq %%rsi, 0xD8(%%rsp)
            \\ movq %%rdi, 0xE0(%%rsp)
            \\ movq %%r8,  0xE8(%%rsp)
            \\ movq %%r9,  0xF0(%%rsp)
            \\ movq %%r10, 0xF8(%%rsp)
            \\ movq %%r11, 0x100(%%rsp)
            \\ movq %%r12, 0x108(%%rsp)
            \\ movq %%r13, 0x110(%%rsp)
            \\ movq %%r14, 0x118(%%rsp)
            \\ movq %%r15, 0x120(%%rsp)
            \\ movq 0x538(%%rsp), %%rax
            \\ movq %%rax, 0x128(%%rsp)
            \\ pushfq
            \\ popq %%rax
            \\ movl %%eax, 0x74(%%rsp)
            \\ movl $0x0010000F, 0x60(%%rsp)
            \\ movups %%xmm0,  0x1D0(%%rsp)
            \\ movups %%xmm1,  0x1E0(%%rsp)
            \\ movups %%xmm2,  0x1F0(%%rsp)
            \\ movups %%xmm3,  0x200(%%rsp)
            \\ movups %%xmm4,  0x210(%%rsp)
            \\ movups %%xmm5,  0x220(%%rsp)
            \\ movups %%xmm6,  0x230(%%rsp)
            \\ movups %%xmm7,  0x240(%%rsp)
            \\ movups %%xmm8,  0x250(%%rsp)
            \\ movups %%xmm9,  0x260(%%rsp)
            \\ movups %%xmm10, 0x270(%%rsp)
            \\ movups %%xmm11, 0x280(%%rsp)
            \\ movups %%xmm12, 0x290(%%rsp)
            \\ movups %%xmm13, 0x2A0(%%rsp)
            \\ movups %%xmm14, 0x2B0(%%rsp)
            \\ movups %%xmm15, 0x2C0(%%rsp)
            \\ movq %%rsp, %%rdi
            \\ leaq 0x30(%%rsp), %%rsi
            \\ call vodkaRtlUnwindExImpl@PLT
            \\ movq 0xC0(%%rsp), %%rbx
            \\ movq 0xD0(%%rsp), %%rbp
            \\ movq 0xD8(%%rsp), %%rsi
            \\ movq 0xE0(%%rsp), %%rdi
            \\ movq 0x108(%%rsp), %%r12
            \\ movq 0x110(%%rsp), %%r13
            \\ movq 0x118(%%rsp), %%r14
            \\ movq 0x120(%%rsp), %%r15
            \\ movups 0x230(%%rsp), %%xmm6
            \\ movups 0x240(%%rsp), %%xmm7
            \\ movups 0x250(%%rsp), %%xmm8
            \\ movups 0x260(%%rsp), %%xmm9
            \\ movups 0x270(%%rsp), %%xmm10
            \\ movups 0x280(%%rsp), %%xmm11
            \\ movups 0x290(%%rsp), %%xmm12
            \\ movups 0x2A0(%%rsp), %%xmm13
            \\ movups 0x2B0(%%rsp), %%xmm14
            \\ movups 0x2C0(%%rsp), %%xmm15
            \\ addq $0x538, %%rsp
            \\ ret
        );
    } else {
        unreachable;
    }
}

pub fn thunkRtlUnwind(
    target_frame: usize,
    target_ip: usize,
    exc_rec: ?*ExceptionRecord,
    return_value: usize,
) callconv(win64_cc) void {
    if (builtin.cpu.arch == .x86_64) {
        var ctx = Context64{};
        const args = UnwindExArgs{
            .target_frame = target_frame,
            .target_ip = target_ip,
            .exc_rec = exc_rec,
            .return_value = return_value,
            .ctx_rec = null,
            .history_table = null,
        };
        ctx.Rip = @returnAddress();
        ctx.Rsp = @frameAddress();
        vodkaRtlUnwindExImpl(&args, &ctx);
    }
}

const RaiseExcArgs = extern struct {
    code: u64,
    flags: u64,
    num_args: u64,
    args: ?[*]const usize,
};

export fn vodkaRaiseExceptionImpl(a: *const RaiseExcArgs, ctx: *Context64) callconv(.c) void {
    const code: u32 = @truncate(a.code);
    const flags: u32 = @truncate(a.flags);
    const num_args: u32 = @truncate(a.num_args);
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: RaiseException(code=0x{x}, flags=0x{x}, nargs={d}, rip=0x{x})\n", .{ code, flags, num_args, ctx.Rip });
    }
    // MS_VC_EXCEPTION (MSVC SetThreadName debugger notification): continue cleanly.
    if (code == 0x406D1388) return;
    var rec = ExceptionRecord{
        .ExceptionCode = code,
        .ExceptionFlags = flags,
        .ExceptionAddress = @intCast(ctx.Rip),
        .NumberParameters = @min(num_args, 15),
    };
    if (a.args) |arr| {
        for (0..rec.NumberParameters) |i| rec.ExceptionInformation[i] = arr[i];
    }
    if (dispatchException(&rec, ctx)) {
        thunkRtlRestoreContext(ctx, null);
        return;
    }
    if (rtlDispatchException(&rec, ctx)) {
        thunkRtlRestoreContext(ctx, null);
        return;
    }
}

/// Real x86_64 Windows RaiseException (Win64 naked entry capturing exact caller context for SEH/C++ unwinding).
pub fn thunkRaiseExceptionEntry() callconv(.naked) void {
    if (builtin.cpu.arch == .x86_64) {
        asm volatile (
            \\ subq $0x538, %%rsp
            \\ movq %%rcx, 0x00(%%rsp)
            \\ movq %%rdx, 0x08(%%rsp)
            \\ movq %%r8,  0x10(%%rsp)
            \\ movq %%r9,  0x18(%%rsp)
            \\ movq %%rax, 0xA8(%%rsp)
            \\ movq %%rcx, 0xB0(%%rsp)
            \\ movq %%rdx, 0xB8(%%rsp)
            \\ movq %%rbx, 0xC0(%%rsp)
            \\ leaq 0x540(%%rsp), %%rax
            \\ movq %%rax, 0xC8(%%rsp)
            \\ movq %%rbp, 0xD0(%%rsp)
            \\ movq %%rsi, 0xD8(%%rsp)
            \\ movq %%rdi, 0xE0(%%rsp)
            \\ movq %%r8,  0xE8(%%rsp)
            \\ movq %%r9,  0xF0(%%rsp)
            \\ movq %%r10, 0xF8(%%rsp)
            \\ movq %%r11, 0x100(%%rsp)
            \\ movq %%r12, 0x108(%%rsp)
            \\ movq %%r13, 0x110(%%rsp)
            \\ movq %%r14, 0x118(%%rsp)
            \\ movq %%r15, 0x120(%%rsp)
            \\ movq 0x538(%%rsp), %%rax
            \\ movq %%rax, 0x128(%%rsp)
            \\ pushfq
            \\ popq %%rax
            \\ movl %%eax, 0x74(%%rsp)
            \\ movl $0x0010000F, 0x60(%%rsp)
            \\ movups %%xmm0,  0x1D0(%%rsp)
            \\ movups %%xmm1,  0x1E0(%%rsp)
            \\ movups %%xmm2,  0x1F0(%%rsp)
            \\ movups %%xmm3,  0x200(%%rsp)
            \\ movups %%xmm4,  0x210(%%rsp)
            \\ movups %%xmm5,  0x220(%%rsp)
            \\ movups %%xmm6,  0x230(%%rsp)
            \\ movups %%xmm7,  0x240(%%rsp)
            \\ movups %%xmm8,  0x250(%%rsp)
            \\ movups %%xmm9,  0x260(%%rsp)
            \\ movups %%xmm10, 0x270(%%rsp)
            \\ movups %%xmm11, 0x280(%%rsp)
            \\ movups %%xmm12, 0x290(%%rsp)
            \\ movups %%xmm13, 0x2A0(%%rsp)
            \\ movups %%xmm14, 0x2B0(%%rsp)
            \\ movups %%xmm15, 0x2C0(%%rsp)
            \\ movq %%rsp, %%rdi
            \\ leaq 0x30(%%rsp), %%rsi
            \\ call vodkaRaiseExceptionImpl@PLT
            \\ movq 0xC0(%%rsp), %%rbx
            \\ movq 0xD0(%%rsp), %%rbp
            \\ movq 0xD8(%%rsp), %%rsi
            \\ movq 0xE0(%%rsp), %%rdi
            \\ movq 0x108(%%rsp), %%r12
            \\ movq 0x110(%%rsp), %%r13
            \\ movq 0x118(%%rsp), %%r14
            \\ movq 0x120(%%rsp), %%r15
            \\ movups 0x230(%%rsp), %%xmm6
            \\ movups 0x240(%%rsp), %%xmm7
            \\ movups 0x250(%%rsp), %%xmm8
            \\ movups 0x260(%%rsp), %%xmm9
            \\ movups 0x270(%%rsp), %%xmm10
            \\ movups 0x280(%%rsp), %%xmm11
            \\ movups 0x290(%%rsp), %%xmm12
            \\ movups 0x2A0(%%rsp), %%xmm13
            \\ movups 0x2B0(%%rsp), %%xmm14
            \\ movups 0x2C0(%%rsp), %%xmm15
            \\ addq $0x538, %%rsp
            \\ ret
        );
    } else {
        unreachable;
    }
}

pub fn thunkRaiseException(code: u32, flags: u32, num_args: u32, args: ?[*]const usize) callconv(win64_cc) void {
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: RaiseException(code=0x{x}, flags=0x{x}, nargs={d})\n", .{ code, flags, num_args });
    }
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
    fpregs: ?*align(1) [512]u8, // FXSAVE64 image (_libc_fpstate)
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
extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;

fn dumpMapsNear(target_addr: usize) void {
    const fd = open("/proc/self/maps", 0);
    if (fd < 0) return;
    defer _ = close(fd);
    var line_buf: [512]u8 = undefined;
    var line_len: usize = 0;
    var chunk: [4096]u8 = undefined;
    while (true) {
        const n = read(fd, &chunk, chunk.len);
        if (n <= 0) break;
        for (chunk[0..@intCast(n)]) |c| {
            if (c == '\n') {
                const line = line_buf[0..line_len];
                if (std.mem.indexOfScalar(u8, line, '-')) |dash| {
                    if (std.mem.indexOfScalarPos(u8, line, dash + 1, ' ')) |sp| {
                        const s = std.fmt.parseInt(usize, line[0..dash], 16) catch 0;
                        const e = std.fmt.parseInt(usize, line[dash + 1 .. sp], 16) catch 0;
                        if (e > s and ((target_addr >= s and target_addr < e) or
                            (target_addr + 0x20000 >= s and target_addr <= e + 0x20000)))
                        {
                            std.debug.print("  maps: {s}\n", .{line});
                        }
                    }
                }
                line_len = 0;
            } else if (line_len < line_buf.len) {
                line_buf[line_len] = c;
                line_len += 1;
            }
        }
    }
}

pub var g_last_thunk_name: ?[*:0]const u8 = null;

var g_signals_installed: bool = false;
var g_handled_sig_count = std.atomic.Value(u64).init(0);

fn linuxSignalHandler(sig: c_int, info: *SigInfo, uctx_raw: ?*anyopaque) callconv(.c) void {
    if (builtin.cpu.arch != .x86_64 or uctx_raw == null) _exit(128 + sig);
    const uc: *LinuxUContext64 = @ptrCast(@alignCast(uctx_raw.?));
    if (sig == 15) {
        if (std.c.getenv("VODKA_TRACE_API") != null or std.c.getenv("VODKA_TRACE_THUNK") != null or std.c.getenv("VODKA_TRACE_SHUTDOWN") != null or std.c.getenv("BITTERS_TRACE") != null) {
            const last_name: []const u8 = if (g_last_thunk_name) |p| std.mem.span(p) else "<none>";
            const rip: u64 = @bitCast(uc.gregs[REG_RIP]);
            const r12: u64 = @bitCast(uc.gregs[REG_R12]);
            const r14: u64 = @bitCast(uc.gregs[REG_R14]);
            std.debug.print("vodka-seh: SIGTERM rip=0x{x} rsp=0x{x} rcx=0x{x} rdi=0x{x} r12=0x{x} r13=0x{x} r14=0x{x} r15=0x{x} handled_sigs={d} last_thunk={s}\n", .{
                rip,
                @as(u64, @bitCast(uc.gregs[REG_RSP])),
                @as(u64, @bitCast(uc.gregs[REG_RCX])),
                @as(u64, @bitCast(uc.gregs[REG_RDI])),
                r12,
                @as(u64, @bitCast(uc.gregs[REG_R13])),
                r14,
                @as(u64, @bitCast(uc.gregs[REG_R15])),
                g_handled_sig_count.load(.monotonic),
                last_name,
            });
            dumpMapsNear(rip);
            if (r12 >= 0x10000) dumpMapsNear(r12);
            if (r14 >= 0x10000 and r14 != r12) dumpMapsNear(r14);
        }
        _exit(143);
    }

    var win_code: u32 = switch (sig) {
        SIGSEGV, SIGBUS => EXCEPTION_ACCESS_VIOLATION,
        SIGFPE => EXCEPTION_INT_DIVIDE_BY_ZERO,
        SIGILL => EXCEPTION_ILLEGAL_INSTRUCTION,
        SIGTRAP => EXCEPTION_BREAKPOINT,
        else => EXCEPTION_ACCESS_VIOLATION,
    };

    var ctx = Context64{
        .ContextFlags = CONTEXT_FULL | CONTEXT_SEGMENTS | CONTEXT_DEBUG_REGISTERS,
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
    if (uc.fpregs) |fp| {
        @memcpy(&ctx.FltSave, fp);
    }

    var is_int2d = false;
    const err_reg: u64 = @bitCast(uc.gregs[19]);
    if (sig == SIGSEGV and info.si_code == 128 and (err_reg & 0xFFFF) == 0x16A and ctx.Rip >= 0x10000) {
        const insn: [*]const u8 = @ptrFromInt(@as(usize, @intCast(ctx.Rip)));
        if (insn[0] == 0xCD and insn[1] == 0x2D) {
            // Windows x64 KiDebugServiceTrap (int 0x2d): advances Rip past the 2-byte
            // instruction and raises EXCEPTION_BREAKPOINT when no kernel debugger is attached.
            is_int2d = true;
            ctx.Rip +%= 2;
            win_code = EXCEPTION_BREAKPOINT;
        }
    } else if (sig == SIGTRAP) {
        const TRAP_TRACE: c_int = 2;
        if (info.si_code == TRAP_TRACE or (ctx.Rip > 0x10000 and @as([*]const u8, @ptrFromInt(@as(usize, @intCast(ctx.Rip - 1))))[0] == 0xF1)) {
            win_code = EXCEPTION_SINGLE_STEP;
        } else if (ctx.Rip > 0x10000) {
            // Windows x64 KiDispatchException backs Rip up by 1 byte on STATUS_BREAKPOINT.
            ctx.Rip -%= 1;
        }
    }

    var rec = ExceptionRecord{
        .ExceptionCode = win_code,
        .ExceptionFlags = 0,
        .ExceptionAddress = @intCast(ctx.Rip),
        .NumberParameters = if (is_int2d) 1 else if (sig == SIGSEGV or sig == SIGBUS) 2 else 0,
    };
    if (is_int2d) {
        rec.ExceptionInformation[0] = @intCast(ctx.Rcx);
    } else if (sig == SIGSEGV or sig == SIGBUS) {
        rec.ExceptionInformation[0] = if ((err_reg & 0x10) != 0) 8 else if ((err_reg & 0x2) != 0) 1 else 0;
        rec.ExceptionInformation[1] = if (info.si_addr) |a| @intFromPtr(a) else 0;
        if (std.c.getenv("VODKA_TRACE_SHUTDOWN") != null) {
            const n = g_handled_sig_count.fetchAdd(1, .monotonic) + 1;
            if (n <= 5) {
                std.debug.print("vodka-seh: sig={d} #{d} fault=0x{x} rip=0x{x} rsp=0x{x}\n", .{
                    sig, n, rec.ExceptionInformation[1], ctx.Rip, ctx.Rsp,
                });
                dumpMapsNear(rec.ExceptionInformation[1]);
            }
        }
    }

    if (dispatchException(&rec, &ctx) or rtlDispatchException(&rec, &ctx)) {
        if (uc.fpregs) |fp| {
            @memcpy(fp, &ctx.FltSave);
        }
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

    // Unhandled Windows exception: always log a single-line fatal crash summary before
    // restoring SIG_DFL so post-mortem diagnostics identify the exact faulting module/RIP.
    {
        const fa = if (info.si_addr) |a| @intFromPtr(a) else 0;
        const last_name: []const u8 = if (g_last_thunk_name) |p| std.mem.span(p) else "<none>";
        const ldr_mod = @import("loader.zig");
        var rip_buf: [128]u8 = undefined;
        var ret_buf: [128]u8 = undefined;
        const rip_desc = ldr_mod.describeAddress(ctx.Rip, &rip_buf);
        const ret0: u64 = if (ctx.Rsp >= 0x10000 and (ctx.Rsp & 7) == 0) @as([*]const u64, @ptrFromInt(ctx.Rsp))[0] else 0;
        const ret_desc = ldr_mod.describeAddress(ret0, &ret_buf);
        std.debug.print("vodka-seh: unhandled sig={d} code={d} err=0x{x} veh={d} cr2=0x{x} fault=0x{x} rip=0x{x}({s}) ret0=0x{x}({s}) rsp=0x{x} rax=0x{x} rcx=0x{x} rdx=0x{x} r8=0x{x} last_thunk={s}\n", .{
            sig, info.si_code, @as(u64, @bitCast(uc.gregs[19])), g_veh_count, @as(u64, @bitCast(uc.gregs[22])), fa, ctx.Rip, rip_desc, ret0, ret_desc, ctx.Rsp, ctx.Rax, ctx.Rcx, ctx.Rdx, ctx.R8, last_name,
        });
        if (std.c.getenv("VODKA_TRACE_API") != null or std.c.getenv("VODKA_TRACE_THUNK") != null or std.c.getenv("VODKA_TRACE_SHUTDOWN") != null or std.c.getenv("BITTERS_TRACE") != null) {
            dumpMapsNear(fa);
            dumpMapsNear(ctx.Rip);
            if (ctx.Rcx >= 0x10000 and (ctx.Rcx & 7) == 0) {
                const cp: [*]const u64 = @ptrFromInt(@as(usize, @intCast(ctx.Rcx)));
                var vt_buf: [128]u8 = undefined;
                const vt_desc = ldr_mod.describeAddress(cp[0], &vt_buf);
                std.debug.print("  rcx_mem: [0]=0x{x}({s}) [1]=0x{x} [2]=0x{x} [3]=0x{x}\n", .{ cp[0], vt_desc, cp[1], cp[2], cp[3] });
            }
            if (ctx.Rsp >= 0x10000 and (ctx.Rsp & 7) == 0) {
                const sp: [*]const u64 = @ptrFromInt(ctx.Rsp);
                std.debug.print("  stack: [0]=0x{x} [1]=0x{x} [2]=0x{x} [3]=0x{x}\n", .{ sp[0], sp[1], sp[2], sp[3] });
                if (sp[0] >= 0x10000) dumpMapsNear(sp[0]);
                var si: usize = 0;
                var printed: usize = 0;
                while (si < 48 and printed < 12) : (si += 1) {
                    const v = sp[si];
                    if (v >= 0x10000000 and v < 0x800000000000) {
                        var sbuf: [128]u8 = undefined;
                        const sdesc = ldr_mod.describeAddress(v, &sbuf);
                        if (!std.mem.eql(u8, sdesc, "unknown")) {
                            std.debug.print("  stack[{d} (+0x{x})]=0x{x}({s})\n", .{ si, si * 8, v, sdesc });
                            printed += 1;
                        }
                    }
                }
            }
        }
    }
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
    if (std.c.getenv("VODKA_TRACE_THUNK") != null or std.c.getenv("VODKA_TRACE_SHUTDOWN") != null or std.c.getenv("BITTERS_TRACE") != null) {
        _ = sigaction(15, &sa, null); // SIGTERM diagnostic dump when tracing is enabled
    }
    const sigs = [_]c_int{ SIGSEGV, SIGBUS, SIGFPE, SIGILL, SIGTRAP };
    for (sigs) |s| _ = sigaction(s, &sa, null);
}

const dll_domain = @import("dll_domain.zig");

pub fn resolveForDomain(domain: dll_domain.DllDomain, func_name: []const u8) ?usize {
    return switch (domain) {
        .ntdll => if (std.mem.startsWith(u8, func_name, "Rtl")) resolveSehThunk(func_name) else null,
        .kernel_advapi_sys => resolveSehThunk(func_name),
        else => null,
    };
}

pub fn resolveSehThunk(func_name: []const u8) ?usize {
    const raise_addr = if (builtin.cpu.arch == .x86_64) @intFromPtr(&thunkRaiseExceptionEntry) else @intFromPtr(&thunkRaiseException);
    const unwind_ex_addr = if (builtin.cpu.arch == .x86_64) @intFromPtr(&thunkRtlUnwindExEntry) else @intFromPtr(&thunkRtlUnwind);
    const unwind_addr = if (builtin.cpu.arch == .x86_64) @intFromPtr(&thunkRtlUnwindEntry) else @intFromPtr(&thunkRtlUnwind);
    const capture_addr = if (builtin.cpu.arch == .x86_64) @intFromPtr(&thunkRtlCaptureContextEntry) else @intFromPtr(&thunkRtlRestoreContext);
    const map = .{
        .{ "RtlAddVectoredExceptionHandler", @intFromPtr(&thunkAddVectoredExceptionHandler) },
        .{ "AddVectoredExceptionHandler", @intFromPtr(&thunkAddVectoredExceptionHandler) },
        .{ "RtlRemoveVectoredExceptionHandler", @intFromPtr(&thunkRemoveVectoredExceptionHandler) },
        .{ "RemoveVectoredExceptionHandler", @intFromPtr(&thunkRemoveVectoredExceptionHandler) },
        .{ "RtlLookupFunctionEntry", @intFromPtr(&thunkRtlLookupFunctionEntry) },
        .{ "RtlAddFunctionTable", @intFromPtr(&thunkRtlAddFunctionTable) },
        .{ "RtlDeleteFunctionTable", @intFromPtr(&thunkRtlDeleteFunctionTable) },
        .{ "RtlVirtualUnwind", @intFromPtr(&thunkRtlVirtualUnwind) },
        .{ "RtlCaptureContext", capture_addr },
        .{ "RtlRestoreContext", @intFromPtr(&thunkRtlRestoreContext) },
        .{ "RtlUnwindEx", unwind_ex_addr },
        .{ "RtlUnwind", unwind_addr },
        .{ "RaiseException", raise_addr },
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

var g_test_consolidate_called = std.atomic.Value(bool).init(false);
var g_test_consolidate_target_rip: u64 = 0;

fn testConsolidateCallback(er: *ExceptionRecord) callconv(win64_cc) u64 {
    if (er.ExceptionCode == STATUS_UNWIND_CONSOLIDATE) {
        g_test_consolidate_called.store(true, .release);
    }
    return g_test_consolidate_target_rip;
}

test "SEH STATUS_UNWIND_CONSOLIDATE invokes callback and resumes at continuation RIP" {
    try std.testing.expectEqual(@as(u32, 0x80000026), STATUS_LONGJUMP);
    try std.testing.expectEqual(@as(u32, 0x80000029), STATUS_UNWIND_CONSOLIDATE);

    if (builtin.os.tag == .linux and builtin.cpu.arch == .x86_64) {
        var capture_addr: usize = @intFromPtr(&thunkRtlCaptureContextEntry);
        const capture: *const fn (*Context64) callconv(win64_cc) void =
            @ptrFromInt(@as(*const volatile usize, &capture_addr).*);
        var ctx = Context64{};
        g_test_consolidate_called.store(false, .release);
        g_test_consolidate_target_rip = 0;
        capture(&ctx);
        if (!g_test_consolidate_called.load(.acquire)) {
            g_test_consolidate_target_rip = ctx.Rip;
            ctx.Rip = 0;
            var rec = ExceptionRecord{
                .ExceptionCode = STATUS_UNWIND_CONSOLIDATE,
                .NumberParameters = 1,
            };
            rec.ExceptionInformation[0] = @intFromPtr(&testConsolidateCallback);
            thunkRtlRestoreContext(&ctx, &rec);
            unreachable;
        }
        try std.testing.expect(g_test_consolidate_called.load(.acquire));
    }
}

test "SEH RtlUnwind STATUS_LONGJUMP restores JumpBuffer64 and returns value via thunkRtlUnwindEntry" {
    if (builtin.os.tag == .linux and builtin.cpu.arch == .x86_64) {
        var capture_addr: usize = @intFromPtr(&thunkRtlCaptureContextEntry);
        const capture: *const fn (*Context64) callconv(win64_cc) void =
            @ptrFromInt(@as(*const volatile usize, &capture_addr).*);
        var unwind_addr: usize = @intFromPtr(&thunkRtlUnwindEntry);
        const rtl_unwind: *const fn (usize, usize, ?*ExceptionRecord, usize) callconv(win64_cc) void =
            @ptrFromInt(@as(*const volatile usize, &unwind_addr).*);

        var ctx = Context64{};
        var jumped = std.atomic.Value(bool).init(false);
        capture(&ctx);
        if (!jumped.swap(true, .acq_rel)) {
            var jb = JumpBuffer64{
                .Frame = ctx.Rsp,
                .Rbx = ctx.Rbx,
                .Rsp = ctx.Rsp,
                .Rbp = ctx.Rbp,
                .Rsi = ctx.Rsi,
                .Rdi = ctx.Rdi,
                .R12 = ctx.R12,
                .R13 = ctx.R13,
                .R14 = ctx.R14,
                .R15 = ctx.R15,
                .Rip = ctx.Rip,
                .MxCsr = ctx.MxCsr,
            };
            @memcpy(&jb.Xmm6_15, ctx.FltSave[0x100..0x1A0]);
            var rec = ExceptionRecord{
                .ExceptionCode = STATUS_LONGJUMP,
                .NumberParameters = 1,
            };
            rec.ExceptionInformation[0] = @intFromPtr(&jb);
            rtl_unwind(jb.Frame, jb.Rip, &rec, 42);
            unreachable;
        }
        try std.testing.expect(jumped.load(.acquire));
    }
}
