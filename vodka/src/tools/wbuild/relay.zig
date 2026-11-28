// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Build Tool (vodka-build) — Architecture-specific relay thunks, stubs, and syscall tables.

const std = @import("std");
const sp = @import("spec_parser.zig");

pub const OutputMode = enum {
    dll,
    exe,
};

fn appendFmt(allocator: std.mem.Allocator, out: *std.ArrayList(u8), comptime fmt: []const u8, args: anytype) !void {
    const s = try std.fmt.allocPrint(allocator, fmt, args);
    defer allocator.free(s);
    try out.appendSlice(allocator, s);
}

fn sanitizeIdentAlloc(allocator: std.mem.Allocator, s: []const u8) ![]u8 {
    var out = try allocator.alloc(u8, s.len);
    for (s, 0..) |ch, i| {
        out[i] = if (std.ascii.isAlphanumeric(ch) or ch == '_') ch else '_';
    }
    return out;
}

fn emitCallingConvAttr(arch: sp.TargetArch, cc: sp.CallConv) []const u8 {
    return switch (arch) {
        .x86_64 => "__attribute__((ms_abi)) ",
        .aarch64 => "",
        .i386 => switch (cc) {
            .stdcall, .pascal => "__attribute__((stdcall)) ",
            .fastcall => "__attribute__((fastcall)) ",
            .thiscall => "__attribute__((thiscall)) ",
            else => "__attribute__((cdecl)) ",
        },
    };
}

fn emitCArgList(allocator: std.mem.Allocator, out: *std.ArrayList(u8), entry: *const sp.SpecEntry) !void {
    if (entry.args.items.len == 0) {
        if (entry.call_conv == .varargs) {
            try out.appendSlice(allocator, "...");
        } else {
            try out.appendSlice(allocator, "void");
        }
        return;
    }
    for (entry.args.items, 0..) |arg, idx| {
        if (idx > 0) try out.appendSlice(allocator, ", ");
        try appendFmt(allocator, out, "{s} a{d}", .{ arg.cType(), idx });
    }
    if (entry.call_conv == .varargs) {
        try out.appendSlice(allocator, ", ...");
    }
}

fn emitRelayAsm(
    allocator: std.mem.Allocator,
    out: *std.ArrayList(u8),
    sym_name: []const u8,
    handler_name: []const u8,
    entry: *const sp.SpecEntry,
    arch: sp.TargetArch,
) !void {
    switch (arch) {
        .x86_64 => {
            try appendFmt(allocator, out,
                \\__asm__(
                \\    ".text\n"
                \\    ".globl __vodka_relay_{s}\n"
                \\    "__vodka_relay_{s}:\n"
                \\    "    subq $0x28, %%rsp\n"
                \\    "    movq %%rcx, 0x20(%%rsp)\n"
                \\    "    call __vodka_relay_enter\n"
                \\    "    movq 0x20(%%rsp), %%rcx\n"
                \\    "    call {s}\n"
                \\    "    addq $0x28, %%rsp\n"
                \\    "    ret\n"
                \\);
                \\
            , .{ sym_name, sym_name, handler_name });
        },
        .i386 => {
            const stack_bytes = entry.stackBytes32();
            const ret_insn = if (entry.call_conv == .stdcall or entry.call_conv == .pascal)
                try std.fmt.allocPrint(allocator, "ret ${d}", .{stack_bytes})
            else
                try allocator.dupe(u8, "ret");
            defer allocator.free(ret_insn);

            try appendFmt(allocator, out,
                \\__asm__(
                \\    ".text\n"
                \\    ".globl ___vodka_relay_{s}\n"
                \\    "___vodka_relay_{s}:\n"
                \\    "    pushl %%ebp\n"
                \\    "    movl %%esp, %%ebp\n"
                \\    "    call ___vodka_relay_enter\n"
                \\    "    call _{s}\n"
                \\    "    popl %%ebp\n"
                \\    "    {s}\n"
                \\);
                \\
            , .{ sym_name, sym_name, handler_name, ret_insn });
        },
        .aarch64 => {
            try appendFmt(allocator, out,
                \\__asm__(
                \\    ".text\n"
                \\    ".globl __vodka_relay_{s}\n"
                \\    "__vodka_relay_{s}:\n"
                \\    "    stp x29, x30, [sp, #-16]!\n"
                \\    "    mov x29, sp\n"
                \\    "    bl __vodka_relay_enter\n"
                \\    "    bl {s}\n"
                \\    "    ldp x29, x30, [sp], #16\n"
                \\    "    ret\n"
                \\);
                \\
            , .{ sym_name, sym_name, handler_name });
        },
    }
}

