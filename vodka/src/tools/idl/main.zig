// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka IDL Compiler (vodka-idl) — CLI entry point and end-to-end test suite.

const std = @import("std");

pub const ast = @import("ast.zig");
pub const lexer = @import("lexer.zig");
pub const parser = @import("parser.zig");
pub const header_gen = @import("header_gen.zig");
pub const guid_gen = @import("guid_gen.zig");
pub const typelib = @import("typelib.zig");

const O_RDONLY: c_int = 0;
const O_WRONLY: c_int = 1;
const O_CREAT: c_int = 0o100;
const O_TRUNC: c_int = 0o1000;

extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;

fn writeFd(fd: c_int, s: []const u8) void {
    var off: usize = 0;
    while (off < s.len) {
        const n = write(fd, s.ptr + off, s.len - off);
        if (n <= 0) break;
        off += @intCast(n);
    }
}

fn readFileAlloc(allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    const pz = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(pz);
    const fd = open(pz.ptr, O_RDONLY);
    if (fd < 0) return error.FileOpenFailed;
    defer _ = close(fd);

    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);
    var chunk: [4096]u8 = undefined;
    while (true) {
        const n = read(fd, &chunk, chunk.len);
        if (n < 0) return error.FileReadFailed;
        if (n == 0) break;
        try buf.appendSlice(allocator, chunk[0..@intCast(n)]);
    }
    return try buf.toOwnedSlice(allocator);
}

fn writeFile(allocator: std.mem.Allocator, path: []const u8, data: []const u8) !void {
    const pz = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(pz);
    const fd = open(pz.ptr, O_WRONLY | O_CREAT | O_TRUNC, @as(u32, 0o644));
    if (fd < 0) return error.FileCreateFailed;
    defer _ = close(fd);

    var off: usize = 0;
    while (off < data.len) {
        const n = write(fd, data.ptr + off, data.len - off);
        if (n <= 0) return error.FileWriteFailed;
        off += @intCast(n);
    }
}

fn basename(path: []const u8) []const u8 {
    if (std.mem.lastIndexOfScalar(u8, path, '/')) |idx| {
        return path[idx + 1 ..];
    }
    return path;
}

fn stemWithoutExt(path: []const u8) []const u8 {
    const base = basename(path);
    if (std.mem.lastIndexOfScalar(u8, base, '.')) |dot| {
        if (dot > 0) return base[0..dot];
    }
    return base;
}

pub const CliConfig = struct {
    in_path: ?[]const u8 = null,
    emit_header: bool = false,
    header_out: ?[]const u8 = null,
    emit_guids: bool = false,
    guids_out: ?[]const u8 = null,
    emit_typelib: bool = false,
    typelib_out: ?[]const u8 = null,
    emit_proxy: bool = false,
    proxy_out: ?[]const u8 = null,
    generic_out: ?[]const u8 = null,
    include_dirs: std.ArrayList([]const u8) = .empty,
    defines: std.ArrayList(lexer.DefineInit) = .empty,
    show_help: bool = false,
    show_version: bool = false,

    pub fn deinit(self: *CliConfig, allocator: std.mem.Allocator) void {
        self.include_dirs.deinit(allocator);
        self.defines.deinit(allocator);
    }
};

fn parseDefineArg(arg: []const u8) lexer.DefineInit {
    if (std.mem.indexOfScalar(u8, arg, '=')) |eq| {
        return .{ .name = arg[0..eq], .value = arg[eq + 1 ..] };
    }
    return .{ .name = arg, .value = "1" };
}

