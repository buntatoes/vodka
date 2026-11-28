// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 2 foundation: Vodka server protocol parser and Zig wire-protocol generator.
// Parses vodka/src/server/protocol.def (@REQ / @REPLY / @END / VARARG) into structured
// request/reply metadata and emits ABI-compatible Zig enums and protocol constants
// for vodkaserver.

const std = @import("std");

const O_RDONLY: c_int = 0;
const O_WRONLY: c_int = 1;
const O_CREAT: c_int = 0o100;
const O_TRUNC: c_int = 0o1000;

extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;

pub const Field = struct {
    raw_type: []const u8,
    name: []const u8,
    is_vararg: bool = false,
    vararg_type: []const u8 = "",
    vararg_len_field: ?[]const u8 = null,
};

pub const RequestDef = struct {
    name: []const u8,
    req_fields: std.ArrayList(Field) = .empty,
    reply_fields: std.ArrayList(Field) = .empty,

    pub fn deinit(self: *RequestDef, allocator: std.mem.Allocator) void {
        self.req_fields.deinit(allocator);
        self.reply_fields.deinit(allocator);
    }
};

pub const ProtocolSpec = struct {
    requests: std.ArrayList(RequestDef) = .empty,

    pub fn deinit(self: *ProtocolSpec, allocator: std.mem.Allocator) void {
        for (self.requests.items) |*req| req.deinit(allocator);
        self.requests.deinit(allocator);
    }
};

fn writeFd(fd: c_int, msg: []const u8) void {
    _ = write(fd, msg.ptr, msg.len);
}

fn stripBlockComments(allocator: std.mem.Allocator, input: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    var i: usize = 0;
    while (i < input.len) {
        if (i + 1 < input.len and input[i] == '/' and input[i + 1] == '*') {
            i += 2;
            while (i + 1 < input.len and !(input[i] == '*' and input[i + 1] == '/')) : (i += 1) {
                if (input[i] == '\n') try out.append(allocator, '\n');
            }
            if (i + 1 < input.len) i += 2;
        } else if (i + 1 < input.len and input[i] == '/' and input[i + 1] == '/') {
            while (i < input.len and input[i] != '\n') : (i += 1) {}
        } else {
            try out.append(allocator, input[i]);
            i += 1;
        }
    }
    return try out.toOwnedSlice(allocator);
}

fn parseVararg(line: []const u8) ?Field {
    const start = std.mem.indexOfScalar(u8, line, '(') orelse return null;
    const end = std.mem.lastIndexOfScalar(u8, line, ')') orelse return null;
    if (end <= start + 1) return null;

    const inner = line[start + 1 .. end];
    var parts = std.mem.splitScalar(u8, inner, ',');
    const name = std.mem.trim(u8, parts.next() orelse return null, " \t");
    const vtype = std.mem.trim(u8, parts.next() orelse return null, " \t");
    const len_part = if (parts.next()) |lp| std.mem.trim(u8, lp, " \t") else null;

    return .{
        .raw_type = "VARARG",
        .name = name,
        .is_vararg = true,
        .vararg_type = vtype,
        .vararg_len_field = len_part,
    };
}

fn parseFixedField(line: []const u8) ?Field {
    const semi = std.mem.indexOfScalar(u8, line, ';') orelse return null;
    const decl = std.mem.trim(u8, line[0..semi], " \t");
    if (decl.len == 0) return null;

    var split_idx: ?usize = null;
    for (decl, 0..) |ch, idx| {
        if (ch == ' ' or ch == '\t') split_idx = idx;
    }
    const idx = split_idx orelse return null;
    const raw_type = std.mem.trim(u8, decl[0..idx], " \t");
    const name = std.mem.trim(u8, decl[idx + 1 ..], " \t");
    if (raw_type.len == 0 or name.len == 0) return null;
    return .{
        .raw_type = raw_type,
        .name = name,
    };
}

