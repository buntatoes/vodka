// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Windows Resource Compiler (`vodka-rc`) - Preprocessor.
// Supports #define (object-like and function-like), #undef, #include with -I paths,
// #ifdef/#ifndef/#if/#elif/#else/#endif with full constant integer expression evaluator,
// #pragma code_page(...), C/C++ comment stripping, and backslash line continuations.

const std = @import("std");

const O_RDONLY: c_int = 0;
extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;

pub const DefineInit = struct {
    name: []const u8,
    value: []const u8 = "1",
};

pub const VirtualFile = struct {
    path: []const u8,
    content: []const u8,
};

pub const PreprocOptions = struct {
    include_paths: []const []const u8 = &.{},
    defines: []const DefineInit = &.{},
    undefs: []const []const u8 = &.{},
    current_dir: ?[]const u8 = null,
    virtual_files: []const VirtualFile = &.{},
    max_include_depth: usize = 32,
};

pub const PreprocResult = struct {
    output: []u8,
    code_page: u32 = 65001,

    pub fn deinit(self: *PreprocResult, allocator: std.mem.Allocator) void {
        allocator.free(self.output);
        self.* = undefined;
    }
};

const Macro = struct {
    name: []u8,
    params: ?[][]u8, // null => object-like macro, non-null => function-like macro
    body: []u8,

    fn deinit(self: *Macro, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        if (self.params) |ps| {
            for (ps) |p| allocator.free(p);
            allocator.free(ps);
        }
        allocator.free(self.body);
    }
};

const CondFrame = struct {
    parent_active: bool,
    branch_taken: bool,
    currently_active: bool,
    saw_else: bool,
};

pub const PreprocError = error{
    OutOfMemory,
    IncludeDepthExceeded,
    IncludeNotFound,
    UnterminatedConditional,
    UnexpectedElse,
    UnexpectedElif,
    UnexpectedEndif,
    InvalidDirective,
    InvalidExpression,
    DivisionByZero,
    UnterminatedMacroArgs,
};

