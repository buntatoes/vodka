// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// vodka-winapi: Automated Win32/Win64 Struct Layout (@sizeOf / @offsetOf)
// and Export Conformance Test Generator.

const std = @import("std");
const types = @import("types.zig");
const parser = @import("parser.zig");

pub const FieldSpec = struct {
    name: []const u8,
    type_name: []const u8,
    array_len: u32 = 1,
    expected_offset_32: u32,
    expected_offset_64: u32,
};

pub const StructLayoutSpec = struct {
    name: []const u8,
    pack_align: u32 = 0,
    expected_size_32: u32,
    expected_size_64: u32,
    fields: []const FieldSpec,
};

pub const ManifestFormat = enum {
    def,
    zig_harness,
};

/// Core Win32 / Win64 / DXGI ABI reference struct specifications.
pub const core_win32_structs = [_]StructLayoutSpec{
    .{
        .name = "RECT",
        .expected_size_32 = 16,
        .expected_size_64 = 16,
        .fields = &.{
            .{ .name = "left", .type_name = "LONG", .expected_offset_32 = 0, .expected_offset_64 = 0 },
            .{ .name = "top", .type_name = "LONG", .expected_offset_32 = 4, .expected_offset_64 = 4 },
            .{ .name = "right", .type_name = "LONG", .expected_offset_32 = 8, .expected_offset_64 = 8 },
            .{ .name = "bottom", .type_name = "LONG", .expected_offset_32 = 12, .expected_offset_64 = 12 },
        },
    },
    .{
        .name = "POINT",
        .expected_size_32 = 8,
        .expected_size_64 = 8,
        .fields = &.{
            .{ .name = "x", .type_name = "LONG", .expected_offset_32 = 0, .expected_offset_64 = 0 },
            .{ .name = "y", .type_name = "LONG", .expected_offset_32 = 4, .expected_offset_64 = 4 },
        },
    },
    .{
        .name = "FILETIME",
        .expected_size_32 = 8,
        .expected_size_64 = 8,
        .fields = &.{
            .{ .name = "dwLowDateTime", .type_name = "DWORD", .expected_offset_32 = 0, .expected_offset_64 = 0 },
            .{ .name = "dwHighDateTime", .type_name = "DWORD", .expected_offset_32 = 4, .expected_offset_64 = 4 },
        },
    },
    .{
        .name = "SYSTEMTIME",
        .expected_size_32 = 16,
        .expected_size_64 = 16,
        .fields = &.{
            .{ .name = "wYear", .type_name = "WORD", .expected_offset_32 = 0, .expected_offset_64 = 0 },
            .{ .name = "wMonth", .type_name = "WORD", .expected_offset_32 = 2, .expected_offset_64 = 2 },
            .{ .name = "wDayOfWeek", .type_name = "WORD", .expected_offset_32 = 4, .expected_offset_64 = 4 },
            .{ .name = "wDay", .type_name = "WORD", .expected_offset_32 = 6, .expected_offset_64 = 6 },
            .{ .name = "wHour", .type_name = "WORD", .expected_offset_32 = 8, .expected_offset_64 = 8 },
            .{ .name = "wMinute", .type_name = "WORD", .expected_offset_32 = 10, .expected_offset_64 = 10 },
            .{ .name = "wSecond", .type_name = "WORD", .expected_offset_32 = 12, .expected_offset_64 = 12 },
            .{ .name = "wMilliseconds", .type_name = "WORD", .expected_offset_32 = 14, .expected_offset_64 = 14 },
        },
    },
    .{
        .name = "OVERLAPPED",
        .expected_size_32 = 20,
        .expected_size_64 = 32,
        .fields = &.{
            .{ .name = "Internal", .type_name = "ULONG_PTR", .expected_offset_32 = 0, .expected_offset_64 = 0 },
            .{ .name = "InternalHigh", .type_name = "ULONG_PTR", .expected_offset_32 = 4, .expected_offset_64 = 8 },
            .{ .name = "Offset", .type_name = "DWORD", .expected_offset_32 = 8, .expected_offset_64 = 16 },
            .{ .name = "OffsetHigh", .type_name = "DWORD", .expected_offset_32 = 12, .expected_offset_64 = 20 },
            .{ .name = "hEvent", .type_name = "HANDLE", .expected_offset_32 = 16, .expected_offset_64 = 24 },
        },
    },
    .{
        .name = "GUID",
        .expected_size_32 = 16,
        .expected_size_64 = 16,
        .fields = &.{
            .{ .name = "Data1", .type_name = "DWORD", .expected_offset_32 = 0, .expected_offset_64 = 0 },
            .{ .name = "Data2", .type_name = "WORD", .expected_offset_32 = 4, .expected_offset_64 = 4 },
            .{ .name = "Data3", .type_name = "WORD", .expected_offset_32 = 6, .expected_offset_64 = 6 },
            .{ .name = "Data4", .type_name = "BYTE", .array_len = 8, .expected_offset_32 = 8, .expected_offset_64 = 8 },
        },
    },
    .{
        .name = "SECURITY_ATTRIBUTES",
        .expected_size_32 = 12,
        .expected_size_64 = 24,
        .fields = &.{
            .{ .name = "nLength", .type_name = "DWORD", .expected_offset_32 = 0, .expected_offset_64 = 0 },
            .{ .name = "lpSecurityDescriptor", .type_name = "LPVOID", .expected_offset_32 = 4, .expected_offset_64 = 8 },
            .{ .name = "bInheritHandle", .type_name = "BOOL", .expected_offset_32 = 8, .expected_offset_64 = 16 },
        },
    },
    .{
        .name = "LARGE_INTEGER",
        .expected_size_32 = 8,
        .expected_size_64 = 8,
        .fields = &.{
            .{ .name = "LowPart", .type_name = "DWORD", .expected_offset_32 = 0, .expected_offset_64 = 0 },
            .{ .name = "HighPart", .type_name = "LONG", .expected_offset_32 = 4, .expected_offset_64 = 4 },
        },
    },
    .{
        .name = "MEMORY_BASIC_INFORMATION",
        .expected_size_32 = 28,
        .expected_size_64 = 48,
        .fields = &.{
            .{ .name = "BaseAddress", .type_name = "PVOID", .expected_offset_32 = 0, .expected_offset_64 = 0 },
            .{ .name = "AllocationBase", .type_name = "PVOID", .expected_offset_32 = 4, .expected_offset_64 = 8 },
            .{ .name = "AllocationProtect", .type_name = "DWORD", .expected_offset_32 = 8, .expected_offset_64 = 16 },
            .{ .name = "RegionSize", .type_name = "SIZE_T", .expected_offset_32 = 12, .expected_offset_64 = 24 },
            .{ .name = "State", .type_name = "DWORD", .expected_offset_32 = 16, .expected_offset_64 = 32 },
            .{ .name = "Protect", .type_name = "DWORD", .expected_offset_32 = 20, .expected_offset_64 = 36 },
            .{ .name = "Type", .type_name = "DWORD", .expected_offset_32 = 24, .expected_offset_64 = 40 },
        },
    },
    .{
        .name = "DXGI_ADAPTER_DESC1",
        .expected_size_32 = 296,
        .expected_size_64 = 312,
        .fields = &.{
            .{ .name = "Description", .type_name = "WCHAR", .array_len = 128, .expected_offset_32 = 0, .expected_offset_64 = 0 },
            .{ .name = "VendorId", .type_name = "UINT", .expected_offset_32 = 256, .expected_offset_64 = 256 },
            .{ .name = "DeviceId", .type_name = "UINT", .expected_offset_32 = 260, .expected_offset_64 = 260 },
            .{ .name = "SubSysId", .type_name = "UINT", .expected_offset_32 = 264, .expected_offset_64 = 264 },
            .{ .name = "Revision", .type_name = "UINT", .expected_offset_32 = 268, .expected_offset_64 = 268 },
            .{ .name = "DedicatedVideoMemory", .type_name = "SIZE_T", .expected_offset_32 = 272, .expected_offset_64 = 272 },
            .{ .name = "DedicatedSystemMemory", .type_name = "SIZE_T", .expected_offset_32 = 276, .expected_offset_64 = 280 },
            .{ .name = "SharedSystemMemory", .type_name = "SIZE_T", .expected_offset_32 = 280, .expected_offset_64 = 288 },
            .{ .name = "AdapterLuid", .type_name = "LUID", .expected_offset_32 = 284, .expected_offset_64 = 296 },
            .{ .name = "Flags", .type_name = "UINT", .expected_offset_32 = 292, .expected_offset_64 = 304 },
        },
    },
    .{
        .name = "MSG",
        .expected_size_32 = 28,
        .expected_size_64 = 48,
        .fields = &.{
            .{ .name = "hwnd", .type_name = "HWND", .expected_offset_32 = 0, .expected_offset_64 = 0 },
            .{ .name = "message", .type_name = "UINT", .expected_offset_32 = 4, .expected_offset_64 = 8 },
            .{ .name = "wParam", .type_name = "WPARAM", .expected_offset_32 = 8, .expected_offset_64 = 16 },
            .{ .name = "lParam", .type_name = "LPARAM", .expected_offset_32 = 12, .expected_offset_64 = 24 },
            .{ .name = "time", .type_name = "DWORD", .expected_offset_32 = 16, .expected_offset_64 = 32 },
            .{ .name = "pt", .type_name = "POINT", .expected_offset_32 = 20, .expected_offset_64 = 36 },
        },
    },
    .{
        .name = "WNDCLASSEXW",
        .expected_size_32 = 48,
        .expected_size_64 = 80,
        .fields = &.{
            .{ .name = "cbSize", .type_name = "UINT", .expected_offset_32 = 0, .expected_offset_64 = 0 },
            .{ .name = "style", .type_name = "UINT", .expected_offset_32 = 4, .expected_offset_64 = 4 },
            .{ .name = "lpfnWndProc", .type_name = "WNDPROC", .expected_offset_32 = 8, .expected_offset_64 = 8 },
            .{ .name = "cbClsExtra", .type_name = "INT", .expected_offset_32 = 12, .expected_offset_64 = 16 },
            .{ .name = "cbWndExtra", .type_name = "INT", .expected_offset_32 = 16, .expected_offset_64 = 20 },
            .{ .name = "hInstance", .type_name = "HINSTANCE", .expected_offset_32 = 20, .expected_offset_64 = 24 },
            .{ .name = "hIcon", .type_name = "HICON", .expected_offset_32 = 24, .expected_offset_64 = 32 },
            .{ .name = "hCursor", .type_name = "HCURSOR", .expected_offset_32 = 28, .expected_offset_64 = 40 },
            .{ .name = "hbrBackground", .type_name = "HBRUSH", .expected_offset_32 = 32, .expected_offset_64 = 48 },
            .{ .name = "lpszMenuName", .type_name = "LPCWSTR", .expected_offset_32 = 36, .expected_offset_64 = 56 },
            .{ .name = "lpszClassName", .type_name = "LPCWSTR", .expected_offset_32 = 40, .expected_offset_64 = 64 },
            .{ .name = "hIconSm", .type_name = "HICON", .expected_offset_32 = 44, .expected_offset_64 = 72 },
        },
    },
};

