// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka PE64 Exception Directory (.pdata / .xdata) parser, x64 SEH virtual
// stack-frame unwinder, and host inline-assembly register context capture.
// Tommy Shelby always has an exit plan — and so does every .pdata unwind frame.

const std = @import("std");
const builtin = @import("builtin");

pub const DOS_MAGIC: u16 = 0x5A4D; // "MZ"
pub const PE_SIGNATURE: u32 = 0x0000_4550; // "PE\0\0"
pub const IMAGE_FILE_MACHINE_AMD64: u16 = 0x8664;
pub const PE32PLUS_MAGIC: u16 = 0x020B;
pub const DIR_EXCEPTION: usize = 3;

// UNWIND_INFO flags (5-bit field in high bits of byte 0).
pub const UNW_FLAG_NHANDLER: u5 = 0x0;
pub const UNW_FLAG_EHANDLER: u5 = 0x1;
pub const UNW_FLAG_UHANDLER: u5 = 0x2;
pub const UNW_FLAG_CHAININFO: u5 = 0x4;

pub const UnwindOpCode = enum(u4) {
    UWOP_PUSH_NONVOL = 0,
    UWOP_ALLOC_LARGE = 1,
    UWOP_ALLOC_SMALL = 2,
    UWOP_SET_FPREG = 3,
    UWOP_SAVE_NONVOL = 4,
    UWOP_SAVE_NONVOL_FAR = 5,
    UWOP_EPILOG = 6,
    UWOP_SPARE_CODE = 7,
    UWOP_SAVE_XMM128 = 8,
    UWOP_SAVE_XMM128_FAR = 9,
    UWOP_PUSH_MACHFRAME = 10,
    _,
};

pub const SectionHeader = struct {
    name: [8]u8,
    virtual_size: u32,
    virtual_address: u32,
    raw_data_size: u32,
    raw_data_ptr: u32,
    characteristics: u32,

    pub fn nameSlice(self: *const SectionHeader) []const u8 {
        for (self.name, 0..) |ch, idx| {
            if (ch == 0) return self.name[0..idx];
        }
        return self.name[0..];
    }
};

pub const RuntimeFunction = struct {
    begin_address: u32,
    end_address: u32,
    unwind_data: u32,
};

pub const UnwindCode = struct {
    code_offset: u8,
    unwind_op: u4,
    op_info: u4,
};

pub const DecodedUnwindOp = struct {
    code_offset: u8,
    op: UnwindOpCode,
    op_info: u4,
    slots_consumed: u8,
    reg: u4 = 0,
    alloc_size: u64 = 0,
    stack_offset: u64 = 0,
    has_error_code: bool = false,

    pub fn formatAlloc(self: DecodedUnwindOp, allocator: std.mem.Allocator) ![]u8 {
        return switch (self.op) {
            .UWOP_PUSH_NONVOL => std.fmt.allocPrint(
                allocator,
                "+0x{x:0>2}: UWOP_PUSH_NONVOL {s}",
                .{ self.code_offset, gpRegName(self.reg) },
            ),
            .UWOP_ALLOC_LARGE => std.fmt.allocPrint(
                allocator,
                "+0x{x:0>2}: UWOP_ALLOC_LARGE 0x{x} ({d} bytes)",
                .{ self.code_offset, self.alloc_size, self.alloc_size },
            ),
            .UWOP_ALLOC_SMALL => std.fmt.allocPrint(
                allocator,
                "+0x{x:0>2}: UWOP_ALLOC_SMALL 0x{x} ({d} bytes)",
                .{ self.code_offset, self.alloc_size, self.alloc_size },
            ),
            .UWOP_SET_FPREG => std.fmt.allocPrint(
                allocator,
                "+0x{x:0>2}: UWOP_SET_FPREG",
                .{self.code_offset},
            ),
            .UWOP_SAVE_NONVOL => std.fmt.allocPrint(
                allocator,
                "+0x{x:0>2}: UWOP_SAVE_NONVOL {s} [rsp+0x{x}]",
                .{ self.code_offset, gpRegName(self.reg), self.stack_offset },
            ),
            .UWOP_SAVE_NONVOL_FAR => std.fmt.allocPrint(
                allocator,
                "+0x{x:0>2}: UWOP_SAVE_NONVOL_FAR {s} [rsp+0x{x}]",
                .{ self.code_offset, gpRegName(self.reg), self.stack_offset },
            ),
            .UWOP_EPILOG => std.fmt.allocPrint(
                allocator,
                "+0x{x:0>2}: UWOP_EPILOG (flags=0x{x})",
                .{ self.code_offset, self.op_info },
            ),
            .UWOP_SPARE_CODE => std.fmt.allocPrint(
                allocator,
                "+0x{x:0>2}: UWOP_SPARE_CODE (info=0x{x})",
                .{ self.code_offset, self.op_info },
            ),
            .UWOP_SAVE_XMM128 => std.fmt.allocPrint(
                allocator,
                "+0x{x:0>2}: UWOP_SAVE_XMM128 xmm{d} [rsp+0x{x}]",
                .{ self.code_offset, self.reg, self.stack_offset },
            ),
            .UWOP_SAVE_XMM128_FAR => std.fmt.allocPrint(
                allocator,
                "+0x{x:0>2}: UWOP_SAVE_XMM128_FAR xmm{d} [rsp+0x{x}]",
                .{ self.code_offset, self.reg, self.stack_offset },
            ),
            .UWOP_PUSH_MACHFRAME => std.fmt.allocPrint(
                allocator,
                "+0x{x:0>2}: UWOP_PUSH_MACHFRAME (error_code={s})",
                .{ self.code_offset, if (self.has_error_code) "yes" else "no" },
            ),
            _ => std.fmt.allocPrint(
                allocator,
                "+0x{x:0>2}: UWOP_UNKNOWN({d}) info=0x{x}",
                .{ self.code_offset, @intFromEnum(self.op), self.op_info },
            ),
        };
    }
};

pub const DecodedUnwindInfo = struct {
    func_begin_rva: u32 = 0,
    version: u3,
    flags: u5,
    size_of_prolog: u8,
    count_of_codes: u8,
    frame_register: u4,
    frame_offset: u4,
    ops: []DecodedUnwindOp,
    exception_handler_rva: ?u32 = null,
    chained_function: ?RuntimeFunction = null,

    pub fn deinit(self: *DecodedUnwindInfo, allocator: std.mem.Allocator) void {
        allocator.free(self.ops);
        self.ops = &.{};
    }

    pub fn hasExceptionHandler(self: *const DecodedUnwindInfo) bool {
        return (self.flags & UNW_FLAG_EHANDLER) != 0;
    }

    pub fn hasUnwindHandler(self: *const DecodedUnwindInfo) bool {
        return (self.flags & UNW_FLAG_UHANDLER) != 0;
    }

    pub fn isChained(self: *const DecodedUnwindInfo) bool {
        return (self.flags & UNW_FLAG_CHAININFO) != 0;
    }

    pub fn frameOffsetBytes(self: *const DecodedUnwindInfo) u64 {
        return @as(u64, self.frame_offset) * 16;
    }
};

