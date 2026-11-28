// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// vodka-winapi: Win32 / Win64 / NT Native API type system & ABI layout table.

const std = @import("std");

pub const TargetAbi = enum {
    x86_win32,
    x86_64_win64,
    aarch64_win64,

    pub fn is64Bit(self: TargetAbi) bool {
        return switch (self) {
            .x86_win32 => false,
            .x86_64_win64, .aarch64_win64 => true,
        };
    }

    pub fn pointerSize(self: TargetAbi) u32 {
        return if (self.is64Bit()) 8 else 4;
    }

    pub fn name(self: TargetAbi) []const u8 {
        return switch (self) {
            .x86_win32 => "x86_win32",
            .x86_64_win64 => "x86_64_win64",
            .aarch64_win64 => "aarch64_win64",
        };
    }

    pub fn fromString(s: []const u8) ?TargetAbi {
        if (std.ascii.eqlIgnoreCase(s, "x86") or
            std.ascii.eqlIgnoreCase(s, "i386") or
            std.ascii.eqlIgnoreCase(s, "win32") or
            std.ascii.eqlIgnoreCase(s, "x86_win32"))
        {
            return .x86_win32;
        }
        if (std.ascii.eqlIgnoreCase(s, "x64") or
            std.ascii.eqlIgnoreCase(s, "x86_64") or
            std.ascii.eqlIgnoreCase(s, "amd64") or
            std.ascii.eqlIgnoreCase(s, "win64") or
            std.ascii.eqlIgnoreCase(s, "x86_64_win64"))
        {
            return .x86_64_win64;
        }
        if (std.ascii.eqlIgnoreCase(s, "arm64") or
            std.ascii.eqlIgnoreCase(s, "aarch64") or
            std.ascii.eqlIgnoreCase(s, "aarch64_win64"))
        {
            return .aarch64_win64;
        }
        return null;
    }
};

pub const CallingConv = enum {
    winapi,
    stdcall,
    cdecl,
    fastcall,
    thiscall,
    varargs,
    c,

    pub fn name(self: CallingConv) []const u8 {
        return switch (self) {
            .winapi => "winapi",
            .stdcall => "stdcall",
            .cdecl => "cdecl",
            .fastcall => "fastcall",
            .thiscall => "thiscall",
            .varargs => "varargs",
            .c => "c",
        };
    }

    pub fn isWin32Standard(self: CallingConv) bool {
        return switch (self) {
            .winapi, .stdcall => true,
            else => false,
        };
    }

    pub fn fromString(raw: []const u8) ?CallingConv {
        const s = std.mem.trim(u8, raw, " \t\r\n.");
        if (std.ascii.eqlIgnoreCase(s, "winapi") or
            std.ascii.eqlIgnoreCase(s, "win_cc") or
            std.mem.endsWith(u8, s, ".win_cc") or
            std.ascii.eqlIgnoreCase(s, "win64_cc") or
            std.ascii.eqlIgnoreCase(s, "callback") or
            std.ascii.eqlIgnoreCase(s, "ntapi") or
            std.ascii.eqlIgnoreCase(s, "apientry") or
            std.ascii.eqlIgnoreCase(s, "stdmethodcalltype") or
            std.ascii.eqlIgnoreCase(s, "pascal") or
            std.mem.indexOf(u8, s, "x86_64_win") != null or
            std.mem.indexOf(u8, s, "x86_stdcall") != null)
        {
            return .winapi;
        }
        if (std.ascii.eqlIgnoreCase(s, "stdcall") or std.ascii.eqlIgnoreCase(s, "__stdcall")) return .stdcall;
        if (std.ascii.eqlIgnoreCase(s, "cdecl") or std.ascii.eqlIgnoreCase(s, "__cdecl")) return .cdecl;
        if (std.ascii.eqlIgnoreCase(s, "fastcall") or std.ascii.eqlIgnoreCase(s, "__fastcall")) return .fastcall;
        if (std.ascii.eqlIgnoreCase(s, "thiscall") or std.ascii.eqlIgnoreCase(s, "__thiscall")) return .thiscall;
        if (std.ascii.eqlIgnoreCase(s, "varargs")) return .varargs;
        if (std.ascii.eqlIgnoreCase(s, "c")) return .c;
        return null;
    }
};

pub const TypeKind = enum {
    void_t,
    bool_t,
    int_t,
    uint_t,
    float_t,
    ptr_t,
    handle_t,
    str_a,
    str_w,
    struct_t,
    enum_t,
    hresult_t,
    ntstatus_t,
    guid_t,
    unknown_t,
};

