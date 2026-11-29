// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 mofcomp.exe — WMI Managed Object Format (.mof) compiler.
// Parses #pragma namespace(...), class <Name>, and instance of <Name> blocks,
// validates balanced braces/brackets/strings/comments, and checks or compiles MOF files.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const Mode = enum {
    default,
    forceupdate,
    createonly,
    updateonly,
    safeupdate,
};

const ParseStats = struct {
    namespace_buf: [256]u8 = @splat(0),
    namespace_len: usize = 0,
    classes: u32 = 0,
    instances: u32 = 0,
    pragmas: u32 = 0,
    autorecover: bool = false,
    err_line: u32 = 0,
    err_msg: []const u8 = "",

    fn setNamespace(self: *ParseStats, ns: []const u8) void {
        var out_len: usize = 0;
        var idx: usize = 0;
        while (idx < ns.len and out_len < self.namespace_buf.len) : (idx += 1) {
            if (ns[idx] == '\\' and idx + 1 < ns.len and ns[idx + 1] == '\\') {
                self.namespace_buf[out_len] = '\\';
                out_len += 1;
                idx += 1;
            } else {
                self.namespace_buf[out_len] = ns[idx];
                out_len += 1;
            }
        }
        self.namespace_len = out_len;
    }

    fn getNamespace(self: *const ParseStats) []const u8 {
        return self.namespace_buf[0..self.namespace_len];
    }
};

fn isIdentStart(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or c == '_';
}

fn isIdentChar(c: u8) bool {
    return isIdentStart(c) or (c >= '0' and c <= '9') or c == '$';
}

fn skipWsAndComments(src: []const u8, pos: *usize, line: *u32, stats: *ParseStats) bool {
    while (pos.* < src.len) {
        const c = src[pos.*];
        if (c == ' ' or c == '\t' or c == '\r') {
            pos.* += 1;
        } else if (c == '\n') {
            pos.* += 1;
            line.* += 1;
        } else if (c == '/' and pos.* + 1 < src.len and src[pos.* + 1] == '/') {
            pos.* += 2;
            while (pos.* < src.len and src[pos.*] != '\n') : (pos.* += 1) {}
        } else if (c == '/' and pos.* + 1 < src.len and src[pos.* + 1] == '*') {
            const start_line = line.*;
            pos.* += 2;
            var closed = false;
            while (pos.* + 1 < src.len) {
                if (src[pos.*] == '\n') line.* += 1;
                if (src[pos.*] == '*' and src[pos.* + 1] == '/') {
                    pos.* += 2;
                    closed = true;
                    break;
                }
                pos.* += 1;
            }
            if (!closed) {
                stats.err_line = start_line;
                stats.err_msg = "unterminated block comment";
                return false;
            }
        } else {
            break;
        }
    }
    return true;
}

fn readIdent(src: []const u8, pos: *usize) []const u8 {
    const start = pos.*;
    if (pos.* < src.len and isIdentStart(src[pos.*])) {
        pos.* += 1;
        while (pos.* < src.len and isIdentChar(src[pos.*])) : (pos.* += 1) {}
    }
    return src[start..pos.*];
}

fn readStringLiteral(src: []const u8, pos: *usize, line: *u32, stats: *ParseStats) ?[]const u8 {
    if (pos.* >= src.len or src[pos.*] != '"') return null;
    const start_line = line.*;
    pos.* += 1;
    const start = pos.*;
    while (pos.* < src.len) {
        const c = src[pos.*];
        if (c == '\\' and pos.* + 1 < src.len) {
            pos.* += 2;
            continue;
        }
        if (c == '\n') {
            stats.err_line = start_line;
            stats.err_msg = "unterminated string literal";
            return null;
        }
        if (c == '"') {
            const slice = src[start..pos.*];
            pos.* += 1;
            return slice;
        }
        pos.* += 1;
    }
    stats.err_line = start_line;
    stats.err_msg = "unterminated string literal at EOF";
    return null;
}

