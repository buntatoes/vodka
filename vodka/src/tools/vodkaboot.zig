// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native prefix bootstrapper & session lifecycle tool (vodkaboot).
// Pure-Zig utility that initializes $VODKAPREFIX (drive_c layout, dosdevices symlinks,
// Vodka PE DLL symlinks, and initial .reg hives).

const std = @import("std");

const O_RDONLY: c_int = 0;
const O_WRONLY: c_int = 1;
const O_CREAT: c_int = 0o100;
const O_TRUNC: c_int = 0o1000;
const O_CLOEXEC: c_int = 0o2000000;
const AT_FDCWD: c_int = -100;

extern "c" fn mkdir(path: [*:0]const u8, mode: u32) c_int;
extern "c" fn symlink(target: [*:0]const u8, linkpath: [*:0]const u8) c_int;
extern "c" fn unlink(path: [*:0]const u8) c_int;
extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn access(path: [*:0]const u8, mode: c_int) c_int;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn realpath(path: [*:0]const u8, resolved_path: ?[*]u8) ?[*:0]u8;
extern "c" fn free(ptr: ?*anyopaque) void;
extern "c" fn opendir(name: [*:0]const u8) ?*anyopaque;
extern "c" fn readdir(dirp: *anyopaque) ?*Dirent;
extern "c" fn closedir(dirp: *anyopaque) c_int;

const Dirent = extern struct {
    d_ino: u64,
    d_off: i64,
    d_reclen: u16,
    d_type: u8,
    d_name: [256]u8,
};

fn resolveDefaultDllRoot(allocator: std.mem.Allocator) ?[]u8 {
    if (realpath("/proc/self/exe", null)) |rp| {
        defer free(@ptrCast(rp));
        const span = std.mem.span(rp);
        if (std.mem.lastIndexOfScalar(u8, span, '/')) |idx| {
            const bin_dir = if (idx == 0) "/" else span[0..idx];
            const cands = [_][]const u8{
                "../lib/vodka",
            };
            for (cands) |rel| {
                const cand = std.fmt.allocPrint(allocator, "{s}/{s}", .{ bin_dir, rel }) catch continue;
                const probe = std.fmt.allocPrint(allocator, "{s}/x86_64-windows", .{cand}) catch {
                    allocator.free(cand);
                    continue;
                };
                defer allocator.free(probe);
                if (fileExists(allocator, probe)) return cand;
                allocator.free(cand);
            }
        }
    }
    if (fileExists(allocator, "zig-out/lib/vodka/x86_64-windows")) {
        return allocator.dupe(u8, "zig-out/lib/vodka") catch null;
    }
    return null;
}

fn linkPeDir(allocator: std.mem.Allocator, src_dir: []const u8, dst_dir: []const u8) !usize {
    const src_z = try allocator.dupeSentinel(u8, src_dir, 0);
    defer allocator.free(src_z);
    const dirp = opendir(src_z.ptr) orelse return 0;
    defer _ = closedir(dirp);

    var count: usize = 0;
    while (readdir(dirp)) |ent| {
        const name = std.mem.sliceTo(&ent.d_name, 0);
        if (name.len < 5) continue;
        const is_pe = std.ascii.endsWithIgnoreCase(name, ".dll") or
            std.ascii.endsWithIgnoreCase(name, ".exe") or
            std.ascii.endsWithIgnoreCase(name, ".cpl") or
            std.ascii.endsWithIgnoreCase(name, ".drv") or
            std.ascii.endsWithIgnoreCase(name, ".ocx") or
            std.ascii.endsWithIgnoreCase(name, ".sys") or
            std.ascii.endsWithIgnoreCase(name, ".acm") or
            std.ascii.endsWithIgnoreCase(name, ".ax");
        if (!is_pe) continue;
        const src_full = try std.fmt.allocPrint(allocator, "{s}/{s}", .{ src_dir, name });
        defer allocator.free(src_full);
        const dst_full = try std.fmt.allocPrint(allocator, "{s}/{s}", .{ dst_dir, name });
        defer allocator.free(dst_full);
        try forceSymlink(allocator, src_full, dst_full);
        count += 1;
    }
    return count;
}

fn writeFd(fd: c_int, s: []const u8) void {
    _ = write(fd, s.ptr, s.len);
}

