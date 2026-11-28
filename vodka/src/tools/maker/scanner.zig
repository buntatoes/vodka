// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka Project Converter (vodka-maker) — MSVC project parser (.vcxproj/.vcproj/.dsp/.sln),
// case-insensitive include scanner, and compiler/linker flag mapper.

const std = @import("std");

pub const TargetType = enum {
    gui_exe,
    cui_exe,
    dll,
    static_lib,
};

pub const IncludeFixup = struct {
    file_path: []const u8,
    line: u32,
    original_include: []const u8,
    resolved_include: []const u8,

    pub fn deinit(self: *IncludeFixup, allocator: std.mem.Allocator) void {
        allocator.free(self.file_path);
        allocator.free(self.original_include);
        allocator.free(self.resolved_include);
    }
};

pub const ProjectSpec = struct {
    name: []const u8,
    target_type: TargetType = .gui_exe,
    c_sources: std.ArrayList([]const u8) = .empty,
    cxx_sources: std.ArrayList([]const u8) = .empty,
    headers: std.ArrayList([]const u8) = .empty,
    rc_sources: std.ArrayList([]const u8) = .empty,
    idl_sources: std.ArrayList([]const u8) = .empty,
    include_dirs: std.ArrayList([]const u8) = .empty,
    lib_dirs: std.ArrayList([]const u8) = .empty,
    defines: std.ArrayList([]const u8) = .empty,
    libraries: std.ArrayList([]const u8) = .empty,
    cflags: std.ArrayList([]const u8) = .empty,
    cxxflags: std.ArrayList([]const u8) = .empty,
    ldflags: std.ArrayList([]const u8) = .empty,
    use_msvcrt: bool = true,
    include_fixups: std.ArrayList(IncludeFixup) = .empty,

    pub fn init(allocator: std.mem.Allocator, name: []const u8) !ProjectSpec {
        return .{ .name = try allocator.dupe(u8, name) };
    }

    pub fn deinit(self: *ProjectSpec, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        freeStrList(allocator, &self.c_sources);
        freeStrList(allocator, &self.cxx_sources);
        freeStrList(allocator, &self.headers);
        freeStrList(allocator, &self.rc_sources);
        freeStrList(allocator, &self.idl_sources);
        freeStrList(allocator, &self.include_dirs);
        freeStrList(allocator, &self.lib_dirs);
        freeStrList(allocator, &self.defines);
        freeStrList(allocator, &self.libraries);
        freeStrList(allocator, &self.cflags);
        freeStrList(allocator, &self.cxxflags);
        freeStrList(allocator, &self.ldflags);
        for (self.include_fixups.items) |*f| f.deinit(allocator);
        self.include_fixups.deinit(allocator);
    }

    pub fn setName(self: *ProjectSpec, allocator: std.mem.Allocator, new_name: []const u8) !void {
        const dup = try allocator.dupe(u8, new_name);
        allocator.free(self.name);
        self.name = dup;
    }

    pub fn addUnique(allocator: std.mem.Allocator, list: *std.ArrayList([]const u8), item: []const u8) !void {
        if (item.len == 0) return;
        for (list.items) |existing| {
            if (std.mem.eql(u8, existing, item)) return;
        }
        try list.append(allocator, try allocator.dupe(u8, item));
    }

    pub fn addSourceByExt(self: *ProjectSpec, allocator: std.mem.Allocator, raw_path: []const u8) !void {
        const norm = try normalizeRelPath(allocator, raw_path);
        defer allocator.free(norm);
        if (norm.len == 0) return;

        if (endsWithIgnoreCase(norm, ".c")) {
            try addUnique(allocator, &self.c_sources, norm);
        } else if (endsWithIgnoreCase(norm, ".cpp") or endsWithIgnoreCase(norm, ".cxx") or endsWithIgnoreCase(norm, ".cc")) {
            try addUnique(allocator, &self.cxx_sources, norm);
        } else if (endsWithIgnoreCase(norm, ".h") or endsWithIgnoreCase(norm, ".hpp") or endsWithIgnoreCase(norm, ".hxx") or endsWithIgnoreCase(norm, ".inl")) {
            try addUnique(allocator, &self.headers, norm);
        } else if (endsWithIgnoreCase(norm, ".rc")) {
            try addUnique(allocator, &self.rc_sources, norm);
        } else if (endsWithIgnoreCase(norm, ".idl") or endsWithIgnoreCase(norm, ".odl")) {
            try addUnique(allocator, &self.idl_sources, norm);
        }
    }
};

pub const SolutionProject = struct {
    name: []const u8,
    path: []const u8,
    guid: []const u8,

    pub fn deinit(self: *SolutionProject, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        allocator.free(self.path);
        allocator.free(self.guid);
    }
};