pub const SpecArgType = enum {
    none,
    long,
    ptr,
    str,
    wstr,
    int64,
    float,
    double,

    pub fn name(self: SpecArgType) []const u8 {
        return switch (self) {
            .none => "void",
            .long => "long",
            .ptr => "ptr",
            .str => "str",
            .wstr => "wstr",
            .int64 => "int64",
            .float => "float",
            .double => "double",
        };
    }

    pub fn fromString(raw: []const u8) ?SpecArgType {
        if (std.mem.eql(u8, raw, "long") or std.mem.eql(u8, raw, "s_long") or
            std.mem.eql(u8, raw, "word") or std.mem.eql(u8, raw, "s_word"))
        {
            return .long;
        }
        if (std.mem.eql(u8, raw, "ptr") or std.mem.eql(u8, raw, "segptr")) return .ptr;
        if (std.mem.eql(u8, raw, "str")) return .str;
        if (std.mem.eql(u8, raw, "wstr")) return .wstr;
        if (std.mem.eql(u8, raw, "int64") or std.mem.eql(u8, raw, "int128")) return .int64;
        if (std.mem.eql(u8, raw, "float")) return .float;
        if (std.mem.eql(u8, raw, "double")) return .double;
        return null;
    }

    /// Returns true if a `.spec` argument class is ABI-compatible with a source parameter's arg class.
    pub fn isCompatibleWith(spec_arg: SpecArgType, impl_arg: SpecArgType) bool {
        if (spec_arg == impl_arg) return true;
        // Pointer-like spec types (`ptr`, `str`, `wstr`) are all pointer-width values.
        const spec_is_ptr = (spec_arg == .ptr or spec_arg == .str or spec_arg == .wstr);
        const impl_is_ptr = (impl_arg == .ptr or impl_arg == .str or impl_arg == .wstr);
        if (spec_is_ptr and impl_is_ptr) {
            // `str` vs `wstr` mismatch should be flagged; `ptr` accepts any pointer/string.
            if ((spec_arg == .str and impl_arg == .wstr) or (spec_arg == .wstr and impl_arg == .str)) {
                return false;
            }
            return true;
        }
        return false;
    }
};

pub const WinTypeInfo = struct {
    name: []const u8,
    kind: TypeKind,
    size_32: u32,
    align_32: u32,
    size_64: u32,
    align_64: u32,
    spec_arg_type: SpecArgType,

    pub fn sizeFor(self: WinTypeInfo, abi: TargetAbi) u32 {
        return if (abi.is64Bit()) self.size_64 else self.size_32;
    }

    pub fn alignFor(self: WinTypeInfo, abi: TargetAbi) u32 {
        return if (abi.is64Bit()) self.align_64 else self.align_32;
    }

    pub fn isPointerSized(self: WinTypeInfo) bool {
        return self.size_32 == 4 and self.size_64 == 8;
    }
};

fn t(
    name: []const u8,
    kind: TypeKind,
    s32: u32,
    a32: u32,
    s64: u32,
    a64: u32,
    spec: SpecArgType,
) WinTypeInfo {
    return .{
        .name = name,
        .kind = kind,
        .size_32 = s32,
        .align_32 = a32,
        .size_64 = s64,
        .align_64 = a64,
        .spec_arg_type = spec,
    };
}

