// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// vodka-winapi: Static WinAPI ABI & Quality Checker, Markdown API Reference
// Extractor, and Compiler/Linker Build Log Filter.

const std = @import("std");
const types = @import("types.zig");
const parser = @import("parser.zig");

pub const DiagnosticSeverity = enum {
    err,
    warning,
    info,

    pub fn label(self: DiagnosticSeverity) []const u8 {
        return switch (self) {
            .err => "error",
            .warning => "warning",
            .info => "info",
        };
    }
};

pub const Diagnostic = struct {
    severity: DiagnosticSeverity,
    file: []const u8,
    line: u32,
    symbol: []const u8,
    code: []const u8,
    message: []const u8,

    pub fn deinit(self: *Diagnostic, allocator: std.mem.Allocator) void {
        allocator.free(self.file);
        allocator.free(self.symbol);
        allocator.free(self.code);
        allocator.free(self.message);
    }

    pub fn formatLine(self: Diagnostic, allocator: std.mem.Allocator) ![]u8 {
        return try std.fmt.allocPrint(
            allocator,
            "{s}:{d}: {s}[{s}] ({s}): {s}\n",
            .{ self.file, self.line, self.severity.label(), self.code, self.symbol, self.message },
        );
    }
};

pub const CheckOptions = struct {
    strict: bool = false,
    target_abi: types.TargetAbi = .x86_64_win64,
};

pub const CheckReport = struct {
    files_scanned: usize = 0,
    exports_checked: usize = 0,
    diagnostics: std.ArrayList(Diagnostic) = .empty,

    pub fn deinit(self: *CheckReport, allocator: std.mem.Allocator) void {
        for (self.diagnostics.items) |*d| d.deinit(allocator);
        self.diagnostics.deinit(allocator);
    }

    pub fn addDiagnostic(
        self: *CheckReport,
        allocator: std.mem.Allocator,
        severity: DiagnosticSeverity,
        file: []const u8,
        line: u32,
        symbol: []const u8,
        code: []const u8,
        message: []const u8,
    ) !void {
        try self.diagnostics.append(allocator, .{
            .severity = severity,
            .file = try allocator.dupe(u8, file),
            .line = line,
            .symbol = try allocator.dupe(u8, symbol),
            .code = try allocator.dupe(u8, code),
            .message = try allocator.dupe(u8, message),
        });
    }

    pub fn countBySeverity(self: *const CheckReport, sev: DiagnosticSeverity) usize {
        var n: usize = 0;
        for (self.diagnostics.items) |d| {
            if (d.severity == sev) n += 1;
        }
        return n;
    }

    pub fn errorCount(self: *const CheckReport) usize {
        return self.countBySeverity(.err);
    }

    pub fn warningCount(self: *const CheckReport) usize {
        return self.countBySeverity(.warning);
    }

    pub fn infoCount(self: *const CheckReport) usize {
        return self.countBySeverity(.info);
    }
};

/// Returns true if a symbol looks like a standard C runtime function where `.c` / `cdecl` is expected.
fn isLikelyCrtSymbol(name: []const u8) bool {
    if (name.len == 0) return false;
    if (name[0] == '_' or name[0] == '?') return true;
    // Standard C runtime exports are lowercase (e.g., malloc, free, strlen, printf, qsort).
    var has_upper = false;
    for (name) |ch| {
        if (ch >= 'A' and ch <= 'Z') {
            has_upper = true;
            break;
        }
    }
    return !has_upper;
}

fn isPointerHazardParamName(name: []const u8) bool {
    if (name.len == 0 or std.mem.eql(u8, name, "_")) return false;
    const exact_matches = [_][]const u8{
        "hwnd",       "hdc",        "hkey",       "hinst",
        "hinstance",  "hmodule",    "handle",     "hfile",
        "hprocess",   "hthread",    "hbrush",     "hfont",
        "hbitmap",    "hpen",       "hicon",      "hcursor",
        "hmenu",      "hrgn",       "lparam",     "wparam",
        "lresult",    "ptr",        "pvoid",      "lpvoid",
        "base_addr",  "addr",       "address",    "size_t",
    };
    for (exact_matches) |pat| {
        if (std.ascii.eqlIgnoreCase(name, pat)) return true;
    }
    return false;
}

