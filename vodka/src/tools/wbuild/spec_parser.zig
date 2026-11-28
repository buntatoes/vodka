// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Build Tool (vodka-build) — .spec file parser and target architecture model.

const std = @import("std");

pub const TargetArch = enum {
    x86_64,
    i386,
    aarch64,

    pub fn fromString(s: []const u8) ?TargetArch {
        if (std.ascii.eqlIgnoreCase(s, "x86_64") or
            std.ascii.eqlIgnoreCase(s, "amd64") or
            std.ascii.eqlIgnoreCase(s, "win64") or
            std.mem.startsWith(u8, s, "x86_64-"))
        {
            return .x86_64;
        }
        if (std.ascii.eqlIgnoreCase(s, "i386") or
            std.ascii.eqlIgnoreCase(s, "i686") or
            std.ascii.eqlIgnoreCase(s, "x86") or
            std.mem.startsWith(u8, s, "i386-") or
            std.mem.startsWith(u8, s, "i686-"))
        {
            return .i386;
        }
        if (std.ascii.eqlIgnoreCase(s, "aarch64") or
            std.ascii.eqlIgnoreCase(s, "arm64") or
            std.mem.startsWith(u8, s, "aarch64-") or
            std.mem.startsWith(u8, s, "arm64-"))
        {
            return .aarch64;
        }
        return null;
    }

    pub fn coffMachine(self: TargetArch) u16 {
        return switch (self) {
            .x86_64 => 0x8664, // IMAGE_FILE_MACHINE_AMD64
            .i386 => 0x014C, // IMAGE_FILE_MACHINE_I386
            .aarch64 => 0xAA64, // IMAGE_FILE_MACHINE_ARM64
        };
    }

    pub fn is64Bit(self: TargetArch) bool {
        return switch (self) {
            .x86_64, .aarch64 => true,
            .i386 => false,
        };
    }

    pub fn name(self: TargetArch) []const u8 {
        return switch (self) {
            .x86_64 => "x86_64",
            .i386 => "i386",
            .aarch64 => "aarch64",
        };
    }
};

pub const Ordinal = union(enum) {
    number: u16,
    auto,
};

pub const CallConv = enum {
    stdcall,
    cdecl,
    fastcall,
    thiscall,
    varargs,
    pascal,
    stub,
    @"extern",
    equate,

    pub fn fromString(s: []const u8) ?CallConv {
        if (std.mem.eql(u8, s, "stdcall")) return .stdcall;
        if (std.mem.eql(u8, s, "cdecl")) return .cdecl;
        if (std.mem.eql(u8, s, "fastcall")) return .fastcall;
        if (std.mem.eql(u8, s, "thiscall")) return .thiscall;
        if (std.mem.eql(u8, s, "varargs")) return .varargs;
        if (std.mem.eql(u8, s, "pascal")) return .pascal;
        if (std.mem.eql(u8, s, "stub")) return .stub;
        if (std.mem.eql(u8, s, "extern")) return .@"extern";
        if (std.mem.eql(u8, s, "equate")) return .equate;
        return null;
    }

    pub fn isCallable(self: CallConv) bool {
        return switch (self) {
            .stdcall, .cdecl, .fastcall, .thiscall, .varargs, .pascal => true,
            .stub, .@"extern", .equate => false,
        };
    }
};

pub const ArgType = enum {
    long,
    s_long,
    ptr,
    str,
    wstr,
    int64,
    int128,
    float,
    double,
    segptr,
    word,
    s_word,

    pub fn fromString(s: []const u8) ?ArgType {
        if (std.mem.eql(u8, s, "long")) return .long;
        if (std.mem.eql(u8, s, "s_long")) return .s_long;
        if (std.mem.eql(u8, s, "ptr")) return .ptr;
        if (std.mem.eql(u8, s, "str")) return .str;
        if (std.mem.eql(u8, s, "wstr")) return .wstr;
        if (std.mem.eql(u8, s, "int64")) return .int64;
        if (std.mem.eql(u8, s, "int128")) return .int128;
        if (std.mem.eql(u8, s, "float")) return .float;
        if (std.mem.eql(u8, s, "double")) return .double;
        if (std.mem.eql(u8, s, "segptr")) return .segptr;
        if (std.mem.eql(u8, s, "word")) return .word;
        if (std.mem.eql(u8, s, "s_word")) return .s_word;
        return null;
    }

    /// Stack byte size on i386 (32-bit) for stdcall @N decoration.
    pub fn stackBytes32(self: ArgType) u32 {
        return switch (self) {
            .int64, .double => 8,
            .int128 => 16,
            .long, .s_long, .ptr, .str, .wstr, .float, .segptr, .word, .s_word => 4,
        };
    }

    pub fn cType(self: ArgType) []const u8 {
        return switch (self) {
            .long => "uint32_t",
            .s_long => "int32_t",
            .ptr => "void *",
            .str => "const char *",
            .wstr => "const uint16_t *",
            .int64 => "uint64_t",
            .int128 => "__int128",
            .float => "float",
            .double => "double",
            .segptr => "uint32_t",
            .word => "uint16_t",
            .s_word => "int16_t",
        };
    }
};

