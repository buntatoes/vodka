// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka IDL Compiler (vodka-idl) — C/C++ COM header (.h) code generator.

const std = @import("std");
const ast = @import("ast.zig");

fn makeGuardName(allocator: std.mem.Allocator, header_name: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    try out.appendSlice(allocator, "__");
    for (header_name) |c| {
        if ((c >= 'a' and c <= 'z')) {
            try out.append(allocator, c - 32);
        } else if ((c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9')) {
            try out.append(allocator, c);
        } else {
            try out.append(allocator, '_');
        }
    }
    try out.appendSlice(allocator, "__");
    return try out.toOwnedSlice(allocator);
}

fn idlImportToHeader(allocator: std.mem.Allocator, import_path: []const u8) ![]u8 {
    if (std.mem.endsWith(u8, import_path, ".idl") or std.mem.endsWith(u8, import_path, ".IDL")) {
        return try std.fmt.allocPrint(allocator, "{s}.h", .{import_path[0 .. import_path.len - 4]});
    }
    return try allocator.dupe(u8, import_path);
}

const BuiltinMethod = struct {
    ret: []const u8,
    name: []const u8,
    params_sig: []const u8,
    arg_names: []const u8,
};

const IUNKNOWN_METHODS = [_]BuiltinMethod{
    .{
        .ret = "HRESULT",
        .name = "QueryInterface",
        .params_sig = "REFIID riid, void **ppvObject",
        .arg_names = "riid, ppvObject",
    },
    .{
        .ret = "ULONG",
        .name = "AddRef",
        .params_sig = "",
        .arg_names = "",
    },
    .{
        .ret = "ULONG",
        .name = "Release",
        .params_sig = "",
        .arg_names = "",
    },
};

const IDISPATCH_METHODS = [_]BuiltinMethod{
    .{
        .ret = "HRESULT",
        .name = "GetTypeInfoCount",
        .params_sig = "UINT *pctinfo",
        .arg_names = "pctinfo",
    },
    .{
        .ret = "HRESULT",
        .name = "GetTypeInfo",
        .params_sig = "UINT iTInfo, LCID lcid, ITypeInfo **ppTInfo",
        .arg_names = "iTInfo, lcid, ppTInfo",
    },
    .{
        .ret = "HRESULT",
        .name = "GetIDsOfNames",
        .params_sig = "REFIID riid, LPOLESTR *rgszNames, UINT cNames, LCID lcid, DISPID *rgDispId",
        .arg_names = "riid, rgszNames, cNames, lcid, rgDispId",
    },
    .{
        .ret = "HRESULT",
        .name = "Invoke",
        .params_sig = "DISPID dispIdMember, REFIID riid, LCID lcid, WORD wFlags, DISPPARAMS *pDispParams, VARIANT *pVarResult, EXCEPINFO *pExcepInfo, UINT *puArgErr",
        .arg_names = "dispIdMember, riid, lcid, wFlags, pDispParams, pVarResult, pExcepInfo, puArgErr",
    },
};

fn findInterfaceInDecls(decls: []const ast.Decl, name: []const u8) ?*const ast.InterfaceDef {
    for (decls) |*d| {
        switch (d.*) {
            .interface_def => |*iface| {
                if (!iface.is_forward and std.mem.eql(u8, iface.name, name)) return iface;
            },
            .library_def => |*lib| {
                if (findInterfaceInDecls(lib.decls, name)) |found| return found;
            },
            else => {},
        }
    }
    return null;
}

fn appendFmt(allocator: std.mem.Allocator, out: *std.ArrayList(u8), comptime fmt: []const u8, args: anytype) !void {
    const s = try std.fmt.allocPrint(allocator, fmt, args);
    defer allocator.free(s);
    try out.appendSlice(allocator, s);
}

fn emitForwardDecls(
    allocator: std.mem.Allocator,
    out: *std.ArrayList(u8),
    decls: []const ast.Decl,
    emitted: *std.StringHashMap(void),
) !void {
    for (decls) |d| {
        switch (d) {
            .interface_def => |iface| {
                if (!emitted.contains(iface.name)) {
                    try emitted.put(iface.name, {});
                    try appendFmt(allocator, out,
                        \\#ifndef __{s}_FWD_DEFINED__
                        \\#define __{s}_FWD_DEFINED__
                        \\typedef interface {s} {s};
                        \\#ifdef __cplusplus
                        \\interface {s};
                        \\#endif
                        \\#endif
                        \\
                        \\
                    , .{ iface.name, iface.name, iface.name, iface.name, iface.name });
                }
            },
            .coclass_def => |cc| {
                if (!emitted.contains(cc.name)) {
                    try emitted.put(cc.name, {});
                    try appendFmt(allocator, out,
                        \\#ifndef __{s}_FWD_DEFINED__
                        \\#define __{s}_FWD_DEFINED__
                        \\#ifdef __cplusplus
                        \\typedef class {s} {s};
                        \\#else
                        \\typedef struct {s} {s};
                        \\#endif
                        \\#endif
                        \\
                        \\
                    , .{ cc.name, cc.name, cc.name, cc.name, cc.name, cc.name });
                }
            },
            .library_def => |lib| {
                try emitForwardDecls(allocator, out, lib.decls, emitted);
            },
            else => {},
        }
    }
}

fn emitStruct(allocator: std.mem.Allocator, out: *std.ArrayList(u8), st: ast.StructDef) !void {
    if (st.typedef_name != null) try out.appendSlice(allocator, "typedef ");
    try out.appendSlice(allocator, "struct");
    if (st.tag) |tag| {
        try appendFmt(allocator, out, " {s}", .{tag});
    }
    try out.appendSlice(allocator, " {\n");
    for (st.fields) |f| {
        const decl = try f.field_type.formatC(allocator, f.name);
        defer allocator.free(decl);
        if (f.bitfield) |bf| {
            try appendFmt(allocator, out, "    {s} : {d};\n", .{ decl, bf });
        } else {
            try appendFmt(allocator, out, "    {s};\n", .{decl});
        }
    }
    if (st.typedef_name) |tn| {
        try appendFmt(allocator, out, "}} {s};\n\n", .{tn});
    } else {
        try out.appendSlice(allocator, "};\n\n");
    }
}

fn emitEnum(allocator: std.mem.Allocator, out: *std.ArrayList(u8), en: ast.EnumDef) !void {
    if (en.typedef_name != null) try out.appendSlice(allocator, "typedef ");
    try out.appendSlice(allocator, "enum");
    if (en.tag) |tag| {
        try appendFmt(allocator, out, " {s}", .{tag});
    }
    try out.appendSlice(allocator, " {\n");
    for (en.items, 0..) |item, idx| {
        const comma = if (idx + 1 < en.items.len) "," else "";
        if (item.value) |val| {
            try appendFmt(allocator, out, "    {s} = {s}{s}\n", .{ item.name, val, comma });
        } else {
            try appendFmt(allocator, out, "    {s}{s}\n", .{ item.name, comma });
        }
    }
    if (en.typedef_name) |tn| {
        try appendFmt(allocator, out, "}} {s};\n\n", .{tn});
    } else {
        try out.appendSlice(allocator, "};\n\n");
    }
}

fn emitUnion(allocator: std.mem.Allocator, out: *std.ArrayList(u8), un: ast.UnionDef) !void {
    if (un.typedef_name != null) try out.appendSlice(allocator, "typedef ");
    if (un.switch_type) |st| {
        const st_str = try st.formatC(allocator, un.switch_name);
        defer allocator.free(st_str);
        try out.appendSlice(allocator, "struct");
        if (un.tag) |tag| try appendFmt(allocator, out, " {s}", .{tag});
        try appendFmt(allocator, out, " {{\n    {s};\n    union {{\n", .{st_str});
        for (un.cases) |c| {
            if (c.field) |f| {
                const fstr = try f.field_type.formatC(allocator, f.name);
                defer allocator.free(fstr);
                try appendFmt(allocator, out, "        {s};\n", .{fstr});
            }
        }
        for (un.fields) |f| {
            const fstr = try f.field_type.formatC(allocator, f.name);
            defer allocator.free(fstr);
            try appendFmt(allocator, out, "        {s};\n", .{fstr});
        }
        try out.appendSlice(allocator, "    } tagged_union;\n");
    } else {
        try out.appendSlice(allocator, "union");
        if (un.tag) |tag| try appendFmt(allocator, out, " {s}", .{tag});
        try out.appendSlice(allocator, " {\n");
        for (un.fields) |f| {
            const fstr = try f.field_type.formatC(allocator, f.name);
            defer allocator.free(fstr);
            try appendFmt(allocator, out, "    {s};\n", .{fstr});
        }
        for (un.cases) |c| {
            if (c.field) |f| {
                const fstr = try f.field_type.formatC(allocator, f.name);
                defer allocator.free(fstr);
                try appendFmt(allocator, out, "    {s};\n", .{fstr});
            }
        }
    }
    if (un.typedef_name) |tn| {
        try appendFmt(allocator, out, "}} {s};\n\n", .{tn});
    } else {
        try out.appendSlice(allocator, "};\n\n");
    }
}

fn emitMethodParams(allocator: std.mem.Allocator, out: *std.ArrayList(u8), params: []const ast.ParamDef, with_leading_comma: bool) !void {
    for (params, 0..) |p, idx| {
        if (idx > 0 or with_leading_comma) try out.appendSlice(allocator, ", ");
        const pstr = try p.param_type.formatC(allocator, p.name);
        defer allocator.free(pstr);
        try out.appendSlice(allocator, pstr);
    }
}

fn emitInheritedVtblSlots(
    allocator: std.mem.Allocator,
    out: *std.ArrayList(u8),
    unit: *const ast.IdlUnit,
    iface_name: []const u8,
    base_name: ?[]const u8,
    depth: usize,
) !void {
    if (depth > 16) return;
    const base = base_name orelse return;
    if (std.mem.eql(u8, base, "IUnknown")) {
        for (IUNKNOWN_METHODS) |m| {
            if (m.params_sig.len > 0) {
                try appendFmt(allocator, out, "        {s} (STDMETHODCALLTYPE *{s})({s} *This, {s});\n", .{ m.ret, m.name, iface_name, m.params_sig });
            } else {
                try appendFmt(allocator, out, "        {s} (STDMETHODCALLTYPE *{s})({s} *This);\n", .{ m.ret, m.name, iface_name });
            }
        }
        return;
    }
    if (std.mem.eql(u8, base, "IDispatch")) {
        try emitInheritedVtblSlots(allocator, out, unit, iface_name, "IUnknown", depth + 1);
        for (IDISPATCH_METHODS) |m| {
            try appendFmt(allocator, out, "        {s} (STDMETHODCALLTYPE *{s})({s} *This, {s});\n", .{ m.ret, m.name, iface_name, m.params_sig });
        }
        return;
    }
    if (findInterfaceInDecls(unit.decls.items, base)) |parent| {
        try emitInheritedVtblSlots(allocator, out, unit, iface_name, parent.base, depth + 1);
        for (parent.methods) |m| {
            const ret = try m.return_type.formatC(allocator, null);
            defer allocator.free(ret);
            try appendFmt(allocator, out, "        {s} (STDMETHODCALLTYPE *{s})({s} *This", .{ ret, m.name, iface_name });
            try emitMethodParams(allocator, out, m.params, true);
            try out.appendSlice(allocator, ");\n");
        }
    } else {
        // Fallback: assume COM root inherits IUnknown
        try emitInheritedVtblSlots(allocator, out, unit, iface_name, "IUnknown", depth + 1);
    }
}

fn emitInheritedCobjMacros(
    allocator: std.mem.Allocator,
    out: *std.ArrayList(u8),
    unit: *const ast.IdlUnit,
    iface_name: []const u8,
    base_name: ?[]const u8,
    depth: usize,
) !void {
    if (depth > 16) return;
    const base = base_name orelse return;
    if (std.mem.eql(u8, base, "IUnknown")) {
        for (IUNKNOWN_METHODS) |m| {
            if (m.arg_names.len > 0) {
                try appendFmt(allocator, out, "#define {s}_{s}(This, {s}) (This)->lpVtbl->{s}(This, {s})\n", .{ iface_name, m.name, m.arg_names, m.name, m.arg_names });
            } else {
                try appendFmt(allocator, out, "#define {s}_{s}(This) (This)->lpVtbl->{s}(This)\n", .{ iface_name, m.name, m.name });
            }
        }
        return;
    }
    if (std.mem.eql(u8, base, "IDispatch")) {
        try emitInheritedCobjMacros(allocator, out, unit, iface_name, "IUnknown", depth + 1);
        for (IDISPATCH_METHODS) |m| {
            try appendFmt(allocator, out, "#define {s}_{s}(This, {s}) (This)->lpVtbl->{s}(This, {s})\n", .{ iface_name, m.name, m.arg_names, m.name, m.arg_names });
        }
        return;
    }
    if (findInterfaceInDecls(unit.decls.items, base)) |parent| {
        try emitInheritedCobjMacros(allocator, out, unit, iface_name, parent.base, depth + 1);
        for (parent.methods) |m| {
            try emitSingleCobjMacro(allocator, out, iface_name, m);
        }
    } else {
        try emitInheritedCobjMacros(allocator, out, unit, iface_name, "IUnknown", depth + 1);
    }
}

fn emitSingleCobjMacro(allocator: std.mem.Allocator, out: *std.ArrayList(u8), iface_name: []const u8, m: ast.MethodDef) !void {
    if (m.params.len == 0) {
        try appendFmt(allocator, out, "#define {s}_{s}(This) (This)->lpVtbl->{s}(This)\n", .{ iface_name, m.name, m.name });
        return;
    }
    var arg_list: std.ArrayList(u8) = .empty;
    defer arg_list.deinit(allocator);
    for (m.params, 0..) |p, idx| {
        if (idx > 0) try arg_list.appendSlice(allocator, ", ");
        try arg_list.appendSlice(allocator, p.name);
    }
    try appendFmt(allocator, out, "#define {s}_{s}(This, {s}) (This)->lpVtbl->{s}(This, {s})\n", .{
        iface_name,
        m.name,
        arg_list.items,
        m.name,
        arg_list.items,
    });
}

fn emitInterface(allocator: std.mem.Allocator, out: *std.ArrayList(u8), unit: *const ast.IdlUnit, iface: ast.InterfaceDef) !void {
    if (iface.is_forward) return;

    const iid_prefix = if (iface.is_dispinterface) "DIID" else "IID";
    try appendFmt(allocator, out, "#ifndef __{s}_INTERFACE_DEFINED__\n#define __{s}_INTERFACE_DEFINED__\n\n", .{ iface.name, iface.name });

    // Nested declarations inside interface scope
    for (iface.decls) |d| {
        try emitDecl(allocator, out, unit, d);
    }

    if (ast.findUuid(iface.attrs)) |guid| {
        const cargs = try guid.formatCArgs(allocator);
        defer allocator.free(cargs);
        try appendFmt(allocator, out, "DEFINE_GUID({s}_{s}, {s});\n", .{ iid_prefix, iface.name, cargs });
    }
    try appendFmt(allocator, out, "EXTERN_C const IID {s}_{s};\n\n", .{ iid_prefix, iface.name });

    // C++ pure virtual class definition
    try out.appendSlice(allocator, "#if defined(__cplusplus) && !defined(CINTERFACE)\n");
    if (ast.findUuid(iface.attrs)) |guid| {
        var gbuf: [36]u8 = undefined;
        try appendFmt(allocator, out, "MIDL_INTERFACE(\"{s}\")\n", .{guid.formatCanonical(&gbuf)});
    }
    if (iface.base) |base| {
        try appendFmt(allocator, out, "{s} : public {s}\n{{\n", .{ iface.name, base });
    } else if (iface.is_dispinterface) {
        try appendFmt(allocator, out, "{s} : public IDispatch\n{{\n", .{iface.name});
    } else {
        try appendFmt(allocator, out, "struct {s}\n{{\n", .{iface.name});
    }
    if (!iface.is_dispinterface) {
        for (iface.methods) |m| {
            const ret = try m.return_type.formatC(allocator, null);
            defer allocator.free(ret);
            try appendFmt(allocator, out, "    virtual {s} STDMETHODCALLTYPE {s}(", .{ ret, m.name });
            try emitMethodParams(allocator, out, m.params, false);
            try out.appendSlice(allocator, ") = 0;\n");
        }
    }
    try out.appendSlice(allocator, "};\n");

    // C vtable definition
    try out.appendSlice(allocator, "#else\n");
    try appendFmt(allocator, out, "typedef struct {s}Vtbl {{\n    BEGIN_INTERFACE\n", .{iface.name});
    if (iface.is_dispinterface) {
        try emitInheritedVtblSlots(allocator, out, unit, iface.name, "IDispatch", 0);
    } else {
        try emitInheritedVtblSlots(allocator, out, unit, iface.name, iface.base, 0);
        for (iface.methods) |m| {
            const ret = try m.return_type.formatC(allocator, null);
            defer allocator.free(ret);
            try appendFmt(allocator, out, "        {s} (STDMETHODCALLTYPE *{s})({s} *This", .{ ret, m.name, iface.name });
            try emitMethodParams(allocator, out, m.params, true);
            try out.appendSlice(allocator, ");\n");
        }
    }
    try appendFmt(allocator, out,
        \\    END_INTERFACE
        \\}} {s}Vtbl;
        \\
        \\interface {s} {{
        \\    CONST_VTBL {s}Vtbl *lpVtbl;
        \\}};
        \\
        \\#ifdef COBJMACROS
        \\
    , .{ iface.name, iface.name, iface.name });

    if (iface.is_dispinterface) {
        try emitInheritedCobjMacros(allocator, out, unit, iface.name, "IDispatch", 0);
    } else {
        try emitInheritedCobjMacros(allocator, out, unit, iface.name, iface.base, 0);
        for (iface.methods) |m| {
            try emitSingleCobjMacro(allocator, out, iface.name, m);
        }
    }
    try out.appendSlice(allocator, "#endif /* COBJMACROS */\n#endif /* __cplusplus */\n\n");
    try appendFmt(allocator, out, "#endif /* __{s}_INTERFACE_DEFINED__ */\n\n", .{iface.name});
}