/// Runs static ABI & quality checks over a list of parsed exports (from one or more modules).
/// Duplicate symbol detection is scoped per source file (module).
pub fn checkExports(
    allocator: std.mem.Allocator,
    exports: []const parser.ExportDecl,
    opts: CheckOptions,
) !CheckReport {
    var report = CheckReport{};
    errdefer report.deinit(allocator);

    report.exports_checked = exports.len;

    // Track seen (file, symbol) pairs for duplicate detection within each module
    for (exports, 0..) |decl, i| {
        // 1. WAPI001: Duplicate export within same file/module
        for (exports[0..i]) |prev| {
            if (std.mem.eql(u8, prev.file, decl.file) and std.mem.eql(u8, prev.name, decl.name)) {
                const msg = try std.fmt.allocPrint(
                    allocator,
                    "duplicate exported symbol '{s}' (previously declared at line {d})",
                    .{ decl.name, prev.line },
                );
                defer allocator.free(msg);
                try report.addDiagnostic(allocator, .err, decl.file, decl.line, decl.name, "WAPI001", msg);
                break;
            }
        }

        // 2. WAPI002: Calling convention check for Windows DLL exports
        if (decl.source_kind == .zig and decl.calling_conv == .c and !decl.is_varargs and !isLikelyCrtSymbol(decl.name)) {
            const sev: DiagnosticSeverity = if (opts.strict) .err else .warning;
            const msg = try std.fmt.allocPrint(
                allocator,
                "Win32 export uses calling convention '{s}'; expected 'win_cc' / '.winapi' for x86/x64 PE ABI safety",
                .{decl.raw_cc},
            );
            defer allocator.free(msg);
            try report.addDiagnostic(allocator, sev, decl.file, decl.line, decl.name, "WAPI002", msg);
        }

        // 3. WAPI003: 32-bit vs 64-bit pointer/handle truncation hazards
        for (decl.params.items) |param| {
            if ((param.type_info.kind == .uint_t or param.type_info.kind == .int_t) and
                param.type_info.size_64 == 4 and
                isPointerHazardParamName(param.name))
            {
                const msg = try std.fmt.allocPrint(
                    allocator,
                    "parameter '{s}' has 32-bit type '{s}'; potential 64-bit pointer/handle truncation (use usize/HANDLE/LPARAM/WPARAM)",
                    .{ param.name, param.type_name },
                );
                defer allocator.free(msg);
                try report.addDiagnostic(allocator, .warning, decl.file, decl.line, decl.name, "WAPI003", msg);
            }
        }
    }

    return report;
}