const Preprocessor = struct {
    allocator: std.mem.Allocator,
    options: PreprocOptions,
    macros: std.StringHashMap(Macro),
    cond_stack: std.ArrayList(CondFrame),
    out: std.ArrayList(u8),
    code_page: u32 = 65001,
    include_depth: usize = 0,

    fn init(allocator: std.mem.Allocator, options: PreprocOptions) !Preprocessor {
        var pp = Preprocessor{
            .allocator = allocator,
            .options = options,
            .macros = std.StringHashMap(Macro).init(allocator),
            .cond_stack = .empty,
            .out = .empty,
            .code_page = 65001,
            .include_depth = 0,
        };
        errdefer pp.deinit();

        // Standard Win32 RC predefine.
        try pp.defineObject("RC_INVOKED", "1");

        for (options.defines) |d| {
            try pp.defineObject(d.name, d.value);
        }
        for (options.undefs) |u| {
            pp.undefMacro(u);
        }
        return pp;
    }

    fn deinit(self: *Preprocessor) void {
        var it = self.macros.iterator();
        while (it.next()) |entry| {
            entry.value_ptr.deinit(self.allocator);
        }
        self.macros.deinit();
        self.cond_stack.deinit(self.allocator);
        self.out.deinit(self.allocator);
    }

    fn isActive(self: *const Preprocessor) bool {
        if (self.cond_stack.items.len == 0) return true;
        return self.cond_stack.items[self.cond_stack.items.len - 1].currently_active;
    }

    fn defineObject(self: *Preprocessor, name: []const u8, body: []const u8) !void {
        self.undefMacro(name);
        const owned_name = try self.allocator.dupe(u8, name);
        errdefer self.allocator.free(owned_name);
        const owned_body = try self.allocator.dupe(u8, body);
        errdefer self.allocator.free(owned_body);
        try self.macros.put(owned_name, .{
            .name = owned_name,
            .params = null,
            .body = owned_body,
        });
    }

    fn defineFunc(self: *Preprocessor, name: []const u8, params: [][]u8, body: []const u8) !void {
        self.undefMacro(name);
        const owned_name = try self.allocator.dupe(u8, name);
        errdefer self.allocator.free(owned_name);
        const owned_body = try self.allocator.dupe(u8, body);
        errdefer self.allocator.free(owned_body);
        try self.macros.put(owned_name, .{
            .name = owned_name,
            .params = params,
            .body = owned_body,
        });
    }

    fn undefMacro(self: *Preprocessor, name: []const u8) void {
        if (self.macros.fetchRemove(name)) |kv| {
            var m = kv.value;
            m.deinit(self.allocator);
        }
    }

    fn processBuffer(self: *Preprocessor, source: []const u8, current_dir: ?[]const u8) PreprocError!void {
        const cleaned = try stripCommentsAndContinuations(self.allocator, source);
        defer self.allocator.free(cleaned);

        var line_start: usize = 0;
        while (line_start <= cleaned.len) {
            const nl = std.mem.indexOfScalarPos(u8, cleaned, line_start, '\n');
            const line_end = nl orelse cleaned.len;
            const raw_line = cleaned[line_start..line_end];
            const trimmed = std.mem.trim(u8, raw_line, " \t\r");

            if (trimmed.len > 0 and trimmed[0] == '#') {
                try self.processDirective(trimmed[1..], current_dir);
                try self.out.append(self.allocator, '\n');
            } else if (self.isActive()) {
                if (trimmed.len > 0) {
                    var active_set = std.StringHashMap(void).init(self.allocator);
                    defer active_set.deinit();
                    const expanded = try self.expandLine(raw_line, &active_set, false);
                    defer self.allocator.free(expanded);
                    try self.out.appendSlice(self.allocator, expanded);
                }
                if (nl != null) {
                    try self.out.append(self.allocator, '\n');
                }
            } else {
                if (nl != null) {
                    try self.out.append(self.allocator, '\n');
                }
            }

            if (nl == null) break;
            line_start = line_end + 1;
        }
    }

    fn processDirective(self: *Preprocessor, rest_in: []const u8, current_dir: ?[]const u8) PreprocError!void {
        const rest = std.mem.trimStart(u8, rest_in, " \t");
        if (rest.len == 0) return;

        var end_kw: usize = 0;
        while (end_kw < rest.len and isIdentCont(rest[end_kw])) : (end_kw += 1) {}
        const kw = rest[0..end_kw];
        const args = std.mem.trim(u8, rest[end_kw..], " \t\r");

        // Conditional directives are processed even in inactive branches.
        if (std.mem.eql(u8, kw, "ifdef")) {
            const parent = self.isActive();
            const sym = firstIdent(args);
            const cond = parent and (sym.len > 0 and self.macros.contains(sym));
            try self.cond_stack.append(self.allocator, .{
                .parent_active = parent,
                .branch_taken = cond,
                .currently_active = cond,
                .saw_else = false,
            });
            return;
        }
        if (std.mem.eql(u8, kw, "ifndef")) {
            const parent = self.isActive();
            const sym = firstIdent(args);
            const cond = parent and (sym.len > 0 and !self.macros.contains(sym));
            try self.cond_stack.append(self.allocator, .{
                .parent_active = parent,
                .branch_taken = cond,
                .currently_active = cond,
                .saw_else = false,
            });
            return;
        }
        if (std.mem.eql(u8, kw, "if")) {
            const parent = self.isActive();
            const cond = if (parent) (try self.evalIfExpr(args)) != 0 else false;
            try self.cond_stack.append(self.allocator, .{
                .parent_active = parent,
                .branch_taken = cond,
                .currently_active = cond,
                .saw_else = false,
            });
            return;
        }
        if (std.mem.eql(u8, kw, "elif")) {
            if (self.cond_stack.items.len == 0) return error.UnexpectedElif;
            const top = &self.cond_stack.items[self.cond_stack.items.len - 1];
            if (top.saw_else) return error.UnexpectedElif;
            if (!top.parent_active or top.branch_taken) {
                top.currently_active = false;
            } else {
                const cond = (try self.evalIfExpr(args)) != 0;
                top.currently_active = cond;
                if (cond) top.branch_taken = true;
            }
            return;
        }
        if (std.mem.eql(u8, kw, "else")) {
            if (self.cond_stack.items.len == 0) return error.UnexpectedElse;
            const top = &self.cond_stack.items[self.cond_stack.items.len - 1];
            if (top.saw_else) return error.UnexpectedElse;
            top.saw_else = true;
            top.currently_active = top.parent_active and !top.branch_taken;
            if (top.currently_active) top.branch_taken = true;
            return;
        }
        if (std.mem.eql(u8, kw, "endif")) {
            if (self.cond_stack.items.len == 0) return error.UnexpectedEndif;
            _ = self.cond_stack.pop();
            return;
        }

        if (!self.isActive()) return;

        if (std.mem.eql(u8, kw, "define")) {
            try self.handleDefine(args);
        } else if (std.mem.eql(u8, kw, "undef")) {
            const sym = firstIdent(args);
            if (sym.len > 0) self.undefMacro(sym);
        } else if (std.mem.eql(u8, kw, "include")) {
            try self.handleInclude(args, current_dir);
        } else if (std.mem.eql(u8, kw, "pragma")) {
            self.handlePragma(args);
        } else if (std.mem.eql(u8, kw, "line")) {
            // Ignored cleanly.
        }
    }

    fn handleDefine(self: *Preprocessor, args: []const u8) PreprocError!void {
        if (args.len == 0 or !isIdentStart(args[0])) return error.InvalidDirective;
        var i: usize = 0;
        while (i < args.len and isIdentCont(args[i])) : (i += 1) {}
        const name = args[0..i];

        if (i < args.len and args[i] == '(') {
            // Function-like macro: no whitespace between name and '('
            i += 1;
            var param_list: std.ArrayList([]u8) = .empty;
            errdefer {
                for (param_list.items) |p| self.allocator.free(p);
                param_list.deinit(self.allocator);
            }
            while (i < args.len) {
                while (i < args.len and (args[i] == ' ' or args[i] == '\t')) : (i += 1) {}
                if (i < args.len and args[i] == ')') {
                    i += 1;
                    break;
                }
                const pstart = i;
                while (i < args.len and (isIdentCont(args[i]) or args[i] == '.')) : (i += 1) {}
                if (i == pstart) return error.InvalidDirective;
                const pname = try self.allocator.dupe(u8, args[pstart..i]);
                try param_list.append(self.allocator, pname);
                while (i < args.len and (args[i] == ' ' or args[i] == '\t')) : (i += 1) {}
                if (i < args.len and args[i] == ',') {
                    i += 1;
                } else if (i < args.len and args[i] == ')') {
                    i += 1;
                    break;
                } else {
                    return error.InvalidDirective;
                }
            }
            const body = std.mem.trim(u8, args[i..], " \t\r");
            const owned_params = try param_list.toOwnedSlice(self.allocator);
            try self.defineFunc(name, owned_params, body);
        } else {
            const body = std.mem.trim(u8, args[i..], " \t\r");
            try self.defineObject(name, body);
        }
    }

    fn handleInclude(self: *Preprocessor, raw_args: []const u8, current_dir: ?[]const u8) PreprocError!void {
        if (self.include_depth >= self.options.max_include_depth) return error.IncludeDepthExceeded;

        // Expand macros in #include argument if not starting with " or <
        var owned_expanded: ?[]u8 = null;
        defer if (owned_expanded) |buf| self.allocator.free(buf);
        const args = if (raw_args.len > 0 and (raw_args[0] == '"' or raw_args[0] == '<'))
            raw_args
        else blk: {
            var active_set = std.StringHashMap(void).init(self.allocator);
            defer active_set.deinit();
            owned_expanded = try self.expandLine(raw_args, &active_set, false);
            break :blk std.mem.trim(u8, owned_expanded.?, " \t\r");
        };

        if (args.len < 2) return error.InvalidDirective;
        const is_angled = args[0] == '<';
        const close_ch: u8 = if (is_angled) '>' else '"';
        if (args[0] != '"' and args[0] != '<') return error.InvalidDirective;
        const end_idx = std.mem.indexOfScalarPos(u8, args, 1, close_ch) orelse return error.InvalidDirective;
        const inc_name = args[1..end_idx];

        const loaded = try self.loadIncludeFile(inc_name, is_angled, current_dir);
        defer self.allocator.free(loaded.content);
        defer if (loaded.dir) |d| self.allocator.free(d);

        self.include_depth += 1;
        defer self.include_depth -= 1;

        try self.processBuffer(loaded.content, loaded.dir orelse current_dir);
    }

    const LoadedFile = struct {
        content: []u8,
        dir: ?[]u8,
    };

    fn loadIncludeFile(self: *Preprocessor, inc_name: []const u8, is_angled: bool, current_dir: ?[]const u8) PreprocError!LoadedFile {
        // 1. Check virtual files first (exact match or joined with current_dir / include_paths).
        for (self.options.virtual_files) |vf| {
            if (std.mem.eql(u8, vf.path, inc_name)) {
                return .{
                    .content = try self.allocator.dupe(u8, vf.content),
                    .dir = try dirNameAlloc(self.allocator, vf.path),
                };
            }
        }
        if (current_dir) |cd| {
            const candidate = try joinPath(self.allocator, cd, inc_name);
            defer self.allocator.free(candidate);
            for (self.options.virtual_files) |vf| {
                if (std.mem.eql(u8, vf.path, candidate)) {
                    return .{
                        .content = try self.allocator.dupe(u8, vf.content),
                        .dir = try dirNameAlloc(self.allocator, vf.path),
                    };
                }
            }
        }
        for (self.options.include_paths) |ip| {
            const candidate = try joinPath(self.allocator, ip, inc_name);
            defer self.allocator.free(candidate);
            for (self.options.virtual_files) |vf| {
                if (std.mem.eql(u8, vf.path, candidate)) {
                    return .{
                        .content = try self.allocator.dupe(u8, vf.content),
                        .dir = try dirNameAlloc(self.allocator, vf.path),
                    };
                }
            }
        }

        // 2. Real filesystem search.
        // For "..." search current_dir first, then include_paths; for <...> search include_paths first.
        if (!is_angled) {
            if (current_dir) |cd| {
                const candidate = try joinPath(self.allocator, cd, inc_name);
                defer self.allocator.free(candidate);
                if (try readFileOptional(self.allocator, candidate)) |content| {
                    return .{
                        .content = content,
                        .dir = try dirNameAlloc(self.allocator, candidate),
                    };
                }
            }
        }

        for (self.options.include_paths) |ip| {
            const candidate = try joinPath(self.allocator, ip, inc_name);
            defer self.allocator.free(candidate);
            if (try readFileOptional(self.allocator, candidate)) |content| {
                return .{
                    .content = content,
                    .dir = try dirNameAlloc(self.allocator, candidate),
                };
            }
        }

        if (is_angled) {
            if (current_dir) |cd| {
                const candidate = try joinPath(self.allocator, cd, inc_name);
                defer self.allocator.free(candidate);
                if (try readFileOptional(self.allocator, candidate)) |content| {
                    return .{
                        .content = content,
                        .dir = try dirNameAlloc(self.allocator, candidate),
                    };
                }
            }
        }

        // Direct path fallback.
        if (try readFileOptional(self.allocator, inc_name)) |content| {
            return .{
                .content = content,
                .dir = try dirNameAlloc(self.allocator, inc_name),
            };
        }

        return error.IncludeNotFound;
    }

    fn handlePragma(self: *Preprocessor, args: []const u8) void {
        const trimmed = std.mem.trim(u8, args, " \t\r");
        if (std.mem.startsWith(u8, trimmed, "code_page")) {
            const after = std.mem.trimStart(u8, trimmed["code_page".len..], " \t");
            if (after.len >= 2 and after[0] == '(') {
                if (std.mem.indexOfScalar(u8, after, ')')) |close_idx| {
                    const inner = std.mem.trim(u8, after[1..close_idx], " \t");
                    if (std.ascii.eqlIgnoreCase(inner, "default")) {
                        self.code_page = 1252;
                    } else if (std.fmt.parseInt(u32, inner, 0)) |cp| {
                        self.code_page = cp;
                    } else |_| {}
                }
            }
        }
    }

    fn expandLine(
        self: *Preprocessor,
        input: []const u8,
        active: *std.StringHashMap(void),
        for_if_expr: bool,
    ) PreprocError![]u8 {
        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(self.allocator);

        var i: usize = 0;
        while (i < input.len) {
            const ch = input[i];

            // Preserve string and character literals without macro expansion.
            if (ch == '"' or ch == '\'') {
                const quote = ch;
                const start = i;
                i += 1;
                while (i < input.len) {
                    if (input[i] == '\\' and i + 1 < input.len) {
                        i += 2;
                    } else if (input[i] == quote) {
                        i += 1;
                        break;
                    } else {
                        i += 1;
                    }
                }
                try out.appendSlice(self.allocator, input[start..i]);
                continue;
            }

            // Wide string literal L"..."
            if (ch == 'L' and i + 1 < input.len and input[i + 1] == '"') {
                const start = i;
                i += 2;
                while (i < input.len) {
                    if (input[i] == '\\' and i + 1 < input.len) {
                        i += 2;
                    } else if (input[i] == '"') {
                        i += 1;
                        break;
                    } else {
                        i += 1;
                    }
                }
                try out.appendSlice(self.allocator, input[start..i]);
                continue;
            }

            if (isIdentStart(ch)) {
                const start = i;
                while (i < input.len and isIdentCont(input[i])) : (i += 1) {}
                const ident = input[start..i];

                // Handle defined(X) / defined X in #if expressions before expanding X.
                if (for_if_expr and std.mem.eql(u8, ident, "defined")) {
                    var j = i;
                    while (j < input.len and (input[j] == ' ' or input[j] == '\t')) : (j += 1) {}
                    var has_paren = false;
                    if (j < input.len and input[j] == '(') {
                        has_paren = true;
                        j += 1;
                        while (j < input.len and (input[j] == ' ' or input[j] == '\t')) : (j += 1) {}
                    }
                    const sym_start = j;
                    while (j < input.len and isIdentCont(input[j])) : (j += 1) {}
                    const sym = input[sym_start..j];
                    if (has_paren) {
                        while (j < input.len and (input[j] == ' ' or input[j] == '\t')) : (j += 1) {}
                        if (j < input.len and input[j] == ')') j += 1;
                    }
                    i = j;
                    const val: []const u8 = if (sym.len > 0 and self.macros.contains(sym)) "1" else "0";
                    try out.appendSlice(self.allocator, val);
                    continue;
                }

                if (!active.contains(ident)) {
                    if (self.macros.get(ident)) |macro| {
                        if (macro.params) |params| {
                            // Function-like macro requires '(' next (skipping whitespace).
                            var j = i;
                            while (j < input.len and (input[j] == ' ' or input[j] == '\t')) : (j += 1) {}
                            if (j < input.len and input[j] == '(') {
                                const parsed_args = try parseMacroCallArgs(self.allocator, input, j);
                                defer {
                                    for (parsed_args.args) |a| self.allocator.free(a);
                                    self.allocator.free(parsed_args.args);
                                }
                                i = parsed_args.next_pos;

                                // Expand arguments and substitute into macro body.
                                const substituted = try self.substituteFuncMacro(macro.body, params, parsed_args.args, active, for_if_expr);
                                defer self.allocator.free(substituted);

                                try active.put(ident, {});
                                defer _ = active.remove(ident);
                                const reexpanded = try self.expandLine(substituted, active, for_if_expr);
                                defer self.allocator.free(reexpanded);
                                try out.appendSlice(self.allocator, reexpanded);
                                continue;
                            }
                        } else {
                            // Object-like macro.
                            try active.put(ident, {});
                            defer _ = active.remove(ident);
                            const reexpanded = try self.expandLine(macro.body, active, for_if_expr);
                            defer self.allocator.free(reexpanded);
                            try out.appendSlice(self.allocator, reexpanded);
                            continue;
                        }
                    }
                }

                try out.appendSlice(self.allocator, ident);
                continue;
            }

            try out.append(self.allocator, ch);
            i += 1;
        }

        return try out.toOwnedSlice(self.allocator);
    }

    fn substituteFuncMacro(
        self: *Preprocessor,
        body: []const u8,
        params: []const []u8,
        raw_args: []const []u8,
        active: *std.StringHashMap(void),
        for_if_expr: bool,
    ) PreprocError![]u8 {
        // Pre-expand each argument once for normal substitution.
        var expanded_args = try self.allocator.alloc([]u8, raw_args.len);
        var exp_count: usize = 0;
        errdefer {
            for (expanded_args[0..exp_count]) |a| self.allocator.free(a);
            self.allocator.free(expanded_args);
        }
        for (raw_args) |ra| {
            expanded_args[exp_count] = try self.expandLine(ra, active, for_if_expr);
            exp_count += 1;
        }
        defer {
            for (expanded_args) |a| self.allocator.free(a);
            self.allocator.free(expanded_args);
        }

        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(self.allocator);

        var i: usize = 0;
        while (i < body.len) {
            // Token pasting ##
            if (i + 1 < body.len and body[i] == '#' and body[i + 1] == '#') {
                // Trim trailing spaces before ##
                while (out.items.len > 0 and (out.items[out.items.len - 1] == ' ' or out.items[out.items.len - 1] == '\t')) {
                    _ = out.pop();
                }
                i += 2;
                while (i < body.len and (body[i] == ' ' or body[i] == '\t')) : (i += 1) {}
                // Next token raw-substituted if it's a parameter.
                if (i < body.len and isIdentStart(body[i])) {
                    const s = i;
                    while (i < body.len and isIdentCont(body[i])) : (i += 1) {}
                    const tok = body[s..i];
                    if (findParam(params, tok)) |pidx| {
                        if (pidx < raw_args.len) try out.appendSlice(self.allocator, raw_args[pidx]);
                    } else {
                        try out.appendSlice(self.allocator, tok);
                    }
                }
                continue;
            }

            // Stringification #param
            if (body[i] == '#') {
                var j = i + 1;
                while (j < body.len and (body[j] == ' ' or body[j] == '\t')) : (j += 1) {}
                if (j < body.len and isIdentStart(body[j])) {
                    const s = j;
                    while (j < body.len and isIdentCont(body[j])) : (j += 1) {}
                    const tok = body[s..j];
                    if (findParam(params, tok)) |pidx| {
                        try out.append(self.allocator, '"');
                        if (pidx < raw_args.len) {
                            for (raw_args[pidx]) |c| {
                                if (c == '"' or c == '\\') try out.append(self.allocator, '\\');
                                try out.append(self.allocator, c);
                            }
                        }
                        try out.append(self.allocator, '"');
                        i = j;
                        continue;
                    }
                }
            }

            // Preserve string/char literals inside macro body.
            if (body[i] == '"' or body[i] == '\'') {
                const q = body[i];
                const s = i;
                i += 1;
                while (i < body.len) {
                    if (body[i] == '\\' and i + 1 < body.len) {
                        i += 2;
                    } else if (body[i] == q) {
                        i += 1;
                        break;
                    } else {
                        i += 1;
                    }
                }
                try out.appendSlice(self.allocator, body[s..i]);
                continue;
            }

            if (isIdentStart(body[i])) {
                const s = i;
                while (i < body.len and isIdentCont(body[i])) : (i += 1) {}
                const tok = body[s..i];
                if (findParam(params, tok)) |pidx| {
                    // Check if immediately followed by ## (use raw arg if so).
                    var k = i;
                    while (k < body.len and (body[k] == ' ' or body[k] == '\t')) : (k += 1) {}
                    const pasted = (k + 1 < body.len and body[k] == '#' and body[k + 1] == '#');
                    if (pidx < raw_args.len) {
                        try out.appendSlice(self.allocator, if (pasted) raw_args[pidx] else expanded_args[pidx]);
                    }
                } else {
                    try out.appendSlice(self.allocator, tok);
                }
                continue;
            }

            try out.append(self.allocator, body[i]);
            i += 1;
        }

        return try out.toOwnedSlice(self.allocator);
    }

    fn evalIfExpr(self: *Preprocessor, raw_expr: []const u8) PreprocError!i64 {
        var active = std.StringHashMap(void).init(self.allocator);
        defer active.deinit();
        const expanded = try self.expandLine(raw_expr, &active, true);
        defer self.allocator.free(expanded);

        var parser = ExprEvaluator{ .src = expanded, .pos = 0 };
        return try parser.evalTernary();
    }
};