/// Built-in Win32 / Win64 / NT Native / COM / Zig type registry (120+ entries).
pub const builtin_types = [_]WinTypeInfo{
    // Void & Booleans
    t("void", .void_t, 0, 1, 0, 1, .none),
    t("VOID", .void_t, 0, 1, 0, 1, .none),
    t("BOOL", .bool_t, 4, 4, 4, 4, .long),
    t("DllBool", .bool_t, 4, 4, 4, 4, .long),
    t("BOOLEAN", .bool_t, 1, 1, 1, 1, .long),
    t("VARIANT_BOOL", .bool_t, 2, 2, 2, 2, .long),
    t("bool", .bool_t, 1, 1, 1, 1, .long),

    // 8-bit & character types
    t("BYTE", .uint_t, 1, 1, 1, 1, .long),
    t("UCHAR", .uint_t, 1, 1, 1, 1, .long),
    t("CHAR", .int_t, 1, 1, 1, 1, .long),
    t("CCHAR", .int_t, 1, 1, 1, 1, .long),
    t("INT8", .int_t, 1, 1, 1, 1, .long),
    t("UINT8", .uint_t, 1, 1, 1, 1, .long),
    t("u8", .uint_t, 1, 1, 1, 1, .long),
    t("i8", .int_t, 1, 1, 1, 1, .long),
    t("c_char", .int_t, 1, 1, 1, 1, .long),

    // 16-bit & wide character types
    t("WCHAR", .uint_t, 2, 2, 2, 2, .long),
    t("OLECHAR", .uint_t, 2, 2, 2, 2, .long),
    t("SHORT", .int_t, 2, 2, 2, 2, .long),
    t("USHORT", .uint_t, 2, 2, 2, 2, .long),
    t("WORD", .uint_t, 2, 2, 2, 2, .long),
    t("ATOM", .uint_t, 2, 2, 2, 2, .long),
    t("LANGID", .uint_t, 2, 2, 2, 2, .long),
    t("INT16", .int_t, 2, 2, 2, 2, .long),
    t("UINT16", .uint_t, 2, 2, 2, 2, .long),
    t("u16", .uint_t, 2, 2, 2, 2, .long),
    t("i16", .int_t, 2, 2, 2, 2, .long),
    t("c_short", .int_t, 2, 2, 2, 2, .long),
    t("c_ushort", .uint_t, 2, 2, 2, 2, .long),

    // 32-bit integers & status codes
    t("INT", .int_t, 4, 4, 4, 4, .long),
    t("UINT", .uint_t, 4, 4, 4, 4, .long),
    t("LONG", .int_t, 4, 4, 4, 4, .long),
    t("ULONG", .uint_t, 4, 4, 4, 4, .long),
    t("DWORD", .uint_t, 4, 4, 4, 4, .long),
    t("INT32", .int_t, 4, 4, 4, 4, .long),
    t("UINT32", .uint_t, 4, 4, 4, 4, .long),
    t("ULONG32", .uint_t, 4, 4, 4, 4, .long),
    t("DWORD32", .uint_t, 4, 4, 4, 4, .long),
    t("COLORREF", .uint_t, 4, 4, 4, 4, .long),
    t("LCID", .uint_t, 4, 4, 4, 4, .long),
    t("LCTYPE", .uint_t, 4, 4, 4, 4, .long),
    t("ACCESS_MASK", .uint_t, 4, 4, 4, 4, .long),
    t("REGSAM", .uint_t, 4, 4, 4, 4, .long),
    t("SECURITY_INFORMATION", .uint_t, 4, 4, 4, 4, .long),
    t("HRESULT", .hresult_t, 4, 4, 4, 4, .long),
    t("SCODE", .hresult_t, 4, 4, 4, 4, .long),
    t("NTSTATUS", .ntstatus_t, 4, 4, 4, 4, .long),
    t("LSTATUS", .int_t, 4, 4, 4, 4, .long),
    t("u32", .uint_t, 4, 4, 4, 4, .long),
    t("i32", .int_t, 4, 4, 4, 4, .long),
    t("c_int", .int_t, 4, 4, 4, 4, .long),
    t("c_uint", .uint_t, 4, 4, 4, 4, .long),
    t("c_long", .int_t, 4, 4, 4, 4, .long),
    t("c_ulong", .uint_t, 4, 4, 4, 4, .long),

    // 64-bit integers & floats
    t("LONGLONG", .int_t, 8, 8, 8, 8, .int64),
    t("ULONGLONG", .uint_t, 8, 8, 8, 8, .int64),
    t("DWORD64", .uint_t, 8, 8, 8, 8, .int64),
    t("DWORDLONG", .uint_t, 8, 8, 8, 8, .int64),
    t("QWORD", .uint_t, 8, 8, 8, 8, .int64),
    t("INT64", .int_t, 8, 8, 8, 8, .int64),
    t("UINT64", .uint_t, 8, 8, 8, 8, .int64),
    t("ULONG64", .uint_t, 8, 8, 8, 8, .int64),
    t("u64", .uint_t, 8, 8, 8, 8, .int64),
    t("i64", .int_t, 8, 8, 8, 8, .int64),
    t("FLOAT", .float_t, 4, 4, 4, 4, .float),
    t("f32", .float_t, 4, 4, 4, 4, .float),
    t("DOUBLE", .float_t, 8, 8, 8, 8, .double),
    t("f64", .float_t, 8, 8, 8, 8, .double),

    // Pointer-sized integers (Win32 = 4 bytes, Win64 = 8 bytes)
    t("INT_PTR", .int_t, 4, 4, 8, 8, .ptr),
    t("UINT_PTR", .uint_t, 4, 4, 8, 8, .ptr),
    t("LONG_PTR", .int_t, 4, 4, 8, 8, .ptr),
    t("ULONG_PTR", .uint_t, 4, 4, 8, 8, .ptr),
    t("DWORD_PTR", .uint_t, 4, 4, 8, 8, .ptr),
    t("SIZE_T", .uint_t, 4, 4, 8, 8, .ptr),
    t("SSIZE_T", .int_t, 4, 4, 8, 8, .ptr),
    t("LPARAM", .int_t, 4, 4, 8, 8, .ptr),
    t("WPARAM", .uint_t, 4, 4, 8, 8, .ptr),
    t("LRESULT", .int_t, 4, 4, 8, 8, .ptr),
    t("KAFFINITY", .uint_t, 4, 4, 8, 8, .ptr),
    t("usize", .uint_t, 4, 4, 8, 8, .ptr),
    t("isize", .int_t, 4, 4, 8, 8, .ptr),

    // Handles (opaque pointer-sized tokens)
    t("HANDLE", .handle_t, 4, 4, 8, 8, .ptr),
    t("HWND", .handle_t, 4, 4, 8, 8, .ptr),
    t("HDC", .handle_t, 4, 4, 8, 8, .ptr),
    t("HINSTANCE", .handle_t, 4, 4, 8, 8, .ptr),
    t("HMODULE", .handle_t, 4, 4, 8, 8, .ptr),
    t("HKEY", .handle_t, 4, 4, 8, 8, .ptr),
    t("HBRUSH", .handle_t, 4, 4, 8, 8, .ptr),
    t("HBITMAP", .handle_t, 4, 4, 8, 8, .ptr),
    t("HPEN", .handle_t, 4, 4, 8, 8, .ptr),
    t("HFONT", .handle_t, 4, 4, 8, 8, .ptr),
    t("HICON", .handle_t, 4, 4, 8, 8, .ptr),
    t("HCURSOR", .handle_t, 4, 4, 8, 8, .ptr),
    t("HMENU", .handle_t, 4, 4, 8, 8, .ptr),
    t("HRGN", .handle_t, 4, 4, 8, 8, .ptr),
    t("HGDIOBJ", .handle_t, 4, 4, 8, 8, .ptr),
    t("HGLOBAL", .handle_t, 4, 4, 8, 8, .ptr),
    t("HLOCAL", .handle_t, 4, 4, 8, 8, .ptr),
    t("HRSRC", .handle_t, 4, 4, 8, 8, .ptr),
    t("HACCEL", .handle_t, 4, 4, 8, 8, .ptr),
    t("HMONITOR", .handle_t, 4, 4, 8, 8, .ptr),
    t("HDESK", .handle_t, 4, 4, 8, 8, .ptr),
    t("HWINSTA", .handle_t, 4, 4, 8, 8, .ptr),
    t("SC_HANDLE", .handle_t, 4, 4, 8, 8, .ptr),

    // Strings
    t("LPCSTR", .str_a, 4, 4, 8, 8, .str),
    t("LPSTR", .str_a, 4, 4, 8, 8, .str),
    t("PCSTR", .str_a, 4, 4, 8, 8, .str),
    t("PSTR", .str_a, 4, 4, 8, 8, .str),
    t("LPCWSTR", .str_w, 4, 4, 8, 8, .wstr),
    t("LPWSTR", .str_w, 4, 4, 8, 8, .wstr),
    t("PCWSTR", .str_w, 4, 4, 8, 8, .wstr),
    t("PWSTR", .str_w, 4, 4, 8, 8, .wstr),
    t("LPOLESTR", .str_w, 4, 4, 8, 8, .wstr),
    t("LPCOLESTR", .str_w, 4, 4, 8, 8, .wstr),
    t("BSTR", .str_w, 4, 4, 8, 8, .wstr),

    // Generic & function pointers
    t("PVOID", .ptr_t, 4, 4, 8, 8, .ptr),
    t("LPVOID", .ptr_t, 4, 4, 8, 8, .ptr),
    t("LPCVOID", .ptr_t, 4, 4, 8, 8, .ptr),
    t("PCVOID", .ptr_t, 4, 4, 8, 8, .ptr),
    t("FARPROC", .ptr_t, 4, 4, 8, 8, .ptr),
    t("PROC", .ptr_t, 4, 4, 8, 8, .ptr),
    t("WNDPROC", .ptr_t, 4, 4, 8, 8, .ptr),
    t("DLGPROC", .ptr_t, 4, 4, 8, 8, .ptr),
    t("HOOKPROC", .ptr_t, 4, 4, 8, 8, .ptr),
    t("LPTHREAD_START_ROUTINE", .ptr_t, 4, 4, 8, 8, .ptr),

    // COM / GUID / Core Win32 & NT Structs
    t("GUID", .guid_t, 16, 4, 16, 4, .ptr),
    t("IID", .guid_t, 16, 4, 16, 4, .ptr),
    t("CLSID", .guid_t, 16, 4, 16, 4, .ptr),
    t("UUID", .guid_t, 16, 4, 16, 4, .ptr),
    t("REFIID", .ptr_t, 4, 4, 8, 8, .ptr),
    t("REFCLSID", .ptr_t, 4, 4, 8, 8, .ptr),
    t("REFGUID", .ptr_t, 4, 4, 8, 8, .ptr),
    t("VARIANT", .struct_t, 16, 8, 24, 8, .ptr),
    t("PROPVARIANT", .struct_t, 16, 8, 24, 8, .ptr),
    t("DECIMAL", .struct_t, 16, 8, 16, 8, .ptr),
    t("FILETIME", .struct_t, 8, 4, 8, 4, .ptr),
    t("SYSTEMTIME", .struct_t, 16, 2, 16, 2, .ptr),
    t("RECT", .struct_t, 16, 4, 16, 4, .ptr),
    t("POINT", .struct_t, 8, 4, 8, 4, .ptr),
    t("SIZE", .struct_t, 8, 4, 8, 4, .ptr),
    t("LUID", .struct_t, 8, 4, 8, 4, .ptr),
    t("LARGE_INTEGER", .struct_t, 8, 8, 8, 8, .int64),
    t("ULARGE_INTEGER", .struct_t, 8, 8, 8, 8, .int64),
    t("MSG", .struct_t, 28, 4, 48, 8, .ptr),
    t("OVERLAPPED", .struct_t, 20, 4, 32, 8, .ptr),
    t("SECURITY_ATTRIBUTES", .struct_t, 12, 4, 24, 8, .ptr),
    t("UNICODE_STRING", .struct_t, 8, 4, 16, 8, .ptr),
    t("ANSI_STRING", .struct_t, 8, 4, 16, 8, .ptr),
    t("OBJECT_ATTRIBUTES", .struct_t, 24, 4, 48, 8, .ptr),
    t("IO_STATUS_BLOCK", .struct_t, 8, 4, 16, 8, .ptr),
    t("CLIENT_ID", .struct_t, 8, 4, 16, 8, .ptr),
    t("WNDCLASSEXW", .struct_t, 48, 4, 80, 8, .ptr),
    t("MEMORY_BASIC_INFORMATION", .struct_t, 28, 4, 48, 8, .ptr),
    t("DXGI_ADAPTER_DESC1", .struct_t, 296, 4, 312, 8, .ptr),
};

