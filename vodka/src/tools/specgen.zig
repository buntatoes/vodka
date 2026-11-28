// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka .spec parser, multi-version DLL export synchronizer, Zig build manifest
// scanner, and release notes generator (vodka-specgen).

const std = @import("std");
const common = @import("common.zig");

extern "c" fn opendir(pathname: [*:0]const u8) ?*std.c.DIR;
extern "c" fn closedir(dp: *std.c.DIR) c_int;
extern "c" fn mkdir(path: [*:0]const u8, mode: u32) c_int;
extern "c" fn rmdir(path: [*:0]const u8) c_int;
extern "c" fn unlink(path: [*:0]const u8) c_int;
extern "c" fn getpid() c_int;

pub const VERSION = "1.0.0";

pub const CallingConv = enum {
    stdcall,
    cdecl,
    varargs,
    stub,
    @"extern",
    forward,
    equate,
    pascal,
    thiscall,
    fastcall,

    pub fn parse(tok: []const u8) ?CallingConv {
        if (common.asciiEqlIgnoreCase(tok, "stdcall")) return .stdcall;
        if (common.asciiEqlIgnoreCase(tok, "cdecl")) return .cdecl;
        if (common.asciiEqlIgnoreCase(tok, "varargs")) return .varargs;
        if (common.asciiEqlIgnoreCase(tok, "stub")) return .stub;
        if (common.asciiEqlIgnoreCase(tok, "extern")) return .@"extern";
        if (common.asciiEqlIgnoreCase(tok, "forward")) return .forward;
        if (common.asciiEqlIgnoreCase(tok, "equate")) return .equate;
        if (common.asciiEqlIgnoreCase(tok, "pascal")) return .pascal;
        if (common.asciiEqlIgnoreCase(tok, "thiscall")) return .thiscall;
        if (common.asciiEqlIgnoreCase(tok, "fastcall")) return .fastcall;
        return null;
    }

    pub fn formatName(self: CallingConv) []const u8 {
        return switch (self) {
            .stdcall => "stdcall",
            .cdecl => "cdecl",
            .varargs => "varargs",
            .stub => "stub",
            .@"extern" => "extern",
            .forward => "forward",
            .equate => "equate",
            .pascal => "pascal",
            .thiscall => "thiscall",
            .fastcall => "fastcall",
        };
    }
};

pub const Ordinal = union(enum) {
    auto,
    explicit: u16,
};

pub const SpecEntry = struct {
    ordinal: Ordinal = .auto,
    conv: CallingConv = .stub,
    arch: ?[]u8 = null,
    ret64: bool = false,
    norelay: bool = false,
    private: bool = false,
    noname: bool = false,
    stub_flag: bool = false,
    name: []u8,
    args: std.ArrayList([]u8) = .empty,
    has_parens: bool = false,
    target: ?[]u8 = null,
    line_number: usize = 0,

    pub fn deinit(self: *SpecEntry, allocator: std.mem.Allocator) void {
        if (self.arch) |a| allocator.free(a);
        allocator.free(self.name);
        for (self.args.items) |arg| allocator.free(arg);
        self.args.deinit(allocator);
        if (self.target) |t| allocator.free(t);
    }
};

pub const SpecFile = struct {
    entries: std.ArrayList(SpecEntry) = .empty,

    pub fn deinit(self: *SpecFile, allocator: std.mem.Allocator) void {
        for (self.entries.items) |*entry| {
            entry.deinit(allocator);
        }
        self.entries.deinit(allocator);
    }
};

fn nextToken(rest: *[]const u8) ?[]const u8 {
    var s = rest.*;
    while (s.len > 0 and (s[0] == ' ' or s[0] == '\t')) s = s[1..];
    if (s.len == 0) {
        rest.* = s;
        return null;
    }
    var idx: usize = 0;
    while (idx < s.len and s[idx] != ' ' and s[idx] != '\t') : (idx += 1) {}
    const tok = s[0..idx];
    rest.* = s[idx..];
    return tok;
}