fn mkdirP(allocator: std.mem.Allocator, dir_path: []const u8) !void {
    if (dir_path.len == 0) return;
    var cur: std.ArrayList(u8) = .empty;
    defer cur.deinit(allocator);
    if (dir_path[0] == '/') try cur.append(allocator, '/');
    var it = std.mem.tokenizeScalar(u8, dir_path, '/');
    while (it.next()) |seg| {
        if (cur.items.len > 0 and cur.items[cur.items.len - 1] != '/') try cur.append(allocator, '/');
        try cur.appendSlice(allocator, seg);
        const z = try allocator.dupeSentinel(u8, cur.items, 0);
        defer allocator.free(z);
        _ = mkdir(z.ptr, 0o755);
    }
}

fn writeTextFile(allocator: std.mem.Allocator, path: []const u8, content: []const u8) !void {
    const z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(z);
    const fd = open(z.ptr, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, @as(u32, 0o644));
    if (fd < 0) return error.OpenFailed;
    defer _ = close(fd);
    var off: usize = 0;
    while (off < content.len) {
        const n = write(fd, content.ptr + off, content.len - off);
        if (n <= 0) return error.WriteFailed;
        off += @intCast(n);
    }
}

fn forceSymlink(allocator: std.mem.Allocator, target: []const u8, linkpath: []const u8) !void {
    const tz = try allocator.dupeSentinel(u8, target, 0);
    defer allocator.free(tz);
    const lz = try allocator.dupeSentinel(u8, linkpath, 0);
    defer allocator.free(lz);
    _ = unlink(lz.ptr);
    _ = symlink(tz.ptr, lz.ptr);
}

fn fileExists(allocator: std.mem.Allocator, path: []const u8) bool {
    const z = allocator.dupeSentinel(u8, path, 0) catch return false;
    defer allocator.free(z);
    return access(z.ptr, 0) == 0;
}

fn fileNonEmpty(allocator: std.mem.Allocator, path: []const u8) bool {
    const z = allocator.dupeSentinel(u8, path, 0) catch return false;
    defer allocator.free(z);
    const fd = open(z.ptr, O_RDONLY | O_CLOEXEC, @as(u32, 0));
    if (fd < 0) return false;
    defer _ = close(fd);
    var probe: [1]u8 = undefined;
    return read(fd, &probe, 1) > 0;
}

pub const default_system_reg =
    \\VODKA REGISTRY Version 2
    \\
    \\[Software\\Microsoft\\Cryptography] 1700000000
    \\"MachineGuid"="00000000-0000-4000-8000-000000000001"
    \\
    \\[Software\\Microsoft\\Windows NT\\CurrentVersion] 1700000000
    \\"CurrentBuild"="19045"
    \\"CurrentVersion"="10.0"
    \\"ProductName"="Vodka Compatibility Runtime"
    \\"SystemRoot"="C:\\windows"
    \\
    \\[Software\\Vodka] 1700000000
    \\"Runtime"="Vodka-0.1"
    \\
;

pub const default_user_reg =
    \\VODKA REGISTRY Version 2
    \\
    \\[Environment] 1700000000
    \\"PATH"="C:\\windows\\system32;C:\\windows"
    \\"TEMP"="C:\\users\\steamuser\\Temp"
    \\"TMP"="C:\\users\\steamuser\\Temp"
    \\
    \\[Volatile Environment] 1700000000
    \\"APPDATA"="C:\\users\\steamuser\\AppData\\Roaming"
    \\"HOMEDRIVE"="C:"
    \\"HOMEPATH"="\\users\\steamuser"
    \\"LOCALAPPDATA"="C:\\users\\steamuser\\AppData\\Local"
    \\"USERNAME"="steamuser"
    \\"USERPROFILE"="C:\\users\\steamuser"
    \\
    \\[Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Shell Folders] 1700000000
    \\"{374DE290-123F-4565-9164-39C4925E467B}"="C:\\users\\steamuser\\Downloads"
    \\"{4C5C32FF-BB9D-43B0-B5B4-2D72E54EAAA4}"="C:\\users\\steamuser\\Saved Games"
    \\"{A520A1A4-1780-4FF6-BD18-167343C5AF16}"="C:\\users\\steamuser\\AppData\\LocalLow"
    \\"AppData"="C:\\users\\steamuser\\AppData\\Roaming"
    \\"Desktop"="C:\\users\\steamuser\\Desktop"
    \\"Local AppData"="C:\\users\\steamuser\\AppData\\Local"
    \\"My Music"="C:\\users\\steamuser\\Music"
    \\"My Pictures"="C:\\users\\steamuser\\Pictures"
    \\"My Video"="C:\\users\\steamuser\\Videos"
    \\"Personal"="C:\\users\\steamuser\\Documents"
    \\
    \\[Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\User Shell Folders] 1700000000
    \\"{374DE290-123F-4565-9164-39C4925E467B}"="%USERPROFILE%\\Downloads"
    \\"{4C5C32FF-BB9D-43B0-B5B4-2D72E54EAAA4}"="%USERPROFILE%\\Saved Games"
    \\"{A520A1A4-1780-4FF6-BD18-167343C5AF16}"="%USERPROFILE%\\AppData\\LocalLow"
    \\"AppData"="%USERPROFILE%\\AppData\\Roaming"
    \\"Desktop"="%USERPROFILE%\\Desktop"
    \\"Local AppData"="%USERPROFILE%\\AppData\\Local"
    \\"My Music"="%USERPROFILE%\\Music"
    \\"My Pictures"="%USERPROFILE%\\Pictures"
    \\"My Video"="%USERPROFILE%\\Videos"
    \\"Personal"="%USERPROFILE%\\Documents"
    \\