pub const Xmm128 = struct {
    lo: u64 = 0,
    hi: u64 = 0,
};

pub const X64Context = struct {
    rax: u64 = 0,
    rcx: u64 = 0,
    rdx: u64 = 0,
    rbx: u64 = 0,
    rsp: u64 = 0,
    rbp: u64 = 0,
    rsi: u64 = 0,
    rdi: u64 = 0,
    r8: u64 = 0,
    r9: u64 = 0,
    r10: u64 = 0,
    r11: u64 = 0,
    r12: u64 = 0,
    r13: u64 = 0,
    r14: u64 = 0,
    r15: u64 = 0,
    rip: u64 = 0,
    eflags: u64 = 0,
    xmm: [16]Xmm128 = @splat(.{}),

    pub fn getGp(self: *const X64Context, reg: u4) u64 {
        return switch (reg) {
            0 => self.rax,
            1 => self.rcx,
            2 => self.rdx,
            3 => self.rbx,
            4 => self.rsp,
            5 => self.rbp,
            6 => self.rsi,
            7 => self.rdi,
            8 => self.r8,
            9 => self.r9,
            10 => self.r10,
            11 => self.r11,
            12 => self.r12,
            13 => self.r13,
            14 => self.r14,
            15 => self.r15,
        };
    }

    pub fn setGp(self: *X64Context, reg: u4, val: u64) void {
        switch (reg) {
            0 => self.rax = val,
            1 => self.rcx = val,
            2 => self.rdx = val,
            3 => self.rbx = val,
            4 => self.rsp = val,
            5 => self.rbp = val,
            6 => self.rsi = val,
            7 => self.rdi = val,
            8 => self.r8 = val,
            9 => self.r9 = val,
            10 => self.r10 = val,
            11 => self.r11 = val,
            12 => self.r12 = val,
            13 => self.r13 = val,
            14 => self.r14 = val,
            15 => self.r15 = val,
        }
    }
};

pub fn gpRegName(reg: u4) []const u8 {
    return switch (reg) {
        0 => "rax",
        1 => "rcx",
        2 => "rdx",
        3 => "rbx",
        4 => "rsp",
        5 => "rbp",
        6 => "rsi",
        7 => "rdi",
        8 => "r8",
        9 => "r9",
        10 => "r10",
        11 => "r11",
        12 => "r12",
        13 => "r13",
        14 => "r14",
        15 => "r15",
    };
}

pub const MemReader = struct {
    user_ctx: ?*anyopaque = null,
    read_fn: *const fn (user_ctx: ?*anyopaque, addr: u64, dst: []u8) bool,

    pub fn readBytes(self: MemReader, addr: u64, dst: []u8) !void {
        if (!self.read_fn(self.user_ctx, addr, dst)) return error.MemoryReadFailed;
    }

    pub fn readU64(self: MemReader, addr: u64) !u64 {
        var buf: [8]u8 = undefined;
        try self.readBytes(addr, &buf);
        return std.mem.readInt(u64, &buf, .little);
    }

    pub fn readXmm128(self: MemReader, addr: u64) !Xmm128 {
        var buf: [16]u8 = undefined;
        try self.readBytes(addr, &buf);
        return .{
            .lo = std.mem.readInt(u64, buf[0..8], .little),
            .hi = std.mem.readInt(u64, buf[8..16], .little),
        };
    }
};

pub const PeError = error{
    TruncatedImage,
    InvalidDosSignature,
    InvalidPeSignature,
    NotPe64Image,
    InvalidSectionTable,
    UnwindInfoOutOfBounds,
    MalformedUnwindInfo,
    ChainedUnwindCycle,
    MemoryReadFailed,
};

fn readU16Le(data: []const u8, off: usize) !u16 {
    if (off + 2 > data.len) return error.TruncatedImage;
    return std.mem.readInt(u16, data[off..][0..2], .little);
}

fn readU32Le(data: []const u8, off: usize) !u32 {
    if (off + 4 > data.len) return error.TruncatedImage;
    return std.mem.readInt(u32, data[off..][0..4], .little);
}

fn readU64Le(data: []const u8, off: usize) !u64 {
    if (off + 8 > data.len) return error.TruncatedImage;
    return std.mem.readInt(u64, data[off..][0..8], .little);
}