fn lookupExact(name: []const u8) ?WinTypeInfo {
    for (builtin_types) |entry| {
        if (std.mem.eql(u8, entry.name, name)) return entry;
    }
    return null;
}

/// Resolves a Zig, C, Win32, or NT type expression into its ABI metadata.
pub fn resolveType(raw_name: []const u8) WinTypeInfo {
    const trimmed = std.mem.trim(u8, raw_name, " \t\r\n");
    if (trimmed.len == 0) {
        return t("", .unknown_t, 0, 1, 0, 1, .none);
    }

    // Direct match in built-in registry
    if (lookupExact(trimmed)) |found| return found;

    // Zig optional pointer / sentinel string / multi-item pointer / single pointer syntax
    var s = trimmed;
    if (s[0] == '?') {
        const inner = std.mem.trim(u8, s[1..], " \t");
        if (inner.len > 0 and (inner[0] == '*' or inner[0] == '[')) {
            return resolveZigPointer(trimmed, inner);
        }
        return resolveType(inner);
    }
    if (s[0] == '*' or std.mem.startsWith(u8, s, "[*")) {
        return resolveZigPointer(trimmed, s);
    }

    // C-style pointer syntax (contains trailing `*` or `* const`)
    if (std.mem.indexOfScalar(u8, s, '*') != null) {
        return resolveCPointer(trimmed);
    }

    // Strip leading C qualifiers (`const`, `volatile`, `struct`, `enum`, `union`, `unsigned`, `signed`)
    if (std.mem.startsWith(u8, s, "const ")) {
        return resolveType(s[6..]);
    }
    if (std.mem.startsWith(u8, s, "volatile ")) {
        return resolveType(s[9..]);
    }
    if (std.mem.startsWith(u8, s, "struct ")) {
        const inner = std.mem.trim(u8, s[7..], " \t");
        if (lookupExact(inner)) |found| return found;
        return t(trimmed, .struct_t, 4, 4, 4, 4, .ptr);
    }
    if (std.mem.startsWith(u8, s, "enum ")) {
        return t(trimmed, .enum_t, 4, 4, 4, 4, .long);
    }
    if (std.mem.eql(u8, s, "unsigned long long") or std.mem.eql(u8, s, "unsigned __int64")) {
        return t(trimmed, .uint_t, 8, 8, 8, 8, .int64);
    }
    if (std.mem.eql(u8, s, "long long") or std.mem.eql(u8, s, "__int64") or std.mem.eql(u8, s, "signed long long")) {
        return t(trimmed, .int_t, 8, 8, 8, 8, .int64);
    }
    if (std.mem.eql(u8, s, "unsigned long") or std.mem.eql(u8, s, "unsigned int") or std.mem.eql(u8, s, "unsigned")) {
        return t(trimmed, .uint_t, 4, 4, 4, 4, .long);
    }
    if (std.mem.eql(u8, s, "long") or std.mem.eql(u8, s, "int") or std.mem.eql(u8, s, "signed int") or std.mem.eql(u8, s, "signed long")) {
        return t(trimmed, .int_t, 4, 4, 4, 4, .long);
    }
    if (std.mem.eql(u8, s, "unsigned short")) {
        return t(trimmed, .uint_t, 2, 2, 2, 2, .long);
    }
    if (std.mem.eql(u8, s, "short") or std.mem.eql(u8, s, "signed short")) {
        return t(trimmed, .int_t, 2, 2, 2, 2, .long);
    }
    if (std.mem.eql(u8, s, "unsigned char")) {
        return t(trimmed, .uint_t, 1, 1, 1, 1, .long);
    }
    if (std.mem.eql(u8, s, "char") or std.mem.eql(u8, s, "signed char")) {
        return t(trimmed, .int_t, 1, 1, 1, 1, .long);
    }
    if (std.mem.eql(u8, s, "float")) {
        return t(trimmed, .float_t, 4, 4, 4, 4, .float);
    }
    if (std.mem.eql(u8, s, "double")) {
        return t(trimmed, .float_t, 8, 8, 8, 8, .double);
    }

    // Qualified Zig type like `base.DWORD` or `std.os.windows.BOOL`
    if (std.mem.lastIndexOfScalar(u8, s, '.')) |dot| {
        const leaf = s[dot + 1 ..];
        if (lookupExact(leaf)) |found| return found;
    }

    // Win32 pointer typedef naming convention: `LP...` / `LPC...` / `P...` / `PC...`
    if (isWin32PointerPrefix(s)) {
        return t(trimmed, .ptr_t, 4, 4, 8, 8, .ptr);
    }

    // Win32 handle convention: `H` + uppercase letters (e.g., `HCRYPTPROV`, `HINTERNET`)
    if (s.len >= 4 and s[0] == 'H' and isAllUpperOrDigitOrUnderscore(s)) {
        return t(trimmed, .handle_t, 4, 4, 8, 8, .ptr);
    }

    return t(trimmed, .unknown_t, 0, 1, 0, 1, .long);
}

