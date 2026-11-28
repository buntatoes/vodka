// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka IDL Compiler (vodka-idl) — Recursive-descent MIDL/IDL parser.

const std = @import("std");
const lexer = @import("lexer.zig");
const ast = @import("ast.zig");

const Token = lexer.Token;
const TokenKind = lexer.TokenKind;

pub const ParseError = error{
    UnexpectedToken,
    UnexpectedEof,
    InvalidGuid,
    InvalidAttribute,
    InvalidVersion,
    OutOfMemory,
};

const Parser = struct {
    allocator: std.mem.Allocator,
    tokens: []const Token,
    pos: usize = 0,

    fn peek(self: *const Parser) Token {
        var idx = self.pos;
        while (idx < self.tokens.len and isPreprocessorToken(self.tokens[idx].kind)) : (idx += 1) {}
        if (idx >= self.tokens.len) return self.tokens[self.tokens.len - 1];
        return self.tokens[idx];
    }

    fn peekAt(self: *const Parser, offset: usize) Token {
        var idx = self.pos;
        var seen: usize = 0;
        while (idx < self.tokens.len) : (idx += 1) {
            if (isPreprocessorToken(self.tokens[idx].kind)) continue;
            if (seen == offset) return self.tokens[idx];
            seen += 1;
        }
        return self.tokens[self.tokens.len - 1];
    }

    fn advance(self: *Parser) Token {
        while (self.pos < self.tokens.len and isPreprocessorToken(self.tokens[self.pos].kind)) {
            self.pos += 1;
        }
        if (self.pos >= self.tokens.len) return self.tokens[self.tokens.len - 1];
        const tok = self.tokens[self.pos];
        if (tok.kind != .eof) self.pos += 1;
        return tok;
    }

    fn match(self: *Parser, kind: TokenKind) bool {
        if (self.peek().kind == kind) {
            _ = self.advance();
            return true;
        }
        return false;
    }

    fn expect(self: *Parser, kind: TokenKind) ParseError!Token {
        const tok = self.peek();
        if (tok.kind != kind) return error.UnexpectedToken;
        return self.advance();
    }

    fn isPreprocessorToken(k: TokenKind) bool {
        return switch (k) {
            .pp_include, .pp_define, .pp_ifdef, .pp_ifndef, .pp_else, .pp_endif, .pp_pragma, .pp_other => true,
            else => false,
        };
    }

    fn expectIdentLike(self: *Parser) ParseError!Token {
        const tok = self.peek();
        if (tok.kind == .ident or tok.isTypeKeyword() or
            tok.kind == .kw_default or tok.kind == .kw_module or
            tok.kind == .kw_properties or tok.kind == .kw_methods or
            tok.kind == .kw_interface or tok.kind == .kw_library)
        {
            return self.advance();
        }
        return error.UnexpectedToken;
    }

    fn parseUnit(self: *Parser) ParseError!ast.IdlUnit {
        var unit = ast.IdlUnit{};
        errdefer unit.deinit(self.allocator);

        while (self.peek().kind != .eof) {
            if (self.match(.semicolon)) continue;
            try self.parseDeclInto(&unit.decls);
        }
        return unit;
    }

    fn parseDeclInto(self: *Parser, dest: *std.ArrayList(ast.Decl)) ParseError!void {
        var attrs = try self.parseAttrBlocks();
        errdefer ast.freeAttrs(self.allocator, attrs);

        const tok = self.peek();
        switch (tok.kind) {
            .kw_import => {
                ast.freeAttrs(self.allocator, attrs);
                attrs = &.{};
                _ = self.advance();
                while (true) {
                    const str_tok = try self.expect(.string_lit);
                    const duped = try self.allocator.dupe(u8, str_tok.stringValue());
                    try dest.append(self.allocator, .{ .import_stmt = duped });
                    if (!self.match(.comma)) break;
                }
                _ = try self.expect(.semicolon);
            },
            .kw_importlib => {
                ast.freeAttrs(self.allocator, attrs);
                attrs = &.{};
                _ = self.advance();
                _ = try self.expect(.lparen);
                const str_tok = try self.expect(.string_lit);
                _ = try self.expect(.rparen);
                _ = self.match(.semicolon);
                const duped = try self.allocator.dupe(u8, str_tok.stringValue());
                try dest.append(self.allocator, .{ .importlib_stmt = duped });
            },
            .kw_cpp_quote => {
                ast.freeAttrs(self.allocator, attrs);
                attrs = &.{};
                _ = self.advance();
                _ = try self.expect(.lparen);
                const str_tok = try self.expect(.string_lit);
                _ = try self.expect(.rparen);
                _ = self.match(.semicolon);
                const duped = try self.allocator.dupe(u8, str_tok.stringValue());
                try dest.append(self.allocator, .{ .cpp_quote = duped });
            },
            .kw_interface => {
                const iface = try self.parseInterface(attrs, false);
                attrs = &.{};
                try dest.append(self.allocator, .{ .interface_def = iface });
            },
            .kw_dispinterface => {
                const iface = try self.parseInterface(attrs, true);
                attrs = &.{};
                try dest.append(self.allocator, .{ .interface_def = iface });
            },
            .kw_coclass => {
                const cc = try self.parseCoclass(attrs);
                attrs = &.{};
                try dest.append(self.allocator, .{ .coclass_def = cc });
            },
            .kw_library => {
                const lib = try self.parseLibrary(attrs);
                attrs = &.{};
                try dest.append(self.allocator, .{ .library_def = lib });
            },
            .kw_module => {
                const mod = try self.parseModule(attrs);
                attrs = &.{};
                try dest.append(self.allocator, .{ .module_def = mod });
            },
            .kw_typedef => {
                try self.parseTypedefInto(attrs, dest);
                attrs = &.{};
            },
            .kw_struct => {
                const st = try self.parseStruct(attrs, null);
                attrs = &.{};
                _ = self.match(.semicolon);
                try dest.append(self.allocator, .{ .struct_def = st });
            },
            .kw_enum => {
                const en = try self.parseEnum(attrs, null);
                attrs = &.{};
                _ = self.match(.semicolon);
                try dest.append(self.allocator, .{ .enum_def = en });
            },
            .kw_union => {
                const un = try self.parseUnion(attrs, null);
                attrs = &.{};
                _ = self.match(.semicolon);
                try dest.append(self.allocator, .{ .union_def = un });
            },
            .kw_const => {
                const cd = try self.parseConst(attrs);
                attrs = &.{};
                try dest.append(self.allocator, .{ .const_def = cd });
            },
            else => {
                return error.UnexpectedToken;
            },
        }
    }

    fn parseAttrBlocks(self: *Parser) ParseError![]ast.Attr {
        var list: std.ArrayList(ast.Attr) = .empty;
        errdefer {
            for (list.items) |*a| a.deinit(self.allocator);
            list.deinit(self.allocator);
        }

        while (self.match(.lbracket)) {
            while (self.peek().kind != .rbracket and self.peek().kind != .eof) {
                const attr = try self.parseSingleAttr();
                try list.append(self.allocator, attr);
                if (!self.match(.comma)) break;
            }
            _ = try self.expect(.rbracket);
        }

        if (list.items.len == 0) {
            list.deinit(self.allocator);
            return &.{};
        }
        return try list.toOwnedSlice(self.allocator);
    }

    fn parseBalancedParenText(self: *Parser) ParseError![]u8 {
        _ = try self.expect(.lparen);
        var buf: std.ArrayList(u8) = .empty;
        errdefer buf.deinit(self.allocator);

        var depth: usize = 1;
        var prev_was_ident = false;
        while (depth > 0 and self.peek().kind != .eof) {
            const tok = self.advance();
            if (tok.kind == .lparen) {
                depth += 1;
                try buf.append(self.allocator, '(');
                prev_was_ident = false;
                continue;
            }
            if (tok.kind == .rparen) {
                depth -= 1;
                if (depth > 0) try buf.append(self.allocator, ')');
                prev_was_ident = false;
                continue;
            }
            const cur_ident = tok.kind == .ident or tok.isTypeKeyword() or tok.kind == .int_lit;
            if (prev_was_ident and cur_ident) {
                try buf.append(self.allocator, ' ');
            }
            if (tok.kind == .string_lit) {
                try buf.append(self.allocator, '"');
                try buf.appendSlice(self.allocator, tok.text);
                try buf.append(self.allocator, '"');
            } else {
                try buf.appendSlice(self.allocator, tok.text);
            }
            prev_was_ident = cur_ident;
        }
        if (depth != 0) return error.UnexpectedEof;
        return try buf.toOwnedSlice(self.allocator);
    }

    fn parseSingleAttr(self: *Parser) ParseError!ast.Attr {
        const name_tok = try self.expectIdentLike();
        const name = name_tok.text;

        if (std.mem.eql(u8, name, "uuid")) {
            _ = try self.expect(.lparen);
            const val_tok = self.advance();
            _ = try self.expect(.rparen);
            const raw = if (val_tok.kind == .string_lit) val_tok.stringValue() else val_tok.text;
            const guid = ast.Guid.parse(raw) catch return error.InvalidGuid;
            return .{ .uuid = guid };
        }
        if (std.mem.eql(u8, name, "version")) {
            _ = try self.expect(.lparen);
            var maj: u16 = 0;
            var min: u16 = 0;
            const vtok = self.advance();
            if (vtok.kind == .float_lit) {
                if (std.mem.indexOfScalar(u8, vtok.text, '.')) |dot_idx| {
                    maj = std.fmt.parseInt(u16, vtok.text[0..dot_idx], 10) catch return error.InvalidVersion;
                    min = std.fmt.parseInt(u16, vtok.text[dot_idx + 1 ..], 10) catch return error.InvalidVersion;
                }
            } else if (vtok.kind == .int_lit) {
                maj = @intCast(@max(0, vtok.int_val));
                if (self.match(.dot)) {
                    const mtok = try self.expect(.int_lit);
                    min = @intCast(@max(0, mtok.int_val));
                }
            } else {
                return error.InvalidVersion;
            }
            _ = try self.expect(.rparen);
            return .{ .version = .{ .major = maj, .minor = min } };
        }
        if (std.mem.eql(u8, name, "object")) return .object;
        if (std.mem.eql(u8, name, "local")) return .local;
        if (std.mem.eql(u8, name, "dual")) return .dual;
        if (std.mem.eql(u8, name, "oleautomation")) return .oleautomation;
        if (std.mem.eql(u8, name, "hidden")) return .hidden;
        if (std.mem.eql(u8, name, "restricted")) return .restricted;
        if (std.mem.eql(u8, name, "nonextensible")) return .nonextensible;
        if (std.mem.eql(u8, name, "control")) return .control;
        if (std.mem.eql(u8, name, "appobject")) return .appobject;
        if (std.mem.eql(u8, name, "licensed")) return .licensed;
        if (std.mem.eql(u8, name, "aggregatable")) return .aggregatable;
        if (std.mem.eql(u8, name, "noncreatable")) return .noncreatable;
        if (std.mem.eql(u8, name, "public")) return .public_attr;
        if (std.mem.eql(u8, name, "in")) return .in_attr;
        if (std.mem.eql(u8, name, "out")) return .out_attr;
        if (std.mem.eql(u8, name, "retval")) return .retval;
        if (std.mem.eql(u8, name, "optional")) return .optional_attr;
        if (std.mem.eql(u8, name, "default")) return .default_attr;
        if (std.mem.eql(u8, name, "source")) return .source_attr;
        if (std.mem.eql(u8, name, "unique")) return .unique;
        if (std.mem.eql(u8, name, "ref")) return .ref;
        if (std.mem.eql(u8, name, "ptr")) return .ptr;
        if (std.mem.eql(u8, name, "string")) return .string_attr;
        if (std.mem.eql(u8, name, "v1_enum")) return .v1_enum;
        if (std.mem.eql(u8, name, "propget")) return .propget;
        if (std.mem.eql(u8, name, "propput")) return .propput;
        if (std.mem.eql(u8, name, "propputref")) return .propputref;
        if (std.mem.eql(u8, name, "vararg")) return .vararg;

        if (std.mem.eql(u8, name, "pointer_default")) {
            return .{ .pointer_default = try self.parseBalancedParenText() };
        }
        if (std.mem.eql(u8, name, "size_is")) {
            return .{ .size_is = try self.parseBalancedParenText() };
        }
        if (std.mem.eql(u8, name, "length_is")) {
            return .{ .length_is = try self.parseBalancedParenText() };
        }
        if (std.mem.eql(u8, name, "max_is")) {
            return .{ .max_is = try self.parseBalancedParenText() };
        }
        if (std.mem.eql(u8, name, "iid_is")) {
            return .{ .iid_is = try self.parseBalancedParenText() };
        }
        if (std.mem.eql(u8, name, "switch_type")) {
            return .{ .switch_type = try self.parseBalancedParenText() };
        }
        if (std.mem.eql(u8, name, "switch_is")) {
            return .{ .switch_is = try self.parseBalancedParenText() };
        }
        if (std.mem.eql(u8, name, "defaultvalue")) {
            return .{ .defaultvalue = try self.parseBalancedParenText() };
        }
        if (std.mem.eql(u8, name, "call_as")) {
            return .{ .call_as = try self.parseBalancedParenText() };
        }
        if (std.mem.eql(u8, name, "helpstring")) {
            _ = try self.expect(.lparen);
            const s = try self.expect(.string_lit);
            _ = try self.expect(.rparen);
            return .{ .helpstring = try self.allocator.dupe(u8, s.stringValue()) };
        }
        if (std.mem.eql(u8, name, "dllname")) {
            _ = try self.expect(.lparen);
            const s = try self.expect(.string_lit);
            _ = try self.expect(.rparen);
            return .{ .dllname = try self.allocator.dupe(u8, s.stringValue()) };
        }
        if (std.mem.eql(u8, name, "entry")) {
            return .{ .entry = try self.parseBalancedParenText() };
        }
        if (std.mem.eql(u8, name, "id")) {
            _ = try self.expect(.lparen);
            const val = try self.parseSignedIntExpr();
            _ = try self.expect(.rparen);
            return .{ .id = val };
        }
        if (std.mem.eql(u8, name, "lcid")) {
            if (self.peek().kind == .lparen) {
                _ = self.advance();
                const val = try self.parseSignedIntExpr();
                _ = try self.expect(.rparen);
                return .{ .lcid = @intCast(@max(0, val)) };
            }
            return .{ .lcid = 0 };
        }
        if (std.mem.eql(u8, name, "helpcontext")) {
            _ = try self.expect(.lparen);
            const val = try self.parseSignedIntExpr();
            _ = try self.expect(.rparen);
            return .{ .helpcontext = val };
        }
        if (std.mem.eql(u8, name, "custom")) {
            _ = try self.expect(.lparen);
            const guid_tok = self.advance();
            const guid_text = if (guid_tok.kind == .string_lit) guid_tok.stringValue() else guid_tok.text;
            _ = try self.expect(.comma);
            var val_buf: std.ArrayList(u8) = .empty;
            errdefer val_buf.deinit(self.allocator);
            while (self.peek().kind != .rparen and self.peek().kind != .eof) {
                const vt = self.advance();
                if (vt.kind == .string_lit) {
                    try val_buf.appendSlice(self.allocator, vt.stringValue());
                } else {
                    try val_buf.appendSlice(self.allocator, vt.text);
                }
            }
            _ = try self.expect(.rparen);
            return .{ .custom = .{
                .guid = try self.allocator.dupe(u8, guid_text),
                .value = try val_buf.toOwnedSlice(self.allocator),
            } };
        }

        // Generic unknown attribute
        const raw_name = try self.allocator.dupe(u8, name);
        errdefer self.allocator.free(raw_name);
        const arg: ?[]const u8 = if (self.peek().kind == .lparen)
            try self.parseBalancedParenText()
        else
            null;
        return .{ .raw = .{ .name = raw_name, .arg = arg } };
    }

    fn parseSignedIntExpr(self: *Parser) ParseError!i64 {
        var neg = false;
        if (self.match(.minus)) {
            neg = true;
        } else {
            _ = self.match(.plus);
        }
        const tok = self.advance();
        if (tok.kind == .int_lit or tok.kind == .char_lit) {
            return if (neg) -tok.int_val else tok.int_val;
        }
        // Known DISPID symbolic constants
        if (tok.kind == .ident) {
            if (std.mem.eql(u8, tok.text, "DISPID_VALUE")) return 0;
            if (std.mem.eql(u8, tok.text, "DISPID_NEWENUM")) return -4;
            if (std.mem.eql(u8, tok.text, "DISPID_EVALUATE")) return -5;
            if (std.mem.eql(u8, tok.text, "DISPID_UNKNOWN")) return -1;
            return 0;
        }
        return error.UnexpectedToken;
    }

    fn parseTypeRef(self: *Parser) ParseError!ast.TypeRef {
        var is_const = false;
        var base_buf: std.ArrayList(u8) = .empty;
        errdefer base_buf.deinit(self.allocator);

        while (true) {
            const t = self.peek();
            if (t.kind == .kw_const) {
                is_const = true;
                _ = self.advance();
                continue;
            }
            if (t.kind == .kw_struct or t.kind == .kw_enum or t.kind == .kw_union) {
                if (base_buf.items.len > 0) try base_buf.append(self.allocator, ' ');
                try base_buf.appendSlice(self.allocator, self.advance().text);
                const tag_tok = try self.expectIdentLike();
                try base_buf.append(self.allocator, ' ');
                try base_buf.appendSlice(self.allocator, tag_tok.text);
                break;
            }
            if (t.kind == .kw_unsigned or t.kind == .kw_signed or
                t.kind == .kw_long or t.kind == .kw_short or
                t.kind == .kw_hyper or t.kind == .kw_small)
            {
                if (base_buf.items.len > 0) try base_buf.append(self.allocator, ' ');
                try base_buf.appendSlice(self.allocator, self.advance().text);
                continue;
            }
            if (t.isTypeKeyword()) {
                if (base_buf.items.len > 0) try base_buf.append(self.allocator, ' ');
                try base_buf.appendSlice(self.allocator, self.advance().text);
                // Handle SAFEARRAY(ElementType)
                if (t.kind == .kw_safearray and self.peek().kind == .lparen) {
                    const inner = try self.parseBalancedParenText();
                    defer self.allocator.free(inner);
                    try base_buf.append(self.allocator, '(');
                    try base_buf.appendSlice(self.allocator, inner);
                    try base_buf.append(self.allocator, ')');
                }
                break;
            }
            if (t.kind == .ident) {
                if (base_buf.items.len == 0) {
                    try base_buf.appendSlice(self.allocator, self.advance().text);
                }
                break;
            }
            break;
        }

        if (base_buf.items.len == 0) return error.UnexpectedToken;

        // Trailing `const` before pointers (e.g. `wchar_t const *`)
        if (self.match(.kw_const)) {
            is_const = true;
        }

        var ptr_depth: u8 = 0;
        while (self.match(.star)) {
            ptr_depth +|= 1;
            _ = self.match(.kw_const);
        }

        return .{
            .base = try base_buf.toOwnedSlice(self.allocator),
            .is_const = is_const,
            .pointer_depth = ptr_depth,
        };
    }

    fn parseArrayDims(self: *Parser) ParseError![][]const u8 {
        var dims: std.ArrayList([]const u8) = .empty;
        errdefer {
            for (dims.items) |d| self.allocator.free(d);
            dims.deinit(self.allocator);
        }

        while (self.match(.lbracket)) {
            var expr_buf: std.ArrayList(u8) = .empty;
            errdefer expr_buf.deinit(self.allocator);
            while (self.peek().kind != .rbracket and self.peek().kind != .eof) {
                const tk = self.advance();
                if (expr_buf.items.len > 0) try expr_buf.append(self.allocator, ' ');
                try expr_buf.appendSlice(self.allocator, tk.text);
            }
            _ = try self.expect(.rbracket);
            try dims.append(self.allocator, try expr_buf.toOwnedSlice(self.allocator));
        }

        if (dims.items.len == 0) {
            dims.deinit(self.allocator);
            return &.{};
        }
        return try dims.toOwnedSlice(self.allocator);
    }

    fn isCallingConv(word: []const u8) bool {
        return std.mem.eql(u8, word, "__stdcall") or
            std.mem.eql(u8, word, "_stdcall") or
            std.mem.eql(u8, word, "STDMETHODCALLTYPE") or
            std.mem.eql(u8, word, "__cdecl") or
            std.mem.eql(u8, word, "WINAPI") or
            std.mem.eql(u8, word, "CALLBACK");
    }

    fn parseInterface(self: *Parser, attrs: []ast.Attr, is_disp: bool) ParseError!ast.InterfaceDef {
        _ = self.advance(); // interface / dispinterface
        const name_tok = try self.expectIdentLike();
        const name = try self.allocator.dupe(u8, name_tok.text);
        errdefer self.allocator.free(name);

        // Forward declaration: `interface IFoo;`
        if (self.match(.semicolon)) {
            return .{
                .attrs = attrs,
                .name = name,
                .is_forward = true,
                .is_dispinterface = is_disp,
            };
        }

        var base: ?[]const u8 = null;
        errdefer if (base) |b| self.allocator.free(b);
        if (self.match(.colon)) {
            const base_tok = try self.expectIdentLike();
            base = try self.allocator.dupe(u8, base_tok.text);
        }

        _ = try self.expect(.lbrace);

        var props: std.ArrayList(ast.ParamDef) = .empty;
        errdefer {
            for (props.items) |*p| p.deinit(self.allocator);
            props.deinit(self.allocator);
        }
        var methods: std.ArrayList(ast.MethodDef) = .empty;
        errdefer {
            for (methods.items) |*m| m.deinit(self.allocator);
            methods.deinit(self.allocator);
        }
        var decls: std.ArrayList(ast.Decl) = .empty;
        errdefer {
            for (decls.items) |*d| d.deinit(self.allocator);
            decls.deinit(self.allocator);
        }

        var in_props = false;
        while (self.peek().kind != .rbrace and self.peek().kind != .eof) {
            if (self.match(.semicolon)) continue;

            if (is_disp and self.peek().kind == .kw_properties and self.peekAt(1).kind == .colon) {
                _ = self.advance();
                _ = self.advance();
                in_props = true;
                continue;
            }
            if (is_disp and self.peek().kind == .kw_methods and self.peekAt(1).kind == .colon) {
                _ = self.advance();
                _ = self.advance();
                in_props = false;
                continue;
            }
            // Dispinterface wrapping a dual interface: `dispinterface D { interface IFoo; };`
            if (is_disp and self.peek().kind == .kw_interface) {
                _ = self.advance();
                const ref_tok = try self.expectIdentLike();
                if (base) |old_b| self.allocator.free(old_b);
                base = try self.allocator.dupe(u8, ref_tok.text);
                _ = try self.expect(.semicolon);
                continue;
            }

            if (self.peek().kind == .kw_cpp_quote or self.peek().kind == .kw_import) {
                try self.parseDeclInto(&decls);
                continue;
            }

            var member_attrs = try self.parseAttrBlocks();
            errdefer ast.freeAttrs(self.allocator, member_attrs);

            const next_k = self.peek().kind;
            if (next_k == .kw_typedef) {
                try self.parseTypedefInto(member_attrs, &decls);
                member_attrs = &.{};
                continue;
            }
            if (next_k == .kw_struct) {
                const st = try self.parseStruct(member_attrs, null);
                member_attrs = &.{};
                _ = self.match(.semicolon);
                try decls.append(self.allocator, .{ .struct_def = st });
                continue;
            }
            if (next_k == .kw_enum) {
                const en = try self.parseEnum(member_attrs, null);
                member_attrs = &.{};
                _ = self.match(.semicolon);
                try decls.append(self.allocator, .{ .enum_def = en });
                continue;
            }
            if (next_k == .kw_union) {
                const un = try self.parseUnion(member_attrs, null);
                member_attrs = &.{};
                _ = self.match(.semicolon);
                try decls.append(self.allocator, .{ .union_def = un });
                continue;
            }
            if (next_k == .kw_const) {
                const cd = try self.parseConst(member_attrs);
                member_attrs = &.{};
                try decls.append(self.allocator, .{ .const_def = cd });
                continue;
            }

            if (in_props) {
                var ptype = try self.parseTypeRef();
                errdefer ptype.deinit(self.allocator);
                const pname_tok = try self.expectIdentLike();
                ptype.array_dims = try self.parseArrayDims();
                _ = try self.expect(.semicolon);
                try props.append(self.allocator, .{
                    .attrs = member_attrs,
                    .param_type = ptype,
                    .name = try self.allocator.dupe(u8, pname_tok.text),
                });
                member_attrs = &.{};
            } else {
                const m = try self.parseMethod(member_attrs);
                member_attrs = &.{};
                try methods.append(self.allocator, m);
            }
        }

        _ = try self.expect(.rbrace);
        _ = self.match(.semicolon);

        return .{
            .attrs = attrs,
            .name = name,
            .base = base,
            .is_forward = false,
            .is_dispinterface = is_disp,
            .properties = if (props.items.len > 0) try props.toOwnedSlice(self.allocator) else blk: {
                props.deinit(self.allocator);
                break :blk &.{};
            },
            .methods = if (methods.items.len > 0) try methods.toOwnedSlice(self.allocator) else blk: {
                methods.deinit(self.allocator);
                break :blk &.{};
            },
            .decls = if (decls.items.len > 0) try decls.toOwnedSlice(self.allocator) else blk: {
                decls.deinit(self.allocator);
                break :blk &.{};
            },
        };
    }

    fn parseMethod(self: *Parser, attrs: []ast.Attr) ParseError!ast.MethodDef {
        var ret_type = try self.parseTypeRef();
        errdefer ret_type.deinit(self.allocator);

        var calling_conv: ?[]const u8 = null;
        errdefer if (calling_conv) |cc| self.allocator.free(cc);
        if (self.peek().kind == .ident and isCallingConv(self.peek().text)) {
            calling_conv = try self.allocator.dupe(u8, self.advance().text);
        }

        const name_tok = try self.expectIdentLike();
        const name = try self.allocator.dupe(u8, name_tok.text);
        errdefer self.allocator.free(name);

        _ = try self.expect(.lparen);
        var params: std.ArrayList(ast.ParamDef) = .empty;
        errdefer {
            for (params.items) |*p| p.deinit(self.allocator);
            params.deinit(self.allocator);
        }

        // Handle `(void)` or `()`
        if (self.peek().kind == .kw_void and self.peekAt(1).kind == .rparen) {
            _ = self.advance();
        } else {
            var anon_idx: usize = 0;
            while (self.peek().kind != .rparen and self.peek().kind != .eof) {
                var pattrs = try self.parseAttrBlocks();
                errdefer ast.freeAttrs(self.allocator, pattrs);

                var ptype = try self.parseTypeRef();
                errdefer ptype.deinit(self.allocator);

                var pname: []u8 = undefined;
                if (self.peek().kind != .comma and self.peek().kind != .rparen and self.peek().kind != .lbracket) {
                    const ptok = try self.expectIdentLike();
                    pname = try self.allocator.dupe(u8, ptok.text);
                } else {
                    pname = try std.fmt.allocPrint(self.allocator, "arg{d}", .{anon_idx});
                }
                errdefer self.allocator.free(pname);
                anon_idx += 1;

                ptype.array_dims = try self.parseArrayDims();

                try params.append(self.allocator, .{
                    .attrs = pattrs,
                    .param_type = ptype,
                    .name = pname,
                });
                pattrs = &.{};

                if (!self.match(.comma)) break;
            }
        }
        _ = try self.expect(.rparen);
        _ = try self.expect(.semicolon);

        return .{
            .attrs = attrs,
            .return_type = ret_type,
            .calling_conv = calling_conv,
            .name = name,
            .params = if (params.items.len > 0) try params.toOwnedSlice(self.allocator) else blk: {
                params.deinit(self.allocator);
                break :blk &.{};
            },
        };
    }

    fn parseCoclass(self: *Parser, attrs: []ast.Attr) ParseError!ast.CoclassDef {
        _ = self.advance(); // coclass
        const name_tok = try self.expectIdentLike();
        const name = try self.allocator.dupe(u8, name_tok.text);
        errdefer self.allocator.free(name);

        _ = try self.expect(.lbrace);
        var ifaces: std.ArrayList(ast.CoclassInterface) = .empty;
        errdefer {
            for (ifaces.items) |*i| i.deinit(self.allocator);
            ifaces.deinit(self.allocator);
        }

        while (self.peek().kind != .rbrace and self.peek().kind != .eof) {
            if (self.match(.semicolon)) continue;
            var iattrs = try self.parseAttrBlocks();
            errdefer ast.freeAttrs(self.allocator, iattrs);

            const is_disp = if (self.match(.kw_dispinterface))
                true
            else blk: {
                _ = try self.expect(.kw_interface);
                break :blk false;
            };
            const iname = try self.expectIdentLike();
            _ = try self.expect(.semicolon);

            try ifaces.append(self.allocator, .{
                .attrs = iattrs,
                .is_dispinterface = is_disp,
                .name = try self.allocator.dupe(u8, iname.text),
            });
            iattrs = &.{};
        }
        _ = try self.expect(.rbrace);
        _ = self.match(.semicolon);

        return .{
            .attrs = attrs,
            .name = name,
            .interfaces = if (ifaces.items.len > 0) try ifaces.toOwnedSlice(self.allocator) else blk: {
                ifaces.deinit(self.allocator);
                break :blk &.{};
            },
        };
    }

    fn parseLibrary(self: *Parser, attrs: []ast.Attr) ParseError!ast.LibraryDef {
        _ = self.advance(); // library
        const name_tok = try self.expectIdentLike();
        const name = try self.allocator.dupe(u8, name_tok.text);
        errdefer self.allocator.free(name);

        _ = try self.expect(.lbrace);
        var importlibs: std.ArrayList([]const u8) = .empty;
        errdefer {
            for (importlibs.items) |s| self.allocator.free(s);
            importlibs.deinit(self.allocator);
        }
        var decls: std.ArrayList(ast.Decl) = .empty;
        errdefer {
            for (decls.items) |*d| d.deinit(self.allocator);
            decls.deinit(self.allocator);
        }

        while (self.peek().kind != .rbrace and self.peek().kind != .eof) {
            if (self.match(.semicolon)) continue;
            if (self.peek().kind == .kw_importlib) {
                _ = self.advance();
                _ = try self.expect(.lparen);
                const s = try self.expect(.string_lit);
                _ = try self.expect(.rparen);
                _ = self.match(.semicolon);
                try importlibs.append(self.allocator, try self.allocator.dupe(u8, s.stringValue()));
                continue;
            }
            try self.parseDeclInto(&decls);
        }
        _ = try self.expect(.rbrace);
        _ = self.match(.semicolon);

        return .{
            .attrs = attrs,
            .name = name,
            .importlibs = if (importlibs.items.len > 0) try importlibs.toOwnedSlice(self.allocator) else blk: {
                importlibs.deinit(self.allocator);
                break :blk &.{};
            },
            .decls = if (decls.items.len > 0) try decls.toOwnedSlice(self.allocator) else blk: {
                decls.deinit(self.allocator);
                break :blk &.{};
            },
        };
    }

    fn parseModule(self: *Parser, attrs: []ast.Attr) ParseError!ast.ModuleDef {
        _ = self.advance(); // module
        const name_tok = try self.expectIdentLike();
        const name = try self.allocator.dupe(u8, name_tok.text);
        errdefer self.allocator.free(name);

        _ = try self.expect(.lbrace);
        var consts: std.ArrayList(ast.ConstDef) = .empty;
        errdefer {
            for (consts.items) |*c| c.deinit(self.allocator);
            consts.deinit(self.allocator);
        }
        var methods: std.ArrayList(ast.MethodDef) = .empty;
        errdefer {
            for (methods.items) |*m| m.deinit(self.allocator);
            methods.deinit(self.allocator);
        }

        while (self.peek().kind != .rbrace and self.peek().kind != .eof) {
            if (self.match(.semicolon)) continue;
            var mattrs = try self.parseAttrBlocks();
            errdefer ast.freeAttrs(self.allocator, mattrs);
            if (self.peek().kind == .kw_const) {
                const cd = try self.parseConst(mattrs);
                mattrs = &.{};
                try consts.append(self.allocator, cd);
            } else {
                const md = try self.parseMethod(mattrs);
                mattrs = &.{};
                try methods.append(self.allocator, md);
            }
        }
        _ = try self.expect(.rbrace);
        _ = self.match(.semicolon);

        return .{
            .attrs = attrs,
            .name = name,
            .consts = if (consts.items.len > 0) try consts.toOwnedSlice(self.allocator) else blk: {
                consts.deinit(self.allocator);
                break :blk &.{};
            },
            .methods = if (methods.items.len > 0) try methods.toOwnedSlice(self.allocator) else blk: {
                methods.deinit(self.allocator);
                break :blk &.{};
            },
        };
    }

    fn parseStruct(self: *Parser, attrs: []ast.Attr, typedef_name: ?[]const u8) ParseError!ast.StructDef {
        _ = self.advance(); // struct
        var tag: ?[]const u8 = null;
        errdefer if (tag) |t| self.allocator.free(t);
        if (self.peek().kind != .lbrace) {
            const ttok = try self.expectIdentLike();
            tag = try self.allocator.dupe(u8, ttok.text);
        }

        _ = try self.expect(.lbrace);
        var fields: std.ArrayList(ast.StructField) = .empty;
        errdefer {
            for (fields.items) |*f| f.deinit(self.allocator);
            fields.deinit(self.allocator);
        }

        while (self.peek().kind != .rbrace and self.peek().kind != .eof) {
            if (self.match(.semicolon)) continue;
            var fattrs = try self.parseAttrBlocks();
            errdefer ast.freeAttrs(self.allocator, fattrs);

            var ftype = try self.parseTypeRef();
            errdefer ftype.deinit(self.allocator);

            const fname_tok = try self.expectIdentLike();
            const fname = try self.allocator.dupe(u8, fname_tok.text);
            errdefer self.allocator.free(fname);

            ftype.array_dims = try self.parseArrayDims();

            var bitfield: ?u32 = null;
            if (self.match(.colon)) {
                const btok = try self.expect(.int_lit);
                bitfield = @intCast(@max(0, btok.int_val));
            }
            _ = try self.expect(.semicolon);

            try fields.append(self.allocator, .{
                .attrs = fattrs,
                .field_type = ftype,
                .name = fname,
                .bitfield = bitfield,
            });
            fattrs = &.{};
        }
        _ = try self.expect(.rbrace);

        return .{
            .attrs = attrs,
            .tag = tag,
            .typedef_name = typedef_name,
            .fields = if (fields.items.len > 0) try fields.toOwnedSlice(self.allocator) else blk: {
                fields.deinit(self.allocator);
                break :blk &.{};
            },
        };
    }

    fn parseEnum(self: *Parser, attrs: []ast.Attr, typedef_name: ?[]const u8) ParseError!ast.EnumDef {
        _ = self.advance(); // enum
        var tag: ?[]const u8 = null;
        errdefer if (tag) |t| self.allocator.free(t);
        if (self.peek().kind != .lbrace) {
            const ttok = try self.expectIdentLike();
            tag = try self.allocator.dupe(u8, ttok.text);
        }

        _ = try self.expect(.lbrace);
        var items: std.ArrayList(ast.EnumItem) = .empty;
        errdefer {
            for (items.items) |*it| it.deinit(self.allocator);
            items.deinit(self.allocator);
        }

        var next_int: i64 = 0;
        while (self.peek().kind != .rbrace and self.peek().kind != .eof) {
            const itok = try self.expectIdentLike();
            const iname = try self.allocator.dupe(u8, itok.text);
            errdefer self.allocator.free(iname);

            var val_str: ?[]const u8 = null;
            errdefer if (val_str) |vs| self.allocator.free(vs);
            var int_val: ?i64 = next_int;

            if (self.match(.equal)) {
                const expr = try self.parseExprUntil(&.{ .comma, .rbrace });
                val_str = expr.text;
                if (expr.int_val) |iv| {
                    int_val = iv;
                    next_int = iv + 1;
                } else {
                    next_int += 1;
                }
            } else {
                next_int += 1;
            }

            try items.append(self.allocator, .{
                .name = iname,
                .value = val_str,
                .int_value = int_val,
            });
            if (!self.match(.comma)) break;
        }
        _ = try self.expect(.rbrace);

        return .{
            .attrs = attrs,
            .tag = tag,
            .typedef_name = typedef_name,
            .items = if (items.items.len > 0) try items.toOwnedSlice(self.allocator) else blk: {
                items.deinit(self.allocator);
                break :blk &.{};
            },
        };
    }

    fn parseUnion(self: *Parser, attrs: []ast.Attr, typedef_name: ?[]const u8) ParseError!ast.UnionDef {
        _ = self.advance(); // union
        var tag: ?[]const u8 = null;
        errdefer if (tag) |t| self.allocator.free(t);
        if (self.peek().kind != .lbrace and self.peek().kind != .kw_switch) {
            const ttok = try self.expectIdentLike();
            tag = try self.allocator.dupe(u8, ttok.text);
        }

        var switch_type: ?ast.TypeRef = null;
        errdefer if (switch_type) |*st| st.deinit(self.allocator);
        var switch_name: ?[]const u8 = null;
        errdefer if (switch_name) |sn| self.allocator.free(sn);

        if (self.match(.kw_switch)) {
            _ = try self.expect(.lparen);
            switch_type = try self.parseTypeRef();
            const sn = try self.expectIdentLike();
            switch_name = try self.allocator.dupe(u8, sn.text);
            _ = try self.expect(.rparen);
            // Optional inner union name
            if (self.peek().kind != .lbrace) {
                const u_tok = self.advance();
                if (tag == null) {
                    tag = try self.allocator.dupe(u8, u_tok.text);
                }
            }
        }

        _ = try self.expect(.lbrace);
        var cases: std.ArrayList(ast.UnionCase) = .empty;
        errdefer {
            for (cases.items) |*c| c.deinit(self.allocator);
            cases.deinit(self.allocator);
        }
        var fields: std.ArrayList(ast.StructField) = .empty;
        errdefer {
            for (fields.items) |*f| f.deinit(self.allocator);
            fields.deinit(self.allocator);
        }

        while (self.peek().kind != .rbrace and self.peek().kind != .eof) {
            if (self.match(.semicolon)) continue;
            if (self.peek().kind == .lbracket) {
                var cattrs = try self.parseAttrBlocks();
                errdefer ast.freeAttrs(self.allocator, cattrs);

                if (self.match(.semicolon)) {
                    ast.freeAttrs(self.allocator, cattrs);
                    try cases.append(self.allocator, .{});
                    continue;
                }
                var ftype = try self.parseTypeRef();
                errdefer ftype.deinit(self.allocator);
                const fname = try self.expectIdentLike();
                ftype.array_dims = try self.parseArrayDims();
                _ = try self.expect(.semicolon);

                try fields.append(self.allocator, .{
                    .attrs = cattrs,
                    .field_type = ftype,
                    .name = try self.allocator.dupe(u8, fname.text),
                });
                cattrs = &.{};
                continue;
            }
            if (self.match(.kw_case)) {
                const expr = try self.parseExprUntil(&.{.colon});
                _ = try self.expect(.colon);
                var field: ?ast.StructField = null;
                if (!self.match(.semicolon)) {
                    var ftype = try self.parseTypeRef();
                    errdefer ftype.deinit(self.allocator);
                    const fname = try self.expectIdentLike();
                    ftype.array_dims = try self.parseArrayDims();
                    _ = try self.expect(.semicolon);
                    field = .{
                        .field_type = ftype,
                        .name = try self.allocator.dupe(u8, fname.text),
                    };
                }
                try cases.append(self.allocator, .{ .case_expr = expr.text, .field = field });
                continue;
            }
            if (self.match(.kw_default)) {
                _ = try self.expect(.colon);
                var field: ?ast.StructField = null;
                if (!self.match(.semicolon)) {
                    var ftype = try self.parseTypeRef();
                    errdefer ftype.deinit(self.allocator);
                    const fname = try self.expectIdentLike();
                    ftype.array_dims = try self.parseArrayDims();
                    _ = try self.expect(.semicolon);
                    field = .{
                        .field_type = ftype,
                        .name = try self.allocator.dupe(u8, fname.text),
                    };
                }
                try cases.append(self.allocator, .{ .case_expr = null, .field = field });
                continue;
            }

            var ftype = try self.parseTypeRef();
            errdefer ftype.deinit(self.allocator);
            const fname = try self.expectIdentLike();
            ftype.array_dims = try self.parseArrayDims();
            _ = try self.expect(.semicolon);
            try fields.append(self.allocator, .{
                .field_type = ftype,
                .name = try self.allocator.dupe(u8, fname.text),
            });
        }
        _ = try self.expect(.rbrace);

        return .{
            .attrs = attrs,
            .tag = tag,
            .typedef_name = typedef_name,
            .switch_type = switch_type,
            .switch_name = switch_name,
            .cases = if (cases.items.len > 0) try cases.toOwnedSlice(self.allocator) else blk: {
                cases.deinit(self.allocator);
                break :blk &.{};
            },
            .fields = if (fields.items.len > 0) try fields.toOwnedSlice(self.allocator) else blk: {
                fields.deinit(self.allocator);
                break :blk &.{};
            },
        };
    }

    fn parseTypedefInto(self: *Parser, attrs: []ast.Attr, dest: *std.ArrayList(ast.Decl)) ParseError!void {
        _ = self.advance(); // typedef
        var inner_attrs = try self.parseAttrBlocks();
        defer if (inner_attrs.len > 0) ast.freeAttrs(self.allocator, inner_attrs);

        // Merge outer and inner attrs
        var merged_attrs: []ast.Attr = attrs;
        if (inner_attrs.len > 0) {
            var combined: std.ArrayList(ast.Attr) = .empty;
            errdefer combined.deinit(self.allocator);
            try combined.appendSlice(self.allocator, attrs);
            try combined.appendSlice(self.allocator, inner_attrs);
            if (attrs.len > 0) self.allocator.free(attrs);
            self.allocator.free(inner_attrs);
            inner_attrs = &.{};
            merged_attrs = try combined.toOwnedSlice(self.allocator);
        }

        if (self.peek().kind == .kw_struct and (self.peekAt(1).kind == .lbrace or self.peekAt(2).kind == .lbrace)) {
            var st = try self.parseStruct(merged_attrs, null);
            errdefer st.deinit(self.allocator);
            const alias_tok = try self.expectIdentLike();
            const primary = try self.allocator.dupe(u8, alias_tok.text);
            st.typedef_name = primary;
            try dest.append(self.allocator, .{ .struct_def = st });

            // Handle additional comma-separated pointer aliases: `, *PFOO`
            while (self.match(.comma)) {
                var pdepth: u8 = 0;
                while (self.match(.star)) pdepth +|= 1;
                const extra = try self.expectIdentLike();
                try dest.append(self.allocator, .{ .typedef_def = .{
                    .target_type = .{
                        .base = try self.allocator.dupe(u8, primary),
                        .pointer_depth = pdepth,
                    },
                    .alias = try self.allocator.dupe(u8, extra.text),
                } });
            }
            _ = try self.expect(.semicolon);
            return;
        }

        if (self.peek().kind == .kw_enum and (self.peekAt(1).kind == .lbrace or self.peekAt(2).kind == .lbrace)) {
            var en = try self.parseEnum(merged_attrs, null);
            errdefer en.deinit(self.allocator);
            const alias_tok = try self.expectIdentLike();
            const primary = try self.allocator.dupe(u8, alias_tok.text);
            en.typedef_name = primary;
            try dest.append(self.allocator, .{ .enum_def = en });
            while (self.match(.comma)) {
                var pdepth: u8 = 0;
                while (self.match(.star)) pdepth +|= 1;
                const extra = try self.expectIdentLike();
                try dest.append(self.allocator, .{ .typedef_def = .{
                    .target_type = .{
                        .base = try self.allocator.dupe(u8, primary),
                        .pointer_depth = pdepth,
                    },
                    .alias = try self.allocator.dupe(u8, extra.text),
                } });
            }
            _ = try self.expect(.semicolon);
            return;
        }

        if (self.peek().kind == .kw_union and (self.peekAt(1).kind == .lbrace or self.peekAt(2).kind == .lbrace or self.peekAt(1).kind == .kw_switch or self.peekAt(2).kind == .kw_switch)) {
            var un = try self.parseUnion(merged_attrs, null);
            errdefer un.deinit(self.allocator);
            const alias_tok = try self.expectIdentLike();
            const primary = try self.allocator.dupe(u8, alias_tok.text);
            un.typedef_name = primary;
            try dest.append(self.allocator, .{ .union_def = un });
            while (self.match(.comma)) {
                var pdepth: u8 = 0;
                while (self.match(.star)) pdepth +|= 1;
                const extra = try self.expectIdentLike();
                try dest.append(self.allocator, .{ .typedef_def = .{
                    .target_type = .{
                        .base = try self.allocator.dupe(u8, primary),
                        .pointer_depth = pdepth,
                    },
                    .alias = try self.allocator.dupe(u8, extra.text),
                } });
            }
            _ = try self.expect(.semicolon);
            return;
        }

        var base_type = try self.parseTypeRef();
        errdefer base_type.deinit(self.allocator);

        const first_alias = try self.expectIdentLike();
        base_type.array_dims = try self.parseArrayDims();
        const saved_base = try self.allocator.dupe(u8, base_type.base);
        defer self.allocator.free(saved_base);
        const saved_const = base_type.is_const;

        try dest.append(self.allocator, .{ .typedef_def = .{
            .attrs = merged_attrs,
            .target_type = base_type,
            .alias = try self.allocator.dupe(u8, first_alias.text),
        } });

        while (self.match(.comma)) {
            var pdepth: u8 = 0;
            while (self.match(.star)) pdepth +|= 1;
            const extra = try self.expectIdentLike();
            const extra_dims = try self.parseArrayDims();
            try dest.append(self.allocator, .{ .typedef_def = .{
                .target_type = .{
                    .base = try self.allocator.dupe(u8, saved_base),
                    .is_const = saved_const,
                    .pointer_depth = pdepth,
                    .array_dims = extra_dims,
                },
                .alias = try self.allocator.dupe(u8, extra.text),
            } });
        }
        _ = try self.expect(.semicolon);
    }

    fn parseConst(self: *Parser, attrs: []ast.Attr) ParseError!ast.ConstDef {
        _ = self.advance(); // const
        var ctype = try self.parseTypeRef();
        errdefer ctype.deinit(self.allocator);
        const name_tok = try self.expectIdentLike();
        const name = try self.allocator.dupe(u8, name_tok.text);
        errdefer self.allocator.free(name);
        _ = try self.expect(.equal);
        const expr = try self.parseExprUntil(&.{.semicolon});
        _ = try self.expect(.semicolon);
        return .{
            .attrs = attrs,
            .const_type = ctype,
            .name = name,
            .value = expr.text,
        };
    }

    const ParsedExpr = struct {
        text: []u8,
        int_val: ?i64,
    };

    fn parseExprUntil(self: *Parser, terminators: []const TokenKind) ParseError!ParsedExpr {
        var buf: std.ArrayList(u8) = .empty;
        errdefer buf.deinit(self.allocator);

        var paren_depth: usize = 0;
        var token_count: usize = 0;
        var single_int: ?i64 = null;
        var saw_minus = false;

        while (self.peek().kind != .eof) {
            const tk = self.peek();
            if (paren_depth == 0) {
                var stop = false;
                for (terminators) |term| {
                    if (tk.kind == term) {
                        stop = true;
                        break;
                    }
                }
                if (stop) break;
            }
            const cur = self.advance();
            if (cur.kind == .lparen) paren_depth += 1;
            if (cur.kind == .rparen and paren_depth > 0) paren_depth -= 1;

            if (token_count == 0 and cur.kind == .minus) {
                saw_minus = true;
            } else if ((token_count == 0 and cur.kind == .int_lit) or (token_count == 1 and saw_minus and cur.kind == .int_lit)) {
                single_int = if (saw_minus) -cur.int_val else cur.int_val;
            } else {
                single_int = null;
            }
            token_count += 1;

            if (cur.kind == .string_lit) {
                try buf.append(self.allocator, '"');
                try buf.appendSlice(self.allocator, cur.text);
                try buf.append(self.allocator, '"');
            } else {
                if (buf.items.len > 0 and cur.kind != .rparen and buf.items[buf.items.len - 1] != '(' and buf.items[buf.items.len - 1] != '-') {
                    try buf.append(self.allocator, ' ');
                }
                try buf.appendSlice(self.allocator, cur.text);
            }
        }

        return .{
            .text = try buf.toOwnedSlice(self.allocator),
            .int_val = single_int,
        };
    }
};