pub const Pe64Image = struct {
    data: []const u8,
    machine: u16,
    image_base: u64,
    entry_point_rva: u32,
    size_of_image: u32,
    exception_dir_rva: u32,
    exception_dir_size: u32,
    sections: []SectionHeader,
    runtime_functions: []RuntimeFunction,

    pub fn parse(allocator: std.mem.Allocator, data: []const u8) !Pe64Image {
        if (data.len < 0x40) return error.TruncatedImage;
        const dos_magic = try readU16Le(data, 0);
        if (dos_magic != DOS_MAGIC) return error.InvalidDosSignature;

        const pe_off: usize = try readU32Le(data, 0x3C);
        if (pe_off + 4 + 20 > data.len) return error.TruncatedImage;

        const pe_sig = try readU32Le(data, pe_off);
        if (pe_sig != PE_SIGNATURE) return error.InvalidPeSignature;

        const coff_off = pe_off + 4;
        const machine = try readU16Le(data, coff_off);
        const num_sections = try readU16Le(data, coff_off + 2);
        const opt_hdr_size = try readU16Le(data, coff_off + 16);

        const opt_off = coff_off + 20;
        if (opt_hdr_size < 112 or opt_off + opt_hdr_size > data.len) return error.NotPe64Image;

        const opt_magic = try readU16Le(data, opt_off);
        if (opt_magic != PE32PLUS_MAGIC) return error.NotPe64Image;

        const entry_point_rva = try readU32Le(data, opt_off + 16);
        const image_base = try readU64Le(data, opt_off + 24);
        const size_of_image = try readU32Le(data, opt_off + 56);
        const num_rva_and_sizes = try readU32Le(data, opt_off + 108);

        var exception_dir_rva: u32 = 0;
        var exception_dir_size: u32 = 0;
        const data_dirs_off = opt_off + 112;
        if (num_rva_and_sizes > DIR_EXCEPTION) {
            const exc_off = data_dirs_off + DIR_EXCEPTION * 8;
            if (exc_off + 8 <= opt_off + opt_hdr_size and exc_off + 8 <= data.len) {
                exception_dir_rva = try readU32Le(data, exc_off);
                exception_dir_size = try readU32Le(data, exc_off + 4);
            }
        }

        const sec_table_off = opt_off + opt_hdr_size;
        const sec_table_bytes = @as(usize, num_sections) * 40;
        if (sec_table_off + sec_table_bytes > data.len) return error.InvalidSectionTable;

        var sections = try allocator.alloc(SectionHeader, num_sections);
        errdefer allocator.free(sections);

        for (0..num_sections) |idx| {
            const off = sec_table_off + idx * 40;
            var name_buf: [8]u8 = undefined;
            @memcpy(&name_buf, data[off .. off + 8]);
            sections[idx] = .{
                .name = name_buf,
                .virtual_size = try readU32Le(data, off + 8),
                .virtual_address = try readU32Le(data, off + 12),
                .raw_data_size = try readU32Le(data, off + 16),
                .raw_data_ptr = try readU32Le(data, off + 20),
                .characteristics = try readU32Le(data, off + 36),
            };
        }

        var img = Pe64Image{
            .data = data,
            .machine = machine,
            .image_base = image_base,
            .entry_point_rva = entry_point_rva,
            .size_of_image = size_of_image,
            .exception_dir_rva = exception_dir_rva,
            .exception_dir_size = exception_dir_size,
            .sections = sections,
            .runtime_functions = &.{},
        };

        if (exception_dir_rva != 0 and exception_dir_size >= 12) {
            if (img.rvaToFileOffset(exception_dir_rva)) |pdata_off| {
                const max_avail = if (pdata_off < data.len) data.len - pdata_off else 0;
                const bounded_size = @min(@as(usize, exception_dir_size), max_avail);
                const total_entries = bounded_size / 12;

                var list: std.ArrayList(RuntimeFunction) = .empty;
                errdefer list.deinit(allocator);

                for (0..total_entries) |idx| {
                    const entry_off = pdata_off + idx * 12;
                    const begin_addr = try readU32Le(data, entry_off);
                    const end_addr = try readU32Le(data, entry_off + 4);
                    const unwind_data = try readU32Le(data, entry_off + 8);
                    if (begin_addr == 0 and end_addr == 0 and unwind_data == 0) continue;
                    try list.append(allocator, .{
                        .begin_address = begin_addr,
                        .end_address = end_addr,
                        .unwind_data = unwind_data,
                    });
                }
                img.runtime_functions = try list.toOwnedSlice(allocator);
            }
        }

        return img;
    }

    pub fn deinit(self: *Pe64Image, allocator: std.mem.Allocator) void {
        allocator.free(self.sections);
        allocator.free(self.runtime_functions);
        self.sections = &.{};
        self.runtime_functions = &.{};
    }

    pub fn rvaToFileOffset(self: *const Pe64Image, rva: u32) ?usize {
        for (self.sections) |sec| {
            const span = @max(sec.virtual_size, sec.raw_data_size);
            if (rva >= sec.virtual_address and (rva - sec.virtual_address) < span) {
                const delta: usize = rva - sec.virtual_address;
                if (delta >= sec.raw_data_size) return null;
                const file_off: usize = @as(usize, sec.raw_data_ptr) + delta;
                if (file_off >= self.data.len) return null;
                return file_off;
            }
        }
        return null;
    }

    /// Binary-searches the sorted `.pdata` table for the `RuntimeFunction` covering `rva`.
    pub fn lookupRuntimeFunction(self: *const Pe64Image, rva: u32) ?RuntimeFunction {
        const funcs = self.runtime_functions;
        if (funcs.len == 0) return null;

        var lo: usize = 0;
        var hi: usize = funcs.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const rf = funcs[mid];
            if (rva < rf.begin_address) {
                hi = mid;
            } else if (rva >= rf.end_address) {
                lo = mid + 1;
            } else {
                return rf;
            }
        }
        return null;
    }

    pub fn decodeUnwindInfo(
        self: *const Pe64Image,
        allocator: std.mem.Allocator,
        rf: RuntimeFunction,
    ) !DecodedUnwindInfo {
        var current = rf;
        var hops: usize = 0;
        while ((current.unwind_data & 1) != 0) {
            if (hops >= 16) return error.ChainedUnwindCycle;
            const target_rva = current.unwind_data & ~@as(u32, 1);
            const off = self.rvaToFileOffset(target_rva) orelse return error.UnwindInfoOutOfBounds;
            if (off + 12 > self.data.len) return error.UnwindInfoOutOfBounds;
            current = .{
                .begin_address = try readU32Le(self.data, off),
                .end_address = try readU32Le(self.data, off + 4),
                .unwind_data = try readU32Le(self.data, off + 8),
            };
            hops += 1;
        }

        const xdata_off = self.rvaToFileOffset(current.unwind_data) orelse return error.UnwindInfoOutOfBounds;
        var decoded = try parseUnwindInfoAt(allocator, self.data, xdata_off);
        decoded.func_begin_rva = rf.begin_address;
        return decoded;
    }
};