pub const SolutionSpec = struct {
    name: []const u8,
    projects: std.ArrayList(SolutionProject) = .empty,

    pub fn deinit(self: *SolutionSpec, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        for (self.projects.items) |*p| p.deinit(allocator);
        self.projects.deinit(allocator);
    }
};

fn freeStrList(allocator: std.mem.Allocator, list: *std.ArrayList([]const u8)) void {
    for (list.items) |s| allocator.free(s);
    list.deinit(allocator);
}

pub fn endsWithIgnoreCase(haystack: []const u8, suffix: []const u8) bool {
    if (haystack.len < suffix.len) return false;
    return std.ascii.eqlIgnoreCase(haystack[haystack.len - suffix.len ..], suffix);
}

pub fn normalizeRelPath(allocator: std.mem.Allocator, raw: []const u8) ![]u8 {
    var trimmed = std.mem.trim(u8, raw, " \t\r\n\"'");
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    if (std.mem.startsWith(u8, trimmed, ".\\") or std.mem.startsWith(u8, trimmed, "./")) {
        trimmed = trimmed[2..];
    }
    for (trimmed) |c| {
        try out.append(allocator, if (c == '\\') '/' else c);
    }
    return try out.toOwnedSlice(allocator);
}

fn isMsbuildPlaceholder(token: []const u8) bool {
    return std.mem.startsWith(u8, token, "%(") or
        std.mem.startsWith(u8, token, "$(") or
        std.mem.eql(u8, token, "$(NoInherit)");
}

fn stripLibExtLower(allocator: std.mem.Allocator, raw: []const u8) ![]u8 {
    var s = std.mem.trim(u8, raw, " \t\r\n\"'");
    if (std.mem.lastIndexOfAny(u8, s, "/\\")) |sep| {
        s = s[sep + 1 ..];
    }
    if (endsWithIgnoreCase(s, ".lib")) {
        s = s[0 .. s.len - 4];
    }
    var out = try allocator.alloc(u8, s.len);
    for (s, 0..) |c, idx| {
        out[idx] = std.ascii.toLower(c);
    }
    return out;
}