/// Parse a DLL export `.spec` text buffer into structured entries.
pub fn parseSpecText(allocator: std.mem.Allocator, text: []const u8) !SpecFile {
    var spec = SpecFile{};
    errdefer spec.deinit(allocator);

    var line_num: usize = 0;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw_line| {
        line_num += 1;
        var line = raw_line;
        if (std.mem.indexOfScalar(u8, line, '#')) |hash_pos| {
            line = line[0..hash_pos];
        }
        line = common.trimWhitespace(line);
        if (line.len == 0) continue;

        var cursor = line;
        const ord_tok = nextToken(&cursor) orelse continue;
        const ordinal: Ordinal = if (std.mem.eql(u8, ord_tok, "@"))
            .auto
        else blk: {
            const parsed = std.fmt.parseInt(u16, ord_tok, 10) catch return error.InvalidOrdinal;
            if (parsed == 0) return error.InvalidOrdinal;
            break :blk .{ .explicit = parsed };
        };

        const conv_tok = nextToken(&cursor) orelse return error.MissingCallingConvention;
        const conv = CallingConv.parse(conv_tok) orelse return error.UnknownCallingConvention;

        var arch: ?[]u8 = null;
        errdefer if (arch) |a| allocator.free(a);
        var ret64 = false;
        var norelay = false;
        var private = false;
        var noname = false;
        var stub_flag = false;

        var name_tok: ?[]const u8 = null;
        while (nextToken(&cursor)) |tok| {
            if (tok.len > 1 and tok[0] == '-') {
                if (common.asciiStartsWithIgnoreCase(tok, "-arch=")) {
                    if (arch) |old| allocator.free(old);
                    arch = try allocator.dupe(u8, tok[6..]);
                } else if (common.asciiEqlIgnoreCase(tok, "-ret64")) {
                    ret64 = true;
                } else if (common.asciiEqlIgnoreCase(tok, "-norelay")) {
                    norelay = true;
                } else if (common.asciiEqlIgnoreCase(tok, "-private")) {
                    private = true;
                } else if (common.asciiEqlIgnoreCase(tok, "-noname")) {
                    noname = true;
                } else if (common.asciiEqlIgnoreCase(tok, "-stub")) {
                    stub_flag = true;
                } else {
                    // Ignore additional informational flags like -version=... or -import
                }
            } else {
                name_tok = tok;
                break;
            }
        }

        const raw_name = name_tok orelse return error.MissingExportName;
        var export_name: []const u8 = raw_name;
        var args_list: std.ArrayList([]u8) = .empty;
        errdefer {
            for (args_list.items) |arg| allocator.free(arg);
            args_list.deinit(allocator);
        }
        var has_parens = false;

        // Reconstruct remaining slice starting from any '(' attached to raw_name or in cursor
        var arg_slice_start: ?[]const u8 = null;
        if (std.mem.indexOfScalar(u8, raw_name, '(')) |lparen| {
            export_name = raw_name[0..lparen];
            // Find raw_name inside original line to get full tail after '('
            const raw_offset = @intFromPtr(raw_name.ptr) - @intFromPtr(line.ptr);
            arg_slice_start = line[raw_offset + lparen + 1 ..];
        } else {
            const trimmed_cursor = common.trimWhitespace(cursor);
            if (trimmed_cursor.len > 0 and trimmed_cursor[0] == '(') {
                arg_slice_start = trimmed_cursor[1..];
            }
        }

        if (export_name.len == 0) return error.MissingExportName;

        var tail: []const u8 = common.trimWhitespace(cursor);
        if (arg_slice_start) |after_lparen| {
            has_parens = true;
            const rparen = std.mem.indexOfScalar(u8, after_lparen, ')') orelse return error.UnterminatedArgList;
            const inside = common.trimWhitespace(after_lparen[0..rparen]);
            var inside_cursor = inside;
            while (nextToken(&inside_cursor)) |arg_tok| {
                const arg_copy = try allocator.dupe(u8, arg_tok);
                errdefer allocator.free(arg_copy);
                try args_list.append(allocator, arg_copy);
            }
            tail = common.trimWhitespace(after_lparen[rparen + 1 ..]);
        }

        const owned_name = try allocator.dupe(u8, export_name);
        errdefer allocator.free(owned_name);

        const owned_target: ?[]u8 = if (tail.len > 0) try allocator.dupe(u8, tail) else null;
        errdefer if (owned_target) |t| allocator.free(t);

        try spec.entries.append(allocator, SpecEntry{
            .ordinal = ordinal,
            .conv = conv,
            .arch = arch,
            .ret64 = ret64,
            .norelay = norelay,
            .private = private,
            .noname = noname,
            .stub_flag = stub_flag,
            .name = owned_name,
            .args = args_list,
            .has_parens = has_parens,
            .target = owned_target,
            .line_number = line_num,
        });
    }

    return spec;
}