/// Cross-checks parsed `.spec` export entries against parsed Zig/C implementations,
/// appending diagnostics to `report`.
pub fn crossCheckSpec(
    allocator: std.mem.Allocator,
    spec_exports: []const parser.ExportDecl,
    impl_exports: []const parser.ExportDecl,
    report: *CheckReport,
) !void {
    // Check each spec entry against implementations
    for (spec_exports) |sp| {
        if (sp.is_stub) {
            try report.addDiagnostic(
                allocator,
                .info,
                sp.file,
                sp.line,
                sp.name,
                "WAPI007",
                "stub export has no native implementation",
            );
            continue;
        }
        // Forwarded exports (e.g. `ntdll.RtlZeroMemory`) are resolved in another DLL
        if (sp.target_symbol) |ts| {
            if (std.mem.indexOfScalar(u8, ts, '.') != null) continue;
        }

        const lookup_name = sp.target_symbol orelse sp.name;
        var found: ?parser.ExportDecl = null;
        for (impl_exports) |impl| {
            if (std.mem.eql(u8, impl.name, lookup_name) or std.mem.eql(u8, impl.name, sp.name)) {
                found = impl;
                break;
            }
        }

        if (found == null) {
            const msg = try std.fmt.allocPrint(
                allocator,
                ".spec export '{s}' has no matching Zig/C implementation",
                .{sp.name},
            );
            defer allocator.free(msg);
            try report.addDiagnostic(allocator, .err, sp.file, sp.line, sp.name, "WAPI005", msg);
            continue;
        }

        const impl = found.?;
        // Check calling convention compatibility
        const spec_is_std = (sp.calling_conv == .stdcall or sp.calling_conv == .winapi);
        const impl_is_std = (impl.calling_conv == .stdcall or impl.calling_conv == .winapi);
        if (spec_is_std != impl_is_std and !sp.is_varargs) {
            const msg = try std.fmt.allocPrint(
                allocator,
                "calling convention mismatch: .spec declares '{s}' but implementation uses '{s}'",
                .{ sp.calling_conv.name(), impl.calling_conv.name() },
            );
            defer allocator.free(msg);
            try report.addDiagnostic(allocator, .warning, sp.file, sp.line, sp.name, "WAPI008", msg);
        }

        // Check argument count
        if (!sp.is_varargs and sp.params.items.len != impl.params.items.len) {
            const msg = try std.fmt.allocPrint(
                allocator,
                "argument count mismatch: .spec declares {d} args, implementation at {s}:{d} has {d}",
                .{ sp.params.items.len, impl.file, impl.line, impl.params.items.len },
            );
            defer allocator.free(msg);
            try report.addDiagnostic(allocator, .err, sp.file, sp.line, sp.name, "WAPI004", msg);
            continue;
        }

        // Check per-argument ABI type class compatibility
        const n = @min(sp.params.items.len, impl.params.items.len);
        for (0..n) |idx| {
            const sp_arg = sp.params.items[idx].type_info.spec_arg_type;
            const impl_arg = impl.params.items[idx].type_info.spec_arg_type;
            if (!sp_arg.isCompatibleWith(impl_arg)) {
                const msg = try std.fmt.allocPrint(
                    allocator,
                    "argument #{d} type mismatch: .spec expects '{s}', implementation has '{s}' (class '{s}')",
                    .{ idx + 1, sp_arg.name(), impl.params.items[idx].type_name, impl_arg.name() },
                );
                defer allocator.free(msg);
                try report.addDiagnostic(allocator, .err, sp.file, sp.line, sp.name, "WAPI004", msg);
            }
        }
    }

    // Check for orphan implementations missing from `.spec` (ignoring DllMain)
    for (impl_exports) |impl| {
        if (std.mem.eql(u8, impl.name, "DllMain")) continue;
        var in_spec = false;
        for (spec_exports) |sp| {
            if (std.mem.eql(u8, sp.name, impl.name)) {
                in_spec = true;
                break;
            }
            if (sp.target_symbol) |ts| {
                if (std.mem.eql(u8, ts, impl.name)) {
                    in_spec = true;
                    break;
                }
            }
        }
        if (!in_spec) {
            const msg = try std.fmt.allocPrint(
                allocator,
                "exported implementation '{s}' is not listed in .spec table",
                .{impl.name},
            );
            defer allocator.free(msg);
            try report.addDiagnostic(allocator, .warning, impl.file, impl.line, impl.name, "WAPI006", msg);
        }
    }
}

// ---------------------------------------------------------------------------
// Markdown API Documentation Extractor
// ---------------------------------------------------------------------------

/// Emits a clean Markdown API reference document from parsed exports.
pub fn extractApiDocs(
    allocator: std.mem.Allocator,
    exports: []const parser.ExportDecl,
    title: []const u8,
) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    try appendFmt(allocator, &out, "# {s}\n\n", .{title});
    try appendFmt(allocator, &out, "Total exported symbols: **{d}**\n\n", .{exports.len});

    // Collect distinct module files preserving order
    var modules: std.ArrayList([]const u8) = .empty;
    defer modules.deinit(allocator);
    for (exports) |e| {
        var seen = false;
        for (modules.items) |m| {
            if (std.mem.eql(u8, m, e.file)) {
                seen = true;
                break;
            }
        }
        if (!seen) try modules.append(allocator, e.file);
    }

    for (modules.items) |mod| {
        const base = if (std.mem.lastIndexOfScalar(u8, mod, '/')) |idx| mod[idx + 1 ..] else mod;
        try appendFmt(allocator, &out, "## `{s}`\n\n", .{base});
        try out.appendSlice(allocator, "| Symbol | CallConv | Return | Parameters | Line | Notes |\n");
        try out.appendSlice(allocator, "| --- | --- | --- | --- | ---: | --- |\n");

        for (exports) |e| {
            if (!std.mem.eql(u8, e.file, mod)) continue;
            try appendFmt(allocator, &out, "| `{s}` | `{s}` | `{s}` | ", .{
                e.name,
                e.calling_conv.name(),
                if (e.return_type.len > 0) e.return_type else "void",
            });

            if (e.params.items.len == 0) {
                try out.appendSlice(allocator, "`()`");
            } else {
                try out.append(allocator, '`');
                for (e.params.items, 0..) |p, pi| {
                    if (pi > 0) try out.appendSlice(allocator, ", ");
                    if (p.name.len > 0 and !std.mem.eql(u8, p.name, "_")) {
                        try appendFmt(allocator, &out, "{s}: {s}", .{ p.name, p.type_name });
                    } else {
                        try out.appendSlice(allocator, p.type_name);
                    }
                }
                if (e.is_varargs) try out.appendSlice(allocator, ", ...");
                try out.append(allocator, '`');
            }

            try appendFmt(allocator, &out, " | {d} | {s} |\n", .{
                e.line,
                if (e.doc_comment.len > 0) e.doc_comment else if (e.is_stub) "stub" else "-",
            });
        }
        try out.append(allocator, '\n');
    }

    return try out.toOwnedSlice(allocator);
}