pub fn parseCliArgs(allocator: std.mem.Allocator, args: []const []const u8) !CliConfig {
    var cfg = CliConfig{};
    errdefer cfg.deinit(allocator);

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "--help")) {
            cfg.show_help = true;
            return cfg;
        } else if (std.mem.eql(u8, arg, "--version")) {
            cfg.show_version = true;
            return cfg;
        } else if (std.mem.eql(u8, arg, "-h")) {
            cfg.emit_header = true;
        } else if (std.mem.eql(u8, arg, "-H")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.emit_header = true;
            cfg.header_out = args[i];
        } else if (std.mem.eql(u8, arg, "-u")) {
            cfg.emit_guids = true;
        } else if (std.mem.eql(u8, arg, "-U")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.emit_guids = true;
            cfg.guids_out = args[i];
        } else if (std.mem.eql(u8, arg, "-t")) {
            cfg.emit_typelib = true;
        } else if (std.mem.eql(u8, arg, "-T")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.emit_typelib = true;
            cfg.typelib_out = args[i];
        } else if (std.mem.eql(u8, arg, "-p")) {
            cfg.emit_proxy = true;
        } else if (std.mem.eql(u8, arg, "-P")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.emit_proxy = true;
            cfg.proxy_out = args[i];
        } else if (std.mem.eql(u8, arg, "-o")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            cfg.generic_out = args[i];
        } else if (std.mem.eql(u8, arg, "-I")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            try cfg.include_dirs.append(allocator, args[i]);
        } else if (std.mem.startsWith(u8, arg, "-I") and arg.len > 2) {
            try cfg.include_dirs.append(allocator, arg[2..]);
        } else if (std.mem.eql(u8, arg, "-D")) {
            i += 1;
            if (i >= args.len) return error.MissingOptionArgument;
            try cfg.defines.append(allocator, parseDefineArg(args[i]));
        } else if (std.mem.startsWith(u8, arg, "-D") and arg.len > 2) {
            try cfg.defines.append(allocator, parseDefineArg(arg[2..]));
        } else if (arg.len > 0 and arg[0] != '-') {
            cfg.in_path = arg;
        } else {
            return error.UnknownOption;
        }
    }

    // Apply -o override if a single output mode was selected or infer from extension
    if (cfg.generic_out) |out_p| {
        const mode_count: usize =
            @as(usize, @intFromBool(cfg.emit_header)) +
            @as(usize, @intFromBool(cfg.emit_guids)) +
            @as(usize, @intFromBool(cfg.emit_typelib)) +
            @as(usize, @intFromBool(cfg.emit_proxy));
        if (mode_count == 1) {
            if (cfg.emit_header and cfg.header_out == null) cfg.header_out = out_p;
            if (cfg.emit_guids and cfg.guids_out == null) cfg.guids_out = out_p;
            if (cfg.emit_typelib and cfg.typelib_out == null) cfg.typelib_out = out_p;
            if (cfg.emit_proxy and cfg.proxy_out == null) cfg.proxy_out = out_p;
        } else if (mode_count == 0) {
            if (std.mem.endsWith(u8, out_p, ".tlb")) {
                cfg.emit_typelib = true;
                cfg.typelib_out = out_p;
            } else if (std.mem.endsWith(u8, out_p, "_i.c")) {
                cfg.emit_guids = true;
                cfg.guids_out = out_p;
            } else if (std.mem.endsWith(u8, out_p, "_p.c")) {
                cfg.emit_proxy = true;
                cfg.proxy_out = out_p;
            } else {
                cfg.emit_header = true;
                cfg.header_out = out_p;
            }
        }
    }

    if (!cfg.emit_header and !cfg.emit_guids and !cfg.emit_typelib and !cfg.emit_proxy) {
        cfg.emit_header = true;
    }

    return cfg;
}

pub const CompileResult = struct {
    header: ?[]u8 = null,
    guids: ?[]u8 = null,
    proxy: ?[]u8 = null,
    typelib_bin: ?[]u8 = null,

    pub fn deinit(self: *CompileResult, allocator: std.mem.Allocator) void {
        if (self.header) |h| allocator.free(h);
        if (self.guids) |g| allocator.free(g);
        if (self.proxy) |p| allocator.free(p);
        if (self.typelib_bin) |t| allocator.free(t);
    }
};