const MacroCallArgs = struct {
    args: [][]u8,
    next_pos: usize,
};

fn parseMacroCallArgs(allocator: std.mem.Allocator, input: []const u8, open_paren_pos: usize) PreprocError!MacroCallArgs {
    var i = open_paren_pos + 1;
    var args: std.ArrayList([]u8) = .empty;
    errdefer {
        for (args.items) |a| allocator.free(a);
        args.deinit(allocator);
    }

    // Check empty argument list `()`
    var check = i;
    while (check < input.len and (input[check] == ' ' or input[check] == '\t')) : (check += 1) {}
    if (check < input.len and input[check] == ')') {
        return .{ .args = try args.toOwnedSlice(allocator), .next_pos = check + 1 };
    }

    var depth: usize = 0;
    var arg_start = i;
    while (i < input.len) {
        const ch = input[i];
        if (ch == '"' or ch == '\'') {
            const q = ch;
            i += 1;
            while (i < input.len) {
                if (input[i] == '\\' and i + 1 < input.len) {
                    i += 2;
                } else if (input[i] == q) {
                    i += 1;
                    break;
                } else {
                    i += 1;
                }
            }
            continue;
        }
        if (ch == '(') {
            depth += 1;
            i += 1;
        } else if (ch == ')') {
            if (depth == 0) {
                const slice = std.mem.trim(u8, input[arg_start..i], " \t");
                try args.append(allocator, try allocator.dupe(u8, slice));
                return .{ .args = try args.toOwnedSlice(allocator), .next_pos = i + 1 };
            }
            depth -= 1;
            i += 1;
        } else if (ch == ',' and depth == 0) {
            const slice = std.mem.trim(u8, input[arg_start..i], " \t");
            try args.append(allocator, try allocator.dupe(u8, slice));
            i += 1;
            arg_start = i;
        } else {
            i += 1;
        }
    }

    return error.UnterminatedMacroArgs;
}