fn resolveZigPointer(original: []const u8, ptr_expr: []const u8) WinTypeInfo {
    // Check for sentinel-terminated C/wide strings: `[*:0]const u8`, `[*:0]u8`, `[*:0]const WCHAR`, `[*:0]const u16`
    if (std.mem.startsWith(u8, ptr_expr, "[*:0]")) {
        const rest = std.mem.trim(u8, ptr_expr[5..], " \t");
        const elem = if (std.mem.startsWith(u8, rest, "const ")) std.mem.trim(u8, rest[6..], " \t") else rest;
        if (std.mem.eql(u8, elem, "u8") or std.mem.eql(u8, elem, "CHAR") or std.mem.eql(u8, elem, "c_char")) {
            return t(original, .str_a, 4, 4, 8, 8, .str);
        }
        if (std.mem.eql(u8, elem, "u16") or std.mem.eql(u8, elem, "WCHAR") or std.mem.eql(u8, elem, "OLECHAR")) {
            return t(original, .str_w, 4, 4, 8, 8, .wstr);
        }
    }
    return t(original, .ptr_t, 4, 4, 8, 8, .ptr);
}

fn resolveCPointer(original: []const u8) WinTypeInfo {
    const star = std.mem.indexOfScalar(u8, original, '*') orelse return t(original, .ptr_t, 4, 4, 8, 8, .ptr);
    const second_star = std.mem.indexOfScalarPos(u8, original, star + 1, '*');
    if (second_star == null) {
        var base = std.mem.trim(u8, original[0..star], " \t");
        if (std.mem.startsWith(u8, base, "const ")) base = std.mem.trim(u8, base[6..], " \t");
        if (std.mem.endsWith(u8, base, " const")) base = std.mem.trim(u8, base[0 .. base.len - 6], " \t");
        if (std.mem.eql(u8, base, "char") or std.mem.eql(u8, base, "CHAR")) {
            return t(original, .str_a, 4, 4, 8, 8, .str);
        }
        if (std.mem.eql(u8, base, "WCHAR") or std.mem.eql(u8, base, "wchar_t") or std.mem.eql(u8, base, "OLECHAR")) {
            return t(original, .str_w, 4, 4, 8, 8, .wstr);
        }
    }
    return t(original, .ptr_t, 4, 4, 8, 8, .ptr);
}