pub const CompileOptions = struct {
    stem: []const u8 = "output",
    header_name: []const u8 = "output.h",
    emit_header: bool = true,
    emit_guids: bool = false,
    emit_proxy: bool = false,
    emit_typelib: bool = false,
    pp_opts: lexer.PreprocessOptions = .{},
};

/// End-to-end pure-Zig COM/MIDL compilation pipeline.
pub fn compileIdl(allocator: std.mem.Allocator, source: []const u8, opts: CompileOptions) !CompileResult {
    var unit = try parser.parseSource(allocator, source, opts.pp_opts);
    defer unit.deinit(allocator);

    var res = CompileResult{};
    errdefer res.deinit(allocator);

    if (opts.emit_header) {
        res.header = try header_gen.emitHeader(allocator, &unit, opts.header_name);
    }
    if (opts.emit_guids) {
        res.guids = try guid_gen.emitGuidSource(allocator, &unit);
    }
    if (opts.emit_proxy) {
        res.proxy = try guid_gen.emitProxyStubSource(allocator, &unit, opts.stem, opts.header_name);
    }
    if (opts.emit_typelib) {
        res.typelib_bin = try typelib.serializeTypeLib(allocator, &unit);
    }

    return res;
}

fn printHelp(fd: c_int) void {
    writeFd(fd,
        \\Usage: vodka-idl [OPTIONS] <input.idl>
        \\Vodka Pure-Zig COM/MIDL/TypeLib Compiler (.idl -> .h, _i.c, _p.c, .tlb).
        \\
        \\Options:
        \\  -h              Generate C/C++ COM header (<stem>.h)
        \\  -H <file.h>     Generate C/C++ COM header to <file.h>
        \\  -u              Generate IID/CLSID/LIBID definitions (<stem>_i.c)
        \\  -U <file_i.c>   Generate GUID definitions to <file_i.c>
        \\  -t              Generate binary MSFT TypeLib (<stem>.tlb)
        \\  -T <file.tlb>   Generate binary MSFT TypeLib to <file.tlb>
        \\  -p              Generate RPC proxy/stub source (<stem>_p.c)
        \\  -P <file_p.c>   Generate RPC proxy/stub source to <file_p.c>
        \\  -I <incdir>     Add preprocessor include directory
        \\  -D <macro[=v]>  Define preprocessor macro
        \\  -o <out>        Override output path
        \\  --help          Display this help message
        \\  --version       Display version information
        \\
    );
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const raw_args = init.minimal.args.vector;

    var arg_slices: std.ArrayList([]const u8) = .empty;
    defer arg_slices.deinit(allocator);
    for (raw_args[1..]) |a| {
        try arg_slices.append(allocator, std.mem.span(a));
    }

    var cfg = parseCliArgs(allocator, arg_slices.items) catch |err| {
        const msg = try std.fmt.allocPrint(allocator, "vodka-idl: argument error: {s}\n", .{@errorName(err)});
        defer allocator.free(msg);
        writeFd(2, msg);
        return 2;
    };
    defer cfg.deinit(allocator);

    if (cfg.show_help) {
        printHelp(1);
        return 0;
    }
    if (cfg.show_version) {
        writeFd(1, "vodka-idl 1.0.0 (Vodka COM/MIDL/TypeLib compiler)\n");
        return 0;
    }

    const in_path = cfg.in_path orelse {
        writeFd(2, "vodka-idl: missing input .idl file (use --help for usage)\n");
        return 1;
    };

    const source = readFileAlloc(allocator, in_path) catch {
        writeFd(2, "vodka-idl: failed to read input file\n");
        return 1;
    };
    defer allocator.free(source);

    const stem = stemWithoutExt(in_path);
    const hdr_path = if (cfg.header_out) |hp|
        try allocator.dupe(u8, hp)
    else
        try std.fmt.allocPrint(allocator, "{s}.h", .{stem});
    defer allocator.free(hdr_path);

    var result = compileIdl(allocator, source, .{
        .stem = stem,
        .header_name = basename(hdr_path),
        .emit_header = cfg.emit_header,
        .emit_guids = cfg.emit_guids,
        .emit_proxy = cfg.emit_proxy,
        .emit_typelib = cfg.emit_typelib,
        .pp_opts = .{
            .defines = cfg.defines.items,
            .include_dirs = cfg.include_dirs.items,
        },
    }) catch |err| {
        const msg = try std.fmt.allocPrint(allocator, "vodka-idl: compile error: {s}\n", .{@errorName(err)});
        defer allocator.free(msg);
        writeFd(2, msg);
        return 1;
    };
    defer result.deinit(allocator);

    if (result.header) |hdata| {
        writeFile(allocator, hdr_path, hdata) catch {
            writeFd(2, "vodka-idl: failed to write header file\n");
            return 1;
        };
    }
    if (result.guids) |gdata| {
        const gpath = if (cfg.guids_out) |gp|
            try allocator.dupe(u8, gp)
        else
            try std.fmt.allocPrint(allocator, "{s}_i.c", .{stem});
        defer allocator.free(gpath);
        writeFile(allocator, gpath, gdata) catch {
            writeFd(2, "vodka-idl: failed to write GUID source file\n");
            return 1;
        };
    }
    if (result.proxy) |pdata| {
        const ppath = if (cfg.proxy_out) |pp|
            try allocator.dupe(u8, pp)
        else
            try std.fmt.allocPrint(allocator, "{s}_p.c", .{stem});
        defer allocator.free(ppath);
        writeFile(allocator, ppath, pdata) catch {
            writeFd(2, "vodka-idl: failed to write proxy/stub source file\n");
            return 1;
        };
    }
    if (result.typelib_bin) |tdata| {
        const tpath = if (cfg.typelib_out) |tp|
            try allocator.dupe(u8, tp)
        else
            try std.fmt.allocPrint(allocator, "{s}.tlb", .{stem});
        defer allocator.free(tpath);
        writeFile(allocator, tpath, tdata) catch {
            writeFd(2, "vodka-idl: failed to write TypeLib file\n");
            return 1;
        };
    }

    return 0;
}

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(ast);
    std.testing.refAllDecls(lexer);
    std.testing.refAllDecls(parser);
    std.testing.refAllDecls(header_gen);
    std.testing.refAllDecls(guid_gen);
    std.testing.refAllDecls(typelib);
}

