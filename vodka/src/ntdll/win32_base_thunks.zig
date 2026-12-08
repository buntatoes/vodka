// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Core Win32, Advapi32, WinRT, CRT, VC++ runtime, OLE32/OLEAUT32, Shell32,
// Shlwapi, Version, Crypt32, and DbgHelp thunks for libvodka_ntdll.so.

const std = @import("std");
const builtin = @import("builtin");
const path_mod = @import("path.zig");
const os_thunks = @import("os_thunks.zig");
const proc_thunks = @import("proc_thunks.zig");
const crt_win32_thunks = @import("crt_win32_thunks.zig");
const win32_deep_thunks = @import("win32_deep_thunks.zig");
const desktop_thunks = @import("desktop_thunks.zig");
const audio_thunks = @import("audio_thunks.zig");
const reg_thunks = @import("reg_thunks.zig");
const seh = @import("seh.zig");
const loader = @import("loader.zig");
const cpu_topology = @import("cpu_topology.zig");

const win64_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64) .{ .x86_64_win = .{} } else .c;

const INVALID_HANDLE_VALUE: usize = std.math.maxInt(usize);
const FILE_ATTRIBUTE_READONLY: u32 = 0x01;
const FILE_ATTRIBUTE_DIRECTORY: u32 = 0x10;
const FILE_ATTRIBUTE_ARCHIVE: u32 = 0x20;
const FILE_ATTRIBUTE_NORMAL: u32 = 0x80;

const ERROR_SUCCESS: u32 = 0;
const ERROR_FILE_NOT_FOUND: u32 = 2;
const ERROR_ACCESS_DENIED: u32 = 5;
const ERROR_INVALID_HANDLE: u32 = 6;
const ERROR_NO_MORE_FILES: u32 = 18;
const ERROR_FILE_EXISTS: u32 = 80;
const ERROR_INVALID_PARAMETER: u32 = 87;
const ERROR_INSUFFICIENT_BUFFER: u32 = 122;
const ERROR_MOD_NOT_FOUND: u32 = 126;
const ERROR_ALREADY_EXISTS: u32 = 183;
const ERROR_NO_MORE_ITEMS: u32 = 259;
const ERROR_OLD_WIN_VERSION: u32 = 1150;

const S_OK: i32 = 0;
const S_FALSE: i32 = 1;
const E_NOINTERFACE: i32 = @bitCast(@as(u32, 0x80004002));
const E_POINTER: i32 = @bitCast(@as(u32, 0x80004003));
const E_FAIL: i32 = @bitCast(@as(u32, 0x80004005));
const E_OUTOFMEMORY: i32 = @bitCast(@as(u32, 0x8007000E));
const E_INVALIDARG: i32 = @bitCast(@as(u32, 0x80070057));
const REGDB_E_CLASSNOTREG: i32 = @bitCast(@as(u32, 0x80040154));
const DISP_E_TYPEMISMATCH: i32 = @bitCast(@as(u32, 0x80020005));
const DISP_E_BADINDEX: i32 = @bitCast(@as(u32, 0x8002000B));
const HRESULT_FILE_NOT_FOUND: i32 = @bitCast(@as(u32, 0x80070002));

const O_RDONLY: c_int = 0;
const O_WRONLY: c_int = 1;
const O_CREAT: c_int = 0o100;
const O_EXCL: c_int = 0o200;
const O_TRUNC: c_int = 0o1000;
const O_CLOEXEC: c_int = 0o2000000;

const AT_FDCWD: c_int = -100;
const AT_EMPTY_PATH: c_int = 0x1000;
const STATX_BASIC_STATS: u32 = 0x07ff;
const S_IFMT: u32 = 0o170000;
const S_IFDIR: u32 = 0o040000;
const UTIME_OMIT: i64 = 0x3ffffffe;
const FIONREAD: c_ulong = 0x541B;
const FILETIME_EPOCH_DIFF_SECS: i64 = 11644473600;
const TICKS_PER_SEC: i64 = 10_000_000;

const Timespec = extern struct { tv_sec: i64, tv_nsec: i64 };
const StatxTimestamp = extern struct { tv_sec: i64, tv_nsec: u32, __reserved: i32 };
const Statx = extern struct {
    stx_mask: u32,
    stx_blksize: u32,
    stx_attributes: u64,
    stx_nlink: u32,
    stx_uid: u32,
    stx_gid: u32,
    stx_mode: u16,
    __spare0: [1]u16,
    stx_ino: u64,
    stx_size: u64,
    stx_blocks: u64,
    stx_attributes_mask: u64,
    stx_atime: StatxTimestamp,
    stx_btime: StatxTimestamp,
    stx_ctime: StatxTimestamp,
    stx_mtime: StatxTimestamp,
    stx_rdev_major: u32,
    stx_rdev_minor: u32,
    stx_dev_major: u32,
    stx_dev_minor: u32,
    stx_mnt_id: u64,
    stx_dio_mem_align: u32,
    stx_dio_offset_align: u32,
    __spare3: [12]u64,
};

const Dirent = extern struct {
    d_ino: u64,
    d_off: i64,
    d_reclen: u16,
    d_type: u8,
    d_name: [256]u8,
};

const Statvfs = extern struct {
    f_bsize: c_ulong,
    f_frsize: c_ulong,
    f_blocks: u64,
    f_bfree: u64,
    f_bavail: u64,
    f_files: u64,
    f_ffree: u64,
    f_favail: u64,
    f_fsid: c_ulong,
    f_flag: c_ulong,
    f_namemax: c_ulong,
    __f_spare: [6]c_int,
};

const PosixTm = extern struct {
    tm_sec: c_int,
    tm_min: c_int,
    tm_hour: c_int,
    tm_mday: c_int,
    tm_mon: c_int,
    tm_year: c_int,
    tm_wday: c_int,
    tm_yday: c_int,
    tm_isdst: c_int,
    tm_gmtoff: c_long,
    tm_zone: ?[*:0]const u8,
};

extern "c" fn malloc(size: usize) ?*anyopaque;
extern "c" fn calloc(nmemb: usize, size: usize) ?*anyopaque;
extern "c" fn realloc(ptr: ?*anyopaque, size: usize) ?*anyopaque;
extern "c" fn free(ptr: ?*anyopaque) void;
extern "c" fn malloc_usable_size(ptr: ?*anyopaque) usize;
extern "c" fn open(p: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn unlink(p: [*:0]const u8) c_int;
extern "c" fn rmdir(p: [*:0]const u8) c_int;
extern "c" fn mkdir(p: [*:0]const u8, mode: u32) c_int;
extern "c" fn rename(oldpath: [*:0]const u8, newpath: [*:0]const u8) c_int;
extern "c" fn chmod(p: [*:0]const u8, mode: u32) c_int;
extern "c" fn ftruncate(fd: c_int, length: i64) c_int;
extern "c" fn futimens(fd: c_int, times: *const [2]Timespec) c_int;
extern "c" fn statx(dirfd: c_int, pathname: [*:0]const u8, flags: c_int, mask: u32, buf: *Statx) c_int;
extern "c" fn statvfs(path: [*:0]const u8, buf: *Statvfs) c_int;
extern "c" fn opendir(name: [*:0]const u8) ?*anyopaque;
extern "c" fn readdir(dirp: *anyopaque) ?*Dirent;
extern "c" fn closedir(dirp: *anyopaque) c_int;
extern "c" fn getcwd(buf: [*]u8, size: usize) ?[*:0]u8;
extern "c" fn readlink(path: [*:0]const u8, buf: [*]u8, bufsiz: usize) isize;
extern "c" fn ioctl(fd: c_int, request: c_ulong, ...) c_int;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn getpid() c_int;
extern "c" fn getppid() c_int;
extern "c" fn sysconf(name: c_int) c_long;
extern "c" fn clock_gettime(clk_id: c_int, tp: *Timespec) c_int;
extern "c" fn nanosleep(req: *const Timespec, rem: ?*Timespec) c_int;
extern "c" fn localtime_r(timep: *const i64, result: *PosixTm) ?*PosixTm;
extern "c" fn pthread_exit(retval: ?*anyopaque) noreturn;
extern "c" fn _exit(status: c_int) noreturn;
extern var environ: [*:null]?[*:0]u8;

const SpinLock = struct {
    locked: std.atomic.Value(u8) = std.atomic.Value(u8).init(0),
    fn lock(self: *SpinLock) void {
        while (self.locked.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }
    fn unlock(self: *SpinLock) void {
        self.locked.store(0, .release);
    }
};

// ============================================================================
// Common Win32 Structures & Conversion Helpers
// ============================================================================

pub const FileTime = extern struct {
    dwLowDateTime: u32 = 0,
    dwHighDateTime: u32 = 0,
};

pub const SystemTime = extern struct {
    wYear: u16 = 0,
    wMonth: u16 = 0,
    wDayOfWeek: u16 = 0,
    wDay: u16 = 0,
    wHour: u16 = 0,
    wMinute: u16 = 0,
    wSecond: u16 = 0,
    wMilliseconds: u16 = 0,
};

pub const TimeZoneInformation = extern struct {
    Bias: i32 = 0,
    StandardName: [32]u16 = @splat(0),
    StandardDate: SystemTime = .{},
    StandardBias: i32 = 0,
    DaylightName: [32]u16 = @splat(0),
    DaylightDate: SystemTime = .{},
    DaylightBias: i32 = 0,
};

pub const DynamicTimeZoneInformation = extern struct {
    Bias: i32 = 0,
    StandardName: [32]u16 = @splat(0),
    StandardDate: SystemTime = .{},
    StandardBias: i32 = 0,
    DaylightName: [32]u16 = @splat(0),
    DaylightDate: SystemTime = .{},
    DaylightBias: i32 = 0,
    TimeZoneKeyName: [128]u16 = @splat(0),
    DynamicDaylightTimeDisabled: u8 = 0,
    _pad: [3]u8 = @splat(0),
};

pub const Win32FindDataW = extern struct {
    dwFileAttributes: u32 = 0,
    ftCreationTime: FileTime = .{},
    ftLastAccessTime: FileTime = .{},
    ftLastWriteTime: FileTime = .{},
    nFileSizeHigh: u32 = 0,
    nFileSizeLow: u32 = 0,
    dwReserved0: u32 = 0,
    dwReserved1: u32 = 0,
    cFileName: [260]u16 = @splat(0),
    cAlternateFileName: [14]u16 = @splat(0),
};

pub const Win32FileAttributeData = extern struct {
    dwFileAttributes: u32 = 0,
    ftCreationTime: FileTime = .{},
    ftLastAccessTime: FileTime = .{},
    ftLastWriteTime: FileTime = .{},
    nFileSizeHigh: u32 = 0,
    nFileSizeLow: u32 = 0,
};

pub const ByHandleFileInformation = extern struct {
    dwFileAttributes: u32 = 0,
    ftCreationTime: FileTime = .{},
    ftLastAccessTime: FileTime = .{},
    ftLastWriteTime: FileTime = .{},
    dwVolumeSerialNumber: u32 = 0,
    nFileSizeHigh: u32 = 0,
    nFileSizeLow: u32 = 0,
    nNumberOfLinks: u32 = 0,
    nFileIndexHigh: u32 = 0,
    nFileIndexLow: u32 = 0,
};

pub const StartupInfo = extern struct {
    cb: u32 = 0,
    _pad0: u32 = 0,
    lpReserved: ?*anyopaque = null,
    lpDesktop: ?*anyopaque = null,
    lpTitle: ?*anyopaque = null,
    dwX: u32 = 0,
    dwY: u32 = 0,
    dwXSize: u32 = 0,
    dwYSize: u32 = 0,
    dwXCountChars: u32 = 0,
    dwYCountChars: u32 = 0,
    dwFillAttribute: u32 = 0,
    dwFlags: u32 = 0,
    wShowWindow: u16 = 0,
    cbReserved2: u16 = 0,
    _pad1: u32 = 0,
    lpReserved2: ?*u8 = null,
    hStdInput: usize = 0,
    hStdOutput: usize = 0,
    hStdError: usize = 0,
};

pub const CpInfo = extern struct {
    MaxCharSize: u32 = 1,
    DefaultChar: [2]u8 = .{ '?', 0 },
    LeadByte: [12]u8 = @splat(0),
};

pub const SystemPowerStatus = extern struct {
    ACLineStatus: u8 = 1,
    BatteryFlag: u8 = 128,
    BatteryLifePercent: u8 = 255,
    SystemStatusFlag: u8 = 0,
    BatteryLifeTime: u32 = 0xFFFFFFFF,
    BatteryFullLifeTime: u32 = 0xFFFFFFFF,
};

pub const Overlapped = extern struct {
    Internal: usize = 0,
    InternalHigh: usize = 0,
    Offset: u32 = 0,
    OffsetHigh: u32 = 0,
    hEvent: usize = 0,
};

pub const SListEntry = extern struct {
    Next: ?*SListEntry = null,
};

pub const SListHeader = extern struct {
    Alignment: u64 = 0,
    Region: u64 = 0,
};

pub const OsVersionInfoW = extern struct {
    dwOSVersionInfoSize: u32 = 0,
    dwMajorVersion: u32 = 0,
    dwMinorVersion: u32 = 0,
    dwBuildNumber: u32 = 0,
    dwPlatformId: u32 = 0,
    szCSDVersion: [128]u16 = @splat(0),
};

pub const OsVersionInfoExW = extern struct {
    dwOSVersionInfoSize: u32 = 0,
    dwMajorVersion: u32 = 0,
    dwMinorVersion: u32 = 0,
    dwBuildNumber: u32 = 0,
    dwPlatformId: u32 = 0,
    szCSDVersion: [128]u16 = @splat(0),
    wServicePackMajor: u16 = 0,
    wServicePackMinor: u16 = 0,
    wSuiteMask: u16 = 0,
    wProductType: u8 = 0,
    wReserved: u8 = 0,
};

pub const ProcessEntry32 = extern struct {
    dwSize: u32 = 0,
    cntUsage: u32 = 0,
    th32ProcessID: u32 = 0,
    _pad0: u32 = 0,
    th32DefaultHeapID: usize = 0,
    th32ModuleID: u32 = 0,
    cntThreads: u32 = 0,
    th32ParentProcessID: u32 = 0,
    pcPriClassBase: i32 = 0,
    dwFlags: u32 = 0,
    szExeFile: [260]u8 = @splat(0),
    _pad1: [4]u8 = @splat(0),
};

pub const ThreadEntry32 = extern struct {
    dwSize: u32 = 0,
    cntUsage: u32 = 0,
    th32ThreadID: u32 = 0,
    th32OwnerProcessID: u32 = 0,
    tpBasePri: i32 = 0,
    tpDeltaPri: i32 = 0,
    dwFlags: u32 = 0,
};

pub const HStringHeader = extern struct {
    flags: u32 = 0,
    length: u32 = 0,
    ref_count: u32 = 0,
    _pad: u32 = 0,
    buffer: ?[*:0]const u16 = null,
};

pub const Variant = extern struct {
    vt: u16 = 0,
    wReserved1: u16 = 0,
    wReserved2: u16 = 0,
    wReserved3: u16 = 0,
    data1: u64 = 0,
    data2: u64 = 0,
};

pub const SafeArrayBound = extern struct {
    cElements: u32 = 0,
    lLbound: i32 = 0,
};

pub const SafeArray = extern struct {
    cDims: u16 = 0,
    fFeatures: u16 = 0,
    cbElements: u32 = 0,
    cLocks: u32 = 0,
    _pad: u32 = 0,
    pvData: ?*anyopaque = null,
    rgsabound: [1]SafeArrayBound = .{.{}},
};

pub const OnExitFn = *const fn () callconv(win64_cc) c_int;
pub const OnExitTable = extern struct {
    _first: ?[*]?OnExitFn = null,
    _last: ?[*]?OnExitFn = null,
    _end: ?[*]?OnExitFn = null,
};

pub const StdExceptionData = extern struct {
    _What: ?[*:0]const u8 = null,
    _DoFree: u8 = 0,
    _pad: [7]u8 = @splat(0),
};

pub const TypeInfoNode = extern struct {
    _MemPtr: ?*anyopaque = null,
    _Next: ?*TypeInfoNode = null,
};

pub const VsFixedFileInfo = extern struct {
    dwSignature: u32 = 0xFEEF04BD,
    dwStrucVersion: u32 = 0x00010000,
    dwFileVersionMS: u32 = (10 << 16) | 0,
    dwFileVersionLS: u32 = (19045 << 16) | 0,
    dwProductVersionMS: u32 = (10 << 16) | 0,
    dwProductVersionLS: u32 = (19045 << 16) | 0,
    dwFileFlagsMask: u32 = 0x3F,
    dwFileFlags: u32 = 0,
    dwFileOS: u32 = 0x00040004,
    dwFileType: u32 = 2,
    dwFileSubtype: u32 = 0,
    dwFileDateMS: u32 = 0,
    dwFileDateLS: u32 = 0,
};

pub const CertContext = extern struct {
    dwCertEncodingType: u32 = 1,
    _pad0: u32 = 0,
    pbCertEncoded: ?[*]u8 = null,
    cbCertEncoded: u32 = 0,
    _pad1: u32 = 0,
    pCertInfo: ?*anyopaque = null,
    hCertStore: usize = 0,
};

pub const CertChainPolicyStatus = extern struct {
    cbSize: u32 = 0,
    dwError: u32 = 0,
    lChainIndex: i32 = 0,
    lElementIndex: i32 = 0,
    pvExtraPolicyStatus: ?*anyopaque = null,
};

comptime {
    if (@sizeOf(Win32FindDataW) != 592) @compileError("Win32FindDataW ABI size mismatch");
    if (@sizeOf(Win32FileAttributeData) != 36) @compileError("Win32FileAttributeData ABI size mismatch");
    if (@sizeOf(ByHandleFileInformation) != 52) @compileError("ByHandleFileInformation ABI size mismatch");
    if (@sizeOf(SystemTime) != 16) @compileError("SystemTime ABI size mismatch");
    if (@sizeOf(TimeZoneInformation) != 172) @compileError("TimeZoneInformation ABI size mismatch");
    if (@sizeOf(DynamicTimeZoneInformation) != 432) @compileError("DynamicTimeZoneInformation ABI size mismatch");
    if (@sizeOf(StartupInfo) != 104) @compileError("StartupInfo ABI size mismatch");
    if (@sizeOf(OsVersionInfoExW) != 284) @compileError("OsVersionInfoExW ABI size mismatch");
    if (@sizeOf(HStringHeader) != 24) @compileError("HStringHeader ABI size mismatch");
    if (@sizeOf(Variant) != 24) @compileError("Variant ABI size mismatch");
}

fn utf16Len(s: [*:0]const u16) usize {
    var n: usize = 0;
    while (s[n] != 0) : (n += 1) {}
    return n;
}

fn writeUtf8ToUtf16(src: []const u8, dst: []u16) usize {
    if (dst.len == 0) return 0;
    var out_i: usize = 0;
    var i: usize = 0;
    while (i < src.len) {
        const seq_len = std.unicode.utf8ByteSequenceLength(src[i]) catch 1;
        var cp: u21 = src[i];
        if (seq_len > 1 and i + seq_len <= src.len) {
            cp = std.unicode.utf8Decode(src[i .. i + seq_len]) catch src[i];
            i += seq_len;
        } else {
            i += 1;
        }
        if (cp <= 0xFFFF) {
            if (out_i + 1 >= dst.len) break;
            dst[out_i] = @intCast(cp);
            out_i += 1;
        } else {
            if (out_i + 2 >= dst.len) break;
            const v = cp - 0x10000;
            dst[out_i] = @intCast(0xD800 | (v >> 10));
            dst[out_i + 1] = @intCast(0xDC00 | (v & 0x3FF));
            out_i += 2;
        }
    }
    dst[out_i] = 0;
    return out_i;
}

fn measureUtf8AsUtf16(src: []const u8) usize {
    var out_i: usize = 0;
    var i: usize = 0;
    while (i < src.len) {
        const seq_len = std.unicode.utf8ByteSequenceLength(src[i]) catch 1;
        var cp: u21 = src[i];
        if (seq_len > 1 and i + seq_len <= src.len) {
            cp = std.unicode.utf8Decode(src[i .. i + seq_len]) catch src[i];
            i += seq_len;
        } else {
            i += 1;
        }
        out_i += if (cp <= 0xFFFF) @as(usize, 1) else @as(usize, 2);
    }
    return out_i;
}

fn writeAsciiToUtf16Fixed(comptime N: usize, src: []const u8, dst: *[N]u16) void {
    @memset(dst, 0);
    const n = @min(src.len, N - 1);
    for (0..n) |i| dst[i] = src[i];
}

fn asciiEqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

fn winPathWToPosixAlloc(allocator: std.mem.Allocator, wstr: [*:0]const u16) ![:0]u8 {
    const utf8 = try path_mod.utf16ZToUtf8Alloc(allocator, wstr);
    defer allocator.free(utf8);
    return try path_mod.win32ToPosixAlloc(allocator, utf8, null);
}

fn unixTsToFileTime(sec: i64, nsec: u32) FileTime {
    const s = if (sec + FILETIME_EPOCH_DIFF_SECS < 0) @as(u64, 0) else @as(u64, @intCast(sec + FILETIME_EPOCH_DIFF_SECS));
    const ticks: u64 = s * @as(u64, @intCast(TICKS_PER_SEC)) + @as(u64, nsec / 100);
    return .{
        .dwLowDateTime = @truncate(ticks),
        .dwHighDateTime = @truncate(ticks >> 32),
    };
}

fn fileTimeToU64(ft: FileTime) u64 {
    return (@as(u64, ft.dwHighDateTime) << 32) | @as(u64, ft.dwLowDateTime);
}

fn u64ToFileTime(ticks: u64) FileTime {
    return .{
        .dwLowDateTime = @truncate(ticks),
        .dwHighDateTime = @truncate(ticks >> 32),
    };
}

fn statxToWinAttributes(st: *const Statx) u32 {
    if ((st.stx_mode & S_IFMT) == S_IFDIR) return FILE_ATTRIBUTE_DIRECTORY;
    var attr: u32 = FILE_ATTRIBUTE_ARCHIVE;
    if ((st.stx_mode & 0o222) == 0) attr |= FILE_ATTRIBUTE_READONLY;
    return if (attr == 0) FILE_ATTRIBUTE_NORMAL else attr;
}

fn nowMonotonicNs() i64 {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(1, &ts); // CLOCK_MONOTONIC
    return ts.tv_sec * 1_000_000_000 + ts.tv_nsec;
}

fn ensureParentDirsExist(posix_path: []const u8) void {
    if (posix_path.len == 0) return;
    var buf: [2048]u8 = undefined;
    const n = @min(posix_path.len, buf.len - 1);
    @memcpy(buf[0..n], posix_path[0..n]);
    buf[n] = 0;

    var i: usize = 1;
    while (i < n) : (i += 1) {
        if (buf[i] == '/') {
            buf[i] = 0;
            _ = mkdir(@ptrCast(&buf), 0o755);
            buf[i] = '/';
        }
    }
    _ = mkdir(@ptrCast(&buf), 0o755);
}

// ============================================================================
// Part 1: Kernel32 — Directory Enumeration (FindFirstFileW/ExW, FindNextFileW, FindClose)
// ============================================================================

const WideFindEntry = struct {
    in_use: bool = false,
    dirp: ?*anyopaque = null,
    dir_path: [1024]u8 = @splat(0),
    dir_len: usize = 0,
    pattern: [260]u8 = @splat(0),
    pattern_len: usize = 0,
};

const WIDE_FIND_HANDLE_BASE: usize = 0x3800;
const MAX_WIDE_FINDS: usize = 128;
var g_wide_find_lock = SpinLock{};
var g_wide_finds: [MAX_WIDE_FINDS]WideFindEntry = @splat(.{});

fn winWildcardMatch(pattern: []const u8, name: []const u8) bool {
    // Windows semantics: "*.*" matches all files including those without dots.
    if (std.mem.eql(u8, pattern, "*") or std.mem.eql(u8, pattern, "*.*")) return true;
    return proc_thunks.wildcardMatch(pattern, name);
}

fn fillNextWideMatch(entry: *WideFindEntry, out: *Win32FindDataW) bool {
    const dirp = entry.dirp orelse return false;
    const pat = entry.pattern[0..entry.pattern_len];
    const dir = entry.dir_path[0..entry.dir_len];

    while (readdir(dirp)) |ent| {
        const name = std.mem.sliceTo(&ent.d_name, 0);
        if (!winWildcardMatch(pat, name)) continue;

        out.* = .{};
        var full_buf: [1536]u8 = undefined;
        const full_z = if (std.mem.eql(u8, dir, "/"))
            std.fmt.bufPrintSentinel(&full_buf, "/{s}", .{name}, 0) catch null
        else
            std.fmt.bufPrintSentinel(&full_buf, "{s}/{s}", .{ dir, name }, 0) catch null;

        var st: Statx = std.mem.zeroes(Statx);
        if (full_z != null and statx(AT_FDCWD, full_z.?.ptr, 0, STATX_BASIC_STATS, &st) == 0) {
            out.dwFileAttributes = statxToWinAttributes(&st);
            out.ftCreationTime = unixTsToFileTime(st.stx_ctime.tv_sec, st.stx_ctime.tv_nsec);
            out.ftLastAccessTime = unixTsToFileTime(st.stx_atime.tv_sec, st.stx_atime.tv_nsec);
            out.ftLastWriteTime = unixTsToFileTime(st.stx_mtime.tv_sec, st.stx_mtime.tv_nsec);
            if ((st.stx_mode & S_IFMT) != S_IFDIR) {
                out.nFileSizeHigh = @truncate(st.stx_size >> 32);
                out.nFileSizeLow = @truncate(st.stx_size);
            }
        } else {
            out.dwFileAttributes = if (ent.d_type == 4) FILE_ATTRIBUTE_DIRECTORY else FILE_ATTRIBUTE_NORMAL;
        }

        _ = writeUtf8ToUtf16(name, &out.cFileName);
        return true;
    }
    return false;
}

pub fn thunkFindFirstFileExW(
    lpFileName: ?[*:0]const u16,
    _: u32,
    lpFindFileData: ?*Win32FindDataW,
    _: u32,
    _: ?*anyopaque,
    _: u32,
) callconv(win64_cc) usize {
    const w = lpFileName orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return INVALID_HANDLE_VALUE;
    };
    const out = lpFindFileData orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return INVALID_HANDLE_VALUE;
    };

    const allocator = std.heap.c_allocator;
    const posix_full = winPathWToPosixAlloc(allocator, w) catch {
        os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
        return INVALID_HANDLE_VALUE;
    };
    defer allocator.free(posix_full);

    var trimmed: []const u8 = posix_full;
    while (trimmed.len > 1 and trimmed[trimmed.len - 1] == '/') {
        trimmed = trimmed[0 .. trimmed.len - 1];
    }

    var dir_slice: []const u8 = ".";
    var mask_slice: []const u8 = trimmed;
    if (std.mem.lastIndexOfScalar(u8, trimmed, '/')) |idx| {
        dir_slice = if (idx == 0) "/" else trimmed[0..idx];
        mask_slice = trimmed[idx + 1 ..];
    }
    if (mask_slice.len == 0) mask_slice = "*";

    const dir_z = allocator.dupeSentinel(u8, dir_slice, 0) catch return INVALID_HANDLE_VALUE;
    defer allocator.free(dir_z);
    const dirp = opendir(dir_z.ptr) orelse {
        os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
        return INVALID_HANDLE_VALUE;
    };

    g_wide_find_lock.lock();
    defer g_wide_find_lock.unlock();

    for (&g_wide_finds, 0..) |*slot, idx| {
        if (!slot.in_use) {
            slot.in_use = true;
            slot.dirp = dirp;
            const dlen = @min(dir_slice.len, slot.dir_path.len - 1);
            @memcpy(slot.dir_path[0..dlen], dir_slice[0..dlen]);
            slot.dir_path[dlen] = 0;
            slot.dir_len = dlen;
            const mlen = @min(mask_slice.len, slot.pattern.len - 1);
            @memcpy(slot.pattern[0..mlen], mask_slice[0..mlen]);
            slot.pattern[mlen] = 0;
            slot.pattern_len = mlen;

            if (!fillNextWideMatch(slot, out)) {
                _ = closedir(dirp);
                slot.dirp = null;
                slot.in_use = false;
                os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
                return INVALID_HANDLE_VALUE;
            }
            return WIDE_FIND_HANDLE_BASE + idx;
        }
    }
    _ = closedir(dirp);
    os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
    return INVALID_HANDLE_VALUE;
}

pub fn thunkFindFirstFileW(lpFileName: ?[*:0]const u16, lpFindFileData: ?*Win32FindDataW) callconv(win64_cc) usize {
    return thunkFindFirstFileExW(lpFileName, 0, lpFindFileData, 0, null, 0);
}

pub fn thunkFindNextFileW(hFindFile: usize, lpFindFileData: ?*Win32FindDataW) callconv(win64_cc) i32 {
    const out = lpFindFileData orelse return 0;
    if (hFindFile < WIDE_FIND_HANDLE_BASE or hFindFile >= WIDE_FIND_HANDLE_BASE + MAX_WIDE_FINDS) {
        os_thunks.thunkSetLastError(ERROR_INVALID_HANDLE);
        return 0;
    }
    const idx = hFindFile - WIDE_FIND_HANDLE_BASE;
    g_wide_find_lock.lock();
    defer g_wide_find_lock.unlock();
    if (!g_wide_finds[idx].in_use) {
        os_thunks.thunkSetLastError(ERROR_INVALID_HANDLE);
        return 0;
    }
    if (fillNextWideMatch(&g_wide_finds[idx], out)) return 1;
    os_thunks.thunkSetLastError(ERROR_NO_MORE_FILES);
    return 0;
}

pub fn thunkFindClose(hFindFile: usize) callconv(win64_cc) i32 {
    if (hFindFile >= WIDE_FIND_HANDLE_BASE and hFindFile < WIDE_FIND_HANDLE_BASE + MAX_WIDE_FINDS) {
        const idx = hFindFile - WIDE_FIND_HANDLE_BASE;
        g_wide_find_lock.lock();
        defer g_wide_find_lock.unlock();
        if (!g_wide_finds[idx].in_use) return 0;
        if (g_wide_finds[idx].dirp) |d| _ = closedir(d);
        g_wide_finds[idx].dirp = null;
        g_wide_finds[idx].in_use = false;
        return 1;
    }
    return proc_thunks.thunkFindClose(hFindFile);
}

// ============================================================================
// Part 2: Kernel32 — Filesystem, Paths, Copy/Move/Replace, FileInfo, Disk, Drives
// ============================================================================

fn copyPosixFile(src_z: [*:0]const u8, dst_z: [*:0]const u8, fail_if_exists: bool) bool {
    const src_fd = open(src_z, O_RDONLY | O_CLOEXEC);
    if (src_fd < 0) {
        os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
        return false;
    }
    defer _ = close(src_fd);

    var dst_flags: c_int = O_WRONLY | O_CREAT | O_CLOEXEC;
    if (fail_if_exists) {
        dst_flags |= O_EXCL;
    } else {
        dst_flags |= O_TRUNC;
    }
    const dst_fd = open(dst_z, dst_flags, @as(u32, 0o644));
    if (dst_fd < 0) {
        os_thunks.thunkSetLastError(if (fail_if_exists) ERROR_FILE_EXISTS else ERROR_ACCESS_DENIED);
        return false;
    }
    defer _ = close(dst_fd);

    var buf: [32 * 1024]u8 = undefined;
    while (true) {
        const n = read(src_fd, &buf, buf.len);
        if (n < 0) return false;
        if (n == 0) break;
        var off: usize = 0;
        const want: usize = @intCast(n);
        while (off < want) {
            const w = write(dst_fd, @ptrCast(buf[off..].ptr), want - off);
            if (w <= 0) return false;
            off += @intCast(w);
        }
    }
    return true;
}

pub fn thunkCopyFileW(src_w: ?[*:0]const u16, dst_w: ?[*:0]const u16, fail_if_exists: i32) callconv(win64_cc) i32 {
    const sw = src_w orelse return 0;
    const dw = dst_w orelse return 0;
    const allocator = std.heap.c_allocator;
    const src_p = winPathWToPosixAlloc(allocator, sw) catch return 0;
    defer allocator.free(src_p);
    const dst_p = winPathWToPosixAlloc(allocator, dw) catch return 0;
    defer allocator.free(dst_p);
    return if (copyPosixFile(src_p.ptr, dst_p.ptr, fail_if_exists != 0)) 1 else 0;
}

pub fn thunkCopyFileExW(
    src_w: ?[*:0]const u16,
    dst_w: ?[*:0]const u16,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?*i32,
    copy_flags: u32,
) callconv(win64_cc) i32 {
    return thunkCopyFileW(src_w, dst_w, if ((copy_flags & 1) != 0) 1 else 0);
}

const CopyFile2ExtParams = extern struct {
    dwSize: u32,
    dwCopyFlags: u32,
};

pub fn thunkCopyFile2(src_w: ?[*:0]const u16, dst_w: ?[*:0]const u16, ext: ?*const CopyFile2ExtParams) callconv(win64_cc) i32 {
    const fail_exists: i32 = if (ext) |e| (if ((e.dwCopyFlags & 1) != 0) 1 else 0) else 0;
    return if (thunkCopyFileW(src_w, dst_w, fail_exists) != 0) S_OK else HRESULT_FILE_NOT_FOUND;
}

pub fn thunkMoveFileExW(src_w: ?[*:0]const u16, dst_w: ?[*:0]const u16, flags: u32) callconv(win64_cc) i32 {
    const sw = src_w orelse return 0;
    const dw = dst_w orelse return 0;
    const allocator = std.heap.c_allocator;
    const src_p = winPathWToPosixAlloc(allocator, sw) catch return 0;
    defer allocator.free(src_p);
    const dst_p = winPathWToPosixAlloc(allocator, dw) catch return 0;
    defer allocator.free(dst_p);

    const replace = (flags & 1) != 0; // MOVEFILE_REPLACE_EXISTING
    if (!replace) {
        var st: Statx = std.mem.zeroes(Statx);
        if (statx(AT_FDCWD, dst_p.ptr, 0, STATX_BASIC_STATS, &st) == 0) {
            os_thunks.thunkSetLastError(ERROR_ALREADY_EXISTS);
            return 0;
        }
    }
    if (rename(src_p.ptr, dst_p.ptr) == 0) return 1;
    if ((flags & 2) != 0) { // MOVEFILE_COPY_ALLOWED
        if (copyPosixFile(src_p.ptr, dst_p.ptr, !replace)) {
            _ = unlink(src_p.ptr);
            return 1;
        }
    }
    os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
    return 0;
}