fn isAllUpperOrDigitOrUnderscore(s: []const u8) bool {
    var has_upper = false;
    for (s) |ch| {
        if (ch >= 'A' and ch <= 'Z') {
            has_upper = true;
        } else if ((ch >= '0' and ch <= '9') or ch == '_') {
            continue;
        } else {
            return false;
        }
    }
    return has_upper;
}

fn isWin32PointerPrefix(s: []const u8) bool {
    if (!isAllUpperOrDigitOrUnderscore(s)) return false;
    if (s.len >= 4 and std.mem.startsWith(u8, s, "LPC")) {
        return lookupExact(s[3..]) != null or s.len >= 6;
    }
    if (s.len >= 3 and std.mem.startsWith(u8, s, "LP")) {
        return lookupExact(s[2..]) != null or s.len >= 5;
    }
    if (s.len >= 3 and std.mem.startsWith(u8, s, "PC")) {
        return lookupExact(s[2..]) != null;
    }
    if (s.len >= 2 and s[0] == 'P') {
        return lookupExact(s[1..]) != null;
    }
    return false;
}

pub const FieldDef = struct {
    name: []const u8,
    type_name: []const u8,
    array_len: u32 = 1,
};

pub const ComputedFieldLayout = struct {
    name: []const u8,
    offset: u32,
    size: u32,
    alignment: u32,
};