test "vodka-idl CLI parser handles all flags" {
    const allocator = std.testing.allocator;
    const argv = [_][]const u8{
        "-H", "out/foo.h",
        "-U", "out/foo_i.c",
        "-P", "out/foo_p.c",
        "-T", "out/foo.tlb",
        "-I", "include",
        "-DFOO=42",
        "foo.idl",
    };
    var cfg = try parseCliArgs(allocator, &argv);
    defer cfg.deinit(allocator);

    try std.testing.expect(cfg.emit_header);
    try std.testing.expectEqualStrings("out/foo.h", cfg.header_out.?);
    try std.testing.expect(cfg.emit_guids);
    try std.testing.expectEqualStrings("out/foo_i.c", cfg.guids_out.?);
    try std.testing.expect(cfg.emit_proxy);
    try std.testing.expectEqualStrings("out/foo_p.c", cfg.proxy_out.?);
    try std.testing.expect(cfg.emit_typelib);
    try std.testing.expectEqualStrings("out/foo.tlb", cfg.typelib_out.?);
    try std.testing.expectEqual(@as(usize, 1), cfg.include_dirs.items.len);
    try std.testing.expectEqualStrings("FOO", cfg.defines.items[0].name);
    try std.testing.expectEqualStrings("42", cfg.defines.items[0].value);
    try std.testing.expectEqualStrings("foo.idl", cfg.in_path.?);
}