/// Verifies a `StructLayoutSpec` against the ABI layout calculator for a given target ABI.
pub fn verifyStructSpec(allocator: std.mem.Allocator, spec: StructLayoutSpec, abi: types.TargetAbi) !bool {
    var field_defs = try allocator.alloc(types.FieldDef, spec.fields.len);
    defer allocator.free(field_defs);
    for (spec.fields, 0..) |f, i| {
        field_defs[i] = .{
            .name = f.name,
            .type_name = f.type_name,
            .array_len = f.array_len,
        };
    }

    var lay = try types.structLayoutSizeAlign(allocator, field_defs, abi, spec.pack_align);
    defer lay.deinit(allocator);

    const exp_size = if (abi.is64Bit()) spec.expected_size_64 else spec.expected_size_32;
    if (lay.total_size != exp_size) return false;

    for (spec.fields, 0..) |f, i| {
        const exp_off = if (abi.is64Bit()) f.expected_offset_64 else f.expected_offset_32;
        if (lay.fields[i].offset != exp_off) return false;
    }
    return true;
}

fn winTypeToZig(type_name: []const u8) []const u8 {
    if (std.mem.eql(u8, type_name, "BYTE") or std.mem.eql(u8, type_name, "UCHAR")) return "u8";
    if (std.mem.eql(u8, type_name, "CHAR")) return "i8";
    if (std.mem.eql(u8, type_name, "WORD") or std.mem.eql(u8, type_name, "WCHAR") or std.mem.eql(u8, type_name, "USHORT")) return "u16";
    if (std.mem.eql(u8, type_name, "SHORT")) return "i16";
    if (std.mem.eql(u8, type_name, "DWORD") or std.mem.eql(u8, type_name, "UINT") or std.mem.eql(u8, type_name, "ULONG")) return "u32";
    if (std.mem.eql(u8, type_name, "LONG") or std.mem.eql(u8, type_name, "INT") or std.mem.eql(u8, type_name, "BOOL") or std.mem.eql(u8, type_name, "HRESULT") or std.mem.eql(u8, type_name, "NTSTATUS")) return "i32";
    if (std.mem.eql(u8, type_name, "ULONGLONG") or std.mem.eql(u8, type_name, "DWORD64") or std.mem.eql(u8, type_name, "UINT64")) return "u64";
    if (std.mem.eql(u8, type_name, "LONGLONG") or std.mem.eql(u8, type_name, "INT64")) return "i64";
    if (std.mem.eql(u8, type_name, "FLOAT")) return "f32";
    if (std.mem.eql(u8, type_name, "DOUBLE")) return "f64";
    if (std.mem.eql(u8, type_name, "ULONG_PTR") or std.mem.eql(u8, type_name, "UINT_PTR") or std.mem.eql(u8, type_name, "SIZE_T") or std.mem.eql(u8, type_name, "WPARAM")) return "usize";
    if (std.mem.eql(u8, type_name, "LONG_PTR") or std.mem.eql(u8, type_name, "INT_PTR") or std.mem.eql(u8, type_name, "SSIZE_T") or std.mem.eql(u8, type_name, "LPARAM") or std.mem.eql(u8, type_name, "LRESULT")) return "isize";
    if (std.mem.eql(u8, type_name, "POINT") or std.mem.eql(u8, type_name, "RECT") or std.mem.eql(u8, type_name, "FILETIME") or std.mem.eql(u8, type_name, "GUID") or std.mem.eql(u8, type_name, "LUID")) return type_name;

    const info = types.resolveType(type_name);
    return switch (info.kind) {
        .handle_t, .ptr_t, .str_a, .str_w => "?*anyopaque",
        else => "usize",
    };
}