pub fn thunkReplaceFileW(
    replaced_w: ?[*:0]const u16,
    replacement_w: ?[*:0]const u16,
    backup_w: ?[*:0]const u16,
    _: u32,
    _: ?*anyopaque,
    _: ?*anyopaque,
) callconv(win64_cc) i32 {
    const dst_w = replaced_w orelse return 0;
    const src_w = replacement_w orelse return 0;
    const allocator = std.heap.c_allocator;
    const dst_p = winPathWToPosixAlloc(allocator, dst_w) catch return 0;
    defer allocator.free(dst_p);
    const src_p = winPathWToPosixAlloc(allocator, src_w) catch return 0;
    defer allocator.free(src_p);

    if (backup_w) |bw| {
        if (winPathWToPosixAlloc(allocator, bw)) |bak_p| {
            defer allocator.free(bak_p);
            _ = copyPosixFile(dst_p.ptr, bak_p.ptr, false);
        } else |_| {}
    }
    if (rename(src_p.ptr, dst_p.ptr) == 0) return 1;
    if (copyPosixFile(src_p.ptr, dst_p.ptr, false)) {
        _ = unlink(src_p.ptr);
        return 1;
    }
    return 0;
}

pub fn thunkRemoveDirectoryW(path_w: ?[*:0]const u16) callconv(win64_cc) i32 {
    const w = path_w orelse return 0;
    const allocator = std.heap.c_allocator;
    const posix = winPathWToPosixAlloc(allocator, w) catch return 0;
    defer allocator.free(posix);
    if (rmdir(posix.ptr) == 0) return 1;
    os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
    return 0;
}

pub fn thunkGetFileAttributesExW(
    name_w: ?[*:0]const u16,
    _: u32,
    out_data: ?*Win32FileAttributeData,
) callconv(win64_cc) i32 {
    const w = name_w orelse return 0;
    const out = out_data orelse return 0;
    const allocator = std.heap.c_allocator;
    const posix = winPathWToPosixAlloc(allocator, w) catch return 0;
    defer allocator.free(posix);

    var st: Statx = std.mem.zeroes(Statx);
    if (statx(AT_FDCWD, posix.ptr, 0, STATX_BASIC_STATS, &st) != 0) {
        if (std.c.getenv("VODKA_TRACE_API") != null) {
            std.debug.print("vodka-api: GetFileAttributesExW(\"{s}\") -> 0\n", .{posix});
        }
        os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
        return 0;
    }
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: GetFileAttributesExW(\"{s}\") -> 1 (sz={d})\n", .{ posix, st.stx_size });
    }
    out.* = .{
        .dwFileAttributes = statxToWinAttributes(&st),
        .ftCreationTime = unixTsToFileTime(st.stx_ctime.tv_sec, st.stx_ctime.tv_nsec),
        .ftLastAccessTime = unixTsToFileTime(st.stx_atime.tv_sec, st.stx_atime.tv_nsec),
        .ftLastWriteTime = unixTsToFileTime(st.stx_mtime.tv_sec, st.stx_mtime.tv_nsec),
        .nFileSizeHigh = if ((st.stx_mode & S_IFMT) == S_IFDIR) 0 else @truncate(st.stx_size >> 32),
        .nFileSizeLow = if ((st.stx_mode & S_IFMT) == S_IFDIR) 0 else @truncate(st.stx_size),
    };
    return 1;
}

pub fn thunkGetFileAttributesExA(
    name_a: ?[*:0]const u8,
    info_level: u32,
    out_data: ?*Win32FileAttributeData,
) callconv(win64_cc) i32 {
    const a = name_a orelse return 0;
    const src = std.mem.span(a);
    const allocator = std.heap.c_allocator;
    const wbuf = allocator.allocSentinel(u16, src.len * 2 + 1, 0) catch return 0;
    defer allocator.free(wbuf);
    _ = writeUtf8ToUtf16(src, wbuf[0 .. wbuf.len + 1]);
    return thunkGetFileAttributesExW(wbuf.ptr, info_level, out_data);
}

pub fn thunkSetFileAttributesW(name_w: ?[*:0]const u16, attrs: u32) callconv(win64_cc) i32 {
    const w = name_w orelse return 0;
    const allocator = std.heap.c_allocator;
    const posix = winPathWToPosixAlloc(allocator, w) catch return 0;
    defer allocator.free(posix);

    var st: Statx = std.mem.zeroes(Statx);
    if (statx(AT_FDCWD, posix.ptr, 0, STATX_BASIC_STATS, &st) != 0) {
        os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
        return 0;
    }
    const mode: u32 = if ((attrs & FILE_ATTRIBUTE_READONLY) != 0)
        @as(u32, st.stx_mode & 0o777) & ~@as(u32, 0o222)
    else
        @as(u32, st.stx_mode & 0o777) | 0o200;
    _ = chmod(posix.ptr, mode);
    return 1;
}

pub fn thunkGetFileInformationByHandle(hFile: usize, out_info: ?*ByHandleFileInformation) callconv(win64_cc) i32 {
    const out = out_info orelse return 0;
    const fd = os_thunks.unwrapPosixFd(hFile) orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_HANDLE);
        return 0;
    };
    var st: Statx = std.mem.zeroes(Statx);
    if (statx(fd, "", AT_EMPTY_PATH, STATX_BASIC_STATS, &st) != 0) {
        os_thunks.thunkSetLastError(ERROR_INVALID_HANDLE);
        return 0;
    }
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: GetFileInformationByHandle(0x{x}) -> sz={d}\n", .{ hFile, st.stx_size });
    }
    out.* = .{
        .dwFileAttributes = statxToWinAttributes(&st),
        .ftCreationTime = unixTsToFileTime(st.stx_ctime.tv_sec, st.stx_ctime.tv_nsec),
        .ftLastAccessTime = unixTsToFileTime(st.stx_atime.tv_sec, st.stx_atime.tv_nsec),
        .ftLastWriteTime = unixTsToFileTime(st.stx_mtime.tv_sec, st.stx_mtime.tv_nsec),
        .dwVolumeSerialNumber = (st.stx_dev_major << 16) | (st.stx_dev_minor & 0xFFFF),
        .nFileSizeHigh = @truncate(st.stx_size >> 32),
        .nFileSizeLow = @truncate(st.stx_size),
        .nNumberOfLinks = @max(st.stx_nlink, 1),
        .nFileIndexHigh = @truncate(st.stx_ino >> 32),
        .nFileIndexLow = @truncate(st.stx_ino),
    };
    return 1;
}

const WinFileBasicInfo = extern struct {
    CreationTime: i64,
    LastAccessTime: i64,
    LastWriteTime: i64,
    ChangeTime: i64,
    FileAttributes: u32,
    _pad: u32 = 0,
};

const WinFileStandardInfo = extern struct {
    AllocationSize: i64,
    EndOfFile: i64,
    NumberOfLinks: u32,
    DeletePending: u8,
    Directory: u8,
    _pad: u16 = 0,
};

const WinFileAttributeTagInfo = extern struct {
    FileAttributes: u32,
    ReparseTag: u32,
};

const WinFileIdInfo = extern struct {
    VolumeSerialNumber: u64,
    FileId: [16]u8,
};

pub fn thunkGetFileInformationByHandleEx(
    hFile: usize,
    info_class: u32,
    buf: ?*anyopaque,
    buf_size: u32,
) callconv(win64_cc) i32 {
    const dst = buf orelse return 0;
    const fd = os_thunks.unwrapPosixFd(hFile) orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_HANDLE);
        return 0;
    };
    var st: Statx = std.mem.zeroes(Statx);
    if (statx(fd, "", AT_EMPTY_PATH, STATX_BASIC_STATS, &st) != 0) {
        os_thunks.thunkSetLastError(ERROR_INVALID_HANDLE);
        return 0;
    }

    switch (info_class) {
        0 => { // FileBasicInfo
            if (buf_size < @sizeOf(WinFileBasicInfo)) return 0;
            const info = WinFileBasicInfo{
                .CreationTime = @bitCast(fileTimeToU64(unixTsToFileTime(st.stx_ctime.tv_sec, st.stx_ctime.tv_nsec))),
                .LastAccessTime = @bitCast(fileTimeToU64(unixTsToFileTime(st.stx_atime.tv_sec, st.stx_atime.tv_nsec))),
                .LastWriteTime = @bitCast(fileTimeToU64(unixTsToFileTime(st.stx_mtime.tv_sec, st.stx_mtime.tv_nsec))),
                .ChangeTime = @bitCast(fileTimeToU64(unixTsToFileTime(st.stx_ctime.tv_sec, st.stx_ctime.tv_nsec))),
                .FileAttributes = statxToWinAttributes(&st),
            };
            const bytes: [*]u8 = @ptrCast(dst);
            @memcpy(bytes[0..@sizeOf(WinFileBasicInfo)], std.mem.asBytes(&info));
            return 1;
        },
        1 => { // FileStandardInfo
            if (buf_size < @sizeOf(WinFileStandardInfo)) return 0;
            const info = WinFileStandardInfo{
                .AllocationSize = @intCast((st.stx_size + 4095) & ~@as(u64, 4095)),
                .EndOfFile = @intCast(st.stx_size),
                .NumberOfLinks = @max(st.stx_nlink, 1),
                .DeletePending = 0,
                .Directory = if ((st.stx_mode & S_IFMT) == S_IFDIR) 1 else 0,
            };
            const bytes: [*]u8 = @ptrCast(dst);
            @memcpy(bytes[0..@sizeOf(WinFileStandardInfo)], std.mem.asBytes(&info));
            return 1;
        },
        2 => { // FileNameInfo
            if (buf_size < 6) return 0;
            var proc_path: [64]u8 = undefined;
            const link_z = std.fmt.bufPrintSentinel(&proc_path, "/proc/self/fd/{d}", .{fd}, 0) catch return 0;
            var resolved: [1024]u8 = undefined;
            const rn = readlink(link_z.ptr, &resolved, resolved.len - 1);
            if (rn <= 0) return 0;
            const win_p = path_mod.posixToWin32Alloc(std.heap.c_allocator, resolved[0..@intCast(rn)], null) catch return 0;
            defer std.heap.c_allocator.free(win_p);

            const needed_chars = measureUtf8AsUtf16(win_p);
            const needed_bytes: u32 = @intCast(4 + (needed_chars + 1) * 2);
            const bytes: [*]u8 = @ptrCast(dst);
            std.mem.writeInt(u32, bytes[0..4], @intCast(needed_chars * 2), .little);
            if (buf_size < needed_bytes) {
                os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
                return 0;
            }
            var wtmp: [1024]u16 = undefined;
            const wn = writeUtf8ToUtf16(win_p, &wtmp);
            const copy_bytes = (wn + 1) * 2;
            @memcpy(bytes[4 .. 4 + copy_bytes], std.mem.sliceAsBytes(wtmp[0 .. wn + 1]));
            return 1;
        },
        9 => { // FileAttributeTagInfo
            if (buf_size < @sizeOf(WinFileAttributeTagInfo)) return 0;
            const info = WinFileAttributeTagInfo{ .FileAttributes = statxToWinAttributes(&st), .ReparseTag = 0 };
            const bytes: [*]u8 = @ptrCast(dst);
            @memcpy(bytes[0..@sizeOf(WinFileAttributeTagInfo)], std.mem.asBytes(&info));
            return 1;
        },
        18 => { // FileIdInfo
            if (buf_size < @sizeOf(WinFileIdInfo)) return 0;
            var info = WinFileIdInfo{
                .VolumeSerialNumber = (@as(u64, st.stx_dev_major) << 32) | st.stx_dev_minor,
                .FileId = @splat(0),
            };
            std.mem.writeInt(u64, info.FileId[0..8], st.stx_ino, .little);
            const bytes: [*]u8 = @ptrCast(dst);
            @memcpy(bytes[0..@sizeOf(WinFileIdInfo)], std.mem.asBytes(&info));
            return 1;
        },
        else => return 0,
    }
}

pub fn thunkSetFileInformationByHandle(
    hFile: usize,
    info_class: u32,
    buf: ?*const anyopaque,
    buf_size: u32,
) callconv(win64_cc) i32 {
    const fd = os_thunks.unwrapPosixFd(hFile) orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_HANDLE);
        return 0;
    };
    const src = buf orelse return 0;
    switch (info_class) {
        0 => return 1, // FileBasicInfo
        4 => { // FileDispositionInfo
            if (buf_size < 1) return 0;
            const del: *const u8 = @ptrCast(src);
            if (del.* != 0) {
                var proc_path: [64]u8 = undefined;
                if (std.fmt.bufPrintSentinel(&proc_path, "/proc/self/fd/{d}", .{fd}, 0)) |link_z| {
                    var resolved: [1024]u8 = undefined;
                    const rn = readlink(link_z.ptr, &resolved, resolved.len - 1);
                    if (rn > 0) {
                        resolved[@intCast(rn)] = 0;
                        _ = unlink(@ptrCast(&resolved));
                    }
                } else |_| {}
            }
            return 1;
        },
        5, 6 => { // FileAllocationInfo / FileEndOfFileInfo
            if (buf_size < 8) return 0;
            const src_b: [*]const u8 = @ptrCast(src);
            const sz = std.mem.readInt(i64, src_b[0..8], .little);
            return if (ftruncate(fd, sz) == 0) 1 else 0;
        },
        else => return 1,
    }
}

fn fileTimeToPosixTimespec(ft_opt: ?*const FileTime) Timespec {
    const ft = ft_opt orelse return .{ .tv_sec = 0, .tv_nsec = UTIME_OMIT };
    const ticks = fileTimeToU64(ft.*);
    if (ticks == 0) return .{ .tv_sec = 0, .tv_nsec = UTIME_OMIT };
    const total_secs: i64 = @intCast(ticks / @as(u64, @intCast(TICKS_PER_SEC)));
    const rem_ticks: i64 = @intCast(ticks % @as(u64, @intCast(TICKS_PER_SEC)));
    return .{
        .tv_sec = total_secs - FILETIME_EPOCH_DIFF_SECS,
        .tv_nsec = rem_ticks * 100,
    };
}

pub fn thunkSetFileTime(
    hFile: usize,
    _: ?*const FileTime,
    atime: ?*const FileTime,
    mtime: ?*const FileTime,
) callconv(win64_cc) i32 {
    const fd = os_thunks.unwrapPosixFd(hFile) orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_HANDLE);
        return 0;
    };
    const times = [2]Timespec{
        fileTimeToPosixTimespec(atime),
        fileTimeToPosixTimespec(mtime),
    };
    return if (futimens(fd, &times) == 0) 1 else 0;
}

pub fn thunkGetCurrentDirectoryW(cap: u32, buf: ?[*]u16) callconv(win64_cc) u32 {
    var cwd_buf: [2048]u8 = @splat(0);
    if (getcwd(&cwd_buf, cwd_buf.len) == null) return 0;
    const cwd = std.mem.span(@as([*:0]const u8, @ptrCast(&cwd_buf)));
    const win_path = path_mod.posixToWin32Alloc(std.heap.c_allocator, cwd, null) catch return 0;
    defer std.heap.c_allocator.free(win_path);
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: GetCurrentDirectoryW(cap={d}) -> \"{s}\"\n", .{ cap, win_path });
    }

    const needed = measureUtf8AsUtf16(win_path);
    if (buf == null or cap <= needed) return @intCast(needed + 1);
    return @intCast(writeUtf8ToUtf16(win_path, buf.?[0..cap]));
}

fn canonicalizeWinPathUtf8Alloc(allocator: std.mem.Allocator, raw: []const u8) ![]u8 {
    var prefix: []const u8 = "";
    var rest: []const u8 = raw;
    if (rest.len >= 4 and (std.mem.startsWith(u8, rest, "\\\\?\\") or std.mem.startsWith(u8, rest, "\\??\\"))) {
        prefix = rest[0..4];
        rest = rest[4..];
    }

    var drive_buf: [3]u8 = undefined;
    var drive_prefix: []const u8 = "";
    if (rest.len >= 2 and std.ascii.isAlphabetic(rest[0]) and rest[1] == ':') {
        drive_buf[0] = std.ascii.toUpper(rest[0]);
        drive_buf[1] = ':';
        drive_buf[2] = '\\';
        drive_prefix = drive_buf[0..3];
        rest = rest[2..];
        while (rest.len > 0 and (rest[0] == '\\' or rest[0] == '/')) rest = rest[1..];
    }

    var segs: std.ArrayList([]const u8) = .empty;
    defer segs.deinit(allocator);

    var it = std.mem.tokenizeAny(u8, rest, "\\/");
    while (it.next()) |seg| {
        if (std.mem.eql(u8, seg, ".")) continue;
        if (std.mem.eql(u8, seg, "..")) {
            if (segs.items.len > 0) _ = segs.pop();
            continue;
        }
        try segs.append(allocator, seg);
    }

    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);
    if (prefix.len > 0) try out.appendSlice(allocator, prefix);
    if (drive_prefix.len > 0) try out.appendSlice(allocator, drive_prefix);
    for (segs.items, 0..) |s, idx| {
        if (idx > 0) try out.append(allocator, '\\');
        try out.appendSlice(allocator, s);
    }
    if (out.items.len == 0) try out.append(allocator, '\\');
    return try out.toOwnedSlice(allocator);
}

pub fn thunkGetFullPathNameW(
    file_w: ?[*:0]const u16,
    cap: u32,
    buf: ?[*]u16,
    file_part_out: ?*?[*]u16,
) callconv(win64_cc) u32 {
    const fw = file_w orelse return 0;
    const allocator = std.heap.c_allocator;
    const raw_utf8 = path_mod.utf16ZToUtf8Alloc(allocator, fw) catch return 0;
    defer allocator.free(raw_utf8);

    const is_abs = (raw_utf8.len >= 2 and raw_utf8[1] == ':') or
        (raw_utf8.len >= 2 and (raw_utf8[0] == '\\' or raw_utf8[0] == '/') and (raw_utf8[1] == '\\' or raw_utf8[1] == '/'));

    var combined_alloc: ?[]u8 = null;
    defer if (combined_alloc) |c| allocator.free(c);

    const combined: []const u8 = if (is_abs)
        raw_utf8
    else blk: {
        var cwd_buf: [2048]u8 = @splat(0);
        if (getcwd(&cwd_buf, cwd_buf.len)) |_| {
            const cwd = std.mem.span(@as([*:0]const u8, @ptrCast(&cwd_buf)));
            if (path_mod.posixToWin32Alloc(allocator, cwd, null)) |win_cwd| {
                defer allocator.free(win_cwd);
                if (raw_utf8.len > 0 and (raw_utf8[0] == '\\' or raw_utf8[0] == '/')) {
                    const drv = if (win_cwd.len >= 2 and win_cwd[1] == ':') win_cwd[0..2] else "Z:";
                    combined_alloc = std.fmt.allocPrint(allocator, "{s}{s}", .{ drv, raw_utf8 }) catch null;
                } else {
                    combined_alloc = std.fmt.allocPrint(allocator, "{s}\\{s}", .{ win_cwd, raw_utf8 }) catch null;
                }
            } else |_| {}
        }
        break :blk combined_alloc orelse raw_utf8;
    };

    const canonical = canonicalizeWinPathUtf8Alloc(allocator, combined) catch return 0;
    defer allocator.free(canonical);
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: GetFullPathNameW(\"{s}\") -> \"{s}\"\n", .{ raw_utf8, canonical });
    }

    const needed = measureUtf8AsUtf16(canonical);
    if (buf == null or cap <= needed) return @intCast(needed + 1);
    const written = writeUtf8ToUtf16(canonical, buf.?[0..cap]);

    if (file_part_out) |fp| {
        var last_sep: ?usize = null;
        for (0..written) |i| {
            if (buf.?[i] == '\\') last_sep = i;
        }
        if (last_sep) |idx| {
            fp.* = if (idx + 1 < written) buf.? + idx + 1 else null;
        } else {
            fp.* = buf.?;
        }
    }
    return @intCast(written);
}

pub fn thunkGetLongPathNameW(short_w: ?[*:0]const u16, long_w: ?[*]u16, cap: u32) callconv(win64_cc) u32 {
    const sw = short_w orelse return 0;
    const len = utf16Len(sw);
    if (long_w == null or cap <= len) return @intCast(len + 1);
    for (0..len) |i| long_w.?[i] = sw[i];
    long_w.?[len] = 0;
    return @intCast(len);
}

pub fn thunkGetDiskFreeSpaceExW(
    dir_w: ?[*:0]const u16,
    free_avail: ?*u64,
    total_bytes: ?*u64,
    total_free: ?*u64,
) callconv(win64_cc) i32 {
    const allocator = std.heap.c_allocator;
    var svfs: Statvfs = std.mem.zeroes(Statvfs);
    var ok = false;

    if (dir_w) |dw| {
        if (winPathWToPosixAlloc(allocator, dw)) |posix| {
            defer allocator.free(posix);
            if (statvfs(posix.ptr, &svfs) == 0) ok = true;
        } else |_| {}
    }
    if (!ok) {
        if (statvfs("/", &svfs) == 0) ok = true;
    }
    if (!ok) {
        if (free_avail) |p| p.* = 64 * 1024 * 1024 * 1024;
        if (total_bytes) |p| p.* = 256 * 1024 * 1024 * 1024;
        if (total_free) |p| p.* = 64 * 1024 * 1024 * 1024;
        return 1;
    }

    const frsize: u64 = if (svfs.f_frsize != 0) @intCast(svfs.f_frsize) else @intCast(@max(svfs.f_bsize, 4096));
    if (free_avail) |p| p.* = svfs.f_bavail *| frsize;
    if (total_bytes) |p| p.* = svfs.f_blocks *| frsize;
    if (total_free) |p| p.* = svfs.f_bfree *| frsize;
    return 1;
}

pub fn thunkGetDriveTypeW(_: ?[*:0]const u16) callconv(win64_cc) u32 {
    return 3; // DRIVE_FIXED
}

pub fn thunkGetLogicalDrives() callconv(win64_cc) u32 {
    return (@as(u32, 1) << 2) | (@as(u32, 1) << 25); // C: and Z:
}

pub fn thunkGetSystemDirectoryA(buf: ?[*]u8, cap: u32) callconv(win64_cc) u32 {
    const p = "C:\\Windows\\System32";
    if (buf == null or cap <= p.len) return @intCast(p.len + 1);
    @memcpy(buf.?[0..p.len], p);
    buf.?[p.len] = 0;
    return @intCast(p.len);
}

pub fn thunkGetSystemDirectoryW(buf: ?[*]u16, cap: u32) callconv(win64_cc) u32 {
    const p = "C:\\Windows\\System32";
    if (buf == null or cap <= p.len) return @intCast(p.len + 1);
    for (p, 0..) |c, i| buf.?[i] = c;
    buf.?[p.len] = 0;
    return @intCast(p.len);
}

pub fn thunkGetWindowsDirectoryW(buf: ?[*]u16, cap: u32) callconv(win64_cc) u32 {
    const p = "C:\\Windows";
    if (buf == null or cap <= p.len) return @intCast(p.len + 1);
    for (p, 0..) |c, i| buf.?[i] = c;
    buf.?[p.len] = 0;
    return @intCast(p.len);
}

var g_temp_seq = std.atomic.Value(u32).init(1);

pub fn thunkGetTempFileNameW(
    path_w: ?[*:0]const u16,
    prefix_w: ?[*:0]const u16,
    unique_in: u32,
    out_w: ?[*]u16,
) callconv(win64_cc) u32 {
    const pw = path_w orelse return 0;
    const dst = out_w orelse return 0;
    const allocator = std.heap.c_allocator;

    const dir_u = path_mod.utf16ZToUtf8Alloc(allocator, pw) catch return 0;
    defer allocator.free(dir_u);
    const pfx_u = if (prefix_w) |pr| (path_mod.utf16ZToUtf8Alloc(allocator, pr) catch "tmp") else "tmp";
    defer if (prefix_w != null) allocator.free(pfx_u);

    const pfx3 = pfx_u[0..@min(pfx_u.len, 3)];
    const uniq: u16 = if (unique_in != 0) @truncate(unique_in) else @truncate(g_temp_seq.fetchAdd(1, .monotonic) | 1);
    const trimmed_dir = std.mem.trimEnd(u8, dir_u, "\\/");

    var name_buf: [512]u8 = undefined;
    const win_name = std.fmt.bufPrint(&name_buf, "{s}\\{s}{X:0>4}.tmp", .{ trimmed_dir, pfx3, uniq }) catch return 0;

    if (unique_in == 0) {
        if (path_mod.win32ToPosixAlloc(allocator, win_name, null)) |posix| {
            defer allocator.free(posix);
            const fd = open(posix.ptr, O_WRONLY | O_CREAT | O_CLOEXEC, @as(u32, 0o644));
            if (fd >= 0) _ = close(fd);
        } else |_| {}
    }

    _ = writeUtf8ToUtf16(win_name, dst[0..260]);
    return uniq;
}

pub fn thunkDeleteVolumeMountPointW(_: ?[*:0]const u16) callconv(win64_cc) i32 {
    os_thunks.thunkSetLastError(ERROR_ACCESS_DENIED);
    return 0;
}

pub fn thunkSetDllDirectoryW(path_w: ?[*:0]const u16) callconv(win64_cc) i32 {
    if (path_w) |w| {
        const allocator = std.heap.c_allocator;
        if (winPathWToPosixAlloc(allocator, w)) |posix| {
            defer allocator.free(posix);
            loader.addActiveSearchDir(posix);
        } else |_| {}
    }
    return 1;
}

// ============================================================================
// Part 3: Kernel32 — Environment Strings
// ============================================================================

pub fn thunkGetEnvironmentStringsW() callconv(win64_cc) ?[*]u16 {
    const allocator = std.heap.c_allocator;
    var out: std.ArrayList(u16) = .empty;
    defer out.deinit(allocator);

    const win_defaults = [_][2][]const u8{
        .{ "USERPROFILE", "C:\\users\\steamuser" },
        .{ "APPDATA", "C:\\users\\steamuser\\AppData\\Roaming" },
        .{ "LOCALAPPDATA", "C:\\users\\steamuser\\AppData\\Local" },
        .{ "PROGRAMDATA", "C:\\ProgramData" },
        .{ "ALLUSERSPROFILE", "C:\\ProgramData" },
        .{ "ProgramFiles", "C:\\Program Files" },
        .{ "ProgramFiles(x86)", "C:\\Program Files (x86)" },
        .{ "SYSTEMROOT", "C:\\Windows" },
        .{ "WINDIR", "C:\\Windows" },
        .{ "SYSTEMDRIVE", "C:" },
        .{ "HOMEDRIVE", "C:" },
        .{ "HOMEPATH", "\\users\\steamuser" },
        .{ "TEMP", "Z:\\tmp" },
        .{ "TMP", "Z:\\tmp" },
        .{ "USERNAME", "steamuser" },
        .{ "COMPUTERNAME", "VODKA-PC" },
        .{ "OS", "Windows_NT" },
        .{ "PROCESSOR_ARCHITECTURE", "AMD64" },
    };
    var seen_defaults: [win_defaults.len]bool = @splat(false);

    var idx: usize = 0;
    while (environ[idx]) |entry_z| : (idx += 1) {
        const s = std.mem.span(entry_z);
        if (std.mem.indexOfScalar(u8, s, '=')) |eq| {
            const key = s[0..eq];
            for (win_defaults, 0..) |wd, di| {
                if (!seen_defaults[di] and asciiEqlIgnoreCase(key, wd[0])) {
                    seen_defaults[di] = true;
                }
            }
        }
        var i: usize = 0;
        while (i < s.len) {
            const seq = std.unicode.utf8ByteSequenceLength(s[i]) catch 1;
            var cp: u21 = s[i];
            if (seq > 1 and i + seq <= s.len) {
                cp = std.unicode.utf8Decode(s[i .. i + seq]) catch s[i];
                i += seq;
            } else {
                i += 1;
            }
            if (cp <= 0xFFFF) {
                out.append(allocator, @intCast(cp)) catch return null;
            } else {
                const v = cp - 0x10000;
                out.append(allocator, @intCast(0xD800 | (v >> 10))) catch return null;
                out.append(allocator, @intCast(0xDC00 | (v & 0x3FF))) catch return null;
            }
        }
        out.append(allocator, 0) catch return null;
    }
    for (win_defaults, 0..) |wd, di| {
        if (seen_defaults[di]) continue;
        for (wd[0]) |ch| out.append(allocator, ch) catch return null;
        out.append(allocator, '=') catch return null;
        for (wd[1]) |ch| out.append(allocator, ch) catch return null;
        out.append(allocator, 0) catch return null;
    }
    if (out.items.len == 0) out.append(allocator, 0) catch return null;
    out.append(allocator, 0) catch return null;

    const raw = malloc(out.items.len * @sizeOf(u16)) orelse return null;
    const dst: [*]u16 = @ptrCast(@alignCast(raw));
    @memcpy(dst[0..out.items.len], out.items);
    return dst;
}

pub fn thunkFreeEnvironmentStringsW(penv: ?[*]u16) callconv(win64_cc) i32 {
    if (penv) |p| free(@ptrCast(p));
    return 1;
}

pub fn thunkGetEnvironmentStrings() callconv(win64_cc) ?[*]u8 {
    const allocator = std.heap.c_allocator;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    const win_defaults = [_][2][]const u8{
        .{ "USERPROFILE", "C:\\users\\steamuser" },
        .{ "APPDATA", "C:\\users\\steamuser\\AppData\\Roaming" },
        .{ "LOCALAPPDATA", "C:\\users\\steamuser\\AppData\\Local" },
        .{ "PROGRAMDATA", "C:\\ProgramData" },
        .{ "ALLUSERSPROFILE", "C:\\ProgramData" },
        .{ "ProgramFiles", "C:\\Program Files" },
        .{ "ProgramFiles(x86)", "C:\\Program Files (x86)" },
        .{ "SYSTEMROOT", "C:\\Windows" },
        .{ "WINDIR", "C:\\Windows" },
        .{ "SYSTEMDRIVE", "C:" },
        .{ "HOMEDRIVE", "C:" },
        .{ "HOMEPATH", "\\users\\steamuser" },
        .{ "TEMP", "Z:\\tmp" },
        .{ "TMP", "Z:\\tmp" },
        .{ "USERNAME", "steamuser" },
        .{ "COMPUTERNAME", "VODKA-PC" },
        .{ "OS", "Windows_NT" },
        .{ "PROCESSOR_ARCHITECTURE", "AMD64" },
    };
    var seen_defaults: [win_defaults.len]bool = @splat(false);

    var idx: usize = 0;
    while (environ[idx]) |entry_z| : (idx += 1) {
        const s = std.mem.span(entry_z);
        if (std.mem.indexOfScalar(u8, s, '=')) |eq| {
            const key = s[0..eq];
            for (win_defaults, 0..) |wd, di| {
                if (!seen_defaults[di] and asciiEqlIgnoreCase(key, wd[0])) {
                    seen_defaults[di] = true;
                }
            }
        }
        out.appendSlice(allocator, s) catch return null;
        out.append(allocator, 0) catch return null;
    }
    for (win_defaults, 0..) |wd, di| {
        if (seen_defaults[di]) continue;
        out.appendSlice(allocator, wd[0]) catch return null;
        out.append(allocator, '=') catch return null;
        out.appendSlice(allocator, wd[1]) catch return null;
        out.append(allocator, 0) catch return null;
    }
    if (out.items.len == 0) out.append(allocator, 0) catch return null;
    out.append(allocator, 0) catch return null;

    const raw = malloc(out.items.len) orelse return null;
    const dst: [*]u8 = @ptrCast(raw);
    @memcpy(dst[0..out.items.len], out.items);
    return dst;
}

pub fn thunkFreeEnvironmentStringsA(penv: ?[*]u8) callconv(win64_cc) i32 {
    if (penv) |p| free(@ptrCast(p));
    return 1;
}

fn lookupEnvVarCaseInsensitive(allocator: std.mem.Allocator, name: []const u8) ?[]const u8 {
    if (allocator.dupeSentinel(u8, name, 0)) |nz| {
        defer allocator.free(nz);
        if (getenv(nz.ptr)) |v| return std.mem.span(v);
    } else |_| {}

    var idx: usize = 0;
    while (environ[idx]) |entry_z| : (idx += 1) {
        const entry = std.mem.span(entry_z);
        if (std.mem.indexOfScalar(u8, entry, '=')) |eq| {
            if (asciiEqlIgnoreCase(entry[0..eq], name)) return entry[eq + 1 ..];
        }
    }

    if (asciiEqlIgnoreCase(name, "USERPROFILE")) return "C:\\users\\steamuser";
    if (asciiEqlIgnoreCase(name, "APPDATA")) return "C:\\users\\steamuser\\AppData\\Roaming";
    if (asciiEqlIgnoreCase(name, "LOCALAPPDATA")) return "C:\\users\\steamuser\\AppData\\Local";
    if (asciiEqlIgnoreCase(name, "PROGRAMDATA") or asciiEqlIgnoreCase(name, "ALLUSERSPROFILE")) return "C:\\ProgramData";
    if (asciiEqlIgnoreCase(name, "SYSTEMROOT") or asciiEqlIgnoreCase(name, "WINDIR")) return "C:\\Windows";
    if (asciiEqlIgnoreCase(name, "TEMP") or asciiEqlIgnoreCase(name, "TMP")) return "Z:\\tmp";
    if (asciiEqlIgnoreCase(name, "SYSTEMDRIVE")) return "C:";
    return null;
}

pub fn thunkExpandEnvironmentStringsW(src_w: ?[*:0]const u16, dst_w: ?[*]u16, cap: u32) callconv(win64_cc) u32 {
    const sw = src_w orelse return 0;
    const allocator = std.heap.c_allocator;
    const src = path_mod.utf16ZToUtf8Alloc(allocator, sw) catch return 0;
    defer allocator.free(src);

    var expanded: std.ArrayList(u8) = .empty;
    defer expanded.deinit(allocator);

    var i: usize = 0;
    while (i < src.len) {
        if (src[i] == '%') {
            if (std.mem.indexOfScalarPos(u8, src, i + 1, '%')) |end_pct| {
                const var_name = src[i + 1 .. end_pct];
                if (var_name.len > 0) {
                    if (lookupEnvVarCaseInsensitive(allocator, var_name)) |val| {
                        expanded.appendSlice(allocator, val) catch return 0;
                    } else {
                        expanded.appendSlice(allocator, src[i .. end_pct + 1]) catch return 0;
                    }
                    i = end_pct + 1;
                    continue;
                }
            }
        }
        expanded.append(allocator, src[i]) catch return 0;
        i += 1;
    }

    const needed = measureUtf8AsUtf16(expanded.items) + 1;
    if (dst_w != null and cap >= needed) {
        _ = writeUtf8ToUtf16(expanded.items, dst_w.?[0..cap]);
    }
    return @intCast(needed);
}

// ============================================================================
// Part 4: Kernel32 — Time, Calendar, TimeZone, Date/Time Formatting
// ============================================================================

fn isLeapYear(y: i32) bool {
    return (@mod(y, 4) == 0 and @mod(y, 100) != 0) or (@mod(y, 400) == 0);
}

fn daysInMonth(y: i32, m: u16) u16 {
    return switch (m) {
        1, 3, 5, 7, 8, 10, 12 => 31,
        4, 6, 9, 11 => 30,
        2 => if (isLeapYear(y)) 29 else 28,
        else => 30,
    };
}