/// Map a space-separated MSVC compiler/linker flag string into `ProjectSpec`.
pub fn mapMsvcFlags(allocator: std.mem.Allocator, flags_str: []const u8, spec: *ProjectSpec) !void {
    var pos: usize = 0;
    while (pos < flags_str.len) {
        while (pos < flags_str.len and (flags_str[pos] == ' ' or flags_str[pos] == '\t' or flags_str[pos] == '\r' or flags_str[pos] == '\n')) : (pos += 1) {}
        if (pos >= flags_str.len) break;

        const tok = readShellToken(flags_str, &pos);
        if (tok.len == 0) continue;

        // Two-token flags: /D NAME or /I DIR
        if (std.mem.eql(u8, tok, "/D") or std.mem.eql(u8, tok, "-D")) {
            while (pos < flags_str.len and (flags_str[pos] == ' ' or flags_str[pos] == '\t')) : (pos += 1) {}
            const next_tok = readShellToken(flags_str, &pos);
            if (next_tok.len > 0) try ProjectSpec.addUnique(allocator, &spec.defines, next_tok);
            continue;
        }
        if (std.mem.eql(u8, tok, "/I") or std.mem.eql(u8, tok, "-I")) {
            while (pos < flags_str.len and (flags_str[pos] == ' ' or flags_str[pos] == '\t')) : (pos += 1) {}
            const next_tok = readShellToken(flags_str, &pos);
            const norm = try normalizeRelPath(allocator, next_tok);
            defer allocator.free(norm);
            try ProjectSpec.addUnique(allocator, &spec.include_dirs, norm);
            continue;
        }

        if ((std.mem.startsWith(u8, tok, "/D") or std.mem.startsWith(u8, tok, "-D")) and tok.len > 2) {
            try ProjectSpec.addUnique(allocator, &spec.defines, tok[2..]);
        } else if ((std.mem.startsWith(u8, tok, "/I") or std.mem.startsWith(u8, tok, "-I")) and tok.len > 2) {
            const norm = try normalizeRelPath(allocator, tok[2..]);
            defer allocator.free(norm);
            try ProjectSpec.addUnique(allocator, &spec.include_dirs, norm);
        } else if (std.ascii.startsWithIgnoreCase(tok, "/LIBPATH:")) {
            const norm = try normalizeRelPath(allocator, tok[9..]);
            defer allocator.free(norm);
            try ProjectSpec.addUnique(allocator, &spec.lib_dirs, norm);
        } else if (std.ascii.eqlIgnoreCase(tok, "/W0")) {
            try ProjectSpec.addUnique(allocator, &spec.cflags, "-w");
        } else if (std.ascii.eqlIgnoreCase(tok, "/W1") or std.ascii.eqlIgnoreCase(tok, "/W2") or std.ascii.eqlIgnoreCase(tok, "/W3")) {
            try ProjectSpec.addUnique(allocator, &spec.cflags, "-Wall");
        } else if (std.ascii.eqlIgnoreCase(tok, "/W4")) {
            try ProjectSpec.addUnique(allocator, &spec.cflags, "-Wall");
            try ProjectSpec.addUnique(allocator, &spec.cflags, "-Wextra");
        } else if (std.ascii.eqlIgnoreCase(tok, "/WX")) {
            try ProjectSpec.addUnique(allocator, &spec.cflags, "-Werror");
        } else if (std.ascii.eqlIgnoreCase(tok, "/Od")) {
            try ProjectSpec.addUnique(allocator, &spec.cflags, "-O0");
        } else if (std.ascii.eqlIgnoreCase(tok, "/O1")) {
            try ProjectSpec.addUnique(allocator, &spec.cflags, "-Os");
        } else if (std.ascii.eqlIgnoreCase(tok, "/O2")) {
            try ProjectSpec.addUnique(allocator, &spec.cflags, "-O2");
        } else if (std.ascii.eqlIgnoreCase(tok, "/Ox")) {
            try ProjectSpec.addUnique(allocator, &spec.cflags, "-O3");
        } else if (std.ascii.eqlIgnoreCase(tok, "/Zi") or std.ascii.eqlIgnoreCase(tok, "/Z7") or std.ascii.eqlIgnoreCase(tok, "/ZI")) {
            try ProjectSpec.addUnique(allocator, &spec.cflags, "-g");
        } else if (std.ascii.eqlIgnoreCase(tok, "/MD") or std.ascii.eqlIgnoreCase(tok, "/MT")) {
            spec.use_msvcrt = true;
        } else if (std.ascii.eqlIgnoreCase(tok, "/MDd") or std.ascii.eqlIgnoreCase(tok, "/MTd")) {
            spec.use_msvcrt = true;
            try ProjectSpec.addUnique(allocator, &spec.defines, "_DEBUG");
        } else if (std.ascii.startsWithIgnoreCase(tok, "/SUBSYSTEM:")) {
            const sub = tok[11..];
            if (std.ascii.startsWithIgnoreCase(sub, "CONSOLE")) {
                spec.target_type = .cui_exe;
            } else if (std.ascii.startsWithIgnoreCase(sub, "WINDOWS")) {
                spec.target_type = .gui_exe;
            }
        } else if (std.ascii.eqlIgnoreCase(tok, "/DLL")) {
            spec.target_type = .dll;
        } else if (endsWithIgnoreCase(tok, ".lib")) {
            const libname = try stripLibExtLower(allocator, tok);
            defer allocator.free(libname);
            try ProjectSpec.addUnique(allocator, &spec.libraries, libname);
        }
    }
}

fn readShellToken(s: []const u8, pos: *usize) []const u8 {
    if (pos.* >= s.len) return "";
    if (s[pos.*] == '"') {
        pos.* += 1;
        const start = pos.*;
        while (pos.* < s.len and s[pos.*] != '"') : (pos.* += 1) {}
        const tok = s[start..pos.*];
        if (pos.* < s.len and s[pos.*] == '"') pos.* += 1;
        return tok;
    }
    const start = pos.*;
    while (pos.* < s.len and s[pos.*] != ' ' and s[pos.*] != '\t' and s[pos.*] != '\r' and s[pos.*] != '\n') : (pos.* += 1) {}
    return s[start..pos.*];
}

fn extractXmlAttr(tag_body: []const u8, attr_name: []const u8) ?[]const u8 {
    var search_pos: usize = 0;
    while (search_pos < tag_body.len) {
        const idx = std.mem.indexOfPos(u8, tag_body, search_pos, attr_name) orelse return null;
        // Check boundary before attr_name
        if (idx > 0 and std.ascii.isAlphanumeric(tag_body[idx - 1])) {
            search_pos = idx + 1;
            continue;
        }
        var p = idx + attr_name.len;
        while (p < tag_body.len and (tag_body[p] == ' ' or tag_body[p] == '\t')) : (p += 1) {}
        if (p >= tag_body.len or tag_body[p] != '=') {
            search_pos = idx + 1;
            continue;
        }
        p += 1;
        while (p < tag_body.len and (tag_body[p] == ' ' or tag_body[p] == '\t')) : (p += 1) {}
        if (p >= tag_body.len) return null;
        const quote = tag_body[p];
        if (quote != '"' and quote != '\'') {
            search_pos = idx + 1;
            continue;
        }
        p += 1;
        const val_start = p;
        const val_end = std.mem.indexOfScalarPos(u8, tag_body, val_start, quote) orelse return null;
        return tag_body[val_start..val_end];
    }
    return null;
}