/// Emits a runnable Zig source file containing `extern struct` definitions and
/// `@sizeOf` / `@offsetOf` conformance `test` blocks for Win32 and Win64 ABIs.
pub fn generateLayoutTests(
    allocator: std.mem.Allocator,
    specs: []const StructLayoutSpec,
) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    try out.appendSlice(allocator,
        \\// SPDX-License-Identifier: Apache-2.0
        \\// Copyright (c) 2026 buntatoes
        \\//
        \\// Auto-generated by vodka-winapi gen-tests.
        \\// Verifies exact Win32/Win64 struct ABI sizes and field offsets.
        \\
        \\const std = @import("std");
        \\const is_win64 = (@sizeOf(usize) == 8);
        \\
        \\pub const LUID = extern struct {
        \\    LowPart: u32,
        \\    HighPart: i32,
        \\};
        \\
        \\
    );

    for (specs) |spec| {
        try appendFmt(allocator, &out, "pub const {s} = extern struct {{\n", .{spec.name});
        for (spec.fields) |f| {
            const zt = winTypeToZig(f.type_name);
            if (f.array_len > 1) {
                try appendFmt(allocator, &out, "    {s}: [{d}]{s},\n", .{ f.name, f.array_len, zt });
            } else {
                try appendFmt(allocator, &out, "    {s}: {s},\n", .{ f.name, zt });
            }
        }
        try out.appendSlice(allocator, "};\n\n");
    }

    for (specs) |spec| {
        try appendFmt(allocator, &out, "test \"WinAPI layout conformance: {s}\" {{\n", .{spec.name});
        try appendFmt(
            allocator,
            &out,
            "    const expected_size: usize = if (is_win64) {d} else {d};\n",
            .{ spec.expected_size_64, spec.expected_size_32 },
        );
        try appendFmt(
            allocator,
            &out,
            "    try std.testing.expectEqual(expected_size, @sizeOf({s}));\n",
            .{spec.name},
        );
        for (spec.fields) |f| {
            try appendFmt(
                allocator,
                &out,
                "    try std.testing.expectEqual(@as(usize, if (is_win64) {d} else {d}), @offsetOf({s}, \"{s}\"));\n",
                .{ f.expected_offset_64, f.expected_offset_32, spec.name, f.name },
            );
        }
        try out.appendSlice(allocator, "}\n\n");
    }

    return try out.toOwnedSlice(allocator);
}