fn emitSyscallAsm(
    allocator: std.mem.Allocator,
    out: *std.ArrayList(u8),
    sym_name: []const u8,
    syscall_num: u32,
    entry: *const sp.SpecEntry,
    arch: sp.TargetArch,
) !void {
    switch (arch) {
        .x86_64 => {
            try appendFmt(allocator, out,
                \\__asm__(
                \\    ".text\n"
                \\    ".globl __vodka_syscall_{s}\n"
                \\    "__vodka_syscall_{s}:\n"
                \\    "    movq %%rcx, %%r10\n"
                \\    "    movl ${d}, %%eax\n"
                \\    "    syscall\n"
                \\    "    ret\n"
                \\);
                \\
            , .{ sym_name, sym_name, syscall_num });
        },
        .i386 => {
            const stack_bytes = entry.stackBytes32();
            try appendFmt(allocator, out,
                \\__asm__(
                \\    ".text\n"
                \\    ".globl ___vodka_syscall_{s}\n"
                \\    "___vodka_syscall_{s}:\n"
                \\    "    movl ${d}, %%eax\n"
                \\    "    leal 4(%%esp), %%edx\n"
                \\    "    int $0x2e\n"
                \\    "    ret ${d}\n"
                \\);
                \\
            , .{ sym_name, sym_name, syscall_num, stack_bytes });
        },
        .aarch64 => {
            try appendFmt(allocator, out,
                \\__asm__(
                \\    ".text\n"
                \\    ".globl __vodka_syscall_{s}\n"
                \\    "__vodka_syscall_{s}:\n"
                \\    "    mov x8, #{d}\n"
                \\    "    svc #0\n"
                \\    "    ret\n"
                \\);
                \\
            , .{ sym_name, sym_name, syscall_num });
        },
    }
}

/// Generate a C + architecture-specific assembly source file implementing:
/// - Stub entry points for `stub` / `-stub` exports
/// - Relay thunks for traceable callable exports (unless `-norelay`)
/// - Syscall thunks and a static syscall dispatcher table for `-syscall` exports
/// - Module descriptor & entry point scaffolding (`--dll` or `--exe`)
pub fn emitRelayAlloc(
    allocator: std.mem.Allocator,
    spec: *const sp.SpecFile,
    module_name: []const u8,
    arch: sp.TargetArch,
    mode: OutputMode,
) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    const mod_ident = try sanitizeIdentAlloc(allocator, module_name);
    defer allocator.free(mod_ident);

    try appendFmt(allocator, &out,
        \\/* Generated by vodka-build ({s}, mode={s}) for {s} */
        \\#include <stdint.h>
        \\#include <stddef.h>
        \\
        \\extern void __vodka_stub_warn(const char *dll, const char *func);
        \\extern void __vodka_relay_enter(void);
        \\
        \\struct vodka_syscall_entry {{
        \\    uint32_t number;
        \\    const char *name;
        \\    uint8_t arg_count;
        \\    const void *thunk;
        \\}};
        \\
        \\
    , .{ arch.name(), @tagName(mode), module_name });

    // 1. Stub entry points
    for (spec.entries.items) |*entry| {
        if (!entry.appliesToArch(arch)) continue;
        if (entry.call_conv != .stub and !entry.flags.stub) continue;
        if (entry.isForwarder()) continue;

        const ident = try sanitizeIdentAlloc(allocator, entry.export_name);
        defer allocator.free(ident);

        const ret_type: []const u8 = if (entry.flags.ret64)
            "uint64_t"
        else if (entry.flags.ret16)
            "uint16_t"
        else
            "uintptr_t";

        const attr = emitCallingConvAttr(arch, if (entry.call_conv == .stub) .stdcall else entry.call_conv);
        try appendFmt(allocator, &out, "{s}{s} __vodka_stub_{s}(", .{ attr, ret_type, ident });
        try emitCArgList(allocator, &out, entry);
        try appendFmt(allocator, &out,
            \\) {{
            \\    __vodka_stub_warn("{s}", "{s}");
            \\    return 0;
            \\}}
            \\
            \\
        , .{ module_name, entry.export_name });
    }

    // 2. Relay thunks (callable entries without -norelay, -stub, or forwarder)
    for (spec.entries.items) |*entry| {
        if (!entry.appliesToArch(arch)) continue;
        if (!entry.call_conv.isCallable()) continue;
        if (entry.flags.norelay or entry.flags.stub or entry.flags.syscall) continue;
        if (entry.isForwarder()) continue;

        const sym_ident = try sanitizeIdentAlloc(allocator, entry.handlerName());
        defer allocator.free(sym_ident);

        try emitRelayAsm(allocator, &out, sym_ident, entry.handlerName(), entry, arch);
        try out.append(allocator, '\n');
    }

    // 3. Syscall thunks + dispatcher table
    var syscall_entries: std.ArrayList(struct { num: u32, name: []u8, ident: []u8, argc: u8 }) = .empty;
    defer {
        for (syscall_entries.items) |sc| {
            allocator.free(sc.name);
            allocator.free(sc.ident);
        }
        syscall_entries.deinit(allocator);
    }

    var next_sc: u32 = 0;
    for (spec.entries.items) |*entry| {
        if (!entry.appliesToArch(arch)) continue;
        if (!entry.flags.syscall) continue;

        const ident = try sanitizeIdentAlloc(allocator, entry.export_name);
        errdefer allocator.free(ident);
        const name_dup = try allocator.dupe(u8, entry.export_name);
        errdefer allocator.free(name_dup);

        try emitSyscallAsm(allocator, &out, ident, next_sc, entry, arch);
        try appendFmt(allocator, &out, "extern void __vodka_syscall_{s}(void);\n\n", .{ident});

        try syscall_entries.append(allocator, .{
            .num = next_sc,
            .name = name_dup,
            .ident = ident,
            .argc = @intCast(@min(entry.args.items.len, 255)),
        });
        next_sc += 1;
    }

    try appendFmt(allocator, &out, "const struct vodka_syscall_entry __vodka_syscalls_{s}[] = {{\n", .{mod_ident});
    for (syscall_entries.items) |sc| {
        try appendFmt(
            allocator,
            &out,
            "    {{ {d}U, \"{s}\", {d}U, (const void *)&__vodka_syscall_{s} }},\n",
            .{ sc.num, sc.name, sc.argc, sc.ident },
        );
    }
    try out.appendSlice(allocator, "    { 0U, NULL, 0U, NULL }\n};\n\n");
    try appendFmt(
        allocator,
        &out,
        "const size_t __vodka_syscall_count_{s} = {d}U;\n",
        .{ mod_ident, syscall_entries.items.len },
    );

    // 4. Module entry scaffolding
    if (mode == .exe) {
        try appendFmt(allocator, &out,
            \\
            \\extern int __vodka_exe_entry(const char *module_name, int argc, char **argv);
            \\int __vodka_start_{s}(int argc, char **argv) {{
            \\    return __vodka_exe_entry("{s}", argc, argv);
            \\}}
            \\
        , .{ mod_ident, module_name });
    } else {
        try appendFmt(allocator, &out,
            \\
            \\const char *__vodka_module_name_{s}(void) {{
            \\    return "{s}";
            \\}}
            \\
        , .{ mod_ident, module_name });
    }

    return try out.toOwnedSlice(allocator);
}