/// Format a parsed SpecFile back into canonical `.spec` text.
pub fn emitSpecText(allocator: std.mem.Allocator, spec: *const SpecFile) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    for (spec.entries.items) |entry| {
        switch (entry.ordinal) {
            .auto => try out.append(allocator, '@'),
            .explicit => |ord| {
                var num_buf: [16]u8 = @splat(0);
                const num_str = try std.fmt.bufPrint(&num_buf, "{d}", .{ord});
                try out.appendSlice(allocator, num_str);
            },
        }
        try out.append(allocator, ' ');
        try out.appendSlice(allocator, entry.conv.formatName());

        if (entry.arch) |a| {
            try out.appendSlice(allocator, " -arch=");
            try out.appendSlice(allocator, a);
        }
        if (entry.ret64) try out.appendSlice(allocator, " -ret64");
        if (entry.norelay) try out.appendSlice(allocator, " -norelay");
        if (entry.private) try out.appendSlice(allocator, " -private");
        if (entry.noname) try out.appendSlice(allocator, " -noname");
        if (entry.stub_flag) try out.appendSlice(allocator, " -stub");

        try out.append(allocator, ' ');
        try out.appendSlice(allocator, entry.name);

        if (entry.has_parens or entry.args.items.len > 0) {
            try out.append(allocator, '(');
            for (entry.args.items, 0..) |arg, idx| {
                if (idx > 0) try out.append(allocator, ' ');
                try out.appendSlice(allocator, arg);
            }
            try out.append(allocator, ')');
        }

        if (entry.target) |t| {
            try out.append(allocator, ' ');
            try out.appendSlice(allocator, t);
        }
        try out.append(allocator, '\n');
    }

    return try out.toOwnedSlice(allocator);
}

pub const SyncReport = struct {
    matched: usize = 0,
    updated: usize = 0,
    unchanged: usize = 0,
    base_only: usize = 0,
    derived_only: usize = 0,
};

fn argsEqual(a: []const []u8, b: []const []u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |sa, sb| {
        if (!std.mem.eql(u8, sa, sb)) return false;
    }
    return true;
}

/// Synchronize shared exports in `derived` against canonical signatures from `base`.
pub fn syncSpecGroup(allocator: std.mem.Allocator, base: *const SpecFile, derived: *SpecFile) !SyncReport {
    var base_map: std.StringHashMapUnmanaged(usize) = .{};
    defer base_map.deinit(allocator);

    var matched_base = try allocator.alloc(bool, base.entries.items.len);
    defer allocator.free(matched_base);
    @memset(matched_base, false);

    for (base.entries.items, 0..) |entry, idx| {
        try base_map.put(allocator, entry.name, idx);
    }

    var report = SyncReport{};

    for (derived.entries.items) |*d_entry| {
        const b_idx = base_map.get(d_entry.name) orelse {
            report.derived_only += 1;
            continue;
        };
        matched_base[b_idx] = true;
        report.matched += 1;

        const b_entry = &base.entries.items[b_idx];
        var changed = false;

        // Promote stub in derived to base calling convention and signature
        if (d_entry.conv == .stub and b_entry.conv != .stub) {
            d_entry.conv = b_entry.conv;
            changed = true;
        }

        if (d_entry.ret64 != b_entry.ret64) {
            d_entry.ret64 = b_entry.ret64;
            changed = true;
        }

        if (d_entry.norelay != b_entry.norelay) {
            d_entry.norelay = b_entry.norelay;
            changed = true;
        }

        if (b_entry.has_parens and (!d_entry.has_parens or !argsEqual(d_entry.args.items, b_entry.args.items))) {
            for (d_entry.args.items) |old_arg| allocator.free(old_arg);
            d_entry.args.clearRetainingCapacity();
            for (b_entry.args.items) |src_arg| {
                const dup_arg = try allocator.dupe(u8, src_arg);
                errdefer allocator.free(dup_arg);
                try d_entry.args.append(allocator, dup_arg);
            }
            d_entry.has_parens = true;
            changed = true;
        }

        if (changed) {
            report.updated += 1;
        } else {
            report.unchanged += 1;
        }
    }

    for (matched_base) |seen| {
        if (!seen) report.base_only += 1;
    }

    return report;
}