// ---------------------------------------------------------------------------
// Build Log Filter (replaces make_filter)
// ---------------------------------------------------------------------------

pub const FilterOptions = struct {
    errors_only: bool = false,
    module_filter: ?[]const u8 = null,
    deduplicate: bool = false,
};

pub const FilterSummary = struct {
    output: []u8,
    errors: usize = 0,
    warnings: usize = 0,
    notes: usize = 0,
    kept_lines: usize = 0,

    pub fn deinit(self: *FilterSummary, allocator: std.mem.Allocator) void {
        allocator.free(self.output);
        self.output = &.{};
    }
};

const LineClass = enum {
    err,
    warning,
    note,
    noise,
};

fn classifyBuildLine(line: []const u8) LineClass {
    if (std.mem.indexOf(u8, line, ": error:") != null or
        std.mem.indexOf(u8, line, ": fatal error:") != null or
        std.mem.indexOf(u8, line, "error[") != null or
        std.mem.indexOf(u8, line, "error LNK") != null or
        std.mem.indexOf(u8, line, "error C") != null or
        std.mem.indexOf(u8, line, "undefined reference to") != null or
        std.mem.indexOf(u8, line, "undefined symbol:") != null or
        std.mem.indexOf(u8, line, "FAILED:") != null or
        std.mem.indexOf(u8, line, "*** [") != null)
    {
        return .err;
    }
    if (std.mem.indexOf(u8, line, ": warning:") != null or
        std.mem.indexOf(u8, line, "warning[") != null or
        std.mem.indexOf(u8, line, "warning C") != null or
        std.mem.indexOf(u8, line, "warning LNK") != null)
    {
        return .warning;
    }
    if (std.mem.indexOf(u8, line, ": note:") != null) {
        return .note;
    }
    return .noise;
}

/// Filters noisy compiler/linker/make build logs cleanly by severity and module.
pub fn filterBuildOutput(
    allocator: std.mem.Allocator,
    log_text: []const u8,
    opts: FilterOptions,
) !FilterSummary {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var seen: std.ArrayList([]const u8) = .empty;
    defer seen.deinit(allocator);

    var summary = FilterSummary{ .output = &.{} };

    var lines = std.mem.splitScalar(u8, log_text, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trimEnd(u8, raw_line, "\r");
        if (line.len == 0) continue;

        if (opts.module_filter) |mod| {
            if (std.mem.indexOf(u8, line, mod) == null) continue;
        }

        const cls = classifyBuildLine(line);
        switch (cls) {
            .err => summary.errors += 1,
            .warning => {
                summary.warnings += 1;
                if (opts.errors_only) continue;
            },
            .note => {
                summary.notes += 1;
                if (opts.errors_only) continue;
            },
            .noise => continue,
        }

        if (opts.deduplicate) {
            var dup = false;
            for (seen.items) |prev| {
                if (std.mem.eql(u8, prev, line)) {
                    dup = true;
                    break;
                }
            }
            if (dup) continue;
            try seen.append(allocator, line);
        }

        try out.appendSlice(allocator, line);
        try out.append(allocator, '\n');
        summary.kept_lines += 1;
    }

    summary.output = try out.toOwnedSlice(allocator);
    return summary;
}

fn appendFmt(allocator: std.mem.Allocator, list: *std.ArrayList(u8), comptime fmt: []const u8, args: anytype) !void {
    const s = try std.fmt.allocPrint(allocator, fmt, args);
    defer allocator.free(s);
    try list.appendSlice(allocator, s);
}

// ---------------------------------------------------------------------------
// Unit tests
// ---------------------------------------------------------------------------