pub fn parseProtocolDef(allocator: std.mem.Allocator, cleaned: []const u8) !ProtocolSpec {
    var spec = ProtocolSpec{};
    errdefer spec.deinit(allocator);

    const State = enum { outside, in_req, in_reply };
    var state: State = .outside;
    var current: ?RequestDef = null;
    errdefer if (current) |*cur| cur.deinit(allocator);

    var lines = std.mem.splitScalar(u8, cleaned, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \t\r");
        if (line.len == 0) continue;

        if (std.mem.startsWith(u8, line, "@REQ(")) {
            const close_idx = std.mem.indexOfScalar(u8, line, ')') orelse return error.MalformedReq;
            const req_name = std.mem.trim(u8, line[5..close_idx], " \t");
            current = .{ .name = req_name };
            state = .in_req;
            continue;
        }
        if (std.mem.eql(u8, line, "@REPLY")) {
            if (state != .in_req) return error.UnexpectedReply;
            state = .in_reply;
            continue;
        }
        if (std.mem.eql(u8, line, "@END")) {
            if (current) |cur| {
                try spec.requests.append(allocator, cur);
                current = null;
            }
            state = .outside;
            continue;
        }

        if (state == .outside) continue;

        const field_opt = if (std.mem.startsWith(u8, line, "VARARG"))
            parseVararg(line)
        else
            parseFixedField(line);

        if (field_opt) |field| {
            if (current) |*cur| {
                if (state == .in_req) {
                    try cur.req_fields.append(allocator, field);
                } else {
                    try cur.reply_fields.append(allocator, field);
                }
            }
        }
    }

    return spec;
}

pub fn emitZigProtocol(allocator: std.mem.Allocator, spec: *const ProtocolSpec) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    try out.appendSlice(allocator,
        \\// SPDX-License-Identifier: Apache-2.0
        \\// Copyright (c) 2026 buntatoes
        \\// Generated by vodka-proto from vodka/src/server/protocol.def. Do not edit manually.
        \\
        \\pub const RequestHeader = extern struct {
        \\    req: i32,
        \\    request_size: u32,
        \\    reply_size: u32,
        \\};
        \\
        \\pub const ReplyHeader = extern struct {
        \\    @"error": u32,
        \\    reply_size: u32,
        \\};
        \\
        \\pub const RequestCode = enum(i32) {
        \\
    );

    for (spec.requests.items, 0..) |req, idx| {
        const line = try std.fmt.allocPrint(allocator, "    {s} = {d},\n", .{ req.name, idx });
        defer allocator.free(line);
        try out.appendSlice(allocator, line);
    }

    const footer = try std.fmt.allocPrint(
        allocator,
        "}};\n\npub const request_count: usize = {d};\n",
        .{spec.requests.items.len},
    );
    defer allocator.free(footer);
    try out.appendSlice(allocator, footer);

    return try out.toOwnedSlice(allocator);
}

fn readEntireFile(allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);

    const fd = open(path_z.ptr, O_RDONLY);
    if (fd < 0) return error.OpenFailed;
    defer _ = close(fd);

    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);
    var buf: [64 * 1024]u8 = undefined;
    while (true) {
        const n = read(fd, &buf, buf.len);
        if (n < 0) return error.ReadFailed;
        if (n == 0) break;
        try out.appendSlice(allocator, buf[0..@intCast(n)]);
    }
    return try out.toOwnedSlice(allocator);
}