pub const FileKind = enum {
    zig,
    spec,
    def,
    other,

    pub fn label(self: FileKind) []const u8 {
        return switch (self) {
            .zig => "zig",
            .spec => "spec",
            .def => "def",
            .other => "other",
        };
    }
};

pub const ModuleEntry = struct {
    rel_path: []u8,
    kind: FileKind,
    size_bytes: u64,
};

pub const ManifestInventory = struct {
    entries: std.ArrayList(ModuleEntry) = .empty,
    zig_count: usize = 0,
    spec_count: usize = 0,
    def_count: usize = 0,
    other_count: usize = 0,
    total_bytes: u64 = 0,

    pub fn deinit(self: *ManifestInventory, allocator: std.mem.Allocator) void {
        for (self.entries.items) |item| {
            allocator.free(item.rel_path);
        }
        self.entries.deinit(allocator);
    }
};

fn shouldSkipDir(name: []const u8) bool {
    return std.mem.eql(u8, name, ".") or
        std.mem.eql(u8, name, "..") or
        std.mem.eql(u8, name, ".git") or
        std.mem.eql(u8, name, "zig-out") or
        std.mem.eql(u8, name, ".zig-cache");
}

fn direntName(ent: *std.c.dirent) []const u8 {
    const raw: []const u8 = &ent.name;
    for (raw, 0..) |ch, idx| {
        if (ch == 0) return raw[0..idx];
    }
    return raw;
}

fn walkDirRecursive(
    allocator: std.mem.Allocator,
    abs_dir: []const u8,
    rel_prefix: []const u8,
    inv: *ManifestInventory,
) !void {
    const dir_z = try allocator.dupeSentinel(u8, abs_dir, 0);
    defer allocator.free(dir_z);

    const dp = opendir(dir_z.ptr) orelse return error.DirOpenFailed;
    defer _ = closedir(dp);

    while (std.c.readdir(dp)) |ent| {
        const name = direntName(ent);
        if (shouldSkipDir(name)) continue;

        const child_abs = try common.joinPathAlloc(allocator, abs_dir, name);
        defer allocator.free(child_abs);

        const child_rel = if (rel_prefix.len == 0)
            try allocator.dupe(u8, name)
        else
            try common.joinPathAlloc(allocator, rel_prefix, name);
        errdefer allocator.free(child_rel);

        if (common.isDirectory(allocator, child_abs)) {
            defer allocator.free(child_rel);
            try walkDirRecursive(allocator, child_abs, child_rel, inv);
        } else {
            const ext = common.extensionOf(name);
            const kind: FileKind = if (common.asciiEqlIgnoreCase(ext, ".zig"))
                .zig
            else if (common.asciiEqlIgnoreCase(ext, ".spec"))
                .spec
            else if (common.asciiEqlIgnoreCase(ext, ".def"))
                .def
            else
                .other;

            const sz = common.fileSize(allocator, child_abs) orelse 0;
            switch (kind) {
                .zig => inv.zig_count += 1,
                .spec => inv.spec_count += 1,
                .def => inv.def_count += 1,
                .other => inv.other_count += 1,
            }
            inv.total_bytes += sz;

            try inv.entries.append(allocator, ModuleEntry{
                .rel_path = child_rel,
                .kind = kind,
                .size_bytes = sz,
            });
        }
    }
}

fn moduleEntryLessThan(_: void, a: ModuleEntry, b: ModuleEntry) bool {
    return std.mem.order(u8, a.rel_path, b.rel_path) == .lt;
}

/// Recursively scan a source directory tree and build a sorted module & file inventory.
pub fn scanZigModules(allocator: std.mem.Allocator, root_dir: []const u8) !ManifestInventory {
    var inv = ManifestInventory{};
    errdefer inv.deinit(allocator);

    try walkDirRecursive(allocator, root_dir, "", &inv);
    std.mem.sort(ModuleEntry, inv.entries.items, {}, moduleEntryLessThan);
    return inv;
}