pub fn parseTokens(allocator: std.mem.Allocator, tokens: []const Token) ParseError!ast.IdlUnit {
    var p = Parser{
        .allocator = allocator,
        .tokens = tokens,
    };
    return try p.parseUnit();
}

pub fn parseSource(allocator: std.mem.Allocator, source: []const u8, pp_opts: lexer.PreprocessOptions) !ast.IdlUnit {
    const pp = try lexer.preprocess(allocator, source, pp_opts);
    defer allocator.free(pp);

    var tl = try lexer.tokenize(allocator, pp);
    defer tl.deinit(allocator);

    return try parseTokens(allocator, tl.tokens);
}

test "parser: full COM interface, dispinterface, coclass, library, struct, enum, union, typedef, const" {
    const allocator = std.testing.allocator;
    const src =
        \\import "unknwn.idl";
        \\cpp_quote("#define VODKA_COM_READY 1")
        \\
        \\typedef [v1_enum] enum _Color {
        \\    ColorRed = 1,
        \\    ColorGreen,
        \\    ColorBlue = 0x10
        \\} Color;
        \\
        \\typedef struct _Point {
        \\    long x;
        \\    long y;
        \\} Point, *PPoint;
        \\
        \\typedef union _Data switch (long kind) u {
        \\    case 1: long i;
        \\    default: double d;
        \\} Data;
        \\
        \\const long MAX_ITEMS = 256;
        \\
        \\interface IWidget;
        \\
        \\[
        \\    object,
        \\    dual,
        \\    oleautomation,
        \\    uuid(11223344-5566-7788-99aa-bbccddeeff00),
        \\    pointer_default(unique)
        \\]
        \\interface IWidget : IDispatch {
        \\    [propget, id(1), helpstring("Widget name")]
        \\    HRESULT Name([out, retval] BSTR *outName);
        \\    [id(2)]
        \\    HRESULT SetItems([in] long count, [in, size_is(count)] long *items);
        \\};
        \\
        \\[
        \\    uuid(aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee),
        \\    version(1.2),
        \\    helpstring("Widget Type Library")
        \\]
        \\library WidgetLib {
        \\    importlib("stdole2.tlb");
        \\    [uuid(99999999-8888-7777-6666-555555555555)]
        \\    dispinterface DWidgetEvents {
        \\        properties:
        \\            [id(1)] long Ready;
        \\        methods:
        \\            [id(2)] void OnChanged([in] long code);
        \\    };
        \\    [uuid(fedcba98-7654-3210-fedc-ba9876543210)]
        \\    coclass Widget {
        \\        [default] interface IWidget;
        \\        [default, source] dispinterface DWidgetEvents;
        \\    };
        \\};
    ;

    var unit = try parseSource(allocator, src, .{});
    defer unit.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 10), unit.decls.items.len);
    try std.testing.expect(unit.decls.items[0] == .import_stmt);
    try std.testing.expectEqualStrings("unknwn.idl", unit.decls.items[0].import_stmt);
    try std.testing.expect(unit.decls.items[1] == .cpp_quote);
    try std.testing.expect(unit.decls.items[2] == .enum_def);
    try std.testing.expectEqual(@as(usize, 3), unit.decls.items[2].enum_def.items.len);
    try std.testing.expectEqual(@as(?i64, 2), unit.decls.items[2].enum_def.items[1].int_value);
    try std.testing.expect(unit.decls.items[3] == .struct_def);
    try std.testing.expect(unit.decls.items[4] == .typedef_def); // *PPoint
    try std.testing.expect(unit.decls.items[5] == .union_def);
    try std.testing.expect(unit.decls.items[6] == .const_def);
    try std.testing.expect(unit.decls.items[7] == .interface_def);
    try std.testing.expect(unit.decls.items[7].interface_def.is_forward);
    try std.testing.expect(unit.decls.items[8] == .interface_def);
    try std.testing.expectEqual(@as(usize, 2), unit.decls.items[8].interface_def.methods.len);
    try std.testing.expect(unit.decls.items[9] == .library_def);
    try std.testing.expectEqual(@as(usize, 1), unit.decls.items[9].library_def.importlibs.len);
    try std.testing.expectEqual(@as(usize, 2), unit.decls.items[9].library_def.decls.len);
}