pub fn parseUnwindInfoAt(
    allocator: std.mem.Allocator,
    data: []const u8,
    offset: usize,
) !DecodedUnwindInfo {
    if (offset + 4 > data.len) return error.UnwindInfoOutOfBounds;

    const ver_flags = data[offset];
    const version: u3 = @truncate(ver_flags & 0x07);
    const flags: u5 = @truncate(ver_flags >> 3);
    const size_of_prolog = data[offset + 1];
    const count_of_codes = data[offset + 2];
    const frame_byte = data[offset + 3];
    const frame_register: u4 = @truncate(frame_byte & 0x0F);
    const frame_offset: u4 = @truncate(frame_byte >> 4);

    if (version == 0 or version > 2) return error.MalformedUnwindInfo;

    const codes_off = offset + 4;
    const codes_bytes = @as(usize, count_of_codes) * 2;
    if (codes_off + codes_bytes > data.len) return error.UnwindInfoOutOfBounds;

    var ops: std.ArrayList(DecodedUnwindOp) = .empty;
    errdefer ops.deinit(allocator);

    var slot_idx: usize = 0;
    while (slot_idx < count_of_codes) {
        const slot_off = codes_off + slot_idx * 2;
        const code_offset = data[slot_off];
        const op_byte = data[slot_off + 1];
        const op_raw: u4 = @truncate(op_byte & 0x0F);
        const op_info: u4 = @truncate(op_byte >> 4);
        const op: UnwindOpCode = @enumFromInt(op_raw);

        switch (op) {
            .UWOP_PUSH_NONVOL => {
                try ops.append(allocator, .{
                    .code_offset = code_offset,
                    .op = op,
                    .op_info = op_info,
                    .slots_consumed = 1,
                    .reg = op_info,
                });
                slot_idx += 1;
            },
            .UWOP_ALLOC_LARGE => {
                if (op_info == 0) {
                    if (slot_idx + 2 > count_of_codes) return error.MalformedUnwindInfo;
                    const scaled = try readU16Le(data, codes_off + (slot_idx + 1) * 2);
                    try ops.append(allocator, .{
                        .code_offset = code_offset,
                        .op = op,
                        .op_info = op_info,
                        .slots_consumed = 2,
                        .alloc_size = @as(u64, scaled) * 8,
                    });
                    slot_idx += 2;
                } else if (op_info == 1) {
                    if (slot_idx + 3 > count_of_codes) return error.MalformedUnwindInfo;
                    const raw_size = try readU32Le(data, codes_off + (slot_idx + 1) * 2);
                    try ops.append(allocator, .{
                        .code_offset = code_offset,
                        .op = op,
                        .op_info = op_info,
                        .slots_consumed = 3,
                        .alloc_size = raw_size,
                    });
                    slot_idx += 3;
                } else {
                    return error.MalformedUnwindInfo;
                }
            },
            .UWOP_ALLOC_SMALL => {
                const sz: u64 = @as(u64, op_info) * 8 + 8;
                try ops.append(allocator, .{
                    .code_offset = code_offset,
                    .op = op,
                    .op_info = op_info,
                    .slots_consumed = 1,
                    .alloc_size = sz,
                });
                slot_idx += 1;
            },
            .UWOP_SET_FPREG => {
                try ops.append(allocator, .{
                    .code_offset = code_offset,
                    .op = op,
                    .op_info = op_info,
                    .slots_consumed = 1,
                    .reg = frame_register,
                });
                slot_idx += 1;
            },
            .UWOP_SAVE_NONVOL => {
                if (slot_idx + 2 > count_of_codes) return error.MalformedUnwindInfo;
                const scaled = try readU16Le(data, codes_off + (slot_idx + 1) * 2);
                try ops.append(allocator, .{
                    .code_offset = code_offset,
                    .op = op,
                    .op_info = op_info,
                    .slots_consumed = 2,
                    .reg = op_info,
                    .stack_offset = @as(u64, scaled) * 8,
                });
                slot_idx += 2;
            },
            .UWOP_SAVE_NONVOL_FAR => {
                if (slot_idx + 3 > count_of_codes) return error.MalformedUnwindInfo;
                const raw_off = try readU32Le(data, codes_off + (slot_idx + 1) * 2);
                try ops.append(allocator, .{
                    .code_offset = code_offset,
                    .op = op,
                    .op_info = op_info,
                    .slots_consumed = 3,
                    .reg = op_info,
                    .stack_offset = raw_off,
                });
                slot_idx += 3;
            },
            .UWOP_EPILOG => {
                try ops.append(allocator, .{
                    .code_offset = code_offset,
                    .op = op,
                    .op_info = op_info,
                    .slots_consumed = 1,
                });
                slot_idx += 1;
            },
            .UWOP_SPARE_CODE => {
                if (slot_idx + 2 > count_of_codes) return error.MalformedUnwindInfo;
                try ops.append(allocator, .{
                    .code_offset = code_offset,
                    .op = op,
                    .op_info = op_info,
                    .slots_consumed = 2,
                });
                slot_idx += 2;
            },
            .UWOP_SAVE_XMM128 => {
                if (slot_idx + 2 > count_of_codes) return error.MalformedUnwindInfo;
                const scaled = try readU16Le(data, codes_off + (slot_idx + 1) * 2);
                try ops.append(allocator, .{
                    .code_offset = code_offset,
                    .op = op,
                    .op_info = op_info,
                    .slots_consumed = 2,
                    .reg = op_info,
                    .stack_offset = @as(u64, scaled) * 16,
                });
                slot_idx += 2;
            },
            .UWOP_SAVE_XMM128_FAR => {
                if (slot_idx + 3 > count_of_codes) return error.MalformedUnwindInfo;
                const raw_off = try readU32Le(data, codes_off + (slot_idx + 1) * 2);
                try ops.append(allocator, .{
                    .code_offset = code_offset,
                    .op = op,
                    .op_info = op_info,
                    .slots_consumed = 3,
                    .reg = op_info,
                    .stack_offset = raw_off,
                });
                slot_idx += 3;
            },
            .UWOP_PUSH_MACHFRAME => {
                try ops.append(allocator, .{
                    .code_offset = code_offset,
                    .op = op,
                    .op_info = op_info,
                    .slots_consumed = 1,
                    .has_error_code = (op_info != 0),
                });
                slot_idx += 1;
            },
            _ => {
                try ops.append(allocator, .{
                    .code_offset = code_offset,
                    .op = op,
                    .op_info = op_info,
                    .slots_consumed = 1,
                });
                slot_idx += 1;
            },
        }
    }

    // Trailing exception handler RVA or chained RUNTIME_FUNCTION is 4-byte aligned.
    const aligned_slots: usize = (@as(usize, count_of_codes) + 1) & ~@as(usize, 1);
    const tail_off = codes_off + aligned_slots * 2;

    var handler_rva: ?u32 = null;
    var chained_fn: ?RuntimeFunction = null;

    if ((flags & UNW_FLAG_CHAININFO) != 0) {
        if (tail_off + 12 > data.len) return error.UnwindInfoOutOfBounds;
        chained_fn = .{
            .begin_address = try readU32Le(data, tail_off),
            .end_address = try readU32Le(data, tail_off + 4),
            .unwind_data = try readU32Le(data, tail_off + 8),
        };
    } else if ((flags & (UNW_FLAG_EHANDLER | UNW_FLAG_UHANDLER)) != 0) {
        if (tail_off + 4 > data.len) return error.UnwindInfoOutOfBounds;
        handler_rva = try readU32Le(data, tail_off);
    }

    return .{
        .version = version,
        .flags = flags,
        .size_of_prolog = size_of_prolog,
        .count_of_codes = count_of_codes,
        .frame_register = frame_register,
        .frame_offset = frame_offset,
        .ops = try ops.toOwnedSlice(allocator),
        .exception_handler_rva = handler_rva,
        .chained_function = chained_fn,
    };
}