fn emitDecl(allocator: std.mem.Allocator, out: *std.ArrayList(u8), unit: *const ast.IdlUnit, decl: ast.Decl) anyerror!void {
    switch (decl) {
        .import_stmt => |imp| {
            const hdr = try idlImportToHeader(allocator, imp);
            defer allocator.free(hdr);
            try appendFmt(allocator, out, "#include \"{s}\"\n", .{hdr});
        },
        .importlib_stmt => {},
        .cpp_quote => |line| {
            try appendFmt(allocator, out, "{s}\n", .{line});
        },
        .struct_def => |st| try emitStruct(allocator, out, st),
        .enum_def => |en| try emitEnum(allocator, out, en),
        .union_def => |un| try emitUnion(allocator, out, un),
        .typedef_def => |td| {
            const decl_str = try td.target_type.formatC(allocator, td.alias);
            defer allocator.free(decl_str);
            try appendFmt(allocator, out, "typedef {s};\n", .{decl_str});
        },
        .const_def => |cd| {
            try appendFmt(allocator, out, "#define {s} ({s})\n", .{ cd.name, cd.value });
        },
        .interface_def => |iface| try emitInterface(allocator, out, unit, iface),
        .coclass_def => |cc| {
            if (ast.findUuid(cc.attrs)) |guid| {
                const cargs = try guid.formatCArgs(allocator);
                defer allocator.free(cargs);
                try appendFmt(allocator, out, "DEFINE_GUID(CLSID_{s}, {s});\n", .{ cc.name, cargs });
            }
            try appendFmt(allocator, out, "EXTERN_C const CLSID CLSID_{s};\n\n", .{cc.name});
        },
        .module_def => |mod| {
            for (mod.consts) |cd| {
                try appendFmt(allocator, out, "#define {s} ({s})\n", .{ cd.name, cd.value });
            }
            for (mod.methods) |m| {
                const ret = try m.return_type.formatC(allocator, null);
                defer allocator.free(ret);
                try appendFmt(allocator, out, "{s} STDMETHODCALLTYPE {s}(", .{ ret, m.name });
                try emitMethodParams(allocator, out, m.params, false);
                try out.appendSlice(allocator, ");\n");
            }
            try out.append(allocator, '\n');
        },
        .library_def => |lib| {
            try appendFmt(allocator, out, "#ifndef __{s}_LIBRARY_DEFINED__\n#define __{s}_LIBRARY_DEFINED__\n\n", .{ lib.name, lib.name });
            if (ast.findUuid(lib.attrs)) |guid| {
                const cargs = try guid.formatCArgs(allocator);
                defer allocator.free(cargs);
                try appendFmt(allocator, out, "DEFINE_GUID(LIBID_{s}, {s});\n", .{ lib.name, cargs });
            }
            try appendFmt(allocator, out, "EXTERN_C const GUID LIBID_{s};\n\n", .{lib.name});
            for (lib.decls) |sub| {
                try emitDecl(allocator, out, unit, sub);
            }
            try appendFmt(allocator, out, "#endif /* __{s}_LIBRARY_DEFINED__ */\n\n", .{lib.name});
        },
    }
}