/// Parse modern MSBuild `.vcxproj` XML project files.
pub fn parseVcxproj(allocator: std.mem.Allocator, xml: []const u8, fallback_name: []const u8) !ProjectSpec {
    var spec = try ProjectSpec.init(allocator, fallback_name);
    errdefer spec.deinit(allocator);

    var pos: usize = 0;
    while (pos < xml.len) {
        const lt = std.mem.indexOfScalarPos(u8, xml, pos, '<') orelse break;
        if (lt + 1 >= xml.len) break;
        if (xml[lt + 1] == '!' or xml[lt + 1] == '?') {
            if (std.mem.startsWith(u8, xml[lt..], "<!--")) {
                pos = (std.mem.indexOfPos(u8, xml, lt + 4, "-->") orelse xml.len) + 3;
            } else {
                pos = (std.mem.indexOfScalarPos(u8, xml, lt + 1, '>') orelse xml.len) + 1;
            }
            continue;
        }
        const gt = std.mem.indexOfScalarPos(u8, xml, lt + 1, '>') orelse break;
        const tag_inner = std.mem.trim(u8, xml[lt + 1 .. gt], " \t\r\n");
        pos = gt + 1;

        if (tag_inner.len == 0 or tag_inner[0] == '/') continue;
        const self_closing = tag_inner[tag_inner.len - 1] == '/';
        const name_end = std.mem.indexOfAny(u8, tag_inner, " \t\r\n/") orelse tag_inner.len;
        const tag_name = tag_inner[0..name_end];

        if (std.mem.eql(u8, tag_name, "ClCompile")) {
            if (extractXmlAttr(tag_inner, "Include")) |inc| {
                try spec.addSourceByExt(allocator, inc);
            }
        } else if (std.mem.eql(u8, tag_name, "ClInclude")) {
            if (extractXmlAttr(tag_inner, "Include")) |inc| {
                const norm = try normalizeRelPath(allocator, inc);
                defer allocator.free(norm);
                try ProjectSpec.addUnique(allocator, &spec.headers, norm);
            }
        } else if (std.mem.eql(u8, tag_name, "ResourceCompile")) {
            if (extractXmlAttr(tag_inner, "Include")) |inc| {
                const norm = try normalizeRelPath(allocator, inc);
                defer allocator.free(norm);
                try ProjectSpec.addUnique(allocator, &spec.rc_sources, norm);
            }
        } else if (std.mem.eql(u8, tag_name, "Midl")) {
            if (extractXmlAttr(tag_inner, "Include")) |inc| {
                const norm = try normalizeRelPath(allocator, inc);
                defer allocator.free(norm);
                try ProjectSpec.addUnique(allocator, &spec.idl_sources, norm);
            }
        } else if (!self_closing) {
            // Read text content until matching `</TagName>`
            const close_start = std.mem.indexOfScalarPos(u8, xml, pos, '<') orelse continue;
            const text = std.mem.trim(u8, xml[pos..close_start], " \t\r\n");

            if (std.mem.eql(u8, tag_name, "ProjectName") or std.mem.eql(u8, tag_name, "RootNamespace")) {
                if (text.len > 0) try spec.setName(allocator, text);
            } else if (std.mem.eql(u8, tag_name, "ConfigurationType")) {
                if (std.ascii.eqlIgnoreCase(text, "DynamicLibrary")) {
                    spec.target_type = .dll;
                } else if (std.ascii.eqlIgnoreCase(text, "StaticLibrary")) {
                    spec.target_type = .static_lib;
                } else if (std.ascii.eqlIgnoreCase(text, "Application")) {
                    if (spec.target_type == .dll or spec.target_type == .static_lib) {
                        spec.target_type = .gui_exe;
                    }
                }
            } else if (std.mem.eql(u8, tag_name, "SubSystem")) {
                if (std.ascii.eqlIgnoreCase(text, "Console")) {
                    spec.target_type = .cui_exe;
                } else if (std.ascii.eqlIgnoreCase(text, "Windows")) {
                    spec.target_type = .gui_exe;
                }
            } else if (std.mem.eql(u8, tag_name, "PreprocessorDefinitions")) {
                var it = std.mem.splitScalar(u8, text, ';');
                while (it.next()) |raw_def| {
                    const def = std.mem.trim(u8, raw_def, " \t\r\n");
                    if (def.len == 0 or isMsbuildPlaceholder(def)) continue;
                    try ProjectSpec.addUnique(allocator, &spec.defines, def);
                }
            } else if (std.mem.eql(u8, tag_name, "AdditionalIncludeDirectories")) {
                var it = std.mem.splitScalar(u8, text, ';');
                while (it.next()) |raw_dir| {
                    const dir = std.mem.trim(u8, raw_dir, " \t\r\n");
                    if (dir.len == 0 or isMsbuildPlaceholder(dir)) continue;
                    const norm = try normalizeRelPath(allocator, dir);
                    defer allocator.free(norm);
                    try ProjectSpec.addUnique(allocator, &spec.include_dirs, norm);
                }
            } else if (std.mem.eql(u8, tag_name, "AdditionalLibraryDirectories")) {
                var it = std.mem.splitScalar(u8, text, ';');
                while (it.next()) |raw_dir| {
                    const dir = std.mem.trim(u8, raw_dir, " \t\r\n");
                    if (dir.len == 0 or isMsbuildPlaceholder(dir)) continue;
                    const norm = try normalizeRelPath(allocator, dir);
                    defer allocator.free(norm);
                    try ProjectSpec.addUnique(allocator, &spec.lib_dirs, norm);
                }
            } else if (std.mem.eql(u8, tag_name, "AdditionalDependencies")) {
                var it = std.mem.splitScalar(u8, text, ';');
                while (it.next()) |raw_lib| {
                    const lib = std.mem.trim(u8, raw_lib, " \t\r\n");
                    if (lib.len == 0 or isMsbuildPlaceholder(lib)) continue;
                    const clean = try stripLibExtLower(allocator, lib);
                    defer allocator.free(clean);
                    try ProjectSpec.addUnique(allocator, &spec.libraries, clean);
                }
            } else if (std.mem.eql(u8, tag_name, "AdditionalOptions")) {
                try mapMsvcFlags(allocator, text, &spec);
            }
        }
    }

    return spec;
}