/// Render a human-readable inventory report from a ManifestInventory.
pub fn formatManifestReport(allocator: std.mem.Allocator, inv: *const ManifestInventory) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    const header = try std.fmt.allocPrint(
        allocator,
        "Vodka Module Manifest: {d} files ({d} zig, {d} spec, {d} def, {d} other), {d} bytes\n",
        .{ inv.entries.items.len, inv.zig_count, inv.spec_count, inv.def_count, inv.other_count, inv.total_bytes },
    );
    defer allocator.free(header);
    try out.appendSlice(allocator, header);

    for (inv.entries.items) |entry| {
        const line = try std.fmt.allocPrint(
            allocator,
            "  [{s}] {s} ({d} B)\n",
            .{ entry.kind.label(), entry.rel_path, entry.size_bytes },
        );
        defer allocator.free(line);
        try out.appendSlice(allocator, line);
    }

    return try out.toOwnedSlice(allocator);
}

pub const ReleaseInfo = struct {
    version: []const u8,
    date: []const u8 = "",
    highlights: []const []const u8 = &.{},
    commits: []const []const u8 = &.{},
};

/// Generate clean, understated Markdown release notes.
pub fn generateReleaseNotes(allocator: std.mem.Allocator, info: ReleaseInfo) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    const title = try std.fmt.allocPrint(allocator, "# Vodka {s}\n", .{info.version});
    defer allocator.free(title);
    try out.appendSlice(allocator, title);

    const trimmed_date = common.trimWhitespace(info.date);
    if (trimmed_date.len > 0) {
        const date_line = try std.fmt.allocPrint(allocator, "\nRelease date: {s}\n", .{trimmed_date});
        defer allocator.free(date_line);
        try out.appendSlice(allocator, date_line);
    }

    if (info.highlights.len > 0) {
        try out.appendSlice(allocator, "\n## Highlights\n\n");
        for (info.highlights) |hl| {
            const clean = common.trimWhitespace(hl);
            if (clean.len == 0) continue;
            try out.appendSlice(allocator, "- ");
            try out.appendSlice(allocator, clean);
            try out.append(allocator, '\n');
        }
    }

    if (info.commits.len > 0) {
        var any_commit = false;
        for (info.commits) |c| {
            if (common.trimWhitespace(c).len > 0) {
                any_commit = true;
                break;
            }
        }
        if (any_commit) {
            try out.appendSlice(allocator, "\n## Changes\n\n");
            for (info.commits) |raw| {
                var clean = common.trimWhitespace(raw);
                if (clean.len == 0) continue;
                if (std.mem.startsWith(u8, clean, "- ") or std.mem.startsWith(u8, clean, "* ")) {
                    clean = common.trimWhitespace(clean[2..]);
                }
                if (clean.len == 0) continue;
                try out.appendSlice(allocator, "- ");
                try out.appendSlice(allocator, clean);
                try out.append(allocator, '\n');
            }
        }
    }

    return try out.toOwnedSlice(allocator);
}