/// Generate a complete C/C++ COM header (`.h`) from a parsed `IdlUnit`.
pub fn emitHeader(allocator: std.mem.Allocator, unit: *const ast.IdlUnit, header_name: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    const guard = try makeGuardName(allocator, header_name);
    defer allocator.free(guard);

    try appendFmt(allocator, &out,
        \\/* Autogenerated by vodka-idl -- do not edit */
        \\
        \\#ifndef {s}
        \\#define {s}
        \\
        \\#include <rpc.h>
        \\#include <rpcndr.h>
        \\
        \\#ifndef COM_NO_WINDOWS_H
        \\#include <windows.h>
        \\#include <ole2.h>
        \\#endif
        \\
        \\#ifdef __cplusplus
        \\extern "C" {{
        \\#endif
        \\
        \\
    , .{ guard, guard });

    // Emit forward declarations for all interfaces and coclasses
    var emitted = std.StringHashMap(void).init(allocator);
    defer emitted.deinit();
    try emitForwardDecls(allocator, &out, unit.decls.items, &emitted);

    // Emit all declarations in order
    for (unit.decls.items) |decl| {
        try emitDecl(allocator, &out, unit, decl);
    }

    try appendFmt(allocator, &out,
        \\#ifdef __cplusplus
        \\}}
        \\#endif
        \\
        \\#endif /* {s} */
        \\
    , .{guard});

    return try out.toOwnedSlice(allocator);
}