pub fn thunkFileTimeToSystemTime(ft_opt: ?*const FileTime, st_opt: ?*SystemTime) callconv(win64_cc) i32 {
    const ft = ft_opt orelse return 0;
    const st = st_opt orelse return 0;
    const ticks = fileTimeToU64(ft.*);
    const total_ms = ticks / 10_000;
    const ms: u16 = @intCast(total_ms % 1000);
    const total_secs = total_ms / 1000;
    const sec: u16 = @intCast(total_secs % 60);
    const total_mins = total_secs / 60;
    const min: u16 = @intCast(total_mins % 60);
    const total_hours = total_mins / 60;
    const hour: u16 = @intCast(total_hours % 24);
    var days: u64 = total_hours / 24;

    // 1601-01-01 was Monday (wDayOfWeek = 1)
    const dow: u16 = @intCast((days + 1) % 7);

    // Civil date from days since 1601-01-01 using Howard Hinnant's algorithm shifted to 0000-03-01
    // 1601-01-01 is day 584388 from 0000-03-01.
    const z: i64 = @as(i64, @intCast(days)) + 584388;
    const era: i64 = @divFloor(z, 146097);
    const doe: u64 = @intCast(z - era * 146097);
    const yoe: u64 = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    var y: i64 = @as(i64, @intCast(yoe)) + era * 400;
    const doy: u64 = doe - (365 * yoe + yoe / 4 - yoe / 100);
    const mp: u64 = (5 * doy + 2) / 153;
    const d: u16 = @intCast(doy - (153 * mp + 2) / 5 + 1);
    const m: u16 = @intCast(if (mp < 10) mp + 3 else mp - 9);
    if (m <= 2) y += 1;
    _ = &days;

    st.* = .{
        .wYear = @intCast(@max(y, 1601)),
        .wMonth = m,
        .wDayOfWeek = dow,
        .wDay = d,
        .wHour = hour,
        .wMinute = min,
        .wSecond = sec,
        .wMilliseconds = ms,
    };
    return 1;
}

pub fn thunkSystemTimeToFileTime(st_opt: ?*const SystemTime, ft_opt: ?*FileTime) callconv(win64_cc) i32 {
    const st = st_opt orelse return 0;
    const ft = ft_opt orelse return 0;
    if (st.wYear < 1601 or st.wMonth < 1 or st.wMonth > 12 or st.wDay < 1 or st.wDay > daysInMonth(st.wYear, st.wMonth)) {
        return 0;
    }

    var y: i64 = st.wYear;
    const m: i64 = st.wMonth;
    const d: i64 = st.wDay;
    if (m <= 2) y -= 1;
    const era: i64 = @divFloor(y, 400);
    const yoe: i64 = y - era * 400;
    const mp: i64 = if (m > 2) m - 3 else m + 9;
    const doy: i64 = @divTrunc(153 * mp + 2, 5) + d - 1;
    const doe: i64 = yoe * 365 + @divTrunc(yoe, 4) - @divTrunc(yoe, 100) + doy;
    const days_since_1601: i64 = era * 146097 + doe - 584388;
    if (days_since_1601 < 0) return 0;

    const secs: u64 = @as(u64, @intCast(days_since_1601)) * 86400 +
        @as(u64, st.wHour) * 3600 +
        @as(u64, st.wMinute) * 60 +
        @as(u64, st.wSecond);
    const ticks: u64 = secs * @as(u64, @intCast(TICKS_PER_SEC)) + @as(u64, st.wMilliseconds) * 10_000;
    ft.* = u64ToFileTime(ticks);
    return 1;
}

pub fn thunkGetSystemTime(st_opt: ?*SystemTime) callconv(win64_cc) void {
    const st = st_opt orelse return;
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(0, &ts);
    const ft = unixTsToFileTime(ts.tv_sec, @intCast(@max(ts.tv_nsec, 0)));
    _ = thunkFileTimeToSystemTime(&ft, st);
}

pub fn thunkGetLocalTime(st_opt: ?*SystemTime) callconv(win64_cc) void {
    const st = st_opt orelse return;
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(0, &ts);
    var tm_res: PosixTm = std.mem.zeroes(PosixTm);
    if (localtime_r(&ts.tv_sec, &tm_res) != null) {
        st.* = .{
            .wYear = @intCast(tm_res.tm_year + 1900),
            .wMonth = @intCast(tm_res.tm_mon + 1),
            .wDayOfWeek = @intCast(tm_res.tm_wday),
            .wDay = @intCast(tm_res.tm_mday),
            .wHour = @intCast(tm_res.tm_hour),
            .wMinute = @intCast(tm_res.tm_min),
            .wSecond = @intCast(tm_res.tm_sec),
            .wMilliseconds = @intCast(@divTrunc(@max(ts.tv_nsec, 0), 1_000_000)),
        };
        return;
    }
    thunkGetSystemTime(st);
}

fn currentTzBiasMinutes() struct { bias: i32, is_dst: bool } {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    _ = clock_gettime(0, &ts);
    var tm_res: PosixTm = std.mem.zeroes(PosixTm);
    if (localtime_r(&ts.tv_sec, &tm_res) != null) {
        // Windows Bias is UTC - local (opposite sign of POSIX tm_gmtoff)
        return .{
            .bias = @intCast(-@divTrunc(tm_res.tm_gmtoff, 60)),
            .is_dst = tm_res.tm_isdst > 0,
        };
    }
    return .{ .bias = 0, .is_dst = false };
}

pub fn thunkGetTimeZoneInformation(tzi_opt: ?*TimeZoneInformation) callconv(win64_cc) u32 {
    const tzi = tzi_opt orelse return 0xFFFFFFFF;
    const tz = currentTzBiasMinutes();
    tzi.* = .{};
    tzi.Bias = tz.bias;
    writeAsciiToUtf16Fixed(32, "UTC", &tzi.StandardName);
    writeAsciiToUtf16Fixed(32, "UTC", &tzi.DaylightName);
    return if (tz.is_dst) 2 else 1; // TIME_ZONE_ID_DAYLIGHT / TIME_ZONE_ID_STANDARD
}

pub fn thunkGetDynamicTimeZoneInformation(dtzi_opt: ?*DynamicTimeZoneInformation) callconv(win64_cc) u32 {
    const dtzi = dtzi_opt orelse return 0xFFFFFFFF;
    const tz = currentTzBiasMinutes();
    dtzi.* = .{};
    dtzi.Bias = tz.bias;
    writeAsciiToUtf16Fixed(32, "UTC", &dtzi.StandardName);
    writeAsciiToUtf16Fixed(32, "UTC", &dtzi.DaylightName);
    writeAsciiToUtf16Fixed(128, "UTC", &dtzi.TimeZoneKeyName);
    dtzi.DynamicDaylightTimeDisabled = 0;
    return if (tz.is_dst) 2 else 1;
}

pub fn thunkGetTimeZoneInformationForYear(
    _: u16,
    _: ?*const DynamicTimeZoneInformation,
    ptzi: ?*TimeZoneInformation,
) callconv(win64_cc) i32 {
    const tzi = ptzi orelse return 0;
    _ = thunkGetTimeZoneInformation(tzi);
    return 1;
}

pub fn thunkSystemTimeToTzSpecificLocalTime(
    tzi_opt: ?*const TimeZoneInformation,
    utc_opt: ?*const SystemTime,
    local_opt: ?*SystemTime,
) callconv(win64_cc) i32 {
    const utc = utc_opt orelse return 0;
    const local = local_opt orelse return 0;
    var ft: FileTime = .{};
    if (thunkSystemTimeToFileTime(utc, &ft) == 0) return 0;
    const bias_min: i64 = if (tzi_opt) |t| t.Bias else currentTzBiasMinutes().bias;
    const ticks: i64 = @intCast(fileTimeToU64(ft));
    const adj: i64 = ticks - bias_min * 60 * TICKS_PER_SEC;
    if (adj < 0) return 0;
    const local_ft = u64ToFileTime(@intCast(adj));
    return thunkFileTimeToSystemTime(&local_ft, local);
}

pub fn thunkGetSystemTimes(
    idle_opt: ?*FileTime,
    kernel_opt: ?*FileTime,
    user_opt: ?*FileTime,
) callconv(win64_cc) i32 {
    const ns = @max(nowMonotonicNs(), 1);
    const ticks: u64 = @intCast(@divTrunc(ns, 100));
    if (idle_opt) |p| p.* = u64ToFileTime(ticks / 2);
    if (kernel_opt) |p| p.* = u64ToFileTime(ticks / 4);
    if (user_opt) |p| p.* = u64ToFileTime(ticks / 4);
    return 1;
}

pub fn thunkGetDateFormatW(
    _: u32,
    _: u32,
    date_opt: ?*const SystemTime,
    _: ?[*:0]const u16,
    out_w: ?[*]u16,
    cch: i32,
) callconv(win64_cc) i32 {
    var st: SystemTime = undefined;
    if (date_opt) |d| {
        st = d.*;
    } else {
        thunkGetLocalTime(&st);
    }
    var buf: [32]u8 = undefined;
    const formatted = std.fmt.bufPrint(&buf, "{d:0>2}/{d:0>2}/{d:0>4}", .{ st.wMonth, st.wDay, st.wYear }) catch return 0;
    const needed: i32 = @intCast(formatted.len + 1);
    if (cch == 0 or out_w == null) return needed;
    if (cch < needed) return 0;
    for (formatted, 0..) |c, i| out_w.?[i] = c;
    out_w.?[formatted.len] = 0;
    return needed;
}

pub fn thunkGetTimeFormatW(
    _: u32,
    _: u32,
    time_opt: ?*const SystemTime,
    _: ?[*:0]const u16,
    out_w: ?[*]u16,
    cch: i32,
) callconv(win64_cc) i32 {
    var st: SystemTime = undefined;
    if (time_opt) |t| {
        st = t.*;
    } else {
        thunkGetLocalTime(&st);
    }
    var buf: [32]u8 = undefined;
    const formatted = std.fmt.bufPrint(&buf, "{d:0>2}:{d:0>2}:{d:0>2}", .{ st.wHour, st.wMinute, st.wSecond }) catch return 0;
    const needed: i32 = @intCast(formatted.len + 1);
    if (cch == 0 or out_w == null) return needed;
    if (cch < needed) return 0;
    for (formatted, 0..) |c, i| out_w.?[i] = c;
    out_w.?[formatted.len] = 0;
    return needed;
}

pub fn thunkGetDateFormatA(
    _: u32,
    _: u32,
    date_opt: ?*const SystemTime,
    _: ?[*:0]const u8,
    out_a: ?[*]u8,
    cch: i32,
) callconv(win64_cc) i32 {
    var st: SystemTime = undefined;
    if (date_opt) |d| {
        st = d.*;
    } else {
        thunkGetLocalTime(&st);
    }
    var buf: [32]u8 = undefined;
    const formatted = std.fmt.bufPrint(&buf, "{d:0>2}/{d:0>2}/{d:0>4}", .{ st.wMonth, st.wDay, st.wYear }) catch return 0;
    const needed: i32 = @intCast(formatted.len + 1);
    if (cch == 0 or out_a == null) return needed;
    if (cch < needed) {
        os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
        return 0;
    }
    @memcpy(out_a.?[0..formatted.len], formatted);
    out_a.?[formatted.len] = 0;
    return needed;
}

pub fn thunkGetTimeFormatA(
    _: u32,
    _: u32,
    time_opt: ?*const SystemTime,
    _: ?[*:0]const u8,
    out_a: ?[*]u8,
    cch: i32,
) callconv(win64_cc) i32 {
    var st: SystemTime = undefined;
    if (time_opt) |t| {
        st = t.*;
    } else {
        thunkGetLocalTime(&st);
    }
    var buf: [32]u8 = undefined;
    const formatted = std.fmt.bufPrint(&buf, "{d:0>2}:{d:0>2}:{d:0>2}", .{ st.wHour, st.wMinute, st.wSecond }) catch return 0;
    const needed: i32 = @intCast(formatted.len + 1);
    if (cch == 0 or out_a == null) return needed;
    if (cch < needed) {
        os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
        return 0;
    }
    @memcpy(out_a.?[0..formatted.len], formatted);
    out_a.?[formatted.len] = 0;
    return needed;
}

// ============================================================================
// Part 5: Kernel32 — Memory (GlobalAlloc/Lock/Unlock/Free/Size, LocalReAlloc, HeapSize/Query)
// ============================================================================

var g_alloc_lock = SpinLock{};
var g_alloc_sizes: std.AutoHashMapUnmanaged(usize, usize) = .empty;

fn recordAllocSize(ptr: *anyopaque, sz: usize) void {
    g_alloc_lock.lock();
    defer g_alloc_lock.unlock();
    g_alloc_sizes.put(std.heap.c_allocator, @intFromPtr(ptr), sz) catch {};
}

fn lookupAllocSize(ptr: *const anyopaque) ?usize {
    g_alloc_lock.lock();
    defer g_alloc_lock.unlock();
    return g_alloc_sizes.get(@intFromPtr(ptr));
}

fn removeAllocSize(ptr: *anyopaque) void {
    g_alloc_lock.lock();
    defer g_alloc_lock.unlock();
    _ = g_alloc_sizes.remove(@intFromPtr(ptr));
}

pub fn thunkGlobalAlloc(flags: u32, bytes: usize) callconv(win64_cc) ?*anyopaque {
    const sz = @max(bytes, 1);
    const p = if ((flags & 0x0040) != 0) calloc(1, sz) else malloc(sz); // GMEM_ZEROINIT
    if (p) |ptr| recordAllocSize(ptr, bytes);
    return p;
}

pub fn thunkGlobalLock(hMem: ?*anyopaque) callconv(win64_cc) ?*anyopaque {
    return hMem;
}

pub fn thunkGlobalUnlock(_: ?*anyopaque) callconv(win64_cc) i32 {
    os_thunks.thunkSetLastError(ERROR_SUCCESS);
    return 0;
}

pub fn thunkGlobalFree(hMem: ?*anyopaque) callconv(win64_cc) ?*anyopaque {
    if (hMem) |p| {
        removeAllocSize(p);
        free(p);
    }
    return null;
}

pub fn thunkGlobalSize(hMem: ?*anyopaque) callconv(win64_cc) usize {
    const p = hMem orelse return 0;
    if (lookupAllocSize(p)) |sz| return sz;
    return malloc_usable_size(p);
}

pub fn thunkLocalReAlloc(hMem: ?*anyopaque, bytes: usize, flags: u32) callconv(win64_cc) ?*anyopaque {
    const old_sz = if (hMem) |p| (lookupAllocSize(p) orelse malloc_usable_size(p)) else 0;
    if (hMem) |p| removeAllocSize(p);
    const sz = @max(bytes, 1);
    const next = realloc(hMem, sz) orelse return null;
    if ((flags & 0x0040) != 0 and bytes > old_sz) { // LMEM_ZEROINIT
        const b: [*]u8 = @ptrCast(next);
        @memset(b[old_sz..bytes], 0);
    }
    recordAllocSize(next, bytes);
    return next;
}

pub fn thunkHeapSize(_: usize, _: u32, lpMem: ?*const anyopaque) callconv(win64_cc) usize {
    const p = lpMem orelse return 0;
    if (lookupAllocSize(p)) |sz| return sz;
    return malloc_usable_size(@constCast(p));
}

pub fn thunkHeapQueryInformation(
    _: usize,
    info_class: u32,
    info_buf: ?*anyopaque,
    info_len: usize,
    ret_len: ?*usize,
) callconv(win64_cc) i32 {
    if (info_class == 0) { // HeapCompatibilityInformation
        if (ret_len) |rl| rl.* = 4;
        if (info_buf == null or info_len < 4) {
            os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
            return 0;
        }
        const bytes: [*]u8 = @ptrCast(info_buf.?);
        std.mem.writeInt(u32, bytes[0..4], 2, .little); // Low-Fragmentation Heap
        return 1;
    }
    return 0;
}

// ============================================================================
// Part 6: Kernel32 — SLIST (Interlocked Singly-Linked Lists)
// ============================================================================

const SLIST_LOCK_BUCKETS: usize = 64;
var g_slist_locks: [SLIST_LOCK_BUCKETS]SpinLock = @splat(.{});

fn slistBucket(head: *SListHeader) *SpinLock {
    const idx = (@intFromPtr(head) >> 4) & (SLIST_LOCK_BUCKETS - 1);
    return &g_slist_locks[idx];
}

pub fn thunkInitializeSListHead(head_opt: ?*SListHeader) callconv(win64_cc) void {
    const head = head_opt orelse return;
    head.Alignment = 0;
    head.Region = 0;
}

pub fn thunkInterlockedPushEntrySList(head_opt: ?*SListHeader, entry_opt: ?*SListEntry) callconv(win64_cc) ?*SListEntry {
    const head = head_opt orelse return null;
    const entry = entry_opt orelse return null;
    const lk = slistBucket(head);
    lk.lock();
    defer lk.unlock();

    const prev: ?*SListEntry = if (head.Region != 0) @ptrFromInt(@as(usize, @intCast(head.Region))) else null;
    entry.Next = prev;
    head.Region = @intFromPtr(entry);
    const depth: u16 = @truncate(head.Alignment);
    const seq: u48 = @truncate(head.Alignment >> 16);
    head.Alignment = (@as(u64, seq +% 1) << 16) | @as(u64, depth +% 1);
    return prev;
}

pub fn thunkInterlockedPopEntrySList(head_opt: ?*SListHeader) callconv(win64_cc) ?*SListEntry {
    const head = head_opt orelse return null;
    const lk = slistBucket(head);
    lk.lock();
    defer lk.unlock();

    if (head.Region == 0) return null;
    const first: *SListEntry = @ptrFromInt(@as(usize, @intCast(head.Region)));
    head.Region = if (first.Next) |n| @intFromPtr(n) else 0;
    const depth: u16 = @truncate(head.Alignment);
    const seq: u48 = @truncate(head.Alignment >> 16);
    head.Alignment = (@as(u64, seq +% 1) << 16) | @as(u64, depth -| 1);
    return first;
}

pub fn thunkInterlockedFlushSList(head_opt: ?*SListHeader) callconv(win64_cc) ?*SListEntry {
    const head = head_opt orelse return null;
    const lk = slistBucket(head);
    lk.lock();
    defer lk.unlock();

    if (head.Region == 0) return null;
    const first: *SListEntry = @ptrFromInt(@as(usize, @intCast(head.Region)));
    head.Region = 0;
    const seq: u48 = @truncate(head.Alignment >> 16);
    head.Alignment = @as(u64, seq +% 1) << 16;
    return first;
}

// ============================================================================
// Part 7: Kernel32 — Sync, Timers, Mutexes, Threads, Wait*Ex, SleepEx
// ============================================================================

const WaitableTimerEntry = struct {
    in_use: bool = false,
    handle: usize = 0,
    manual_reset: bool = false,
    armed: bool = false,
    due_mono_ns: i64 = 0,
    period_ns: i64 = 0,
};

extern "c" fn pthread_create(
    thread: *usize,
    attr: ?*const anyopaque,
    start_routine: *const fn (?*anyopaque) callconv(.c) ?*anyopaque,
    arg: ?*anyopaque,
) c_int;
extern "c" fn pthread_detach(thread: usize) c_int;

var g_sync_lock = SpinLock{};
var g_timers: [256]WaitableTimerEntry = @splat(.{});
var g_armed_timer_count = std.atomic.Value(u32).init(0);
var g_timer_thread_started = std.atomic.Value(u32).init(0);
var g_timer_wake_seq = std.atomic.Value(u32).init(0);

fn timerFutexWaitNs(addr: *const u32, expected: u32, timeout_ns: i64) void {
    const FUTEX_WAIT_PRIVATE: usize = 128;
    const clamped = @max(timeout_ns, 1);
    const ts = Timespec{
        .tv_sec = @divTrunc(clamped, 1_000_000_000),
        .tv_nsec = @mod(clamped, 1_000_000_000),
    };
    _ = std.os.linux.syscall4(
        .futex,
        @intFromPtr(addr),
        FUTEX_WAIT_PRIVATE,
        expected,
        @intFromPtr(&ts),
    );
}

fn wakeWaitableTimerThread() void {
    const FUTEX_WAKE_PRIVATE: usize = 129;
    _ = g_timer_wake_seq.fetchAdd(1, .acq_rel);
    _ = std.os.linux.syscall4(
        .futex,
        @intFromPtr(&g_timer_wake_seq.raw),
        FUTEX_WAKE_PRIVATE,
        1,
        0,
    );
}

fn waitableTimerThread(_: ?*anyopaque) callconv(.c) ?*anyopaque {
    _ = os_thunks.splitCurrentThreadGuardPage();
    while (!os_thunks.isShuttingDown()) {
        const seq = g_timer_wake_seq.load(.acquire);
        const now_ns = nowMonotonicNs();
        var fire_handles: [64]usize = undefined;
        var fire_count: usize = 0;
        var earliest_due: i64 = std.math.maxInt(i64);

        g_sync_lock.lock();
        for (&g_timers) |*t| {
            if (!t.in_use or !t.armed) continue;
            if (now_ns >= t.due_mono_ns) {
                if (fire_count < fire_handles.len) {
                    fire_handles[fire_count] = t.handle;
                    fire_count += 1;
                }
                if (t.period_ns > 0) {
                    var next_due = t.due_mono_ns + t.period_ns;
                    if (next_due <= now_ns) next_due = now_ns + t.period_ns;
                    t.due_mono_ns = next_due;
                    if (next_due < earliest_due) earliest_due = next_due;
                } else {
                    t.armed = false;
                    _ = g_armed_timer_count.fetchSub(1, .release);
                }
            } else {
                if (t.due_mono_ns < earliest_due) earliest_due = t.due_mono_ns;
            }
        }
        g_sync_lock.unlock();

        for (fire_handles[0..fire_count]) |h| {
            if (os_thunks.thunkSetEvent(h) == 0) {
                // Backing handle was closed; release the stale timer slot.
                g_sync_lock.lock();
                for (&g_timers) |*t| {
                    if (t.in_use and t.handle == h) {
                        if (t.armed) {
                            t.armed = false;
                            _ = g_armed_timer_count.fetchSub(1, .release);
                        }
                        t.in_use = false;
                        break;
                    }
                }
                g_sync_lock.unlock();
            }
        }

        if (earliest_due == std.math.maxInt(i64)) {
            timerFutexWaitNs(&g_timer_wake_seq.raw, seq, 250_000_000);
        } else {
            const rem_ns = earliest_due - nowMonotonicNs();
            if (rem_ns > 0) {
                timerFutexWaitNs(&g_timer_wake_seq.raw, seq, @min(rem_ns, 250_000_000));
            }
        }
    }
    return null;
}

fn ensureWaitableTimerThread() void {
    if (g_timer_thread_started.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) {
        var tid: usize = 0;
        if (pthread_create(&tid, null, waitableTimerThread, null) == 0) {
            _ = pthread_detach(tid);
        } else {
            g_timer_thread_started.store(0, .release);
        }
    }
}

pub fn thunkCreateEventExW(
    sec: ?*anyopaque,
    name_w: ?[*:0]const u16,
    flags: u32,
    _: u32,
) callconv(win64_cc) usize {
    const manual_reset: i32 = if ((flags & 1) != 0) 1 else 0; // CREATE_EVENT_MANUAL_RESET
    const init_state: i32 = if ((flags & 2) != 0) 1 else 0; // CREATE_EVENT_INITIAL_SET
    return crt_win32_thunks.thunkCreateEventW(sec, manual_reset, init_state, name_w);
}

pub fn thunkCreateSemaphoreExW(
    sec: ?*anyopaque,
    init_count: i32,
    max_count: i32,
    name_w: ?[*:0]const u16,
    _: u32,
    _: u32,
) callconv(win64_cc) usize {
    return crt_win32_thunks.thunkCreateSemaphoreW(sec, init_count, max_count, name_w);
}

pub fn thunkCreateMutexA(
    sec: ?*anyopaque,
    initial_owner: i32,
    name_c: ?[*:0]const u8,
) callconv(win64_cc) usize {
    return os_thunks.thunkCreateMutexA(sec, initial_owner, name_c);
}

pub fn thunkCreateMutexExA(
    sec: ?*anyopaque,
    name_c: ?[*:0]const u8,
    flags: u32,
    access: u32,
) callconv(win64_cc) usize {
    return os_thunks.thunkCreateMutexExA(sec, name_c, flags, access);
}

pub fn thunkReleaseMutex(h: usize) callconv(win64_cc) i32 {
    return os_thunks.thunkReleaseMutex(h);
}

fn createWaitableTimerInternal(manual_reset: bool) usize {
    const h = os_thunks.thunkCreateEventA(null, if (manual_reset) 1 else 0, 0, null);
    if (h == 0) return 0;
    g_sync_lock.lock();
    defer g_sync_lock.unlock();
    // Reuse any stale slot whose handle value was recycled after CloseHandle.
    for (&g_timers) |*t| {
        if (t.in_use and t.handle == h) {
            if (t.armed) _ = g_armed_timer_count.fetchSub(1, .release);
            t.* = .{ .in_use = true, .handle = h, .manual_reset = manual_reset };
            return h;
        }
    }
    for (&g_timers) |*t| {
        if (!t.in_use) {
            t.* = .{ .in_use = true, .handle = h, .manual_reset = manual_reset };
            break;
        }
    }
    return h;
}

pub fn thunkCreateWaitableTimerA(_: ?*anyopaque, manual_reset: i32, _: ?[*:0]const u8) callconv(win64_cc) usize {
    return createWaitableTimerInternal(manual_reset != 0);
}

pub fn thunkCreateWaitableTimerW(_: ?*anyopaque, manual_reset: i32, _: ?[*:0]const u16) callconv(win64_cc) usize {
    return createWaitableTimerInternal(manual_reset != 0);
}

pub fn thunkCreateWaitableTimerExW(_: ?*anyopaque, _: ?[*:0]const u16, flags: u32, _: u32) callconv(win64_cc) usize {
    return createWaitableTimerInternal((flags & 1) != 0); // CREATE_WAITABLE_TIMER_MANUAL_RESET
}

pub fn thunkCancelWaitableTimer(hTimer: usize) callconv(win64_cc) i32 {
    g_sync_lock.lock();
    for (&g_timers) |*t| {
        if (t.in_use and t.handle == hTimer) {
            if (t.armed) {
                t.armed = false;
                _ = g_armed_timer_count.fetchSub(1, .release);
            }
            break;
        }
    }
    g_sync_lock.unlock();
    return 1;
}

pub fn thunkSetWaitableTimer(
    hTimer: usize,
    due_opt: ?*const i64,
    period_ms: i32,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: i32,
) callconv(win64_cc) i32 {
    const due = due_opt orelse return 0;
    const now_ns = nowMonotonicNs();
    const rel_ns: i64 = if (due.* <= 0)
        (-due.*) * 100
    else blk: {
        // Absolute FILETIME -> compute delta against current UTC FILETIME
        var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
        _ = clock_gettime(0, &ts);
        const now_ft: i64 = @intCast(fileTimeToU64(unixTsToFileTime(ts.tv_sec, @intCast(@max(ts.tv_nsec, 0)))));
        break :blk if (due.* > now_ft) (due.* - now_ft) * 100 else 0;
    };

    var should_wake = false;
    var found = false;
    g_sync_lock.lock();
    for (&g_timers) |*t| {
        if (t.in_use and t.handle == hTimer) {
            found = true;
            const p_ns: i64 = if (period_ms > 0) @as(i64, period_ms) * 1_000_000 else 0;
            t.period_ns = p_ns;
            if (rel_ns == 0) {
                _ = os_thunks.thunkSetEvent(hTimer);
                if (p_ns > 0) {
                    if (!t.armed) _ = g_armed_timer_count.fetchAdd(1, .release);
                    t.armed = true;
                    t.due_mono_ns = now_ns + p_ns;
                    should_wake = true;
                } else {
                    if (t.armed) {
                        t.armed = false;
                        _ = g_armed_timer_count.fetchSub(1, .release);
                    }
                }
            } else {
                _ = os_thunks.thunkResetEvent(hTimer);
                if (!t.armed) _ = g_armed_timer_count.fetchAdd(1, .release);
                t.armed = true;
                t.due_mono_ns = now_ns + rel_ns;
                should_wake = true;
            }
            break;
        }
    }
    g_sync_lock.unlock();
    if (!found) {
        _ = os_thunks.thunkSetEvent(hTimer);
        return 1;
    }
    if (should_wake) {
        ensureWaitableTimerThread();
        wakeWaitableTimerThread();
    }
    return 1;
}

fn pollWaitableTimer(h: usize) void {
    if (g_armed_timer_count.load(.acquire) == 0) return;
    g_sync_lock.lock();
    defer g_sync_lock.unlock();
    for (&g_timers) |*t| {
        if (t.in_use and t.handle == h and t.armed) {
            const now_ns = nowMonotonicNs();
            if (now_ns >= t.due_mono_ns) {
                _ = os_thunks.thunkSetEvent(h);
                if (t.period_ns > 0) {
                    t.due_mono_ns = now_ns + t.period_ns;
                } else {
                    t.armed = false;
                    _ = g_armed_timer_count.fetchSub(1, .release);
                }
            }
            return;
        }
    }
}

pub fn thunkWaitForSingleObjectEx(h: usize, timeout_ms: u32, _: i32) callconv(win64_cc) u32 {
    const pon = os_thunks.profEnabled();
    const t0 = if (pon) os_thunks.profNowNs() else 0;
    defer if (pon) os_thunks.profRecord(.wfso_ex, os_thunks.profNowNs() -| t0);
    // Semaphore handles (0x5000..0x5040) are managed in crt_win32_thunks
    if (h >= 0x5000 and h < 0x5040) {
        var arr = [1]usize{h};
        return crt_win32_thunks.thunkWaitForMultipleObjects(1, &arr, 0, timeout_ms);
    }

    if (g_armed_timer_count.load(.acquire) != 0) {
        pollWaitableTimer(h);
    }

    return os_thunks.thunkWaitForSingleObject(h, timeout_ms);
}

pub fn thunkWaitForMultipleObjectsEx(
    count: u32,
    handles: ?[*]const usize,
    wait_all: i32,
    timeout_ms: u32,
    _: i32,
) callconv(win64_cc) u32 {
    if (handles) |hs| {
        for (0..@min(count, 64)) |i| pollWaitableTimer(hs[i]);
    }
    return crt_win32_thunks.thunkWaitForMultipleObjects(count, handles, wait_all, timeout_ms);
}

pub fn thunkSleepEx(ms: u32, _: i32) callconv(win64_cc) u32 {
    os_thunks.thunkSleep(ms);
    return 0;
}

pub fn thunkExitThread(exit_code: u32) callconv(win64_cc) noreturn {
    os_thunks.exitCurrentThread(exit_code);
}

pub fn thunkFreeLibraryAndExitThread(_: usize, exit_code: u32) callconv(win64_cc) noreturn {
    thunkExitThread(exit_code);
}

// ============================================================================
// Part 8: Kernel32 — Strings, Locales, Codepages
// ============================================================================

fn foldAsciiU16(c: u16, ignore_case: bool) u16 {
    if (ignore_case and c >= 'A' and c <= 'Z') return c + 32;
    return c;
}

pub fn thunkCompareStringEx(
    _: ?[*:0]const u16,
    flags: u32,
    s1_opt: ?[*]const u16,
    cch1: i32,
    s2_opt: ?[*]const u16,
    cch2: i32,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: usize,
) callconv(win64_cc) i32 {
    const s1 = s1_opt orelse return 0;
    const s2 = s2_opt orelse return 0;
    const len1: usize = if (cch1 < 0) utf16Len(@ptrCast(s1)) else @intCast(cch1);
    const len2: usize = if (cch2 < 0) utf16Len(@ptrCast(s2)) else @intCast(cch2);
    const ignore_case = (flags & 0x00000001) != 0; // NORM_IGNORECASE

    const min_len = @min(len1, len2);
    for (0..min_len) |i| {
        const a = foldAsciiU16(s1[i], ignore_case);
        const b = foldAsciiU16(s2[i], ignore_case);
        if (a < b) return 1; // CSTR_LESS_THAN
        if (a > b) return 3; // CSTR_GREATER_THAN
    }
    if (len1 < len2) return 1;
    if (len1 > len2) return 3;
    return 2; // CSTR_EQUAL
}

pub fn thunkCompareStringW(
    _: u32,
    flags: u32,
    s1: ?[*]const u16,
    cch1: i32,
    s2: ?[*]const u16,
    cch2: i32,
) callconv(win64_cc) i32 {
    return thunkCompareStringEx(null, flags, s1, cch1, s2, cch2, null, null, 0);
}

pub fn thunkLstrcmpW(s1_opt: ?[*:0]const u16, s2_opt: ?[*:0]const u16) callconv(win64_cc) i32 {
    const s1 = s1_opt orelse return if (s2_opt == null) 0 else -1;
    const s2 = s2_opt orelse return 1;
    var i: usize = 0;
    while (true) : (i += 1) {
        const a = s1[i];
        const b = s2[i];
        if (a != b) return if (a < b) -1 else 1;
        if (a == 0) return 0;
    }
}

pub fn thunkLCMapStringEx(
    _: ?[*:0]const u16,
    flags: u32,
    src_opt: ?[*]const u16,
    cch_src: i32,
    dst_opt: ?[*]u16,
    cch_dst: i32,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: usize,
) callconv(win64_cc) i32 {
    const src = src_opt orelse return 0;
    const src_len: usize = if (cch_src < 0) utf16Len(@ptrCast(src)) + 1 else @intCast(cch_src);

    if ((flags & 0x00000400) != 0) { // LCMAP_SORTKEY (output is byte buffer)
        const needed = src_len + 1;
        if (cch_dst == 0 or dst_opt == null) return @intCast(needed);
        if (@as(usize, @intCast(cch_dst)) < needed) return 0;
        const out_b: [*]u8 = @ptrCast(dst_opt.?);
        const ignore_case = (flags & 0x00000001) != 0;
        for (0..src_len) |i| {
            const c = foldAsciiU16(src[i], ignore_case);
            out_b[i] = if (c < 256) @intCast(c) else '?';
        }
        out_b[src_len] = 0;
        return @intCast(needed);
    }

    if (cch_dst == 0 or dst_opt == null) return @intCast(src_len);
    if (@as(usize, @intCast(cch_dst)) < src_len) {
        os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
        return 0;
    }
    const to_lower = (flags & 0x00000100) != 0; // LCMAP_LOWERCASE
    const to_upper = (flags & 0x00000200) != 0; // LCMAP_UPPERCASE
    for (0..src_len) |i| {
        var c = src[i];
        if (to_lower and c >= 'A' and c <= 'Z') c += 32;
        if (to_upper and c >= 'a' and c <= 'z') c -= 32;
        dst_opt.?[i] = c;
    }
    return @intCast(src_len);
}

pub fn thunkLCMapStringW(
    _: u32,
    flags: u32,
    src: ?[*]const u16,
    cch_src: i32,
    dst: ?[*]u16,
    cch_dst: i32,
) callconv(win64_cc) i32 {
    return thunkLCMapStringEx(null, flags, src, cch_src, dst, cch_dst, null, null, 0);
}