/// Virtually unwinds a single x64 PE64 stack frame using decoded `.xdata` unwind info.
/// Restores `RSP`, `RBP`, non-volatile GP registers (`RBX`, `RSI`, `RDI`, `R12..R15`),
/// saved `XMM6..XMM15` registers, and caller return address `RIP`.
/// Returns `true` if a caller frame was recovered (`ctx.rip != 0`), `false` at top of stack.
pub fn unwindStep(
    ctx: *X64Context,
    image_base: u64,
    rva: u32,
    unwind_info: *const DecodedUnwindInfo,
    reader: MemReader,
) !bool {
    _ = image_base;

    const prolog_offset: u32 = if (unwind_info.func_begin_rva != 0 and rva >= unwind_info.func_begin_rva)
        rva - unwind_info.func_begin_rva
    else
        @as(u32, unwind_info.size_of_prolog);

    // Determine fixed allocation base (establisher frame) for SAVE_NONVOL / SAVE_XMM128 offsets.
    var establisher_sp: u64 = ctx.rsp;
    if (unwind_info.frame_register != 0) {
        for (unwind_info.ops) |op| {
            if (op.op == .UWOP_SET_FPREG and prolog_offset >= op.code_offset) {
                const fp_val = ctx.getGp(unwind_info.frame_register);
                const off_bytes = unwind_info.frameOffsetBytes();
                if (fp_val >= off_bytes) {
                    establisher_sp = fp_val - off_bytes;
                }
                break;
            }
        }
    }

    var machine_frame_unwound = false;

    for (unwind_info.ops) |op| {
        if (prolog_offset < op.code_offset) continue;

        switch (op.op) {
            .UWOP_PUSH_NONVOL => {
                const saved = try reader.readU64(ctx.rsp);
                ctx.setGp(op.reg, saved);
                ctx.rsp += 8;
            },
            .UWOP_ALLOC_LARGE, .UWOP_ALLOC_SMALL => {
                ctx.rsp += op.alloc_size;
            },
            .UWOP_SET_FPREG => {
                if (unwind_info.frame_register != 0) {
                    const fp_val = ctx.getGp(unwind_info.frame_register);
                    const off_bytes = unwind_info.frameOffsetBytes();
                    ctx.rsp = fp_val - off_bytes;
                }
            },
            .UWOP_SAVE_NONVOL, .UWOP_SAVE_NONVOL_FAR => {
                const saved = try reader.readU64(establisher_sp + op.stack_offset);
                ctx.setGp(op.reg, saved);
            },
            .UWOP_SAVE_XMM128, .UWOP_SAVE_XMM128_FAR => {
                ctx.xmm[op.reg] = try reader.readXmm128(establisher_sp + op.stack_offset);
            },
            .UWOP_PUSH_MACHFRAME => {
                const base = ctx.rsp + (if (op.has_error_code) @as(u64, 8) else @as(u64, 0));
                const saved_rip = try reader.readU64(base + 0);
                const saved_eflags = try reader.readU64(base + 16);
                const saved_rsp = try reader.readU64(base + 24);
                ctx.rip = saved_rip;
                ctx.eflags = saved_eflags;
                ctx.rsp = saved_rsp;
                machine_frame_unwound = true;
            },
            .UWOP_EPILOG, .UWOP_SPARE_CODE, _ => {},
        }
    }

    if (unwind_info.isChained()) {
        return true;
    }

    if (!machine_frame_unwound) {
        const ret_addr = try reader.readU64(ctx.rsp);
        ctx.rip = ret_addr;
        ctx.rsp += 8;
    }

    return ctx.rip != 0;
}

/// Unwinds a frame using a parsed `Pe64Image`, following `UNW_FLAG_CHAININFO` links automatically.
pub fn unwindFrameInImage(
    image: *const Pe64Image,
    allocator: std.mem.Allocator,
    ctx: *X64Context,
    rva: u32,
    reader: MemReader,
) !bool {
    const initial_rf = image.lookupRuntimeFunction(rva) orelse {
        // Leaf function: no .pdata entry; return address is directly at [RSP].
        const ret_addr = try reader.readU64(ctx.rsp);
        ctx.rip = ret_addr;
        ctx.rsp += 8;
        return ctx.rip != 0;
    };

    var current_rf = initial_rf;
    var current_rva = rva;
    var chain_depth: usize = 0;

    while (true) {
        if (chain_depth >= 16) return error.ChainedUnwindCycle;
        var info = try image.decodeUnwindInfo(allocator, current_rf);
        defer info.deinit(allocator);

        const cont = try unwindStep(ctx, image.image_base, current_rva, &info, reader);
        if (info.chained_function) |next_rf| {
            current_rf = next_rf;
            // Chained parent prolog was completely executed prior to child fragment.
            current_rva = next_rf.end_address;
            chain_depth += 1;
            continue;
        }
        return cont;
    }
}

/// Captures a snapshot of the host thread's current registers using inline assembly.
/// On `x86_64` captures `RSP`, `RBP`, `RIP`, and non-volatile GP registers; on `aarch64`
/// captures `SP`, `FP` (x29), and `LR` (x30) into the portable `rsp`/`rbp`/`rip` slots.
pub noinline fn captureCurrentContext() X64Context {
    var ctx: X64Context = .{};
    if (builtin.cpu.arch == .x86_64) {
        var rsp_val: u64 = 0;
        var rbp_val: u64 = 0;
        var rip_val: u64 = 0;
        asm volatile (
            \\movq %%rsp, %[rsp]
            \\movq %%rbp, %[rbp]
            \\leaq (%%rip), %[rip]
            : [rsp] "=r" (rsp_val),
              [rbp] "=r" (rbp_val),
              [rip] "=r" (rip_val),
        );
        var rbx_val: u64 = 0;
        var rsi_val: u64 = 0;
        var rdi_val: u64 = 0;
        asm volatile (
            \\movq %%rbx, %[rbx]
            \\movq %%rsi, %[rsi]
            \\movq %%rdi, %[rdi]
            : [rbx] "=r" (rbx_val),
              [rsi] "=r" (rsi_val),
              [rdi] "=r" (rdi_val),
        );
        var r12_val: u64 = 0;
        var r13_val: u64 = 0;
        var r14_val: u64 = 0;
        var r15_val: u64 = 0;
        asm volatile (
            \\movq %%r12, %[r12]
            \\movq %%r13, %[r13]
            \\movq %%r14, %[r14]
            \\movq %%r15, %[r15]
            : [r12] "=r" (r12_val),
              [r13] "=r" (r13_val),
              [r14] "=r" (r14_val),
              [r15] "=r" (r15_val),
        );
        ctx.rsp = rsp_val;
        ctx.rbp = rbp_val;
        ctx.rip = rip_val;
        ctx.rbx = rbx_val;
        ctx.rsi = rsi_val;
        ctx.rdi = rdi_val;
        ctx.r12 = r12_val;
        ctx.r13 = r13_val;
        ctx.r14 = r14_val;
        ctx.r15 = r15_val;
    } else if (builtin.cpu.arch == .aarch64) {
        var sp_val: u64 = 0;
        var fp_val: u64 = 0;
        var lr_val: u64 = 0;
        asm volatile (
            \\mov %[sp], sp
            \\mov %[fp], x29
            \\mov %[lr], x30
            : [sp] "=r" (sp_val),
              [fp] "=r" (fp_val),
              [lr] "=r" (lr_val),
        );
        ctx.rsp = sp_val;
        ctx.rbp = fp_val;
        ctx.rip = lr_val;
    }
    return ctx;
}

// ============================================================================
// Synthetic PE64 builder helper (used by selftest & unit tests)
// ============================================================================

const SyntheticStack = struct {
    base: u64,
    bytes: []const u8,

    fn readFn(user_ctx: ?*anyopaque, addr: u64, dst: []u8) bool {
        const self: *const SyntheticStack = @ptrCast(@alignCast(user_ctx orelse return false));
        if (addr < self.base) return false;
        const off = addr - self.base;
        if (off + dst.len > self.bytes.len) return false;
        const start: usize = @intCast(off);
        @memcpy(dst, self.bytes[start .. start + dst.len]);
        return true;
    }

    pub fn reader(self: *const SyntheticStack) MemReader {
        return .{
            .user_ctx = @constCast(@ptrCast(self)),
            .read_fn = &readFn,
        };
    }
};