test "header_gen: emits C++ MIDL_INTERFACE, C Vtbl, COBJMACROS, DEFINE_GUID, and cpp_quote" {
    const allocator = std.testing.allocator;
    const parser = @import("parser.zig");

    const src =
        \\cpp_quote("/* Custom header banner */")
        \\typedef struct _MyRect { long left; long top; } MyRect;
        \\[object, uuid(01020304-0506-0708-090a-0b0c0d0e0f10)]
        \\interface ICalc : IUnknown {
        \\    HRESULT Add([in] long a, [in] long b, [out, retval] long *sum);
        \\};
    ;
    var unit = try parser.parseSource(allocator, src, .{});
    defer unit.deinit(allocator);

    const hdr = try emitHeader(allocator, &unit, "calc.h");
    defer allocator.free(hdr);

    try std.testing.expect(std.mem.indexOf(u8, hdr, "#ifndef __CALC_H__") != null);
    try std.testing.expect(std.mem.indexOf(u8, hdr, "/* Custom header banner */") != null);
    try std.testing.expect(std.mem.indexOf(u8, hdr, "EXTERN_C const IID IID_ICalc;") != null);
    try std.testing.expect(std.mem.indexOf(u8, hdr, "MIDL_INTERFACE(\"01020304-0506-0708-090a-0b0c0d0e0f10\")") != null);
    try std.testing.expect(std.mem.indexOf(u8, hdr, "virtual HRESULT STDMETHODCALLTYPE Add(long a, long b, long *sum) = 0;") != null);
    try std.testing.expect(std.mem.indexOf(u8, hdr, "typedef struct ICalcVtbl") != null);
    try std.testing.expect(std.mem.indexOf(u8, hdr, "#define ICalc_QueryInterface(This, riid, ppvObject)") != null);
    try std.testing.expect(std.mem.indexOf(u8, hdr, "#define ICalc_Add(This, a, b, sum) (This)->lpVtbl->Add(This, a, b, sum)") != null);
}