pub const EntryFlags = struct {
    arch_filter: ?[]u8 = null,
    norelay: bool = false,
    private: bool = false,
    noname: bool = false,
    ret16: bool = false,
    ret64: bool = false,
    i386: bool = false,
    register: bool = false,
    syscall: bool = false,
    import: bool = false,
    stub: bool = false,

    pub fn deinit(self: *EntryFlags, allocator: std.mem.Allocator) void {
        if (self.arch_filter) |a| allocator.free(a);
    }
};

pub const SpecEntry = struct {
    line: u32,
    ordinal: Ordinal,
    call_conv: CallConv,
    flags: EntryFlags = .{},
    export_name: []u8,
    args: std.ArrayList(ArgType) = .empty,
    target: ?[]u8 = null, // forwarder ("dll.sym"), internal handler name, or equate value

    pub fn deinit(self: *SpecEntry, allocator: std.mem.Allocator) void {
        self.flags.deinit(allocator);
        allocator.free(self.export_name);
        self.args.deinit(allocator);
        if (self.target) |t| allocator.free(t);
    }

    /// True when the entry forwards to another DLL (e.g. `kernelbase.GetLastError`).
    pub fn isForwarder(self: *const SpecEntry) bool {
        if (self.call_conv == .equate) return false;
        const tgt = self.target orelse return false;
        return std.mem.indexOfScalar(u8, tgt, '.') != null;
    }

    /// Effective internal C symbol name (defaults to export_name when no explicit handler is set).
    pub fn handlerName(self: *const SpecEntry) []const u8 {
        if (self.target) |tgt| {
            if (!self.isForwarder()) return tgt;
        }
        return self.export_name;
    }

    /// Total stack argument bytes on i386 for stdcall/pascal/fastcall/thiscall.
    pub fn stackBytes32(self: *const SpecEntry) u32 {
        var total: u32 = 0;
        for (self.args.items) |arg| {
            total += arg.stackBytes32();
        }
        return total;
    }

    /// Check whether this entry is active on `arch` (evaluates `-arch=...` and `-i386`).
    pub fn appliesToArch(self: *const SpecEntry, arch: TargetArch) bool {
        if (self.flags.i386 and arch != .i386) return false;
        const filter = self.flags.arch_filter orelse return true;

        var has_positive = false;
        var positive_match = false;

        var it = std.mem.splitScalar(u8, filter, ',');
        while (it.next()) |raw_item| {
            const item = std.mem.trim(u8, raw_item, " \t");
            if (item.len == 0) continue;
            const negated = item[0] == '!';
            const spec_arch = if (negated) item[1..] else item;
            const matched = matchesArchToken(spec_arch, arch);
            if (negated) {
                if (matched) return false;
            } else {
                has_positive = true;
                if (matched) positive_match = true;
            }
        }

        if (has_positive) return positive_match;
        return true;
    }
};

fn matchesArchToken(tok: []const u8, arch: TargetArch) bool {
    if (std.ascii.eqlIgnoreCase(tok, "win32")) return arch == .i386;
    if (std.ascii.eqlIgnoreCase(tok, "win64")) return arch == .x86_64 or arch == .aarch64;
    if (std.ascii.eqlIgnoreCase(tok, "i386") or std.ascii.eqlIgnoreCase(tok, "x86")) return arch == .i386;
    if (std.ascii.eqlIgnoreCase(tok, "x86_64") or std.ascii.eqlIgnoreCase(tok, "amd64")) return arch == .x86_64;
    if (std.ascii.eqlIgnoreCase(tok, "arm64") or std.ascii.eqlIgnoreCase(tok, "aarch64")) return arch == .aarch64;
    return false;
}

pub const SpecFile = struct {
    entries: std.ArrayList(SpecEntry) = .empty,

    pub fn deinit(self: *SpecFile, allocator: std.mem.Allocator) void {
        for (self.entries.items) |*e| e.deinit(allocator);
        self.entries.deinit(allocator);
    }
};

pub const SpecParseError = error{
    InvalidOrdinal,
    MissingCallConv,
    UnknownCallConv,
    UnknownFlag,
    MissingExportName,
    UnterminatedArgList,
    UnknownArgType,
    MissingEquateValue,
    OutOfMemory,
};