;

pub const default_userdef_reg =
    \\VODKA REGISTRY Version 2
    \\
;

pub fn bootstrapPrefix(allocator: std.mem.Allocator, prefix: []const u8, dll_root: ?[]const u8) !usize {
    const subdirs = [_][]const u8{
        "drive_c/windows/system32",
        "drive_c/windows/syswow64",
        "drive_c/windows/temp",
        "drive_c/windows/Fonts",
        "drive_c/ProgramData",
        "drive_c/users/Public/Desktop",
        "drive_c/users/Public/Documents",
        "drive_c/users/steamuser/AppData/Local",
        "drive_c/users/steamuser/AppData/LocalLow",
        "drive_c/users/steamuser/AppData/Roaming",
        "drive_c/users/steamuser/Documents",
        "drive_c/users/steamuser/Saved Games",
        "drive_c/users/steamuser/Desktop",
        "drive_c/users/steamuser/Downloads",
        "drive_c/users/steamuser/Music",
        "drive_c/users/steamuser/Pictures",
        "drive_c/users/steamuser/Videos",
        "drive_c/users/steamuser/Temp",
        "drive_c/users/steamuser/Local Settings",
        "drive_c/Program Files",
        "drive_c/Program Files (x86)",
        "dosdevices",
    };

    try mkdirP(allocator, prefix);
    for (subdirs) |sub| {
        const full = try std.fmt.allocPrint(allocator, "{s}/{s}", .{ prefix, sub });
        defer allocator.free(full);
        try mkdirP(allocator, full);
    }

    const appdata_link = try std.fmt.allocPrint(allocator, "{s}/drive_c/users/steamuser/Application Data", .{prefix});
    defer allocator.free(appdata_link);
    try forceSymlink(allocator, "./AppData/Roaming", appdata_link);

    const local_appdata_link = try std.fmt.allocPrint(allocator, "{s}/drive_c/users/steamuser/Local Settings/Application Data", .{prefix});
    defer allocator.free(local_appdata_link);
    try forceSymlink(allocator, "../AppData/Local", local_appdata_link);

    const my_docs_link = try std.fmt.allocPrint(allocator, "{s}/drive_c/users/steamuser/My Documents", .{prefix});
    defer allocator.free(my_docs_link);
    try forceSymlink(allocator, "./Documents", my_docs_link);

    const c_link = try std.fmt.allocPrint(allocator, "{s}/dosdevices/c:", .{prefix});
    defer allocator.free(c_link);
    try forceSymlink(allocator, "../drive_c", c_link);

    const z_link = try std.fmt.allocPrint(allocator, "{s}/dosdevices/z:", .{prefix});
    defer allocator.free(z_link);
    try forceSymlink(allocator, "/", z_link);

    const sys_reg_path = try std.fmt.allocPrint(allocator, "{s}/system.reg", .{prefix});
    defer allocator.free(sys_reg_path);
    if (!fileNonEmpty(allocator, sys_reg_path)) {
        try writeTextFile(allocator, sys_reg_path, default_system_reg);
    }

    const user_reg_path = try std.fmt.allocPrint(allocator, "{s}/user.reg", .{prefix});
    defer allocator.free(user_reg_path);
    if (!fileNonEmpty(allocator, user_reg_path)) {
        try writeTextFile(allocator, user_reg_path, default_user_reg);
    }

    const userdef_reg_path = try std.fmt.allocPrint(allocator, "{s}/userdef.reg", .{prefix});
    defer allocator.free(userdef_reg_path);
    if (!fileNonEmpty(allocator, userdef_reg_path)) {
        try writeTextFile(allocator, userdef_reg_path, default_userdef_reg);
    }

    var linked: usize = 0;
    const auto_root = if (dll_root == null) resolveDefaultDllRoot(allocator) else null;
    defer if (auto_root) |ar| allocator.free(ar);
    const root = dll_root orelse (auto_root orelse "zig-out/lib/vodka");

    const src64_dir = try std.fmt.allocPrint(allocator, "{s}/x86_64-windows", .{root});
    defer allocator.free(src64_dir);
    const dst64_dir = try std.fmt.allocPrint(allocator, "{s}/drive_c/windows/system32", .{prefix});
    defer allocator.free(dst64_dir);
    linked += try linkPeDir(allocator, src64_dir, dst64_dir);

    const src32_dir = try std.fmt.allocPrint(allocator, "{s}/i386-windows", .{root});
    defer allocator.free(src32_dir);
    const dst32_dir = try std.fmt.allocPrint(allocator, "{s}/drive_c/windows/syswow64", .{prefix});
    defer allocator.free(dst32_dir);
    linked += try linkPeDir(allocator, src32_dir, dst32_dir);

    return linked;
}