test "vodka-idl end-to-end IDL -> .h + _i.c + _p.c + .tlb compilation" {
    const allocator = std.testing.allocator;
    const idl_source =
        \\#ifdef INCLUDE_EXTRA
        \\const long EXTRA_FLAG = 1;
        \\#endif
        \\import "oaidl.idl";
        \\cpp_quote("#define AUDIO_API_VERSION 2")
        \\
        \\typedef enum _AudioState {
        \\    AudioStopped = 0,
        \\    AudioPlaying = 1
        \\} AudioState;
        \\
        \\[
        \\    object,
        \\    dual,
        \\    oleautomation,
        \\    uuid(22222222-3333-4444-5555-666677778888),
        \\    pointer_default(unique)
        \\]
        \\interface IAudioEngine : IDispatch {
        \\    [propget, id(1)] HRESULT State([out, retval] AudioState *state);
        \\    [id(2)] HRESULT Play([in] BSTR uri, [in] long volume);
        \\};
        \\
        \\[
        \\    uuid(77777777-8888-9999-aaaa-bbbbccccdddd),
        \\    version(1.0),
        \\    helpstring("Vodka Audio TypeLib")
        \\]
        \\library AudioLib {
        \\    importlib("stdole2.tlb");
        \\    [uuid(10101010-2020-3030-4040-505060607070)]
        \\    coclass AudioEngine {
        \\        [default] interface IAudioEngine;
        \\    };
        \\};
    ;

    var res = try compileIdl(allocator, idl_source, .{
        .stem = "audio",
        .header_name = "audio.h",
        .emit_header = true,
        .emit_guids = true,
        .emit_proxy = true,
        .emit_typelib = true,
        .pp_opts = .{ .defines = &.{.{ .name = "INCLUDE_EXTRA", .value = "1" }} },
    });
    defer res.deinit(allocator);

    // Verify .h
    const hdr = res.header.?;
    try std.testing.expect(std.mem.indexOf(u8, hdr, "#include \"oaidl.h\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, hdr, "#define EXTRA_FLAG (1)") != null);
    try std.testing.expect(std.mem.indexOf(u8, hdr, "#define AUDIO_API_VERSION 2") != null);
    try std.testing.expect(std.mem.indexOf(u8, hdr, "IAudioEngine : public IDispatch") != null);
    try std.testing.expect(std.mem.indexOf(u8, hdr, "#define IAudioEngine_GetIDsOfNames(") != null);
    try std.testing.expect(std.mem.indexOf(u8, hdr, "#define IAudioEngine_Play(This, uri, volume)") != null);

    // Verify _i.c
    const guids = res.guids.?;
    try std.testing.expect(std.mem.indexOf(u8, guids, "IID_IAudioEngine") != null);
    try std.testing.expect(std.mem.indexOf(u8, guids, "LIBID_AudioLib") != null);
    try std.testing.expect(std.mem.indexOf(u8, guids, "CLSID_AudioEngine") != null);

    // Verify _p.c (IDispatch = 7 methods + 2 own = 9 total)
    const proxy = res.proxy.?;
    try std.testing.expect(std.mem.indexOf(u8, proxy, "CINTERFACE_PROXY_VTABLE(9) _IAudioEngineProxyVtbl") != null);
    try std.testing.expect(std.mem.indexOf(u8, proxy, "audio_ProxyFileInfo") != null);

    // Verify .tlb round-trip
    var parsed_tlb = try typelib.parseTypeLib(allocator, res.typelib_bin.?);
    defer parsed_tlb.deinit(allocator);
    try std.testing.expectEqualStrings("AudioLib", parsed_tlb.name);
    try std.testing.expectEqualStrings("Vodka Audio TypeLib", parsed_tlb.helpstring.?);
    try std.testing.expectEqual(@as(usize, 3), parsed_tlb.typeinfos.len); // AudioState, IAudioEngine, AudioEngine
}