/// Parse legacy Visual Studio 2002-2008 `.vcproj` XML files.
pub fn parseVcproj(allocator: std.mem.Allocator, xml: []const u8, fallback_name: []const u8) !ProjectSpec {
    var spec = try ProjectSpec.init(allocator, fallback_name);
    errdefer spec.deinit(allocator);

    var pos: usize = 0;
    while (pos < xml.len) {
        const lt = std.mem.indexOfScalarPos(u8, xml, pos, '<') orelse break;
        const gt = std.mem.indexOfScalarPos(u8, xml, lt + 1, '>') orelse break;
        const tag_inner = std.mem.trim(u8, xml[lt + 1 .. gt], " \t\r\n");
        pos = gt + 1;
        if (tag_inner.len == 0 or tag_inner[0] == '/' or tag_inner[0] == '!' or tag_inner[0] == '?') continue;

        const name_end = std.mem.indexOfAny(u8, tag_inner, " \t\r\n/") orelse tag_inner.len;
        const tag_name = tag_inner[0..name_end];

        if (std.mem.eql(u8, tag_name, "VisualStudioProject")) {
            if (extractXmlAttr(tag_inner, "Name")) |pname| {
                if (pname.len > 0) try spec.setName(allocator, pname);
            }
        } else if (std.mem.eql(u8, tag_name, "Configuration")) {
            if (extractXmlAttr(tag_inner, "ConfigurationType")) |ct| {
                if (std.mem.eql(u8, ct, "2")) spec.target_type = .dll else if (std.mem.eql(u8, ct, "4")) spec.target_type = .static_lib;
            }
        } else if (std.mem.eql(u8, tag_name, "File")) {
            if (extractXmlAttr(tag_inner, "RelativePath")) |rp| {
                try spec.addSourceByExt(allocator, rp);
            }
        } else if (std.mem.eql(u8, tag_name, "Tool")) {
            if (extractXmlAttr(tag_inner, "PreprocessorDefinitions")) |defs| {
                var it = std.mem.splitScalar(u8, defs, ';');
                while (it.next()) |raw| {
                    const d = std.mem.trim(u8, raw, " \t");
                    if (d.len > 0 and !isMsbuildPlaceholder(d)) try ProjectSpec.addUnique(allocator, &spec.defines, d);
                }
            }
            if (extractXmlAttr(tag_inner, "AdditionalIncludeDirectories")) |dirs| {
                var it = std.mem.splitAny(u8, dirs, ";,");
                while (it.next()) |raw| {
                    const d = std.mem.trim(u8, raw, " \t\"");
                    if (d.len == 0 or isMsbuildPlaceholder(d)) continue;
                    const norm = try normalizeRelPath(allocator, d);
                    defer allocator.free(norm);
                    try ProjectSpec.addUnique(allocator, &spec.include_dirs, norm);
                }
            }
            if (extractXmlAttr(tag_inner, "AdditionalDependencies")) |libs| {
                var it = std.mem.splitAny(u8, libs, " \t;");
                while (it.next()) |raw| {
                    const l = std.mem.trim(u8, raw, " \t\"");
                    if (l.len == 0 or isMsbuildPlaceholder(l)) continue;
                    const clean = try stripLibExtLower(allocator, l);
                    defer allocator.free(clean);
                    try ProjectSpec.addUnique(allocator, &spec.libraries, clean);
                }
            }
            if (extractXmlAttr(tag_inner, "SubSystem")) |sub| {
                if (std.mem.eql(u8, sub, "1")) spec.target_type = .cui_exe else if (std.mem.eql(u8, sub, "2")) spec.target_type = .gui_exe;
            }
        }
    }

    return spec;
}