fn findParam(params: []const []u8, name: []const u8) ?usize {
    for (params, 0..) |p, idx| {
        if (std.mem.eql(u8, p, name)) return idx;
    }
    return null;
}

const ExprEvaluator = struct {
    src: []const u8,
    pos: usize,

    fn skipWs(self: *ExprEvaluator) void {
        while (self.pos < self.src.len and (self.src[self.pos] == ' ' or self.src[self.pos] == '\t' or self.src[self.pos] == '\r')) {
            self.pos += 1;
        }
    }

    fn matchStr(self: *ExprEvaluator, s: []const u8) bool {
        self.skipWs();
        if (self.pos + s.len <= self.src.len and std.mem.eql(u8, self.src[self.pos .. self.pos + s.len], s)) {
            self.pos += s.len;
            return true;
        }
        return false;
    }

    fn peekChar(self: *ExprEvaluator) ?u8 {
        self.skipWs();
        if (self.pos < self.src.len) return self.src[self.pos];
        return null;
    }

    fn evalTernary(self: *ExprEvaluator) PreprocError!i64 {
        const cond = try self.evalLogOr();
        if (self.matchStr("?")) {
            const t_val = try self.evalTernary();
            if (!self.matchStr(":")) return error.InvalidExpression;
            const f_val = try self.evalTernary();
            return if (cond != 0) t_val else f_val;
        }
        return cond;
    }

    fn evalLogOr(self: *ExprEvaluator) PreprocError!i64 {
        var lhs = try self.evalLogAnd();
        while (self.matchStr("||")) {
            const rhs = try self.evalLogAnd();
            lhs = if (lhs != 0 or rhs != 0) 1 else 0;
        }
        return lhs;
    }

    fn evalLogAnd(self: *ExprEvaluator) PreprocError!i64 {
        var lhs = try self.evalBitOr();
        while (self.matchStr("&&")) {
            const rhs = try self.evalBitOr();
            lhs = if (lhs != 0 and rhs != 0) 1 else 0;
        }
        return lhs;
    }

    fn evalBitOr(self: *ExprEvaluator) PreprocError!i64 {
        var lhs = try self.evalBitXor();
        while (true) {
            self.skipWs();
            if (self.pos < self.src.len and self.src[self.pos] == '|' and !(self.pos + 1 < self.src.len and self.src[self.pos + 1] == '|')) {
                self.pos += 1;
                const rhs = try self.evalBitXor();
                lhs = lhs | rhs;
            } else break;
        }
        return lhs;
    }

    fn evalBitXor(self: *ExprEvaluator) PreprocError!i64 {
        var lhs = try self.evalBitAnd();
        while (self.matchStr("^")) {
            const rhs = try self.evalBitAnd();
            lhs = lhs ^ rhs;
        }
        return lhs;
    }

    fn evalBitAnd(self: *ExprEvaluator) PreprocError!i64 {
        var lhs = try self.evalEquality();
        while (true) {
            self.skipWs();
            if (self.pos < self.src.len and self.src[self.pos] == '&' and !(self.pos + 1 < self.src.len and self.src[self.pos + 1] == '&')) {
                self.pos += 1;
                const rhs = try self.evalEquality();
                lhs = lhs & rhs;
            } else break;
        }
        return lhs;
    }

    fn evalEquality(self: *ExprEvaluator) PreprocError!i64 {
        var lhs = try self.evalRelational();
        while (true) {
            if (self.matchStr("==")) {
                const rhs = try self.evalRelational();
                lhs = if (lhs == rhs) 1 else 0;
            } else if (self.matchStr("!=")) {
                const rhs = try self.evalRelational();
                lhs = if (lhs != rhs) 1 else 0;
            } else break;
        }
        return lhs;
    }

    fn evalRelational(self: *ExprEvaluator) PreprocError!i64 {
        var lhs = try self.evalShift();
        while (true) {
            if (self.matchStr("<=")) {
                const rhs = try self.evalShift();
                lhs = if (lhs <= rhs) 1 else 0;
            } else if (self.matchStr(">=")) {
                const rhs = try self.evalShift();
                lhs = if (lhs >= rhs) 1 else 0;
            } else {
                self.skipWs();
                if (self.pos < self.src.len and self.src[self.pos] == '<' and !(self.pos + 1 < self.src.len and self.src[self.pos + 1] == '<')) {
                    self.pos += 1;
                    const rhs = try self.evalShift();
                    lhs = if (lhs < rhs) 1 else 0;
                } else if (self.pos < self.src.len and self.src[self.pos] == '>' and !(self.pos + 1 < self.src.len and self.src[self.pos + 1] == '>')) {
                    self.pos += 1;
                    const rhs = try self.evalShift();
                    lhs = if (lhs > rhs) 1 else 0;
                } else break;
            }
        }
        return lhs;
    }

    fn evalShift(self: *ExprEvaluator) PreprocError!i64 {
        var lhs = try self.evalAdditive();
        while (true) {
            if (self.matchStr("<<")) {
                const rhs = try self.evalAdditive();
                const shift: u6 = @intCast(@as(u64, @bitCast(rhs)) & 63);
                lhs = lhs << shift;
            } else if (self.matchStr(">>")) {
                const rhs = try self.evalAdditive();
                const shift: u6 = @intCast(@as(u64, @bitCast(rhs)) & 63);
                lhs = lhs >> shift;
            } else break;
        }
        return lhs;
    }

    fn evalAdditive(self: *ExprEvaluator) PreprocError!i64 {
        var lhs = try self.evalMultiplicative();
        while (true) {
            if (self.matchStr("+")) {
                const rhs = try self.evalMultiplicative();
                lhs = lhs +% rhs;
            } else if (self.matchStr("-")) {
                const rhs = try self.evalMultiplicative();
                lhs = lhs -% rhs;
            } else break;
        }
        return lhs;
    }

    fn evalMultiplicative(self: *ExprEvaluator) PreprocError!i64 {
        var lhs = try self.evalUnary();
        while (true) {
            if (self.matchStr("*")) {
                const rhs = try self.evalUnary();
                lhs = lhs *% rhs;
            } else if (self.matchStr("/")) {
                const rhs = try self.evalUnary();
                if (rhs == 0) return error.DivisionByZero;
                lhs = @divTrunc(lhs, rhs);
            } else if (self.matchStr("%")) {
                const rhs = try self.evalUnary();
                if (rhs == 0) return error.DivisionByZero;
                lhs = @rem(lhs, rhs);
            } else break;
        }
        return lhs;
    }

    fn evalUnary(self: *ExprEvaluator) PreprocError!i64 {
        if (self.matchStr("+")) return try self.evalUnary();
        if (self.matchStr("-")) return -(try self.evalUnary());
        if (self.matchStr("~")) return ~(try self.evalUnary());
        if (self.matchStr("!")) return if ((try self.evalUnary()) == 0) 1 else 0;
        return try self.evalPrimary();
    }

    fn evalPrimary(self: *ExprEvaluator) PreprocError!i64 {
        self.skipWs();
        if (self.pos >= self.src.len) return error.InvalidExpression;

        if (self.src[self.pos] == '(') {
            self.pos += 1;
            const v = try self.evalTernary();
            if (!self.matchStr(")")) return error.InvalidExpression;
            return v;
        }

        // Character literal
        if (self.src[self.pos] == '\'') {
            self.pos += 1;
            if (self.pos >= self.src.len) return error.InvalidExpression;
            var val: i64 = 0;
            if (self.src[self.pos] == '\\' and self.pos + 1 < self.src.len) {
                self.pos += 1;
                val = switch (self.src[self.pos]) {
                    'n' => '\n',
                    'r' => '\r',
                    't' => '\t',
                    '0' => 0,
                    '\\' => '\\',
                    '\'' => '\'',
                    else => self.src[self.pos],
                };
                self.pos += 1;
            } else {
                val = self.src[self.pos];
                self.pos += 1;
            }
            if (self.pos < self.src.len and self.src[self.pos] == '\'') self.pos += 1;
            return val;
        }

        // Integer literal
        if (std.ascii.isDigit(self.src[self.pos])) {
            const start = self.pos;
            while (self.pos < self.src.len and (std.ascii.isAlphanumeric(self.src[self.pos]) or self.src[self.pos] == '_')) {
                self.pos += 1;
            }
            const tok = self.src[start..self.pos];
            return parseCInt(tok) catch return error.InvalidExpression;
        }

        // Undefined identifier in #if evaluates to 0 per C/RC rules.
        if (isIdentStart(self.src[self.pos])) {
            while (self.pos < self.src.len and isIdentCont(self.src[self.pos])) {
                self.pos += 1;
            }
            return 0;
        }

        return error.InvalidExpression;
    }
};