fn putU16(buf: []u8, off: usize, v: u16) void {
    std.mem.writeInt(u16, buf[off..][0..2], v, .little);
}

fn putU32(buf: []u8, off: usize, v: u32) void {
    std.mem.writeInt(u32, buf[off..][0..4], v, .little);
}

fn putU64(buf: []u8, off: usize, v: u64) void {
    std.mem.writeInt(u64, buf[off..][0..8], v, .little);
}

fn writeSectionHeader(
    buf: []u8,
    off: usize,
    name: *const [8]u8,
    vsize: u32,
    vaddr: u32,
    raw_size: u32,
    raw_ptr: u32,
    chars: u32,
) void {
    @memcpy(buf[off .. off + 8], name);
    putU32(buf, off + 8, vsize);
    putU32(buf, off + 12, vaddr);
    putU32(buf, off + 16, raw_size);
    putU32(buf, off + 20, raw_ptr);
    putU32(buf, off + 36, chars);
}

/// Builds a valid minimal PE64 binary in memory containing `.text`, `.pdata`, and `.xdata`
/// with 3 sorted functions exercising frame pointers, pushes, large/small allocs, saved GP/XMM,
/// exception handler RVA, and chained unwind info.
pub fn buildSyntheticPe64(allocator: std.mem.Allocator) ![]u8 {
    // File layout:
    //   0x000..0x200: DOS + PE64 headers + 3 section headers
    //   0x200..0x400: .text  (RVA 0x1000)
    //   0x400..0x600: .pdata (RVA 0x2000)
    //   0x600..0x800: .xdata (RVA 0x3000)
    var img = try allocator.alloc(u8, 0x800);
    @memset(img, 0);

    // DOS header
    putU16(img, 0x00, DOS_MAGIC);
    putU32(img, 0x3C, 0x80);

    // PE signature + COFF header at 0x80
    const pe_off: usize = 0x80;
    putU32(img, pe_off, PE_SIGNATURE);
    const coff_off = pe_off + 4;
    putU16(img, coff_off + 0, IMAGE_FILE_MACHINE_AMD64);
    putU16(img, coff_off + 2, 3); // 3 sections
    putU16(img, coff_off + 16, 240); // Optional header size (PE32+)
    putU16(img, coff_off + 18, 0x0022); // EXECUTABLE_IMAGE | LARGE_ADDRESS_AWARE

    // PE32+ Optional header at coff_off + 20 = 0x98
    const opt_off = coff_off + 20;
    putU16(img, opt_off + 0, PE32PLUS_MAGIC);
    putU32(img, opt_off + 16, 0x1000); // Entry point RVA
    putU64(img, opt_off + 24, 0x0000_0001_4000_0000); // ImageBase
    putU32(img, opt_off + 56, 0x4000); // SizeOfImage
    putU32(img, opt_off + 108, 16); // NumberOfRvaAndSizes

    // Data Directory #3 (Exception Table -> .pdata at RVA 0x2000, 3 * 12 = 36 bytes)
    const dir3_off = opt_off + 112 + DIR_EXCEPTION * 8;
    putU32(img, dir3_off, 0x2000);
    putU32(img, dir3_off + 4, 36);

    // Section headers at opt_off + 240 = 0x188
    const sec_off = opt_off + 240;
    writeSectionHeader(img, sec_off + 0, ".text\x00\x00\x00", 0x200, 0x1000, 0x200, 0x200, 0x6000_0020);
    writeSectionHeader(img, sec_off + 40, ".pdata\x00\x00", 0x200, 0x2000, 0x200, 0x400, 0x4000_0040);
    writeSectionHeader(img, sec_off + 80, ".xdata\x00\x00", 0x200, 0x3000, 0x200, 0x600, 0x4000_0040);

    // .pdata at file offset 0x400: 3 sorted RuntimeFunctions
    // Func 0: [0x1000..0x1080), unwind_data = 0x3000 (standard frame w/ push rbp, push rbx, alloc small 0x28, set fpreg, save r12, save xmm6, ehandler)
    putU32(img, 0x400 + 0, 0x1000);
    putU32(img, 0x400 + 4, 0x1080);
    putU32(img, 0x400 + 8, 0x3000);

    // Func 1: [0x1100..0x1190), unwind_data = 0x3040 (large alloc 0x200 + push r15)
    putU32(img, 0x400 + 12, 0x1100);
    putU32(img, 0x400 + 16, 0x1190);
    putU32(img, 0x400 + 20, 0x3040);

    // Func 2: [0x1200..0x1240), unwind_data = 0x3060 (chained to Func 1, pushes rdi)
    putU32(img, 0x400 + 24, 0x1200);
    putU32(img, 0x400 + 28, 0x1240);
    putU32(img, 0x400 + 32, 0x3060);

    // .xdata[0] at file offset 0x600 (RVA 0x3000):
    // Prolog sequence:
    //   +0x01: push rbp (reg 5)
    //   +0x02: push rbx (reg 3)
    //   +0x06: sub rsp, 0x28 (ALLOC_SMALL op_info=4 => 4*8+8 = 40 = 0x28)
    //   +0x0A: lea rbp, [rsp+0x10] (SET_FPREG, frame_reg=5(rbp), frame_off=1 => 16 bytes)
    //   +0x0F: mov [rsp+0x18], r12 (SAVE_NONVOL reg=12, scaled_off=3 => 0x18)
    //   +0x16: movaps [rsp+0x00], xmm6 (SAVE_XMM128 reg=6, scaled_off=0 => 0x00)
    // Unwind codes stored in reverse prolog order (total 7 slots, padded to 8):
    //   slot 0-1: SAVE_XMM128 xmm6 @+0x16, off=0
    //   slot 2-3: SAVE_NONVOL r12 @+0x0F, off=3 (0x18)
    //   slot 4:   SET_FPREG @+0x0A
    //   slot 5:   ALLOC_SMALL 0x28 @+0x06
    //   slot 6:   PUSH_NONVOL rbx @+0x02
    //   slot 7:   PUSH_NONVOL rbp @+0x01
    // Total = 8 slots (already even) + exception handler RVA 0x10F0.
    const x0: usize = 0x600;
    img[x0 + 0] = 1 | (@as(u8, UNW_FLAG_EHANDLER) << 3); // version=1, EHANDLER
    img[x0 + 1] = 0x16; // size_of_prolog
    img[x0 + 2] = 8; // count_of_codes
    img[x0 + 3] = 5 | (1 << 4); // frame_reg=rbp(5), frame_off=1 (0x10)
    // slot 0-1: SAVE_XMM128 xmm6, offset 0
    img[x0 + 4] = 0x16;
    img[x0 + 5] = @as(u8, @intFromEnum(UnwindOpCode.UWOP_SAVE_XMM128)) | (6 << 4);
    putU16(img, x0 + 6, 0);
    // slot 2-3: SAVE_NONVOL r12, offset 3*8=0x18
    img[x0 + 8] = 0x0F;
    img[x0 + 9] = @as(u8, @intFromEnum(UnwindOpCode.UWOP_SAVE_NONVOL)) | (12 << 4);
    putU16(img, x0 + 10, 3);
    // slot 4: SET_FPREG
    img[x0 + 12] = 0x0A;
    img[x0 + 13] = @as(u8, @intFromEnum(UnwindOpCode.UWOP_SET_FPREG));
    // slot 5: ALLOC_SMALL 0x28 (op_info=4)
    img[x0 + 14] = 0x06;
    img[x0 + 15] = @as(u8, @intFromEnum(UnwindOpCode.UWOP_ALLOC_SMALL)) | (4 << 4);
    // slot 6: PUSH_NONVOL rbx (3)
    img[x0 + 16] = 0x02;
    img[x0 + 17] = @as(u8, @intFromEnum(UnwindOpCode.UWOP_PUSH_NONVOL)) | (3 << 4);
    // slot 7: PUSH_NONVOL rbp (5)
    img[x0 + 18] = 0x01;
    img[x0 + 19] = @as(u8, @intFromEnum(UnwindOpCode.UWOP_PUSH_NONVOL)) | (5 << 4);
    // Exception handler RVA at x0 + 4 + 8*2 = x0 + 20
    putU32(img, x0 + 20, 0x10F0);

    // .xdata[1] at file offset 0x640 (RVA 0x3040):
    //   slot 0-1: ALLOC_LARGE (info=0, scaled=0x40 => 0x200 bytes) @+0x08
    //   slot 2:   PUSH_NONVOL r15 @+0x02
    const x1: usize = 0x640;
    img[x1 + 0] = 1; // version=1, NHANDLER
    img[x1 + 1] = 0x08;
    img[x1 + 2] = 3; // 3 slots
    img[x1 + 3] = 0; // no frame register
    img[x1 + 4] = 0x08;
    img[x1 + 5] = @as(u8, @intFromEnum(UnwindOpCode.UWOP_ALLOC_LARGE)) | (0 << 4);
    putU16(img, x1 + 6, 0x40); // 0x40 * 8 = 0x200
    img[x1 + 8] = 0x02;
    img[x1 + 9] = @as(u8, @intFromEnum(UnwindOpCode.UWOP_PUSH_NONVOL)) | (15 << 4);

    // .xdata[2] at file offset 0x660 (RVA 0x3060):
    //   Chained to Func 1, pushes rdi (reg 7) at +0x01
    const x2: usize = 0x660;
    img[x2 + 0] = 1 | (@as(u8, UNW_FLAG_CHAININFO) << 3);
    img[x2 + 1] = 0x01;
    img[x2 + 2] = 1; // 1 slot -> padded to 2 slots (4 bytes)
    img[x2 + 3] = 0;
    img[x2 + 4] = 0x01;
    img[x2 + 5] = @as(u8, @intFromEnum(UnwindOpCode.UWOP_PUSH_NONVOL)) | (7 << 4);
    // padding slot at x2 + 6..8, chained RuntimeFunction at x2 + 8:
    putU32(img, x2 + 8, 0x1100);
    putU32(img, x2 + 12, 0x1190);
    putU32(img, x2 + 16, 0x3040);

    return img;
}