/// Parse MSVC 6 `.dsp` developer studio project files.
pub fn parseDsp(allocator: std.mem.Allocator, content: []const u8, fallback_name: []const u8) !ProjectSpec {
    var spec = try ProjectSpec.init(allocator, fallback_name);
    errdefer spec.deinit(allocator);

    var lines = std.mem.splitScalar(u8, content, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \t\r");
        if (std.mem.startsWith(u8, line, "# TARGTYPE")) {
            if (std.mem.indexOf(u8, line, "Dynamic-Link Library") != null) {
                spec.target_type = .dll;
            } else if (std.mem.indexOf(u8, line, "Console Application") != null) {
                spec.target_type = .cui_exe;
            } else if (std.mem.indexOf(u8, line, "Static Library") != null) {
                spec.target_type = .static_lib;
            } else if (std.mem.indexOf(u8, line, "Application") != null) {
                spec.target_type = .gui_exe;
            }
        } else if (std.mem.startsWith(u8, line, "SOURCE=")) {
            const path = line[7..];
            try spec.addSourceByExt(allocator, path);
        } else if (std.mem.startsWith(u8, line, "# ADD CPP ")) {
            try mapMsvcFlags(allocator, line[10..], &spec);
        } else if (std.mem.startsWith(u8, line, "# ADD BASE CPP ")) {
            try mapMsvcFlags(allocator, line[15..], &spec);
        } else if (std.mem.startsWith(u8, line, "# ADD LINK32 ")) {
            try mapMsvcFlags(allocator, line[13..], &spec);
        } else if (std.mem.startsWith(u8, line, "# ADD BASE LINK32 ")) {
            try mapMsvcFlags(allocator, line[18..], &spec);
        } else if (std.mem.startsWith(u8, line, "# ADD RSC ")) {
            try mapMsvcFlags(allocator, line[10..], &spec);
        }
    }

    return spec;
}

/// Parse Visual Studio `.sln` solution files into a `SolutionSpec`.
pub fn parseSln(allocator: std.mem.Allocator, content: []const u8, fallback_name: []const u8) !SolutionSpec {
    var sln = SolutionSpec{ .name = try allocator.dupe(u8, fallback_name) };
    errdefer sln.deinit(allocator);

    var lines = std.mem.splitScalar(u8, content, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \t\r");
        if (!std.mem.startsWith(u8, line, "Project(")) continue;
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        const rhs = line[eq + 1 ..];

        // Extract three quoted fields: "Name", "Path", "{GUID}"
        var parts: [3][]const u8 = .{ "", "", "" };
        var p_idx: usize = 0;
        var pos: usize = 0;
        while (p_idx < 3 and pos < rhs.len) {
            const q1 = std.mem.indexOfScalarPos(u8, rhs, pos, '"') orelse break;
            const q2 = std.mem.indexOfScalarPos(u8, rhs, q1 + 1, '"') orelse break;
            parts[p_idx] = rhs[q1 + 1 .. q2];
            p_idx += 1;
            pos = q2 + 1;
        }
        if (p_idx == 3) {
            const norm_path = try normalizeRelPath(allocator, parts[1]);
            errdefer allocator.free(norm_path);
            const pname = try allocator.dupe(u8, parts[0]);
            errdefer allocator.free(pname);
            const pguid = try allocator.dupe(u8, parts[2]);
            try sln.projects.append(allocator, .{
                .name = pname,
                .path = norm_path,
                .guid = pguid,
            });
        }
    }

    return sln;
}