fn printHelp() void {
    common.writeFd(1,
        \\Usage: vodka-specgen <command> [args...]
        \\
        \\Commands:
        \\  spec-check <file.spec>                Validate a .spec export definition file
        \\  spec-sync <base.spec> <derived.spec> [-o out.spec]
        \\                                        Align shared exports from base into derived
        \\  manifest <dir>                        Scan directory tree and emit module inventory
        \\  announce <version> [--date DATE] [--highlight TEXT] [--commits FILE]
        \\                                        Generate Markdown release notes
        \\  --version                             Display version information and exit
        \\  --help                                Display this help message and exit
        \\
    );
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const raw_args = init.minimal.args.vector;

    if (raw_args.len <= 1) {
        printHelp();
        return 1;
    }

    const cmd = std.mem.span(raw_args[1]);
    if (std.mem.eql(u8, cmd, "-h") or std.mem.eql(u8, cmd, "--help")) {
        printHelp();
        return 0;
    }
    if (std.mem.eql(u8, cmd, "-v") or std.mem.eql(u8, cmd, "--version")) {
        common.writeFd(1, "vodka-specgen " ++ VERSION ++ "\n");
        return 0;
    }

    if (std.mem.eql(u8, cmd, "spec-check")) {
        if (raw_args.len < 3) {
            common.writeFd(2, "vodka-specgen: spec-check requires <file.spec>\n");
            return 2;
        }
        const path = std.mem.span(raw_args[2]);
        const text = common.readFileAlloc(allocator, path) catch {
            common.writeFd(2, "vodka-specgen: failed to read spec file\n");
            return 1;
        };
        defer allocator.free(text);

        var spec = parseSpecText(allocator, text) catch {
            common.writeFd(2, "vodka-specgen: spec syntax error\n");
            return 1;
        };
        defer spec.deinit(allocator);

        var msg_buf: [128]u8 = @splat(0);
        const msg = std.fmt.bufPrint(&msg_buf, "OK: {d} export entries\n", .{spec.entries.items.len}) catch "OK\n";
        common.writeFd(1, msg);
        return 0;
    }

    if (std.mem.eql(u8, cmd, "spec-sync")) {
        if (raw_args.len < 4) {
            common.writeFd(2, "vodka-specgen: spec-sync requires <base.spec> <derived.spec>\n");
            return 2;
        }
        const base_path = std.mem.span(raw_args[2]);
        const derived_path = std.mem.span(raw_args[3]);
        var out_path: ?[]const u8 = null;

        var i: usize = 4;
        while (i < raw_args.len) : (i += 1) {
            const arg = std.mem.span(raw_args[i]);
            if (std.mem.eql(u8, arg, "-o") and i + 1 < raw_args.len) {
                i += 1;
                out_path = std.mem.span(raw_args[i]);
            }
        }

        const base_text = common.readFileAlloc(allocator, base_path) catch {
            common.writeFd(2, "vodka-specgen: failed to read base spec\n");
            return 1;
        };
        defer allocator.free(base_text);

        const derived_text = common.readFileAlloc(allocator, derived_path) catch {
            common.writeFd(2, "vodka-specgen: failed to read derived spec\n");
            return 1;
        };
        defer allocator.free(derived_text);

        var base_spec = parseSpecText(allocator, base_text) catch {
            common.writeFd(2, "vodka-specgen: invalid base spec\n");
            return 1;
        };
        defer base_spec.deinit(allocator);

        var derived_spec = parseSpecText(allocator, derived_text) catch {
            common.writeFd(2, "vodka-specgen: invalid derived spec\n");
            return 1;
        };
        defer derived_spec.deinit(allocator);

        const report = try syncSpecGroup(allocator, &base_spec, &derived_spec);
        const emitted = try emitSpecText(allocator, &derived_spec);
        defer allocator.free(emitted);

        if (out_path) |op| {
            try common.writeFileAtomic(allocator, op, emitted);
            var sum_buf: [160]u8 = @splat(0);
            const sum = std.fmt.bufPrint(&sum_buf, "Synced: matched={d} updated={d} unchanged={d}\n", .{
                report.matched,
                report.updated,
                report.unchanged,
            }) catch "Synced\n";
            common.writeFd(1, sum);
        } else {
            common.writeFd(1, emitted);
        }
        return 0;
    }

    if (std.mem.eql(u8, cmd, "manifest")) {
        if (raw_args.len < 3) {
            common.writeFd(2, "vodka-specgen: manifest requires <dir>\n");
            return 2;
        }
        const dir = std.mem.span(raw_args[2]);
        var inv = scanZigModules(allocator, dir) catch {
            common.writeFd(2, "vodka-specgen: failed to scan directory\n");
            return 1;
        };
        defer inv.deinit(allocator);

        const report = try formatManifestReport(allocator, &inv);
        defer allocator.free(report);
        common.writeFd(1, report);
        return 0;
    }

    if (std.mem.eql(u8, cmd, "announce")) {
        if (raw_args.len < 3) {
            common.writeFd(2, "vodka-specgen: announce requires <version>\n");
            return 2;
        }
        const version = std.mem.span(raw_args[2]);
        var date_str: []const u8 = "";
        var highlights: std.ArrayList([]const u8) = .empty;
        defer highlights.deinit(allocator);
        var commits: std.ArrayList([]const u8) = .empty;
        defer commits.deinit(allocator);
        var commits_buf: ?[]u8 = null;
        defer if (commits_buf) |cb| allocator.free(cb);

        var i: usize = 3;
        while (i < raw_args.len) : (i += 1) {
            const arg = std.mem.span(raw_args[i]);
            if (std.mem.eql(u8, arg, "--date") and i + 1 < raw_args.len) {
                i += 1;
                date_str = std.mem.span(raw_args[i]);
            } else if (std.mem.eql(u8, arg, "--highlight") and i + 1 < raw_args.len) {
                i += 1;
                try highlights.append(allocator, std.mem.span(raw_args[i]));
            } else if (std.mem.eql(u8, arg, "--commits") and i + 1 < raw_args.len) {
                i += 1;
                const cpath = std.mem.span(raw_args[i]);
                if (commits_buf) |old| allocator.free(old);
                commits_buf = common.readFileAlloc(allocator, cpath) catch {
                    common.writeFd(2, "vodka-specgen: failed to read commits file\n");
                    return 1;
                };
                var lines = std.mem.splitScalar(u8, commits_buf.?, '\n');
                while (lines.next()) |ln| {
                    const t = common.trimWhitespace(ln);
                    if (t.len > 0) try commits.append(allocator, t);
                }
            }
        }

        const notes = try generateReleaseNotes(allocator, .{
            .version = version,
            .date = date_str,
            .highlights = highlights.items,
            .commits = commits.items,
        });
        defer allocator.free(notes);
        common.writeFd(1, notes);
        return 0;
    }

    common.writeFd(2, "vodka-specgen: unknown command\n");
    return 2;
}