fn skipSpaces(s: []const u8, idx: *usize) void {
    while (idx.* < s.len and (s[idx.*] == ' ' or s[idx.*] == '\t')) : (idx.* += 1) {}
}

fn readWord(s: []const u8, idx: *usize) []const u8 {
    skipSpaces(s, idx);
    const start = idx.*;
    while (idx.* < s.len and s[idx.*] != ' ' and s[idx.*] != '\t' and s[idx.*] != '(' and s[idx.*] != ')') : (idx.* += 1) {}
    return s[start..idx.*];
}

fn parseSpecLine(allocator: std.mem.Allocator, raw_line: []const u8, line_no: u32) SpecParseError!?SpecEntry {
    // Strip '#' comments and CR/LF
    var line = raw_line;
    if (std.mem.indexOfScalar(u8, line, '#')) |hash_idx| {
        // Preserve forwarder ordinal syntax like "kernel32.#42" where '#' follows '.'
        var scan: usize = hash_idx;
        while (scan < line.len) {
            if (line[scan] == '#') {
                if (scan > 0 and line[scan - 1] == '.') {
                    scan += 1;
                    continue;
                }
                line = line[0..scan];
                break;
            }
            scan += 1;
        }
    }
    line = std.mem.trim(u8, line, " \t\r\n");
    if (line.len == 0) return null;

    var idx: usize = 0;

    // 1. Ordinal: '@' or decimal integer
    const ord_tok = readWord(line, &idx);
    if (ord_tok.len == 0) return null;
    const ordinal: Ordinal = if (std.mem.eql(u8, ord_tok, "@"))
        .auto
    else blk: {
        const num = std.fmt.parseInt(u16, ord_tok, 10) catch return error.InvalidOrdinal;
        if (num == 0) return error.InvalidOrdinal;
        break :blk .{ .number = num };
    };

    // 2. Calling convention
    const cc_tok = readWord(line, &idx);
    if (cc_tok.len == 0) return error.MissingCallConv;
    const call_conv = CallConv.fromString(cc_tok) orelse return error.UnknownCallConv;

    // 3. Optional flags starting with '-'
    var flags = EntryFlags{};
    errdefer flags.deinit(allocator);

    var export_name_slice: []const u8 = "";
    while (true) {
        const tok = readWord(line, &idx);
        if (tok.len == 0) return error.MissingExportName;

        if (tok[0] == '-' and tok.len > 1) {
            if (std.mem.startsWith(u8, tok, "-arch=")) {
                if (flags.arch_filter) |old| allocator.free(old);
                flags.arch_filter = try allocator.dupe(u8, tok[6..]);
            } else if (std.mem.eql(u8, tok, "-norelay")) {
                flags.norelay = true;
            } else if (std.mem.eql(u8, tok, "-private")) {
                flags.private = true;
            } else if (std.mem.eql(u8, tok, "-noname")) {
                flags.noname = true;
            } else if (std.mem.eql(u8, tok, "-ret16")) {
                flags.ret16 = true;
            } else if (std.mem.eql(u8, tok, "-ret64")) {
                flags.ret64 = true;
            } else if (std.mem.eql(u8, tok, "-i386")) {
                flags.i386 = true;
            } else if (std.mem.eql(u8, tok, "-register")) {
                flags.register = true;
            } else if (std.mem.eql(u8, tok, "-syscall")) {
                flags.syscall = true;
            } else if (std.mem.eql(u8, tok, "-import")) {
                flags.import = true;
            } else if (std.mem.eql(u8, tok, "-stub")) {
                flags.stub = true;
            } else if (std.mem.startsWith(u8, tok, "-version=")) {
                // Recognized metadata flag
            } else {
                return error.UnknownFlag;
            }
            continue;
        }

        export_name_slice = tok;
        break;
    }

    if (std.mem.eql(u8, export_name_slice, "@")) {
        flags.noname = true;
    }

    var entry = SpecEntry{
        .line = line_no,
        .ordinal = ordinal,
        .call_conv = call_conv,
        .flags = flags,
        .export_name = try allocator.dupe(u8, export_name_slice),
    };
    errdefer entry.deinit(allocator);

    // 4. Optional parameter list: (long ptr str ...)
    skipSpaces(line, &idx);
    if (idx < line.len and line[idx] == '(') {
        idx += 1;
        const close_rel = std.mem.indexOfScalar(u8, line[idx..], ')') orelse return error.UnterminatedArgList;
        const arg_section = line[idx .. idx + close_rel];
        idx += close_rel + 1;

        var arg_it = std.mem.tokenizeAny(u8, arg_section, " \t,");
        while (arg_it.next()) |at| {
            if (std.mem.eql(u8, at, "...")) continue;
            const parsed_arg = ArgType.fromString(at) orelse return error.UnknownArgType;
            try entry.args.append(allocator, parsed_arg);
        }
    }

    // 5. Optional target: forwarder (dll.func), internal handler name, or equate value
    skipSpaces(line, &idx);
    if (idx < line.len) {
        const rest = std.mem.trim(u8, line[idx..], " \t");
        if (rest.len > 0) {
            entry.target = try allocator.dupe(u8, rest);
        }
    }

    if (call_conv == .equate and entry.target == null) {
        return error.MissingEquateValue;
    }

    return entry;
}