fn parsePragma(src: []const u8, pos: *usize, line: *u32, stats: *ParseStats) bool {
    // Current char is '#'
    pos.* += 1;
    while (pos.* < src.len and (src[pos.*] == ' ' or src[pos.*] == '\t')) : (pos.* += 1) {}
    const kw = readIdent(src, pos);
    if (!rt.eqlIgnoreCase(kw, "pragma")) {
        // Skip other preprocessor line
        while (pos.* < src.len and src[pos.*] != '\n') : (pos.* += 1) {}
        return true;
    }
    stats.pragmas += 1;
    while (pos.* < src.len and (src[pos.*] == ' ' or src[pos.*] == '\t')) : (pos.* += 1) {}
    const directive = readIdent(src, pos);
    if (rt.eqlIgnoreCase(directive, "autorecover")) {
        stats.autorecover = true;
    } else if (rt.eqlIgnoreCase(directive, "namespace")) {
        while (pos.* < src.len and (src[pos.*] == ' ' or src[pos.*] == '\t')) : (pos.* += 1) {}
        if (pos.* >= src.len or src[pos.*] != '(') {
            stats.err_line = line.*;
            stats.err_msg = "expected '(' after #pragma namespace";
            return false;
        }
        pos.* += 1;
        while (pos.* < src.len and (src[pos.*] == ' ' or src[pos.*] == '\t')) : (pos.* += 1) {}
        const ns = readStringLiteral(src, pos, line, stats) orelse {
            if (stats.err_msg.len == 0) {
                stats.err_line = line.*;
                stats.err_msg = "expected quoted namespace string in #pragma namespace";
            }
            return false;
        };
        while (pos.* < src.len and (src[pos.*] == ' ' or src[pos.*] == '\t')) : (pos.* += 1) {}
        if (pos.* >= src.len or src[pos.*] != ')') {
            stats.err_line = line.*;
            stats.err_msg = "expected ')' closing #pragma namespace";
            return false;
        }
        pos.* += 1;
        stats.setNamespace(ns);
    }
    while (pos.* < src.len and src[pos.*] != '\n') : (pos.* += 1) {}
    return true;
}

fn skipBalancedBlock(src: []const u8, pos: *usize, line: *u32, open_ch: u8, close_ch: u8, stats: *ParseStats) bool {
    if (pos.* >= src.len or src[pos.*] != open_ch) {
        stats.err_line = line.*;
        stats.err_msg = "expected opening delimiter";
        return false;
    }
    const start_line = line.*;
    var depth: i32 = 0;
    while (pos.* < src.len) {
        if (!skipWsAndComments(src, pos, line, stats)) return false;
        if (pos.* >= src.len) break;
        const c = src[pos.*];
        if (c == '"') {
            if (readStringLiteral(src, pos, line, stats) == null) return false;
            continue;
        }
        if (c == '\'') {
            pos.* += 1;
            if (pos.* < src.len and src[pos.*] == '\\') pos.* += 1;
            if (pos.* < src.len) pos.* += 1;
            if (pos.* >= src.len or src[pos.*] != '\'') {
                stats.err_line = line.*;
                stats.err_msg = "unterminated character literal";
                return false;
            }
            pos.* += 1;
            continue;
        }
        if (c == open_ch) {
            depth += 1;
            pos.* += 1;
        } else if (c == close_ch) {
            depth -= 1;
            pos.* += 1;
            if (depth == 0) return true;
        } else {
            pos.* += 1;
        }
    }
    stats.err_line = start_line;
    stats.err_msg = if (open_ch == '{') "unbalanced '{' — missing closing '}'" else "unbalanced '[' — missing closing ']'";
    return false;
}