test "parseSpecText and emitSpecText handle ordinals, flags, args, and forwarders" {
    const allocator = std.testing.allocator;
    const sample =
        \\# Sample export specification
        \\1 stdcall -arch=x86_64 -ret64 CreateFileW(wstr long long ptr long long ptr)
        \\@ cdecl -norelay printf(str) msvcrt.printf
        \\@ stub -private ObsoleteExport
        \\42 forward HeapAlloc ntdll.RtlAllocateHeap
        \\@ extern GlobalTable
        \\@ equate VersionMagic 0x0100
        \\
    ;

    var spec = try parseSpecText(allocator, sample);
    defer spec.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 6), spec.entries.items.len);

    const e0 = spec.entries.items[0];
    try std.testing.expectEqual(Ordinal{ .explicit = 1 }, e0.ordinal);
    try std.testing.expectEqual(CallingConv.stdcall, e0.conv);
    try std.testing.expectEqualStrings("x86_64", e0.arch.?);
    try std.testing.expect(e0.ret64);
    try std.testing.expectEqualStrings("CreateFileW", e0.name);
    try std.testing.expectEqual(@as(usize, 7), e0.args.items.len);
    try std.testing.expectEqualStrings("wstr", e0.args.items[0]);

    const e1 = spec.entries.items[1];
    try std.testing.expectEqual(Ordinal.auto, e1.ordinal);
    try std.testing.expect(e1.norelay);
    try std.testing.expectEqualStrings("msvcrt.printf", e1.target.?);

    const e2 = spec.entries.items[2];
    try std.testing.expectEqual(CallingConv.stub, e2.conv);
    try std.testing.expect(e2.private);

    const emitted = try emitSpecText(allocator, &spec);
    defer allocator.free(emitted);

    var reparsed = try parseSpecText(allocator, emitted);
    defer reparsed.deinit(allocator);
    try std.testing.expectEqual(spec.entries.items.len, reparsed.entries.items.len);
    try std.testing.expectEqualStrings("HeapAlloc", reparsed.entries.items[3].name);
    try std.testing.expectEqualStrings("ntdll.RtlAllocateHeap", reparsed.entries.items[3].target.?);
}