test "relay emits x86_64, i386, and aarch64 stubs, relay thunks, and syscall dispatcher tables" {
    const src =
        \\1 stdcall -syscall NtClose(ptr)
        \\2 stdcall -syscall NtCreateFile(ptr long ptr ptr ptr long long long long ptr long)
        \\3 stdcall CreateWindowW(wstr wstr long long)
        \\4 stdcall -norelay FastPath(long)
        \\@ stub UnimplApi
    ;
    var spec = try sp.parseSpec(std.testing.allocator, src);
    defer spec.deinit(std.testing.allocator);

    // x86_64 DLL mode
    const c64 = try emitRelayAlloc(std.testing.allocator, &spec, "ntdll.dll", .x86_64, .dll);
    defer std.testing.allocator.free(c64);
    try std.testing.expect(std.mem.indexOf(u8, c64, "__vodka_stub_UnimplApi") != null);
    try std.testing.expect(std.mem.indexOf(u8, c64, "__vodka_relay_CreateWindowW") != null);
    try std.testing.expect(std.mem.indexOf(u8, c64, "__vodka_relay_FastPath") == null);
    try std.testing.expect(std.mem.indexOf(u8, c64, "movq %%rcx, %%r10") != null);
    try std.testing.expect(std.mem.indexOf(u8, c64, "__vodka_syscalls_ntdll_dll") != null);
    try std.testing.expect(std.mem.indexOf(u8, c64, "__vodka_syscall_count_ntdll_dll = 2U") != null);

    // i386 DLL mode
    const c32 = try emitRelayAlloc(std.testing.allocator, &spec, "ntdll.dll", .i386, .dll);
    defer std.testing.allocator.free(c32);
    try std.testing.expect(std.mem.indexOf(u8, c32, "int $0x2e") != null);
    try std.testing.expect(std.mem.indexOf(u8, c32, "ret $16") != null); // CreateWindowW has 4*4=16 stack bytes

    // aarch64 EXE mode
    const carm = try emitRelayAlloc(std.testing.allocator, &spec, "app.exe", .aarch64, .exe);
    defer std.testing.allocator.free(carm);
    try std.testing.expect(std.mem.indexOf(u8, carm, "svc #0") != null);
    try std.testing.expect(std.mem.indexOf(u8, carm, "stp x29, x30") != null);
    try std.testing.expect(std.mem.indexOf(u8, carm, "__vodka_start_app_exe") != null);
}