pub const StructLayoutResult = struct {
    total_size: u32,
    alignment: u32,
    fields: []ComputedFieldLayout,

    pub fn deinit(self: *StructLayoutResult, allocator: std.mem.Allocator) void {
        allocator.free(self.fields);
        self.fields = &.{};
    }
};

fn alignUp(value: u32, alignment: u32) u32 {
    if (alignment <= 1) return value;
    const rem = value % alignment;
    return if (rem == 0) value else value + (alignment - rem);
}

/// Calculates exact C / Win32 natural or `#pragma pack(pack_align)` struct member offsets,
/// struct alignment, and padded total size for the specified `TargetAbi`.
/// Pass `pack_align == 0` for natural Win32/MSVC alignment.
pub fn structLayoutSizeAlign(
    allocator: std.mem.Allocator,
    fields: []const FieldDef,
    abi: TargetAbi,
    pack_align: u32,
) !StructLayoutResult {
    var out = try allocator.alloc(ComputedFieldLayout, fields.len);
    errdefer allocator.free(out);

    var cursor: u32 = 0;
    var max_align: u32 = 1;

    for (fields, 0..) |field, idx| {
        const info = resolveType(field.type_name);
        const elem_size = info.sizeFor(abi);
        const natural_align = @max(@as(u32, 1), info.alignFor(abi));
        const eff_align = if (pack_align > 0) @min(natural_align, pack_align) else natural_align;

        const offset = alignUp(cursor, eff_align);
        const count = @max(@as(u32, 1), field.array_len);
        const field_size = elem_size * count;

        out[idx] = .{
            .name = field.name,
            .offset = offset,
            .size = field_size,
            .alignment = eff_align,
        };

        cursor = offset + field_size;
        if (eff_align > max_align) max_align = eff_align;
    }

    const total = alignUp(cursor, max_align);
    return .{
        .total_size = total,
        .alignment = max_align,
        .fields = out,
    };
}

// ---------------------------------------------------------------------------
// Unit tests
// ---------------------------------------------------------------------------