/// Emits either a `.def` export manifest or a Zig export conformance verification harness
/// for a scanned DLL directory.
pub fn generateExportManifest(
    allocator: std.mem.Allocator,
    module_name: []const u8,
    exports: []const parser.ExportDecl,
    format: ManifestFormat,
) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    switch (format) {
        .def => {
            try appendFmt(allocator, &out, "; Generated by vodka-winapi\nLIBRARY {s}\nEXPORTS\n", .{module_name});
            var ordinal: usize = 1;
            for (exports) |e| {
                if (std.mem.eql(u8, e.name, "DllMain")) continue;
                if (e.ordinal) |ord| {
                    try appendFmt(allocator, &out, "    {s} @{d}\n", .{ e.name, ord });
                } else {
                    try appendFmt(allocator, &out, "    {s} @{d}\n", .{ e.name, ordinal });
                }
                ordinal += 1;
            }
        },
        .zig_harness => {
            try appendFmt(allocator, &out,
                \\// SPDX-License-Identifier: Apache-2.0
                \\// Copyright (c) 2026 buntatoes
                \\//
                \\// Auto-generated export conformance manifest for {s}.
                \\
                \\const std = @import("std");
                \\
                \\pub const ExportEntry = struct {{
                \\    name: []const u8,
                \\    calling_conv: []const u8,
                \\    param_count: usize,
                \\}};
                \\
                \\pub const expected_exports = [_]ExportEntry{{
                \\
            , .{module_name});
            for (exports) |e| {
                try appendFmt(
                    allocator,
                    &out,
                    "    .{{ .name = \"{s}\", .calling_conv = \"{s}\", .param_count = {d} }},\n",
                    .{ e.name, e.calling_conv.name(), e.params.items.len },
                );
            }
            try out.appendSlice(allocator,
                \\};
                \\
                \\test "export manifest contains unique symbols" {
                \\    for (expected_exports, 0..) |entry, i| {
                \\        for (expected_exports[0..i]) |prev| {
                \\            try std.testing.expect(!std.mem.eql(u8, entry.name, prev.name));
                \\        }
                \\    }
                \\}
                \\
            );
        },
    }

    return try out.toOwnedSlice(allocator);
}