/// Runs the built-in self-test verifying host inline-asm context capture and
/// full synthetic PE64 `.pdata`/`.xdata` virtual frame unwinding.
pub fn runSelfTest(allocator: std.mem.Allocator) !void {
    // 1. Verify inline-asm host context capture
    const host_ctx = captureCurrentContext();
    if (builtin.cpu.arch == .x86_64 or builtin.cpu.arch == .aarch64) {
        if (host_ctx.rsp == 0 or host_ctx.rip == 0) return error.ContextCaptureFailed;
    }

    // 2. Parse synthetic PE64 and verify .pdata lookup + .xdata decode + virtual unwind
    const pe_bytes = try buildSyntheticPe64(allocator);
    defer allocator.free(pe_bytes);

    var pe = try Pe64Image.parse(allocator, pe_bytes);
    defer pe.deinit(allocator);

    if (pe.runtime_functions.len != 3) return error.SelfTestMismatch;

    const rf = pe.lookupRuntimeFunction(0x1020) orelse return error.SelfTestMismatch;
    if (rf.begin_address != 0x1000 or rf.end_address != 0x1080) return error.SelfTestMismatch;

    var info = try pe.decodeUnwindInfo(allocator, rf);
    defer info.deinit(allocator);

    if (info.ops.len != 6) return error.SelfTestMismatch;
    if (info.exception_handler_rva != 0x10F0) return error.SelfTestMismatch;

    // Construct synthetic stack matching Func 0 prolog:
    //   fixed alloc base (RSP after prolog): 0x7FFF_0000
    //   [0x00..0x10]: saved xmm6 = (0x1122334455667788, 0x99AABBCCDDEEFF00)
    //   [0x18..0x20]: saved r12  = 0xCAFE_BABE_1234_5678
    //   [0x28..0x30]: pushed rbx = 0xDEAD_BEEF_0000_0001
    //   [0x30..0x38]: pushed rbp = 0x7FFF_0100
    //   [0x38..0x40]: return RIP = 0x0000_0001_4000_5555
    // Simulate dynamic alloca reducing RSP by 0x20 below fixed base, while RBP = base + 0x10.
    const stack_base: u64 = 0x7FFF_0000;
    var stack_mem: [0x80]u8 = @splat(0);
    putU64(&stack_mem, 0x00, 0x1122_3344_5566_7788);
    putU64(&stack_mem, 0x08, 0x99AA_BBCC_DDEE_FF00);
    putU64(&stack_mem, 0x18, 0xCAFE_BABE_1234_5678);
    putU64(&stack_mem, 0x28, 0xDEAD_BEEF_0000_0001);
    putU64(&stack_mem, 0x30, 0x7FFF_0100);
    putU64(&stack_mem, 0x38, 0x0000_0001_4000_5555);

    const stack = SyntheticStack{ .base = stack_base, .bytes = &stack_mem };
    var ctx = X64Context{
        .rsp = stack_base - 0x20, // dynamically adjusted RSP; SET_FPREG must recover stack_base
        .rbp = stack_base + 0x10,
        .rip = pe.image_base + 0x1020,
        .rbx = 0x1111,
        .r12 = 0x2222,
    };

    const has_caller = try unwindStep(&ctx, pe.image_base, 0x1020, &info, stack.reader());
    if (!has_caller) return error.SelfTestMismatch;
    if (ctx.rip != 0x0000_0001_4000_5555) return error.SelfTestMismatch;
    if (ctx.rsp != stack_base + 0x40) return error.SelfTestMismatch;
    if (ctx.rbp != 0x7FFF_0100) return error.SelfTestMismatch;
    if (ctx.rbx != 0xDEAD_BEEF_0000_0001) return error.SelfTestMismatch;
    if (ctx.r12 != 0xCAFE_BABE_1234_5678) return error.SelfTestMismatch;
    if (ctx.xmm[6].lo != 0x1122_3344_5566_7788 or ctx.xmm[6].hi != 0x99AA_BBCC_DDEE_FF00) {
        return error.SelfTestMismatch;
    }
}