test "checkExports detects duplicates, wrong calling conv, and 64-bit pointer truncation" {
    const alloc = std.testing.allocator;
    const sample =
        \\pub export fn BadExport(hwnd: u32) callconv(.c) i32 { return 0; }
        \\pub export fn BadExport(hwnd: usize) callconv(win_cc) i32 { return 0; }
        \\pub export fn GoodExport(hwnd: usize, flags: u32) callconv(win_cc) u32 { return 0; }
    ;

    var list = try parser.parseZigExports(alloc, sample, "user32.zig");
    defer parser.freeExportList(alloc, &list);

    var report = try checkExports(alloc, list.items, .{ .strict = false });
    defer report.deinit(alloc);

    try std.testing.expectEqual(@as(usize, 3), report.exports_checked);
    try std.testing.expectEqual(@as(usize, 1), report.errorCount()); // WAPI001 duplicate
    try std.testing.expectEqual(@as(usize, 2), report.warningCount()); // WAPI002 + WAPI003
}

test "crossCheckSpec detects arg count mismatch, type mismatch, missing impl, and orphan exports" {
    const alloc = std.testing.allocator;
    const spec_src =
        \\@ stdcall GoodApi(long ptr)
        \\@ stdcall WrongCount(long long)
        \\@ stdcall WrongType(wstr)
        \\@ stdcall MissingApi()
        \\@ stub StubApi
    ;
    const zig_src =
        \\pub export fn GoodApi(a: u32, p: ?*anyopaque) callconv(win_cc) i32 { return 0; }
        \\pub export fn WrongCount(a: u32) callconv(win_cc) i32 { return 0; }
        \\pub export fn WrongType(s: ?[*:0]const u8) callconv(win_cc) i32 { return 0; }
        \\pub export fn OrphanApi() callconv(win_cc) void {}
    ;

    var sp = try parser.parseSpecExports(alloc, spec_src, "mod.spec");
    defer parser.freeExportList(alloc, &sp);
    var impl = try parser.parseZigExports(alloc, zig_src, "mod.zig");
    defer parser.freeExportList(alloc, &impl);

    var report = CheckReport{};
    defer report.deinit(alloc);
    try crossCheckSpec(alloc, sp.items, impl.items, &report);

    // WrongCount (err), WrongType (err), MissingApi (err) = 3 errors
    try std.testing.expectEqual(@as(usize, 3), report.errorCount());
    // OrphanApi (warning) = 1 warning
    try std.testing.expectEqual(@as(usize, 1), report.warningCount());
    // StubApi (info) = 1 info
    try std.testing.expectEqual(@as(usize, 1), report.infoCount());
}

test "extractApiDocs generates Markdown table" {
    const alloc = std.testing.allocator;
    const sample =
        \\/// Closes an open handle.
        \\pub export fn CloseHandle(h: usize) callconv(win_cc) i32 { return 1; }
    ;
    var list = try parser.parseZigExports(alloc, sample, "kernel32.zig");
    defer parser.freeExportList(alloc, &list);

    const md = try extractApiDocs(alloc, list.items, "Vodka API Reference");
    defer alloc.free(md);

    try std.testing.expect(std.mem.indexOf(u8, md, "# Vodka API Reference") != null);
    try std.testing.expect(std.mem.indexOf(u8, md, "| `CloseHandle` | `winapi` | `i32` | `h: usize` |") != null);
    try std.testing.expect(std.mem.indexOf(u8, md, "Closes an open handle.") != null);
}

test "filterBuildOutput separates errors and warnings from build chatter" {
    const alloc = std.testing.allocator;
    const log =
        \\Compiling kernel32.zig...
        \\kernel32.zig:42:5: warning: unused local variable
        \\user32.zig:18:10: error: expected type 'usize', found 'u32'
        \\user32.zig:18:10: error: expected type 'usize', found 'u32'
        \\Linking vodka.exe...
    ;

    var all = try filterBuildOutput(alloc, log, .{ .errors_only = false, .deduplicate = true });
    defer all.deinit(alloc);
    try std.testing.expectEqual(@as(usize, 2), all.errors);
    try std.testing.expectEqual(@as(usize, 1), all.warnings);
    try std.testing.expectEqual(@as(usize, 2), all.kept_lines);

    var errs = try filterBuildOutput(alloc, log, .{ .errors_only = true, .deduplicate = true });
    defer errs.deinit(alloc);
    try std.testing.expectEqual(@as(usize, 1), errs.kept_lines);
    try std.testing.expect(std.mem.indexOf(u8, errs.output, "warning:") == null);
}