fn appendFmt(allocator: std.mem.Allocator, list: *std.ArrayList(u8), comptime fmt: []const u8, args: anytype) !void {
    const s = try std.fmt.allocPrint(allocator, fmt, args);
    defer allocator.free(s);
    try list.appendSlice(allocator, s);
}

// ---------------------------------------------------------------------------
// Unit tests
// ---------------------------------------------------------------------------

test "all 12 core Win32 structs match ABI layout calculator on Win32 and Win64" {
    const alloc = std.testing.allocator;
    try std.testing.expectEqual(@as(usize, 12), core_win32_structs.len);
    for (core_win32_structs) |spec| {
        try std.testing.expect(try verifyStructSpec(alloc, spec, .x86_win32));
        try std.testing.expect(try verifyStructSpec(alloc, spec, .x86_64_win64));
        try std.testing.expect(try verifyStructSpec(alloc, spec, .aarch64_win64));
    }
}

test "generateLayoutTests emits valid Zig struct layout conformance code" {
    const alloc = std.testing.allocator;
    const code = try generateLayoutTests(alloc, &core_win32_structs);
    defer alloc.free(code);

    try std.testing.expect(std.mem.indexOf(u8, code, "pub const WNDCLASSEXW = extern struct") != null);
    try std.testing.expect(std.mem.indexOf(u8, code, "pub const DXGI_ADAPTER_DESC1 = extern struct") != null);
    try std.testing.expect(std.mem.indexOf(u8, code, "@offsetOf(MEMORY_BASIC_INFORMATION, \"RegionSize\")") != null);
    try std.testing.expect(std.mem.indexOf(u8, code, "@sizeOf(OVERLAPPED)") != null);
}

test "generateExportManifest emits .def and Zig conformance harness" {
    const alloc = std.testing.allocator;
    const sample =
        \\pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 { return 1; }
        \\pub export fn GetLastError() callconv(win_cc) DWORD { return 0; }
        \\pub export fn SetLastError(err: DWORD) callconv(win_cc) void {}
    ;
    var list = try parser.parseZigExports(alloc, sample, "kernel32.zig");
    defer parser.freeExportList(alloc, &list);

    const def_out = try generateExportManifest(alloc, "kernel32.dll", list.items, .def);
    defer alloc.free(def_out);
    try std.testing.expect(std.mem.indexOf(u8, def_out, "LIBRARY kernel32.dll") != null);
    try std.testing.expect(std.mem.indexOf(u8, def_out, "GetLastError @1") != null);
    try std.testing.expect(std.mem.indexOf(u8, def_out, "DllMain") == null);

    const zig_out = try generateExportManifest(alloc, "kernel32.dll", list.items, .zig_harness);
    defer alloc.free(zig_out);
    try std.testing.expect(std.mem.indexOf(u8, zig_out, ".name = \"SetLastError\"") != null);
}