// ============================================================================
// Unit Tests
// ============================================================================

test "PE64 .pdata parsing, binary search, and .xdata unwind op decoding" {
    const allocator = std.testing.allocator;
    const pe_bytes = try buildSyntheticPe64(allocator);
    defer allocator.free(pe_bytes);

    var pe = try Pe64Image.parse(allocator, pe_bytes);
    defer pe.deinit(allocator);

    try std.testing.expectEqual(@as(u16, IMAGE_FILE_MACHINE_AMD64), pe.machine);
    try std.testing.expectEqual(@as(u64, 0x0000_0001_4000_0000), pe.image_base);
    try std.testing.expectEqual(@as(usize, 3), pe.runtime_functions.len);

    // Binary search hit & miss checks
    try std.testing.expect(pe.lookupRuntimeFunction(0x0FFF) == null);
    try std.testing.expect(pe.lookupRuntimeFunction(0x1080) == null);
    try std.testing.expect(pe.lookupRuntimeFunction(0x1240) == null);

    const rf0 = pe.lookupRuntimeFunction(0x1000).?;
    try std.testing.expectEqual(@as(u32, 0x1000), rf0.begin_address);
    const rf1 = pe.lookupRuntimeFunction(0x1150).?;
    try std.testing.expectEqual(@as(u32, 0x1100), rf1.begin_address);
    const rf2 = pe.lookupRuntimeFunction(0x123F).?;
    try std.testing.expectEqual(@as(u32, 0x1200), rf2.begin_address);

    // Decode Func 0 unwind info
    var info0 = try pe.decodeUnwindInfo(allocator, rf0);
    defer info0.deinit(allocator);
    try std.testing.expectEqual(@as(u3, 1), info0.version);
    try std.testing.expect(info0.hasExceptionHandler());
    try std.testing.expect(!info0.isChained());
    try std.testing.expectEqual(@as(u4, 5), info0.frame_register);
    try std.testing.expectEqual(@as(u64, 0x10), info0.frameOffsetBytes());
    try std.testing.expectEqual(@as(?u32, 0x10F0), info0.exception_handler_rva);
    try std.testing.expectEqual(@as(usize, 6), info0.ops.len);
    try std.testing.expectEqual(UnwindOpCode.UWOP_SAVE_XMM128, info0.ops[0].op);
    try std.testing.expectEqual(UnwindOpCode.UWOP_SAVE_NONVOL, info0.ops[1].op);
    try std.testing.expectEqual(@as(u64, 0x18), info0.ops[1].stack_offset);
    try std.testing.expectEqual(UnwindOpCode.UWOP_SET_FPREG, info0.ops[2].op);
    try std.testing.expectEqual(UnwindOpCode.UWOP_ALLOC_SMALL, info0.ops[3].op);
    try std.testing.expectEqual(@as(u64, 0x28), info0.ops[3].alloc_size);

    const formatted = try info0.ops[1].formatAlloc(allocator);
    defer allocator.free(formatted);
    try std.testing.expect(std.mem.indexOf(u8, formatted, "UWOP_SAVE_NONVOL r12") != null);
}

test "PE64 virtual stack unwind with chained UNW_FLAG_CHAININFO and machine frame" {
    const allocator = std.testing.allocator;
    const pe_bytes = try buildSyntheticPe64(allocator);
    defer allocator.free(pe_bytes);

    var pe = try Pe64Image.parse(allocator, pe_bytes);
    defer pe.deinit(allocator);

    // Func 2 (chained to Func 1):
    //   [RSP+0x000]: pushed rdi = 0xAA01
    //   [RSP+0x008..0x208]: 0x200 bytes allocated by Func 1
    //   [RSP+0x208]: pushed r15 = 0xBB02
    //   [RSP+0x210]: return RIP = 0x14000_9999
    const stack_base: u64 = 0x6000_0000;
    var stack_mem: [0x240]u8 = @splat(0);
    putU64(&stack_mem, 0x000, 0xAA01);
    putU64(&stack_mem, 0x208, 0xBB02);
    putU64(&stack_mem, 0x210, 0x0000_0001_4000_9999);

    const stack = SyntheticStack{ .base = stack_base, .bytes = &stack_mem };
    var ctx = X64Context{
        .rsp = stack_base,
        .rip = pe.image_base + 0x1210,
    };

    const ok = try unwindFrameInImage(&pe, allocator, &ctx, 0x1210, stack.reader());
    try std.testing.expect(ok);
    try std.testing.expectEqual(@as(u64, 0xAA01), ctx.rdi);
    try std.testing.expectEqual(@as(u64, 0xBB02), ctx.r15);
    try std.testing.expectEqual(@as(u64, 0x0000_0001_4000_9999), ctx.rip);
    try std.testing.expectEqual(stack_base + 0x218, ctx.rsp);

    // Verify UWOP_PUSH_MACHFRAME (with error code)
    var mach_ops = [_]DecodedUnwindOp{.{
        .code_offset = 0x00,
        .op = .UWOP_PUSH_MACHFRAME,
        .op_info = 1,
        .slots_consumed = 1,
        .has_error_code = true,
    }};
    const mach_info = DecodedUnwindInfo{
        .func_begin_rva = 0x5000,
        .version = 1,
        .flags = UNW_FLAG_NHANDLER,
        .size_of_prolog = 0,
        .count_of_codes = 1,
        .frame_register = 0,
        .frame_offset = 0,
        .ops = &mach_ops,
    };
    var trap_mem: [0x40]u8 = @splat(0);
    putU64(&trap_mem, 0x00, 0x0000_000E); // error code
    putU64(&trap_mem, 0x08, 0x1400_7777); // RIP
    putU64(&trap_mem, 0x10, 0x0033); // CS
    putU64(&trap_mem, 0x18, 0x0246); // EFLAGS
    putU64(&trap_mem, 0x20, 0x7000_8000); // Old RSP
    putU64(&trap_mem, 0x28, 0x002B); // SS

    const trap_stack = SyntheticStack{ .base = 0x7000_0000, .bytes = &trap_mem };
    var trap_ctx = X64Context{ .rsp = 0x7000_0000, .rip = 0x1400_5000 };
    const trap_ok = try unwindStep(&trap_ctx, 0x1400_0000, 0x5000, &mach_info, trap_stack.reader());
    try std.testing.expect(trap_ok);
    try std.testing.expectEqual(@as(u64, 0x1400_7777), trap_ctx.rip);
    try std.testing.expectEqual(@as(u64, 0x0246), trap_ctx.eflags);
    try std.testing.expectEqual(@as(u64, 0x7000_8000), trap_ctx.rsp);
}

test "inline-asm host context capture and selftest pass" {
    try runSelfTest(std.testing.allocator);
}