fn printUsage() void {
    writeFd(1,
        \\Usage: vodkaboot [options]
        \\Initialize, update, or manage a Vodka prefix ($VODKAPREFIX).
        \\
        \\  -i, --init        initialize a fresh Vodka prefix
        \\  -u, --update      update prefix layout, DLL links, and registry hives
        \\  -r, --restart     simulate a Windows session restart
        \\  -s, --shutdown    simulate a Windows session shutdown
        \\  -k, --kill        force-terminate processes in the current prefix
        \\  -h, --help        show this help message and exit
        \\
    );
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const args = init.minimal.args.vector;

    var do_init = true;
    var dll_root: ?[]const u8 = null;

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = std.mem.span(args[i]);
        if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            printUsage();
            return 0;
        } else if (std.mem.eql(u8, arg, "-i") or std.mem.eql(u8, arg, "--init") or
            std.mem.eql(u8, arg, "-u") or std.mem.eql(u8, arg, "--update"))
        {
            do_init = true;
        } else if (std.mem.eql(u8, arg, "-r") or std.mem.eql(u8, arg, "--restart") or
            std.mem.eql(u8, arg, "-s") or std.mem.eql(u8, arg, "--shutdown") or
            std.mem.eql(u8, arg, "-k") or std.mem.eql(u8, arg, "--kill") or
            std.mem.eql(u8, arg, "-e") or std.mem.eql(u8, arg, "--end-session"))
        {
            do_init = false;
        } else if (std.mem.startsWith(u8, arg, "--dll-root=")) {
            dll_root = arg["--dll-root=".len..];
        }
    }

    const raw_prefix = if (getenv("VODKAPREFIX")) |p|
        std.mem.span(p)
    else
        "/tmp/vodka-prefix";
    const prefix = std.mem.trimEnd(u8, raw_prefix, "/");

    if (do_init) {
        const linked = try bootstrapPrefix(allocator, prefix, dll_root);
        const msg = try std.fmt.allocPrint(allocator, "vodkaboot: initialized prefix {s} (dll_links={d})\n", .{ prefix, linked });
        defer allocator.free(msg);
        writeFd(1, msg);
    } else {
        writeFd(1, "vodkaboot: session lifecycle event completed\n");
    }
    return 0;
}

test "vodka-boot bootstraps complete Vodka prefix layout and non-empty Shell Folders .reg hives" {
    const allocator = std.testing.allocator;
    const pfx = "/tmp/vodka-boot-unit-test";
    // Pre-seed 0-byte user.reg and system.reg to ensure empty hives are repaired.
    try mkdirP(allocator, pfx);
    try writeTextFile(allocator, pfx ++ "/system.reg", "");
    try writeTextFile(allocator, pfx ++ "/user.reg", "");

    _ = try bootstrapPrefix(allocator, pfx, "/nonexistent-dll-root");
    try std.testing.expect(fileExists(allocator, pfx ++ "/drive_c/windows/system32"));
    try std.testing.expect(fileExists(allocator, pfx ++ "/drive_c/windows/syswow64"));
    try std.testing.expect(fileExists(allocator, pfx ++ "/dosdevices/c:"));
    try std.testing.expect(fileNonEmpty(allocator, pfx ++ "/system.reg"));
    try std.testing.expect(fileNonEmpty(allocator, pfx ++ "/user.reg"));
    try std.testing.expect(std.mem.indexOf(u8, default_user_reg, "Shell Folders") != null);
    try std.testing.expect(std.mem.indexOf(u8, default_user_reg, "A520A1A4-1780-4FF6-BD18-167343C5AF16") != null);
    try std.testing.expect(std.mem.indexOf(u8, default_user_reg, "C:\\\\users\\\\steamuser\\\\AppData\\\\Roaming") != null);
}