fn parseCInt(tok: []const u8) !i64 {
    var end = tok.len;
    while (end > 0 and (tok[end - 1] == 'u' or tok[end - 1] == 'U' or tok[end - 1] == 'l' or tok[end - 1] == 'L')) {
        end -= 1;
    }
    const digits = tok[0..end];
    if (digits.len == 0) return error.InvalidCharacter;
    if (digits.len >= 2 and digits[0] == '0' and (digits[1] == 'x' or digits[1] == 'X')) {
        const u = try std.fmt.parseInt(u64, digits[2..], 16);
        return @bitCast(u);
    }
    if (digits.len >= 2 and digits[0] == '0' and (digits[1] == 'b' or digits[1] == 'B')) {
        const u = try std.fmt.parseInt(u64, digits[2..], 2);
        return @bitCast(u);
    }
    if (digits.len > 1 and digits[0] == '0') {
        const u = try std.fmt.parseInt(u64, digits[1..], 8);
        return @bitCast(u);
    }
    const u = try std.fmt.parseInt(u64, digits, 10);
    return @bitCast(u);
}

/// Remove backslash line continuations and strip C (`/* */`) & C++ (`//`) comments
/// while preserving string/character literals and line numbering.
pub fn stripCommentsAndContinuations(allocator: std.mem.Allocator, input: []const u8) ![]u8 {
    // Pass 1: splice backslash-newline continuations.
    var spliced: std.ArrayList(u8) = .empty;
    defer spliced.deinit(allocator);

    var i: usize = 0;
    while (i < input.len) {
        if (input[i] == '\\') {
            if (i + 1 < input.len and input[i + 1] == '\n') {
                i += 2;
                continue;
            }
            if (i + 2 < input.len and input[i + 1] == '\r' and input[i + 2] == '\n') {
                i += 3;
                continue;
            }
        }
        try spliced.append(allocator, input[i]);
        i += 1;
    }

    // Pass 2: strip comments while preserving strings and char literals.
    const src = spliced.items;
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    i = 0;
    while (i < src.len) {
        const ch = src[i];
        if (ch == '"' or ch == '\'') {
            const q = ch;
            try out.append(allocator, q);
            i += 1;
            while (i < src.len) {
                if (src[i] == '\\' and i + 1 < src.len) {
                    try out.append(allocator, src[i]);
                    try out.append(allocator, src[i + 1]);
                    i += 2;
                } else if (src[i] == q) {
                    try out.append(allocator, q);
                    i += 1;
                    break;
                } else {
                    try out.append(allocator, src[i]);
                    i += 1;
                }
            }
            continue;
        }
        if (ch == '/' and i + 1 < src.len and src[i + 1] == '/') {
            i += 2;
            while (i < src.len and src[i] != '\n') : (i += 1) {}
            continue;
        }
        if (ch == '/' and i + 1 < src.len and src[i + 1] == '*') {
            i += 2;
            try out.append(allocator, ' ');
            while (i + 1 < src.len) {
                if (src[i] == '*' and src[i + 1] == '/') {
                    i += 2;
                    break;
                }
                if (src[i] == '\n') try out.append(allocator, '\n');
                i += 1;
            }
            continue;
        }
        try out.append(allocator, ch);
        i += 1;
    }

    return try out.toOwnedSlice(allocator);
}