fn parseMof(src: []const u8, stats: *ParseStats) bool {
    var pos: usize = 0;
    var line: u32 = 1;

    // Skip UTF-8 BOM if present
    if (src.len >= 3 and src[0] == 0xEF and src[1] == 0xBB and src[2] == 0xBF) {
        pos = 3;
    }

    while (pos < src.len) {
        if (!skipWsAndComments(src, &pos, &line, stats)) return false;
        if (pos >= src.len) break;

        const c = src[pos];
        if (c == '#') {
            if (!parsePragma(src, &pos, &line, stats)) return false;
            continue;
        }
        if (c == '[') {
            // Qualifier list preceding class, instance, or qualifier declaration
            if (!skipBalancedBlock(src, &pos, &line, '[', ']', stats)) return false;
            continue;
        }
        if (c == '}') {
            stats.err_line = line;
            stats.err_msg = "unexpected '}' without matching '{'";
            return false;
        }
        if (c == ';') {
            pos += 1;
            continue;
        }

        const kw = readIdent(src, &pos);
        if (kw.len == 0) {
            stats.err_line = line;
            stats.err_msg = "unexpected token at top level";
            return false;
        }

        if (rt.eqlIgnoreCase(kw, "class")) {
            if (!skipWsAndComments(src, &pos, &line, stats)) return false;
            const cls_name = readIdent(src, &pos);
            if (cls_name.len == 0) {
                stats.err_line = line;
                stats.err_msg = "expected class identifier after 'class'";
                return false;
            }
            if (!skipWsAndComments(src, &pos, &line, stats)) return false;
            // Optional ': BaseClass'
            if (pos < src.len and src[pos] == ':') {
                pos += 1;
                if (!skipWsAndComments(src, &pos, &line, stats)) return false;
                const base_name = readIdent(src, &pos);
                if (base_name.len == 0) {
                    stats.err_line = line;
                    stats.err_msg = "expected base class identifier after ':'";
                    return false;
                }
                if (!skipWsAndComments(src, &pos, &line, stats)) return false;
            }
            if (pos >= src.len or src[pos] != '{') {
                stats.err_line = line;
                stats.err_msg = "expected '{' for class body";
                return false;
            }
            if (!skipBalancedBlock(src, &pos, &line, '{', '}', stats)) return false;
            if (!skipWsAndComments(src, &pos, &line, stats)) return false;
            if (pos >= src.len or src[pos] != ';') {
                stats.err_line = line;
                stats.err_msg = "expected ';' after class declaration";
                return false;
            }
            pos += 1;
            stats.classes += 1;
        } else if (rt.eqlIgnoreCase(kw, "instance")) {
            if (!skipWsAndComments(src, &pos, &line, stats)) return false;
            const of_kw = readIdent(src, &pos);
            if (!rt.eqlIgnoreCase(of_kw, "of")) {
                stats.err_line = line;
                stats.err_msg = "expected 'of' after 'instance'";
                return false;
            }
            if (!skipWsAndComments(src, &pos, &line, stats)) return false;
            const cls_name = readIdent(src, &pos);
            if (cls_name.len == 0) {
                stats.err_line = line;
                stats.err_msg = "expected class name after 'instance of'";
                return false;
            }
            if (!skipWsAndComments(src, &pos, &line, stats)) return false;
            // Optional 'as $Alias'
            if (pos + 2 <= src.len and rt.startsWithIgnoreCase(src[pos..], "as")) {
                const save = pos;
                const as_kw = readIdent(src, &pos);
                if (rt.eqlIgnoreCase(as_kw, "as")) {
                    if (!skipWsAndComments(src, &pos, &line, stats)) return false;
                    if (pos < src.len and src[pos] == '$') {
                        pos += 1;
                        _ = readIdent(src, &pos);
                    }
                    if (!skipWsAndComments(src, &pos, &line, stats)) return false;
                } else {
                    pos = save;
                }
            }
            if (pos >= src.len or src[pos] != '{') {
                stats.err_line = line;
                stats.err_msg = "expected '{' for instance body";
                return false;
            }
            if (!skipBalancedBlock(src, &pos, &line, '{', '}', stats)) return false;
            if (!skipWsAndComments(src, &pos, &line, stats)) return false;
            if (pos >= src.len or src[pos] != ';') {
                stats.err_line = line;
                stats.err_msg = "expected ';' after instance declaration";
                return false;
            }
            pos += 1;
            stats.instances += 1;
        } else if (rt.eqlIgnoreCase(kw, "qualifier")) {
            // Skip qualifier declaration up to terminating ';'
            while (pos < src.len and src[pos] != ';') {
                if (src[pos] == '\n') line += 1;
                pos += 1;
            }
            if (pos < src.len) pos += 1;
        } else {
            stats.err_line = line;
            stats.err_msg = "unrecognized top-level keyword (expected class, instance, or #pragma)";
            return false;
        }
    }
    return true;
}