pub fn parseSpec(allocator: std.mem.Allocator, source: []const u8) SpecParseError!SpecFile {
    var spec = SpecFile{};
    errdefer spec.deinit(allocator);

    var line_no: u32 = 1;
    var it = std.mem.splitScalar(u8, source, '\n');
    while (it.next()) |raw_line| {
        if (try parseSpecLine(allocator, raw_line, line_no)) |entry| {
            try spec.entries.append(allocator, entry);
        }
        line_no += 1;
    }

    return spec;
}

test "spec_parser parses ordinals, conventions, flags, arg types, and forwarders" {
    const src =
        \\# Sample Vodka kernel32 spec
        \\1 stdcall -ret64 -syscall NtQuerySystemInformation(long ptr long ptr)
        \\@ stdcall GetLastError() kernelbase.GetLastError
        \\42 cdecl -norelay -private -arch=x86_64,arm64 InternalHelper(str wstr int64 int128 float double segptr word s_word) my_helper
        \\100 fastcall -noname -i386 @ (long ptr) fast_impl
        \\@ thiscall CppMethod(ptr long)
        \\@ varargs TracePrintf(str)
        \\@ pascal LegacyCall(word)
        \\@ stub UnimplementedFunc
        \\@ extern GlobalVersionData g_version
        \\200 equate KERNEL_MAGIC 0x1234
        \\@ stdcall -import -register -ret16 -stub FlagShowcase(long) kernel32.#42
    ;

    var spec = try parseSpec(std.testing.allocator, src);
    defer spec.deinit(std.testing.allocator);

    try std.testing.expectEqual(@as(usize, 11), spec.entries.items.len);

    const e0 = spec.entries.items[0];
    try std.testing.expectEqual(Ordinal{ .number = 1 }, e0.ordinal);
    try std.testing.expectEqual(CallConv.stdcall, e0.call_conv);
    try std.testing.expect(e0.flags.ret64);
    try std.testing.expect(e0.flags.syscall);
    try std.testing.expectEqual(@as(usize, 4), e0.args.items.len);
    try std.testing.expectEqual(@as(u32, 16), e0.stackBytes32());

    const e1 = spec.entries.items[1];
    try std.testing.expectEqual(Ordinal.auto, e1.ordinal);
    try std.testing.expect(e1.isForwarder());
    try std.testing.expectEqualStrings("kernelbase.GetLastError", e1.target.?);

    const e2 = spec.entries.items[2];
    try std.testing.expect(e2.flags.norelay);
    try std.testing.expect(e2.flags.private);
    try std.testing.expect(e2.appliesToArch(.x86_64));
    try std.testing.expect(e2.appliesToArch(.aarch64));
    try std.testing.expect(!e2.appliesToArch(.i386));
    try std.testing.expectEqual(@as(usize, 9), e2.args.items.len);
    try std.testing.expectEqualStrings("my_helper", e2.handlerName());

    const e3 = spec.entries.items[3];
    try std.testing.expect(e3.flags.noname);
    try std.testing.expect(e3.flags.i386);
    try std.testing.expect(e3.appliesToArch(.i386));
    try std.testing.expect(!e3.appliesToArch(.x86_64));

    const e8 = spec.entries.items[8];
    try std.testing.expectEqual(CallConv.@"extern", e8.call_conv);
    try std.testing.expectEqualStrings("g_version", e8.handlerName());

    const e9 = spec.entries.items[9];
    try std.testing.expectEqual(CallConv.equate, e9.call_conv);
    try std.testing.expectEqualStrings("0x1234", e9.target.?);

    const e10 = spec.entries.items[10];
    try std.testing.expect(e10.flags.import and e10.flags.register and e10.flags.ret16 and e10.flags.stub);
    try std.testing.expect(e10.isForwarder());
    try std.testing.expectEqualStrings("kernel32.#42", e10.target.?);
}