/// Scan C/C++/RC source content for `#include` directives whose casing does not match
/// any exact file in `available_files` (case-sensitive POSIX filesystems vs Windows headers).
pub fn scanSourceIncludes(
    allocator: std.mem.Allocator,
    source_path: []const u8,
    content: []const u8,
    available_files: []const []const u8,
) ![]IncludeFixup {
    var fixups: std.ArrayList(IncludeFixup) = .empty;
    errdefer {
        for (fixups.items) |*f| f.deinit(allocator);
        fixups.deinit(allocator);
    }

    var line_no: u32 = 1;
    var lines = std.mem.splitScalar(u8, content, '\n');
    while (lines.next()) |raw_line| : (line_no += 1) {
        const line = std.mem.trimStart(u8, raw_line, " \t");
        if (line.len == 0 or line[0] != '#') continue;
        const after_hash = std.mem.trimStart(u8, line[1..], " \t");
        if (!std.mem.startsWith(u8, after_hash, "include")) continue;
        const after_inc = std.mem.trimStart(u8, after_hash[7..], " \t");
        if (after_inc.len < 3) continue;
        const open_ch = after_inc[0];
        if (open_ch != '"' and open_ch != '<') continue;
        const close_ch: u8 = if (open_ch == '"') '"' else '>';
        const end_idx = std.mem.indexOfScalarPos(u8, after_inc, 1, close_ch) orelse continue;
        const raw_inc = after_inc[1..end_idx];

        const norm_inc = try normalizeRelPath(allocator, raw_inc);
        defer allocator.free(norm_inc);

        // Check exact match first
        var exact_found = false;
        for (available_files) |avail| {
            if (std.mem.eql(u8, avail, norm_inc)) {
                exact_found = true;
                break;
            }
        }
        if (exact_found) continue;

        // Look for case-insensitive match
        for (available_files) |avail| {
            if (std.ascii.eqlIgnoreCase(avail, norm_inc)) {
                try fixups.append(allocator, .{
                    .file_path = try allocator.dupe(u8, source_path),
                    .line = line_no,
                    .original_include = try allocator.dupe(u8, raw_inc),
                    .resolved_include = try allocator.dupe(u8, avail),
                });
                break;
            }
        }
    }

    return try fixups.toOwnedSlice(allocator);
}

/// Apply discovered `IncludeFixup` entries to source content, returning rewritten text.
pub fn applyIncludeFixups(allocator: std.mem.Allocator, content: []const u8, fixups: []const IncludeFixup) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var line_no: u32 = 1;
    var lines = std.mem.splitScalar(u8, content, '\n');
    var first = true;
    while (lines.next()) |line| : (line_no += 1) {
        if (!first) try out.append(allocator, '\n');
        first = false;

        var replaced = false;
        for (fixups) |fx| {
            if (fx.line == line_no) {
                if (std.mem.indexOf(u8, line, fx.original_include)) |idx| {
                    try out.appendSlice(allocator, line[0..idx]);
                    try out.appendSlice(allocator, fx.resolved_include);
                    try out.appendSlice(allocator, line[idx + fx.original_include.len ..]);
                    replaced = true;
                    break;
                }
            }
        }
        if (!replaced) {
            try out.appendSlice(allocator, line);
        }
    }

    return try out.toOwnedSlice(allocator);
}

/// Lowercase filenames that are all-uppercase ASCII (matching `--lower-uppercase` mode).
pub fn lowercaseIfAllUpper(allocator: std.mem.Allocator, name: []const u8) ![]u8 {
    var has_alpha = false;
    for (name) |c| {
        if (c >= 'a' and c <= 'z') return try allocator.dupe(u8, name);
        if (c >= 'A' and c <= 'Z') has_alpha = true;
    }
    if (!has_alpha) return try allocator.dupe(u8, name);
    var out = try allocator.alloc(u8, name.len);
    for (name, 0..) |c, idx| {
        out[idx] = std.ascii.toLower(c);
    }
    return out;
}