test "builtin type registry covers 75+ standard Win32/NT/COM/Zig types" {
    try std.testing.expect(builtin_types.len >= 75);

    const dword = resolveType("DWORD");
    try std.testing.expectEqual(TypeKind.uint_t, dword.kind);
    try std.testing.expectEqual(@as(u32, 4), dword.sizeFor(.x86_win32));
    try std.testing.expectEqual(@as(u32, 4), dword.sizeFor(.x86_64_win64));
    try std.testing.expectEqual(SpecArgType.long, dword.spec_arg_type);

    const hwnd = resolveType("HWND");
    try std.testing.expectEqual(TypeKind.handle_t, hwnd.kind);
    try std.testing.expectEqual(@as(u32, 4), hwnd.sizeFor(.x86_win32));
    try std.testing.expectEqual(@as(u32, 8), hwnd.sizeFor(.x86_64_win64));
    try std.testing.expectEqual(@as(u32, 8), hwnd.sizeFor(.aarch64_win64));
    try std.testing.expect(hwnd.isPointerSized());

    const hr = resolveType("HRESULT");
    try std.testing.expectEqual(TypeKind.hresult_t, hr.kind);
    try std.testing.expectEqual(@as(u32, 4), hr.sizeFor(.x86_64_win64));

    const nts = resolveType("NTSTATUS");
    try std.testing.expectEqual(TypeKind.ntstatus_t, nts.kind);
}

test "resolveType handles Zig pointers, sentinel strings, and C pointers" {
    const zig_str_a = resolveType("?[*:0]const u8");
    try std.testing.expectEqual(TypeKind.str_a, zig_str_a.kind);
    try std.testing.expectEqual(SpecArgType.str, zig_str_a.spec_arg_type);

    const zig_str_w = resolveType("?[*:0]const WCHAR");
    try std.testing.expectEqual(TypeKind.str_w, zig_str_w.kind);
    try std.testing.expectEqual(SpecArgType.wstr, zig_str_w.spec_arg_type);

    const zig_ptr = resolveType("?*anyopaque");
    try std.testing.expectEqual(TypeKind.ptr_t, zig_ptr.kind);
    try std.testing.expectEqual(SpecArgType.ptr, zig_ptr.spec_arg_type);

    const c_str_a = resolveType("const char *");
    try std.testing.expectEqual(TypeKind.str_a, c_str_a.kind);

    const c_str_w = resolveType("const WCHAR *");
    try std.testing.expectEqual(TypeKind.str_w, c_str_w.kind);

    const c_pp = resolveType("void **");
    try std.testing.expectEqual(TypeKind.ptr_t, c_pp.kind);
}

test "structLayoutSizeAlign matches exact Win32 and Win64 ABI for MSG and packed structs" {
    const alloc = std.testing.allocator;
    const msg_fields = [_]FieldDef{
        .{ .name = "hwnd", .type_name = "HWND" },
        .{ .name = "message", .type_name = "UINT" },
        .{ .name = "wParam", .type_name = "WPARAM" },
        .{ .name = "lParam", .type_name = "LPARAM" },
        .{ .name = "time", .type_name = "DWORD" },
        .{ .name = "pt", .type_name = "POINT" },
    };

    var lay32 = try structLayoutSizeAlign(alloc, &msg_fields, .x86_win32, 0);
    defer lay32.deinit(alloc);
    try std.testing.expectEqual(@as(u32, 28), lay32.total_size);
    try std.testing.expectEqual(@as(u32, 8), lay32.fields[2].offset);
    try std.testing.expectEqual(@as(u32, 20), lay32.fields[5].offset);

    var lay64 = try structLayoutSizeAlign(alloc, &msg_fields, .x86_64_win64, 0);
    defer lay64.deinit(alloc);
    try std.testing.expectEqual(@as(u32, 48), lay64.total_size);
    try std.testing.expectEqual(@as(u32, 16), lay64.fields[2].offset);
    try std.testing.expectEqual(@as(u32, 36), lay64.fields[5].offset);

    // Packed (pack=1) layout removes padding
    const packed_fields = [_]FieldDef{
        .{ .name = "tag", .type_name = "BYTE" },
        .{ .name = "value", .type_name = "DWORD" },
        .{ .name = "ptr", .type_name = "PVOID" },
    };
    var pack1 = try structLayoutSizeAlign(alloc, &packed_fields, .x86_64_win64, 1);
    defer pack1.deinit(alloc);
    try std.testing.expectEqual(@as(u32, 13), pack1.total_size);
    try std.testing.expectEqual(@as(u32, 1), pack1.fields[1].offset);
    try std.testing.expectEqual(@as(u32, 5), pack1.fields[2].offset);
}