pub fn thunkLCMapStringA(
    _: u32,
    flags: u32,
    src_opt: ?[*]const u8,
    cch_src: i32,
    dst_opt: ?[*]u8,
    cch_dst: i32,
) callconv(win64_cc) i32 {
    const src = src_opt orelse return 0;
    const src_len: usize = if (cch_src < 0) std.mem.len(@as([*:0]const u8, @ptrCast(src))) + 1 else @intCast(cch_src);
    if (cch_dst == 0 or dst_opt == null) return @intCast(src_len);
    if (@as(usize, @intCast(cch_dst)) < src_len) {
        os_thunks.thunkSetLastError(122); // ERROR_INSUFFICIENT_BUFFER
        return 0;
    }
    const to_lower = (flags & 0x00000100) != 0; // LCMAP_LOWERCASE
    const to_upper = (flags & 0x00000200) != 0; // LCMAP_UPPERCASE
    for (0..src_len) |i| {
        var c = src[i];
        if (to_lower and c >= 'A' and c <= 'Z') c += 32;
        if (to_upper and c >= 'a' and c <= 'z') c -= 32;
        dst_opt.?[i] = c;
    }
    return @intCast(src_len);
}

pub fn thunkGetStringTypeA(_: u32, info_type: u32, src_opt: ?[*]const u8, cch_src: i32, out_opt: ?[*]u16) callconv(win64_cc) i32 {
    const src = src_opt orelse return 0;
    const out = out_opt orelse return 0;
    const len: usize = if (cch_src < 0) std.mem.len(@as([*:0]const u8, @ptrCast(src))) + 1 else @intCast(cch_src);
    for (0..len) |i| {
        const c = src[i];
        if (info_type == 1) { // CT_CTYPE1
            var mask: u16 = 0;
            if (c >= 'A' and c <= 'Z') mask |= 0x0001 | 0x0100;
            if (c >= 'a' and c <= 'z') mask |= 0x0002 | 0x0100;
            if (c >= '0' and c <= '9') mask |= 0x0004 | 0x0080;
            if ((c >= 'A' and c <= 'F') or (c >= 'a' and c <= 'f')) mask |= 0x0080;
            if (c == ' ' or (c >= 0x09 and c <= 0x0D)) mask |= 0x0008;
            if (c == ' ' or c == '\t') mask |= 0x0040;
            if (c < 0x20 or c == 0x7F) mask |= 0x0020;
            if ((c >= 0x21 and c <= 0x2F) or (c >= 0x3A and c <= 0x40) or
                (c >= 0x5B and c <= 0x60) or (c >= 0x7B and c <= 0x7E))
            {
                mask |= 0x0010;
            }
            if (c >= 0x80) mask |= 0x0100;
            out[i] = mask;
        } else {
            out[i] = 0;
        }
    }
    return 1;
}

pub fn thunkGetStringTypeW(info_type: u32, src_opt: ?[*]const u16, cch_src: i32, out_opt: ?[*]u16) callconv(win64_cc) i32 {
    const src = src_opt orelse return 0;
    const out = out_opt orelse return 0;
    const len: usize = if (cch_src < 0) utf16Len(@ptrCast(src)) + 1 else @intCast(cch_src);

    for (0..len) |i| {
        const c = src[i];
        if (info_type == 1) { // CT_CTYPE1
            var mask: u16 = 0;
            if (c >= 'A' and c <= 'Z') mask |= 0x0001 | 0x0100; // C1_UPPER | C1_ALPHA
            if (c >= 'a' and c <= 'z') mask |= 0x0002 | 0x0100; // C1_LOWER | C1_ALPHA
            if (c >= '0' and c <= '9') mask |= 0x0004 | 0x0080; // C1_DIGIT | C1_XDIGIT
            if ((c >= 'A' and c <= 'F') or (c >= 'a' and c <= 'f')) mask |= 0x0080; // C1_XDIGIT
            if (c == ' ' or (c >= 0x09 and c <= 0x0D) or c == 0x00A0) mask |= 0x0008; // C1_SPACE
            if (c == ' ' or c == '\t') mask |= 0x0040; // C1_BLANK
            if (c < 0x20 or c == 0x7F) mask |= 0x0020; // C1_CNTRL
            if ((c >= 0x21 and c <= 0x2F) or (c >= 0x3A and c <= 0x40) or
                (c >= 0x5B and c <= 0x60) or (c >= 0x7B and c <= 0x7E))
            {
                mask |= 0x0010; // C1_PUNCT
            }
            if (c >= 0x80) mask |= 0x0100; // non-ASCII default alpha
            out[i] = mask;
        } else {
            out[i] = 0;
        }
    }
    return 1;
}

pub fn thunkGetCPInfo(code_page: u32, info_opt: ?*CpInfo) callconv(win64_cc) i32 {
    const info = info_opt orelse return 0;
    info.* = .{
        .MaxCharSize = if (code_page == 65001) 4 else 1,
        .DefaultChar = .{ '?', 0 },
        .LeadByte = @splat(0),
    };
    return 1;
}

pub fn thunkGetUserDefaultLCID() callconv(win64_cc) u32 {
    return 0x0409;
}

pub fn thunkGetSystemDefaultLangID() callconv(win64_cc) u16 {
    return 0x0409;
}

pub fn thunkGetUserDefaultLangID() callconv(win64_cc) u16 {
    return 0x0409;
}

pub fn thunkSetThreadIdealProcessor(_: usize, _: u32) callconv(win64_cc) u32 {
    return 0;
}

pub fn thunkGetThreadLocale() callconv(win64_cc) u32 {
    return 0x0409;
}

pub fn thunkGetUserDefaultLocaleName(buf: ?[*]u16, cch: i32) callconv(win64_cc) i32 {
    const name = "en-US";
    const needed: i32 = name.len + 1;
    if (buf == null or cch < needed) return 0;
    for (name, 0..) |c, i| buf.?[i] = c;
    buf.?[name.len] = 0;
    return needed;
}

pub fn thunkGetLocaleInfoEx(_: ?[*:0]const u16, lc_type: u32, out_opt: ?[*]u16, cch: i32) callconv(win64_cc) i32 {
    const base_type = lc_type & 0x0FFFFFFF;
    if ((lc_type & 0x20000000) != 0) { // LOCALE_RETURN_NUMBER
        if (cch == 0 or out_opt == null) return 2;
        if (cch < 2) return 0;
        const val: u32 = switch (base_type) {
            0x1004 => 65001, // LOCALE_IDEFAULTANSICODEPAGE
            0x000B => 65001, // LOCALE_IDEFAULTCODEPAGE
            0x000D => 2, // LOCALE_IDIGITS
            0x000E => 1, // LOCALE_ILZERO
            0x000F => 0, // LOCALE_IMEASURE
            else => 0,
        };
        const out_u32: *align(2) u32 = @ptrCast(out_opt.?);
        out_u32.* = val;
        return 2;
    }

    const str: []const u8 = switch (base_type) {
        0x0001 => "0409", // LOCALE_ILANGUAGE
        0x0002 => "English (United States)", // LOCALE_SLANGUAGE
        0x0003 => "ENU", // LOCALE_SABBREVLANGNAME
        0x000C => ",", // LOCALE_SLIST
        0x000E => ".", // LOCALE_SDECIMAL
        0x000F => ",", // LOCALE_STHOUSAND
        0x0010 => "3;0", // LOCALE_SGROUPING
        0x0011 => "2", // LOCALE_IDIGITS
        0x0014 => "$", // LOCALE_SCURRENCY
        0x0016 => ".", // LOCALE_SMONDECIMALSEP
        0x0017 => ",", // LOCALE_SMONTHOUSANDSEP
        0x001D => "/", // LOCALE_SDATE
        0x001E => ":", // LOCALE_STIME
        0x001F => "M/d/yyyy", // LOCALE_SSHORTDATE
        0x0020 => "dddd, MMMM d, yyyy", // LOCALE_SLONGDATE
        0x0028 => "AM", // LOCALE_S1159
        0x0029 => "PM", // LOCALE_S2359
        0x0059 => "en", // LOCALE_SISO639LANGNAME
        0x005A => "US", // LOCALE_SISO3166CTRYNAME
        0x005C => "en-US", // LOCALE_SNAME
        0x1003 => "h:mm:ss tt", // LOCALE_STIMEFORMAT
        0x1004 => "65001", // LOCALE_IDEFAULTANSICODEPAGE
        else => "",
    };

    const needed: i32 = @intCast(str.len + 1);
    if (cch == 0 or out_opt == null) return needed;
    if (cch < needed) {
        os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
        return 0;
    }
    for (str, 0..) |c, i| out_opt.?[i] = c;
    out_opt.?[str.len] = 0;
    return needed;
}

pub fn thunkGetLocaleInfoW(_: u32, lc_type: u32, out_opt: ?[*]u16, cch: i32) callconv(win64_cc) i32 {
    return thunkGetLocaleInfoEx(null, lc_type, out_opt, cch);
}

const LocaleEnumProcA = *const fn ([*:0]const u8) callconv(win64_cc) i32;
pub fn thunkEnumSystemLocalesA(cb_opt: ?LocaleEnumProcA, _: u32) callconv(win64_cc) i32 {
    if (cb_opt) |cb| {
        const en_us = "00000409";
        _ = cb(en_us);
    }
    return 1;
}

const LocaleEnumProcW = *const fn ([*:0]const u16) callconv(win64_cc) i32;
pub fn thunkEnumSystemLocalesW(cb_opt: ?LocaleEnumProcW, _: u32) callconv(win64_cc) i32 {
    if (cb_opt) |cb| {
        const en_us = [_:0]u16{ '0', '0', '0', '0', '0', '4', '0', '9' };
        _ = cb(&en_us);
    }
    return 1;
}

pub fn thunkFatalAppExitA(_: u32, msg_opt: ?[*:0]const u8) callconv(win64_cc) void {
    if (msg_opt) |m| {
        std.debug.print("vodka-kernel32: FatalAppExitA: {s}\n", .{std.mem.span(m)});
    }
    os_thunks.thunkExitProcess(1);
}

pub fn thunkFatalAppExitW(_: u32, _: ?[*:0]const u16) callconv(win64_cc) void {
    os_thunks.thunkExitProcess(1);
}

const LocaleEnumProcEx = *const fn ([*:0]const u16, u32, isize) callconv(win64_cc) i32;
pub fn thunkEnumSystemLocalesEx(cb_opt: ?LocaleEnumProcEx, _: u32, lparam: isize, _: ?*anyopaque) callconv(win64_cc) i32 {
    if (cb_opt) |cb| {
        const en_us = [_:0]u16{ 'e', 'n', '-', 'U', 'S' };
        _ = cb(&en_us, 1, lparam);
    }
    return 1;
}

pub fn thunkIsValidLocaleName(locale_opt: ?[*:0]const u16) callconv(win64_cc) i32 {
    const loc = locale_opt orelse return 1;
    if (loc[0] == 0) return 1; // invariant locale ""
    return 1;
}

pub fn thunkLCIDToLocaleName(_: u32, out_opt: ?[*]u16, cch: i32, _: u32) callconv(win64_cc) i32 {
    const name = "en-US";
    const needed: i32 = name.len + 1;
    if (cch == 0 or out_opt == null) return needed;
    if (cch < needed) return 0;
    for (name, 0..) |c, i| out_opt.?[i] = c;
    out_opt.?[name.len] = 0;
    return needed;
}

pub fn thunkLocaleNameToLCID(_: ?[*:0]const u16, _: u32) callconv(win64_cc) u32 {
    return 0x0409;
}

pub fn thunkGetDateFormatEx(
    _: ?[*:0]const u16,
    flags: u32,
    st: ?*const SystemTime,
    fmt: ?[*:0]const u16,
    out_buf: ?[*]u16,
    cch: i32,
    _: ?[*:0]const u16,
) callconv(win64_cc) i32 {
    return thunkGetDateFormatW(0x0409, flags, st, fmt, out_buf, cch);
}

pub fn thunkGetTimeFormatEx(
    _: ?[*:0]const u16,
    flags: u32,
    st: ?*const SystemTime,
    fmt: ?[*:0]const u16,
    out_buf: ?[*]u16,
    cch: i32,
) callconv(win64_cc) i32 {
    return thunkGetTimeFormatW(0x0409, flags, st, fmt, out_buf, cch);
}

// ============================================================================
// Part 9: Kernel32 — System/CPU/Process/Thread/Console/Debug/Version/Toolhelp
// ============================================================================

const ProcessorRelationshipEx = cpu_topology.ProcessorRelationshipEx;

pub fn thunkGetLogicalProcessorInformationEx(
    rel_type: u32,
    buf_opt: ?[*]u8,
    ret_len_opt: ?*u32,
) callconv(win64_cc) i32 {
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: GetLogicalProcessorInformationEx(rel={d}, buf={s})\n", .{ rel_type, if (buf_opt != null) "ptr" else "null" });
    }
    const ret_len = ret_len_opt orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    const topo = cpu_topology.getHostTopology();
    if (cpu_topology.writeLogicalProcessorInfoEx(topo, rel_type, buf_opt, ret_len) == .insufficient_buffer) {
        os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
        return 0;
    }
    return 1;
}

pub fn thunkGetSystemCpuSetInformation(
    buf_opt: ?[*]u8,
    buf_len: u32,
    ret_len_opt: ?*u32,
    _: usize,
    _: u32,
) callconv(win64_cc) i32 {
    const ret_len = ret_len_opt orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    const topo = cpu_topology.getHostTopology();
    if (cpu_topology.writeSystemCpuSetInfo(topo, buf_opt, buf_len, ret_len) == .insufficient_buffer) {
        os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
        return 0;
    }
    return 1;
}

pub fn thunkSetProcessDefaultCpuSets(
    _: usize,
    cpu_set_ids: ?[*]const u32,
    count: u32,
) callconv(win64_cc) i32 {
    if (!cpu_topology.setProcessDefaultCpuSets(cpu_set_ids, count)) {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }
    return 1;
}

pub fn thunkSetThreadSelectedCpuSets(
    h_thread: usize,
    cpu_set_ids: ?[*]const u32,
    count: u32,
) callconv(win64_cc) i32 {
    if (!cpu_topology.setThreadSelectedCpuSets(h_thread, cpu_set_ids, count)) {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }
    return 1;
}

pub fn thunkGetStartupInfoA(si_opt: ?*StartupInfo) callconv(win64_cc) void {
    const si = si_opt orelse return;
    si.* = .{
        .cb = @sizeOf(StartupInfo),
        .hStdInput = 0x100,
        .hStdOutput = 0x101,
        .hStdError = 0x102,
    };
}

pub fn thunkGetStartupInfoW(si_opt: ?*StartupInfo) callconv(win64_cc) void {
    thunkGetStartupInfoA(si_opt);
}

pub fn thunkGetSystemPowerStatus(ps_opt: ?*SystemPowerStatus) callconv(win64_cc) i32 {
    const ps = ps_opt orelse return 0;
    ps.* = .{};
    return 1;
}

pub fn thunkK32GetProcessMemoryInfo(hProc: usize, counters: ?*desktop_thunks.ProcessMemoryCounters, cb: u32) callconv(win64_cc) i32 {
    return desktop_thunks.thunkGetProcessMemoryInfo(hProc, counters, cb);
}

var g_error_mode = std.atomic.Value(u32).init(0);
threadlocal var tl_error_mode: u32 = 0;

pub fn thunkGetErrorMode() callconv(win64_cc) u32 {
    return g_error_mode.load(.monotonic);
}

pub fn thunkSetErrorMode(mode: u32) callconv(win64_cc) u32 {
    return g_error_mode.swap(mode, .acq_rel);
}

pub fn thunkSetThreadErrorMode(new_mode: u32, old_mode: ?*u32) callconv(win64_cc) i32 {
    if (old_mode) |om| om.* = tl_error_mode;
    tl_error_mode = new_mode;
    return 1;
}