test "scanner: parse .vcxproj, .vcproj, .dsp, .sln, MSVC flags, and include case fixups" {
    const allocator = std.testing.allocator;

    const vcxproj =
        \\<?xml version="1.0" encoding="utf-8"?>
        \\<Project DefaultTargets="Build">
        \\  <PropertyGroup Label="Globals">
        \\    <ProjectName>DemoApp</ProjectName>
        \\  </PropertyGroup>
        \\  <PropertyGroup Label="Configuration">
        \\    <ConfigurationType>Application</ConfigurationType>
        \\  </PropertyGroup>
        \\  <ItemDefinitionGroup>
        \\    <ClCompile>
        \\      <PreprocessorDefinitions>WIN32;NDEBUG;APP_VER=2;%(PreprocessorDefinitions)</PreprocessorDefinitions>
        \\      <AdditionalIncludeDirectories>include;third_party\inc;%(AdditionalIncludeDirectories)</AdditionalIncludeDirectories>
        \\      <AdditionalOptions>/W4 /O2 /MD %(AdditionalOptions)</AdditionalOptions>
        \\    </ClCompile>
        \\    <Link>
        \\      <SubSystem>Console</SubSystem>
        \\      <AdditionalDependencies>kernel32.lib;User32.lib;%(AdditionalDependencies)</AdditionalDependencies>
        \\    </Link>
        \\  </ItemDefinitionGroup>
        \\  <ItemGroup>
        \\    <ClCompile Include="src\main.c" />
        \\    <ClCompile Include="src\engine.cpp" />
        \\    <ClInclude Include="include\engine.h" />
        \\    <ResourceCompile Include="res\app.rc" />
        \\    <Midl Include="idl\api.idl" />
        \\  </ItemGroup>
        \\</Project>
    ;

    var spec = try parseVcxproj(allocator, vcxproj, "fallback");
    defer spec.deinit(allocator);

    try std.testing.expectEqualStrings("DemoApp", spec.name);
    try std.testing.expectEqual(TargetType.cui_exe, spec.target_type);
    try std.testing.expectEqual(@as(usize, 1), spec.c_sources.items.len);
    try std.testing.expectEqualStrings("src/main.c", spec.c_sources.items[0]);
    try std.testing.expectEqual(@as(usize, 1), spec.cxx_sources.items.len);
    try std.testing.expectEqualStrings("src/engine.cpp", spec.cxx_sources.items[0]);
    try std.testing.expectEqual(@as(usize, 1), spec.rc_sources.items.len);
    try std.testing.expectEqual(@as(usize, 1), spec.idl_sources.items.len);
    try std.testing.expectEqual(@as(usize, 2), spec.include_dirs.items.len);
    try std.testing.expectEqualStrings("third_party/inc", spec.include_dirs.items[1]);
    try std.testing.expectEqual(@as(usize, 2), spec.libraries.items.len);
    try std.testing.expectEqualStrings("user32", spec.libraries.items[1]);

    // .dsp test
    const dsp =
        \\# TARGTYPE "Win32 (x86) Dynamic-Link Library" 0x0102
        \\# ADD CPP /nologo /MT /W3 /O2 /D "WIN32" /D "BUILD_DLL" /I "inc"
        \\# ADD LINK32 gdi32.lib advapi32.lib /DLL
        \\SOURCE=.\dllmain.c
        \\SOURCE=.\exports.rc
    ;
    var dsp_spec = try parseDsp(allocator, dsp, "mydll");
    defer dsp_spec.deinit(allocator);
    try std.testing.expectEqual(TargetType.dll, dsp_spec.target_type);
    try std.testing.expectEqualStrings("dllmain.c", dsp_spec.c_sources.items[0]);
    try std.testing.expectEqualStrings("exports.rc", dsp_spec.rc_sources.items[0]);
    try std.testing.expectEqualStrings("gdi32", dsp_spec.libraries.items[0]);

    // .sln test
    const sln_text =
        \\Microsoft Visual Studio Solution File, Format Version 12.00
        \\Project("{8BC9CEB8-8B4A-11D0-8D11-00A0C91BC942}") = "DemoApp", "DemoApp\DemoApp.vcxproj", "{11111111-2222-3333-4444-555555555555}"
        \\EndProject
    ;
    var sln = try parseSln(allocator, sln_text, "workspace");
    defer sln.deinit(allocator);
    try std.testing.expectEqual(@as(usize, 1), sln.projects.items.len);
    try std.testing.expectEqualStrings("DemoApp", sln.projects.items[0].name);
    try std.testing.expectEqualStrings("DemoApp/DemoApp.vcxproj", sln.projects.items[0].path);

    // Case-mismatch include scan and rewrite
    const src_code =
        \\#include "ENGINE.H"
        \\#include <Windows.h>
        \\int main(void) { return 0; }
    ;
    const avail = [_][]const u8{ "engine.h", "windows.h" };
    const fixups = try scanSourceIncludes(allocator, "src/main.c", src_code, &avail);
    defer {
        for (fixups) |*f| f.deinit(allocator);
        allocator.free(fixups);
    }
    try std.testing.expectEqual(@as(usize, 2), fixups.len);
    try std.testing.expectEqualStrings("engine.h", fixups[0].resolved_include);
    try std.testing.expectEqualStrings("windows.h", fixups[1].resolved_include);

    const rewritten = try applyIncludeFixups(allocator, src_code, fixups);
    defer allocator.free(rewritten);
    try std.testing.expect(std.mem.indexOf(u8, rewritten, "#include \"engine.h\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, rewritten, "#include <windows.h>") != null);
}