test "syncSpecGroup aligns shared exports from base spec into derived spec" {
    const allocator = std.testing.allocator;
    const base_txt =
        \\@ stdcall -ret64 GetTickCount64()
        \\@ cdecl -norelay memcpy(ptr ptr long)
        \\@ stdcall BaseOnlyFunc(long)
        \\
    ;
    const derived_txt =
        \\@ stub GetTickCount64
        \\@ cdecl memcpy(ptr ptr)
        \\@ stdcall DerivedOnlyFunc(ptr)
        \\
    ;

    var base_spec = try parseSpecText(allocator, base_txt);
    defer base_spec.deinit(allocator);
    var derived_spec = try parseSpecText(allocator, derived_txt);
    defer derived_spec.deinit(allocator);

    const report = try syncSpecGroup(allocator, &base_spec, &derived_spec);
    try std.testing.expectEqual(@as(usize, 2), report.matched);
    try std.testing.expectEqual(@as(usize, 2), report.updated);
    try std.testing.expectEqual(@as(usize, 1), report.base_only);
    try std.testing.expectEqual(@as(usize, 1), report.derived_only);

    try std.testing.expectEqual(CallingConv.stdcall, derived_spec.entries.items[0].conv);
    try std.testing.expect(derived_spec.entries.items[0].ret64);
    try std.testing.expect(derived_spec.entries.items[1].norelay);
    try std.testing.expectEqual(@as(usize, 3), derived_spec.entries.items[1].args.items.len);
}

test "scanZigModules scans directory tree and sorts inventory" {
    const allocator = std.testing.allocator;
    const pid = getpid();
    const root = try std.fmt.allocPrint(allocator, "/tmp/vodka-specgen-scan-{d}", .{pid});
    defer allocator.free(root);
    const sub = try common.joinPathAlloc(allocator, root, "sub");
    defer allocator.free(sub);

    const root_z = try allocator.dupeSentinel(u8, root, 0);
    defer allocator.free(root_z);
    const sub_z = try allocator.dupeSentinel(u8, sub, 0);
    defer allocator.free(sub_z);

    _ = mkdir(root_z.ptr, 0o755);
    _ = mkdir(sub_z.ptr, 0o755);

    const f1 = try common.joinPathAlloc(allocator, root, "b_mod.zig");
    defer allocator.free(f1);
    const f2 = try common.joinPathAlloc(allocator, sub, "a_api.spec");
    defer allocator.free(f2);

    const f1_z = try allocator.dupeSentinel(u8, f1, 0);
    defer allocator.free(f1_z);
    const f2_z = try allocator.dupeSentinel(u8, f2, 0);
    defer allocator.free(f2_z);

    defer {
        _ = unlink(f1_z.ptr);
        _ = unlink(f2_z.ptr);
        _ = rmdir(sub_z.ptr);
        _ = rmdir(root_z.ptr);
    }

    try common.writeFileAtomic(allocator, f1, "pub fn main() void {}\n");
    try common.writeFileAtomic(allocator, f2, "@ stdcall Foo()\n");

    var inv = try scanZigModules(allocator, root);
    defer inv.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 2), inv.entries.items.len);
    try std.testing.expectEqual(@as(usize, 1), inv.zig_count);
    try std.testing.expectEqual(@as(usize, 1), inv.spec_count);
    try std.testing.expectEqualStrings("b_mod.zig", inv.entries.items[0].rel_path);
    try std.testing.expectEqualStrings("sub/a_api.spec", inv.entries.items[1].rel_path);

    const report = try formatManifestReport(allocator, &inv);
    defer allocator.free(report);
    try std.testing.expect(std.mem.indexOf(u8, report, "sub/a_api.spec") != null);
}

test "generateReleaseNotes formats clean markdown" {
    const allocator = std.testing.allocator;
    const notes = try generateReleaseNotes(allocator, .{
        .version = "0.2.0",
        .date = "2026-11-28",
        .highlights = &.{ "Pure-Zig host tool suite", "Faster spec validation" },
        .commits = &.{ "- Add vodka-triple CLI", "Add vodka-specgen manifest scanner" },
    });
    defer allocator.free(notes);

    try std.testing.expect(std.mem.indexOf(u8, notes, "# Vodka 0.2.0") != null);
    try std.testing.expect(std.mem.indexOf(u8, notes, "Release date: 2026-11-28") != null);
    try std.testing.expect(std.mem.indexOf(u8, notes, "- Pure-Zig host tool suite") != null);
    try std.testing.expect(std.mem.indexOf(u8, notes, "- Add vodka-triple CLI") != null);
}