pub fn thunkGetConsoleCP() callconv(win64_cc) u32 {
    return 65001;
}
pub fn thunkGetConsoleOutputCP() callconv(win64_cc) u32 {
    return 65001;
}
pub fn thunkAttachConsole(_: u32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkReadConsoleW(_: usize, _: ?[*]u16, _: u32, out_read: ?*u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    if (out_read) |r| r.* = 0;
    return 0;
}
pub fn thunkSetStdHandle(_: u32, _: usize) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkSetHandleInformation(_: usize, _: u32, _: u32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkCancelIo(_: usize) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkGetOverlappedResult(_: usize, ov_opt: ?*const Overlapped, bytes_out: ?*u32, _: i32) callconv(win64_cc) i32 {
    if (bytes_out) |b| b.* = if (ov_opt) |ov| @truncate(ov.InternalHigh) else 0;
    return 1;
}
pub fn thunkPeekNamedPipe(
    hPipe: usize,
    _: ?[*]u8,
    _: u32,
    bytes_read: ?*u32,
    total_avail: ?*u32,
    bytes_left: ?*u32,
) callconv(win64_cc) i32 {
    if (bytes_read) |p| p.* = 0;
    var avail: c_int = 0;
    if (os_thunks.unwrapPosixFd(hPipe)) |fd| {
        _ = ioctl(fd, FIONREAD, &avail);
    }
    const avail_u: u32 = if (avail > 0) @intCast(avail) else 0;
    if (total_avail) |p| p.* = avail_u;
    if (bytes_left) |p| p.* = avail_u;
    return 1;
}

pub fn thunkOpenFileMappingA(_: u32, _: i32, _: ?[*:0]const u8) callconv(win64_cc) usize {
    os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
    return 0;
}

pub fn thunkOpenFileMappingW(_: u32, _: i32, _: ?[*:0]const u16) callconv(win64_cc) usize {
    os_thunks.thunkSetLastError(ERROR_FILE_NOT_FOUND);
    return 0;
}

pub fn thunkSetThreadStackGuarantee(stack_size_in_bytes: ?*u32) callconv(win64_cc) i32 {
    if (stack_size_in_bytes) |sz| {
        if (sz.* == 0) sz.* = 65536;
    }
    return 1;
}

pub fn thunkSetDefaultDllDirectories(_: u32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkIsDBCSLeadByteEx(code_page: u32, test_char: u8) callconv(win64_cc) i32 {
    return switch (code_page) {
        932 => if ((test_char >= 0x81 and test_char <= 0x9F) or (test_char >= 0xE0 and test_char <= 0xFC)) 1 else 0, // Shift-JIS
        936, 949, 950 => if (test_char >= 0x81 and test_char <= 0xFE) 1 else 0, // GBK / EUC-KR / Big5
        else => 0,
    };
}

pub fn thunkIsDBCSLeadByte(_: u8) callconv(win64_cc) i32 {
    return 0; // CP_ACP defaults to UTF-8/SBCS
}

pub fn thunkGetCurrentPackageId(_: ?*u32, _: ?[*]u8) callconv(win64_cc) i32 {
    return 15700; // APPMODEL_ERROR_NO_PACKAGE
}

pub fn thunkOpenProcess(_: u32, _: i32, pid: u32) callconv(win64_cc) usize {
    if (pid == @as(u32, @intCast(@max(getpid(), 1)))) return 0x4F00;
    os_thunks.thunkSetLastError(ERROR_ACCESS_DENIED);
    return 0;
}

pub fn thunkOpenThread(_: u32, _: i32, tid: u32) callconv(win64_cc) usize {
    if (os_thunks.openThreadByTid(tid)) |h| return h;
    os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
    return 0;
}

pub fn thunkReadProcessMemory(
    hProc: usize,
    base_addr: ?*const anyopaque,
    out_buf: ?[*]u8,
    n_size: usize,
    bytes_read: ?*usize,
) callconv(win64_cc) i32 {
    const src = base_addr orelse return 0;
    const dst = out_buf orelse return 0;
    if (hProc != INVALID_HANDLE_VALUE and hProc != 0x4F00) return 0;
    const src_bytes: [*]const u8 = @ptrCast(src);
    if (n_size > 0) @memcpy(dst[0..n_size], src_bytes[0..n_size]);
    if (bytes_read) |br| br.* = n_size;
    return 1;
}

pub fn thunkWriteProcessMemory(
    hProc: usize,
    base_addr: ?*anyopaque,
    in_buf: ?[*]const u8,
    n_size: usize,
    bytes_written: ?*usize,
) callconv(win64_cc) i32 {
    const dst = base_addr orelse return 0;
    const src = in_buf orelse return 0;
    if (hProc != INVALID_HANDLE_VALUE and hProc != 0x4F00) return 0;
    const dst_bytes: [*]u8 = @ptrCast(dst);
    if (n_size > 0) @memcpy(dst_bytes[0..n_size], src[0..n_size]);
    if (bytes_written) |bw| bw.* = n_size;
    return 1;
}

pub fn thunkSuspendThread(h_thread: usize) callconv(win64_cc) u32 {
    return os_thunks.suspendThread(h_thread);
}
pub fn thunkResumeThread(h_thread: usize) callconv(win64_cc) u32 {
    return os_thunks.resumeThread(h_thread);
}
pub fn thunkSetThreadAffinityMask(h_thread: usize, mask: usize) callconv(win64_cc) usize {
    const prev = cpu_topology.setThreadAffinityMask(h_thread, mask) orelse {
        os_thunks.thunkSetLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    return prev;
}
pub fn thunkGetThreadContext(h_thread: usize, ctx_opt: ?*seh.Context64) callconv(win64_cc) i32 {
    const ctx = ctx_opt orelse return 0;
    if (h_thread != std.math.maxInt(usize) - 1 and os_thunks.getThreadContext(h_thread, ctx)) {
        return 1;
    }
    const flags = ctx.ContextFlags;
    ctx.* = .{};
    ctx.ContextFlags = flags;
    ctx.Rip = @returnAddress();
    var local_anchor: usize = 0;
    if (h_thread == std.math.maxInt(usize) - 1) {
        ctx.Rsp = @intFromPtr(&local_anchor);
    } else if (os_thunks.getThreadStackTop(h_thread)) |top| {
        ctx.Rsp = if (top > 0x1000) top - 0x1000 else top;
    } else {
        ctx.Rsp = @intFromPtr(&local_anchor);
    }
    return 1;
}

pub fn thunkFindResourceW(_: usize, _: ?*const anyopaque, _: ?*const anyopaque) callconv(win64_cc) usize {
    return 0;
}
pub fn thunkLoadResource(_: usize, _: usize) callconv(win64_cc) usize {
    return 0;
}
pub fn thunkLockResource(_: usize) callconv(win64_cc) ?*anyopaque {
    return null;
}
pub fn thunkSizeofResource(_: usize, _: usize) callconv(win64_cc) u32 {
    return 0;
}
pub fn thunkEnumResourceNamesW(_: usize, _: ?*const anyopaque, _: ?*const anyopaque, _: isize) callconv(win64_cc) i32 {
    return 0;
}
pub fn thunkGetThreadDescription(_: usize, out_desc: ?*?[*:0]u16) callconv(win64_cc) i32 {
    const out = out_desc orelse return E_INVALIDARG;
    const raw = malloc(2) orelse return E_OUTOFMEMORY;
    const p: [*]u16 = @ptrCast(@alignCast(raw));
    p[0] = 0;
    out.* = @ptrCast(p);
    return S_OK;
}

pub fn thunkIsDebuggerPresent() callconv(win64_cc) i32 {
    return 0;
}
pub fn thunkDebugBreak() callconv(win64_cc) void {}
pub fn thunkUnhandledExceptionFilter(_: ?*anyopaque) callconv(win64_cc) i32 {
    return 0; // EXCEPTION_CONTINUE_SEARCH
}
pub fn thunkRtlUnwind(target_frame: ?*anyopaque, target_ip: ?*anyopaque, exc_rec: ?*anyopaque, ret_val: ?*anyopaque) callconv(win64_cc) void {
    seh.thunkRtlUnwind(
        if (target_frame) |p| @intFromPtr(p) else 0,
        if (target_ip) |p| @intFromPtr(p) else 0,
        if (exc_rec) |p| @ptrCast(@alignCast(p)) else null,
        if (ret_val) |p| @intFromPtr(p) else 0,
    );
}

pub fn thunkRtlCaptureStackBackTrace(
    frames_to_skip: u32,
    frames_to_capture: u32,
    backtrace: ?[*]?*anyopaque,
    hash_out: ?*u32,
) callconv(win64_cc) u16 {
    if (hash_out) |h| h.* = 0;
    if (backtrace == null or frames_to_capture == 0) return 0;
    if (frames_to_skip == 0) {
        const ra = @returnAddress();
        backtrace.?[0] = @ptrFromInt(ra);
        if (hash_out) |h| h.* = @truncate(ra);
        return 1;
    }
    return 0;
}

pub fn thunkRtlPcToFileHeader(pc_val: ?*anyopaque, base_out: ?*?*anyopaque) callconv(win64_cc) ?*anyopaque {
    const pc = if (pc_val) |p| @intFromPtr(p) else 0;
    const found: ?*anyopaque = if (loader.findModuleBaseContaining(pc)) |b| @ptrFromInt(b) else null;
    if (base_out) |bo| bo.* = found;
    return found;
}

pub fn thunkInitializeProcThreadAttributeList(_: ?*anyopaque, _: u32, _: u32, size_opt: ?*usize) callconv(win64_cc) i32 {
    const sz = size_opt orelse return 0;
    if (sz.* < 64) {
        sz.* = 64;
        os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
        return 0;
    }
    sz.* = 64;
    return 1;
}
pub fn thunkUpdateProcThreadAttribute(_: ?*anyopaque, _: u32, _: usize, _: ?*anyopaque, _: usize, _: ?*anyopaque, _: ?*usize) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkDeleteProcThreadAttributeList(_: ?*anyopaque) callconv(win64_cc) void {}

// Toolhelp32 Snapshot
const SNAPSHOT_HANDLE_BASE: usize = 0x5800;
var g_snap_seq = std.atomic.Value(u32).init(0);

pub fn thunkCreateToolhelp32Snapshot(_: u32, _: u32) callconv(win64_cc) usize {
    const idx = g_snap_seq.fetchAdd(1, .monotonic) % 64;
    return SNAPSHOT_HANDLE_BASE + idx;
}

pub fn thunkProcess32First(_: usize, pe_opt: ?*ProcessEntry32) callconv(win64_cc) i32 {
    const pe = pe_opt orelse return 0;
    if (pe.dwSize < 32) return 0;
    const sz = pe.dwSize;
    pe.* = .{ .dwSize = sz };
    pe.th32ProcessID = @intCast(@max(getpid(), 1));
    pe.th32ParentProcessID = @intCast(@max(getppid(), 1));
    pe.cntThreads = 1;
    pe.pcPriClassBase = 8;
    const exe = "vodka.exe";
    @memcpy(pe.szExeFile[0..exe.len], exe);
    return 1;
}

pub fn thunkProcess32Next(_: usize, _: ?*ProcessEntry32) callconv(win64_cc) i32 {
    os_thunks.thunkSetLastError(ERROR_NO_MORE_FILES);
    return 0;
}

pub fn thunkThread32First(_: usize, te_opt: ?*ThreadEntry32) callconv(win64_cc) i32 {
    const te = te_opt orelse return 0;
    if (te.dwSize < @sizeOf(ThreadEntry32)) return 0;
    te.* = .{
        .dwSize = @sizeOf(ThreadEntry32),
        .cntUsage = 0,
        .th32ThreadID = os_thunks.thunkGetCurrentThreadId(),
        .th32OwnerProcessID = @intCast(@max(getpid(), 1)),
        .tpBasePri = 8,
        .tpDeltaPri = 0,
        .dwFlags = 0,
    };
    return 1;
}

pub fn thunkThread32Next(_: usize, _: ?*ThreadEntry32) callconv(win64_cc) i32 {
    os_thunks.thunkSetLastError(ERROR_NO_MORE_FILES);
    return 0;
}

pub const ModuleEntry32A = extern struct {
    dwSize: u32 = 0,
    th32ModuleID: u32 = 0,
    th32ProcessID: u32 = 0,
    GlblcntUsage: u32 = 0,
    ProccntUsage: u32 = 0,
    modBaseAddr: ?*u8 = null,
    modBaseSize: u32 = 0,
    _pad0: u32 = 0,
    hModule: usize = 0,
    szModule: [256]u8 = @splat(0),
    szExePath: [260]u8 = @splat(0),
};

pub const ModuleEntry32W = extern struct {
    dwSize: u32 = 0,
    th32ModuleID: u32 = 0,
    th32ProcessID: u32 = 0,
    GlblcntUsage: u32 = 0,
    ProccntUsage: u32 = 0,
    modBaseAddr: ?*u8 = null,
    modBaseSize: u32 = 0,
    _pad0: u32 = 0,
    hModule: usize = 0,
    szModule: [256]u16 = @splat(0),
    szExePath: [260]u16 = @splat(0),
};

pub fn thunkModule32First(_: usize, me_opt: ?*ModuleEntry32A) callconv(win64_cc) i32 {
    const me = me_opt orelse return 0;
    if (me.dwSize < 40) return 0;
    const sz = me.dwSize;
    me.* = .{ .dwSize = sz };
    me.th32ModuleID = 1;
    me.th32ProcessID = @intCast(@max(getpid(), 1));
    me.GlblcntUsage = 0xFFFF;
    me.ProccntUsage = 0xFFFF;
    me.hModule = 0x140000000;
    me.modBaseAddr = @ptrFromInt(0x140000000);
    me.modBaseSize = 0x100000;
    const mod_name = "vodka.exe";
    const mod_path = "C:\\vodka.exe";
    @memcpy(me.szModule[0..mod_name.len], mod_name);
    @memcpy(me.szExePath[0..mod_path.len], mod_path);
    return 1;
}

pub fn thunkModule32Next(_: usize, _: ?*ModuleEntry32A) callconv(win64_cc) i32 {
    os_thunks.thunkSetLastError(ERROR_NO_MORE_FILES);
    return 0;
}

pub fn thunkModule32FirstW(_: usize, me_opt: ?*ModuleEntry32W) callconv(win64_cc) i32 {
    const me = me_opt orelse return 0;
    if (me.dwSize < 40) return 0;
    const sz = me.dwSize;
    me.* = .{ .dwSize = sz };
    me.th32ModuleID = 1;
    me.th32ProcessID = @intCast(@max(getpid(), 1));
    me.GlblcntUsage = 0xFFFF;
    me.ProccntUsage = 0xFFFF;
    me.hModule = 0x140000000;
    me.modBaseAddr = @ptrFromInt(0x140000000);
    me.modBaseSize = 0x100000;
    const mod_name = "vodka.exe";
    const mod_path = "C:\\vodka.exe";
    for (mod_name, 0..) |c, i| me.szModule[i] = c;
    for (mod_path, 0..) |c, i| me.szExePath[i] = c;
    return 1;
}

pub fn thunkModule32NextW(_: usize, _: ?*ModuleEntry32W) callconv(win64_cc) i32 {
    os_thunks.thunkSetLastError(ERROR_NO_MORE_FILES);
    return 0;
}

// VerSetConditionMask & VerifyVersionInfoW (Windows 10.0.19045 Workstation)
pub fn thunkVerSetConditionMask(cond_mask: u64, type_mask: u32, condition: u8) callconv(win64_cc) u64 {
    var mask = cond_mask;
    const cond_bits: u64 = condition & 0x7;
    var bit: u6 = 0;
    while (bit < 8) : (bit += 1) {
        if ((type_mask & (@as(u32, 1) << @intCast(bit))) != 0) {
            const shift: u6 = bit * 3;
            mask = (mask & ~(@as(u64, 0x7) << shift)) | (cond_bits << shift);
        }
    }
    return mask;
}

fn evalVerCond(actual: u32, expected: u32, op: u8) bool {
    return switch (op) {
        1 => actual == expected, // VER_EQUAL
        2 => actual > expected, // VER_GREATER
        3 => actual >= expected, // VER_GREATER_EQUAL
        4 => actual < expected, // VER_LESS
        5 => actual <= expected, // VER_LESS_EQUAL
        else => true,
    };
}

pub fn thunkVerifyVersionInfoW(ver_opt: ?*const OsVersionInfoExW, type_mask: u32, cond_mask: u64) callconv(win64_cc) i32 {
    const v = ver_opt orelse return 0;
    const checks = [_]struct { bit: u6, actual: u32, expected: u32 }{
        .{ .bit = 0, .actual = 0, .expected = v.dwMinorVersion }, // VER_MINORVERSION
        .{ .bit = 1, .actual = 10, .expected = v.dwMajorVersion }, // VER_MAJORVERSION
        .{ .bit = 2, .actual = 19045, .expected = v.dwBuildNumber }, // VER_BUILDNUMBER
        .{ .bit = 3, .actual = 2, .expected = v.dwPlatformId }, // VER_PLATFORMID (NT)
        .{ .bit = 4, .actual = 0, .expected = v.wServicePackMinor }, // VER_SERVICEPACKMINOR
        .{ .bit = 5, .actual = 0, .expected = v.wServicePackMajor }, // VER_SERVICEPACKMAJOR
        .{ .bit = 7, .actual = 1, .expected = v.wProductType }, // VER_PRODUCT_TYPE (WORKSTATION)
    };
    for (checks) |c| {
        if ((type_mask & (@as(u32, 1) << @intCast(c.bit))) != 0) {
            const op: u8 = @truncate((cond_mask >> (c.bit * 3)) & 0x7);
            if (!evalVerCond(c.actual, c.expected, op)) {
                os_thunks.thunkSetLastError(ERROR_OLD_WIN_VERSION);
                return 0;
            }
        }
    }
    return 1;
}

pub fn thunkQueueUserWorkItem(func_opt: ?*const anyopaque, ctx: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    const func_ptr = func_opt orelse return 0;
    const h = os_thunks.thunkCreateThread(
        null,
        0,
        @intFromPtr(func_ptr),
        if (ctx) |p| @intFromPtr(p) else 0,
        0,
        null,
    );
    if (h == 0) return 0;
    _ = os_thunks.thunkCloseHandle(h);
    return 1;
}

pub fn thunkFreeLibraryWhenCallbackReturns(_: ?*anyopaque, _: usize) callconv(win64_cc) void {}

pub fn thunkSetPriorityClass(_: usize, _: u32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkSetHandleCount(num: u32) callconv(win64_cc) u32 {
    return num;
}

pub fn thunkRtlGetVersion(ver_opt: ?*OsVersionInfoW) callconv(win64_cc) i32 {
    const v = ver_opt orelse return @bitCast(@as(u32, 0xC000000D)); // STATUS_INVALID_PARAMETER
    const sz = v.dwOSVersionInfoSize;
    v.dwMajorVersion = 10;
    v.dwMinorVersion = 0;
    v.dwBuildNumber = 19045;
    v.dwPlatformId = 2; // VER_PLATFORM_WIN32_NT
    v.szCSDVersion[0] = 0;
    if (sz >= @sizeOf(OsVersionInfoExW)) {
        const ex: *OsVersionInfoExW = @ptrCast(v);
        ex.wServicePackMajor = 0;
        ex.wServicePackMinor = 0;
        ex.wSuiteMask = 0x0100; // VER_SUITE_SINGLEUSERTS
        ex.wProductType = 1; // VER_NT_WORKSTATION
        ex.wReserved = 0;
    }
    return 0; // STATUS_SUCCESS
}

pub fn thunkRtlVerifyVersionInfo(ver_opt: ?*const OsVersionInfoExW, type_mask: u32, cond_mask: u64) callconv(win64_cc) i32 {
    if (thunkVerifyVersionInfoW(ver_opt, type_mask, cond_mask) != 0) return 0;
    return @bitCast(@as(u32, 0xC0000059)); // STATUS_REVISION_MISMATCH
}

pub fn thunkRtlGetDeviceFamilyInfoEnum(
    uap_info_opt: ?*u64,
    device_family_opt: ?*u32,
    device_form_opt: ?*u32,
) callconv(win64_cc) void {
    if (uap_info_opt) |p| p.* = 0x000A_0000_4A65_0000; // 10.0.19045.0
    if (device_family_opt) |p| p.* = 3; // DEVICEFAMILYINFOENUM_DESKTOP
    if (device_form_opt) |p| p.* = 0; // DEVICEFAMILYDEVICEFORM_UNKNOWN
}

// ============================================================================
// Part 10: Advapi32 (CryptoAPI, ETW Eventing, Dynamic TZ, Tokens/SID, RegCreateKeyW)
// ============================================================================

const CapiHashState = struct {
    alg_id: u32,
    state: union(enum) {
        md5: std.crypto.hash.Md5,
        sha1: std.crypto.hash.Sha1,
        sha256: std.crypto.hash.sha2.Sha256,
        sha384: std.crypto.hash.sha2.Sha384,
        sha512: std.crypto.hash.sha2.Sha512,
    },
};

pub fn thunkCryptAcquireContextW(
    phProv: ?*usize,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: u32,
    _: u32,
) callconv(win64_cc) i32 {
    const out = phProv orelse return 0;
    out.* = 0xCA00_0001;
    return 1;
}

pub fn thunkCryptReleaseContext(_: usize, _: u32) callconv(win64_cc) i32 {
    return 1;
}

pub fn thunkCryptCreateHash(_: usize, alg_id: u32, _: usize, _: u32, phHash: ?*usize) callconv(win64_cc) i32 {
    const out = phHash orelse return 0;
    const h = std.heap.c_allocator.create(CapiHashState) catch return 0;
    h.* = .{
        .alg_id = alg_id,
        .state = switch (alg_id) {
            0x8003 => .{ .md5 = std.crypto.hash.Md5.init(.{}) },
            0x8004 => .{ .sha1 = std.crypto.hash.Sha1.init(.{}) },
            0x800D => .{ .sha384 = std.crypto.hash.sha2.Sha384.init(.{}) },
            0x800E => .{ .sha512 = std.crypto.hash.sha2.Sha512.init(.{}) },
            else => .{ .sha256 = std.crypto.hash.sha2.Sha256.init(.{}) },
        },
    };
    out.* = @intFromPtr(h);
    return 1;
}

pub fn thunkCryptHashData(hHash: usize, pbData: ?[*]const u8, dwDataLen: u32, _: u32) callconv(win64_cc) i32 {
    if (hHash == 0) return 0;
    if (dwDataLen == 0) return 1;
    const data = (pbData orelse return 0)[0..dwDataLen];
    const h: *CapiHashState = @ptrFromInt(hHash);
    switch (h.state) {
        .md5 => |*s| s.update(data),
        .sha1 => |*s| s.update(data),
        .sha256 => |*s| s.update(data),
        .sha384 => |*s| s.update(data),
        .sha512 => |*s| s.update(data),
    }
    return 1;
}

pub fn thunkCryptGetHashParam(
    hHash: usize,
    dwParam: u32,
    pbData: ?[*]u8,
    pdwDataLen: ?*u32,
    _: u32,
) callconv(win64_cc) i32 {
    if (hHash == 0) return 0;
    const plen = pdwDataLen orelse return 0;
    const h: *CapiHashState = @ptrFromInt(hHash);

    const digest_size: u32 = switch (h.state) {
        .md5 => 16,
        .sha1 => 20,
        .sha256 => 32,
        .sha384 => 48,
        .sha512 => 64,
    };

    switch (dwParam) {
        1 => { // HP_ALGID
            const cap = plen.*;
            plen.* = 4;
            if (pbData) |dst| {
                if (cap < 4) return 0;
                std.mem.writeInt(u32, dst[0..4], h.alg_id, .little);
            }
            return 1;
        },
        4 => { // HP_HASHSIZE
            const cap = plen.*;
            plen.* = 4;
            if (pbData) |dst| {
                if (cap < 4) return 0;
                std.mem.writeInt(u32, dst[0..4], digest_size, .little);
            }
            return 1;
        },
        2 => { // HP_HASHVAL
            const cap = plen.*;
            plen.* = digest_size;
            const dst = pbData orelse return 1;
            if (cap < digest_size) return 0;
            switch (h.state) {
                .md5 => |s| {
                    var copy = s;
                    var out: [16]u8 = undefined;
                    copy.final(&out);
                    @memcpy(dst[0..16], &out);
                },
                .sha1 => |s| {
                    var copy = s;
                    var out: [20]u8 = undefined;
                    copy.final(&out);
                    @memcpy(dst[0..20], &out);
                },
                .sha256 => |s| {
                    var copy = s;
                    var out: [32]u8 = undefined;
                    copy.final(&out);
                    @memcpy(dst[0..32], &out);
                },
                .sha384 => |s| {
                    var copy = s;
                    var out: [48]u8 = undefined;
                    copy.final(&out);
                    @memcpy(dst[0..48], &out);
                },
                .sha512 => |s| {
                    var copy = s;
                    var out: [64]u8 = undefined;
                    copy.final(&out);
                    @memcpy(dst[0..64], &out);
                },
            }
            return 1;
        },
        else => return 0,
    }
}

pub fn thunkCryptDestroyHash(hHash: usize) callconv(win64_cc) i32 {
    if (hHash != 0) {
        const h: *CapiHashState = @ptrFromInt(hHash);
        std.heap.c_allocator.destroy(h);
    }
    return 1;
}

pub fn thunkEnumDynamicTimeZoneInformation(dwIndex: u32, dtzi_opt: ?*DynamicTimeZoneInformation) callconv(win64_cc) u32 {
    if (dwIndex > 0) return ERROR_NO_MORE_ITEMS;
    const dtzi = dtzi_opt orelse return ERROR_INVALID_PARAMETER;
    _ = thunkGetDynamicTimeZoneInformation(dtzi);
    return ERROR_SUCCESS;
}

pub fn thunkGetDynamicTimeZoneInformationEffectiveYears(
    _: ?*const DynamicTimeZoneInformation,
    first_year: ?*u32,
    last_year: ?*u32,
) callconv(win64_cc) u32 {
    if (first_year) |fy| fy.* = 1601;
    if (last_year) |ly| ly.* = 9999;
    return ERROR_SUCCESS;
}

pub fn thunkEnumerateTraceGuidsEx(_: u32, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, ret_len: ?*u32) callconv(win64_cc) u32 {
    if (ret_len) |rl| rl.* = 0;
    return ERROR_SUCCESS;
}

threadlocal var tl_activity_id: [16]u8 = @splat(0);

pub fn thunkEventActivityIdControl(ctrl_code: u32, activity_id: ?*[16]u8) callconv(win64_cc) u32 {
    const aid = activity_id orelse return ERROR_INVALID_PARAMETER;
    switch (ctrl_code) {
        1 => aid.* = tl_activity_id, // GET_ID
        2 => tl_activity_id = aid.*, // SET_ID
        3 => { // CREATE_ID
            var g: desktop_thunks.Guid = undefined;
            _ = desktop_thunks.thunkCoCreateGuid(&g);
            @memcpy(aid, std.mem.asBytes(&g));
        },
        4 => { // GET_SET_ID
            const prev = tl_activity_id;
            tl_activity_id = aid.*;
            aid.* = prev;
        },
        5 => { // CREATE_SET_ID
            const prev = tl_activity_id;
            var g: desktop_thunks.Guid = undefined;
            _ = desktop_thunks.thunkCoCreateGuid(&g);
            @memcpy(&tl_activity_id, std.mem.asBytes(&g));
            aid.* = prev;
        },
        else => {},
    }
    return ERROR_SUCCESS;
}

var g_etw_seq = std.atomic.Value(u64).init(1);

pub fn thunkEventRegister(_: ?*const anyopaque, _: ?*anyopaque, _: ?*anyopaque, reg_h: ?*u64) callconv(win64_cc) u32 {
    if (reg_h) |rh| rh.* = 0xE700_0000 | g_etw_seq.fetchAdd(1, .monotonic);
    return ERROR_SUCCESS;
}
pub fn thunkEventUnregister(_: u64) callconv(win64_cc) u32 {
    return ERROR_SUCCESS;
}
pub fn thunkEventSetInformation(_: u64, _: u32, _: ?*anyopaque, _: u32) callconv(win64_cc) u32 {
    return ERROR_SUCCESS;
}
pub fn thunkEventWrite(_: u64, _: ?*const anyopaque, _: u32, _: ?*const anyopaque) callconv(win64_cc) u32 {
    return ERROR_SUCCESS;
}
pub fn thunkEventWriteEx(_: u64, _: ?*const anyopaque, _: u64, _: u32, _: ?*const anyopaque, _: ?*const anyopaque, _: u32, _: ?*const anyopaque) callconv(win64_cc) u32 {
    return ERROR_SUCCESS;
}
pub fn thunkEventWriteString(_: u64, _: u8, _: u64, _: ?[*:0]const u16) callconv(win64_cc) u32 {
    return ERROR_SUCCESS;
}
pub fn thunkEventWriteTransfer(_: u64, _: ?*const anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, _: u32, _: ?*const anyopaque) callconv(win64_cc) u32 {
    return ERROR_SUCCESS;
}

const WinSid2 = extern struct {
    Revision: u8 = 1,
    SubAuthorityCount: u8 = 2,
    IdentifierAuthority: [6]u8 = .{ 0, 0, 0, 0, 0, 5 }, // SECURITY_NT_AUTHORITY
    SubAuthority: [2]u32 = .{ 21, 1000 },
};

const TokenUserLayout = extern struct {
    Sid: ?*anyopaque,
    Attributes: u32,
    _pad: u32,
    InlineSid: WinSid2,
};

pub fn thunkOpenProcessToken(_: usize, _: u32, out_tok: ?*usize) callconv(win64_cc) i32 {
    const out = out_tok orelse return 0;
    out.* = 0x4F20;
    return 1;
}

pub fn thunkGetTokenInformation(
    _: usize,
    info_class: u32,
    info_buf: ?*anyopaque,
    buf_len: u32,
    ret_len: ?*u32,
) callconv(win64_cc) i32 {
    const rl = ret_len orelse return 0;
    switch (info_class) {
        1 => { // TokenUser
            rl.* = @sizeOf(TokenUserLayout);
            if (info_buf == null or buf_len < @sizeOf(TokenUserLayout)) {
                os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
                return 0;
            }
            const bytes: [*]u8 = @ptrCast(info_buf.?);
            var layout = TokenUserLayout{
                .Sid = @ptrCast(bytes + @offsetOf(TokenUserLayout, "InlineSid")),
                .Attributes = 0,
                ._pad = 0,
                .InlineSid = .{},
            };
            @memcpy(bytes[0..@sizeOf(TokenUserLayout)], std.mem.asBytes(&layout));
            return 1;
        },
        18 => { // TokenElevationType
            rl.* = 4;
            if (info_buf == null or buf_len < 4) {
                os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
                return 0;
            }
            const bytes: [*]u8 = @ptrCast(info_buf.?);
            std.mem.writeInt(u32, bytes[0..4], 1, .little); // TokenElevationTypeDefault
            return 1;
        },
        20, 29 => { // TokenElevation / TokenIsAppContainer
            rl.* = 4;
            if (info_buf == null or buf_len < 4) {
                os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
                return 0;
            }
            const bytes: [*]u8 = @ptrCast(info_buf.?);
            std.mem.writeInt(u32, bytes[0..4], 0, .little);
            return 1;
        },
        25 => { // TokenIntegrityLevel (TOKEN_MANDATORY_LABEL: Medium Integrity 0x2000)
            rl.* = @sizeOf(TokenUserLayout);
            if (info_buf == null or buf_len < @sizeOf(TokenUserLayout)) {
                os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
                return 0;
            }
            const bytes: [*]u8 = @ptrCast(info_buf.?);
            var layout = TokenUserLayout{
                .Sid = @ptrCast(bytes + @offsetOf(TokenUserLayout, "InlineSid")),
                .Attributes = 0x00000060, // SE_GROUP_INTEGRITY | SE_GROUP_INTEGRITY_ENABLED
                ._pad = 0,
                .InlineSid = .{
                    .Revision = 1,
                    .SubAuthorityCount = 1,
                    .IdentifierAuthority = .{ 0, 0, 0, 0, 0, 16 }, // SECURITY_MANDATORY_LABEL_AUTHORITY
                    .SubAuthority = .{ 0x2000, 0 }, // SECURITY_MANDATORY_MEDIUM_RID
                },
            };
            @memcpy(bytes[0..@sizeOf(TokenUserLayout)], std.mem.asBytes(&layout));
            return 1;
        },
        4, 5 => { // TokenOwner / TokenPrimaryGroup
            rl.* = @sizeOf(TokenUserLayout);
            if (info_buf == null or buf_len < @sizeOf(TokenUserLayout)) {
                os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
                return 0;
            }
            const bytes: [*]u8 = @ptrCast(info_buf.?);
            var layout = TokenUserLayout{
                .Sid = @ptrCast(bytes + @offsetOf(TokenUserLayout, "InlineSid")),
                .Attributes = 0,
                ._pad = 0,
                .InlineSid = .{},
            };
            @memcpy(bytes[0..@sizeOf(TokenUserLayout)], std.mem.asBytes(&layout));
            return 1;
        },
        else => {
            rl.* = 4;
            if (info_buf != null and buf_len >= 4) {
                const bytes: [*]u8 = @ptrCast(info_buf.?);
                std.mem.writeInt(u32, bytes[0..4], 0, .little);
                return 1;
            }
            os_thunks.thunkSetLastError(ERROR_INSUFFICIENT_BUFFER);
            return 0;
        },
    }
}

pub fn thunkGetSidSubAuthority(pSid: ?*anyopaque, nSubAuth: u32) callconv(win64_cc) ?*u32 {
    const base: [*]u8 = @ptrCast(pSid orelse return null);
    const ptr: [*]u32 = @ptrCast(@alignCast(base + 8));
    return &ptr[nSubAuth];
}

pub fn thunkRegCreateKeyW(hKey: usize, subkey_w: ?[*:0]const u16, out_key: ?*usize) callconv(win64_cc) i32 {
    return reg_thunks.thunkRegCreateKeyExW(hKey, subkey_w, 0, null, 0, 0xF003F, null, out_key, null);
}

// ============================================================================
// Part 11: WinRT (Ro* & HSTRING)
// ============================================================================

const HSTRING_FLAG_REFERENCE: u32 = 0x1;
var g_empty_wstr = [_:0]u16{};

pub fn thunkRoInitialize(_: u32) callconv(win64_cc) i32 {
    return S_OK;
}
pub fn thunkRoUninitialize() callconv(win64_cc) void {}
fn hstringToUtf8Buf(hs_opt: ?*anyopaque, out: []u8) []const u8 {
    const hs = hs_opt orelse return "<null>";
    const hdr: *const HStringHeader = @ptrCast(@alignCast(hs));
    const ptr = hdr.buffer orelse return "<empty>";
    const n = @min(@as(usize, hdr.length), out.len);
    for (0..n) |i| {
        out[i] = if (ptr[i] < 128) @intCast(ptr[i]) else '?';
    }
    return out[0..n];
}

const WinRtColor = extern struct {
    a: u8,
    r: u8,
    g: u8,
    b: u8,
};

const WinRtObject = extern struct {
    vtbl: *const anyopaque,
};

fn winrtAddRef(_: *anyopaque) callconv(win64_cc) u32 {
    return 2;
}
fn winrtRelease(_: *anyopaque) callconv(win64_cc) u32 {
    return 1;
}
fn winrtGetIids(_: *anyopaque, count: ?*u32, iids: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (count) |c| c.* = 0;
    if (iids) |p| p.* = null;
    return S_OK;
}
fn winrtGetRuntimeClassName(_: *anyopaque, out_name: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (out_name) |p| p.* = null;
    return S_OK;
}
fn winrtGetTrustLevel(_: *anyopaque, out_level: ?*i32) callconv(win64_cc) i32 {
    if (out_level) |p| p.* = 0;
    return S_OK;
}

// Windows.System.DispatcherQueue -> IDispatcherQueueStatics
const DispatcherQueueStaticsVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const desktop_thunks.Guid, ?*?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetIids: *const fn (*anyopaque, ?*u32, ?*?*anyopaque) callconv(win64_cc) i32,
    GetRuntimeClassName: *const fn (*anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    GetTrustLevel: *const fn (*anyopaque, ?*i32) callconv(win64_cc) i32,
    GetForCurrentThread: *const fn (*anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
};

fn dqStaticsQI(self: *anyopaque, _: ?*const desktop_thunks.Guid, out_obj: ?*?*anyopaque) callconv(win64_cc) i32 {
    const out = out_obj orelse return E_INVALIDARG;
    out.* = self;
    return S_OK;
}
fn dqStaticsGetForCurrentThread(_: *anyopaque, out_dq: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (out_dq) |p| p.* = null;
    return S_OK;
}

const g_dq_statics_vtbl = DispatcherQueueStaticsVtbl{
    .QueryInterface = &dqStaticsQI,
    .AddRef = &winrtAddRef,
    .Release = &winrtRelease,
    .GetIids = &winrtGetIids,
    .GetRuntimeClassName = &winrtGetRuntimeClassName,
    .GetTrustLevel = &winrtGetTrustLevel,
    .GetForCurrentThread = &dqStaticsGetForCurrentThread,
};
var g_dq_statics_obj = WinRtObject{ .vtbl = &g_dq_statics_vtbl };

// Windows.UI.ViewManagement.UISettings -> IUISettings3 / IActivationFactory
const UISettings3Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const desktop_thunks.Guid, ?*?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetIids: *const fn (*anyopaque, ?*u32, ?*?*anyopaque) callconv(win64_cc) i32,
    GetRuntimeClassName: *const fn (*anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    GetTrustLevel: *const fn (*anyopaque, ?*i32) callconv(win64_cc) i32,
    GetColorValue: *const fn (*anyopaque, i32, ?*WinRtColor) callconv(win64_cc) i32,
    add_ColorValuesChanged: *const fn (*anyopaque, ?*anyopaque, ?*i64) callconv(win64_cc) i32,
    remove_ColorValuesChanged: *const fn (*anyopaque, i64) callconv(win64_cc) i32,
};

const UISettings2Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const desktop_thunks.Guid, ?*?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetIids: *const fn (*anyopaque, ?*u32, ?*?*anyopaque) callconv(win64_cc) i32,
    GetRuntimeClassName: *const fn (*anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    GetTrustLevel: *const fn (*anyopaque, ?*i32) callconv(win64_cc) i32,
    get_TextScaleFactor: *const fn (*anyopaque, ?*f64) callconv(win64_cc) i32,
    add_TextScaleFactorChanged: *const fn (*anyopaque, ?*anyopaque, ?*i64) callconv(win64_cc) i32,
    remove_TextScaleFactorChanged: *const fn (*anyopaque, i64) callconv(win64_cc) i32,
};

const UISettings4Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const desktop_thunks.Guid, ?*?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetIids: *const fn (*anyopaque, ?*u32, ?*?*anyopaque) callconv(win64_cc) i32,
    GetRuntimeClassName: *const fn (*anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    GetTrustLevel: *const fn (*anyopaque, ?*i32) callconv(win64_cc) i32,
    get_AdvancedEffectsEnabled: *const fn (*anyopaque, ?*u8) callconv(win64_cc) i32,
    add_AdvancedEffectsEnabledChanged: *const fn (*anyopaque, ?*anyopaque, ?*i64) callconv(win64_cc) i32,
    remove_AdvancedEffectsEnabledChanged: *const fn (*anyopaque, i64) callconv(win64_cc) i32,
};

fn uiSettingsGetTextScaleFactor(_: *anyopaque, out_scale: ?*f64) callconv(win64_cc) i32 {
    if (out_scale) |s| s.* = 1.0;
    return S_OK;
}
fn uiSettingsGetAdvancedEffects(_: *anyopaque, out_en: ?*u8) callconv(win64_cc) i32 {
    if (out_en) |e| e.* = 1;
    return S_OK;
}

const g_uisettings2_vtbl = UISettings2Vtbl{
    .QueryInterface = &uiSettingsQI,
    .AddRef = &winrtAddRef,
    .Release = &winrtRelease,
    .GetIids = &winrtGetIids,
    .GetRuntimeClassName = &winrtGetRuntimeClassName,
    .GetTrustLevel = &winrtGetTrustLevel,
    .get_TextScaleFactor = &uiSettingsGetTextScaleFactor,
    .add_TextScaleFactorChanged = &uiSettingsAddColorChanged,
    .remove_TextScaleFactorChanged = &uiSettingsRemoveColorChanged,
};
var g_uisettings2_obj = WinRtObject{ .vtbl = &g_uisettings2_vtbl };

const g_uisettings4_vtbl = UISettings4Vtbl{
    .QueryInterface = &uiSettingsQI,
    .AddRef = &winrtAddRef,
    .Release = &winrtRelease,
    .GetIids = &winrtGetIids,
    .GetRuntimeClassName = &winrtGetRuntimeClassName,
    .GetTrustLevel = &winrtGetTrustLevel,
    .get_AdvancedEffectsEnabled = &uiSettingsGetAdvancedEffects,
    .add_AdvancedEffectsEnabledChanged = &uiSettingsAddColorChanged,
    .remove_AdvancedEffectsEnabledChanged = &uiSettingsRemoveColorChanged,
};
var g_uisettings4_obj = WinRtObject{ .vtbl = &g_uisettings4_vtbl };

fn uiSettingsQI(self: *anyopaque, riid_opt: ?*const desktop_thunks.Guid, out_obj: ?*?*anyopaque) callconv(win64_cc) i32 {
    const out = out_obj orelse return E_INVALIDARG;
    if (riid_opt) |riid| {
        if (riid.data1 == 0xBAD82401) {
            out.* = &g_uisettings2_obj;
            return S_OK;
        }
        if (riid.data1 == 0x03021BE4) {
            out.* = &g_uisettings3_obj;
            return S_OK;
        }
        if (riid.data1 == 0x52BB3002) {
            out.* = &g_uisettings4_obj;
            return S_OK;
        }
    }
    out.* = self;
    return S_OK;
}
fn uiSettingsGetColorValue(_: *anyopaque, desired: i32, out_color: ?*WinRtColor) callconv(win64_cc) i32 {
    const c = out_color orelse return E_INVALIDARG;
    c.* = switch (desired) {
        0 => .{ .a = 255, .r = 32, .g = 32, .b = 32 }, // Background (dark)
        1 => .{ .a = 255, .r = 255, .g = 255, .b = 255 }, // Foreground
        5 => .{ .a = 255, .r = 0, .g = 120, .b = 215 }, // Accent
        else => .{ .a = 255, .r = 64, .g = 156, .b = 255 },
    };
    return S_OK;
}
fn uiSettingsAddColorChanged(_: *anyopaque, _: ?*anyopaque, token: ?*i64) callconv(win64_cc) i32 {
    if (token) |t| t.* = 1;
    return S_OK;
}
fn uiSettingsRemoveColorChanged(_: *anyopaque, _: i64) callconv(win64_cc) i32 {
    return S_OK;
}

const g_uisettings3_vtbl = UISettings3Vtbl{
    .QueryInterface = &uiSettingsQI,
    .AddRef = &winrtAddRef,
    .Release = &winrtRelease,
    .GetIids = &winrtGetIids,
    .GetRuntimeClassName = &winrtGetRuntimeClassName,
    .GetTrustLevel = &winrtGetTrustLevel,
    .GetColorValue = &uiSettingsGetColorValue,
    .add_ColorValuesChanged = &uiSettingsAddColorChanged,
    .remove_ColorValuesChanged = &uiSettingsRemoveColorChanged,
};
var g_uisettings3_obj = WinRtObject{ .vtbl = &g_uisettings3_vtbl };

const ActivationFactoryVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const desktop_thunks.Guid, ?*?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetIids: *const fn (*anyopaque, ?*u32, ?*?*anyopaque) callconv(win64_cc) i32,
    GetRuntimeClassName: *const fn (*anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    GetTrustLevel: *const fn (*anyopaque, ?*i32) callconv(win64_cc) i32,
    ActivateInstance: *const fn (*anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
};

fn uiSettingsFactoryQI(self: *anyopaque, _: ?*const desktop_thunks.Guid, out_obj: ?*?*anyopaque) callconv(win64_cc) i32 {
    const out = out_obj orelse return E_INVALIDARG;
    out.* = self;
    return S_OK;
}
fn uiSettingsFactoryActivate(_: *anyopaque, out_inst: ?*?*anyopaque) callconv(win64_cc) i32 {
    const out = out_inst orelse return E_INVALIDARG;
    out.* = &g_uisettings3_obj;
    return S_OK;
}

const g_uisettings_factory_vtbl = ActivationFactoryVtbl{
    .QueryInterface = &uiSettingsFactoryQI,
    .AddRef = &winrtAddRef,
    .Release = &winrtRelease,
    .GetIids = &winrtGetIids,
    .GetRuntimeClassName = &winrtGetRuntimeClassName,
    .GetTrustLevel = &winrtGetTrustLevel,
    .ActivateInstance = &uiSettingsFactoryActivate,
};
var g_uisettings_factory_obj = WinRtObject{ .vtbl = &g_uisettings_factory_vtbl };

// Windows.UI.ViewManagement.AccessibilitySettings -> IAccessibilitySettings
const AccessibilitySettingsVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const desktop_thunks.Guid, ?*?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
    GetIids: *const fn (*anyopaque, ?*u32, ?*?*anyopaque) callconv(win64_cc) i32,
    GetRuntimeClassName: *const fn (*anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    GetTrustLevel: *const fn (*anyopaque, ?*i32) callconv(win64_cc) i32,
    get_HighContrast: *const fn (*anyopaque, ?*u8) callconv(win64_cc) i32,
    get_HighContrastScheme: *const fn (*anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    add_HighContrastChanged: *const fn (*anyopaque, ?*anyopaque, ?*i64) callconv(win64_cc) i32,
    remove_HighContrastChanged: *const fn (*anyopaque, i64) callconv(win64_cc) i32,
};

fn accSettingsQI(self: *anyopaque, _: ?*const desktop_thunks.Guid, out_obj: ?*?*anyopaque) callconv(win64_cc) i32 {
    const out = out_obj orelse return E_INVALIDARG;
    out.* = self;
    return S_OK;
}
fn accGetHighContrast(_: *anyopaque, out_hc: ?*u8) callconv(win64_cc) i32 {
    if (out_hc) |p| p.* = 0;
    return S_OK;
}
fn accGetHighContrastScheme(_: *anyopaque, out_scheme: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (out_scheme) |p| p.* = null;
    return S_OK;
}

const g_acc_settings_vtbl = AccessibilitySettingsVtbl{
    .QueryInterface = &accSettingsQI,
    .AddRef = &winrtAddRef,
    .Release = &winrtRelease,
    .GetIids = &winrtGetIids,
    .GetRuntimeClassName = &winrtGetRuntimeClassName,
    .GetTrustLevel = &winrtGetTrustLevel,
    .get_HighContrast = &accGetHighContrast,
    .get_HighContrastScheme = &accGetHighContrastScheme,
    .add_HighContrastChanged = &uiSettingsAddColorChanged,
    .remove_HighContrastChanged = &uiSettingsRemoveColorChanged,
};
var g_acc_settings_obj = WinRtObject{ .vtbl = &g_acc_settings_vtbl };

fn accFactoryActivate(_: *anyopaque, out_inst: ?*?*anyopaque) callconv(win64_cc) i32 {
    const out = out_inst orelse return E_INVALIDARG;
    out.* = &g_acc_settings_obj;
    return S_OK;
}
const g_acc_factory_vtbl = ActivationFactoryVtbl{
    .QueryInterface = &uiSettingsFactoryQI,
    .AddRef = &winrtAddRef,
    .Release = &winrtRelease,
    .GetIids = &winrtGetIids,
    .GetRuntimeClassName = &winrtGetRuntimeClassName,
    .GetTrustLevel = &winrtGetTrustLevel,
    .ActivateInstance = &accFactoryActivate,
};
var g_acc_factory_obj = WinRtObject{ .vtbl = &g_acc_factory_vtbl };

pub fn thunkRoActivateInstance(cls_id: ?*anyopaque, instance: ?*?*anyopaque) callconv(win64_cc) i32 {
    var b: [256]u8 = undefined;
    const name = hstringToUtf8Buf(cls_id, &b);
    if (std.c.getenv("VODKA_TRACE_THUNK") != null) {
        std.debug.print("vodka-winrt: RoActivateInstance(\"{s}\")\n", .{name});
    }
    if (std.mem.eql(u8, name, "Windows.UI.ViewManagement.UISettings")) {
        if (instance) |p| p.* = &g_uisettings3_obj;
        return S_OK;
    }
    if (std.mem.eql(u8, name, "Windows.UI.ViewManagement.AccessibilitySettings")) {
        if (instance) |p| p.* = &g_acc_settings_obj;
        return S_OK;
    }
    if (instance) |p| p.* = null;
    return REGDB_E_CLASSNOTREG;
}
pub fn thunkRoGetActivationFactory(cls_id: ?*anyopaque, riid: ?*const anyopaque, factory: ?*?*anyopaque) callconv(win64_cc) i32 {
    var b: [256]u8 = undefined;
    const name = hstringToUtf8Buf(cls_id, &b);
    if (std.c.getenv("VODKA_TRACE_THUNK") != null) {
        const g: u32 = if (riid) |p| @as(*const u32, @ptrCast(@alignCast(p))).* else 0;
        std.debug.print("vodka-winrt: RoGetActivationFactory(\"{s}\", riid.d1=0x{x:0>8})\n", .{ name, g });
    }
    if (std.mem.eql(u8, name, "Windows.System.DispatcherQueue")) {
        if (factory) |p| p.* = &g_dq_statics_obj;
        return S_OK;
    }
    if (std.mem.eql(u8, name, "Windows.UI.ViewManagement.UISettings")) {
        if (factory) |p| p.* = &g_uisettings_factory_obj;
        return S_OK;
    }
    if (std.mem.eql(u8, name, "Windows.UI.ViewManagement.AccessibilitySettings")) {
        if (factory) |p| p.* = &g_acc_factory_obj;
        return S_OK;
    }
    if (factory) |p| p.* = null;
    return REGDB_E_CLASSNOTREG;
}
pub fn thunkRoGetBufferMarshaler(marshaler: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (marshaler) |p| p.* = null;
    return E_NOINTERFACE;
}
pub fn thunkGetRestrictedErrorInfo(out_err: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (out_err) |p| p.* = null;
    return S_FALSE;
}
pub fn thunkRoSetErrorReportingFlags(_: u32) callconv(win64_cc) i32 {
    return S_OK;
}
pub fn thunkRoOriginateLanguageException(_: i32, _: ?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return 0;
}

pub fn thunkWindowsCreateString(src: ?[*]const u16, length: u32, out_str: ?*?*anyopaque) callconv(win64_cc) i32 {
    const out = out_str orelse return E_INVALIDARG;
    if (length == 0) {
        out.* = null;
        return S_OK;
    }
    const total_bytes = @sizeOf(HStringHeader) + (@as(usize, length) + 1) * @sizeOf(u16);
    const raw = malloc(total_bytes) orelse return E_OUTOFMEMORY;
    const hdr: *HStringHeader = @ptrCast(@alignCast(raw));
    const buf_ptr: [*]u16 = @ptrCast(@alignCast(@as([*]u8, @ptrCast(raw)) + @sizeOf(HStringHeader)));
    if (src) |s| {
        @memcpy(buf_ptr[0..length], s[0..length]);
    } else {
        @memset(buf_ptr[0..length], 0);
    }
    buf_ptr[length] = 0;

    hdr.* = .{
        .flags = 0,
        .length = length,
        .ref_count = 1,
        .buffer = @ptrCast(buf_ptr),
    };
    out.* = @ptrCast(hdr);
    return S_OK;
}

pub fn thunkWindowsCreateStringReference(
    src: ?[*]const u16,
    length: u32,
    header_opt: ?*HStringHeader,
    out_str: ?*?*anyopaque,
) callconv(win64_cc) i32 {
    const hdr = header_opt orelse return E_INVALIDARG;
    const out = out_str orelse return E_INVALIDARG;
    if (length == 0) {
        hdr.* = .{ .flags = HSTRING_FLAG_REFERENCE, .length = 0, .ref_count = 1, .buffer = &g_empty_wstr };
        out.* = null;
        return S_OK;
    }
    const s = src orelse return E_POINTER;
    hdr.* = .{
        .flags = HSTRING_FLAG_REFERENCE,
        .length = length,
        .ref_count = 1,
        .buffer = @ptrCast(s),
    };
    out.* = @ptrCast(hdr);
    return S_OK;
}

pub fn thunkWindowsDeleteString(str: ?*anyopaque) callconv(win64_cc) i32 {
    const p = str orelse return S_OK;
    const hdr: *HStringHeader = @ptrCast(@alignCast(p));
    if ((hdr.flags & HSTRING_FLAG_REFERENCE) != 0) return S_OK;
    const rc_atomic: *std.atomic.Value(u32) = @ptrCast(&hdr.ref_count);
    if (rc_atomic.fetchSub(1, .acq_rel) == 1) {
        free(p);
    }
    return S_OK;
}

pub fn thunkWindowsDuplicateString(str: ?*anyopaque, out_str: ?*?*anyopaque) callconv(win64_cc) i32 {
    const out = out_str orelse return E_INVALIDARG;
    const p = str orelse {
        out.* = null;
        return S_OK;
    };
    const hdr: *HStringHeader = @ptrCast(@alignCast(p));
    if ((hdr.flags & HSTRING_FLAG_REFERENCE) != 0) {
        return thunkWindowsCreateString(@ptrCast(hdr.buffer), hdr.length, out_str);
    }
    const rc_atomic: *std.atomic.Value(u32) = @ptrCast(&hdr.ref_count);
    _ = rc_atomic.fetchAdd(1, .monotonic);
    out.* = p;
    return S_OK;
}

pub fn thunkWindowsGetStringRawBuffer(str: ?*anyopaque, length_out: ?*u32) callconv(win64_cc) [*:0]const u16 {
    const p = str orelse {
        if (length_out) |l| l.* = 0;
        return &g_empty_wstr;
    };
    const hdr: *const HStringHeader = @ptrCast(@alignCast(p));
    if (length_out) |l| l.* = hdr.length;
    return hdr.buffer orelse &g_empty_wstr;
}

pub fn thunkWindowsCompareStringOrdinal(s1: ?*anyopaque, s2: ?*anyopaque, res_out: ?*i32) callconv(win64_cc) i32 {
    const res = res_out orelse return E_INVALIDARG;
    var len1: u32 = 0;
    var len2: u32 = 0;
    const b1 = thunkWindowsGetStringRawBuffer(s1, &len1);
    const b2 = thunkWindowsGetStringRawBuffer(s2, &len2);
    const min_len = @min(len1, len2);
    for (0..min_len) |i| {
        if (b1[i] < b2[i]) {
            res.* = -1;
            return S_OK;
        }
        if (b1[i] > b2[i]) {
            res.* = 1;
            return S_OK;
        }
    }
    res.* = if (len1 < len2) -1 else if (len1 > len2) 1 else 0;
    return S_OK;
}

// ============================================================================
// Part 12: CRT & VC++ Runtime
// ============================================================================

pub fn thunkCallNewH(_: usize) callconv(win64_cc) c_int {
    return 0;
}

pub fn thunkInitializeOnExitTable(table_opt: ?*OnExitTable) callconv(win64_cc) c_int {
    const t = table_opt orelse return -1;
    t.* = .{ ._first = null, ._last = null, ._end = null };
    return 0;
}

pub fn thunkRegisterOnExitFunction(table_opt: ?*OnExitTable, func: ?OnExitFn) callconv(win64_cc) c_int {
    const t = table_opt orelse return -1;
    const f = func orelse return 0;

    const first_addr = if (t._first) |p| @intFromPtr(p) else 0;
    const last_addr = if (t._last) |p| @intFromPtr(p) else 0;
    const end_addr = if (t._end) |p| @intFromPtr(p) else 0;
    const count = if (last_addr >= first_addr) (last_addr - first_addr) / @sizeOf(?OnExitFn) else 0;
    const cap = if (end_addr >= first_addr) (end_addr - first_addr) / @sizeOf(?OnExitFn) else 0;

    if (count >= cap) {
        const new_cap = if (cap == 0) 32 else cap * 2;
        const raw = realloc(@ptrCast(t._first), new_cap * @sizeOf(?OnExitFn)) orelse return -1;
        const arr: [*]?OnExitFn = @ptrCast(@alignCast(raw));
        t._first = arr;
        t._last = arr + count;
        t._end = arr + new_cap;
    }
    t._first.?[count] = f;
    t._last = t._first.? + count + 1;
    return 0;
}

pub fn thunkExecuteOnExitTable(table_opt: ?*OnExitTable) callconv(win64_cc) c_int {
    const t = table_opt orelse return 0;
    const first = t._first orelse return 0;
    const first_addr = @intFromPtr(first);
    const last_addr = if (t._last) |p| @intFromPtr(p) else first_addr;
    if (last_addr > first_addr) {
        var idx = (last_addr - first_addr) / @sizeOf(?OnExitFn);
        while (idx > 0) {
            idx -= 1;
            if (first[idx]) |fn_ptr| _ = fn_ptr();
        }
    }
    free(@ptrCast(first));
    t.* = .{ ._first = null, ._last = null, ._end = null };
    return 0;
}

pub fn thunkInvalidParameterNoInfo() callconv(win64_cc) void {}
pub fn thunkInvalidParameterNoInfoNoReturn() callconv(win64_cc) noreturn {
    if (std.c.getenv("VODKA_TRACE_THUNK") != null) {
        std.debug.print("vodka-exit3: _invalid_parameter_noinfo_noreturn rip=0x{x}\n", .{@returnAddress()});
    }
    _exit(3);
}
pub fn thunkSehFilterDll(_: u32, _: ?*anyopaque) callconv(win64_cc) c_int {
    return 0;
}
pub fn thunkIswspace(c: u16) callconv(win64_cc) c_int {
    return if (c == ' ' or (c >= 0x09 and c <= 0x0D) or c == 0x00A0 or c == 0x3000) 1 else 0;
}

pub fn thunkCxxThrowException(exc_obj: ?*anyopaque, throw_info: ?*const anyopaque) callconv(win64_cc) noreturn {
    if (std.c.getenv("VODKA_TRACE_THUNK") != null) {
        std.debug.print("vodka-exit3: _CxxThrowException(obj=0x{x}, info=0x{x}) rip=0x{x}\n", .{
            if (exc_obj) |p| @intFromPtr(p) else 0,
            if (throw_info) |p| @intFromPtr(p) else 0,
            @returnAddress(),
        });
    }
    const params = [_]usize{
        0x19930520,
        if (exc_obj) |p| @intFromPtr(p) else 0,
        if (throw_info) |p| @intFromPtr(p) else 0,
    };
    seh.thunkRaiseException(0xE06D7363, 1, params.len, &params);
    _exit(3);
}

pub fn thunkStdExceptionCopy(from_opt: ?*const StdExceptionData, to_opt: ?*StdExceptionData) callconv(win64_cc) void {
    const from = from_opt orelse return;
    const to = to_opt orelse return;
    to._What = null;
    to._DoFree = 0;
    if (from._What) |w| {
        if (from._DoFree != 0) {
            const s = std.mem.span(w);
            if (malloc(s.len + 1)) |raw| {
                const dst: [*]u8 = @ptrCast(raw);
                @memcpy(dst[0..s.len], s);
                dst[s.len] = 0;
                to._What = @ptrCast(dst);
                to._DoFree = 1;
            }
        } else {
            to._What = w;
            to._DoFree = 0;
        }
    }
}

pub fn thunkStdExceptionDestroy(data_opt: ?*StdExceptionData) callconv(win64_cc) void {
    const d = data_opt orelse return;
    if (d._DoFree != 0) {
        if (d._What) |w| free(@ptrCast(@constCast(w)));
    }
    d._What = null;
    d._DoFree = 0;
}

pub fn thunkStdTerminate() callconv(win64_cc) noreturn {
    if (std.c.getenv("VODKA_TRACE_THUNK") != null) {
        std.debug.print("vodka-exit3: __std_terminate rip=0x{x}\n", .{@returnAddress()});
    }
    _exit(3);
}

pub fn thunkStdTypeInfoDestroyList(root_opt: ?*TypeInfoNode) callconv(win64_cc) void {
    const root = root_opt orelse return;
    var cur = root._Next;
    root._Next = null;
    while (cur) |node| {
        const next = node._Next;
        if (node._MemPtr) |m| free(m);
        node._MemPtr = null;
        node._Next = null;
        cur = next;
    }
}

pub fn thunkCxxFrameHandler4(_: ?*anyopaque, _: usize, _: ?*anyopaque, _: ?*anyopaque) callconv(win64_cc) i32 {
    return 1; // ExceptionContinueSearch
}

pub fn thunkStdXlengthError(msg_opt: ?[*:0]const u8) callconv(win64_cc) noreturn {
    const prefix = "std::length_error: ";
    _ = write(2, prefix.ptr, prefix.len);
    if (msg_opt) |m| {
        const s = std.mem.span(m);
        _ = write(2, s.ptr, s.len);
    }
    _ = write(2, "\n", 1);
    _exit(3);
}

// ============================================================================
// Part 13: OLE32 & OLEAUT32 (COM, BSTR, VARIANT, PROPVARIANT, SAFEARRAY)
// ============================================================================

const UnknownVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win64_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win64_cc) u32,
    Release: *const fn (*anyopaque) callconv(win64_cc) u32,
};

const StubComObject = extern struct {
    lpVtbl: *const UnknownVtbl,
};

fn stubQueryInterface(self: *anyopaque, _: ?*const anyopaque, ppv: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (ppv) |out| out.* = self;
    return S_OK;
}
fn stubAddRef(_: *anyopaque) callconv(win64_cc) u32 {
    return 1;
}
fn stubRelease(_: *anyopaque) callconv(win64_cc) u32 {
    return 1;
}

const g_stub_unk_vtbl = UnknownVtbl{
    .QueryInterface = &stubQueryInterface,
    .AddRef = &stubAddRef,
    .Release = &stubRelease,
};
var g_ftm_obj = StubComObject{ .lpVtbl = &g_stub_unk_vtbl };

pub fn thunkCoCreateFreeThreadedMarshaler(_: ?*anyopaque, out_pp: ?*?*anyopaque) callconv(win64_cc) i32 {
    const out = out_pp orelse return E_INVALIDARG;
    out.* = &g_ftm_obj;
    return S_OK;
}

fn wicQueryInterface(this: *anyopaque, _: ?*const anyopaque, out_pp: ?*?*anyopaque) callconv(win64_cc) i32 {
    const out = out_pp orelse return E_INVALIDARG;
    out.* = this;
    return S_OK;
}
fn wicAddRef(_: *anyopaque) callconv(win64_cc) u32 {
    return 1;
}
fn wicRelease(_: *anyopaque) callconv(win64_cc) u32 {
    return 1;
}
fn wicCreateDecoderFromFilename(
    _: *anyopaque,
    _: ?[*:0]const u16,
    _: ?*const anyopaque,
    _: u32,
    _: u32,
    out_decoder: ?*?*anyopaque,
) callconv(win64_cc) i32 {
    if (out_decoder) |d| d.* = null;
    return @bitCast(@as(u32, 0x80004005)); // E_FAIL
}
fn wicMethodFail(_: *anyopaque) callconv(win64_cc) i32 {
    return @bitCast(@as(u32, 0x80004001)); // E_NOTIMPL
}

const WicFactoryVtbl = extern struct {
    query_interface: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win64_cc) i32 = &wicQueryInterface,
    add_ref: *const fn (*anyopaque) callconv(win64_cc) u32 = &wicAddRef,
    release: *const fn (*anyopaque) callconv(win64_cc) u32 = &wicRelease,
    create_decoder_from_filename: *const fn (*anyopaque, ?[*:0]const u16, ?*const anyopaque, u32, u32, ?*?*anyopaque) callconv(win64_cc) i32 = &wicCreateDecoderFromFilename,
    rest: [28]*const fn (*anyopaque) callconv(win64_cc) i32 = @splat(&wicMethodFail),
};
const WicFactoryObj = extern struct {
    vtbl: *const WicFactoryVtbl = &g_wic_factory_vtbl,
};
const g_wic_factory_vtbl = WicFactoryVtbl{};
var g_wic_factory_obj = WicFactoryObj{};

pub fn thunkCoCreateInstance(clsid_raw: ?*const anyopaque, _: ?*anyopaque, _: u32, _: ?*const anyopaque, out_pp: ?*?*anyopaque) callconv(win64_cc) i32 {
    const out = out_pp orelse return E_INVALIDARG;
    out.* = null;
    if (clsid_raw) |cp| {
        const g: *const desktop_thunks.Guid = @ptrCast(@alignCast(cp));
        // CLSID_MMDeviceEnumerator {BCDE0395-E52F-467C-8E3D-C4579291692E}
        if (g.data1 == 0xBCDE0395 and g.data2 == 0xE52F and g.data3 == 0x467C) {
            out.* = audio_thunks.getMMDeviceEnumerator();
            return S_OK;
        }
        // CLSID_WICImagingFactory {CACAF262-9370-4615-A13B-9F5539DA4C0A}
        // CLSID_WICImagingFactory2 {317D06E8-5F24-433D-BDF7-79CE68D8ABC2}
        if ((g.data1 == 0xCACAF262 and g.data2 == 0x9370 and g.data3 == 0x4615) or
            (g.data1 == 0x317D06E8 and g.data2 == 0x5F24 and g.data3 == 0x433D))
        {
            out.* = &g_wic_factory_obj;
            return S_OK;
        }
    }
    return REGDB_E_CLASSNOTREG;
}

pub fn thunkCoGetApartmentType(apt_type: ?*i32, apt_qual: ?*i32) callconv(win64_cc) i32 {
    if (apt_type) |t| t.* = 1; // APTTYPE_MTA
    if (apt_qual) |q| q.* = 0; // APTTYPEQUALIFIER_NONE
    return S_OK;
}

pub fn thunkCoSetProxyBlanket(_: ?*anyopaque, _: u32, _: u32, _: ?[*:0]const u16, _: u32, _: u32, _: ?*anyopaque, _: u32) callconv(win64_cc) i32 {
    return S_OK;
}

pub fn thunkRoGetAgileReference(_: u32, _: ?*const anyopaque, _: ?*anyopaque, out_ref: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (out_ref) |r| r.* = null;
    return E_NOINTERFACE;
}

pub fn thunkStringFromGUID2(guid_opt: ?*const desktop_thunks.Guid, buf_opt: ?[*]u16, cch_max: i32) callconv(win64_cc) i32 {
    const g = guid_opt orelse return 0;
    const dst = buf_opt orelse return 0;
    if (cch_max < 39) return 0;

    var tmp: [40]u8 = undefined;
    const s = std.fmt.bufPrint(
        &tmp,
        "{{{X:0>8}-{X:0>4}-{X:0>4}-{X:0>2}{X:0>2}-{X:0>2}{X:0>2}{X:0>2}{X:0>2}{X:0>2}{X:0>2}}}",
        .{
            g.data1,
            g.data2,
            g.data3,
            g.data4[0],
            g.data4[1],
            g.data4[2],
            g.data4[3],
            g.data4[4],
            g.data4[5],
            g.data4[6],
            g.data4[7],
        },
    ) catch return 0;
    for (s, 0..) |c, i| dst[i] = c;
    dst[s.len] = 0;
    return @intCast(s.len + 1);
}

// OLEAUT32 BSTR (#2, #6, #7)
pub fn thunkSysAllocString(psz_opt: ?[*:0]const u16) callconv(win64_cc) ?[*:0]u16 {
    const psz = psz_opt orelse return null;
    const chars = utf16Len(psz);
    const byte_len: u32 = @intCast(chars * 2);
    const raw = malloc(4 + byte_len + 2) orelse return null;
    const bytes: [*]u8 = @ptrCast(raw);
    std.mem.writeInt(u32, bytes[0..4], byte_len, .little);
    const str_ptr: [*]u16 = @ptrCast(@alignCast(bytes + 4));
    if (chars > 0) @memcpy(str_ptr[0..chars], psz[0..chars]);
    str_ptr[chars] = 0;
    return @ptrCast(str_ptr);
}

pub fn thunkSysFreeString(bstr_opt: ?[*:0]u16) callconv(win64_cc) void {
    const bstr = bstr_opt orelse return;
    const base_addr = @intFromPtr(bstr) - 4;
    free(@ptrFromInt(base_addr));
}

pub fn thunkSysStringLen(bstr_opt: ?[*:0]const u16) callconv(win64_cc) u32 {
    const bstr = bstr_opt orelse return 0;
    const len_ptr: *const align(1) u32 = @ptrFromInt(@intFromPtr(bstr) - 4);
    return len_ptr.* / 2;
}

// OLEAUT32 VARIANT & PROPVARIANT (#8, #9, #12)
const VT_EMPTY: u16 = 0;
const VT_I2: u16 = 2;
const VT_I4: u16 = 3;
const VT_R4: u16 = 4;
const VT_R8: u16 = 5;
const VT_BSTR: u16 = 8;
const VT_BOOL: u16 = 11;
const VT_VARIANT: u16 = 12;
const VT_I1: u16 = 16;
const VT_UI1: u16 = 17;
const VT_UI2: u16 = 18;
const VT_UI4: u16 = 19;
const VT_I8: u16 = 20;
const VT_UI8: u16 = 21;
const VT_LPSTR: u16 = 30;
const VT_LPWSTR: u16 = 31;
const VT_ARRAY: u16 = 0x2000;

pub fn thunkVariantInit(v_opt: ?*Variant) callconv(win64_cc) void {
    const v = v_opt orelse return;
    v.vt = VT_EMPTY;
}

pub fn thunkVariantClear(v_opt: ?*Variant) callconv(win64_cc) i32 {
    const v = v_opt orelse return E_INVALIDARG;
    if ((v.vt & VT_ARRAY) != 0 and v.data1 != 0) {
        _ = thunkSafeArrayDestroy(@ptrFromInt(@as(usize, @intCast(v.data1))));
    } else if (v.vt == VT_BSTR and v.data1 != 0) {
        thunkSysFreeString(@ptrFromInt(@as(usize, @intCast(v.data1))));
    }
    v.* = .{};
    return S_OK;
}

pub fn thunkVariantChangeType(
    dst_opt: ?*Variant,
    src_opt: ?*const Variant,
    _: u16,
    vt: u16,
) callconv(win64_cc) i32 {
    const dst = dst_opt orelse return E_INVALIDARG;
    const src = src_opt orelse return E_INVALIDARG;
    if (src.vt == vt) {
        if (dst != src) {
            if (vt == VT_BSTR and src.data1 != 0) {
                const dup = thunkSysAllocString(@ptrFromInt(@as(usize, @intCast(src.data1))));
                dst.* = .{ .vt = VT_BSTR, .data1 = if (dup) |p| @intFromPtr(p) else 0 };
            } else {
                dst.* = src.*;
            }
        }
        return S_OK;
    }
    const as_i64: ?i64 = switch (src.vt) {
        VT_I2 => @as(i16, @bitCast(@as(u16, @truncate(src.data1)))),
        VT_I4 => @as(i32, @bitCast(@as(u32, @truncate(src.data1)))),
        VT_UI4 => @as(u32, @truncate(src.data1)),
        VT_I8 => @bitCast(src.data1),
        VT_UI8 => @bitCast(src.data1),
        VT_BOOL => if (@as(i16, @bitCast(@as(u16, @truncate(src.data1)))) != 0) 1 else 0,
        else => null,
    };
    if (as_i64) |iv| {
        switch (vt) {
            VT_I4, VT_UI4, VT_I8, VT_UI8, VT_I2 => {
                dst.* = .{ .vt = vt, .data1 = @bitCast(iv) };
                return S_OK;
            },
            VT_BOOL => {
                dst.* = .{ .vt = VT_BOOL, .data1 = if (iv != 0) 0xFFFF else 0 };
                return S_OK;
            },
            VT_R8 => {
                const fv: f64 = @floatFromInt(iv);
                dst.* = .{ .vt = VT_R8, .data1 = @bitCast(fv) };
                return S_OK;
            },
            else => {},
        }
    }
    return DISP_E_TYPEMISMATCH;
}

pub fn thunkPropVariantClear(v_opt: ?*Variant) callconv(win64_cc) i32 {
    const v = v_opt orelse return E_INVALIDARG;
    if (v.vt == VT_LPSTR or v.vt == VT_LPWSTR) {
        if (v.data1 != 0) free(@ptrFromInt(@as(usize, @intCast(v.data1))));
        v.* = .{};
        return S_OK;
    }
    if (v.vt == 65) { // VT_BLOB: data1 = cbSize, data2 = pBlobData
        if (v.data2 != 0) free(@ptrFromInt(@as(usize, @intCast(v.data2))));
        v.* = .{};
        return S_OK;
    }
    return thunkVariantClear(v);
}

pub fn thunkPropVariantCopy(dst_opt: ?*Variant, src_opt: ?*const Variant) callconv(win64_cc) i32 {
    const dst = dst_opt orelse return E_INVALIDARG;
    const src = src_opt orelse return E_INVALIDARG;
    dst.* = src.*;
    if (src.vt == VT_BSTR and src.data1 != 0) {
        const dup = thunkSysAllocString(@ptrFromInt(@as(usize, @intCast(src.data1))));
        dst.data1 = if (dup) |p| @intFromPtr(p) else 0;
    } else if (src.vt == VT_LPSTR and src.data1 != 0) {
        const s = std.mem.span(@as([*:0]const u8, @ptrFromInt(@as(usize, @intCast(src.data1)))));
        if (malloc(s.len + 1)) |raw| {
            const p: [*]u8 = @ptrCast(raw);
            @memcpy(p[0..s.len], s);
            p[s.len] = 0;
            dst.data1 = @intFromPtr(p);
        }
    } else if (src.vt == VT_LPWSTR and src.data1 != 0) {
        const s: [*:0]const u16 = @ptrFromInt(@as(usize, @intCast(src.data1)));
        const n = utf16Len(s);
        if (malloc((n + 1) * 2)) |raw| {
            const p: [*]u16 = @ptrCast(@alignCast(raw));
            @memcpy(p[0..n], s[0..n]);
            p[n] = 0;
            dst.data1 = @intFromPtr(p);
        }
    }
    return S_OK;
}

// OLEAUT32 SAFEARRAY (#15, #16, #17, #19, #20, #23, #24, #26, #77, #411) & ErrorInfo (#200, #201)
fn vtElementSize(vt: u16) u32 {
    return switch (vt) {
        VT_I1, VT_UI1 => 1,
        VT_I2, VT_UI2, VT_BOOL => 2,
        VT_I4, VT_UI4, VT_R4 => 4,
        VT_R8, VT_BSTR, VT_I8, VT_UI8, 9, 13 => 8,
        VT_VARIANT => @sizeOf(Variant),
        else => 8,
    };
}

pub fn thunkSafeArrayCreate(vt: u16, cDims: u32, bounds_opt: ?[*]const SafeArrayBound) callconv(win64_cc) ?*SafeArray {
    if (cDims == 0 or cDims > 64) return null;
    const bounds = bounds_opt orelse return null;
    const elem_sz = vtElementSize(vt);
    var total_elems: usize = 1;
    for (0..cDims) |i| {
        total_elems = std.math.mul(usize, total_elems, bounds[i].cElements) catch return null;
    }

    const header_sz = @sizeOf(SafeArray) + (cDims - 1) * @sizeOf(SafeArrayBound);
    const raw = calloc(1, header_sz) orelse return null;
    const sa: *SafeArray = @ptrCast(@alignCast(raw));
    sa.cDims = @intCast(cDims);
    sa.cbElements = elem_sz;
    sa.cLocks = 0;
    const bdst: [*]SafeArrayBound = @ptrCast(&sa.rgsabound[0]);
    for (0..cDims) |i| bdst[i] = bounds[i];

    const data_bytes = @max(total_elems * elem_sz, 1);
    sa.pvData = calloc(1, data_bytes);
    if (sa.pvData == null) {
        free(raw);
        return null;
    }
    return sa;
}

pub fn thunkSafeArrayCreateEx(vt: u16, cDims: u32, bounds: ?[*]const SafeArrayBound, _: ?*anyopaque) callconv(win64_cc) ?*SafeArray {
    return thunkSafeArrayCreate(vt, cDims, bounds);
}

pub fn thunkSafeArrayCreateVector(vt: u16, lLbound: i32, cElements: u32) callconv(win64_cc) ?*SafeArray {
    const b = [1]SafeArrayBound{.{ .cElements = cElements, .lLbound = lLbound }};
    return thunkSafeArrayCreate(vt, 1, &b);
}

pub fn thunkSafeArrayDestroy(sa_opt: ?*SafeArray) callconv(win64_cc) i32 {
    const sa = sa_opt orelse return S_OK;
    if (sa.pvData) |d| free(d);
    free(@ptrCast(sa));
    return S_OK;
}

pub fn thunkSafeArrayGetDim(sa_opt: ?*const SafeArray) callconv(win64_cc) u32 {
    const sa = sa_opt orelse return 0;
    return sa.cDims;
}

pub fn thunkSafeArrayGetLBound(sa_opt: ?*const SafeArray, nDim: u32, out_opt: ?*i32) callconv(win64_cc) i32 {
    const sa = sa_opt orelse return E_INVALIDARG;
    const out = out_opt orelse return E_INVALIDARG;
    if (nDim == 0 or nDim > sa.cDims) return DISP_E_BADINDEX;
    const bounds: [*]const SafeArrayBound = @ptrCast(&sa.rgsabound[0]);
    out.* = bounds[sa.cDims - nDim].lLbound;
    return S_OK;
}

pub fn thunkSafeArrayGetUBound(sa_opt: ?*const SafeArray, nDim: u32, out_opt: ?*i32) callconv(win64_cc) i32 {
    const sa = sa_opt orelse return E_INVALIDARG;
    const out = out_opt orelse return E_INVALIDARG;
    if (nDim == 0 or nDim > sa.cDims) return DISP_E_BADINDEX;
    const bounds: [*]const SafeArrayBound = @ptrCast(&sa.rgsabound[0]);
    const b = bounds[sa.cDims - nDim];
    out.* = b.lLbound + @as(i32, @intCast(b.cElements)) - 1;
    return S_OK;
}

pub fn thunkSafeArrayAccessData(sa_opt: ?*SafeArray, out_data: ?*?*anyopaque) callconv(win64_cc) i32 {
    const sa = sa_opt orelse return E_INVALIDARG;
    const out = out_data orelse return E_INVALIDARG;
    sa.cLocks +|= 1;
    out.* = sa.pvData;
    return S_OK;
}

pub fn thunkSafeArrayUnaccessData(sa_opt: ?*SafeArray) callconv(win64_cc) i32 {
    const sa = sa_opt orelse return E_INVALIDARG;
    sa.cLocks -|= 1;
    return S_OK;
}

pub fn thunkSafeArrayPutElement(sa_opt: ?*SafeArray, indices_opt: ?[*]const i32, pv: ?*const anyopaque) callconv(win64_cc) i32 {
    const sa = sa_opt orelse return E_INVALIDARG;
    const indices = indices_opt orelse return E_INVALIDARG;
    const data = sa.pvData orelse return E_INVALIDARG;
    const bounds: [*]const SafeArrayBound = @ptrCast(&sa.rgsabound[0]);

    var linear: usize = 0;
    var stride: usize = 1;
    for (0..sa.cDims) |d| {
        const b = bounds[sa.cDims - 1 - d];
        const rel = indices[d] - b.lLbound;
        if (rel < 0 or @as(u32, @intCast(rel)) >= b.cElements) return DISP_E_BADINDEX;
        linear += @as(usize, @intCast(rel)) * stride;
        stride *= b.cElements;
    }

    const dst: [*]u8 = @ptrCast(data);
    const elem_off = linear * sa.cbElements;
    if (pv) |src_p| {
        const src: [*]const u8 = @ptrCast(src_p);
        @memcpy(dst[elem_off .. elem_off + sa.cbElements], src[0..sa.cbElements]);
    } else {
        @memset(dst[elem_off .. elem_off + sa.cbElements], 0);
    }
    return S_OK;
}

pub fn thunkGetErrorInfo(_: u32, out_err: ?*?*anyopaque) callconv(win64_cc) i32 {
    if (out_err) |p| p.* = null;
    return S_FALSE;
}
pub fn thunkSetErrorInfo(_: u32, _: ?*anyopaque) callconv(win64_cc) i32 {
    return S_OK;
}

// ============================================================================
// Part 14: Shell32, Shlwapi, Version, Crypt32, DbgHelp
// ============================================================================

pub fn thunkCommandLineToArgvW(cmd_opt: ?[*:0]const u16, num_args_opt: ?*i32) callconv(win64_cc) ?[*][*:0]u16 {
    const num_out = num_args_opt orelse return null;
    const cmd = cmd_opt orelse os_thunks.thunkGetCommandLineW();
    const allocator = std.heap.c_allocator;

    var args: std.ArrayList([]u16) = .empty;
    defer {
        for (args.items) |a| allocator.free(a);
        args.deinit(allocator);
    }

    var i: usize = 0;
    // Arg0 (executable name) uses simplified quote rules per Windows CommandLineToArgvW spec.
    if (cmd[0] != 0) {
        var arg0: std.ArrayList(u16) = .empty;
        errdefer arg0.deinit(allocator);
        if (cmd[0] == '"') {
            i += 1;
            while (cmd[i] != 0 and cmd[i] != '"') : (i += 1) {
                arg0.append(allocator, cmd[i]) catch return null;
            }
            if (cmd[i] == '"') i += 1;
        } else {
            while (cmd[i] != 0 and cmd[i] != ' ' and cmd[i] != '\t') : (i += 1) {
                arg0.append(allocator, cmd[i]) catch return null;
            }
        }
        args.append(allocator, arg0.toOwnedSlice(allocator) catch return null) catch return null;
    }

    // Remaining arguments follow standard Windows backslash + quote escaping rules.
    while (cmd[i] != 0) {
        while (cmd[i] == ' ' or cmd[i] == '\t') : (i += 1) {}
        if (cmd[i] == 0) break;

        var tok: std.ArrayList(u16) = .empty;
        errdefer tok.deinit(allocator);
        var in_quotes = false;
        while (cmd[i] != 0) {
            if (!in_quotes and (cmd[i] == ' ' or cmd[i] == '\t')) break;
            if (cmd[i] == '\\') {
                var bs_count: usize = 0;
                while (cmd[i] == '\\') : (i += 1) bs_count += 1;
                if (cmd[i] == '"') {
                    for (0..bs_count / 2) |_| tok.append(allocator, '\\') catch return null;
                    if ((bs_count & 1) != 0) {
                        tok.append(allocator, '"') catch return null;
                        i += 1;
                    } else {
                        in_quotes = !in_quotes;
                        i += 1;
                    }
                } else {
                    for (0..bs_count) |_| tok.append(allocator, '\\') catch return null;
                }
            } else if (cmd[i] == '"') {
                if (in_quotes and cmd[i + 1] == '"') {
                    tok.append(allocator, '"') catch return null;
                    i += 2;
                } else {
                    in_quotes = !in_quotes;
                    i += 1;
                }
            } else {
                tok.append(allocator, cmd[i]) catch return null;
                i += 1;
            }
        }
        args.append(allocator, tok.toOwnedSlice(allocator) catch return null) catch return null;
    }

    // Pack pointer table + all UTF-16 strings into one single LocalFree-compatible block.
    const ptr_table_bytes = (args.items.len + 1) * @sizeOf(?[*:0]u16);
    var total_chars: usize = 0;
    for (args.items) |a| total_chars += a.len + 1;
    const total_bytes = ptr_table_bytes + total_chars * @sizeOf(u16);

    const raw = malloc(total_bytes) orelse return null;
    const ptrs: [*]?[*:0]u16 = @ptrCast(@alignCast(raw));
    var str_cursor: [*]u16 = @ptrCast(@alignCast(@as([*]u8, @ptrCast(raw)) + ptr_table_bytes));

    for (args.items, 0..) |a, idx| {
        ptrs[idx] = @ptrCast(str_cursor);
        if (a.len > 0) @memcpy(str_cursor[0..a.len], a);
        str_cursor[a.len] = 0;
        str_cursor += a.len + 1;
    }
    ptrs[args.items.len] = null;
    num_out.* = @intCast(args.items.len);
    return @ptrCast(ptrs);
}

fn knownFolderWinPath(guid: *const desktop_thunks.Guid) []const u8 {
    return switch (guid.data1) {
        0xF1B32785 => "C:\\users\\steamuser\\AppData\\Local", // FOLDERID_LocalAppData
        0xA520A1A4 => "C:\\users\\steamuser\\AppData\\LocalLow", // FOLDERID_LocalAppDataLow
        0x3EB685DB => "C:\\users\\steamuser\\AppData\\Roaming", // FOLDERID_RoamingAppData
        0xFDD39AD0 => "C:\\users\\steamuser\\Documents", // FOLDERID_Documents
        0xB4BFCC3A => "C:\\users\\steamuser\\Desktop", // FOLDERID_Desktop
        0x62AB5D82 => "C:\\ProgramData", // FOLDERID_ProgramData
        0x4C5C32FF => "C:\\users\\steamuser\\Saved Games", // FOLDERID_SavedGames
        0x5E6C858F => "C:\\users\\steamuser", // FOLDERID_Profile
        0xF38BF404 => "C:\\Windows", // FOLDERID_Windows
        0x1AC14E77 => "C:\\Windows\\System32", // FOLDERID_System
        else => "C:\\users\\steamuser\\AppData\\LocalLow",
    };
}

pub fn thunkSHGetKnownFolderPath(
    rfid: ?*const desktop_thunks.Guid,
    _: u32,
    _: usize,
    out_path: ?*?[*:0]u16,
) callconv(win64_cc) i32 {
    const out = out_path orelse return E_INVALIDARG;
    const win_path = if (rfid) |g| knownFolderWinPath(g) else "C:\\users\\steamuser\\AppData\\LocalLow";
    if (std.c.getenv("VODKA_TRACE_API") != null) {
        std.debug.print("vodka-api: SHGetKnownFolderPath -> \"{s}\"\n", .{win_path});
    }

    if (path_mod.win32ToPosixAlloc(std.heap.c_allocator, win_path, null)) |posix| {
        defer std.heap.c_allocator.free(posix);
        ensureParentDirsExist(posix);
    } else |_| {}

    const raw = malloc((win_path.len + 1) * @sizeOf(u16)) orelse return E_OUTOFMEMORY;
    const dst: [*]u16 = @ptrCast(@alignCast(raw));
    for (win_path, 0..) |c, i| dst[i] = c;
    dst[win_path.len] = 0;
    out.* = @ptrCast(dst);
    return S_OK;
}

pub fn thunkSHFileOperationW(_: ?*anyopaque) callconv(win64_cc) i32 {
    return 0;
}

pub fn thunkShellExecuteW(_: usize, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?[*:0]const u16, _: i32) callconv(win64_cc) usize {
    return 42;
}

pub fn thunkPathCanonicalizeW(dst_opt: ?[*]u16, src_opt: ?[*:0]const u16) callconv(win64_cc) i32 {
    const dst = dst_opt orelse return 0;
    const src = src_opt orelse return 0;
    const allocator = std.heap.c_allocator;
    const raw = path_mod.utf16ZToUtf8Alloc(allocator, src) catch return 0;
    defer allocator.free(raw);
    const canon = canonicalizeWinPathUtf8Alloc(allocator, raw) catch return 0;
    defer allocator.free(canon);
    _ = writeUtf8ToUtf16(canon, dst[0..260]);
    return 1;
}

pub fn thunkSHDeleteKeyW(_: usize, _: ?[*:0]const u16) callconv(win64_cc) i32 {
    return 0;
}

// Version.dll (minimal valid VS_FIXEDFILEINFO block)
pub fn thunkGetFileVersionInfoSizeA(_: ?[*:0]const u8, handle_out: ?*u32) callconv(win64_cc) u32 {
    if (handle_out) |h| h.* = 0;
    return @sizeOf(VsFixedFileInfo);
}

pub fn thunkGetFileVersionInfoSizeW(_: ?[*:0]const u16, handle_out: ?*u32) callconv(win64_cc) u32 {
    if (handle_out) |h| h.* = 0;
    return @sizeOf(VsFixedFileInfo);
}

pub fn thunkGetFileVersionInfoA(_: ?[*:0]const u8, _: u32, len: u32, data_opt: ?*anyopaque) callconv(win64_cc) i32 {
    const data = data_opt orelse return 0;
    if (len < @sizeOf(VsFixedFileInfo)) return 0;
    const vfi = VsFixedFileInfo{};
    const dst: [*]u8 = @ptrCast(data);
    @memcpy(dst[0..@sizeOf(VsFixedFileInfo)], std.mem.asBytes(&vfi));
    return 1;
}

pub fn thunkGetFileVersionInfoW(_: ?[*:0]const u16, _: u32, len: u32, data_opt: ?*anyopaque) callconv(win64_cc) i32 {
    return thunkGetFileVersionInfoA(null, 0, len, data_opt);
}

pub fn thunkVerQueryValueA(
    block: ?*const anyopaque,
    sub_block: ?[*:0]const u8,
    buf_out: ?*?*const anyopaque,
    len_out: ?*u32,
) callconv(win64_cc) i32 {
    const b = block orelse return 0;
    const sub = if (sub_block) |s| std.mem.span(s) else "";
    if (std.mem.eql(u8, sub, "\\")) {
        if (buf_out) |bo| bo.* = b;
        if (len_out) |lo| lo.* = @sizeOf(VsFixedFileInfo);
        return 1;
    }
    return 0;
}

pub fn thunkVerQueryValueW(
    block: ?*const anyopaque,
    sub_block_w: ?[*:0]const u16,
    buf_out: ?*?*const anyopaque,
    len_out: ?*u32,
) callconv(win64_cc) i32 {
    const b = block orelse return 0;
    const sw = sub_block_w orelse return 0;
    if (sw[0] == '\\' and sw[1] == 0) {
        if (buf_out) |bo| bo.* = b;
        if (len_out) |lo| lo.* = @sizeOf(VsFixedFileInfo);
        return 1;
    }
    return 0;
}

// Crypt32
pub fn thunkCertOpenStore(_: usize, _: u32, _: usize, _: u32, _: ?*const anyopaque) callconv(win64_cc) usize {
    return 0xCE00_0001;
}
pub fn thunkCertCloseStore(_: usize, _: u32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkCertAddEncodedCertificateToStore(
    store: usize,
    encoding: u32,
    encoded: ?[*]const u8,
    cb_encoded: u32,
    _: u32,
    out_ctx: ?*?*anyopaque,
) callconv(win64_cc) i32 {
    if (out_ctx) |out| {
        const ctx = std.heap.c_allocator.create(CertContext) catch return 0;
        var copy_ptr: ?[*]u8 = null;
        if (encoded != null and cb_encoded > 0) {
            if (malloc(cb_encoded)) |raw| {
                const dst: [*]u8 = @ptrCast(raw);
                @memcpy(dst[0..cb_encoded], encoded.?[0..cb_encoded]);
                copy_ptr = dst;
            }
        }
        ctx.* = .{
            .dwCertEncodingType = encoding,
            .pbCertEncoded = copy_ptr,
            .cbCertEncoded = cb_encoded,
            .pCertInfo = null,
            .hCertStore = store,
        };
        out.* = @ptrCast(ctx);
    }
    return 1;
}
pub fn thunkCertFreeCertificateContext(ctx_opt: ?*anyopaque) callconv(win64_cc) i32 {
    if (ctx_opt) |p| {
        const ctx: *CertContext = @ptrCast(@alignCast(p));
        if (ctx.pbCertEncoded) |b| free(@ptrCast(b));
        std.heap.c_allocator.destroy(ctx);
    }
    return 1;
}
pub fn thunkCertGetCertificateChain(
    _: usize,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    _: usize,
    _: ?*const anyopaque,
    _: u32,
    _: ?*anyopaque,
    out_chain: ?*?*anyopaque,
) callconv(win64_cc) i32 {
    if (out_chain) |out| {
        const raw = calloc(1, 64) orelse return 0;
        const cb: *u32 = @ptrCast(@alignCast(raw));
        cb.* = 64;
        out.* = raw;
    }
    return 1;
}
pub fn thunkCertFreeCertificateChain(chain_opt: ?*anyopaque) callconv(win64_cc) void {
    if (chain_opt) |p| free(p);
}
pub fn thunkCertVerifyCertificateChainPolicy(
    _: usize,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
    status_opt: ?*CertChainPolicyStatus,
) callconv(win64_cc) i32 {
    if (status_opt) |st| {
        st.dwError = 0;
        st.lChainIndex = -1;
        st.lElementIndex = -1;
    }
    return 1;
}

// DbgHelp
pub fn thunkSymInitialize(_: usize, _: ?[*:0]const u8, _: i32) callconv(win64_cc) i32 {
    return 1;
}
pub fn thunkSymFromAddr(_: usize, _: u64, _: ?*u64, _: ?*anyopaque) callconv(win64_cc) i32 {
    os_thunks.thunkSetLastError(ERROR_MOD_NOT_FOUND);
    return 0;
}
pub fn thunkSymRegisterFunctionEntryCallback64(_: usize, _: ?*const anyopaque, _: u64) callconv(win64_cc) i32 {
    return 1;
}

// ============================================================================
// Part 15: Export Name & Ordinal Resolvers
// ============================================================================

const dll_domain = @import("dll_domain.zig");

pub fn resolveForDomain(domain: dll_domain.DllDomain, func_name: []const u8) ?usize {
    const is_ntdll_only = std.mem.eql(u8, func_name, "RtlGetVersion") or
        std.mem.eql(u8, func_name, "RtlVerifyVersionInfo") or
        std.mem.eql(u8, func_name, "RtlGetDeviceFamilyInfoEnum");
    const is_ntdll_shared = std.mem.eql(u8, func_name, "RtlCaptureStackBackTrace") or
        std.mem.eql(u8, func_name, "RtlPcToFileHeader");
    const is_crt = std.mem.eql(u8, func_name, "_callnewh") or
        std.mem.eql(u8, func_name, "_initialize_onexit_table") or
        std.mem.eql(u8, func_name, "_register_onexit_function") or
        std.mem.eql(u8, func_name, "_execute_onexit_table") or
        std.mem.eql(u8, func_name, "_invalid_parameter_noinfo") or
        std.mem.eql(u8, func_name, "_invalid_parameter_noinfo_noreturn") or
        std.mem.eql(u8, func_name, "_seh_filter_dll") or
        std.mem.eql(u8, func_name, "iswspace") or
        std.mem.eql(u8, func_name, "_CxxThrowException") or
        std.mem.eql(u8, func_name, "__std_exception_copy") or
        std.mem.eql(u8, func_name, "__std_exception_destroy") or
        std.mem.eql(u8, func_name, "__std_terminate") or
        std.mem.eql(u8, func_name, "__std_type_info_destroy_list") or
        std.mem.eql(u8, func_name, "__CxxFrameHandler4") or
        std.mem.eql(u8, func_name, "?_Xlength_error@std@@YAXPEBD@Z");
    const is_com_shell = std.mem.eql(u8, func_name, "RoInitialize") or
        std.mem.eql(u8, func_name, "RoUninitialize") or
        std.mem.eql(u8, func_name, "RoActivateInstance") or
        std.mem.eql(u8, func_name, "RoGetActivationFactory") or
        std.mem.eql(u8, func_name, "RoGetBufferMarshaler") or
        std.mem.eql(u8, func_name, "GetRestrictedErrorInfo") or
        std.mem.eql(u8, func_name, "RoSetErrorReportingFlags") or
        std.mem.eql(u8, func_name, "RoOriginateLanguageException") or
        std.mem.eql(u8, func_name, "RoGetAgileReference") or
        std.mem.eql(u8, func_name, "WindowsCreateString") or
        std.mem.eql(u8, func_name, "WindowsCreateStringReference") or
        std.mem.eql(u8, func_name, "WindowsDeleteString") or
        std.mem.eql(u8, func_name, "WindowsDuplicateString") or
        std.mem.eql(u8, func_name, "WindowsGetStringRawBuffer") or
        std.mem.eql(u8, func_name, "WindowsCompareStringOrdinal") or
        std.mem.eql(u8, func_name, "CoCreateFreeThreadedMarshaler") or
        std.mem.eql(u8, func_name, "CoCreateInstance") or
        std.mem.eql(u8, func_name, "CoGetApartmentType") or
        std.mem.eql(u8, func_name, "CoSetProxyBlanket") or
        std.mem.eql(u8, func_name, "PropVariantClear") or
        std.mem.eql(u8, func_name, "PropVariantCopy") or
        std.mem.eql(u8, func_name, "StringFromGUID2") or
        std.mem.eql(u8, func_name, "SysAllocString") or
        std.mem.eql(u8, func_name, "SysFreeString") or
        std.mem.eql(u8, func_name, "SysStringLen") or
        std.mem.eql(u8, func_name, "VariantInit") or
        std.mem.eql(u8, func_name, "VariantClear") or
        std.mem.eql(u8, func_name, "VariantChangeType") or
        std.mem.eql(u8, func_name, "SafeArrayCreate") or
        std.mem.eql(u8, func_name, "SafeArrayCreateEx") or
        std.mem.eql(u8, func_name, "SafeArrayCreateVector") or
        std.mem.eql(u8, func_name, "SafeArrayDestroy") or
        std.mem.eql(u8, func_name, "SafeArrayGetDim") or
        std.mem.eql(u8, func_name, "SafeArrayGetLBound") or
        std.mem.eql(u8, func_name, "SafeArrayGetUBound") or
        std.mem.eql(u8, func_name, "SafeArrayAccessData") or
        std.mem.eql(u8, func_name, "SafeArrayUnaccessData") or
        std.mem.eql(u8, func_name, "SafeArrayPutElement") or
        std.mem.eql(u8, func_name, "GetErrorInfo") or
        std.mem.eql(u8, func_name, "SetErrorInfo") or
        std.mem.eql(u8, func_name, "CommandLineToArgvW") or
        std.mem.eql(u8, func_name, "SHGetKnownFolderPath") or
        std.mem.eql(u8, func_name, "SHFileOperationW") or
        std.mem.eql(u8, func_name, "ShellExecuteW") or
        std.mem.eql(u8, func_name, "PathCanonicalizeW") or
        std.mem.eql(u8, func_name, "SHDeleteKeyW");

    return switch (domain) {
        .ntdll => if (is_ntdll_only or is_ntdll_shared or std.mem.eql(u8, func_name, "iswspace")) resolve(func_name) else null,
        .crt => if (is_crt) resolve(func_name) else null,
        .ole_com_shell => if (is_com_shell) resolve(func_name) else null,
        .kernel_advapi_sys => {
            if (is_ntdll_only or is_crt) return null;
            if (is_com_shell) {
                if (std.mem.eql(u8, func_name, "PathCanonicalizeW") or
                    std.mem.eql(u8, func_name, "SHGetKnownFolderPath") or
                    std.mem.eql(u8, func_name, "SHDeleteKeyW")) return resolve(func_name);
                return null;
            }
            return resolve(func_name);
        },
        else => null,
    };
}

pub fn resolve(func_name: []const u8) ?usize {
    const map = .{
        // Kernel32 (directory enumeration + FindClose bridge)
        .{ "FindFirstFileExW", @intFromPtr(&thunkFindFirstFileExW) },
        .{ "FindFirstFileW", @intFromPtr(&thunkFindFirstFileW) },
        .{ "FindNextFileW", @intFromPtr(&thunkFindNextFileW) },
        .{ "FindClose", @intFromPtr(&thunkFindClose) },
        // Kernel32 (filesystem, paths, drives, temp)
        .{ "CopyFile2", @intFromPtr(&thunkCopyFile2) },
        .{ "CopyFileExW", @intFromPtr(&thunkCopyFileExW) },
        .{ "CopyFileW", @intFromPtr(&thunkCopyFileW) },
        .{ "MoveFileExW", @intFromPtr(&thunkMoveFileExW) },
        .{ "ReplaceFileW", @intFromPtr(&thunkReplaceFileW) },
        .{ "RemoveDirectoryW", @intFromPtr(&thunkRemoveDirectoryW) },
        .{ "GetFileAttributesExA", @intFromPtr(&thunkGetFileAttributesExA) },
        .{ "GetFileAttributesExW", @intFromPtr(&thunkGetFileAttributesExW) },
        .{ "SetFileAttributesW", @intFromPtr(&thunkSetFileAttributesW) },
        .{ "GetFileInformationByHandle", @intFromPtr(&thunkGetFileInformationByHandle) },
        .{ "GetFileInformationByHandleEx", @intFromPtr(&thunkGetFileInformationByHandleEx) },
        .{ "SetFileInformationByHandle", @intFromPtr(&thunkSetFileInformationByHandle) },
        .{ "SetFileTime", @intFromPtr(&thunkSetFileTime) },
        .{ "GetCurrentDirectoryW", @intFromPtr(&thunkGetCurrentDirectoryW) },
        .{ "GetFullPathNameW", @intFromPtr(&thunkGetFullPathNameW) },
        .{ "GetLongPathNameW", @intFromPtr(&thunkGetLongPathNameW) },
        .{ "GetDiskFreeSpaceExW", @intFromPtr(&thunkGetDiskFreeSpaceExW) },
        .{ "GetDriveTypeW", @intFromPtr(&thunkGetDriveTypeW) },
        .{ "GetLogicalDrives", @intFromPtr(&thunkGetLogicalDrives) },
        .{ "GetSystemDirectoryA", @intFromPtr(&thunkGetSystemDirectoryA) },
        .{ "GetSystemDirectoryW", @intFromPtr(&thunkGetSystemDirectoryW) },
        .{ "GetWindowsDirectoryW", @intFromPtr(&thunkGetWindowsDirectoryW) },
        .{ "GetTempFileNameW", @intFromPtr(&thunkGetTempFileNameW) },
        .{ "DeleteVolumeMountPointW", @intFromPtr(&thunkDeleteVolumeMountPointW) },
        .{ "SetDllDirectoryW", @intFromPtr(&thunkSetDllDirectoryW) },
        // Kernel32 (environment)
        .{ "GetEnvironmentStrings", @intFromPtr(&thunkGetEnvironmentStrings) },
        .{ "GetEnvironmentStringsA", @intFromPtr(&thunkGetEnvironmentStrings) },
        .{ "GetEnvironmentStringsW", @intFromPtr(&thunkGetEnvironmentStringsW) },
        .{ "FreeEnvironmentStringsA", @intFromPtr(&thunkFreeEnvironmentStringsA) },
        .{ "FreeEnvironmentStringsW", @intFromPtr(&thunkFreeEnvironmentStringsW) },
        .{ "ExpandEnvironmentStringsW", @intFromPtr(&thunkExpandEnvironmentStringsW) },
        // Kernel32 (time & timezone)
        .{ "FileTimeToSystemTime", @intFromPtr(&thunkFileTimeToSystemTime) },
        .{ "SystemTimeToFileTime", @intFromPtr(&thunkSystemTimeToFileTime) },
        .{ "GetSystemTime", @intFromPtr(&thunkGetSystemTime) },
        .{ "GetLocalTime", @intFromPtr(&thunkGetLocalTime) },
        .{ "GetTimeZoneInformation", @intFromPtr(&thunkGetTimeZoneInformation) },
        .{ "GetDynamicTimeZoneInformation", @intFromPtr(&thunkGetDynamicTimeZoneInformation) },
        .{ "GetTimeZoneInformationForYear", @intFromPtr(&thunkGetTimeZoneInformationForYear) },
        .{ "SystemTimeToTzSpecificLocalTime", @intFromPtr(&thunkSystemTimeToTzSpecificLocalTime) },
        .{ "GetSystemTimes", @intFromPtr(&thunkGetSystemTimes) },
        .{ "GetDateFormatA", @intFromPtr(&thunkGetDateFormatA) },
        .{ "GetDateFormatW", @intFromPtr(&thunkGetDateFormatW) },
        .{ "GetTimeFormatA", @intFromPtr(&thunkGetTimeFormatA) },
        .{ "GetTimeFormatW", @intFromPtr(&thunkGetTimeFormatW) },
        // Kernel32 (memory & heap)
        .{ "GlobalAlloc", @intFromPtr(&thunkGlobalAlloc) },
        .{ "GlobalFree", @intFromPtr(&thunkGlobalFree) },
        .{ "GlobalLock", @intFromPtr(&thunkGlobalLock) },
        .{ "GlobalSize", @intFromPtr(&thunkGlobalSize) },
        .{ "GlobalUnlock", @intFromPtr(&thunkGlobalUnlock) },
        .{ "LocalReAlloc", @intFromPtr(&thunkLocalReAlloc) },
        .{ "HeapSize", @intFromPtr(&thunkHeapSize) },
        .{ "HeapQueryInformation", @intFromPtr(&thunkHeapQueryInformation) },
        // Kernel32 (SLIST)
        .{ "InitializeSListHead", @intFromPtr(&thunkInitializeSListHead) },
        .{ "InterlockedFlushSList", @intFromPtr(&thunkInterlockedFlushSList) },
        .{ "InterlockedPopEntrySList", @intFromPtr(&thunkInterlockedPopEntrySList) },
        .{ "InterlockedPushEntrySList", @intFromPtr(&thunkInterlockedPushEntrySList) },
        // Kernel32 (sync, timers, threads)
        .{ "CreateEventExW", @intFromPtr(&thunkCreateEventExW) },
        .{ "CreateSemaphoreExW", @intFromPtr(&thunkCreateSemaphoreExW) },
        .{ "CreateMutexA", @intFromPtr(&thunkCreateMutexA) },
        .{ "CreateMutexExA", @intFromPtr(&thunkCreateMutexExA) },
        .{ "ReleaseMutex", @intFromPtr(&thunkReleaseMutex) },
        .{ "CreateWaitableTimerA", @intFromPtr(&thunkCreateWaitableTimerA) },
        .{ "CreateWaitableTimerExW", @intFromPtr(&thunkCreateWaitableTimerExW) },
        .{ "SetWaitableTimer", @intFromPtr(&thunkSetWaitableTimer) },
        .{ "WaitForSingleObjectEx", @intFromPtr(&thunkWaitForSingleObjectEx) },
        .{ "WaitForMultipleObjectsEx", @intFromPtr(&thunkWaitForMultipleObjectsEx) },
        .{ "SleepEx", @intFromPtr(&thunkSleepEx) },
        .{ "ExitThread", @intFromPtr(&thunkExitThread) },
        .{ "FreeLibraryAndExitThread", @intFromPtr(&thunkFreeLibraryAndExitThread) },
        .{ "FreeLibraryWhenCallbackReturns", @intFromPtr(&thunkFreeLibraryWhenCallbackReturns) },
        .{ "QueueUserWorkItem", @intFromPtr(&thunkQueueUserWorkItem) },
        .{ "SetPriorityClass", @intFromPtr(&thunkSetPriorityClass) },
        .{ "SetHandleCount", @intFromPtr(&thunkSetHandleCount) },
        // Kernel32 (strings, locales, codepages)
        .{ "CompareStringEx", @intFromPtr(&thunkCompareStringEx) },
        .{ "CompareStringW", @intFromPtr(&thunkCompareStringW) },
        .{ "lstrcmpW", @intFromPtr(&thunkLstrcmpW) },
        .{ "LCMapStringA", @intFromPtr(&thunkLCMapStringA) },
        .{ "LCMapStringEx", @intFromPtr(&thunkLCMapStringEx) },
        .{ "LCMapStringW", @intFromPtr(&thunkLCMapStringW) },
        .{ "GetStringTypeA", @intFromPtr(&thunkGetStringTypeA) },
        .{ "GetStringTypeW", @intFromPtr(&thunkGetStringTypeW) },
        .{ "GetCPInfo", @intFromPtr(&thunkGetCPInfo) },
        .{ "GetSystemDefaultLangID", @intFromPtr(&thunkGetSystemDefaultLangID) },
        .{ "GetUserDefaultLangID", @intFromPtr(&thunkGetUserDefaultLangID) },
        .{ "GetUserDefaultLCID", @intFromPtr(&thunkGetUserDefaultLCID) },
        .{ "GetThreadLocale", @intFromPtr(&thunkGetThreadLocale) },
        .{ "GetUserDefaultLocaleName", @intFromPtr(&thunkGetUserDefaultLocaleName) },
        .{ "GetLocaleInfoEx", @intFromPtr(&thunkGetLocaleInfoEx) },
        .{ "GetLocaleInfoW", @intFromPtr(&thunkGetLocaleInfoW) },
        .{ "EnumSystemLocalesA", @intFromPtr(&thunkEnumSystemLocalesA) },
        .{ "EnumSystemLocalesW", @intFromPtr(&thunkEnumSystemLocalesW) },
        .{ "EnumSystemLocalesEx", @intFromPtr(&thunkEnumSystemLocalesEx) },
        .{ "FatalAppExitA", @intFromPtr(&thunkFatalAppExitA) },
        .{ "FatalAppExitW", @intFromPtr(&thunkFatalAppExitW) },
        .{ "IsValidLocaleName", @intFromPtr(&thunkIsValidLocaleName) },
        .{ "LCIDToLocaleName", @intFromPtr(&thunkLCIDToLocaleName) },
        .{ "LocaleNameToLCID", @intFromPtr(&thunkLocaleNameToLCID) },
        .{ "GetDateFormatEx", @intFromPtr(&thunkGetDateFormatEx) },
        .{ "GetTimeFormatEx", @intFromPtr(&thunkGetTimeFormatEx) },
        // Kernel32 (system, CPU, console, process, debug, toolhelp, version)
        .{ "GetLogicalProcessorInformationEx", @intFromPtr(&thunkGetLogicalProcessorInformationEx) },
        .{ "GetSystemCpuSetInformation", @intFromPtr(&thunkGetSystemCpuSetInformation) },
        .{ "SetProcessDefaultCpuSets", @intFromPtr(&thunkSetProcessDefaultCpuSets) },
        .{ "SetThreadSelectedCpuSets", @intFromPtr(&thunkSetThreadSelectedCpuSets) },
        .{ "GetStartupInfoA", @intFromPtr(&thunkGetStartupInfoA) },
        .{ "GetStartupInfoW", @intFromPtr(&thunkGetStartupInfoW) },
        .{ "GetSystemPowerStatus", @intFromPtr(&thunkGetSystemPowerStatus) },
        .{ "K32GetProcessMemoryInfo", @intFromPtr(&thunkK32GetProcessMemoryInfo) },
        .{ "GetErrorMode", @intFromPtr(&thunkGetErrorMode) },
        .{ "SetErrorMode", @intFromPtr(&thunkSetErrorMode) },
        .{ "SetThreadErrorMode", @intFromPtr(&thunkSetThreadErrorMode) },
        .{ "GetConsoleCP", @intFromPtr(&thunkGetConsoleCP) },
        .{ "GetConsoleOutputCP", @intFromPtr(&thunkGetConsoleOutputCP) },
        .{ "AttachConsole", @intFromPtr(&thunkAttachConsole) },
        .{ "ReadConsoleW", @intFromPtr(&thunkReadConsoleW) },
        .{ "SetStdHandle", @intFromPtr(&thunkSetStdHandle) },
        .{ "SetHandleInformation", @intFromPtr(&thunkSetHandleInformation) },
        .{ "CancelIo", @intFromPtr(&thunkCancelIo) },
        .{ "GetOverlappedResult", @intFromPtr(&thunkGetOverlappedResult) },
        .{ "PeekNamedPipe", @intFromPtr(&thunkPeekNamedPipe) },
        .{ "OpenFileMappingA", @intFromPtr(&thunkOpenFileMappingA) },
        .{ "OpenFileMappingW", @intFromPtr(&thunkOpenFileMappingW) },
        .{ "SetThreadStackGuarantee", @intFromPtr(&thunkSetThreadStackGuarantee) },
        .{ "SetDefaultDllDirectories", @intFromPtr(&thunkSetDefaultDllDirectories) },
        .{ "IsDBCSLeadByteEx", @intFromPtr(&thunkIsDBCSLeadByteEx) },
        .{ "IsDBCSLeadByte", @intFromPtr(&thunkIsDBCSLeadByte) },
        .{ "GetCurrentPackageId", @intFromPtr(&thunkGetCurrentPackageId) },
        .{ "OpenProcess", @intFromPtr(&thunkOpenProcess) },
        .{ "OpenThread", @intFromPtr(&thunkOpenThread) },
        .{ "ReadProcessMemory", @intFromPtr(&thunkReadProcessMemory) },
        .{ "WriteProcessMemory", @intFromPtr(&thunkWriteProcessMemory) },
        .{ "SuspendThread", @intFromPtr(&thunkSuspendThread) },
        .{ "ResumeThread", @intFromPtr(&thunkResumeThread) },
        .{ "SetThreadAffinityMask", @intFromPtr(&thunkSetThreadAffinityMask) },
        .{ "SetThreadIdealProcessor", @intFromPtr(&thunkSetThreadIdealProcessor) },
        .{ "GetThreadContext", @intFromPtr(&thunkGetThreadContext) },
        .{ "EnumResourceNamesA", @intFromPtr(&thunkEnumResourceNamesW) },
        .{ "EnumResourceNamesW", @intFromPtr(&thunkEnumResourceNamesW) },
        .{ "GetThreadDescription", @intFromPtr(&thunkGetThreadDescription) },
        .{ "IsDebuggerPresent", @intFromPtr(&thunkIsDebuggerPresent) },
        .{ "DebugBreak", @intFromPtr(&thunkDebugBreak) },
        .{ "UnhandledExceptionFilter", @intFromPtr(&thunkUnhandledExceptionFilter) },
        .{ "RtlCaptureStackBackTrace", @intFromPtr(&thunkRtlCaptureStackBackTrace) },
        .{ "RtlPcToFileHeader", @intFromPtr(&thunkRtlPcToFileHeader) },
        .{ "InitializeProcThreadAttributeList", @intFromPtr(&thunkInitializeProcThreadAttributeList) },
        .{ "UpdateProcThreadAttribute", @intFromPtr(&thunkUpdateProcThreadAttribute) },
        .{ "DeleteProcThreadAttributeList", @intFromPtr(&thunkDeleteProcThreadAttributeList) },
        .{ "CreateToolhelp32Snapshot", @intFromPtr(&thunkCreateToolhelp32Snapshot) },
        .{ "Process32First", @intFromPtr(&thunkProcess32First) },
        .{ "Process32Next", @intFromPtr(&thunkProcess32Next) },
        .{ "Thread32First", @intFromPtr(&thunkThread32First) },
        .{ "Thread32Next", @intFromPtr(&thunkThread32Next) },
        .{ "Module32First", @intFromPtr(&thunkModule32First) },
        .{ "Module32Next", @intFromPtr(&thunkModule32Next) },
        .{ "Module32FirstW", @intFromPtr(&thunkModule32FirstW) },
        .{ "Module32NextW", @intFromPtr(&thunkModule32NextW) },
        .{ "VerSetConditionMask", @intFromPtr(&thunkVerSetConditionMask) },
        .{ "VerifyVersionInfoW", @intFromPtr(&thunkVerifyVersionInfoW) },
        // Ntdll version & device family
        .{ "RtlGetVersion", @intFromPtr(&thunkRtlGetVersion) },
        .{ "RtlVerifyVersionInfo", @intFromPtr(&thunkRtlVerifyVersionInfo) },
        .{ "RtlGetDeviceFamilyInfoEnum", @intFromPtr(&thunkRtlGetDeviceFamilyInfoEnum) },
        // Advapi32
        .{ "CryptAcquireContextW", @intFromPtr(&thunkCryptAcquireContextW) },
        .{ "CryptCreateHash", @intFromPtr(&thunkCryptCreateHash) },
        .{ "CryptDestroyHash", @intFromPtr(&thunkCryptDestroyHash) },
        .{ "CryptGetHashParam", @intFromPtr(&thunkCryptGetHashParam) },
        .{ "CryptHashData", @intFromPtr(&thunkCryptHashData) },
        .{ "CryptReleaseContext", @intFromPtr(&thunkCryptReleaseContext) },
        .{ "EnumDynamicTimeZoneInformation", @intFromPtr(&thunkEnumDynamicTimeZoneInformation) },
        .{ "EnumerateTraceGuidsEx", @intFromPtr(&thunkEnumerateTraceGuidsEx) },
        .{ "EventActivityIdControl", @intFromPtr(&thunkEventActivityIdControl) },
        .{ "EventRegister", @intFromPtr(&thunkEventRegister) },
        .{ "EventSetInformation", @intFromPtr(&thunkEventSetInformation) },
        .{ "EventUnregister", @intFromPtr(&thunkEventUnregister) },
        .{ "EventWrite", @intFromPtr(&thunkEventWrite) },
        .{ "EventWriteEx", @intFromPtr(&thunkEventWriteEx) },
        .{ "EventWriteString", @intFromPtr(&thunkEventWriteString) },
        .{ "EventWriteTransfer", @intFromPtr(&thunkEventWriteTransfer) },
        .{ "GetDynamicTimeZoneInformationEffectiveYears", @intFromPtr(&thunkGetDynamicTimeZoneInformationEffectiveYears) },
        .{ "GetSidSubAuthority", @intFromPtr(&thunkGetSidSubAuthority) },
        .{ "GetTokenInformation", @intFromPtr(&thunkGetTokenInformation) },
        .{ "OpenProcessToken", @intFromPtr(&thunkOpenProcessToken) },
        .{ "RegCreateKeyW", @intFromPtr(&thunkRegCreateKeyW) },
        // WinRT
        .{ "RoInitialize", @intFromPtr(&thunkRoInitialize) },
        .{ "RoUninitialize", @intFromPtr(&thunkRoUninitialize) },
        .{ "RoActivateInstance", @intFromPtr(&thunkRoActivateInstance) },
        .{ "RoGetActivationFactory", @intFromPtr(&thunkRoGetActivationFactory) },
        .{ "RoGetBufferMarshaler", @intFromPtr(&thunkRoGetBufferMarshaler) },
        .{ "GetRestrictedErrorInfo", @intFromPtr(&thunkGetRestrictedErrorInfo) },
        .{ "RoSetErrorReportingFlags", @intFromPtr(&thunkRoSetErrorReportingFlags) },
        .{ "RoOriginateLanguageException", @intFromPtr(&thunkRoOriginateLanguageException) },
        .{ "WindowsCreateString", @intFromPtr(&thunkWindowsCreateString) },
        .{ "WindowsCreateStringReference", @intFromPtr(&thunkWindowsCreateStringReference) },
        .{ "WindowsDeleteString", @intFromPtr(&thunkWindowsDeleteString) },
        .{ "WindowsDuplicateString", @intFromPtr(&thunkWindowsDuplicateString) },
        .{ "WindowsGetStringRawBuffer", @intFromPtr(&thunkWindowsGetStringRawBuffer) },
        .{ "WindowsCompareStringOrdinal", @intFromPtr(&thunkWindowsCompareStringOrdinal) },
        // CRT
        .{ "_callnewh", @intFromPtr(&thunkCallNewH) },
        .{ "_initialize_onexit_table", @intFromPtr(&thunkInitializeOnExitTable) },
        .{ "_register_onexit_function", @intFromPtr(&thunkRegisterOnExitFunction) },
        .{ "_execute_onexit_table", @intFromPtr(&thunkExecuteOnExitTable) },
        .{ "_invalid_parameter_noinfo", @intFromPtr(&thunkInvalidParameterNoInfo) },
        .{ "_invalid_parameter_noinfo_noreturn", @intFromPtr(&thunkInvalidParameterNoInfoNoReturn) },
        .{ "_seh_filter_dll", @intFromPtr(&thunkSehFilterDll) },
        .{ "iswspace", @intFromPtr(&thunkIswspace) },
        // VC++ Runtime
        .{ "_CxxThrowException", @intFromPtr(&thunkCxxThrowException) },
        .{ "__std_exception_copy", @intFromPtr(&thunkStdExceptionCopy) },
        .{ "__std_exception_destroy", @intFromPtr(&thunkStdExceptionDestroy) },
        .{ "__std_terminate", @intFromPtr(&thunkStdTerminate) },
        .{ "__std_type_info_destroy_list", @intFromPtr(&thunkStdTypeInfoDestroyList) },
        .{ "__CxxFrameHandler4", @intFromPtr(&thunkCxxFrameHandler4) },
        .{ "?_Xlength_error@std@@YAXPEBD@Z", @intFromPtr(&thunkStdXlengthError) },
        // OLE32
        .{ "CoCreateFreeThreadedMarshaler", @intFromPtr(&thunkCoCreateFreeThreadedMarshaler) },
        .{ "CoCreateInstance", @intFromPtr(&thunkCoCreateInstance) },
        .{ "CoGetApartmentType", @intFromPtr(&thunkCoGetApartmentType) },
        .{ "CoSetProxyBlanket", @intFromPtr(&thunkCoSetProxyBlanket) },
        .{ "PropVariantClear", @intFromPtr(&thunkPropVariantClear) },
        .{ "PropVariantCopy", @intFromPtr(&thunkPropVariantCopy) },
        .{ "RoGetAgileReference", @intFromPtr(&thunkRoGetAgileReference) },
        .{ "StringFromGUID2", @intFromPtr(&thunkStringFromGUID2) },
        // OLEAUT32
        .{ "SysAllocString", @intFromPtr(&thunkSysAllocString) },
        .{ "SysFreeString", @intFromPtr(&thunkSysFreeString) },
        .{ "SysStringLen", @intFromPtr(&thunkSysStringLen) },
        .{ "VariantInit", @intFromPtr(&thunkVariantInit) },
        .{ "VariantClear", @intFromPtr(&thunkVariantClear) },
        .{ "VariantChangeType", @intFromPtr(&thunkVariantChangeType) },
        .{ "SafeArrayCreate", @intFromPtr(&thunkSafeArrayCreate) },
        .{ "SafeArrayCreateEx", @intFromPtr(&thunkSafeArrayCreateEx) },
        .{ "SafeArrayCreateVector", @intFromPtr(&thunkSafeArrayCreateVector) },
        .{ "SafeArrayDestroy", @intFromPtr(&thunkSafeArrayDestroy) },
        .{ "SafeArrayGetDim", @intFromPtr(&thunkSafeArrayGetDim) },
        .{ "SafeArrayGetLBound", @intFromPtr(&thunkSafeArrayGetLBound) },
        .{ "SafeArrayGetUBound", @intFromPtr(&thunkSafeArrayGetUBound) },
        .{ "SafeArrayAccessData", @intFromPtr(&thunkSafeArrayAccessData) },
        .{ "SafeArrayUnaccessData", @intFromPtr(&thunkSafeArrayUnaccessData) },
        .{ "SafeArrayPutElement", @intFromPtr(&thunkSafeArrayPutElement) },
        .{ "GetErrorInfo", @intFromPtr(&thunkGetErrorInfo) },
        .{ "SetErrorInfo", @intFromPtr(&thunkSetErrorInfo) },
        // Shell32, Shlwapi, Version, Crypt32, DbgHelp
        .{ "CommandLineToArgvW", @intFromPtr(&thunkCommandLineToArgvW) },
        .{ "SHGetKnownFolderPath", @intFromPtr(&thunkSHGetKnownFolderPath) },
        .{ "SHFileOperationW", @intFromPtr(&thunkSHFileOperationW) },
        .{ "ShellExecuteW", @intFromPtr(&thunkShellExecuteW) },
        .{ "PathCanonicalizeW", @intFromPtr(&thunkPathCanonicalizeW) },
        .{ "SHDeleteKeyW", @intFromPtr(&thunkSHDeleteKeyW) },
        .{ "GetFileVersionInfoSizeA", @intFromPtr(&thunkGetFileVersionInfoSizeA) },
        .{ "GetFileVersionInfoSizeW", @intFromPtr(&thunkGetFileVersionInfoSizeW) },
        .{ "GetFileVersionInfoA", @intFromPtr(&thunkGetFileVersionInfoA) },
        .{ "GetFileVersionInfoW", @intFromPtr(&thunkGetFileVersionInfoW) },
        .{ "VerQueryValueA", @intFromPtr(&thunkVerQueryValueA) },
        .{ "VerQueryValueW", @intFromPtr(&thunkVerQueryValueW) },
        .{ "CertOpenStore", @intFromPtr(&thunkCertOpenStore) },
        .{ "CertCloseStore", @intFromPtr(&thunkCertCloseStore) },
        .{ "CertAddEncodedCertificateToStore", @intFromPtr(&thunkCertAddEncodedCertificateToStore) },
        .{ "CertFreeCertificateContext", @intFromPtr(&thunkCertFreeCertificateContext) },
        .{ "CertGetCertificateChain", @intFromPtr(&thunkCertGetCertificateChain) },
        .{ "CertFreeCertificateChain", @intFromPtr(&thunkCertFreeCertificateChain) },
        .{ "CertVerifyCertificateChainPolicy", @intFromPtr(&thunkCertVerifyCertificateChainPolicy) },
        .{ "SymInitialize", @intFromPtr(&thunkSymInitialize) },
        .{ "SymFromAddr", @intFromPtr(&thunkSymFromAddr) },
        .{ "SymRegisterFunctionEntryCallback64", @intFromPtr(&thunkSymRegisterFunctionEntryCallback64) },
    };
    inline for (map) |entry| {
        if (std.mem.eql(u8, func_name, entry[0])) return entry[1];
    }
    return null;
}

pub fn resolveOrdinal(dll_name: []const u8, ordinal: u16) ?usize {
    var base = dll_name;
    if (std.mem.lastIndexOfAny(u8, base, "/\\")) |sep| base = base[sep + 1 ..];
    if (base.len >= 4 and asciiEqlIgnoreCase(base[base.len - 4 ..], ".dll")) {
        base = base[0 .. base.len - 4];
    }
    if (asciiEqlIgnoreCase(base, "oleaut32")) {
        return switch (ordinal) {
            2 => @intFromPtr(&thunkSysAllocString),
            6 => @intFromPtr(&thunkSysFreeString),
            7 => @intFromPtr(&thunkSysStringLen),
            8 => @intFromPtr(&thunkVariantInit),
            9 => @intFromPtr(&thunkVariantClear),
            12 => @intFromPtr(&thunkVariantChangeType),
            15 => @intFromPtr(&thunkSafeArrayCreate),
            16 => @intFromPtr(&thunkSafeArrayDestroy),
            17 => @intFromPtr(&thunkSafeArrayGetDim),
            19 => @intFromPtr(&thunkSafeArrayGetUBound),
            20 => @intFromPtr(&thunkSafeArrayGetLBound),
            23 => @intFromPtr(&thunkSafeArrayAccessData),
            24 => @intFromPtr(&thunkSafeArrayUnaccessData),
            26 => @intFromPtr(&thunkSafeArrayPutElement),
            77 => @intFromPtr(&thunkSafeArrayCreateVector),
            200 => @intFromPtr(&thunkGetErrorInfo),
            201 => @intFromPtr(&thunkSetErrorInfo),
            411 => @intFromPtr(&thunkSafeArrayCreateEx),
            else => null,
        };
    }
    return null;
}

// ============================================================================
// Unit Tests
// ============================================================================

var g_test_onexit_sum: u32 = 0;
fn testOnExitA() callconv(win64_cc) c_int {
    g_test_onexit_sum = g_test_onexit_sum * 10 + 1;
    return 0;
}
fn testOnExitB() callconv(win64_cc) c_int {
    g_test_onexit_sum = g_test_onexit_sum * 10 + 2;
    return 0;
}

test "unity_core_thunks SLIST push, pop, flush" {
    var head: SListHeader = .{};
    thunkInitializeSListHead(&head);
    var e1: SListEntry = .{};
    var e2: SListEntry = .{};
    var e3: SListEntry = .{};

    try std.testing.expect(thunkInterlockedPushEntrySList(&head, &e1) == null);
    try std.testing.expectEqual(@as(?*SListEntry, &e1), thunkInterlockedPushEntrySList(&head, &e2));
    try std.testing.expectEqual(@as(?*SListEntry, &e2), thunkInterlockedPushEntrySList(&head, &e3));
    try std.testing.expectEqual(@as(?*SListEntry, &e3), thunkInterlockedPopEntrySList(&head));

    const flushed = thunkInterlockedFlushSList(&head);
    try std.testing.expectEqual(@as(?*SListEntry, &e2), flushed);
    try std.testing.expectEqual(@as(?*SListEntry, &e1), flushed.?.Next);
    try std.testing.expect(thunkInterlockedPopEntrySList(&head) == null);
}

test "unity_core_thunks HSTRING, BSTR, SafeArray, and GUID formatting" {
    // HSTRING create / raw buffer / duplicate / compare / delete
    const w_hello = [_:0]u16{ 'H', 'e', 'l', 'l', 'o' };
    const w_world = [_:0]u16{ 'W', 'o', 'r', 'l', 'd' };
    var hs1: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, thunkWindowsCreateString(&w_hello, 5, &hs1));
    try std.testing.expect(hs1 != null);

    var raw_len: u32 = 0;
    const raw_ptr = thunkWindowsGetStringRawBuffer(hs1, &raw_len);
    try std.testing.expectEqual(@as(u32, 5), raw_len);
    try std.testing.expectEqual(@as(u16, 'H'), raw_ptr[0]);

    var hs_ref_hdr: HStringHeader = .{};
    var hs2: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, thunkWindowsCreateStringReference(&w_world, 5, &hs_ref_hdr, &hs2));
    var cmp_res: i32 = 0;
    try std.testing.expectEqual(S_OK, thunkWindowsCompareStringOrdinal(hs1, hs2, &cmp_res));
    try std.testing.expectEqual(@as(i32, -1), cmp_res);

    var hs_dup: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, thunkWindowsDuplicateString(hs1, &hs_dup));
    try std.testing.expectEqual(S_OK, thunkWindowsDeleteString(hs_dup));
    try std.testing.expectEqual(S_OK, thunkWindowsDeleteString(hs1));
    try std.testing.expectEqual(S_OK, thunkWindowsDeleteString(hs2));

    // BSTR + OLEAUT32 ordinals
    const bstr = thunkSysAllocString(&w_hello).?;
    try std.testing.expectEqual(@as(u32, 5), thunkSysStringLen(bstr));
    thunkSysFreeString(bstr);
    try std.testing.expectEqual(@intFromPtr(&thunkSysAllocString), resolveOrdinal("OLEAUT32.dll", 2).?);
    try std.testing.expectEqual(@intFromPtr(&thunkSafeArrayCreateEx), resolveOrdinal("oleaut32", 411).?);

    // SafeArray vector put/access
    const sa = thunkSafeArrayCreateVector(VT_I4, 0, 4).?;
    defer _ = thunkSafeArrayDestroy(sa);
    try std.testing.expectEqual(@as(u32, 1), thunkSafeArrayGetDim(sa));
    var lb: i32 = -1;
    var ub: i32 = -1;
    try std.testing.expectEqual(S_OK, thunkSafeArrayGetLBound(sa, 1, &lb));
    try std.testing.expectEqual(S_OK, thunkSafeArrayGetUBound(sa, 1, &ub));
    try std.testing.expectEqual(@as(i32, 0), lb);
    try std.testing.expectEqual(@as(i32, 3), ub);
    const val: i32 = 12345;
    const idx = [1]i32{2};
    try std.testing.expectEqual(S_OK, thunkSafeArrayPutElement(sa, &idx, &val));
    var pdata: ?*anyopaque = null;
    try std.testing.expectEqual(S_OK, thunkSafeArrayAccessData(sa, &pdata));
    const arr: [*]const i32 = @ptrCast(@alignCast(pdata.?));
    try std.testing.expectEqual(@as(i32, 12345), arr[2]);
    try std.testing.expectEqual(S_OK, thunkSafeArrayUnaccessData(sa));

    // StringFromGUID2
    const g = desktop_thunks.Guid{
        .data1 = 0x12345678,
        .data2 = 0x9ABC,
        .data3 = 0xDEF0,
        .data4 = .{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88 },
    };
    var gbuf: [40]u16 = @splat(0);
    try std.testing.expectEqual(@as(i32, 39), thunkStringFromGUID2(&g, &gbuf, 40));
    try std.testing.expectEqual(@as(u16, '{'), gbuf[0]);
    try std.testing.expectEqual(@as(u16, '}'), gbuf[37]);
}

test "unity_core_thunks CommandLineToArgvW, time conversion, CryptoAPI SHA-256, onexit, and FindFirstFileW" {
    // CommandLineToArgvW
    const cmd = [_:0]u16{ 'g', 'a', 'm', 'e', '.', 'e', 'x', 'e', ' ', '"', 'a', ' ', 'b', '"', ' ', '-', 'x' };
    var argc: i32 = 0;
    const argv = thunkCommandLineToArgvW(&cmd, &argc).?;
    defer _ = win32_deep_thunks.thunkLocalFree(@ptrCast(argv));
    try std.testing.expectEqual(@as(i32, 3), argc);
    try std.testing.expectEqual(@as(u16, 'a'), argv[1][0]);
    try std.testing.expectEqual(@as(u16, ' '), argv[1][1]);
    try std.testing.expectEqual(@as(u16, 'b'), argv[1][2]);
    try std.testing.expectEqual(@as(u16, '-'), argv[2][0]);

    // SystemTime <-> FileTime round-trip
    const st_in = SystemTime{
        .wYear = 2026,
        .wMonth = 11,
        .wDay = 29,
        .wHour = 14,
        .wMinute = 35,
        .wSecond = 42,
        .wMilliseconds = 500,
    };
    var ft: FileTime = .{};
    try std.testing.expectEqual(@as(i32, 1), thunkSystemTimeToFileTime(&st_in, &ft));
    var st_out: SystemTime = .{};
    try std.testing.expectEqual(@as(i32, 1), thunkFileTimeToSystemTime(&ft, &st_out));
    try std.testing.expectEqual(st_in.wYear, st_out.wYear);
    try std.testing.expectEqual(st_in.wMonth, st_out.wMonth);
    try std.testing.expectEqual(st_in.wDay, st_out.wDay);
    try std.testing.expectEqual(st_in.wHour, st_out.wHour);
    try std.testing.expectEqual(st_in.wMinute, st_out.wMinute);
    try std.testing.expectEqual(st_in.wSecond, st_out.wSecond);
    try std.testing.expectEqual(st_in.wMilliseconds, st_out.wMilliseconds);

    // CryptoAPI SHA-256
    var prov: usize = 0;
    try std.testing.expectEqual(@as(i32, 1), thunkCryptAcquireContextW(&prov, null, null, 24, 0));
    var hhash: usize = 0;
    try std.testing.expectEqual(@as(i32, 1), thunkCryptCreateHash(prov, 0x800C, 0, 0, &hhash));
    try std.testing.expectEqual(@as(i32, 1), thunkCryptHashData(hhash, "vodka", 5, 0));
    var digest: [32]u8 = undefined;
    var dlen: u32 = 32;
    try std.testing.expectEqual(@as(i32, 1), thunkCryptGetHashParam(hhash, 2, &digest, &dlen, 0));
    var expected: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash("vodka", &expected, .{});
    try std.testing.expectEqualSlices(u8, &expected, &digest);
    try std.testing.expectEqual(@as(i32, 1), thunkCryptDestroyHash(hhash));

    // GlobalAlloc / GlobalSize / GlobalFree
    const gm = thunkGlobalAlloc(0x40, 128).?;
    try std.testing.expectEqual(@as(usize, 128), thunkGlobalSize(gm));
    try std.testing.expect(thunkGlobalFree(gm) == null);

    // onexit table LIFO execution
    g_test_onexit_sum = 0;
    var tbl: OnExitTable = .{};
    try std.testing.expectEqual(@as(c_int, 0), thunkInitializeOnExitTable(&tbl));
    try std.testing.expectEqual(@as(c_int, 0), thunkRegisterOnExitFunction(&tbl, &testOnExitA));
    try std.testing.expectEqual(@as(c_int, 0), thunkRegisterOnExitFunction(&tbl, &testOnExitB));
    try std.testing.expectEqual(@as(c_int, 0), thunkExecuteOnExitTable(&tbl));
    try std.testing.expectEqual(@as(u32, 21), g_test_onexit_sum);

    // FindFirstFileW on Z:\tmp\*
    const tmp_pat = [_:0]u16{ 'Z', ':', '\\', 't', 'm', 'p', '\\', '*' };
    var fdata: Win32FindDataW = .{};
    const fh = thunkFindFirstFileW(&tmp_pat, &fdata);
    try std.testing.expect(fh != INVALID_HANDLE_VALUE);
    try std.testing.expectEqual(@as(i32, 1), thunkFindClose(fh));

    // VerifyVersionInfoW (Windows 10.0 >= 10.0)
    const osv = OsVersionInfoExW{ .dwOSVersionInfoSize = @sizeOf(OsVersionInfoExW), .dwMajorVersion = 10, .dwMinorVersion = 0 };
    var cm: u64 = 0;
    cm = thunkVerSetConditionMask(cm, 0x02, 3); // VER_MAJORVERSION >=
    cm = thunkVerSetConditionMask(cm, 0x01, 3); // VER_MINORVERSION >=
    try std.testing.expectEqual(@as(i32, 1), thunkVerifyVersionInfoW(&osv, 0x03, cm));
}

test "win32_base_thunks resolves all required exports, domains, ordinals, CPU topology, strings, and paths" {
    const kernel_advapi_names = [_][]const u8{
        // Kernel32
        "AttachConsole", "CancelIo", "CompareStringEx", "CompareStringW", "CopyFile2",
        "CopyFileExW", "CopyFileW", "CreateEventExW", "CreateMutexA", "CreateSemaphoreExW",
        "CreateToolhelp32Snapshot", "CreateWaitableTimerA", "CreateWaitableTimerExW", "DebugBreak",
        "DeleteProcThreadAttributeList", "DeleteVolumeMountPointW", "EnumSystemLocalesA", "EnumSystemLocalesW", "ExitThread",
        "ExpandEnvironmentStringsW", "FatalAppExitA", "FatalAppExitW", "FileTimeToSystemTime", "FindFirstFileExW", "FindFirstFileW",
        "FindNextFileW", "FindClose", "FreeEnvironmentStringsW", "FreeLibraryAndExitThread",
        "GetCPInfo", "GetConsoleCP", "GetConsoleOutputCP", "GetCurrentDirectoryW", "GetDateFormatW",
        "GetDiskFreeSpaceExW", "GetDriveTypeW", "GetDynamicTimeZoneInformation", "GetEnvironmentStringsW",
        "GetErrorMode", "GetFileAttributesExW", "GetFileInformationByHandle", "GetFileInformationByHandleEx",
        "GetFullPathNameW", "GetLocalTime", "GetLocaleInfoEx", "GetLocaleInfoW", "GetLogicalDrives",
        "GetLogicalProcessorInformationEx", "GetLongPathNameW", "GetOverlappedResult", "GetStartupInfoA",
        "GetStartupInfoW", "GetStringTypeW", "GetSystemDirectoryA", "GetSystemDirectoryW",
        "GetSystemPowerStatus", "GetSystemTime", "GetSystemTimes", "GetTempFileNameW",
        "GetThreadContext", "GetThreadDescription", "GetThreadLocale", "GetTimeFormatW",
        "GetTimeZoneInformation", "GetTimeZoneInformationForYear", "GetUserDefaultLCID",
        "GetUserDefaultLocaleName", "GetWindowsDirectoryW", "GlobalAlloc", "GlobalFree",
        "GlobalLock", "GlobalSize", "GlobalUnlock", "HeapQueryInformation", "HeapSize",
        "InitializeProcThreadAttributeList", "InitializeSListHead", "InterlockedFlushSList",
        "InterlockedPopEntrySList", "InterlockedPushEntrySList", "IsDBCSLeadByte", "IsDBCSLeadByteEx", "IsDebuggerPresent",
        "K32GetProcessMemoryInfo", "LCMapStringEx", "LCMapStringW", "LocalReAlloc",
        "MoveFileExW", "OpenFileMappingW", "OpenProcess", "OpenThread", "PeekNamedPipe",
        "Process32First", "Process32Next", "Module32First", "Module32Next",
        "Module32FirstW", "Module32NextW", "ReadConsoleW", "ReadProcessMemory", "WriteProcessMemory",
        "RemoveDirectoryW", "ReplaceFileW", "ResumeThread", "RtlCaptureStackBackTrace",
        "RtlPcToFileHeader", "SetDllDirectoryW", "SetErrorMode",
        "SetFileAttributesW", "SetFileInformationByHandle", "SetFileTime", "SetHandleInformation",
        "SetStdHandle", "SetThreadAffinityMask", "SetThreadErrorMode", "SetWaitableTimer",
        "SleepEx", "SuspendThread", "SystemTimeToFileTime", "SystemTimeToTzSpecificLocalTime",
        "Thread32First", "Thread32Next", "UnhandledExceptionFilter", "UpdateProcThreadAttribute",
        "VerSetConditionMask", "VerifyVersionInfoW", "WaitForMultipleObjectsEx",
        "WaitForSingleObjectEx", "lstrcmpW",
        // Advapi32
        "CryptAcquireContextW", "CryptCreateHash", "CryptDestroyHash", "CryptGetHashParam",
        "CryptHashData", "CryptReleaseContext", "EnumDynamicTimeZoneInformation",
        "EnumerateTraceGuidsEx", "EventActivityIdControl", "EventRegister", "EventSetInformation",
        "EventUnregister", "EventWrite", "EventWriteEx", "EventWriteString", "EventWriteTransfer",
        "GetDynamicTimeZoneInformationEffectiveYears", "GetSidSubAuthority", "GetTokenInformation",
        "OpenProcessToken", "RegCreateKeyW",
        // Version, Crypt32, DbgHelp
        "GetFileVersionInfoSizeA", "GetFileVersionInfoSizeW",
        "GetFileVersionInfoA", "GetFileVersionInfoW", "VerQueryValueA", "VerQueryValueW",
        "CertOpenStore", "CertCloseStore", "CertAddEncodedCertificateToStore",
        "CertFreeCertificateContext", "CertGetCertificateChain", "CertFreeCertificateChain",
        "CertVerifyCertificateChainPolicy", "SymInitialize", "SymFromAddr",
        "SymRegisterFunctionEntryCallback64",
    };
    for (kernel_advapi_names) |sym| {
        try std.testing.expect(resolveForDomain(.kernel_advapi_sys, sym) != null);
    }

    const com_shell_names = [_][]const u8{
        // WinRT
        "RoInitialize", "RoUninitialize", "RoActivateInstance", "RoGetActivationFactory",
        "RoGetBufferMarshaler", "GetRestrictedErrorInfo", "RoSetErrorReportingFlags",
        "RoOriginateLanguageException", "WindowsCreateString", "WindowsCreateStringReference",
        "WindowsDeleteString", "WindowsDuplicateString", "WindowsGetStringRawBuffer",
        "WindowsCompareStringOrdinal",
        // OLE32
        "CoCreateFreeThreadedMarshaler", "CoCreateInstance", "CoGetApartmentType",
        "CoSetProxyBlanket", "PropVariantClear", "PropVariantCopy", "RoGetAgileReference",
        "StringFromGUID2",
        // OLEAUT32
        "SysAllocString", "SysFreeString", "SysStringLen", "VariantInit", "VariantClear",
        "VariantChangeType", "SafeArrayCreate", "SafeArrayDestroy", "SafeArrayGetDim",
        "SafeArrayGetUBound", "SafeArrayGetLBound", "SafeArrayAccessData",
        "SafeArrayUnaccessData", "SafeArrayPutElement", "SafeArrayCreateVector",
        "GetErrorInfo", "SetErrorInfo", "SafeArrayCreateEx",
        // Shell32, Shlwapi
        "CommandLineToArgvW", "SHGetKnownFolderPath", "SHFileOperationW", "ShellExecuteW",
        "PathCanonicalizeW", "SHDeleteKeyW",
    };
    for (com_shell_names) |sym| {
        try std.testing.expect(resolveForDomain(.ole_com_shell, sym) != null);
    }

    const crt_names = [_][]const u8{
        "_callnewh", "_initialize_onexit_table", "_register_onexit_function",
        "_execute_onexit_table", "_invalid_parameter_noinfo", "_invalid_parameter_noinfo_noreturn",
        "_seh_filter_dll", "iswspace",
        "_CxxThrowException", "__std_exception_copy", "__std_exception_destroy",
        "__std_terminate", "__std_type_info_destroy_list", "__CxxFrameHandler4",
        "?_Xlength_error@std@@YAXPEBD@Z",
    };
    for (crt_names) |sym| {
        try std.testing.expect(resolveForDomain(.crt, sym) != null);
    }

    const ntdll_names = [_][]const u8{
        "RtlGetVersion", "RtlVerifyVersionInfo", "RtlGetDeviceFamilyInfoEnum",
        "RtlCaptureStackBackTrace", "RtlPcToFileHeader", "iswspace",
    };
    for (ntdll_names) |sym| {
        try std.testing.expect(resolveForDomain(.ntdll, sym) != null);
    }

    const oleaut_ordinals = [_]u16{ 2, 6, 7, 8, 9, 12, 15, 16, 17, 19, 20, 23, 24, 26, 77, 200, 201, 411 };
    for (oleaut_ordinals) |ord| {
        try std.testing.expect(resolveOrdinal("oleaut32.dll", ord) != null);
    }

    // CPU topology query
    var topo_len: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), thunkGetLogicalProcessorInformationEx(0, null, &topo_len));
    try std.testing.expect(topo_len >= @sizeOf(ProcessorRelationshipEx));
    const topo_buf = try std.testing.allocator.alloc(u8, topo_len);
    defer std.testing.allocator.free(topo_buf);
    try std.testing.expectEqual(@as(i32, 1), thunkGetLogicalProcessorInformationEx(0, topo_buf.ptr, &topo_len));

    // CompareStringW & LCMapStringW
    const a_w = [_:0]u16{ 'A', 'b', 'C' };
    const b_w = [_:0]u16{ 'a', 'B', 'c' };
    try std.testing.expectEqual(@as(i32, 2), thunkCompareStringW(0x0409, 1, &a_w, -1, &b_w, -1));
    var lo_w: [4]u16 = @splat(0);
    try std.testing.expectEqual(@as(i32, 4), thunkLCMapStringW(0x0409, 0x100, &a_w, -1, &lo_w, 4));
    try std.testing.expectEqual(@as(u16, 'a'), lo_w[0]);
    try std.testing.expectEqual(@as(u16, 'c'), lo_w[2]);

    // GetFullPathNameW canonicalization
    const rel_w = [_:0]u16{ 'C', ':', '\\', 'a', '\\', 'b', '\\', '.', '.', '\\', 'c', '.', 't', 'x', 't' };
    var full_w: [64]u16 = @splat(0);
    var file_part: ?[*]u16 = null;
    const flen = thunkGetFullPathNameW(&rel_w, 64, &full_w, &file_part);
    try std.testing.expectEqual(@as(u32, 10), flen); // C:\a\c.txt
    try std.testing.expect(file_part != null);
    try std.testing.expectEqual(@as(u16, 'c'), file_part.?[0]);

    // TokenUser + GetSidSubAuthority
    var tok_buf: [64]u8 align(8) = @splat(0);
    var tok_len: u32 = 64;
    try std.testing.expectEqual(@as(i32, 1), thunkGetTokenInformation(0x4F20, 1, &tok_buf, 64, &tok_len));
    const tu: *const TokenUserLayout = @ptrCast(&tok_buf);
    const sub1 = thunkGetSidSubAuthority(tu.Sid, 1).?;
    try std.testing.expectEqual(@as(u32, 1000), sub1.*);
}

var g_test_qwi_done = std.atomic.Value(u32).init(0);
fn testQueueUserWorkItemCb(ctx: ?*anyopaque) callconv(win64_cc) u32 {
    const val: u32 = if (ctx) |p| @intCast(@intFromPtr(p)) else 0;
    g_test_qwi_done.store(val, .release);
    return 0;
}

test "unity_core_thunks Phase 1 universal kernel32 and ntdll thunks" {
    const syms = [_][]const u8{
        "QueueUserWorkItem",
        "FreeLibraryWhenCallbackReturns",
        "SetPriorityClass",
        "SetHandleCount",
        "GetFileAttributesExA",
        "GetDateFormatA",
        "GetTimeFormatA",
        "RtlGetVersion",
        "RtlVerifyVersionInfo",
        "RtlGetDeviceFamilyInfoEnum",
    };
    for (syms) |sym| {
        try std.testing.expect(resolve(sym) != null);
    }

    // SetPriorityClass / SetHandleCount / FreeLibraryWhenCallbackReturns
    try std.testing.expectEqual(@as(i32, 1), thunkSetPriorityClass(0, 0x20));
    try std.testing.expectEqual(@as(u32, 64), thunkSetHandleCount(64));
    thunkFreeLibraryWhenCallbackReturns(null, 0);

    // GetFileAttributesExA on Z:\tmp
    var attr: Win32FileAttributeData = .{};
    try std.testing.expectEqual(@as(i32, 1), thunkGetFileAttributesExA("Z:\\tmp", 0, &attr));
    try std.testing.expect((attr.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0);

    // GetDateFormatA / GetTimeFormatA
    const st = SystemTime{
        .wYear = 2026,
        .wMonth = 11,
        .wDay = 30,
        .wHour = 9,
        .wMinute = 5,
        .wSecond = 7,
    };
    var dbuf: [16]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 11), thunkGetDateFormatA(0x0409, 0, &st, null, &dbuf, 16));
    try std.testing.expectEqualStrings("11/30/2026", dbuf[0..10]);
    var tbuf: [16]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 9), thunkGetTimeFormatA(0x0409, 0, &st, null, &tbuf, 16));
    try std.testing.expectEqualStrings("09:05:07", tbuf[0..8]);

    // RtlGetVersion (both base and Ex sizes) & RtlVerifyVersionInfo
    var osv_base = OsVersionInfoW{ .dwOSVersionInfoSize = @sizeOf(OsVersionInfoW) };
    try std.testing.expectEqual(@as(i32, 0), thunkRtlGetVersion(&osv_base));
    try std.testing.expectEqual(@as(u32, 10), osv_base.dwMajorVersion);
    try std.testing.expectEqual(@as(u32, 19045), osv_base.dwBuildNumber);

    var osv_ex = OsVersionInfoExW{ .dwOSVersionInfoSize = @sizeOf(OsVersionInfoExW) };
    try std.testing.expectEqual(@as(i32, 0), thunkRtlGetVersion(@ptrCast(&osv_ex)));
    try std.testing.expectEqual(@as(u8, 1), osv_ex.wProductType);

    var cm: u64 = 0;
    cm = thunkVerSetConditionMask(cm, 0x02, 3); // VER_MAJORVERSION >=
    try std.testing.expectEqual(@as(i32, 0), thunkRtlVerifyVersionInfo(&osv_ex, 0x02, cm));

    // RtlGetDeviceFamilyInfoEnum
    var uap: u64 = 0;
    var fam: u32 = 0;
    var form: u32 = 99;
    thunkRtlGetDeviceFamilyInfoEnum(&uap, &fam, &form);
    try std.testing.expect(uap != 0);
    try std.testing.expectEqual(@as(u32, 3), fam);
    try std.testing.expectEqual(@as(u32, 0), form);

    // QueueUserWorkItem
    g_test_qwi_done.store(0, .release);
    try std.testing.expectEqual(@as(i32, 1), thunkQueueUserWorkItem(@ptrCast(&testQueueUserWorkItemCb), @ptrFromInt(0xCAFE), 0));
    var spins: usize = 0;
    while (g_test_qwi_done.load(.acquire) != 0xCAFE and spins < 200) : (spins += 1) {
        os_thunks.thunkSleep(5);
    }
    try std.testing.expectEqual(@as(u32, 0xCAFE), g_test_qwi_done.load(.acquire));
}