fn isIdentStart(c: u8) bool {
    return std.ascii.isAlphabetic(c) or c == '_';
}

fn isIdentCont(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_';
}

fn firstIdent(s: []const u8) []const u8 {
    var i: usize = 0;
    while (i < s.len and isIdentCont(s[i])) : (i += 1) {}
    return s[0..i];
}

fn joinPath(allocator: std.mem.Allocator, dir: []const u8, file: []const u8) ![]u8 {
    if (dir.len == 0) return try allocator.dupe(u8, file);
    if (dir[dir.len - 1] == '/') {
        return try std.fmt.allocPrint(allocator, "{s}{s}", .{ dir, file });
    }
    return try std.fmt.allocPrint(allocator, "{s}/{s}", .{ dir, file });
}

fn dirNameAlloc(allocator: std.mem.Allocator, path: []const u8) !?[]u8 {
    if (std.mem.lastIndexOfScalar(u8, path, '/')) |idx| {
        if (idx == 0) return try allocator.dupe(u8, "/");
        return try allocator.dupe(u8, path[0..idx]);
    }
    return null;
}

pub fn readFileOptional(allocator: std.mem.Allocator, path: []const u8) !?[]u8 {
    const z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(z);
    const fd = open(z.ptr, O_RDONLY);
    if (fd < 0) return null;
    defer _ = close(fd);

    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);
    var chunk: [4096]u8 = undefined;
    while (true) {
        const n = read(fd, &chunk, chunk.len);
        if (n <= 0) break;
        try buf.appendSlice(allocator, chunk[0..@intCast(n)]);
    }
    return try buf.toOwnedSlice(allocator);
}

/// Preprocess a `.rc` source string into a macro-expanded, comment-free string.
pub fn preprocess(allocator: std.mem.Allocator, source: []const u8, options: PreprocOptions) PreprocError!PreprocResult {
    var pp = try Preprocessor.init(allocator, options);
    defer pp.deinit();

    try pp.processBuffer(source, options.current_dir);
    if (pp.cond_stack.items.len != 0) return error.UnterminatedConditional;

    return .{
        .output = try pp.out.toOwnedSlice(allocator),
        .code_page = pp.code_page,
    };
}