fn printUsage() void {
    rt.println("Microsoft (R) MOF Compiler Version 10.0 (Vodka From-Scratch)");
    rt.println("Usage: mofcomp [options] <mof-file>");
    rt.println("");
    rt.println("Options:");
    rt.println("  -check                Syntax check only; do not update repository");
    rt.println("  -N:<namespace>        Load into specified WMI namespace (default: root\\cimv2)");
    rt.println("  -class:forceupdate    Force update of existing classes");
    rt.println("  -class:createonly     Create classes only; fail if existing");
    rt.println("  -class:updateonly     Update existing classes only");
    rt.println("  -class:safeupdate     Update classes without data loss");
    rt.println("  -autorecover          Add MOF file to WMI autorecover list");
    rt.println("  -B:<filename>         Write binary MOF summary to <filename>");
    rt.println("  /?                    Display this help message");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var it = rt.ArgIter.initFromCmdLine();
    var check_only = false;
    var autorecover = false;
    var class_mode = Mode.default;
    var cli_namespace: ?[]const u8 = null;
    var bin_out: ?[]const u8 = null;
    var input_path: ?[]const u8 = null;

    while (it.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "/?") or rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "-check") or rt.eqlIgnoreCase(arg, "/check")) {
            check_only = true;
        } else if (rt.eqlIgnoreCase(arg, "-autorecover") or rt.eqlIgnoreCase(arg, "/autorecover")) {
            autorecover = true;
        } else if (rt.startsWithIgnoreCase(arg, "-N:") or rt.startsWithIgnoreCase(arg, "/N:")) {
            cli_namespace = arg[3..];
        } else if (rt.startsWithIgnoreCase(arg, "-B:") or rt.startsWithIgnoreCase(arg, "/B:")) {
            bin_out = arg[3..];
        } else if (rt.eqlIgnoreCase(arg, "-class:forceupdate") or rt.eqlIgnoreCase(arg, "/class:forceupdate")) {
            class_mode = .forceupdate;
        } else if (rt.eqlIgnoreCase(arg, "-class:createonly") or rt.eqlIgnoreCase(arg, "/class:createonly")) {
            class_mode = .createonly;
        } else if (rt.eqlIgnoreCase(arg, "-class:updateonly") or rt.eqlIgnoreCase(arg, "/class:updateonly")) {
            class_mode = .updateonly;
        } else if (rt.eqlIgnoreCase(arg, "-class:safeupdate") or rt.eqlIgnoreCase(arg, "/class:safeupdate")) {
            class_mode = .safeupdate;
        } else if (rt.startsWithIgnoreCase(arg, "-instance:") or rt.startsWithIgnoreCase(arg, "/instance:")) {
            // Accepted for compatibility
        } else if (arg.len > 0 and arg[0] != '-' and arg[0] != '/') {
            input_path = arg;
        }
    }

    const path = input_path orelse {
        printUsage();
        rt.ExitProcess(1);
    };

    var file_buf: [262144]u8 = undefined;
    const data = rt.readFileInto(path, &file_buf) orelse {
        rt.eprint("mofcomp: cannot open input file: ");
        rt.eprintln(path);
        rt.ExitProcess(1);
    };

    var stats = ParseStats{};
    stats.setNamespace(cli_namespace orelse "root\\cimv2");
    stats.autorecover = autorecover;

    rt.print("Parsing MOF file: ");
    rt.println(path);

    if (!parseMof(data, &stats)) {
        rt.eprint("An error occurred while parsing ");
        rt.eprint(path);
        rt.eprint(" near line ");
        var lbuf: [16]u8 = undefined;
        const ls = std.fmt.bufPrint(&lbuf, "{d}", .{stats.err_line}) catch "?";
        rt.eprint(ls);
        rt.eprint(": ");
        rt.eprintln(stats.err_msg);
        rt.ExitProcess(1);
    }

    rt.println("MOF file has been successfully parsed");
    rt.print("  Namespace : ");
    rt.println(stats.getNamespace());
    rt.print("  Classes   : ");
    rt.printU64(stats.classes);
    rt.println("");
    rt.print("  Instances : ");
    rt.printU64(stats.instances);
    rt.println("");
    rt.print("  Pragmas   : ");
    rt.printU64(stats.pragmas);
    rt.println("");

    if (check_only) {
        rt.println("Syntax check succeeded (-check specified; repository not modified).");
        rt.ExitProcess(0);
    }

    if (bin_out) |out_file| {
        var hdr: [64]u8 = @splat(0);
        // Binary MOF marker + metadata counts
        std.mem.writeInt(u32, hdr[0..4], 0x464F4D42, .little); // "BMOF"
        std.mem.writeInt(u32, hdr[4..8], 1, .little);
        std.mem.writeInt(u32, hdr[8..12], stats.classes, .little);
        std.mem.writeInt(u32, hdr[12..16], stats.instances, .little);
        const nlen = @min(stats.namespace_len, 47);
        @memcpy(hdr[16 .. 16 + nlen], stats.namespace_buf[0..nlen]);
        if (!rt.writeFileFrom(out_file, &hdr)) {
            rt.eprint("mofcomp: failed to write binary output: ");
            rt.eprintln(out_file);
            rt.ExitProcess(1);
        }
        rt.print("Binary MOF written to ");
        rt.println(out_file);
    } else {
        const mode_str = switch (class_mode) {
            .default => "default",
            .forceupdate => "forceupdate",
            .createonly => "createonly",
            .updateonly => "updateonly",
            .safeupdate => "safeupdate",
        };
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, "Software\\Microsoft\\Wbem\\CIMOM", "LastCompiledNamespace", stats.getNamespace());
        _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, "Software\\Microsoft\\Wbem\\CIMOM", "LastClassMode", mode_str);
        if (stats.autorecover) {
            _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, "Software\\Microsoft\\Wbem\\CIMOM", "AutorecoverMofs", path);
        }
        rt.println("Storing data in the repository...");
    }

    rt.println("Done!");
    rt.ExitProcess(0);
}