test "game-sequence replay regression: registered games and planned FromSoftware startup APIs" {
    const game_fixes = @import("game_fixes.zig");
    const msvcp_win32_thunks = @import("msvcp_win32_thunks.zig");
    const ucrt_sys_thunks = @import("ucrt_sys_thunks.zig");
    const net_input_thunks = @import("net_input_thunks.zig");

    // 1. Existing registered titles: verify isolated profiles + per-DLL domain resolution remain intact.
    const registered_titles = [_]struct { appid: []const u8, exe: []const u8 }{
        .{ .appid = "2379780", .exe = "Balatro.exe" },
        .{ .appid = "739630", .exe = "Phasmophobia.exe" },
        .{ .appid = "548430", .exe = "FSD-Win64-Shipping.exe" },
        .{ .appid = "2784470", .exe = "9 Kings.exe" },
    };
    for (registered_titles) |t| {
        const prof = game_fixes.games.resolve(t.appid, t.exe);
        try std.testing.expectEqualStrings(t.appid, prof.appid);
        // Core kernel32 CPU/topology symbols must resolve strictly in kernel_advapi_sys, never crt/ole.
        try std.testing.expect(resolveForDomain(.kernel_advapi_sys, "GetLogicalProcessorInformationEx") != null);
        try std.testing.expect(resolveForDomain(.kernel_advapi_sys, "GetSystemCpuSetInformation") != null);
        try std.testing.expect(resolveForDomain(.kernel_advapi_sys, "SetProcessDefaultCpuSets") != null);
        try std.testing.expect(resolveForDomain(.kernel_advapi_sys, "SetThreadSelectedCpuSets") != null);
        try std.testing.expect(resolveForDomain(.kernel_advapi_sys, "SetThreadAffinityMask") != null);
        try std.testing.expect(win32_deep_thunks.resolveForDomain(.kernel_advapi_sys, "GetEnabledXStateFeatures") != null);
        try std.testing.expectEqual(@as(?usize, null), resolveForDomain(.crt, "GetSystemCpuSetInformation"));
        try std.testing.expectEqual(@as(?usize, null), resolveForDomain(.ole_com_shell, "SetThreadSelectedCpuSets"));
    }

    // 2. Planned FromSoftware titles (Sekiro 814380, Dark Souls III 374320, Elden Ring 1245620):
    //    Replay startup CPU topology, XSTATE, affinity, CPU set, and XInput gamepad sequences.
    const planned_fromsoft = [_]struct { appid: []const u8, exe: []const u8 }{
        .{ .appid = "814380", .exe = "sekiro.exe" },
        .{ .appid = "374320", .exe = "DarkSoulsIII.exe" },
        .{ .appid = "1245620", .exe = "eldenring.exe" },
    };
    for (planned_fromsoft) |t| {
        _ = game_fixes.games.resolve(t.appid, t.exe);

        var si = std.mem.zeroes(win32_deep_thunks.SystemInfo);
        win32_deep_thunks.thunkGetSystemInfo(&si);
        try std.testing.expect(si.dwNumberOfProcessors >= 1);
        try std.testing.expect(si.dwActiveProcessorMask != 0);
        try std.testing.expect(si.wProcessorLevel >= 6);

        if (builtin.cpu.arch == .x86_64) {
            try std.testing.expect((win32_deep_thunks.thunkGetEnabledXStateFeatures() & 0x3) == 0x3);
        }

        // GetLogicalProcessorInformationEx(RelationAll)
        var ex_len: u32 = 0;
        try std.testing.expectEqual(@as(i32, 0), thunkGetLogicalProcessorInformationEx(cpu_topology.RELATION_ALL, null, &ex_len));
        try std.testing.expect(ex_len >= @sizeOf(cpu_topology.ProcessorRelationshipEx));
        const ex_buf = try std.testing.allocator.alloc(u8, ex_len);
        defer std.testing.allocator.free(ex_buf);
        try std.testing.expectEqual(@as(i32, 1), thunkGetLogicalProcessorInformationEx(cpu_topology.RELATION_ALL, ex_buf.ptr, &ex_len));

        // Legacy GetLogicalProcessorInformation
        var leg_len: u32 = 0;
        try std.testing.expectEqual(@as(i32, 0), msvcp_win32_thunks.thunkGetLogicalProcessorInformation(null, &leg_len));
        try std.testing.expect(leg_len >= @sizeOf(cpu_topology.SystemLogicalProcessorInformation));
        const leg_buf = try std.testing.allocator.alloc(u8, leg_len);
        defer std.testing.allocator.free(leg_buf);
        try std.testing.expectEqual(@as(i32, 1), msvcp_win32_thunks.thunkGetLogicalProcessorInformation(leg_buf.ptr, &leg_len));

        // GetSystemCpuSetInformation + SetThreadSelectedCpuSets + SetProcessDefaultCpuSets
        var cs_len: u32 = 0;
        try std.testing.expectEqual(@as(i32, 0), thunkGetSystemCpuSetInformation(null, 0, &cs_len, 0, 0));
        try std.testing.expect(cs_len >= @sizeOf(cpu_topology.SystemCpuSetInformation));
        const cs_buf = try std.testing.allocator.alignedAlloc(u8, .@"8", cs_len);
        defer std.testing.allocator.free(cs_buf);
        try std.testing.expectEqual(@as(i32, 1), thunkGetSystemCpuSetInformation(cs_buf.ptr, cs_len, &cs_len, 0, 0));
        const first_set: *const cpu_topology.SystemCpuSetInformation = @ptrCast(cs_buf.ptr);

        var pmask: usize = 0;
        var smask: usize = 0;
        try std.testing.expectEqual(@as(i32, 1), msvcp_win32_thunks.thunkGetProcessAffinityMask(0, &pmask, &smask));
        try std.testing.expect(pmask != 0 and smask != 0);

        const prev_aff = thunkSetThreadAffinityMask(std.math.maxInt(usize) - 1, pmask);
        try std.testing.expect(prev_aff != 0);
        const set_ids = [_]u32{first_set.Id};
        try std.testing.expectEqual(@as(i32, 1), thunkSetThreadSelectedCpuSets(std.math.maxInt(usize) - 1, &set_ids, 1));
        try std.testing.expectEqual(@as(i32, 1), thunkSetProcessDefaultCpuSets(0, null, 0));
        _ = thunkSetThreadAffinityMask(std.math.maxInt(usize) - 1, pmask);
        try std.testing.expect(ucrt_sys_thunks.thunkGetCurrentProcessorNumber() < 1024);

        // XInput dispatch domain verification
        try std.testing.expect(net_input_thunks.resolveForDomain(.xinput_hid, "XInputGetState") != null);
        try std.testing.expect(net_input_thunks.resolveForDomain(.xinput_hid, "XInputSetState") != null);
        try std.testing.expect(net_input_thunks.resolveForDomain(.xinput_hid, "XInputGetCapabilities") != null);
    }
}