fn writeEntireFile(allocator: std.mem.Allocator, path: []const u8, data: []const u8) !void {
    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);

    const fd = open(path_z.ptr, O_WRONLY | O_CREAT | O_TRUNC, @as(u32, 0o644));
    if (fd < 0) return error.OpenFailed;
    defer _ = close(fd);

    var pos: usize = 0;
    while (pos < data.len) {
        const w = write(fd, data[pos..].ptr, data.len - pos);
        if (w <= 0) return error.WriteFailed;
        pos += @intCast(w);
    }
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const args = init.minimal.args.vector;

    if (args.len < 2) {
        writeFd(2, "Usage: vodka-proto <vodka/src/server/protocol.def> [--emit-zig <out.zig>]\n");
        return 1;
    }

    const input_path = std.mem.span(args[1]);
    var emit_path: ?[]const u8 = null;
    if (args.len >= 4 and std.mem.eql(u8, std.mem.span(args[2]), "--emit-zig")) {
        emit_path = std.mem.span(args[3]);
    }

    const raw = readEntireFile(allocator, input_path) catch {
        writeFd(2, "vodka-proto: failed to read ");
        writeFd(2, input_path);
        writeFd(2, "\n");
        return 1;
    };
    defer allocator.free(raw);

    const cleaned = try stripBlockComments(allocator, raw);
    defer allocator.free(cleaned);

    var spec = try parseProtocolDef(allocator, cleaned);
    defer spec.deinit(allocator);

    var total_req_fields: usize = 0;
    var total_reply_fields: usize = 0;
    var total_varargs: usize = 0;
    for (spec.requests.items) |req| {
        total_req_fields += req.req_fields.items.len;
        total_reply_fields += req.reply_fields.items.len;
        for (req.req_fields.items) |f| if (f.is_vararg) {
            total_varargs += 1;
        };
        for (req.reply_fields.items) |f| if (f.is_vararg) {
            total_varargs += 1;
        };
    }

    if (emit_path) |out_path| {
        const generated = try emitZigProtocol(allocator, &spec);
        defer allocator.free(generated);
        try writeEntireFile(allocator, out_path, generated);
    }

    const summary = try std.fmt.allocPrint(
        allocator,
        "vodka-proto: parsed {d} requests ({d} request fields, {d} reply fields, {d} VARARGs)\n",
        .{ spec.requests.items.len, total_req_fields, total_reply_fields, total_varargs },
    );
    defer allocator.free(summary);
    writeFd(1, summary);
    return 0;
}

test "parseProtocolDef and emitZigProtocol handle Vodka @REQ/@REPLY/@END blocks" {
    const allocator = std.testing.allocator;
    const sample =
        \\/* comment */
        \\@REQ(new_process)
        \\    obj_handle_t parent_process; /* parent */
        \\    unsigned int flags;
        \\    VARARG(info,startup_info,info_size);
        \\@REPLY
        \\    process_id_t pid;
        \\    obj_handle_t handle;
        \\@END
        \\
        \\@REQ(get_startup_info)
        \\@REPLY
        \\    data_size_t info_size;
        \\    VARARG(env,unicode_str);
        \\@END
    ;

    const cleaned = try stripBlockComments(allocator, sample);
    defer allocator.free(cleaned);

    var spec = try parseProtocolDef(allocator, cleaned);
    defer spec.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 2), spec.requests.items.len);
    try std.testing.expectEqualStrings("new_process", spec.requests.items[0].name);
    try std.testing.expectEqual(@as(usize, 3), spec.requests.items[0].req_fields.items.len);
    try std.testing.expect(spec.requests.items[0].req_fields.items[2].is_vararg);
    try std.testing.expectEqualStrings("info_size", spec.requests.items[0].req_fields.items[2].vararg_len_field.?);
    try std.testing.expectEqual(@as(usize, 2), spec.requests.items[0].reply_fields.items.len);

    try std.testing.expectEqualStrings("get_startup_info", spec.requests.items[1].name);
    try std.testing.expectEqual(@as(usize, 0), spec.requests.items[1].req_fields.items.len);
    try std.testing.expectEqual(@as(usize, 2), spec.requests.items[1].reply_fields.items.len);

    const zig_src = try emitZigProtocol(allocator, &spec);
    defer allocator.free(zig_src);
    try std.testing.expect(std.mem.indexOf(u8, zig_src, "new_process = 0,") != null);
    try std.testing.expect(std.mem.indexOf(u8, zig_src, "get_startup_info = 1,") != null);
}
