// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Phase 2 NT & Win32 Base Core clean-room runtime engine.
// Shared across ntdll.dll, kernelbase.dll, and kernel32.dll with zero libc / OS syscall deps.
// Portable across x86_64-windows-gnu, x86-windows-gnu, aarch64-windows-gnu, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const win_cc = abi.win_cc;
pub const DllBool = abi.DllBool;

// ============================================================================
// Core Win32 / NT Primitive Types
// ============================================================================

pub const BOOL = i32;
pub const BOOLEAN = u8;
pub const BYTE = u8;
pub const WORD = u16;
pub const DWORD = u32;
pub const QWORD = u64;
pub const WCHAR = u16;
pub const LONG = i32;
pub const ULONG = u32;
pub const LONGLONG = i64;
pub const ULONGLONG = u64;
pub const NTSTATUS = u32;
pub const HANDLE = ?*anyopaque;
pub const PVOID = ?*anyopaque;
pub const SIZE_T = usize;
pub const LCID = u32;
pub const ATOM = u16;

// ============================================================================
// NTSTATUS Constants
// ============================================================================

pub const STATUS_SUCCESS: NTSTATUS = 0x00000000;
pub const STATUS_WAIT_0: NTSTATUS = 0x00000000;
pub const STATUS_ABANDONED_WAIT_0: NTSTATUS = 0x00000080;
pub const STATUS_USER_APC: NTSTATUS = 0x000000C0;
pub const STATUS_TIMEOUT: NTSTATUS = 0x00000102;
pub const STATUS_PENDING: NTSTATUS = 0x00000103;
pub const STATUS_OBJECT_NAME_EXISTS: NTSTATUS = 0x40000000;
pub const STATUS_BUFFER_OVERFLOW: NTSTATUS = 0x80000005;
pub const STATUS_NO_MORE_FILES: NTSTATUS = 0x80000006;
pub const STATUS_NO_MORE_ENTRIES: NTSTATUS = 0x8000001A;
pub const STATUS_UNSUCCESSFUL: NTSTATUS = 0xC0000001;
pub const STATUS_NOT_IMPLEMENTED: NTSTATUS = 0xC0000002;
pub const STATUS_INVALID_INFO_CLASS: NTSTATUS = 0xC0000003;
pub const STATUS_INFO_LENGTH_MISMATCH: NTSTATUS = 0xC0000004;
pub const STATUS_ACCESS_VIOLATION: NTSTATUS = 0xC0000005;
pub const STATUS_IN_PAGE_ERROR: NTSTATUS = 0xC0000006;
pub const STATUS_INVALID_HANDLE: NTSTATUS = 0xC0000008;
pub const STATUS_INVALID_PARAMETER: NTSTATUS = 0xC000000D;
pub const STATUS_NO_SUCH_DEVICE: NTSTATUS = 0xC000000E;
pub const STATUS_NO_SUCH_FILE: NTSTATUS = 0xC000000F;
pub const STATUS_INVALID_DEVICE_REQUEST: NTSTATUS = 0xC0000010;
pub const STATUS_END_OF_FILE: NTSTATUS = 0xC0000011;
pub const STATUS_WRONG_VOLUME: NTSTATUS = 0xC0000012;
pub const STATUS_NO_MEDIA_IN_DEVICE: NTSTATUS = 0xC0000013;
pub const STATUS_NONEXISTENT_SECTOR: NTSTATUS = 0xC0000015;
pub const STATUS_MORE_PROCESSING_REQUIRED: NTSTATUS = 0xC0000016;
pub const STATUS_NO_MEMORY: NTSTATUS = 0xC0000017;
pub const STATUS_CONFLICTING_ADDRESSES: NTSTATUS = 0xC0000018;
pub const STATUS_NOT_MAPPED_VIEW: NTSTATUS = 0xC0000019;
pub const STATUS_UNABLE_TO_FREE_VM: NTSTATUS = 0xC000001A;
pub const STATUS_INVALID_SYSTEM_SERVICE: NTSTATUS = 0xC000001C;
pub const STATUS_ILLEGAL_INSTRUCTION: NTSTATUS = 0xC000001D;
pub const STATUS_ALREADY_COMMITTED: NTSTATUS = 0xC0000021;
pub const STATUS_ACCESS_DENIED: NTSTATUS = 0xC0000022;
pub const STATUS_BUFFER_TOO_SMALL: NTSTATUS = 0xC0000023;
pub const STATUS_OBJECT_TYPE_MISMATCH: NTSTATUS = 0xC0000024;
pub const STATUS_NONCONTINUABLE_EXCEPTION: NTSTATUS = 0xC0000025;
pub const STATUS_INVALID_DISPOSITION: NTSTATUS = 0xC0000026;
pub const STATUS_UNWIND: NTSTATUS = 0xC0000027;
pub const STATUS_BAD_STACK: NTSTATUS = 0xC0000028;
pub const STATUS_INVALID_UNWIND_TARGET: NTSTATUS = 0xC0000029;
pub const STATUS_NOT_LOCKED: NTSTATUS = 0xC000002A;
pub const STATUS_PARITY_ERROR: NTSTATUS = 0xC000002B;
pub const STATUS_UNABLE_TO_DECOMMIT_VM: NTSTATUS = 0xC000002C;
pub const STATUS_NOT_COMMITTED: NTSTATUS = 0xC000002D;
pub const STATUS_OBJECT_NAME_INVALID: NTSTATUS = 0xC0000033;
pub const STATUS_OBJECT_NAME_NOT_FOUND: NTSTATUS = 0xC0000034;
pub const STATUS_OBJECT_NAME_COLLISION: NTSTATUS = 0xC0000035;
pub const STATUS_OBJECT_PATH_INVALID: NTSTATUS = 0xC0000039;
pub const STATUS_OBJECT_PATH_NOT_FOUND: NTSTATUS = 0xC000003A;
pub const STATUS_OBJECT_PATH_SYNTAX_BAD: NTSTATUS = 0xC000003B;
pub const STATUS_DATA_OVERRUN: NTSTATUS = 0xC000003C;
pub const STATUS_DATA_ERROR: NTSTATUS = 0xC000003E;
pub const STATUS_CRC_ERROR: NTSTATUS = 0xC000003F;
pub const STATUS_SECTION_TOO_BIG: NTSTATUS = 0xC0000040;
pub const STATUS_PORT_CONNECTION_REFUSED: NTSTATUS = 0xC0000041;
pub const STATUS_INVALID_PORT_HANDLE: NTSTATUS = 0xC0000042;
pub const STATUS_SHARING_VIOLATION: NTSTATUS = 0xC0000043;
pub const STATUS_QUOTA_EXCEEDED: NTSTATUS = 0xC0000044;
pub const STATUS_MUTANT_NOT_OWNED: NTSTATUS = 0xC0000046;
pub const STATUS_SEMAPHORE_LIMIT_EXCEEDED: NTSTATUS = 0xC0000047;
pub const STATUS_FILE_LOCK_CONFLICT: NTSTATUS = 0xC0000054;
pub const STATUS_LOCK_NOT_GRANTED: NTSTATUS = 0xC0000055;
pub const STATUS_DELETE_PENDING: NTSTATUS = 0xC0000056;
pub const STATUS_PRIVILEGE_NOT_HELD: NTSTATUS = 0xC0000061;
pub const STATUS_NO_SUCH_USER: NTSTATUS = 0xC0000064;
pub const STATUS_LOGON_FAILURE: NTSTATUS = 0xC000006D;
pub const STATUS_ACCOUNT_RESTRICTION: NTSTATUS = 0xC000006E;
pub const STATUS_PASSWORD_EXPIRED: NTSTATUS = 0xC0000071;
pub const STATUS_ACCOUNT_DISABLED: NTSTATUS = 0xC0000072;
pub const STATUS_NONE_MAPPED: NTSTATUS = 0xC0000073;
pub const STATUS_INVALID_IMAGE_FORMAT: NTSTATUS = 0xC000007B;
pub const STATUS_DISK_FULL: NTSTATUS = 0xC000007F;
pub const STATUS_FLOAT_DIVIDE_BY_ZERO: NTSTATUS = 0xC000008E;
pub const STATUS_FLOAT_OVERFLOW: NTSTATUS = 0xC0000091;
pub const STATUS_FLOAT_UNDERFLOW: NTSTATUS = 0xC0000093;
pub const STATUS_INTEGER_DIVIDE_BY_ZERO: NTSTATUS = 0xC0000094;
pub const STATUS_INTEGER_OVERFLOW: NTSTATUS = 0xC0000095;
pub const STATUS_PRIVILEGED_INSTRUCTION: NTSTATUS = 0xC0000096;
pub const STATUS_INSUFFICIENT_RESOURCES: NTSTATUS = 0xC000009A;
pub const STATUS_MEDIA_WRITE_PROTECTED: NTSTATUS = 0xC00000A2;
pub const STATUS_PIPE_NOT_AVAILABLE: NTSTATUS = 0xC00000AC;
pub const STATUS_INVALID_PIPE_STATE: NTSTATUS = 0xC00000AD;
pub const STATUS_PIPE_BUSY: NTSTATUS = 0xC00000AE;
pub const STATUS_PIPE_DISCONNECTED: NTSTATUS = 0xC00000B0;
pub const STATUS_FILE_IS_A_DIRECTORY: NTSTATUS = 0xC00000BA;
pub const STATUS_NOT_SUPPORTED: NTSTATUS = 0xC00000BB;
pub const STATUS_BAD_NETWORK_PATH: NTSTATUS = 0xC00000BE;
pub const STATUS_NETWORK_BUSY: NTSTATUS = 0xC00000BF;
pub const STATUS_DEV_NOT_EXIST: NTSTATUS = 0xC00000C0;
pub const STATUS_UNEXPECTED_NETWORK_ERROR: NTSTATUS = 0xC00000C4;
pub const STATUS_NETWORK_NAME_DELETED: NTSTATUS = 0xC00000C9;
pub const STATUS_NETWORK_ACCESS_DENIED: NTSTATUS = 0xC00000CA;
pub const STATUS_BAD_NETWORK_NAME: NTSTATUS = 0xC00000CC;
pub const STATUS_DIRECTORY_NOT_EMPTY: NTSTATUS = 0xC0000101;
pub const STATUS_NOT_A_DIRECTORY: NTSTATUS = 0xC0000103;
pub const STATUS_NAME_TOO_LONG: NTSTATUS = 0xC0000106;
pub const STATUS_CANCELLED: NTSTATUS = 0xC0000120;
pub const STATUS_CANNOT_DELETE: NTSTATUS = 0xC0000121;
pub const STATUS_DLL_NOT_FOUND: NTSTATUS = 0xC0000135;
pub const STATUS_ORDINAL_NOT_FOUND: NTSTATUS = 0xC0000138;
pub const STATUS_ENTRYPOINT_NOT_FOUND: NTSTATUS = 0xC0000139;
pub const STATUS_DLL_INIT_FAILED: NTSTATUS = 0xC0000142;
pub const STATUS_PIPE_BROKEN: NTSTATUS = 0xC000014B;
pub const STATUS_STACK_OVERFLOW: NTSTATUS = 0xC00000FD;
pub const STATUS_HANDLE_NOT_CLOSABLE: NTSTATUS = 0xC0000235;
pub const STATUS_NOT_FOUND: NTSTATUS = 0xC0000225;
pub const STATUS_RETRY: NTSTATUS = 0xC000022D;
pub const STATUS_REVISION_MISMATCH: NTSTATUS = 0xC0000059;
pub const STATUS_OBJECT_NO_LONGER_EXISTS: NTSTATUS = 0xC0190021;

// ============================================================================
// Win32 DOS Error Constants
// ============================================================================

pub const ERROR_SUCCESS: DWORD = 0;
pub const ERROR_INVALID_FUNCTION: DWORD = 1;
pub const ERROR_FILE_NOT_FOUND: DWORD = 2;
pub const ERROR_PATH_NOT_FOUND: DWORD = 3;
pub const ERROR_ACCESS_DENIED: DWORD = 5;
pub const ERROR_INVALID_HANDLE: DWORD = 6;
pub const ERROR_NOT_ENOUGH_MEMORY: DWORD = 8;
pub const ERROR_BAD_FORMAT: DWORD = 11;
pub const ERROR_OUTOFMEMORY: DWORD = 14;
pub const ERROR_NO_MORE_FILES: DWORD = 18;
pub const ERROR_WRITE_PROTECT: DWORD = 19;
pub const ERROR_NOT_READY: DWORD = 21;
pub const ERROR_CRC: DWORD = 23;
pub const ERROR_BAD_LENGTH: DWORD = 24;
pub const ERROR_SECTOR_NOT_FOUND: DWORD = 27;
pub const ERROR_GEN_FAILURE: DWORD = 31;
pub const ERROR_SHARING_VIOLATION: DWORD = 32;
pub const ERROR_LOCK_VIOLATION: DWORD = 33;
pub const ERROR_WRONG_DISK: DWORD = 34;
pub const ERROR_HANDLE_EOF: DWORD = 38;
pub const ERROR_NOT_SUPPORTED: DWORD = 50;
pub const ERROR_BAD_NETPATH: DWORD = 53;
pub const ERROR_NETWORK_BUSY: DWORD = 54;
pub const ERROR_DEV_NOT_EXIST: DWORD = 55;
pub const ERROR_UNEXP_NET_ERR: DWORD = 59;
pub const ERROR_NETNAME_DELETED: DWORD = 64;
pub const ERROR_NETWORK_ACCESS_DENIED: DWORD = 65;
pub const ERROR_BAD_NET_NAME: DWORD = 67;
pub const ERROR_FILE_EXISTS: DWORD = 80;
pub const ERROR_INVALID_PARAMETER: DWORD = 87;
pub const ERROR_BROKEN_PIPE: DWORD = 109;
pub const ERROR_DISK_FULL: DWORD = 112;
pub const ERROR_CALL_NOT_IMPLEMENTED: DWORD = 120;
pub const ERROR_SEM_TIMEOUT: DWORD = 121;
pub const ERROR_INSUFFICIENT_BUFFER: DWORD = 122;
pub const ERROR_INVALID_NAME: DWORD = 123;
pub const ERROR_MOD_NOT_FOUND: DWORD = 126;
pub const ERROR_PROC_NOT_FOUND: DWORD = 127;
pub const ERROR_DIR_NOT_EMPTY: DWORD = 145;
pub const ERROR_NOT_LOCKED: DWORD = 158;
pub const ERROR_BAD_PATHNAME: DWORD = 161;
pub const ERROR_ALREADY_EXISTS: DWORD = 183;
pub const ERROR_INVALID_ORDINAL: DWORD = 182;
pub const ERROR_ENVVAR_NOT_FOUND: DWORD = 203;
pub const ERROR_FILENAME_EXCED_RANGE: DWORD = 206;
pub const ERROR_PIPE_BUSY: DWORD = 231;
pub const ERROR_NO_DATA: DWORD = 232;
pub const ERROR_PIPE_NOT_CONNECTED: DWORD = 233;
pub const ERROR_MORE_DATA: DWORD = 234;
pub const ERROR_NO_MORE_ITEMS: DWORD = 259;
pub const ERROR_DIRECTORY: DWORD = 267;
pub const ERROR_NOT_OWNER: DWORD = 288;
pub const ERROR_TOO_MANY_POSTS: DWORD = 298;
pub const ERROR_MR_MID_NOT_FOUND: DWORD = 317;
pub const ERROR_INVALID_ADDRESS: DWORD = 487;
pub const ERROR_ARITHMETIC_OVERFLOW: DWORD = 534;
pub const ERROR_OPERATION_ABORTED: DWORD = 995;
pub const ERROR_IO_PENDING: DWORD = 997;
pub const ERROR_NOACCESS: DWORD = 998;
pub const ERROR_SWAPERROR: DWORD = 999;
pub const ERROR_STACK_OVERFLOW: DWORD = 1001;
pub const ERROR_DLL_INIT_FAILED: DWORD = 1114;
pub const ERROR_IO_DEVICE: DWORD = 1117;
pub const ERROR_NOT_FOUND: DWORD = 1168;
pub const ERROR_RETRY: DWORD = 1237;
pub const ERROR_REVISION_MISMATCH: DWORD = 1306;
pub const ERROR_PRIVILEGE_NOT_HELD: DWORD = 1314;
pub const ERROR_NO_SUCH_USER: DWORD = 1317;
pub const ERROR_LOGON_FAILURE: DWORD = 1326;
pub const ERROR_ACCOUNT_RESTRICTION: DWORD = 1327;
pub const ERROR_PASSWORD_EXPIRED: DWORD = 1330;
pub const ERROR_ACCOUNT_DISABLED: DWORD = 1331;
pub const ERROR_NONE_MAPPED: DWORD = 1332;
pub const ERROR_NO_SYSTEM_RESOURCES: DWORD = 1450;
pub const ERROR_TIMEOUT: DWORD = 1460;
pub const ERROR_NOT_ENOUGH_QUOTA: DWORD = 1816;
pub const ERROR_OLD_WIN_VERSION: DWORD = 1150;
pub const ERROR_OBJECT_NO_LONGER_EXISTS: DWORD = 6800;

// ============================================================================
// Comprehensive NTSTATUS -> Win32 DOS Error Table (80+ mappings)
// ============================================================================

pub fn rtlNtStatusToDosError(status: NTSTATUS) DWORD {
    if ((status & 0xFFFF0000) == 0xC0070000) {
        return status & 0xFFFF;
    }
    return switch (status) {
        STATUS_SUCCESS => ERROR_SUCCESS,
        STATUS_ABANDONED_WAIT_0 => ERROR_SUCCESS,
        STATUS_USER_APC => ERROR_SUCCESS,
        STATUS_TIMEOUT => ERROR_TIMEOUT,
        STATUS_PENDING => ERROR_IO_PENDING,
        STATUS_OBJECT_NAME_EXISTS => ERROR_ALREADY_EXISTS,
        STATUS_BUFFER_OVERFLOW => ERROR_MORE_DATA,
        STATUS_NO_MORE_FILES => ERROR_NO_MORE_FILES,
        STATUS_NO_MORE_ENTRIES => ERROR_NO_MORE_ITEMS,
        STATUS_UNSUCCESSFUL => ERROR_GEN_FAILURE,
        STATUS_NOT_IMPLEMENTED => ERROR_CALL_NOT_IMPLEMENTED,
        STATUS_INVALID_INFO_CLASS => ERROR_INVALID_PARAMETER,
        STATUS_INFO_LENGTH_MISMATCH => ERROR_BAD_LENGTH,
        STATUS_ACCESS_VIOLATION => ERROR_NOACCESS,
        STATUS_IN_PAGE_ERROR => ERROR_SWAPERROR,
        STATUS_INVALID_HANDLE => ERROR_INVALID_HANDLE,
        STATUS_INVALID_PARAMETER => ERROR_INVALID_PARAMETER,
        STATUS_NO_SUCH_DEVICE => ERROR_FILE_NOT_FOUND,
        STATUS_NO_SUCH_FILE => ERROR_FILE_NOT_FOUND,
        STATUS_INVALID_DEVICE_REQUEST => ERROR_INVALID_FUNCTION,
        STATUS_END_OF_FILE => ERROR_HANDLE_EOF,
        STATUS_WRONG_VOLUME => ERROR_WRONG_DISK,
        STATUS_NO_MEDIA_IN_DEVICE => ERROR_NOT_READY,
        STATUS_NONEXISTENT_SECTOR => ERROR_SECTOR_NOT_FOUND,
        STATUS_MORE_PROCESSING_REQUIRED => ERROR_MORE_DATA,
        STATUS_NO_MEMORY => ERROR_NOT_ENOUGH_MEMORY,
        STATUS_CONFLICTING_ADDRESSES => ERROR_INVALID_ADDRESS,
        STATUS_NOT_MAPPED_VIEW => ERROR_INVALID_ADDRESS,
        STATUS_UNABLE_TO_FREE_VM => ERROR_INVALID_PARAMETER,
        STATUS_INVALID_SYSTEM_SERVICE => ERROR_INVALID_FUNCTION,
        STATUS_ILLEGAL_INSTRUCTION => ERROR_INVALID_FUNCTION,
        STATUS_ALREADY_COMMITTED => ERROR_INVALID_ADDRESS,
        STATUS_ACCESS_DENIED => ERROR_ACCESS_DENIED,
        STATUS_BUFFER_TOO_SMALL => ERROR_INSUFFICIENT_BUFFER,
        STATUS_OBJECT_TYPE_MISMATCH => ERROR_INVALID_HANDLE,
        STATUS_NONCONTINUABLE_EXCEPTION => ERROR_GEN_FAILURE,
        STATUS_INVALID_DISPOSITION => ERROR_GEN_FAILURE,
        STATUS_UNWIND => ERROR_GEN_FAILURE,
        STATUS_BAD_STACK => ERROR_GEN_FAILURE,
        STATUS_INVALID_UNWIND_TARGET => ERROR_GEN_FAILURE,
        STATUS_NOT_LOCKED => ERROR_NOT_LOCKED,
        STATUS_PARITY_ERROR => ERROR_IO_DEVICE,
        STATUS_UNABLE_TO_DECOMMIT_VM => ERROR_INVALID_ADDRESS,
        STATUS_NOT_COMMITTED => ERROR_INVALID_ADDRESS,
        STATUS_OBJECT_NAME_INVALID => ERROR_INVALID_NAME,
        STATUS_OBJECT_NAME_NOT_FOUND => ERROR_FILE_NOT_FOUND,
        STATUS_OBJECT_NAME_COLLISION => ERROR_ALREADY_EXISTS,
        STATUS_OBJECT_PATH_INVALID => ERROR_BAD_PATHNAME,
        STATUS_OBJECT_PATH_NOT_FOUND => ERROR_PATH_NOT_FOUND,
        STATUS_OBJECT_PATH_SYNTAX_BAD => ERROR_BAD_PATHNAME,
        STATUS_DATA_OVERRUN => ERROR_IO_DEVICE,
        STATUS_DATA_ERROR => ERROR_CRC,
        STATUS_CRC_ERROR => ERROR_CRC,
        STATUS_SECTION_TOO_BIG => ERROR_NOT_ENOUGH_MEMORY,
        STATUS_PORT_CONNECTION_REFUSED => ERROR_ACCESS_DENIED,
        STATUS_INVALID_PORT_HANDLE => ERROR_INVALID_HANDLE,
        STATUS_SHARING_VIOLATION => ERROR_SHARING_VIOLATION,
        STATUS_QUOTA_EXCEEDED => ERROR_NOT_ENOUGH_QUOTA,
        STATUS_MUTANT_NOT_OWNED => ERROR_NOT_OWNER,
        STATUS_SEMAPHORE_LIMIT_EXCEEDED => ERROR_TOO_MANY_POSTS,
        STATUS_FILE_LOCK_CONFLICT => ERROR_LOCK_VIOLATION,
        STATUS_LOCK_NOT_GRANTED => ERROR_LOCK_VIOLATION,
        STATUS_DELETE_PENDING => ERROR_ACCESS_DENIED,
        STATUS_REVISION_MISMATCH => ERROR_REVISION_MISMATCH,
        STATUS_PRIVILEGE_NOT_HELD => ERROR_PRIVILEGE_NOT_HELD,
        STATUS_NO_SUCH_USER => ERROR_NO_SUCH_USER,
        STATUS_LOGON_FAILURE => ERROR_LOGON_FAILURE,
        STATUS_ACCOUNT_RESTRICTION => ERROR_ACCOUNT_RESTRICTION,
        STATUS_PASSWORD_EXPIRED => ERROR_PASSWORD_EXPIRED,
        STATUS_ACCOUNT_DISABLED => ERROR_ACCOUNT_DISABLED,
        STATUS_NONE_MAPPED => ERROR_NONE_MAPPED,
        STATUS_INVALID_IMAGE_FORMAT => ERROR_BAD_FORMAT,
        STATUS_DISK_FULL => ERROR_DISK_FULL,
        STATUS_FLOAT_DIVIDE_BY_ZERO => ERROR_ARITHMETIC_OVERFLOW,
        STATUS_FLOAT_OVERFLOW => ERROR_ARITHMETIC_OVERFLOW,
        STATUS_FLOAT_UNDERFLOW => ERROR_ARITHMETIC_OVERFLOW,
        STATUS_INTEGER_DIVIDE_BY_ZERO => ERROR_ARITHMETIC_OVERFLOW,
        STATUS_INTEGER_OVERFLOW => ERROR_ARITHMETIC_OVERFLOW,
        STATUS_PRIVILEGED_INSTRUCTION => ERROR_ACCESS_DENIED,
        STATUS_INSUFFICIENT_RESOURCES => ERROR_NO_SYSTEM_RESOURCES,
        STATUS_MEDIA_WRITE_PROTECTED => ERROR_WRITE_PROTECT,
        STATUS_PIPE_NOT_AVAILABLE => ERROR_PIPE_BUSY,
        STATUS_INVALID_PIPE_STATE => ERROR_BAD_LENGTH,
        STATUS_PIPE_BUSY => ERROR_PIPE_BUSY,
        STATUS_PIPE_DISCONNECTED => ERROR_PIPE_NOT_CONNECTED,
        STATUS_FILE_IS_A_DIRECTORY => ERROR_ACCESS_DENIED,
        STATUS_NOT_SUPPORTED => ERROR_NOT_SUPPORTED,
        STATUS_BAD_NETWORK_PATH => ERROR_BAD_NETPATH,
        STATUS_NETWORK_BUSY => ERROR_NETWORK_BUSY,
        STATUS_DEV_NOT_EXIST => ERROR_DEV_NOT_EXIST,
        STATUS_UNEXPECTED_NETWORK_ERROR => ERROR_UNEXP_NET_ERR,
        STATUS_NETWORK_NAME_DELETED => ERROR_NETNAME_DELETED,
        STATUS_NETWORK_ACCESS_DENIED => ERROR_NETWORK_ACCESS_DENIED,
        STATUS_BAD_NETWORK_NAME => ERROR_BAD_NET_NAME,
        STATUS_STACK_OVERFLOW => ERROR_STACK_OVERFLOW,
        STATUS_DIRECTORY_NOT_EMPTY => ERROR_DIR_NOT_EMPTY,
        STATUS_NOT_A_DIRECTORY => ERROR_DIRECTORY,
        STATUS_NAME_TOO_LONG => ERROR_FILENAME_EXCED_RANGE,
        STATUS_CANCELLED => ERROR_OPERATION_ABORTED,
        STATUS_CANNOT_DELETE => ERROR_ACCESS_DENIED,
        STATUS_DLL_NOT_FOUND => ERROR_MOD_NOT_FOUND,
        STATUS_ORDINAL_NOT_FOUND => ERROR_INVALID_ORDINAL,
        STATUS_ENTRYPOINT_NOT_FOUND => ERROR_PROC_NOT_FOUND,
        STATUS_DLL_INIT_FAILED => ERROR_DLL_INIT_FAILED,
        STATUS_PIPE_BROKEN => ERROR_BROKEN_PIPE,
        STATUS_NOT_FOUND => ERROR_NOT_FOUND,
        STATUS_RETRY => ERROR_RETRY,
        STATUS_HANDLE_NOT_CLOSABLE => ERROR_INVALID_HANDLE,
        STATUS_OBJECT_NO_LONGER_EXISTS => ERROR_OBJECT_NO_LONGER_EXISTS,
        else => ERROR_MR_MID_NOT_FOUND,
    };
}

// ============================================================================
// Thread-Local Last Error & Thread/Process IDs
// ============================================================================

threadlocal var tls_last_error: DWORD = ERROR_SUCCESS;
threadlocal var tls_thread_id: DWORD = 0;
var g_next_thread_id = std.atomic.Value(u32).init(1004);
var g_process_id = std.atomic.Value(u32).init(2048);

pub fn getLastError() DWORD {
    return tls_last_error;
}

pub fn setLastError(err: DWORD) void {
    tls_last_error = err;
}

pub fn getCurrentThreadId() DWORD {
    if (tls_thread_id == 0) {
        tls_thread_id = g_next_thread_id.fetchAdd(4, .monotonic);
    }
    return tls_thread_id;
}

pub fn getCurrentProcessId() DWORD {
    return g_process_id.load(.monotonic);
}

pub fn getCurrentProcess() HANDLE {
    return @ptrFromInt(std.math.maxInt(usize)); // (HANDLE)-1
}

pub fn getCurrentThread() HANDLE {
    return @ptrFromInt(std.math.maxInt(usize) - 1); // (HANDLE)-2
}

// ============================================================================
// Shared NT / Win32 Structures
// ============================================================================

pub const UnicodeString = extern struct {
    length: u16,
    maximum_length: u16,
    buffer: ?[*]u16,
};

pub const AnsiString = extern struct {
    length: u16,
    maximum_length: u16,
    buffer: ?[*]u8,
};

pub const RtlOsVersionInfoW = extern struct {
    dwOSVersionInfoSize: u32,
    dwMajorVersion: u32,
    dwMinorVersion: u32,
    dwBuildNumber: u32,
    dwPlatformId: u32,
    szCSDVersion: [128]u16,
};

pub const RtlOsVersionInfoExW = extern struct {
    dwOSVersionInfoSize: u32,
    dwMajorVersion: u32,
    dwMinorVersion: u32,
    dwBuildNumber: u32,
    dwPlatformId: u32,
    szCSDVersion: [128]u16,
    wServicePackMajor: u16,
    wServicePackMinor: u16,
    wSuiteMask: u16,
    wProductType: u8,
    wReserved: u8,
};

pub const OsVersionInfoA = extern struct {
    dwOSVersionInfoSize: u32,
    dwMajorVersion: u32,
    dwMinorVersion: u32,
    dwBuildNumber: u32,
    dwPlatformId: u32,
    szCSDVersion: [128]u8,
};

pub const FILETIME = extern struct {
    dwLowDateTime: u32,
    dwHighDateTime: u32,
};

pub const SYSTEMTIME = extern struct {
    wYear: u16,
    wMonth: u16,
    wDayOfWeek: u16,
    wDay: u16,
    wHour: u16,
    wMinute: u16,
    wSecond: u16,
    wMilliseconds: u16,
};

pub const TIME_FIELDS = extern struct {
    Year: i16,
    Month: i16,
    Day: i16,
    Hour: i16,
    Minute: i16,
    Second: i16,
    Milliseconds: i16,
    Weekday: i16,
};

pub const PEB = extern struct {
    inherited_address_space: u8 = 0,
    read_image_file_exec_options: u8 = 0,
    being_debugged: u8 = 0,
    bit_field: u8 = 0,
    mutant: HANDLE = null,
    image_base_address: PVOID = null,
    ldr: PVOID = null,
    process_parameters: PVOID = null,
    sub_system_data: PVOID = null,
    process_heap: PVOID = null,
    os_major_version: u32 = 10,
    os_minor_version: u32 = 0,
    os_build_number: u16 = 19045,
    os_csd_version: u16 = 0,
    os_platform_id: u32 = 2,
    number_of_processors: u32 = 4,
};

var g_peb: PEB = .{};

pub fn getCurrentPeb() *PEB {
    if (g_peb.process_heap == null) {
        g_peb.process_heap = getProcessHeap();
    }
    return &g_peb;
}

// ============================================================================
// Internal Spinlock Helper
// ============================================================================

const SpinLock = struct {
    state: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    fn lock(self: *SpinLock) void {
        while (self.state.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    fn unlock(self: *SpinLock) void {
        self.state.store(0, .release);
    }
};

// ============================================================================
// 1. Heap / Arena Allocator (Slab-backed Coalescing Block Heap)
// ============================================================================

pub const HEAP_NO_SERIALIZE: DWORD = 0x00000001;
pub const HEAP_GENERATE_EXCEPTIONS: DWORD = 0x00000004;
pub const HEAP_ZERO_MEMORY: DWORD = 0x00000008;
pub const HEAP_REALLOC_IN_PLACE_ONLY: DWORD = 0x00000010;
pub const HEAP_CREATE_ENABLE_EXECUTE: DWORD = 0x00040000;

const BLOCK_MAGIC_USED: u32 = 0x56444B41; // 'VDKA'
const BLOCK_MAGIC_FREE: u32 = 0x46524545; // 'FREE'
const HEAP_MAGIC: u32 = 0x48454150; // 'HEAP'
const MAX_HEAPS: usize = 16;
const PROCESS_HEAP_BYTES: usize = 4 * 1024 * 1024;
const USER_HEAP_BYTES: usize = 512 * 1024;
const BLOCK_HDR_SIZE: usize = @sizeOf(BlockHeader);

const BlockHeader = extern struct {
    magic: u32,
    req_size: u32,
    block_size: u32,
    flags: u32,
};

comptime {
    if (@sizeOf(BlockHeader) != 16) @compileError("BlockHeader must be 16 bytes");
}

pub const NtHeap = struct {
    magic: u32 = 0,
    active: bool = false,
    flags: u32 = 0,
    lock: SpinLock = .{},
    base: [*]u8 = undefined,
    capacity: usize = 0,

    fn initBuffer(self: *NtHeap, buf: []align(16) u8, flags: u32) void {
        self.magic = HEAP_MAGIC;
        self.active = true;
        self.flags = flags;
        self.lock = .{};
        self.base = buf.ptr;
        self.capacity = buf.len;
        const first: *BlockHeader = @ptrCast(@alignCast(self.base));
        first.* = .{
            .magic = BLOCK_MAGIC_FREE,
            .req_size = 0,
            .block_size = @intCast(self.capacity),
            .flags = 0,
        };
    }
};

var g_heap_table_lock: SpinLock = .{};
var g_process_heap_inited = std.atomic.Value(u32).init(0);
var g_heaps: [MAX_HEAPS]NtHeap = @splat(.{});
var g_process_heap_mem: [PROCESS_HEAP_BYTES]u8 align(16) = @splat(0);
var g_user_heap_mem: [MAX_HEAPS - 1][USER_HEAP_BYTES]u8 align(16) = @splat(@splat(0));

fn alignUp16(n: usize) usize {
    return (n + 15) & ~@as(usize, 15);
}

fn ensureProcessHeap() *NtHeap {
    if (g_process_heap_inited.load(.acquire) == 0) {
        g_heap_table_lock.lock();
        defer g_heap_table_lock.unlock();
        if (g_process_heap_inited.load(.monotonic) == 0) {
            g_heaps[0].initBuffer(&g_process_heap_mem, 0);
            g_process_heap_inited.store(1, .release);
        }
    }
    return &g_heaps[0];
}

fn resolveHeap(handle: PVOID) ?*NtHeap {
    const ptr = handle orelse return null;
    const addr = @intFromPtr(ptr);
    const base_addr = @intFromPtr(&g_heaps[0]);
    const end_addr = base_addr + @sizeOf(@TypeOf(g_heaps));
    if (addr < base_addr or addr >= end_addr) return null;
    if ((addr - base_addr) % @sizeOf(NtHeap) != 0) return null;
    const h: *NtHeap = @ptrCast(@alignCast(ptr));
    if (!h.active or h.magic != HEAP_MAGIC) return null;
    return h;
}

pub fn getProcessHeap() PVOID {
    return @ptrCast(ensureProcessHeap());
}

pub fn createHeap(
    flags: DWORD,
    _: PVOID,
    _: SIZE_T,
    _: SIZE_T,
    _: PVOID,
    _: PVOID,
) PVOID {
    _ = ensureProcessHeap();
    g_heap_table_lock.lock();
    defer g_heap_table_lock.unlock();

    for (1..MAX_HEAPS) |idx| {
        if (!g_heaps[idx].active) {
            g_heaps[idx].initBuffer(&g_user_heap_mem[idx - 1], flags);
            return @ptrCast(&g_heaps[idx]);
        }
    }
    setLastError(ERROR_NOT_ENOUGH_MEMORY);
    return null;
}

pub fn destroyHeap(handle: PVOID) bool {
    const h = resolveHeap(handle) orelse {
        setLastError(ERROR_INVALID_HANDLE);
        return false;
    };
    if (h == &g_heaps[0]) {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    }
    g_heap_table_lock.lock();
    defer g_heap_table_lock.unlock();
    h.lock.lock();
    h.active = false;
    h.magic = 0;
    h.lock.unlock();
    return true;
}

fn findBlockInHeap(h: *NtHeap, mem: PVOID) ?struct { hdr: *BlockHeader, offset: usize } {
    const p = mem orelse return null;
    const p_addr = @intFromPtr(p);
    const b_addr = @intFromPtr(h.base);
    if (p_addr < b_addr + BLOCK_HDR_SIZE or p_addr >= b_addr + h.capacity) return null;
    const hdr_off = (p_addr - b_addr) - BLOCK_HDR_SIZE;
    if ((hdr_off & 15) != 0) return null;
    const hdr: *BlockHeader = @ptrCast(@alignCast(h.base + hdr_off));
    if (hdr.magic != BLOCK_MAGIC_USED) return null;
    if (hdr.block_size < BLOCK_HDR_SIZE or hdr_off + hdr.block_size > h.capacity) return null;
    return .{ .hdr = hdr, .offset = hdr_off };
}

fn coalesceFreeBlocks(h: *NtHeap) void {
    var off: usize = 0;
    while (off < h.capacity) {
        const cur: *BlockHeader = @ptrCast(@alignCast(h.base + off));
        if (cur.block_size < BLOCK_HDR_SIZE or off + cur.block_size > h.capacity) break;
        if (cur.magic == BLOCK_MAGIC_FREE) {
            var next_off = off + cur.block_size;
            while (next_off < h.capacity) {
                const nxt: *BlockHeader = @ptrCast(@alignCast(h.base + next_off));
                if (nxt.magic != BLOCK_MAGIC_FREE or nxt.block_size < BLOCK_HDR_SIZE) break;
                cur.block_size += nxt.block_size;
                next_off = off + cur.block_size;
            }
        }
        off += cur.block_size;
    }
}

fn allocLocked(h: *NtHeap, flags: DWORD, size: SIZE_T) PVOID {
    if (size > h.capacity - BLOCK_HDR_SIZE) {
        setLastError(ERROR_NOT_ENOUGH_MEMORY);
        return null;
    }
    const alloc_payload = if (size == 0) 16 else size;
    const needed = alignUp16(BLOCK_HDR_SIZE + alloc_payload);

    var off: usize = 0;
    while (off < h.capacity) {
        const blk: *BlockHeader = @ptrCast(@alignCast(h.base + off));
        if (blk.block_size < BLOCK_HDR_SIZE or off + blk.block_size > h.capacity) break;
        if (blk.magic == BLOCK_MAGIC_FREE and blk.block_size >= needed) {
            const rem = blk.block_size - needed;
            if (rem >= BLOCK_HDR_SIZE + 16) {
                const split: *BlockHeader = @ptrCast(@alignCast(h.base + off + needed));
                split.* = .{
                    .magic = BLOCK_MAGIC_FREE,
                    .req_size = 0,
                    .block_size = @intCast(rem),
                    .flags = 0,
                };
                blk.block_size = @intCast(needed);
            }
            blk.magic = BLOCK_MAGIC_USED;
            blk.req_size = @intCast(size);
            blk.flags = flags;
            const payload = h.base + off + BLOCK_HDR_SIZE;
            if ((flags & HEAP_ZERO_MEMORY) != 0 and size > 0) {
                @memset(payload[0..size], 0);
            }
            return @ptrCast(payload);
        }
        off += blk.block_size;
    }
    setLastError(ERROR_NOT_ENOUGH_MEMORY);
    return null;
}

pub fn allocateHeap(handle: PVOID, flags: DWORD, size: SIZE_T) PVOID {
    const h = resolveHeap(handle) orelse {
        setLastError(ERROR_INVALID_HANDLE);
        return null;
    };
    const no_ser = ((flags | h.flags) & HEAP_NO_SERIALIZE) != 0;
    if (!no_ser) h.lock.lock();
    defer if (!no_ser) h.lock.unlock();
    return allocLocked(h, flags, size);
}

pub fn freeHeap(handle: PVOID, flags: DWORD, mem: PVOID) bool {
    const h = resolveHeap(handle) orelse {
        setLastError(ERROR_INVALID_HANDLE);
        return false;
    };
    if (mem == null) return true;
    const no_ser = ((flags | h.flags) & HEAP_NO_SERIALIZE) != 0;
    if (!no_ser) h.lock.lock();
    defer if (!no_ser) h.lock.unlock();

    const found = findBlockInHeap(h, mem) orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    };
    found.hdr.magic = BLOCK_MAGIC_FREE;
    found.hdr.req_size = 0;
    found.hdr.flags = 0;
    coalesceFreeBlocks(h);
    return true;
}

pub fn reAllocateHeap(handle: PVOID, flags: DWORD, mem: PVOID, new_size: SIZE_T) PVOID {
    const h = resolveHeap(handle) orelse {
        setLastError(ERROR_INVALID_HANDLE);
        return null;
    };
    if (mem == null) {
        setLastError(ERROR_INVALID_PARAMETER);
        return null;
    }
    const no_ser = ((flags | h.flags) & HEAP_NO_SERIALIZE) != 0;
    if (!no_ser) h.lock.lock();
    defer if (!no_ser) h.lock.unlock();

    const found = findBlockInHeap(h, mem) orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return null;
    };
    const hdr = found.hdr;
    const old_req: usize = hdr.req_size;
    const alloc_payload = if (new_size == 0) 16 else new_size;
    const needed = alignUp16(BLOCK_HDR_SIZE + alloc_payload);

    // Case 1: Fits inside current block
    if (needed <= hdr.block_size) {
        const rem = hdr.block_size - needed;
        if (rem >= BLOCK_HDR_SIZE + 16) {
            const split: *BlockHeader = @ptrCast(@alignCast(h.base + found.offset + needed));
            split.* = .{
                .magic = BLOCK_MAGIC_FREE,
                .req_size = 0,
                .block_size = @intCast(rem),
                .flags = 0,
            };
            hdr.block_size = @intCast(needed);
            coalesceFreeBlocks(h);
        }
        const payload = h.base + found.offset + BLOCK_HDR_SIZE;
        if ((flags & HEAP_ZERO_MEMORY) != 0 and new_size > old_req) {
            @memset(payload[old_req..new_size], 0);
        }
        hdr.req_size = @intCast(new_size);
        return mem;
    }

    // Case 2: Try growing in place into adjacent free block(s)
    var total_size: usize = hdr.block_size;
    var scan_off = found.offset + total_size;
    while (scan_off < h.capacity and total_size < needed) {
        const nxt: *BlockHeader = @ptrCast(@alignCast(h.base + scan_off));
        if (nxt.magic != BLOCK_MAGIC_FREE or nxt.block_size < BLOCK_HDR_SIZE) break;
        total_size += nxt.block_size;
        scan_off = found.offset + total_size;
    }
    if (total_size >= needed) {
        hdr.block_size = @intCast(total_size);
        const rem = total_size - needed;
        if (rem >= BLOCK_HDR_SIZE + 16) {
            const split: *BlockHeader = @ptrCast(@alignCast(h.base + found.offset + needed));
            split.* = .{
                .magic = BLOCK_MAGIC_FREE,
                .req_size = 0,
                .block_size = @intCast(rem),
                .flags = 0,
            };
            hdr.block_size = @intCast(needed);
        }
        const payload = h.base + found.offset + BLOCK_HDR_SIZE;
        if ((flags & HEAP_ZERO_MEMORY) != 0 and new_size > old_req) {
            @memset(payload[old_req..new_size], 0);
        }
        hdr.req_size = @intCast(new_size);
        return mem;
    }

    // Case 3: In-place only requested -> fail
    if ((flags & HEAP_REALLOC_IN_PLACE_ONLY) != 0) {
        setLastError(ERROR_NOT_ENOUGH_MEMORY);
        return null;
    }

    // Case 4: Relocate
    const new_ptr = allocLocked(h, flags & ~HEAP_ZERO_MEMORY, new_size) orelse return null;
    const dst: [*]u8 = @ptrCast(new_ptr);
    const src: [*]const u8 = @ptrCast(mem.?);
    const copy_len: usize = @min(old_req, new_size);
    if (copy_len > 0) @memcpy(dst[0..copy_len], src[0..copy_len]);
    if ((flags & HEAP_ZERO_MEMORY) != 0 and new_size > copy_len) {
        @memset(dst[copy_len..new_size], 0);
    }
    hdr.magic = BLOCK_MAGIC_FREE;
    hdr.req_size = 0;
    hdr.flags = 0;
    coalesceFreeBlocks(h);
    return new_ptr;
}

pub fn sizeHeap(handle: PVOID, flags: DWORD, mem: PVOID) SIZE_T {
    const h = resolveHeap(handle) orelse {
        setLastError(ERROR_INVALID_HANDLE);
        return std.math.maxInt(SIZE_T);
    };
    const no_ser = ((flags | h.flags) & HEAP_NO_SERIALIZE) != 0;
    if (!no_ser) h.lock.lock();
    defer if (!no_ser) h.lock.unlock();

    const found = findBlockInHeap(h, mem) orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return std.math.maxInt(SIZE_T);
    };
    return found.hdr.req_size;
}

pub fn validateHeap(handle: PVOID, flags: DWORD, mem: PVOID) bool {
    const h = resolveHeap(handle) orelse return false;
    const no_ser = ((flags | h.flags) & HEAP_NO_SERIALIZE) != 0;
    if (!no_ser) h.lock.lock();
    defer if (!no_ser) h.lock.unlock();

    var off: usize = 0;
    var found_target = (mem == null);
    while (off < h.capacity) {
        const blk: *BlockHeader = @ptrCast(@alignCast(h.base + off));
        if (blk.magic != BLOCK_MAGIC_USED and blk.magic != BLOCK_MAGIC_FREE) return false;
        if (blk.block_size < BLOCK_HDR_SIZE or (blk.block_size & 15) != 0) return false;
        if (off + blk.block_size > h.capacity) return false;
        if (mem) |target| {
            if (blk.magic == BLOCK_MAGIC_USED and @intFromPtr(target) == @intFromPtr(h.base + off + BLOCK_HDR_SIZE)) {
                found_target = true;
            }
        }
        off += blk.block_size;
    }
    return off == h.capacity and found_target;
}

pub fn getProcessHeaps(max_count: DWORD, out_heaps: ?[*]PVOID) DWORD {
    _ = ensureProcessHeap();
    g_heap_table_lock.lock();
    defer g_heap_table_lock.unlock();

    var count: DWORD = 0;
    for (0..MAX_HEAPS) |i| {
        if (g_heaps[i].active) {
            if (out_heaps) |dst| {
                if (count < max_count) {
                    dst[count] = @ptrCast(&g_heaps[i]);
                }
            }
            count += 1;
        }
    }
    return count;
}

// ============================================================================
// 2. Synchronization Primitives (SRWLOCK, CONDITION_VARIABLE, CS, INIT_ONCE, WaitOnAddress)
// ============================================================================

pub const INFINITE: DWORD = 0xFFFFFFFF;
pub const CONDITION_VARIABLE_LOCKMODE_SHARED: DWORD = 0x00000001;

pub const SRWLOCK = extern struct {
    ptr: usize = 0,
};

pub fn initializeSRWLock(lock: *SRWLOCK) void {
    @atomicStore(usize, &lock.ptr, 0, .release);
}

pub fn tryAcquireSRWLockExclusive(lock: *SRWLOCK) bool {
    return @cmpxchgStrong(usize, &lock.ptr, 0, 1, .acquire, .monotonic) == null;
}

pub fn acquireSRWLockExclusive(lock: *SRWLOCK) void {
    while (!tryAcquireSRWLockExclusive(lock)) {
        std.atomic.spinLoopHint();
    }
}

pub fn releaseSRWLockExclusive(lock: *SRWLOCK) void {
    @atomicStore(usize, &lock.ptr, 0, .release);
}

pub fn tryAcquireSRWLockShared(lock: *SRWLOCK) bool {
    while (true) {
        const cur = @atomicLoad(usize, &lock.ptr, .acquire);
        if ((cur & 1) != 0) return false;
        if (@cmpxchgWeak(usize, &lock.ptr, cur, cur + 2, .acquire, .monotonic) == null) {
            return true;
        }
    }
}

pub fn acquireSRWLockShared(lock: *SRWLOCK) void {
    while (!tryAcquireSRWLockShared(lock)) {
        std.atomic.spinLoopHint();
    }
}

pub fn releaseSRWLockShared(lock: *SRWLOCK) void {
    _ = @atomicRmw(usize, &lock.ptr, .Sub, 2, .release);
}

pub const CONDITION_VARIABLE = extern struct {
    ptr: usize = 0,
};

pub fn initializeConditionVariable(cv: *CONDITION_VARIABLE) void {
    @atomicStore(usize, &cv.ptr, 0, .release);
}

pub fn wakeConditionVariable(cv: *CONDITION_VARIABLE) void {
    while (true) {
        const cur = @atomicLoad(usize, &cv.ptr, .acquire);
        const tokens = cur & 0xFFFF;
        if (tokens == 0xFFFF) return;
        if (@cmpxchgWeak(usize, &cv.ptr, cur, cur + 1, .release, .monotonic) == null) return;
    }
}

pub fn wakeAllConditionVariable(cv: *CONDITION_VARIABLE) void {
    _ = @atomicRmw(usize, &cv.ptr, .Add, 0x10000, .release);
}

fn waitConditionVariableCore(cv: *CONDITION_VARIABLE, start_bcast: usize, timeout_ms: DWORD) bool {
    const max_spins: u64 = if (timeout_ms == 0)
        1
    else if (timeout_ms == INFINITE)
        1_000_000_000
    else
        @as(u64, timeout_ms) * 2000;

    var spin: u64 = 0;
    while (spin < max_spins) : (spin += 1) {
        const cur = @atomicLoad(usize, &cv.ptr, .acquire);
        if ((cur >> 16) != start_bcast) return true;
        const tokens = cur & 0xFFFF;
        if (tokens > 0) {
            if (@cmpxchgWeak(usize, &cv.ptr, cur, cur - 1, .acquire, .monotonic) == null) {
                return true;
            }
        }
        std.atomic.spinLoopHint();
    }
    return false;
}

pub fn sleepConditionVariableSRW(
    cv: *CONDITION_VARIABLE,
    srw: *SRWLOCK,
    timeout_ms: DWORD,
    flags: DWORD,
) bool {
    const start_bcast = @atomicLoad(usize, &cv.ptr, .acquire) >> 16;
    const is_shared = (flags & CONDITION_VARIABLE_LOCKMODE_SHARED) != 0;
    if (is_shared) releaseSRWLockShared(srw) else releaseSRWLockExclusive(srw);

    const woken = waitConditionVariableCore(cv, start_bcast, timeout_ms);

    if (is_shared) acquireSRWLockShared(srw) else acquireSRWLockExclusive(srw);
    if (!woken) setLastError(ERROR_TIMEOUT);
    return woken;
}

pub const RTL_CRITICAL_SECTION = extern struct {
    debug_info: PVOID = null,
    lock_count: i32 = -1,
    recursion_count: i32 = 0,
    owning_thread: usize = 0,
    lock_semaphore: usize = 0,
    spin_count: usize = 0,
};

pub fn initializeCriticalSection(cs: *RTL_CRITICAL_SECTION) void {
    cs.* = .{
        .debug_info = null,
        .lock_count = -1,
        .recursion_count = 0,
        .owning_thread = 0,
        .lock_semaphore = 0,
        .spin_count = 0,
    };
}

pub fn initializeCriticalSectionAndSpinCount(cs: *RTL_CRITICAL_SECTION, spin_count: DWORD) bool {
    initializeCriticalSection(cs);
    cs.spin_count = spin_count;
    return true;
}

pub fn tryEnterCriticalSection(cs: *RTL_CRITICAL_SECTION) bool {
    const tid: usize = getCurrentThreadId();
    if (@atomicLoad(usize, &cs.owning_thread, .acquire) == tid) {
        cs.recursion_count += 1;
        _ = @atomicRmw(i32, &cs.lock_count, .Add, 1, .monotonic);
        return true;
    }
    if (@cmpxchgStrong(usize, &cs.owning_thread, 0, tid, .acquire, .monotonic) == null) {
        cs.recursion_count = 1;
        @atomicStore(i32, &cs.lock_count, 0, .release);
        return true;
    }
    return false;
}

pub fn enterCriticalSection(cs: *RTL_CRITICAL_SECTION) void {
    while (!tryEnterCriticalSection(cs)) {
        std.atomic.spinLoopHint();
    }
}

pub fn leaveCriticalSection(cs: *RTL_CRITICAL_SECTION) void {
    if (cs.recursion_count > 1) {
        cs.recursion_count -= 1;
        _ = @atomicRmw(i32, &cs.lock_count, .Sub, 1, .release);
    } else {
        cs.recursion_count = 0;
        @atomicStore(i32, &cs.lock_count, -1, .release);
        @atomicStore(usize, &cs.owning_thread, 0, .release);
    }
}

pub fn deleteCriticalSection(cs: *RTL_CRITICAL_SECTION) void {
    cs.* = .{
        .debug_info = null,
        .lock_count = -1,
        .recursion_count = 0,
        .owning_thread = 0,
        .lock_semaphore = 0,
        .spin_count = 0,
    };
}

pub fn sleepConditionVariableCS(
    cv: *CONDITION_VARIABLE,
    cs: *RTL_CRITICAL_SECTION,
    timeout_ms: DWORD,
) bool {
    const start_bcast = @atomicLoad(usize, &cv.ptr, .acquire) >> 16;
    const saved_rec = cs.recursion_count;
    cs.recursion_count = 1;
    leaveCriticalSection(cs);

    const woken = waitConditionVariableCore(cv, start_bcast, timeout_ms);

    enterCriticalSection(cs);
    cs.recursion_count = if (saved_rec > 0) saved_rec else 1;
    if (!woken) setLastError(ERROR_TIMEOUT);
    return woken;
}

// INIT_ONCE / RTL_RUN_ONCE
pub const INIT_ONCE_CHECK_ONLY: DWORD = 0x00000001;
pub const INIT_ONCE_ASYNC: DWORD = 0x00000002;
pub const INIT_ONCE_INIT_FAILED: DWORD = 0x00000004;

pub const INIT_ONCE = extern struct {
    ptr: usize = 0,
};

pub const INIT_ONCE_FN = *const fn (
    init_once: *INIT_ONCE,
    parameter: PVOID,
    context: ?*PVOID,
) callconv(win_cc) BOOL;

pub fn initOnceInitialize(once: *INIT_ONCE) void {
    @atomicStore(usize, &once.ptr, 0, .release);
}

pub fn initOnceBeginInitialize(
    once: *INIT_ONCE,
    flags: DWORD,
    pending: *BOOL,
    context: ?*PVOID,
) NTSTATUS {
    const check_only = (flags & INIT_ONCE_CHECK_ONLY) != 0;
    const async_mode = (flags & INIT_ONCE_ASYNC) != 0;
    if (check_only and async_mode) return STATUS_INVALID_PARAMETER;

    while (true) {
        const cur = @atomicLoad(usize, &once.ptr, .acquire);
        const state = cur & 3;
        if (state == 2) {
            // Already initialized
            pending.* = 0;
            if (context) |ctx_out| {
                const raw = cur & ~@as(usize, 3);
                ctx_out.* = if (raw == 0) null else @ptrFromInt(raw);
            }
            return STATUS_SUCCESS;
        }
        if (check_only) {
            pending.* = 0;
            return STATUS_UNSUCCESSFUL;
        }
        if (state == 0) {
            if (async_mode) {
                if (@cmpxchgWeak(usize, &once.ptr, 0, 3, .acquire, .monotonic) == null) {
                    pending.* = 1;
                    return STATUS_PENDING;
                }
            } else {
                if (@cmpxchgWeak(usize, &once.ptr, 0, 1, .acquire, .monotonic) == null) {
                    pending.* = 1;
                    return STATUS_PENDING;
                }
            }
        } else if (state == 3 and async_mode) {
            pending.* = 1;
            return STATUS_PENDING;
        } else {
            std.atomic.spinLoopHint();
        }
    }
}

pub fn initOnceComplete(
    once: *INIT_ONCE,
    flags: DWORD,
    context: PVOID,
) NTSTATUS {
    const failed = (flags & INIT_ONCE_INIT_FAILED) != 0;
    const ctx_val = @intFromPtr(context);
    if ((ctx_val & 3) != 0) return STATUS_INVALID_PARAMETER;

    if (failed) {
        @atomicStore(usize, &once.ptr, 0, .release);
        return STATUS_SUCCESS;
    }

    const final_val = ctx_val | 2;
    if ((flags & INIT_ONCE_ASYNC) != 0) {
        const cur = @atomicLoad(usize, &once.ptr, .acquire);
        if ((cur & 3) == 2) return STATUS_INVALID_PARAMETER;
        if (@cmpxchgStrong(usize, &once.ptr, cur, final_val, .release, .monotonic) != null) {
            return STATUS_INVALID_PARAMETER;
        }
        return STATUS_SUCCESS;
    }

    @atomicStore(usize, &once.ptr, final_val, .release);
    return STATUS_SUCCESS;
}

pub fn initOnceExecuteOnce(
    once: *INIT_ONCE,
    init_fn: INIT_ONCE_FN,
    param: PVOID,
    context: ?*PVOID,
) bool {
    var pending: BOOL = 0;
    const status = initOnceBeginInitialize(once, 0, &pending, context);
    if (status == STATUS_SUCCESS) return true;
    if (status != STATUS_PENDING) return false;

    var local_ctx: PVOID = null;
    const ok = init_fn(once, param, &local_ctx);
    if (ok != 0) {
        _ = initOnceComplete(once, 0, local_ctx);
        if (context) |ctx_out| ctx_out.* = local_ctx;
        return true;
    } else {
        _ = initOnceComplete(once, INIT_ONCE_INIT_FAILED, null);
        return false;
    }
}

// WaitOnAddress / WakeByAddressSingle / WakeByAddressAll
const WAIT_ADDR_BUCKETS: usize = 64;
var g_wait_addr_gens: [WAIT_ADDR_BUCKETS]std.atomic.Value(u32) = @splat(std.atomic.Value(u32).init(0));

fn waitAddrBucket(addr: usize) *std.atomic.Value(u32) {
    return &g_wait_addr_gens[(addr >> 3) & (WAIT_ADDR_BUCKETS - 1)];
}

fn addressEqualsCompare(addr: *const anyopaque, cmp: *const anyopaque, size: usize) bool {
    return switch (size) {
        1 => @atomicLoad(u8, @as(*const u8, @ptrCast(addr)), .acquire) == @as(*const u8, @ptrCast(cmp)).*,
        2 => @atomicLoad(u16, @as(*const u16, @ptrCast(@alignCast(addr))), .acquire) == @as(*const u16, @ptrCast(@alignCast(cmp))).*,
        4 => @atomicLoad(u32, @as(*const u32, @ptrCast(@alignCast(addr))), .acquire) == @as(*const u32, @ptrCast(@alignCast(cmp))).*,
        8 => if (@sizeOf(usize) >= 8)
            @atomicLoad(u64, @as(*const u64, @ptrCast(@alignCast(addr))), .acquire) == @as(*const u64, @ptrCast(@alignCast(cmp))).*
        else blk: {
            const a32: *const [2]u32 = @ptrCast(@alignCast(addr));
            const c32: *const [2]u32 = @ptrCast(@alignCast(cmp));
            break :blk @atomicLoad(u32, &a32[0], .acquire) == c32[0] and @atomicLoad(u32, &a32[1], .acquire) == c32[1];
        },
        else => false,
    };
}

pub fn waitOnAddress(
    address: ?*const anyopaque,
    compare_address: ?*const anyopaque,
    address_size: SIZE_T,
    timeout_ms: DWORD,
) bool {
    const addr = address orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    };
    const cmp = compare_address orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    };
    if (address_size != 1 and address_size != 2 and address_size != 4 and address_size != 8) {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    }

    const bucket = waitAddrBucket(@intFromPtr(addr));
    const start_gen = bucket.load(.acquire);
    if (!addressEqualsCompare(addr, cmp, address_size)) return true;

    if (timeout_ms == 0) {
        setLastError(ERROR_TIMEOUT);
        return false;
    }

    const max_spins: u64 = if (timeout_ms == INFINITE) 1_000_000_000 else @as(u64, timeout_ms) * 2000;
    var i: u64 = 0;
    while (i < max_spins) : (i += 1) {
        if (bucket.load(.acquire) != start_gen or !addressEqualsCompare(addr, cmp, address_size)) {
            return true;
        }
        std.atomic.spinLoopHint();
    }
    setLastError(ERROR_TIMEOUT);
    return false;
}

pub fn wakeByAddressSingle(address: ?*const anyopaque) void {
    const addr = address orelse return;
    _ = waitAddrBucket(@intFromPtr(addr)).fetchAdd(1, .release);
}

pub fn wakeByAddressAll(address: ?*const anyopaque) void {
    const addr = address orelse return;
    _ = waitAddrBucket(@intFromPtr(addr)).fetchAdd(2, .release);
}

// ============================================================================
// 3. ThreadPool (TpWork / TpPool / TpCleanupGroup)
// ============================================================================

pub const TP_WORK_CALLBACK = *const fn (
    instance: PVOID,
    context: PVOID,
    work: PVOID,
) callconv(win_cc) void;

pub const TpCleanupGroup = struct {
    in_use: bool = false,
    magic: u32 = 0,
};

pub const TpWork = struct {
    in_use: bool = false,
    magic: u32 = 0,
    callback: ?TP_WORK_CALLBACK = null,
    context: PVOID = null,
    pending: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    completed: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    cancelled: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
};

const TP_WORK_MAGIC: u32 = 0x5450574B;
const TP_GROUP_MAGIC: u32 = 0x54504347;
const MAX_TP_WORKS: usize = 128;
const MAX_TP_GROUPS: usize = 32;

var g_tp_lock: SpinLock = .{};
var g_tp_works: [MAX_TP_WORKS]TpWork = @splat(.{});
var g_tp_groups: [MAX_TP_GROUPS]TpCleanupGroup = @splat(.{});

pub fn tpAllocWork(
    out_work: *PVOID,
    callback: ?TP_WORK_CALLBACK,
    context: PVOID,
    _: PVOID,
) NTSTATUS {
    const cb = callback orelse return STATUS_INVALID_PARAMETER;
    g_tp_lock.lock();
    defer g_tp_lock.unlock();

    for (0..MAX_TP_WORKS) |i| {
        if (!g_tp_works[i].in_use) {
            g_tp_works[i] = .{
                .in_use = true,
                .magic = TP_WORK_MAGIC,
                .callback = cb,
                .context = context,
                .pending = std.atomic.Value(u32).init(0),
                .completed = std.atomic.Value(u32).init(0),
                .cancelled = std.atomic.Value(u32).init(0),
            };
            out_work.* = @ptrCast(&g_tp_works[i]);
            return STATUS_SUCCESS;
        }
    }
    out_work.* = null;
    return STATUS_NO_MEMORY;
}

pub fn tpPostWork(work_ptr: PVOID) void {
    const ptr = work_ptr orelse return;
    const w: *TpWork = @ptrCast(@alignCast(ptr));
    if (!w.in_use or w.magic != TP_WORK_MAGIC) return;
    _ = w.pending.fetchAdd(1, .acquire);
    if (w.callback) |cb| {
        cb(null, w.context, work_ptr);
    }
    _ = w.pending.fetchSub(1, .release);
    _ = w.completed.fetchAdd(1, .release);
}

pub fn tpWaitForWork(work_ptr: PVOID, cancel_pending: BOOLEAN) void {
    const ptr = work_ptr orelse return;
    const w: *TpWork = @ptrCast(@alignCast(ptr));
    if (!w.in_use or w.magic != TP_WORK_MAGIC) return;
    if (cancel_pending != 0) w.cancelled.store(1, .release);
    while (w.pending.load(.acquire) > 0) {
        std.atomic.spinLoopHint();
    }
}

pub fn tpReleaseWork(work_ptr: PVOID) void {
    const ptr = work_ptr orelse return;
    const w: *TpWork = @ptrCast(@alignCast(ptr));
    g_tp_lock.lock();
    defer g_tp_lock.unlock();
    if (w.in_use and w.magic == TP_WORK_MAGIC) {
        w.in_use = false;
        w.magic = 0;
        w.callback = null;
        w.context = null;
    }
}

pub fn tpAllocCleanupGroup(out_group: *PVOID) NTSTATUS {
    g_tp_lock.lock();
    defer g_tp_lock.unlock();
    for (0..MAX_TP_GROUPS) |i| {
        if (!g_tp_groups[i].in_use) {
            g_tp_groups[i] = .{ .in_use = true, .magic = TP_GROUP_MAGIC };
            out_group.* = @ptrCast(&g_tp_groups[i]);
            return STATUS_SUCCESS;
        }
    }
    out_group.* = null;
    return STATUS_NO_MEMORY;
}

pub fn tpReleaseCleanupGroup(group_ptr: PVOID) void {
    const ptr = group_ptr orelse return;
    const g: *TpCleanupGroup = @ptrCast(@alignCast(ptr));
    g_tp_lock.lock();
    defer g_tp_lock.unlock();
    if (g.in_use and g.magic == TP_GROUP_MAGIC) {
        g.in_use = false;
        g.magic = 0;
    }
}

// ============================================================================
// 4. Fibers (with Architecture-Guarded Inline Assembly) & 5. TLS / FLS
// ============================================================================

pub const FIBER_START_ROUTINE = *const fn (param: PVOID) callconv(win_cc) void;
pub const FLS_CALLBACK = *const fn (fls_data: PVOID) callconv(win_cc) void;

pub const TLS_OUT_OF_INDEXES: DWORD = 0xFFFFFFFF;
pub const FLS_OUT_OF_INDEXES: DWORD = 0xFFFFFFFF;

const MAX_TLS_SLOTS: usize = 128;
const MAX_FLS_SLOTS: usize = 64;
const MAX_FIBERS: usize = 32;
const FIBER_STACK_SIZE: usize = 64 * 1024;
const FIBER_MAGIC: u32 = 0x46494252;

pub const FiberRegisters = extern struct {
    // x86_64: rsp, rbp, rbx, rdi, rsi, r12, r13, r14, r15, rip
    // aarch64: x19..x28 (10), x29, x30, sp (13 total)
    r: [16]u64 = @splat(0),
};

pub const Fiber = struct {
    magic: u32 = 0,
    in_use: bool = false,
    is_thread_fiber: bool = false,
    started: bool = false,
    data: PVOID = null,
    start_routine: ?FIBER_START_ROUTINE = null,
    caller_fiber: ?*Fiber = null,
    regs: FiberRegisters = .{},
    fls_slots: [MAX_FLS_SLOTS]PVOID = @splat(null),
    stack_index: usize = MAX_FIBERS,
};

var g_fiber_lock: SpinLock = .{};
var g_fibers: [MAX_FIBERS]Fiber = @splat(.{});
var g_fiber_stacks: [MAX_FIBERS][FIBER_STACK_SIZE]u8 align(16) = @splat(@splat(0));

threadlocal var tls_current_fiber: ?*Fiber = null;
threadlocal var tls_slots: [MAX_TLS_SLOTS]PVOID = @splat(null);
threadlocal var tls_fls_fallback: [MAX_FLS_SLOTS]PVOID = @splat(null);

var g_tls_bitmap: [4]std.atomic.Value(u32) = @splat(std.atomic.Value(u32).init(0));
var g_fls_bitmap: [2]std.atomic.Value(u32) = @splat(std.atomic.Value(u32).init(0));
var g_fls_callbacks: [MAX_FLS_SLOTS]?FLS_CALLBACK = @splat(null);

fn runFlsDestructors(slots: *[MAX_FLS_SLOTS]PVOID) void {
    for (0..MAX_FLS_SLOTS) |i| {
        const w = i / 32;
        const b: u5 = @intCast(i % 32);
        if ((g_fls_bitmap[w].load(.acquire) & (@as(u32, 1) << b)) != 0) {
            if (slots[i]) |val| {
                slots[i] = null;
                if (g_fls_callbacks[i]) |cb| cb(val);
            }
        }
    }
}

fn fiberTrampoline() callconv(.c) noreturn {
    const cur = tls_current_fiber.?;
    cur.started = true;
    if (cur.start_routine) |entry| {
        entry(cur.data);
    }
    if (cur.caller_fiber) |caller| {
        switchToFiber(@ptrCast(caller));
    }
    while (true) {
        std.atomic.spinLoopHint();
    }
}

fn swapFiberContextX64Win() callconv(.naked) void {
    // Win64 ABI: from = rcx, to = rdx
    asm volatile (
        \\movq %%rsp, 0(%%rcx)
        \\movq %%rbp, 8(%%rcx)
        \\movq %%rbx, 16(%%rcx)
        \\movq %%rdi, 24(%%rcx)
        \\movq %%rsi, 32(%%rcx)
        \\movq %%r12, 40(%%rcx)
        \\movq %%r13, 48(%%rcx)
        \\movq %%r14, 56(%%rcx)
        \\movq %%r15, 64(%%rcx)
        \\movq (%%rsp), %%rax
        \\movq %%rax, 72(%%rcx)
        \\movq 0(%%rdx), %%rsp
        \\movq 8(%%rdx), %%rbp
        \\movq 16(%%rdx), %%rbx
        \\movq 24(%%rdx), %%rdi
        \\movq 32(%%rdx), %%rsi
        \\movq 40(%%rdx), %%r12
        \\movq 48(%%rdx), %%r13
        \\movq 56(%%rdx), %%r14
        \\movq 64(%%rdx), %%r15
        \\movq 72(%%rdx), %%rax
        \\movq %%rax, (%%rsp)
        \\ret
    );
}

fn swapFiberContextX64SysV() callconv(.naked) void {
    // SysV x86_64 ABI: from = rdi, to = rsi
    asm volatile (
        \\movq %%rsp, 0(%%rdi)
        \\movq %%rbp, 8(%%rdi)
        \\movq %%rbx, 16(%%rdi)
        \\movq %%rdi, 24(%%rdi)
        \\movq %%rsi, 32(%%rdi)
        \\movq %%r12, 40(%%rdi)
        \\movq %%r13, 48(%%rdi)
        \\movq %%r14, 56(%%rdi)
        \\movq %%r15, 64(%%rdi)
        \\movq (%%rsp), %%rax
        \\movq %%rax, 72(%%rdi)
        \\movq 0(%%rsi), %%rsp
        \\movq 8(%%rsi), %%rbp
        \\movq 16(%%rsi), %%rbx
        \\movq 40(%%rsi), %%r12
        \\movq 48(%%rsi), %%r13
        \\movq 56(%%rsi), %%r14
        \\movq 64(%%rsi), %%r15
        \\movq 72(%%rsi), %%rax
        \\movq %%rax, (%%rsp)
        \\movq 24(%%rsi), %%rdi
        \\movq 32(%%rsi), %%rsi
        \\ret
    );
}

fn swapFiberContextArm64() callconv(.naked) void {
    // AAPCS64 (both Windows & Linux): from = x0, to = x1
    asm volatile (
        \\stp x19, x20, [x0, #0]
        \\stp x21, x22, [x0, #16]
        \\stp x23, x24, [x0, #32]
        \\stp x25, x26, [x0, #48]
        \\stp x27, x28, [x0, #64]
        \\stp x29, x30, [x0, #80]
        \\mov x9, sp
        \\str x9, [x0, #96]
        \\ldp x19, x20, [x1, #0]
        \\ldp x21, x22, [x1, #16]
        \\ldp x23, x24, [x1, #32]
        \\ldp x25, x26, [x1, #48]
        \\ldp x27, x28, [x1, #64]
        \\ldp x29, x30, [x1, #80]
        \\ldr x9, [x1, #96]
        \\mov sp, x9
        \\ret
    );
}

fn initFiberArchContext(f: *Fiber, stack_idx: usize) void {
    const stack_ptr = @intFromPtr(&g_fiber_stacks[stack_idx][0]);
    const stack_top = (stack_ptr + FIBER_STACK_SIZE - 64) & ~@as(usize, 15);
    f.regs = .{};
    if (builtin.cpu.arch == .x86_64) {
        // swapFiberContext executes `ret` which pops 8 bytes, leaving rsp % 16 == 8 on entry
        f.regs.r[0] = @intCast(stack_top - 16); // rsp
        f.regs.r[1] = 0; // rbp
        f.regs.r[9] = @intCast(@intFromPtr(&fiberTrampoline)); // rip
    } else if (builtin.cpu.arch == .aarch64) {
        f.regs.r[10] = 0; // x29 (fp)
        f.regs.r[11] = @intCast(@intFromPtr(&fiberTrampoline)); // x30 (lr)
        f.regs.r[12] = @intCast(stack_top); // sp (16-byte aligned)
    }
}

pub fn convertThreadToFiber(param: PVOID) PVOID {
    if (tls_current_fiber) |existing| {
        existing.data = param;
        return @ptrCast(existing);
    }
    g_fiber_lock.lock();
    defer g_fiber_lock.unlock();
    for (0..MAX_FIBERS) |i| {
        if (!g_fibers[i].in_use) {
            g_fibers[i] = .{
                .magic = FIBER_MAGIC,
                .in_use = true,
                .is_thread_fiber = true,
                .started = true,
                .data = param,
                .start_routine = null,
                .caller_fiber = null,
                .regs = .{},
                .fls_slots = tls_fls_fallback,
                .stack_index = MAX_FIBERS,
            };
            tls_current_fiber = &g_fibers[i];
            return @ptrCast(&g_fibers[i]);
        }
    }
    setLastError(ERROR_NOT_ENOUGH_MEMORY);
    return null;
}

pub fn convertFiberToThread() bool {
    const cur = tls_current_fiber orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    };
    runFlsDestructors(&cur.fls_slots);
    tls_fls_fallback = cur.fls_slots;
    tls_current_fiber = null;
    g_fiber_lock.lock();
    defer g_fiber_lock.unlock();
    cur.in_use = false;
    cur.magic = 0;
    return true;
}

pub fn createFiber(_: SIZE_T, start_routine: ?FIBER_START_ROUTINE, param: PVOID) PVOID {
    const entry = start_routine orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return null;
    };
    g_fiber_lock.lock();
    defer g_fiber_lock.unlock();
    for (0..MAX_FIBERS) |i| {
        if (!g_fibers[i].in_use) {
            g_fibers[i] = .{
                .magic = FIBER_MAGIC,
                .in_use = true,
                .is_thread_fiber = false,
                .started = false,
                .data = param,
                .start_routine = entry,
                .caller_fiber = null,
                .regs = .{},
                .fls_slots = @splat(null),
                .stack_index = i,
            };
            initFiberArchContext(&g_fibers[i], i);
            return @ptrCast(&g_fibers[i]);
        }
    }
    setLastError(ERROR_NOT_ENOUGH_MEMORY);
    return null;
}

pub fn deleteFiber(fiber_ptr: PVOID) void {
    const ptr = fiber_ptr orelse return;
    const f: *Fiber = @ptrCast(@alignCast(ptr));
    if (!f.in_use or f.magic != FIBER_MAGIC) return;
    runFlsDestructors(&f.fls_slots);
    if (tls_current_fiber == f) tls_current_fiber = null;
    g_fiber_lock.lock();
    defer g_fiber_lock.unlock();
    f.in_use = false;
    f.magic = 0;
    f.data = null;
    f.start_routine = null;
}

pub fn switchToFiber(target_ptr: PVOID) void {
    const ptr = target_ptr orelse return;
    const target: *Fiber = @ptrCast(@alignCast(ptr));
    if (!target.in_use or target.magic != FIBER_MAGIC) return;
    const current = tls_current_fiber orelse return;
    if (current == target) return;

    if (!target.started) {
        target.caller_fiber = current;
    }
    tls_current_fiber = target;

    if (builtin.cpu.arch == .x86_64) {
        if (builtin.os.tag == .windows) {
            const SwapFn = *const fn (*FiberRegisters, *const FiberRegisters) callconv(.winapi) void;
            const swap_fn: SwapFn = @ptrCast(&swapFiberContextX64Win);
            swap_fn(&current.regs, &target.regs);
        } else {
            const SwapFn = *const fn (*FiberRegisters, *const FiberRegisters) callconv(.c) void;
            const swap_fn: SwapFn = @ptrCast(&swapFiberContextX64SysV);
            swap_fn(&current.regs, &target.regs);
        }
    } else if (builtin.cpu.arch == .aarch64) {
        const SwapFn = *const fn (*FiberRegisters, *const FiberRegisters) callconv(.c) void;
        const swap_fn: SwapFn = @ptrCast(&swapFiberContextArm64);
        swap_fn(&current.regs, &target.regs);
    } else {
        // Portable fallback for 32-bit x86
        if (!target.started) {
            target.started = true;
            if (target.start_routine) |entry| entry(target.data);
        }
        tls_current_fiber = current;
    }
}

pub fn getCurrentFiber() PVOID {
    if (tls_current_fiber) |f| return @ptrCast(f);
    return null;
}

pub fn getFiberData() PVOID {
    if (tls_current_fiber) |f| return f.data;
    return null;
}

pub fn isThreadAFiber() bool {
    return tls_current_fiber != null;
}

// TLS
pub fn tlsAlloc() DWORD {
    for (0..4) |word_idx| {
        while (true) {
            const cur = g_tls_bitmap[word_idx].load(.acquire);
            if (cur == std.math.maxInt(u32)) break;
            const free_bit: u5 = @intCast(@ctz(~cur));
            const next = cur | (@as(u32, 1) << free_bit);
            if (g_tls_bitmap[word_idx].cmpxchgWeak(cur, next, .acquire, .monotonic) == null) {
                const idx: usize = word_idx * 32 + free_bit;
                tls_slots[idx] = null;
                return @intCast(idx);
            }
        }
    }
    setLastError(ERROR_NOT_ENOUGH_MEMORY);
    return TLS_OUT_OF_INDEXES;
}

fn isTlsAllocated(idx: DWORD) bool {
    if (idx >= MAX_TLS_SLOTS) return false;
    const w = idx / 32;
    const b: u5 = @intCast(idx % 32);
    return (g_tls_bitmap[w].load(.acquire) & (@as(u32, 1) << b)) != 0;
}

pub fn tlsGetValue(idx: DWORD) PVOID {
    if (!isTlsAllocated(idx)) {
        setLastError(ERROR_INVALID_PARAMETER);
        return null;
    }
    setLastError(ERROR_SUCCESS);
    return tls_slots[idx];
}

pub fn tlsSetValue(idx: DWORD, val: PVOID) bool {
    if (!isTlsAllocated(idx)) {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    }
    tls_slots[idx] = val;
    return true;
}

pub fn tlsFree(idx: DWORD) bool {
    if (!isTlsAllocated(idx)) {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    }
    tls_slots[idx] = null;
    const w = idx / 32;
    const b: u5 = @intCast(idx % 32);
    _ = g_tls_bitmap[w].fetchAnd(~(@as(u32, 1) << b), .release);
    return true;
}

// FLS
fn currentFlsTable() *[MAX_FLS_SLOTS]PVOID {
    if (tls_current_fiber) |f| return &f.fls_slots;
    return &tls_fls_fallback;
}

pub fn flsAlloc(callback: ?FLS_CALLBACK) DWORD {
    for (0..2) |word_idx| {
        while (true) {
            const cur = g_fls_bitmap[word_idx].load(.acquire);
            if (cur == std.math.maxInt(u32)) break;
            const free_bit: u5 = @intCast(@ctz(~cur));
            const next = cur | (@as(u32, 1) << free_bit);
            if (g_fls_bitmap[word_idx].cmpxchgWeak(cur, next, .acquire, .monotonic) == null) {
                const idx: usize = word_idx * 32 + free_bit;
                g_fls_callbacks[idx] = callback;
                currentFlsTable()[idx] = null;
                return @intCast(idx);
            }
        }
    }
    setLastError(ERROR_NOT_ENOUGH_MEMORY);
    return FLS_OUT_OF_INDEXES;
}

fn isFlsAllocated(idx: DWORD) bool {
    if (idx >= MAX_FLS_SLOTS) return false;
    const w = idx / 32;
    const b: u5 = @intCast(idx % 32);
    return (g_fls_bitmap[w].load(.acquire) & (@as(u32, 1) << b)) != 0;
}

pub fn flsGetValue(idx: DWORD) PVOID {
    if (!isFlsAllocated(idx)) {
        setLastError(ERROR_INVALID_PARAMETER);
        return null;
    }
    setLastError(ERROR_SUCCESS);
    return currentFlsTable()[idx];
}

pub fn flsSetValue(idx: DWORD, val: PVOID) bool {
    if (!isFlsAllocated(idx)) {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    }
    currentFlsTable()[idx] = val;
    return true;
}

pub fn flsFree(idx: DWORD) bool {
    if (!isFlsAllocated(idx)) {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    }
    const cb = g_fls_callbacks[idx];
    const tbl = currentFlsTable();
    if (tbl[idx]) |val| {
        tbl[idx] = null;
        if (cb) |dtor| dtor(val);
    }
    g_fls_callbacks[idx] = null;
    const w = idx / 32;
    const b: u5 = @intCast(idx % 32);
    _ = g_fls_bitmap[w].fetchAnd(~(@as(u32, 1) << b), .release);
    return true;
}

// ============================================================================
// 6. SEH / VEH & Context Capture
// ============================================================================

pub const EXCEPTION_CONTINUE_SEARCH: LONG = 0;
pub const EXCEPTION_CONTINUE_EXECUTION: LONG = -1;

pub const EXCEPTION_RECORD = extern struct {
    exception_code: DWORD = 0,
    exception_flags: DWORD = 0,
    exception_record: ?*EXCEPTION_RECORD = null,
    exception_address: PVOID = null,
    number_parameters: DWORD = 0,
    exception_information: [15]usize = @splat(0),
};

pub const CONTEXT = extern struct {
    context_flags: DWORD = 0,
    reserved: DWORD = 0,
    ip: u64 = 0,
    sp: u64 = 0,
    fp: u64 = 0,
    regs: [16]u64 = @splat(0),
    flags: u64 = 0,
};

pub const EXCEPTION_POINTERS = extern struct {
    exception_record: *EXCEPTION_RECORD,
    context_record: *CONTEXT,
};

pub const VECTORED_EXCEPTION_HANDLER = *const fn (
    exception_info: *EXCEPTION_POINTERS,
) callconv(win_cc) LONG;

const MAX_VEH: usize = 32;
const VehNode = struct {
    in_use: bool = false,
    handler: ?VECTORED_EXCEPTION_HANDLER = null,
    order: u64 = 0,
};

var g_veh_lock: SpinLock = .{};
var g_veh_nodes: [MAX_VEH]VehNode = @splat(.{});
var g_veh_seq_hi: u64 = 0x80000000;
var g_veh_seq_lo: u64 = 0x80000000;

pub fn rtlAddVectoredExceptionHandler(first: ULONG, handler: ?VECTORED_EXCEPTION_HANDLER) PVOID {
    const h = handler orelse return null;
    g_veh_lock.lock();
    defer g_veh_lock.unlock();

    for (0..MAX_VEH) |i| {
        if (!g_veh_nodes[i].in_use) {
            const ord = if (first != 0) blk: {
                g_veh_seq_lo -= 1;
                break :blk g_veh_seq_lo;
            } else blk: {
                g_veh_seq_hi += 1;
                break :blk g_veh_seq_hi;
            };
            g_veh_nodes[i] = .{ .in_use = true, .handler = h, .order = ord };
            return @ptrCast(&g_veh_nodes[i]);
        }
    }
    return null;
}

pub fn rtlRemoveVectoredExceptionHandler(handle: PVOID) ULONG {
    const ptr = handle orelse return 0;
    const base_addr = @intFromPtr(&g_veh_nodes[0]);
    const end_addr = base_addr + @sizeOf(@TypeOf(g_veh_nodes));
    const addr = @intFromPtr(ptr);
    if (addr < base_addr or addr >= end_addr) return 0;

    g_veh_lock.lock();
    defer g_veh_lock.unlock();
    const node: *VehNode = @ptrCast(@alignCast(ptr));
    if (!node.in_use) return 0;
    node.in_use = false;
    node.handler = null;
    return 1;
}

pub fn rtlDispatchVectoredException(info: *EXCEPTION_POINTERS) LONG {
    var snapshot: [MAX_VEH]VehNode = undefined;
    var count: usize = 0;

    g_veh_lock.lock();
    for (g_veh_nodes) |n| {
        if (n.in_use and n.handler != null) {
            snapshot[count] = n;
            count += 1;
        }
    }
    g_veh_lock.unlock();

    // Insertion sort by order ascending
    var i: usize = 1;
    while (i < count) : (i += 1) {
        const key = snapshot[i];
        var j = i;
        while (j > 0 and snapshot[j - 1].order > key.order) : (j -= 1) {
            snapshot[j] = snapshot[j - 1];
        }
        snapshot[j] = key;
    }

    for (0..count) |k| {
        if (snapshot[k].handler) |cb| {
            const res = cb(info);
            if (res == EXCEPTION_CONTINUE_EXECUTION) return EXCEPTION_CONTINUE_EXECUTION;
        }
    }
    return EXCEPTION_CONTINUE_SEARCH;
}

pub fn rtlCaptureContext(ctx: *CONTEXT) void {
    ctx.* = .{};
    ctx.context_flags = 0x0010000F; // CONTEXT_FULL
    ctx.ip = @returnAddress();

    if (builtin.cpu.arch == .x86_64) {
        var sp_v: u64 = 0;
        var bp_v: u64 = 0;
        var bx_v: u64 = 0;
        asm volatile (
            \\movq %%rsp, %[sp]
            \\movq %%rbp, %[bp]
            \\movq %%rbx, %[bx]
            : [sp] "=r" (sp_v),
              [bp] "=r" (bp_v),
              [bx] "=r" (bx_v),
        );
        ctx.sp = sp_v;
        ctx.fp = bp_v;
        ctx.regs[0] = bx_v;
    } else if (builtin.cpu.arch == .aarch64) {
        var sp_v: u64 = 0;
        var fp_v: u64 = 0;
        var lr_v: u64 = 0;
        asm volatile (
            \\mov %[sp], sp
            \\mov %[fp], x29
            \\mov %[lr], x30
            : [sp] "=r" (sp_v),
              [fp] "=r" (fp_v),
              [lr] "=r" (lr_v),
        );
        ctx.sp = sp_v;
        ctx.fp = fp_v;
        ctx.regs[0] = lr_v;
    } else {
        ctx.sp = @intFromPtr(ctx);
        ctx.fp = @frameAddress();
    }
}

pub fn rtlUnwind(_: PVOID, _: PVOID, _: ?*EXCEPTION_RECORD, _: PVOID) void {}

pub fn rtlCaptureStackBackTrace(
    frames_to_skip: ULONG,
    frames_to_capture: ULONG,
    back_trace: ?[*]PVOID,
    back_trace_hash: ?*ULONG,
) WORD {
    const out = back_trace orelse return 0;
    if (frames_to_capture == 0) return 0;
    if (frames_to_skip > 0) {
        if (back_trace_hash) |h| h.* = 0;
        return 0;
    }
    const ret = @returnAddress();
    out[0] = @ptrFromInt(ret);
    if (back_trace_hash) |h| {
        h.* = @truncate(ret ^ (ret >> 16));
    }
    return 1;
}

// ============================================================================
// 7. RTL Data Structures & Utilities (Bitmap, CRC32, PRNG, Time, Paths, Math)
// ============================================================================

pub const RTL_BITMAP = extern struct {
    size_of_bitmap: ULONG,
    buffer: ?[*]ULONG,
};

pub fn initializeBitMap(bm: *RTL_BITMAP, buffer: ?[*]ULONG, size_in_bits: ULONG) void {
    bm.size_of_bitmap = size_in_bits;
    bm.buffer = buffer;
}

pub fn setBits(bm: *RTL_BITMAP, start_idx: ULONG, count: ULONG) void {
    const buf = bm.buffer orelse return;
    if (start_idx >= bm.size_of_bitmap) return;
    const end_idx: u32 = @min(bm.size_of_bitmap, start_idx +| count);
    var i = start_idx;
    while (i < end_idx) : (i += 1) {
        buf[i >> 5] |= (@as(u32, 1) << @intCast(i & 31));
    }
}

pub fn clearBits(bm: *RTL_BITMAP, start_idx: ULONG, count: ULONG) void {
    const buf = bm.buffer orelse return;
    if (start_idx >= bm.size_of_bitmap) return;
    const end_idx: u32 = @min(bm.size_of_bitmap, start_idx +| count);
    var i = start_idx;
    while (i < end_idx) : (i += 1) {
        buf[i >> 5] &= ~(@as(u32, 1) << @intCast(i & 31));
    }
}

pub fn areBitsSet(bm: *const RTL_BITMAP, start_idx: ULONG, length: ULONG) BOOLEAN {
    const buf = bm.buffer orelse return 0;
    if (length == 0) return 0;
    if (start_idx >= bm.size_of_bitmap or start_idx +| length > bm.size_of_bitmap) return 0;
    var i = start_idx;
    const end_idx = start_idx + length;
    while (i < end_idx) : (i += 1) {
        if ((buf[i >> 5] & (@as(u32, 1) << @intCast(i & 31))) == 0) return 0;
    }
    return 1;
}

pub fn areBitsClear(bm: *const RTL_BITMAP, start_idx: ULONG, length: ULONG) BOOLEAN {
    const buf = bm.buffer orelse return 0;
    if (length == 0) return 0;
    if (start_idx >= bm.size_of_bitmap or start_idx +| length > bm.size_of_bitmap) return 0;
    var i = start_idx;
    const end_idx = start_idx + length;
    while (i < end_idx) : (i += 1) {
        if ((buf[i >> 5] & (@as(u32, 1) << @intCast(i & 31))) != 0) return 0;
    }
    return 1;
}

pub fn numberOfSetBits(bm: *const RTL_BITMAP) ULONG {
    const buf = bm.buffer orelse return 0;
    const full_words = bm.size_of_bitmap >> 5;
    const rem_bits: u5 = @intCast(bm.size_of_bitmap & 31);
    var total: u32 = 0;
    for (0..full_words) |w| {
        total += @popCount(buf[w]);
    }
    if (rem_bits != 0) {
        const mask = (@as(u32, 1) << rem_bits) - 1;
        total += @popCount(buf[full_words] & mask);
    }
    return total;
}

pub fn findClearBitsAndSet(bm: *RTL_BITMAP, number_to_find: ULONG, hint_index: ULONG) ULONG {
    const buf = bm.buffer orelse return 0xFFFFFFFF;
    if (number_to_find == 0) return if (hint_index < bm.size_of_bitmap) hint_index else 0;
    if (number_to_find > bm.size_of_bitmap) return 0xFFFFFFFF;
    const start_hint = if (hint_index < bm.size_of_bitmap) hint_index else 0;

    // Pass 1: [start_hint .. size_of_bitmap], Pass 2: [0 .. start_hint + number_to_find - 1]
    const passes = [2][2]u32{
        .{ start_hint, bm.size_of_bitmap },
        .{ 0, @min(bm.size_of_bitmap, start_hint +| (number_to_find - 1)) },
    };

    for (passes) |range| {
        var run_start: u32 = range[0];
        var run_len: u32 = 0;
        var i: u32 = range[0];
        while (i < range[1]) : (i += 1) {
            const bit_is_set = (buf[i >> 5] & (@as(u32, 1) << @intCast(i & 31))) != 0;
            if (!bit_is_set) {
                if (run_len == 0) run_start = i;
                run_len += 1;
                if (run_len == number_to_find) {
                    setBits(bm, run_start, number_to_find);
                    return run_start;
                }
            } else {
                run_len = 0;
            }
        }
    }
    return 0xFFFFFFFF;
}

// IEEE 802.3 CRC-32
const crc32_table: [256]u32 = blk: {
    @setEvalBranchQuota(4096);
    var t: [256]u32 = undefined;
    for (0..256) |i| {
        var c: u32 = @intCast(i);
        for (0..8) |_| {
            c = if ((c & 1) != 0) (c >> 1) ^ 0xEDB88320 else c >> 1;
        }
        t[i] = c;
    }
    break :blk t;
};

pub fn rtlComputeCrc32(partial_crc: ULONG, buffer: ?[*]const u8, length: SIZE_T) ULONG {
    const ptr = buffer orelse return partial_crc;
    var crc: u32 = ~partial_crc;
    for (0..length) |i| {
        crc = crc32_table[(crc ^ ptr[i]) & 0xFF] ^ (crc >> 8);
    }
    return ~crc;
}

// NT Lehmer / Park-Miller LCG (matches RtlUniform / RtlRandomEx semantics)
pub fn rtlUniform(seed: *ULONG) ULONG {
    const prod: u64 = @as(u64, seed.*) * 0x7FFFFFED + 0x7FFFFFC3;
    const next: u32 = @intCast(prod % 0x7FFFFFFF);
    seed.* = next;
    return next;
}

pub fn rtlRandomEx(seed: *ULONG) ULONG {
    return rtlUniform(seed);
}

pub fn rtlExtendedLargeIntegerDivide(dividend: u64, divisor: u32, remainder: ?*u32) u64 {
    if (divisor == 0) {
        if (remainder) |r| r.* = 0;
        return 0;
    }
    const q = dividend / divisor;
    if (remainder) |r| r.* = @intCast(dividend % divisor);
    return q;
}

// 1601 Windows FILETIME Calendar Math
pub const TICKS_PER_MS: i64 = 10_000;
pub const TICKS_PER_SEC: i64 = 10_000_000;
pub const TICKS_PER_DAY: i64 = 864_000_000_000;
pub const DAYS_1601_TO_1970: i64 = 134_774;

fn isLeapYear(y: i32) bool {
    return (@mod(y, 4) == 0 and @mod(y, 100) != 0) or (@mod(y, 400) == 0);
}

fn daysInMonth(y: i32, m: i32) i32 {
    return switch (m) {
        1, 3, 5, 7, 8, 10, 12 => 31,
        4, 6, 9, 11 => 30,
        2 => if (isLeapYear(y)) 29 else 28,
        else => 0,
    };
}

pub fn rtlTimeToTimeFields(time_ptr: *const i64, fields: *TIME_FIELDS) void {
    const ticks: i64 = if (time_ptr.* < 0) 0 else time_ptr.*;
    const days_since_1601 = @divTrunc(ticks, TICKS_PER_DAY);
    const rem_day = @rem(ticks, TICKS_PER_DAY);

    const total_ms = @divTrunc(rem_day, TICKS_PER_MS);
    const ms: i16 = @intCast(@rem(total_ms, 1000));
    const total_sec = @divTrunc(total_ms, 1000);
    const sec: i16 = @intCast(@rem(total_sec, 60));
    const total_min = @divTrunc(total_sec, 60);
    const min: i16 = @intCast(@rem(total_min, 60));
    const hour: i16 = @intCast(@divTrunc(total_min, 60));

    // Civil from days (relative to 0000-03-01)
    const z: i64 = days_since_1601 - DAYS_1601_TO_1970 + 719468;
    const era: i64 = @divFloor(z, 146097);
    const doe: u64 = @intCast(z - era * 146097);
    const yoe: u64 = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    const y: i64 = @as(i64, @intCast(yoe)) + era * 400;
    const doy: u64 = doe - (365 * yoe + yoe / 4 - yoe / 100);
    const mp: u64 = (5 * doy + 2) / 153;
    const d: u64 = doy - (153 * mp + 2) / 5 + 1;
    const m: u64 = if (mp < 10) mp + 3 else mp - 9;
    const year: i64 = if (m <= 2) y + 1 else y;
    const weekday: i16 = @intCast(@mod(days_since_1601 + 1, 7));

    fields.* = .{
        .Year = @intCast(year),
        .Month = @intCast(m),
        .Day = @intCast(d),
        .Hour = hour,
        .Minute = min,
        .Second = sec,
        .Milliseconds = ms,
        .Weekday = weekday,
    };
}

pub fn rtlTimeFieldsToTime(fields: *const TIME_FIELDS, time_out: *i64) BOOLEAN {
    if (fields.Year < 1601 or fields.Year > 9999) return 0;
    if (fields.Month < 1 or fields.Month > 12) return 0;
    if (fields.Day < 1 or fields.Day > daysInMonth(fields.Year, fields.Month)) return 0;
    if (fields.Hour < 0 or fields.Hour > 23) return 0;
    if (fields.Minute < 0 or fields.Minute > 59) return 0;
    if (fields.Second < 0 or fields.Second > 59) return 0;
    if (fields.Milliseconds < 0 or fields.Milliseconds > 999) return 0;

    const y_adj: i64 = if (fields.Month <= 2) @as(i64, fields.Year) - 1 else @as(i64, fields.Year);
    const era: i64 = @divFloor(y_adj, 400);
    const yoe: u64 = @intCast(y_adj - era * 400);
    const m_adj: u64 = if (fields.Month > 2) @intCast(fields.Month - 3) else @intCast(fields.Month + 9);
    const doy: u64 = (153 * m_adj + 2) / 5 + @as(u64, @intCast(fields.Day)) - 1;
    const doe: u64 = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    const days_since_1970: i64 = era * 146097 + @as(i64, @intCast(doe)) - 719468;
    const days_since_1601: i64 = days_since_1970 + DAYS_1601_TO_1970;

    const day_ticks = days_since_1601 * TICKS_PER_DAY;
    const tod_ms: i64 = (((@as(i64, fields.Hour) * 60 + fields.Minute) * 60) + fields.Second) * 1000 + fields.Milliseconds;
    time_out.* = day_ticks + tod_ms * TICKS_PER_MS;
    return 1;
}

// DOS / NT Path Helpers
pub const RTL_PATH_TYPE_UNKNOWN: u32 = 0;
pub const RTL_PATH_TYPE_UNC_ABSOLUTE: u32 = 1;
pub const RTL_PATH_TYPE_DRIVE_ABSOLUTE: u32 = 2;
pub const RTL_PATH_TYPE_DRIVE_RELATIVE: u32 = 3;
pub const RTL_PATH_TYPE_ROOTED: u32 = 4;
pub const RTL_PATH_TYPE_RELATIVE: u32 = 5;
pub const RTL_PATH_TYPE_LOCAL_DEVICE: u32 = 6;
pub const RTL_PATH_TYPE_ROOT_LOCAL_DEVICE: u32 = 7;

fn isSlash(c: WCHAR) bool {
    return c == '\\' or c == '/';
}

fn isAsciiAlpha(c: WCHAR) bool {
    return (c >= 'A' and c <= 'Z') or (c >= 'a' and c <= 'z');
}

pub fn upcaseChar(c: WCHAR) WCHAR {
    if (c >= 'a' and c <= 'z') return c - ('a' - 'A');
    return c;
}

pub fn downcaseChar(c: WCHAR) WCHAR {
    if (c >= 'A' and c <= 'Z') return c + ('a' - 'A');
    return c;
}

pub fn rtlDetermineDosPathNameType(path: []const WCHAR) u32 {
    if (path.len == 0) return RTL_PATH_TYPE_RELATIVE;
    if (isSlash(path[0])) {
        if (path.len >= 2 and isSlash(path[1])) {
            if (path.len >= 3 and (path[2] == '.' or path[2] == '?')) {
                if (path.len == 3) return RTL_PATH_TYPE_ROOT_LOCAL_DEVICE;
                if (isSlash(path[3])) return RTL_PATH_TYPE_LOCAL_DEVICE;
            }
            return RTL_PATH_TYPE_UNC_ABSOLUTE;
        }
        return RTL_PATH_TYPE_ROOTED;
    }
    if (path.len >= 2 and isAsciiAlpha(path[0]) and path[1] == ':') {
        if (path.len >= 3 and isSlash(path[2])) return RTL_PATH_TYPE_DRIVE_ABSOLUTE;
        return RTL_PATH_TYPE_DRIVE_RELATIVE;
    }
    return RTL_PATH_TYPE_RELATIVE;
}

fn matchDeviceWord(word: []const WCHAR) bool {
    if (word.len == 3) {
        const c0 = upcaseChar(word[0]);
        const c1 = upcaseChar(word[1]);
        const c2 = upcaseChar(word[2]);
        if (c0 == 'C' and c1 == 'O' and c2 == 'N') return true;
        if (c0 == 'P' and c1 == 'R' and c2 == 'N') return true;
        if (c0 == 'A' and c1 == 'U' and c2 == 'X') return true;
        if (c0 == 'N' and c1 == 'U' and c2 == 'L') return true;
    } else if (word.len == 4) {
        const c0 = upcaseChar(word[0]);
        const c1 = upcaseChar(word[1]);
        const c2 = upcaseChar(word[2]);
        const c3 = word[3];
        if (c3 >= '1' and c3 <= '9') {
            if (c0 == 'C' and c1 == 'O' and c2 == 'M') return true;
            if (c0 == 'L' and c1 == 'P' and c2 == 'T') return true;
        }
    }
    return false;
}

pub fn rtlIsDosDeviceName(path: []const WCHAR) ULONG {
    if (path.len == 0) return 0;
    // Find last path component
    var start: usize = 0;
    for (path, 0..) |c, i| {
        if (isSlash(c)) start = i + 1;
    }
    var end = path.len;
    while (end > start and (path[end - 1] == ':' or path[end - 1] == ' ')) : (end -= 1) {}
    // Strip extension
    var dot = start;
    while (dot < end and path[dot] != '.') : (dot += 1) {}
    const base = path[start..dot];
    if (matchDeviceWord(base)) {
        const offset_bytes: u32 = @intCast(start * 2);
        const len_bytes: u32 = @intCast(base.len * 2);
        return (offset_bytes << 16) | len_bytes;
    }
    return 0;
}

pub fn rtlGetFullPathName(
    name: []const WCHAR,
    dst: []WCHAR,
    file_part: ?*?[*]WCHAR,
) ULONG {
    var norm: [512]WCHAR = undefined;
    var nlen: usize = 0;

    const ptype = rtlDetermineDosPathNameType(name);
    var src_idx: usize = 0;
    var root_len: usize = 0;

    switch (ptype) {
        RTL_PATH_TYPE_DRIVE_ABSOLUTE => {
            norm[0] = upcaseChar(name[0]);
            norm[1] = ':';
            norm[2] = '\\';
            nlen = 3;
            root_len = 3;
            src_idx = 3;
        },
        RTL_PATH_TYPE_DRIVE_RELATIVE => {
            norm[0] = upcaseChar(name[0]);
            norm[1] = ':';
            norm[2] = '\\';
            nlen = 3;
            root_len = 3;
            src_idx = 2;
        },
        RTL_PATH_TYPE_ROOTED => {
            norm[0] = 'C';
            norm[1] = ':';
            norm[2] = '\\';
            nlen = 3;
            root_len = 3;
            src_idx = 1;
        },
        RTL_PATH_TYPE_UNC_ABSOLUTE => {
            norm[0] = '\\';
            norm[1] = '\\';
            nlen = 2;
            root_len = 2;
            src_idx = 2;
        },
        RTL_PATH_TYPE_LOCAL_DEVICE => {
            norm[0] = '\\';
            norm[1] = '\\';
            norm[2] = name[2];
            norm[3] = '\\';
            nlen = 4;
            root_len = 4;
            src_idx = 4;
        },
        else => {
            norm[0] = 'C';
            norm[1] = ':';
            norm[2] = '\\';
            nlen = 3;
            root_len = 3;
            src_idx = 0;
        },
    }

    // Parse and normalize segments
    while (src_idx < name.len) {
        while (src_idx < name.len and isSlash(name[src_idx])) : (src_idx += 1) {}
        if (src_idx >= name.len) break;
        const seg_start = src_idx;
        while (src_idx < name.len and !isSlash(name[src_idx])) : (src_idx += 1) {}
        const seg = name[seg_start..src_idx];

        if (seg.len == 1 and seg[0] == '.') {
            continue;
        }
        if (seg.len == 2 and seg[0] == '.' and seg[1] == '.') {
            if (nlen > root_len) {
                if (norm[nlen - 1] == '\\') nlen -= 1;
                while (nlen > root_len and norm[nlen - 1] != '\\') : (nlen -= 1) {}
            }
            continue;
        }
        if (nlen > root_len and norm[nlen - 1] != '\\') {
            if (nlen < norm.len) {
                norm[nlen] = '\\';
                nlen += 1;
            }
        }
        for (seg) |ch| {
            if (nlen < norm.len) {
                norm[nlen] = ch;
                nlen += 1;
            }
        }
    }

    if (dst.len == 0 or dst.len <= nlen) {
        return @intCast((nlen + 1) * 2);
    }
    for (0..nlen) |i| dst[i] = norm[i];
    dst[nlen] = 0;

    if (file_part) |fp| {
        if (nlen > root_len and dst[nlen - 1] != '\\') {
            var last_sep = nlen;
            while (last_sep > 0 and dst[last_sep - 1] != '\\') : (last_sep -= 1) {}
            fp.* = dst.ptr + last_sep;
        } else {
            fp.* = null;
        }
    }
    return @intCast(nlen * 2);
}

pub fn rtlDosPathNameToNtPathName(dos_name: []const WCHAR, out_buf: []WCHAR) ?usize {
    if (dos_name.len == 0) return null;
    var full: [512]WCHAR = undefined;
    const ptype = rtlDetermineDosPathNameType(dos_name);

    var out_len: usize = 0;
    const prefix_nt = [_]WCHAR{ '\\', '?', '?', '\\' };
    const prefix_unc = [_]WCHAR{ '\\', '?', '?', '\\', 'U', 'N', 'C', '\\' };

    if (ptype == RTL_PATH_TYPE_LOCAL_DEVICE and dos_name.len >= 4) {
        const rest = dos_name[4..];
        if (prefix_nt.len + rest.len + 1 > out_buf.len) return null;
        for (prefix_nt) |c| {
            out_buf[out_len] = c;
            out_len += 1;
        }
        for (rest) |c| {
            out_buf[out_len] = if (c == '/') '\\' else c;
            out_len += 1;
        }
        out_buf[out_len] = 0;
        return out_len;
    }

    const full_bytes = rtlGetFullPathName(dos_name, &full, null);
    const full_chars = full_bytes / 2;
    if (full_chars == 0 or full_chars >= full.len) return null;

    if (ptype == RTL_PATH_TYPE_UNC_ABSOLUTE and full_chars >= 2) {
        const rest = full[2..full_chars];
        if (prefix_unc.len + rest.len + 1 > out_buf.len) return null;
        for (prefix_unc) |c| {
            out_buf[out_len] = c;
            out_len += 1;
        }
        for (rest) |c| {
            out_buf[out_len] = c;
            out_len += 1;
        }
    } else {
        if (prefix_nt.len + full_chars + 1 > out_buf.len) return null;
        for (prefix_nt) |c| {
            out_buf[out_len] = c;
            out_len += 1;
        }
        for (full[0..full_chars]) |c| {
            out_buf[out_len] = c;
            out_len += 1;
        }
    }
    out_buf[out_len] = 0;
    return out_len;
}

// ============================================================================
// 8. NLS / Locale / String / CodePage Engine
// ============================================================================

pub const CSTR_LESS_THAN: i32 = 1;
pub const CSTR_EQUAL: i32 = 2;
pub const CSTR_GREATER_THAN: i32 = 3;

pub const NORM_IGNORECASE: DWORD = 0x00000001;
pub const LINGUISTIC_IGNORECASE: DWORD = 0x00000010;

pub const LCMAP_LOWERCASE: DWORD = 0x00000100;
pub const LCMAP_UPPERCASE: DWORD = 0x00000200;
pub const LCMAP_TITLECASE: DWORD = 0x00000300;
pub const LCMAP_SORTKEY: DWORD = 0x00000400;
pub const LCMAP_BYTEREV: DWORD = 0x00000800;

pub const LOCALE_RETURN_NUMBER: DWORD = 0x20000000;
pub const LOCALE_ILANGUAGE: DWORD = 0x0001;
pub const LOCALE_IDEFAULTCODEPAGE: DWORD = 0x000B;
pub const LOCALE_SLIST: DWORD = 0x000C;
pub const LOCALE_SDECIMAL: DWORD = 0x000E;
pub const LOCALE_STHOUSAND: DWORD = 0x000F;
pub const LOCALE_SCURRENCY: DWORD = 0x0014;
pub const LOCALE_SSHORTDATE: DWORD = 0x001F;
pub const LOCALE_SISO639LANGNAME: DWORD = 0x0059;
pub const LOCALE_SISO3166CTRYNAME: DWORD = 0x005A;
pub const LOCALE_SNAME: DWORD = 0x005C;
pub const LOCALE_SENGLISHLANGUAGENAME: DWORD = 0x1001;
pub const LOCALE_SENGLISHCOUNTRYNAME: DWORD = 0x1002;
pub const LOCALE_STIMEFORMAT: DWORD = 0x1003;
pub const LOCALE_IDEFAULTANSICODEPAGE: DWORD = 0x1004;

pub const CP_ACP: u32 = 0;
pub const CP_OEMCP: u32 = 1;
pub const CP_THREAD_ACP: u32 = 3;
pub const CP_UTF7: u32 = 65000;
pub const CP_UTF8: u32 = 65001;

pub const CPINFO = extern struct {
    max_char_size: u32,
    default_char: [2]u8,
    lead_byte: [12]u8,
};

pub const CPINFOEXW = extern struct {
    max_char_size: u32,
    default_char: [2]u8,
    lead_byte: [12]u8,
    unicode_default_char: WCHAR,
    code_page: u32,
    code_page_name: [260]WCHAR,
};

fn sliceLenW(ptr: [*]const WCHAR, len_in: i32) usize {
    if (len_in >= 0) return @intCast(len_in);
    var i: usize = 0;
    while (ptr[i] != 0) : (i += 1) {}
    return i;
}

pub fn compareStringOrdinal(
    s1_ptr: ?[*]const WCHAR,
    len1_in: i32,
    s2_ptr: ?[*]const WCHAR,
    len2_in: i32,
    ignore_case: BOOL,
) i32 {
    const p1 = s1_ptr orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    const p2 = s2_ptr orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    const l1 = sliceLenW(p1, len1_in);
    const l2 = sliceLenW(p2, len2_in);
    const min_len: usize = @min(l1, l2);

    for (0..min_len) |i| {
        const c1 = if (ignore_case != 0) upcaseChar(p1[i]) else p1[i];
        const c2 = if (ignore_case != 0) upcaseChar(p2[i]) else p2[i];
        if (c1 < c2) return CSTR_LESS_THAN;
        if (c1 > c2) return CSTR_GREATER_THAN;
    }
    if (l1 < l2) return CSTR_LESS_THAN;
    if (l1 > l2) return CSTR_GREATER_THAN;
    return CSTR_EQUAL;
}

pub fn compareStringEx(
    _: ?[*:0]const WCHAR,
    flags: DWORD,
    s1_ptr: ?[*]const WCHAR,
    len1_in: i32,
    s2_ptr: ?[*]const WCHAR,
    len2_in: i32,
) i32 {
    const ignore_case: BOOL = if ((flags & (NORM_IGNORECASE | LINGUISTIC_IGNORECASE)) != 0) 1 else 0;
    return compareStringOrdinal(s1_ptr, len1_in, s2_ptr, len2_in, ignore_case);
}

pub fn lcMapStringEx(
    _: ?[*:0]const WCHAR,
    flags: DWORD,
    src_ptr: ?[*]const WCHAR,
    src_len_in: i32,
    dst_ptr: ?[*]WCHAR,
    dst_len_in: i32,
) i32 {
    const src = src_ptr orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    if (dst_len_in < 0) {
        setLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }
    const include_nul = (src_len_in < 0);
    const src_len = sliceLenW(src, src_len_in);
    const total_in = if (include_nul) src_len + 1 else src_len;

    if ((flags & LCMAP_SORTKEY) != 0) {
        // Produce byte-oriented sort key: primary weights + separator + NUL
        const needed_bytes: usize = src_len + 2;
        if (dst_len_in == 0) return @intCast(needed_bytes);
        const cap_bytes: usize = @intCast(dst_len_in);
        if (cap_bytes < needed_bytes) {
            setLastError(ERROR_INSUFFICIENT_BUFFER);
            return 0;
        }
        const out_bytes: [*]u8 = @ptrCast(dst_ptr orelse {
            setLastError(ERROR_INVALID_PARAMETER);
            return 0;
        });
        const icase = (flags & (NORM_IGNORECASE | LINGUISTIC_IGNORECASE)) != 0;
        for (0..src_len) |i| {
            const c = if (icase) upcaseChar(src[i]) else src[i];
            out_bytes[i] = if (c < 0xFF and c > 1) @intCast(c) else 0xFE;
        }
        out_bytes[src_len] = 1;
        out_bytes[src_len + 1] = 0;
        return @intCast(needed_bytes);
    }

    if (dst_len_in == 0) return @intCast(total_in);
    const dst_cap: usize = @intCast(dst_len_in);
    if (dst_cap < total_in) {
        setLastError(ERROR_INSUFFICIENT_BUFFER);
        return 0;
    }
    const dst = dst_ptr orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };

    const do_lower = (flags & LCMAP_LOWERCASE) != 0;
    const do_upper = (flags & LCMAP_UPPERCASE) != 0;
    const do_title = (flags & LCMAP_TITLECASE) == LCMAP_TITLECASE;
    const do_byterev = (flags & LCMAP_BYTEREV) != 0;

    var word_start = true;
    for (0..src_len) |i| {
        var ch = src[i];
        if (do_title) {
            ch = if (word_start) upcaseChar(ch) else downcaseChar(ch);
            word_start = (ch == ' ' or ch == '\t' or ch == '-');
        } else if (do_upper) {
            ch = upcaseChar(ch);
        } else if (do_lower) {
            ch = downcaseChar(ch);
        }
        if (do_byterev) {
            ch = @byteSwap(ch);
        }
        dst[i] = ch;
    }
    if (include_nul) dst[src_len] = 0;
    return @intCast(total_in);
}

const LocaleData = struct {
    name: []const u8,
    lang: []const u8,
    ctry: []const u8,
    eng_lang: []const u8,
    eng_ctry: []const u8,
    decimal: []const u8,
    thousand: []const u8,
    currency: []const u8,
    list: []const u8,
    short_date: []const u8,
    time_fmt: []const u8,
    ansi_cp: u32,
    oem_cp: u32,
    lcid_hex: []const u8,
};

const LOCALE_EN_US = LocaleData{
    .name = "en-US",
    .lang = "en",
    .ctry = "US",
    .eng_lang = "English",
    .eng_ctry = "United States",
    .decimal = ".",
    .thousand = ",",
    .currency = "$",
    .list = ",",
    .short_date = "M/d/yyyy",
    .time_fmt = "h:mm:ss tt",
    .ansi_cp = 1252,
    .oem_cp = 437,
    .lcid_hex = "0409",
};

const LOCALE_EN_GB = LocaleData{
    .name = "en-GB",
    .lang = "en",
    .ctry = "GB",
    .eng_lang = "English",
    .eng_ctry = "United Kingdom",
    .decimal = ".",
    .thousand = ",",
    .currency = "GBP",
    .list = ",",
    .short_date = "dd/MM/yyyy",
    .time_fmt = "HH:mm:ss",
    .ansi_cp = 1252,
    .oem_cp = 850,
    .lcid_hex = "0809",
};

const LOCALE_JA_JP = LocaleData{
    .name = "ja-JP",
    .lang = "ja",
    .ctry = "JP",
    .eng_lang = "Japanese",
    .eng_ctry = "Japan",
    .decimal = ".",
    .thousand = ",",
    .currency = "JPY",
    .list = ",",
    .short_date = "yyyy/MM/dd",
    .time_fmt = "H:mm:ss",
    .ansi_cp = 932,
    .oem_cp = 932,
    .lcid_hex = "0411",
};

const LOCALE_INVARIANT = LocaleData{
    .name = "",
    .lang = "iv",
    .ctry = "IV",
    .eng_lang = "Invariant Language",
    .eng_ctry = "Invariant Country",
    .decimal = ".",
    .thousand = ",",
    .currency = "$",
    .list = ",",
    .short_date = "MM/dd/yyyy",
    .time_fmt = "HH:mm:ss",
    .ansi_cp = 1252,
    .oem_cp = 437,
    .lcid_hex = "007f",
};

fn matchLocaleAscii(w: [*:0]const WCHAR, ascii: []const u8) bool {
    var i: usize = 0;
    while (w[i] != 0) : (i += 1) {
        if (i >= ascii.len) return false;
        if (downcaseChar(w[i]) != std.ascii.toLower(ascii[i])) return false;
    }
    return i == ascii.len;
}

fn selectLocale(locale_name: ?[*:0]const WCHAR) ?*const LocaleData {
    const loc = locale_name orelse return &LOCALE_EN_US;
    if (loc[0] == 0) return &LOCALE_INVARIANT;
    if (matchLocaleAscii(loc, "en-US") or matchLocaleAscii(loc, "!x-sys-default-locale")) return &LOCALE_EN_US;
    if (matchLocaleAscii(loc, "en-GB")) return &LOCALE_EN_GB;
    if (matchLocaleAscii(loc, "ja-JP")) return &LOCALE_JA_JP;
    return null;
}

pub fn getLocaleInfoEx(
    locale_name: ?[*:0]const WCHAR,
    lc_type: DWORD,
    data: ?[*]WCHAR,
    data_len: i32,
) i32 {
    if (data_len < 0) {
        setLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }
    const loc = selectLocale(locale_name) orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return 0;
    };
    const ret_num = (lc_type & LOCALE_RETURN_NUMBER) != 0;
    const field = lc_type & 0x0000FFFF;

    if (ret_num) {
        const num_val: u32 = switch (field) {
            LOCALE_IDEFAULTANSICODEPAGE => loc.ansi_cp,
            LOCALE_IDEFAULTCODEPAGE => loc.oem_cp,
            else => {
                setLastError(ERROR_INVALID_PARAMETER);
                return 0;
            },
        };
        if (data_len == 0) return 2; // 2 WCHARs = 4 bytes (u32)
        if (data_len < 2 or data == null) {
            setLastError(ERROR_INSUFFICIENT_BUFFER);
            return 0;
        }
        const dst = data.?;
        dst[0] = @truncate(num_val);
        dst[1] = @truncate(num_val >> 16);
        return 2;
    }

    var num_buf: [16]u8 = undefined;
    const str_val: []const u8 = switch (field) {
        LOCALE_SNAME => loc.name,
        LOCALE_SISO639LANGNAME => loc.lang,
        LOCALE_SISO3166CTRYNAME => loc.ctry,
        LOCALE_SENGLISHLANGUAGENAME => loc.eng_lang,
        LOCALE_SENGLISHCOUNTRYNAME => loc.eng_ctry,
        LOCALE_SDECIMAL => loc.decimal,
        LOCALE_STHOUSAND => loc.thousand,
        LOCALE_SCURRENCY => loc.currency,
        LOCALE_SLIST => loc.list,
        LOCALE_SSHORTDATE => loc.short_date,
        LOCALE_STIMEFORMAT => loc.time_fmt,
        LOCALE_ILANGUAGE => loc.lcid_hex,
        LOCALE_IDEFAULTANSICODEPAGE => std.fmt.bufPrint(&num_buf, "{d}", .{loc.ansi_cp}) catch "1252",
        LOCALE_IDEFAULTCODEPAGE => std.fmt.bufPrint(&num_buf, "{d}", .{loc.oem_cp}) catch "437",
        else => {
            setLastError(ERROR_INVALID_PARAMETER);
            return 0;
        },
    };

    const needed: i32 = @intCast(str_val.len + 1);
    if (data_len == 0) return needed;
    if (data_len < needed or data == null) {
        setLastError(ERROR_INSUFFICIENT_BUFFER);
        return 0;
    }
    const dst = data.?;
    for (str_val, 0..) |c, i| dst[i] = c;
    dst[str_val.len] = 0;
    return needed;
}

pub fn isValidCodePage(cp: u32) bool {
    return switch (cp) {
        437, 850, 852, 932, 936, 949, 950, 1200, 1201, 1250...1258, 20127, 28591, CP_UTF7, CP_UTF8 => true,
        else => false,
    };
}

fn resolveCodePage(cp: u32) ?u32 {
    const resolved = switch (cp) {
        CP_ACP, CP_THREAD_ACP => @as(u32, 1252),
        CP_OEMCP => @as(u32, 437),
        else => cp,
    };
    return if (isValidCodePage(resolved)) resolved else null;
}

pub fn getCPInfo(cp_in: u32, info: *CPINFO) bool {
    const cp = resolveCodePage(cp_in) orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    };
    info.* = .{
        .max_char_size = switch (cp) {
            CP_UTF8 => 4,
            CP_UTF7 => 5,
            1200, 1201, 932, 936, 949, 950 => 2,
            else => 1,
        },
        .default_char = .{ '?', 0 },
        .lead_byte = @splat(0),
    };
    if (cp == 932) {
        info.lead_byte[0] = 0x81;
        info.lead_byte[1] = 0x9F;
        info.lead_byte[2] = 0xE0;
        info.lead_byte[3] = 0xFC;
    }
    return true;
}

pub fn getCPInfoEx(cp_in: u32, _: DWORD, info: *CPINFOEXW) bool {
    const cp = resolveCodePage(cp_in) orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    };
    var base_info: CPINFO = undefined;
    if (!getCPInfo(cp, &base_info)) return false;

    info.max_char_size = base_info.max_char_size;
    info.default_char = base_info.default_char;
    info.lead_byte = base_info.lead_byte;
    info.unicode_default_char = '?';
    info.code_page = cp;
    info.code_page_name = @splat(0);

    const desc: []const u8 = switch (cp) {
        CP_UTF8 => "65001 (UTF-8)",
        1252 => "1252  (ANSI - Latin I)",
        437 => "437   (OEM - United States)",
        1200 => "1200  (Unicode UTF-16LE)",
        1201 => "1201  (Unicode UTF-16BE)",
        932 => "932   (ANSI/OEM - Japanese Shift-JIS)",
        else => "Vodka CodePage",
    };
    const n: usize = @min(desc.len, info.code_page_name.len - 1);
    for (0..n) |i| info.code_page_name[i] = desc[i];
    info.code_page_name[n] = 0;
    return true;
}

// ============================================================================
// 9. Atom Table (Global/Local String & Integer Atoms)
// ============================================================================

const MAX_ATOMS: usize = 256;
const MAX_ATOM_NAME: usize = 255;
const ATOM_BASE: ATOM = 0xC000;

const AtomEntry = struct {
    in_use: bool = false,
    ref_count: u32 = 0,
    len: usize = 0,
    name: [MAX_ATOM_NAME + 1]WCHAR = @splat(0),
};

var g_atom_lock: SpinLock = .{};
var g_atoms: [MAX_ATOMS]AtomEntry = @splat(.{});

fn eqlAtomName(a: []const WCHAR, b: []const WCHAR) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (upcaseChar(ca) != upcaseChar(cb)) return false;
    }
    return true;
}

fn parseIntAtom(name: []const WCHAR) ?ATOM {
    if (name.len < 2 or name[0] != '#') return null;
    var val: u32 = 0;
    for (name[1..]) |c| {
        if (c < '0' or c > '9') return null;
        val = val * 10 + (c - '0');
        if (val > 0xBFFF) return null;
    }
    if (val == 0) return null;
    return @intCast(val);
}

pub fn addAtom(name: []const WCHAR) ATOM {
    if (name.len == 0 or name.len > MAX_ATOM_NAME) {
        setLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }
    if (parseIntAtom(name)) |int_atom| return int_atom;

    g_atom_lock.lock();
    defer g_atom_lock.unlock();

    for (0..MAX_ATOMS) |i| {
        if (g_atoms[i].in_use and eqlAtomName(g_atoms[i].name[0..g_atoms[i].len], name)) {
            g_atoms[i].ref_count += 1;
            return ATOM_BASE + @as(ATOM, @intCast(i));
        }
    }
    for (0..MAX_ATOMS) |i| {
        if (!g_atoms[i].in_use) {
            g_atoms[i].in_use = true;
            g_atoms[i].ref_count = 1;
            g_atoms[i].len = name.len;
            for (name, 0..) |c, k| g_atoms[i].name[k] = c;
            g_atoms[i].name[name.len] = 0;
            return ATOM_BASE + @as(ATOM, @intCast(i));
        }
    }
    setLastError(ERROR_NOT_ENOUGH_MEMORY);
    return 0;
}

pub fn findAtom(name: []const WCHAR) ATOM {
    if (name.len == 0 or name.len > MAX_ATOM_NAME) {
        setLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }
    if (parseIntAtom(name)) |int_atom| return int_atom;

    g_atom_lock.lock();
    defer g_atom_lock.unlock();

    for (0..MAX_ATOMS) |i| {
        if (g_atoms[i].in_use and eqlAtomName(g_atoms[i].name[0..g_atoms[i].len], name)) {
            return ATOM_BASE + @as(ATOM, @intCast(i));
        }
    }
    setLastError(ERROR_FILE_NOT_FOUND);
    return 0;
}

pub fn deleteAtom(atom: ATOM) ATOM {
    if (atom == 0) {
        setLastError(ERROR_INVALID_HANDLE);
        return atom;
    }
    if (atom < ATOM_BASE) return 0; // integer atom
    const idx = atom - ATOM_BASE;
    if (idx >= MAX_ATOMS) {
        setLastError(ERROR_INVALID_HANDLE);
        return atom;
    }
    g_atom_lock.lock();
    defer g_atom_lock.unlock();
    if (!g_atoms[idx].in_use) {
        setLastError(ERROR_INVALID_HANDLE);
        return atom;
    }
    if (g_atoms[idx].ref_count > 1) {
        g_atoms[idx].ref_count -= 1;
    } else {
        g_atoms[idx].in_use = false;
        g_atoms[idx].ref_count = 0;
        g_atoms[idx].len = 0;
    }
    return 0;
}

pub fn getAtomName(atom: ATOM, dst: []WCHAR) DWORD {
    if (dst.len == 0 or atom == 0) {
        setLastError(ERROR_INVALID_PARAMETER);
        return 0;
    }
    if (atom < ATOM_BASE) {
        var tmp: [16]u8 = undefined;
        const s = std.fmt.bufPrint(&tmp, "#{d}", .{atom}) catch return 0;
        const n: usize = @min(s.len, dst.len - 1);
        for (0..n) |i| dst[i] = s[i];
        dst[n] = 0;
        return @intCast(n);
    }
    const idx = atom - ATOM_BASE;
    if (idx >= MAX_ATOMS) {
        setLastError(ERROR_INVALID_HANDLE);
        return 0;
    }
    g_atom_lock.lock();
    defer g_atom_lock.unlock();
    if (!g_atoms[idx].in_use) {
        setLastError(ERROR_INVALID_HANDLE);
        return 0;
    }
    const n: usize = @min(g_atoms[idx].len, dst.len - 1);
    for (0..n) |i| dst[i] = g_atoms[idx].name[i];
    dst[n] = 0;
    return @intCast(n);
}

// ============================================================================
// 10. Environment Table, Error Mode, High-Res QPC (Inline Asm) & Time
// ============================================================================

const MAX_ENV_VARS: usize = 64;
const MAX_ENV_KEY: usize = 64;
const MAX_ENV_VAL: usize = 256;

const EnvEntry = struct {
    in_use: bool = false,
    key_len: usize = 0,
    val_len: usize = 0,
    key: [MAX_ENV_KEY]WCHAR = @splat(0),
    val: [MAX_ENV_VAL]WCHAR = @splat(0),
};

var g_env_lock: SpinLock = .{};
var g_env_inited = std.atomic.Value(u32).init(0);
var g_env: [MAX_ENV_VARS]EnvEntry = @splat(.{});
var g_error_mode = std.atomic.Value(u32).init(0);

fn seedEnvAscii(key: []const u8, val: []const u8) void {
    for (0..MAX_ENV_VARS) |i| {
        if (!g_env[i].in_use) {
            g_env[i].in_use = true;
            const kl: usize = @min(key.len, MAX_ENV_KEY - 1);
            const vl: usize = @min(val.len, MAX_ENV_VAL - 1);
            for (0..kl) |k| g_env[i].key[k] = key[k];
            g_env[i].key[kl] = 0;
            g_env[i].key_len = kl;
            for (0..vl) |k| g_env[i].val[k] = val[k];
            g_env[i].val[vl] = 0;
            g_env[i].val_len = vl;
            return;
        }
    }
}

fn ensureEnvSeeded() void {
    if (g_env_inited.load(.acquire) != 0) return;
    g_env_lock.lock();
    defer g_env_lock.unlock();
    if (g_env_inited.load(.monotonic) != 0) return;

    seedEnvAscii("OS", "Windows_NT");
    seedEnvAscii("SYSTEMROOT", "C:\\Windows");
    seedEnvAscii("WINDIR", "C:\\Windows");
    seedEnvAscii("TEMP", "C:\\Users\\vodka\\AppData\\Local\\Temp");
    seedEnvAscii("TMP", "C:\\Users\\vodka\\AppData\\Local\\Temp");
    seedEnvAscii("COMPUTERNAME", "VODKA-PC");
    seedEnvAscii("USERNAME", "vodka");
    seedEnvAscii("HOMEDRIVE", "C:");
    seedEnvAscii("HOMEPATH", "\\Users\\vodka");
    seedEnvAscii("COMSPEC", "C:\\Windows\\system32\\cmd.exe");
    seedEnvAscii("PATHEXT", ".COM;.EXE;.BAT;.CMD");
    seedEnvAscii("NUMBER_OF_PROCESSORS", "4");
    const arch_str = switch (builtin.cpu.arch) {
        .x86 => "x86",
        .aarch64 => "ARM64",
        else => "AMD64",
    };
    seedEnvAscii("PROCESSOR_ARCHITECTURE", arch_str);
    g_env_inited.store(1, .release);
}

pub fn getEnvironmentVariable(name: []const WCHAR, dst: []WCHAR) DWORD {
    ensureEnvSeeded();
    if (name.len == 0) {
        setLastError(ERROR_ENVVAR_NOT_FOUND);
        return 0;
    }
    g_env_lock.lock();
    defer g_env_lock.unlock();

    for (0..MAX_ENV_VARS) |i| {
        if (g_env[i].in_use and eqlAtomName(g_env[i].key[0..g_env[i].key_len], name)) {
            const vlen = g_env[i].val_len;
            if (dst.len < vlen + 1) {
                return @intCast(vlen + 1);
            }
            for (0..vlen) |k| dst[k] = g_env[i].val[k];
            dst[vlen] = 0;
            return @intCast(vlen);
        }
    }
    setLastError(ERROR_ENVVAR_NOT_FOUND);
    return 0;
}

pub fn setEnvironmentVariable(name: []const WCHAR, value: ?[]const WCHAR) bool {
    ensureEnvSeeded();
    if (name.len == 0 or name.len >= MAX_ENV_KEY) {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    }
    g_env_lock.lock();
    defer g_env_lock.unlock();

    var free_slot: ?usize = null;
    for (0..MAX_ENV_VARS) |i| {
        if (g_env[i].in_use) {
            if (eqlAtomName(g_env[i].key[0..g_env[i].key_len], name)) {
                if (value) |v| {
                    const vl: usize = @min(v.len, MAX_ENV_VAL - 1);
                    for (0..vl) |k| g_env[i].val[k] = v[k];
                    g_env[i].val[vl] = 0;
                    g_env[i].val_len = vl;
                } else {
                    g_env[i].in_use = false;
                }
                return true;
            }
        } else if (free_slot == null) {
            free_slot = i;
        }
    }

    if (value == null) return true;
    const slot = free_slot orelse {
        setLastError(ERROR_NOT_ENOUGH_MEMORY);
        return false;
    };
    const v = value.?;
    const vl: usize = @min(v.len, MAX_ENV_VAL - 1);
    g_env[slot].in_use = true;
    for (0..name.len) |k| g_env[slot].key[k] = name[k];
    g_env[slot].key[name.len] = 0;
    g_env[slot].key_len = name.len;
    for (0..vl) |k| g_env[slot].val[k] = v[k];
    g_env[slot].val[vl] = 0;
    g_env[slot].val_len = vl;
    return true;
}

pub fn expandEnvironmentStrings(src: []const WCHAR, dst: []WCHAR) DWORD {
    ensureEnvSeeded();
    var out_len: usize = 0;
    var i: usize = 0;
    while (i < src.len) {
        if (src[i] == '%') {
            var close = i + 1;
            while (close < src.len and src[close] != '%') : (close += 1) {}
            if (close < src.len and close > i + 1) {
                var val_buf: [MAX_ENV_VAL]WCHAR = undefined;
                const vlen = getEnvironmentVariable(src[i + 1 .. close], &val_buf);
                if (vlen > 0 and vlen < MAX_ENV_VAL) {
                    for (0..vlen) |k| {
                        if (out_len + 1 < dst.len) dst[out_len] = val_buf[k];
                        out_len += 1;
                    }
                    i = close + 1;
                    continue;
                }
            }
        }
        if (out_len + 1 < dst.len) dst[out_len] = src[i];
        out_len += 1;
        i += 1;
    }
    if (dst.len > 0) {
        const nul_idx: usize = @min(out_len, dst.len - 1);
        dst[nul_idx] = 0;
    }
    return @intCast(out_len + 1);
}

pub fn setErrorMode(mode: u32) u32 {
    return g_error_mode.swap(mode, .acq_rel);
}

pub fn getErrorMode() u32 {
    return g_error_mode.load(.acquire);
}

// High-Resolution Performance Counter (Inline Assembly rdtsc / cntvct_el0)
var g_qpc_lock: SpinLock = .{};
var g_qpc_last: u64 = 1;
var g_qpc_origin: u64 = 0;

fn readHardwareCounter() u64 {
    if (builtin.cpu.arch == .x86_64 or builtin.cpu.arch == .x86) {
        var lo: u32 = undefined;
        var hi: u32 = undefined;
        asm volatile ("rdtsc"
            : [lo] "={eax}" (lo),
              [hi] "={edx}" (hi),
        );
        return (@as(u64, hi) << 32) | @as(u64, lo);
    } else if (builtin.cpu.arch == .aarch64) {
        return asm volatile ("mrs %[ret], cntvct_el0"
            : [ret] "=r" (-> u64),
        );
    } else {
        return 0;
    }
}

pub fn queryPerformanceCounter(out: *i64) bool {
    const raw = readHardwareCounter();
    g_qpc_lock.lock();
    const next = if (raw > g_qpc_last) raw else g_qpc_last + 1;
    g_qpc_last = next;
    if (g_qpc_origin == 0) g_qpc_origin = next;
    g_qpc_lock.unlock();
    out.* = @intCast(next & 0x7FFFFFFFFFFFFFFF);
    return true;
}

pub fn queryPerformanceFrequency(out: *i64) bool {
    if (builtin.cpu.arch == .aarch64) {
        const freq = asm volatile ("mrs %[ret], cntfrq_el0"
            : [ret] "=r" (-> u64),
        );
        if (freq != 0) {
            out.* = @intCast(freq & 0x7FFFFFFFFFFFFFFF);
            return true;
        }
    }
    out.* = 10_000_000; // 10 MHz (Windows 10/11 standard QPC frequency)
    return true;
}

// 2026-01-01 00:00:00 UTC in 100ns FILETIME ticks (155_228 days since 1601-01-01)
const BASE_FILETIME_2026: i64 = 134_116_992_000_000_000;

pub fn querySystemTimeTicks() i64 {
    var qpc: i64 = 0;
    _ = queryPerformanceCounter(&qpc);
    g_qpc_lock.lock();
    const origin = g_qpc_origin;
    g_qpc_lock.unlock();
    const delta: i64 = if (@as(u64, @intCast(qpc)) > origin)
        @intCast((@as(u64, @intCast(qpc)) - origin) >> 8)
    else
        0;
    return BASE_FILETIME_2026 + delta;
}

pub fn getSystemTimeAsFileTime(ft: *FILETIME) void {
    const ticks: u64 = @intCast(querySystemTimeTicks());
    ft.dwLowDateTime = @truncate(ticks);
    ft.dwHighDateTime = @truncate(ticks >> 32);
}

pub fn fileTimeToSystemTime(ft: *const FILETIME, st: *SYSTEMTIME) bool {
    const ticks: i64 = @bitCast((@as(u64, ft.dwHighDateTime) << 32) | @as(u64, ft.dwLowDateTime));
    if (ticks < 0) {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    }
    var tf: TIME_FIELDS = undefined;
    rtlTimeToTimeFields(&ticks, &tf);
    st.* = .{
        .wYear = @intCast(tf.Year),
        .wMonth = @intCast(tf.Month),
        .wDayOfWeek = @intCast(tf.Weekday),
        .wDay = @intCast(tf.Day),
        .wHour = @intCast(tf.Hour),
        .wMinute = @intCast(tf.Minute),
        .wSecond = @intCast(tf.Second),
        .wMilliseconds = @intCast(tf.Milliseconds),
    };
    return true;
}

pub fn systemTimeToFileTime(st: *const SYSTEMTIME, ft: *FILETIME) bool {
    const tf = TIME_FIELDS{
        .Year = @intCast(st.wYear),
        .Month = @intCast(st.wMonth),
        .Day = @intCast(st.wDay),
        .Hour = @intCast(st.wHour),
        .Minute = @intCast(st.wMinute),
        .Second = @intCast(st.wSecond),
        .Milliseconds = @intCast(st.wMilliseconds),
        .Weekday = @intCast(st.wDayOfWeek),
    };
    var ticks: i64 = 0;
    if (rtlTimeFieldsToTime(&tf, &ticks) == 0) {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    }
    const u: u64 = @intCast(ticks);
    ft.dwLowDateTime = @truncate(u);
    ft.dwHighDateTime = @truncate(u >> 32);
    return true;
}

pub fn getSystemTime(st: *SYSTEMTIME) void {
    var ft: FILETIME = undefined;
    getSystemTimeAsFileTime(&ft);
    _ = fileTimeToSystemTime(&ft, st);
}

pub fn getLocalTime(st: *SYSTEMTIME) void {
    getSystemTime(st);
}

pub fn compareFileTime(a: *const FILETIME, b: *const FILETIME) i32 {
    const va: u64 = (@as(u64, a.dwHighDateTime) << 32) | a.dwLowDateTime;
    const vb: u64 = (@as(u64, b.dwHighDateTime) << 32) | b.dwLowDateTime;
    if (va < vb) return -1;
    if (va > vb) return 1;
    return 0;
}

// ============================================================================
// 11. Pointer Encoding
// ============================================================================

const PTR_COOKIE: usize = if (@sizeOf(usize) == 8) 0x5A3C96E17B2D48F5 else 0x5A3C96E1;

pub fn encodePointer(ptr: PVOID) PVOID {
    const v = std.math.rotl(usize, @intFromPtr(ptr) ^ PTR_COOKIE, 5);
    return if (v == 0) null else @ptrFromInt(v);
}

pub fn decodePointer(ptr: PVOID) PVOID {
    const v = std.math.rotr(usize, @intFromPtr(ptr), 5) ^ PTR_COOKIE;
    return if (v == 0) null else @ptrFromInt(v);
}

// ============================================================================
// 12. In-Process NT Kernel Objects & Virtual Memory Table
// ============================================================================

pub const KernelObjKind = enum(u8) {
    none = 0,
    event = 1,
    mutant = 2,
    semaphore = 3,
};

const KernelObj = struct {
    kind: KernelObjKind = .none,
    ref_count: u32 = 0,
    manual_reset: bool = false,
    signaled: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    count: std.atomic.Value(i32) = std.atomic.Value(i32).init(0),
    max_count: i32 = 0,
    owner_tid: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
};

const MAX_HANDLES: usize = 256;
const HANDLE_BASE: usize = 0x100;

var g_obj_lock: SpinLock = .{};
var g_objs: [MAX_HANDLES]KernelObj = @splat(.{});

fn handleToIdx(h: HANDLE) ?usize {
    const addr = @intFromPtr(h orelse return null);
    if (addr < HANDLE_BASE or ((addr - HANDLE_BASE) & 3) != 0) return null;
    const idx = (addr - HANDLE_BASE) >> 2;
    if (idx >= MAX_HANDLES) return null;
    return idx;
}

fn idxToHandle(idx: usize) HANDLE {
    return @ptrFromInt(HANDLE_BASE + (idx << 2));
}

pub fn ntCreateEvent(out_handle: *HANDLE, event_type: u32, initial_state: BOOLEAN) NTSTATUS {
    g_obj_lock.lock();
    defer g_obj_lock.unlock();
    for (0..MAX_HANDLES) |i| {
        if (g_objs[i].kind == .none) {
            g_objs[i] = .{
                .kind = .event,
                .ref_count = 1,
                .manual_reset = (event_type == 0), // NotificationEvent = 0, SynchronizationEvent = 1
                .signaled = std.atomic.Value(u32).init(if (initial_state != 0) 1 else 0),
            };
            out_handle.* = idxToHandle(i);
            return STATUS_SUCCESS;
        }
    }
    return STATUS_INSUFFICIENT_RESOURCES;
}

pub fn ntSetEvent(h: HANDLE, prev_state: ?*LONG) NTSTATUS {
    const idx = handleToIdx(h) orelse return STATUS_INVALID_HANDLE;
    if (g_objs[idx].kind != .event) return STATUS_OBJECT_TYPE_MISMATCH;
    const old = g_objs[idx].signaled.swap(1, .acq_rel);
    if (prev_state) |p| p.* = @intCast(old);
    return STATUS_SUCCESS;
}

pub fn ntResetEvent(h: HANDLE, prev_state: ?*LONG) NTSTATUS {
    const idx = handleToIdx(h) orelse return STATUS_INVALID_HANDLE;
    if (g_objs[idx].kind != .event) return STATUS_OBJECT_TYPE_MISMATCH;
    const old = g_objs[idx].signaled.swap(0, .acq_rel);
    if (prev_state) |p| p.* = @intCast(old);
    return STATUS_SUCCESS;
}

pub fn ntCreateMutant(out_handle: *HANDLE, initial_owner: BOOLEAN) NTSTATUS {
    g_obj_lock.lock();
    defer g_obj_lock.unlock();
    for (0..MAX_HANDLES) |i| {
        if (g_objs[i].kind == .none) {
            const owner: u32 = if (initial_owner != 0) getCurrentThreadId() else 0;
            g_objs[i] = .{
                .kind = .mutant,
                .ref_count = 1,
                .count = std.atomic.Value(i32).init(if (initial_owner != 0) 1 else 0),
                .owner_tid = std.atomic.Value(u32).init(owner),
            };
            out_handle.* = idxToHandle(i);
            return STATUS_SUCCESS;
        }
    }
    return STATUS_INSUFFICIENT_RESOURCES;
}

pub fn ntReleaseMutant(h: HANDLE, prev_count: ?*LONG) NTSTATUS {
    const idx = handleToIdx(h) orelse return STATUS_INVALID_HANDLE;
    if (g_objs[idx].kind != .mutant) return STATUS_OBJECT_TYPE_MISMATCH;
    const tid = getCurrentThreadId();
    if (g_objs[idx].owner_tid.load(.acquire) != tid) return STATUS_MUTANT_NOT_OWNED;
    const old = g_objs[idx].count.fetchSub(1, .acq_rel);
    if (prev_count) |p| p.* = old;
    if (old <= 1) {
        g_objs[idx].count.store(0, .release);
        g_objs[idx].owner_tid.store(0, .release);
    }
    return STATUS_SUCCESS;
}

pub fn ntCreateSemaphore(out_handle: *HANDLE, initial_count: LONG, max_count: LONG) NTSTATUS {
    if (max_count <= 0 or initial_count < 0 or initial_count > max_count) {
        return STATUS_INVALID_PARAMETER;
    }
    g_obj_lock.lock();
    defer g_obj_lock.unlock();
    for (0..MAX_HANDLES) |i| {
        if (g_objs[i].kind == .none) {
            g_objs[i] = .{
                .kind = .semaphore,
                .ref_count = 1,
                .count = std.atomic.Value(i32).init(initial_count),
                .max_count = max_count,
            };
            out_handle.* = idxToHandle(i);
            return STATUS_SUCCESS;
        }
    }
    return STATUS_INSUFFICIENT_RESOURCES;
}

pub fn ntReleaseSemaphore(h: HANDLE, release_count: LONG, prev_count: ?*LONG) NTSTATUS {
    const idx = handleToIdx(h) orelse return STATUS_INVALID_HANDLE;
    if (g_objs[idx].kind != .semaphore) return STATUS_OBJECT_TYPE_MISMATCH;
    if (release_count <= 0) return STATUS_INVALID_PARAMETER;
    while (true) {
        const cur = g_objs[idx].count.load(.acquire);
        if (cur + release_count > g_objs[idx].max_count) return STATUS_SEMAPHORE_LIMIT_EXCEEDED;
        if (g_objs[idx].count.cmpxchgWeak(cur, cur + release_count, .acq_rel, .monotonic) == null) {
            if (prev_count) |p| p.* = cur;
            return STATUS_SUCCESS;
        }
    }
}

pub fn ntWaitForSingleObject(h: HANDLE, _: BOOLEAN, timeout_ptr: ?*const i64) NTSTATUS {
    const idx = handleToIdx(h) orelse return STATUS_INVALID_HANDLE;
    const obj = &g_objs[idx];
    if (obj.kind == .none) return STATUS_INVALID_HANDLE;

    const max_spins: u64 = if (timeout_ptr) |tp| blk: {
        if (tp.* == 0) break :blk 1;
        break :blk 4096;
    } else 1_000_000;

    var spin: u64 = 0;
    while (spin < max_spins) : (spin += 1) {
        switch (obj.kind) {
            .event => {
                if (obj.manual_reset) {
                    if (obj.signaled.load(.acquire) != 0) return STATUS_SUCCESS;
                } else {
                    if (obj.signaled.cmpxchgWeak(1, 0, .acq_rel, .monotonic) == null) return STATUS_SUCCESS;
                }
            },
            .mutant => {
                const tid = getCurrentThreadId();
                const owner = obj.owner_tid.load(.acquire);
                if (owner == tid) {
                    _ = obj.count.fetchAdd(1, .acq_rel);
                    return STATUS_SUCCESS;
                }
                if (owner == 0 and obj.owner_tid.cmpxchgWeak(0, tid, .acq_rel, .monotonic) == null) {
                    obj.count.store(1, .release);
                    return STATUS_SUCCESS;
                }
            },
            .semaphore => {
                const cur = obj.count.load(.acquire);
                if (cur > 0 and obj.count.cmpxchgWeak(cur, cur - 1, .acq_rel, .monotonic) == null) {
                    return STATUS_SUCCESS;
                }
            },
            .none => return STATUS_INVALID_HANDLE,
        }
        std.atomic.spinLoopHint();
    }
    return STATUS_TIMEOUT;
}

pub fn ntDuplicateObject(source_handle: HANDLE, target_handle: ?*HANDLE) NTSTATUS {
    const idx = handleToIdx(source_handle) orelse return STATUS_INVALID_HANDLE;
    g_obj_lock.lock();
    defer g_obj_lock.unlock();
    if (g_objs[idx].kind == .none) return STATUS_INVALID_HANDLE;

    for (0..MAX_HANDLES) |i| {
        if (g_objs[i].kind == .none) {
            g_objs[i] = .{
                .kind = g_objs[idx].kind,
                .ref_count = 1,
                .manual_reset = g_objs[idx].manual_reset,
                .signaled = std.atomic.Value(u32).init(g_objs[idx].signaled.load(.acquire)),
                .count = std.atomic.Value(i32).init(g_objs[idx].count.load(.acquire)),
                .max_count = g_objs[idx].max_count,
                .owner_tid = std.atomic.Value(u32).init(g_objs[idx].owner_tid.load(.acquire)),
            };
            if (target_handle) |out| out.* = idxToHandle(i);
            return STATUS_SUCCESS;
        }
    }
    return STATUS_INSUFFICIENT_RESOURCES;
}

pub fn ntClose(h: HANDLE) NTSTATUS {
    const idx = handleToIdx(h) orelse return STATUS_INVALID_HANDLE;
    g_obj_lock.lock();
    defer g_obj_lock.unlock();
    if (g_objs[idx].kind == .none) return STATUS_INVALID_HANDLE;
    g_objs[idx].kind = .none;
    g_objs[idx].ref_count = 0;
    return STATUS_SUCCESS;
}

// Virtual Memory Page Pool (1024 x 4 KiB = 4 MiB in .bss)
pub const MEM_COMMIT: DWORD = 0x00001000;
pub const MEM_RESERVE: DWORD = 0x00002000;
pub const MEM_DECOMMIT: DWORD = 0x00004000;
pub const MEM_RELEASE: DWORD = 0x00008000;
pub const MEM_FREE: DWORD = 0x00010000;
pub const MEM_PRIVATE: DWORD = 0x00020000;
pub const PAGE_NOACCESS: DWORD = 0x01;
pub const PAGE_READONLY: DWORD = 0x02;
pub const PAGE_READWRITE: DWORD = 0x04;

pub const MEMORY_BASIC_INFORMATION = extern struct {
    base_address: PVOID,
    allocation_base: PVOID,
    allocation_protect: DWORD,
    region_size: SIZE_T,
    state: DWORD,
    protect: DWORD,
    mem_type: DWORD,
};

const VM_PAGE_SIZE: usize = 4096;
const VM_NUM_PAGES: usize = 1024;

const VmPageMeta = struct {
    state: DWORD = MEM_FREE,
    protect: DWORD = PAGE_NOACCESS,
    alloc_base_page: u16 = 0,
    alloc_protect: DWORD = PAGE_NOACCESS,
    alloc_pages: u16 = 0,
};

var g_vm_lock: SpinLock = .{};
var g_vm_meta: [VM_NUM_PAGES]VmPageMeta = @splat(.{});
var g_vm_arena: [VM_NUM_PAGES * VM_PAGE_SIZE]u8 align(VM_PAGE_SIZE) = @splat(0);

pub fn ntAllocateVirtualMemory(
    base_address: *PVOID,
    region_size: *SIZE_T,
    allocation_type: ULONG,
    protect: ULONG,
) NTSTATUS {
    const req_bytes = region_size.*;
    if (req_bytes == 0) return STATUS_INVALID_PARAMETER;
    const pages_needed = (req_bytes + VM_PAGE_SIZE - 1) / VM_PAGE_SIZE;
    if (pages_needed > VM_NUM_PAGES) return STATUS_NO_MEMORY;

    g_vm_lock.lock();
    defer g_vm_lock.unlock();

    const arena_base = @intFromPtr(&g_vm_arena[0]);

    // If base_address specified inside arena and committing reserved pages:
    if (base_address.*) |req_ptr| {
        const req_addr = @intFromPtr(req_ptr);
        if (req_addr >= arena_base and req_addr < arena_base + g_vm_arena.len) {
            const start_page = (req_addr - arena_base) / VM_PAGE_SIZE;
            if (start_page + pages_needed > VM_NUM_PAGES) return STATUS_CONFLICTING_ADDRESSES;
            if ((allocation_type & MEM_RESERVE) == 0 and (allocation_type & MEM_COMMIT) != 0) {
                for (start_page .. start_page + pages_needed) |p| {
                    g_vm_meta[p].state = MEM_COMMIT;
                    g_vm_meta[p].protect = protect;
                }
                base_address.* = @ptrFromInt(arena_base + start_page * VM_PAGE_SIZE);
                region_size.* = pages_needed * VM_PAGE_SIZE;
                return STATUS_SUCCESS;
            }
        }
    }

    // Find contiguous run of MEM_FREE pages
    var run_start: usize = 0;
    var run_len: usize = 0;
    for (0..VM_NUM_PAGES) |p| {
        if (g_vm_meta[p].state == MEM_FREE) {
            if (run_len == 0) run_start = p;
            run_len += 1;
            if (run_len == pages_needed) {
                const new_state: DWORD = if ((allocation_type & MEM_COMMIT) != 0) MEM_COMMIT else MEM_RESERVE;
                for (run_start .. run_start + pages_needed) |k| {
                    g_vm_meta[k] = .{
                        .state = new_state,
                        .protect = protect,
                        .alloc_base_page = @intCast(run_start),
                        .alloc_protect = protect,
                        .alloc_pages = @intCast(pages_needed),
                    };
                }
                const out_off = run_start * VM_PAGE_SIZE;
                if (new_state == MEM_COMMIT) {
                    @memset(g_vm_arena[out_off .. out_off + pages_needed * VM_PAGE_SIZE], 0);
                }
                base_address.* = @ptrFromInt(arena_base + out_off);
                region_size.* = pages_needed * VM_PAGE_SIZE;
                return STATUS_SUCCESS;
            }
        } else {
            run_len = 0;
        }
    }
    return STATUS_NO_MEMORY;
}

pub fn ntFreeVirtualMemory(base_address: *PVOID, region_size: *SIZE_T, free_type: ULONG) NTSTATUS {
    const ptr = base_address.* orelse return STATUS_INVALID_PARAMETER;
    const arena_base = @intFromPtr(&g_vm_arena[0]);
    const addr = @intFromPtr(ptr);
    if (addr < arena_base or addr >= arena_base + g_vm_arena.len) return STATUS_UNABLE_TO_FREE_VM;

    g_vm_lock.lock();
    defer g_vm_lock.unlock();

    const start_page = (addr - arena_base) / VM_PAGE_SIZE;
    if (g_vm_meta[start_page].state == MEM_FREE) return STATUS_UNABLE_TO_FREE_VM;

    if ((free_type & MEM_RELEASE) != 0) {
        const base_p: usize = g_vm_meta[start_page].alloc_base_page;
        const count: usize = g_vm_meta[base_p].alloc_pages;
        for (base_p .. @min(VM_NUM_PAGES, base_p + count)) |p| {
            g_vm_meta[p] = .{};
        }
        region_size.* = count * VM_PAGE_SIZE;
        return STATUS_SUCCESS;
    } else if ((free_type & MEM_DECOMMIT) != 0) {
        const pages = if (region_size.* == 0)
            @as(usize, g_vm_meta[start_page].alloc_pages)
        else
            (region_size.* + VM_PAGE_SIZE - 1) / VM_PAGE_SIZE;
        const end_p: usize = @min(VM_NUM_PAGES, start_page + pages);
        for (start_page..end_p) |p| {
            if (g_vm_meta[p].state == MEM_COMMIT) {
                g_vm_meta[p].state = MEM_RESERVE;
                g_vm_meta[p].protect = PAGE_NOACCESS;
            }
        }
        region_size.* = (end_p - start_page) * VM_PAGE_SIZE;
        return STATUS_SUCCESS;
    }
    return STATUS_INVALID_PARAMETER;
}

pub fn ntProtectVirtualMemory(
    base_address: *PVOID,
    region_size: *SIZE_T,
    new_protect: ULONG,
    old_protect: *ULONG,
) NTSTATUS {
    const ptr = base_address.* orelse return STATUS_INVALID_PARAMETER;
    const arena_base = @intFromPtr(&g_vm_arena[0]);
    const addr = @intFromPtr(ptr);
    if (addr < arena_base or addr >= arena_base + g_vm_arena.len) return STATUS_INVALID_PARAMETER;

    g_vm_lock.lock();
    defer g_vm_lock.unlock();

    const start_page = (addr - arena_base) / VM_PAGE_SIZE;
    if (g_vm_meta[start_page].state != MEM_COMMIT) return STATUS_NOT_COMMITTED;
    const pages = @max(@as(usize, 1), (region_size.* + VM_PAGE_SIZE - 1) / VM_PAGE_SIZE);
    const end_p: usize = @min(VM_NUM_PAGES, start_page + pages);
    old_protect.* = g_vm_meta[start_page].protect;
    for (start_page..end_p) |p| {
        g_vm_meta[p].protect = new_protect;
    }
    region_size.* = (end_p - start_page) * VM_PAGE_SIZE;
    return STATUS_SUCCESS;
}

pub fn ntQueryVirtualMemory(
    base_address: PVOID,
    mbi: *MEMORY_BASIC_INFORMATION,
) NTSTATUS {
    const ptr = base_address orelse return STATUS_INVALID_PARAMETER;
    const arena_base = @intFromPtr(&g_vm_arena[0]);
    const addr = @intFromPtr(ptr);
    if (addr < arena_base or addr >= arena_base + g_vm_arena.len) {
        mbi.* = .{
            .base_address = @ptrFromInt(addr & ~@as(usize, VM_PAGE_SIZE - 1)),
            .allocation_base = null,
            .allocation_protect = PAGE_NOACCESS,
            .region_size = VM_PAGE_SIZE,
            .state = MEM_FREE,
            .protect = PAGE_NOACCESS,
            .mem_type = 0,
        };
        return STATUS_SUCCESS;
    }
    g_vm_lock.lock();
    defer g_vm_lock.unlock();

    const page = (addr - arena_base) / VM_PAGE_SIZE;
    const meta = g_vm_meta[page];
    var run: usize = 1;
    while (page + run < VM_NUM_PAGES and
        g_vm_meta[page + run].state == meta.state and
        g_vm_meta[page + run].protect == meta.protect and
        g_vm_meta[page + run].alloc_base_page == meta.alloc_base_page) : (run += 1)
    {}

    mbi.* = .{
        .base_address = @ptrFromInt(arena_base + page * VM_PAGE_SIZE),
        .allocation_base = if (meta.state == MEM_FREE) null else @ptrFromInt(arena_base + @as(usize, meta.alloc_base_page) * VM_PAGE_SIZE),
        .allocation_protect = meta.alloc_protect,
        .region_size = run * VM_PAGE_SIZE,
        .state = meta.state,
        .protect = meta.protect,
        .mem_type = if (meta.state == MEM_FREE) 0 else MEM_PRIVATE,
    };
    return STATUS_SUCCESS;
}

// ============================================================================
// 13. Shared Win32 / NT String, Version, Directory & System Helpers
// ============================================================================

pub const VER_EQUAL: u8 = 1;
pub const VER_GREATER: u8 = 2;
pub const VER_GREATER_EQUAL: u8 = 3;
pub const VER_LESS: u8 = 4;
pub const VER_LESS_EQUAL: u8 = 5;
pub const VER_AND: u8 = 6;
pub const VER_OR: u8 = 7;

pub const VER_MINORVERSION: DWORD = 0x0000001;
pub const VER_MAJORVERSION: DWORD = 0x0000002;
pub const VER_BUILDNUMBER: DWORD = 0x0000004;
pub const VER_PLATFORMID: DWORD = 0x0000008;
pub const VER_SERVICEPACKMINOR: DWORD = 0x0000010;
pub const VER_SERVICEPACKMAJOR: DWORD = 0x0000020;
pub const VER_SUITENAME: DWORD = 0x0000040;
pub const VER_PRODUCT_TYPE: DWORD = 0x0000080;

pub fn verSetConditionMask(condition_mask: u64, type_mask: DWORD, condition: u8) u64 {
    const cond: u64 = condition & 0x7;
    if (type_mask == 0) return condition_mask;
    const shift: u6 = @intCast(@ctz(type_mask) * 3);
    if (shift >= 61) return condition_mask;
    return (condition_mask & ~(@as(u64, 0x7) << shift)) | (cond << shift);
}

fn checkVerCond(actual: u32, expected: u32, cond: u8) bool {
    return switch (cond) {
        VER_EQUAL => actual == expected,
        VER_GREATER => actual > expected,
        VER_GREATER_EQUAL => actual >= expected,
        VER_LESS => actual < expected,
        VER_LESS_EQUAL => actual <= expected,
        VER_AND => (actual & expected) == expected,
        VER_OR => (actual & expected) != 0,
        else => true,
    };
}

pub fn rtlVerifyVersionInfo(
    ver: *const RtlOsVersionInfoExW,
    type_mask: DWORD,
    condition_mask: u64,
) NTSTATUS {
    const cur_major: u32 = 10;
    const cur_minor: u32 = 0;
    const cur_build: u32 = 19045;
    const cur_plat: u32 = 2;
    const cur_sp_maj: u32 = 0;
    const cur_sp_min: u32 = 0;
    const cur_prod: u32 = 1; // VER_NT_WORKSTATION

    if ((type_mask & VER_MAJORVERSION) != 0) {
        const c: u8 = @truncate((condition_mask >> 3) & 0x7);
        if (!checkVerCond(cur_major, ver.dwMajorVersion, c)) return STATUS_REVISION_MISMATCH;
    }
    if ((type_mask & VER_MINORVERSION) != 0) {
        const c: u8 = @truncate(condition_mask & 0x7);
        if (!checkVerCond(cur_minor, ver.dwMinorVersion, c)) return STATUS_REVISION_MISMATCH;
    }
    if ((type_mask & VER_BUILDNUMBER) != 0) {
        const c: u8 = @truncate((condition_mask >> 6) & 0x7);
        if (!checkVerCond(cur_build, ver.dwBuildNumber, c)) return STATUS_REVISION_MISMATCH;
    }
    if ((type_mask & VER_PLATFORMID) != 0) {
        const c: u8 = @truncate((condition_mask >> 9) & 0x7);
        if (!checkVerCond(cur_plat, ver.dwPlatformId, c)) return STATUS_REVISION_MISMATCH;
    }
    if ((type_mask & VER_SERVICEPACKMAJOR) != 0) {
        const c: u8 = @truncate((condition_mask >> 15) & 0x7);
        if (!checkVerCond(cur_sp_maj, ver.wServicePackMajor, c)) return STATUS_REVISION_MISMATCH;
    }
    if ((type_mask & VER_SERVICEPACKMINOR) != 0) {
        const c: u8 = @truncate((condition_mask >> 12) & 0x7);
        if (!checkVerCond(cur_sp_min, ver.wServicePackMinor, c)) return STATUS_REVISION_MISMATCH;
    }
    if ((type_mask & VER_PRODUCT_TYPE) != 0) {
        const c: u8 = @truncate((condition_mask >> 21) & 0x7);
        if (!checkVerCond(cur_prod, ver.wProductType, c)) return STATUS_REVISION_MISMATCH;
    }
    return STATUS_SUCCESS;
}

pub fn getVersionExA(info: *OsVersionInfoA) bool {
    if (info.dwOSVersionInfoSize < @sizeOf(OsVersionInfoA)) {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    }
    info.dwMajorVersion = 10;
    info.dwMinorVersion = 0;
    info.dwBuildNumber = 19045;
    info.dwPlatformId = 2;
    info.szCSDVersion = @splat(0);
    return true;
}

pub fn getVersionExW(info: *RtlOsVersionInfoW) bool {
    if (info.dwOSVersionInfoSize < @sizeOf(RtlOsVersionInfoW)) {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    }
    info.dwMajorVersion = 10;
    info.dwMinorVersion = 0;
    info.dwBuildNumber = 19045;
    info.dwPlatformId = 2;
    info.szCSDVersion = @splat(0);
    if (info.dwOSVersionInfoSize >= @sizeOf(RtlOsVersionInfoExW)) {
        const ex: *RtlOsVersionInfoExW = @ptrCast(info);
        ex.wServicePackMajor = 0;
        ex.wServicePackMinor = 0;
        ex.wSuiteMask = 0x0100; // VER_SUITE_SINGLEUSERTS
        ex.wProductType = 1; // VER_NT_WORKSTATION
        ex.wReserved = 0;
    }
    return true;
}

pub fn lstrcpyA(dst_opt: ?[*]u8, src_opt: ?[*:0]const u8) ?[*]u8 {
    const dst = dst_opt orelse return null;
    const src = src_opt orelse return null;
    var i: usize = 0;
    while (src[i] != 0) : (i += 1) dst[i] = src[i];
    dst[i] = 0;
    return dst;
}

pub fn lstrcpyW(dst_opt: ?[*]WCHAR, src_opt: ?[*:0]const WCHAR) ?[*]WCHAR {
    const dst = dst_opt orelse return null;
    const src = src_opt orelse return null;
    var i: usize = 0;
    while (src[i] != 0) : (i += 1) dst[i] = src[i];
    dst[i] = 0;
    return dst;
}

pub fn lstrcpynA(dst_opt: ?[*]u8, src_opt: ?[*:0]const u8, max_len: i32) ?[*]u8 {
    const dst = dst_opt orelse return null;
    const src = src_opt orelse return null;
    if (max_len <= 0) return dst;
    const lim: usize = @intCast(max_len - 1);
    var i: usize = 0;
    while (i < lim and src[i] != 0) : (i += 1) dst[i] = src[i];
    dst[i] = 0;
    return dst;
}

pub fn lstrcpynW(dst_opt: ?[*]WCHAR, src_opt: ?[*:0]const WCHAR, max_len: i32) ?[*]WCHAR {
    const dst = dst_opt orelse return null;
    const src = src_opt orelse return null;
    if (max_len <= 0) return dst;
    const lim: usize = @intCast(max_len - 1);
    var i: usize = 0;
    while (i < lim and src[i] != 0) : (i += 1) dst[i] = src[i];
    dst[i] = 0;
    return dst;
}

pub fn lstrcatA(dst_opt: ?[*]u8, src_opt: ?[*:0]const u8) ?[*]u8 {
    const dst = dst_opt orelse return null;
    const src = src_opt orelse return null;
    var dlen: usize = 0;
    while (dst[dlen] != 0) : (dlen += 1) {}
    var i: usize = 0;
    while (src[i] != 0) : (i += 1) dst[dlen + i] = src[i];
    dst[dlen + i] = 0;
    return dst;
}

pub fn lstrcatW(dst_opt: ?[*]WCHAR, src_opt: ?[*:0]const WCHAR) ?[*]WCHAR {
    const dst = dst_opt orelse return null;
    const src = src_opt orelse return null;
    var dlen: usize = 0;
    while (dst[dlen] != 0) : (dlen += 1) {}
    var i: usize = 0;
    while (src[i] != 0) : (i += 1) dst[dlen + i] = src[i];
    dst[dlen + i] = 0;
    return dst;
}

pub fn lstrcmpiA(a_opt: ?[*:0]const u8, b_opt: ?[*:0]const u8) i32 {
    const a = a_opt orelse return if (b_opt == null) 0 else -1;
    const b = b_opt orelse return 1;
    var i: usize = 0;
    while (true) : (i += 1) {
        const ca = std.ascii.toLower(a[i]);
        const cb = std.ascii.toLower(b[i]);
        if (ca != cb or ca == 0) return @as(i32, ca) - @as(i32, cb);
    }
}

pub fn lstrcmpiW(a_opt: ?[*:0]const WCHAR, b_opt: ?[*:0]const WCHAR) i32 {
    const a = a_opt orelse return if (b_opt == null) 0 else -1;
    const b = b_opt orelse return 1;
    var i: usize = 0;
    while (true) : (i += 1) {
        const ca = downcaseChar(a[i]);
        const cb = downcaseChar(b[i]);
        if (ca != cb or ca == 0) return @as(i32, ca) - @as(i32, cb);
    }
}

pub fn copyAsciiToBufA(src: []const u8, dst_opt: ?[*]u8, cap: DWORD) DWORD {
    if (dst_opt == null or cap <= src.len) return @intCast(src.len + 1);
    const dst = dst_opt.?;
    for (src, 0..) |c, i| dst[i] = c;
    dst[src.len] = 0;
    return @intCast(src.len);
}

pub fn copyAsciiToBufW(src: []const u8, dst_opt: ?[*]WCHAR, cap: DWORD) DWORD {
    if (dst_opt == null or cap <= src.len) return @intCast(src.len + 1);
    const dst = dst_opt.?;
    for (src, 0..) |c, i| dst[i] = c;
    dst[src.len] = 0;
    return @intCast(src.len);
}

pub fn getComputerNameA(buf_opt: ?[*]u8, size_ptr: ?*DWORD) bool {
    const sp = size_ptr orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    };
    const name = "VODKA-PC";
    if (buf_opt == null or sp.* <= name.len) {
        sp.* = @intCast(name.len + 1);
        setLastError(ERROR_INSUFFICIENT_BUFFER);
        return false;
    }
    const dst = buf_opt.?;
    for (name, 0..) |c, i| dst[i] = c;
    dst[name.len] = 0;
    sp.* = @intCast(name.len);
    return true;
}

pub fn getComputerNameW(buf_opt: ?[*]WCHAR, size_ptr: ?*DWORD) bool {
    const sp = size_ptr orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    };
    const name = "VODKA-PC";
    if (buf_opt == null or sp.* <= name.len) {
        sp.* = @intCast(name.len + 1);
        setLastError(ERROR_INSUFFICIENT_BUFFER);
        return false;
    }
    const dst = buf_opt.?;
    for (name, 0..) |c, i| dst[i] = c;
    dst[name.len] = 0;
    sp.* = @intCast(name.len);
    return true;
}

pub fn addAtomA(name_opt: ?[*:0]const u8) ATOM {
    const ptr = name_opt orelse return 0;
    const addr = @intFromPtr(ptr);
    if ((addr & ~@as(usize, 0xFFFF)) == 0) {
        return @intCast(addr);
    }
    var wbuf: [MAX_ATOM_NAME]WCHAR = undefined;
    var len: usize = 0;
    while (ptr[len] != 0 and len < MAX_ATOM_NAME) : (len += 1) wbuf[len] = ptr[len];
    return addAtom(wbuf[0..len]);
}

pub fn addAtomW(name_opt: ?[*:0]const WCHAR) ATOM {
    const ptr = name_opt orelse return 0;
    const addr = @intFromPtr(ptr);
    if ((addr & ~@as(usize, 0xFFFF)) == 0) {
        return @intCast(addr);
    }
    var len: usize = 0;
    while (ptr[len] != 0 and len < MAX_ATOM_NAME) : (len += 1) {}
    return addAtom(ptr[0..len]);
}

pub fn findAtomA(name_opt: ?[*:0]const u8) ATOM {
    const ptr = name_opt orelse return 0;
    const addr = @intFromPtr(ptr);
    if ((addr & ~@as(usize, 0xFFFF)) == 0) return @intCast(addr);
    var wbuf: [MAX_ATOM_NAME]WCHAR = undefined;
    var len: usize = 0;
    while (ptr[len] != 0 and len < MAX_ATOM_NAME) : (len += 1) wbuf[len] = ptr[len];
    return findAtom(wbuf[0..len]);
}

pub fn findAtomW(name_opt: ?[*:0]const WCHAR) ATOM {
    const ptr = name_opt orelse return 0;
    const addr = @intFromPtr(ptr);
    if ((addr & ~@as(usize, 0xFFFF)) == 0) return @intCast(addr);
    var len: usize = 0;
    while (ptr[len] != 0 and len < MAX_ATOM_NAME) : (len += 1) {}
    return findAtom(ptr[0..len]);
}

pub fn getAtomNameA(atom: ATOM, dst_opt: ?[*]u8, size: i32) DWORD {
    if (size <= 0 or dst_opt == null) return 0;
    var wbuf: [MAX_ATOM_NAME + 1]WCHAR = @splat(0);
    const wlen = getAtomName(atom, &wbuf);
    if (wlen == 0) return 0;
    const dst = dst_opt.?;
    const n: usize = @min(@as(usize, wlen), @as(usize, @intCast(size - 1)));
    for (0..n) |i| dst[i] = if (wbuf[i] < 0x80) @truncate(wbuf[i]) else '?';
    dst[n] = 0;
    return @intCast(n);
}

pub fn getAtomNameW(atom: ATOM, dst_opt: ?[*]WCHAR, size: i32) DWORD {
    if (size <= 0 or dst_opt == null) return 0;
    return getAtomName(atom, dst_opt.?[0..@intCast(size)]);
}

pub fn getEnvironmentVariableA(name_opt: ?[*:0]const u8, dst_opt: ?[*]u8, size: DWORD) DWORD {
    const name = name_opt orelse {
        setLastError(ERROR_ENVVAR_NOT_FOUND);
        return 0;
    };
    var kbuf: [MAX_ENV_KEY]WCHAR = undefined;
    var klen: usize = 0;
    while (name[klen] != 0 and klen < MAX_ENV_KEY) : (klen += 1) kbuf[klen] = name[klen];
    var vbuf: [MAX_ENV_VAL]WCHAR = @splat(0);
    const vlen = getEnvironmentVariable(kbuf[0..klen], &vbuf);
    if (vlen == 0) return 0;
    if (dst_opt == null or size <= vlen) return vlen + 1;
    const dst = dst_opt.?;
    for (0..vlen) |i| dst[i] = if (vbuf[i] < 0x80) @truncate(vbuf[i]) else '?';
    dst[vlen] = 0;
    return vlen;
}

pub fn setEnvironmentVariableA(name_opt: ?[*:0]const u8, val_opt: ?[*:0]const u8) bool {
    const name = name_opt orelse {
        setLastError(ERROR_INVALID_PARAMETER);
        return false;
    };
    var kbuf: [MAX_ENV_KEY]WCHAR = undefined;
    var klen: usize = 0;
    while (name[klen] != 0 and klen < MAX_ENV_KEY) : (klen += 1) kbuf[klen] = name[klen];
    if (val_opt) |vp| {
        var vbuf: [MAX_ENV_VAL]WCHAR = undefined;
        var vlen: usize = 0;
        while (vp[vlen] != 0 and vlen < MAX_ENV_VAL) : (vlen += 1) vbuf[vlen] = vp[vlen];
        return setEnvironmentVariable(kbuf[0..klen], vbuf[0..vlen]);
    }
    return setEnvironmentVariable(kbuf[0..klen], null);
}

pub fn expandEnvironmentStringsA(src_opt: ?[*:0]const u8, dst_opt: ?[*]u8, size: DWORD) DWORD {
    const src = src_opt orelse return 0;
    var wsrc: [512]WCHAR = undefined;
    var slen: usize = 0;
    while (src[slen] != 0 and slen < wsrc.len) : (slen += 1) wsrc[slen] = src[slen];
    var wdst: [512]WCHAR = @splat(0);
    const needed = expandEnvironmentStrings(wsrc[0..slen], &wdst);
    if (dst_opt != null and size >= needed) {
        const dst = dst_opt.?;
        const chars = needed - 1;
        for (0..chars) |i| dst[i] = if (wdst[i] < 0x80) @truncate(wdst[i]) else '?';
        dst[chars] = 0;
    }
    return needed;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "nt_core heap allocation, realloc in-place, coalesce, validate, destroy" {
    const ph = getProcessHeap();
    try std.testing.expect(ph != null);
    try std.testing.expect(validateHeap(ph, 0, null));

    const h = createHeap(0, null, 0, 0, null, null);
    try std.testing.expect(h != null);
    try std.testing.expect(getProcessHeaps(0, null) >= 2);

    const p1 = allocateHeap(h, HEAP_ZERO_MEMORY, 64) orelse return error.OutOfMemory;
    const bytes1: [*]u8 = @ptrCast(p1);
    for (0..64) |i| try std.testing.expectEqual(@as(u8, 0), bytes1[i]);
    try std.testing.expectEqual(@as(SIZE_T, 64), sizeHeap(h, 0, p1));
    try std.testing.expect(validateHeap(h, 0, p1));

    @memset(bytes1[0..64], 0xAB);
    const p2 = allocateHeap(h, 0, 128) orelse return error.OutOfMemory;
    try std.testing.expect(freeHeap(h, 0, p2));

    // Grow p1 in place into freed p2 space
    const p1_grown = reAllocateHeap(h, HEAP_REALLOC_IN_PLACE_ONLY | HEAP_ZERO_MEMORY, p1, 160);
    try std.testing.expectEqual(p1, p1_grown);
    try std.testing.expectEqual(@as(SIZE_T, 160), sizeHeap(h, 0, p1_grown));
    const grown_bytes: [*]u8 = @ptrCast(p1_grown.?);
    try std.testing.expectEqual(@as(u8, 0xAB), grown_bytes[0]);
    try std.testing.expectEqual(@as(u8, 0xAB), grown_bytes[63]);
    try std.testing.expectEqual(@as(u8, 0), grown_bytes[64]);
    try std.testing.expectEqual(@as(u8, 0), grown_bytes[159]);

    try std.testing.expect(freeHeap(h, 0, p1_grown));
    try std.testing.expect(validateHeap(h, 0, null));
    try std.testing.expect(destroyHeap(h));
    try std.testing.expect(!destroyHeap(ph)); // process heap cannot be destroyed
}

fn testInitOnceCb(_: *INIT_ONCE, param: PVOID, ctx: ?*PVOID) callconv(win_cc) BOOL {
    const counter: *u32 = @ptrCast(@alignCast(param.?));
    counter.* += 1;
    if (ctx) |c| c.* = param;
    return 1;
}

test "nt_core sync primitives: SRWLOCK, CS, CV, INIT_ONCE, WaitOnAddress" {
    var srw: SRWLOCK = .{};
    initializeSRWLock(&srw);
    try std.testing.expect(tryAcquireSRWLockShared(&srw));
    try std.testing.expect(tryAcquireSRWLockShared(&srw));
    try std.testing.expect(!tryAcquireSRWLockExclusive(&srw));
    releaseSRWLockShared(&srw);
    releaseSRWLockShared(&srw);
    try std.testing.expect(tryAcquireSRWLockExclusive(&srw));
    try std.testing.expect(!tryAcquireSRWLockShared(&srw));
    releaseSRWLockExclusive(&srw);

    var cs: RTL_CRITICAL_SECTION = undefined;
    try std.testing.expect(initializeCriticalSectionAndSpinCount(&cs, 4000));
    enterCriticalSection(&cs);
    try std.testing.expect(tryEnterCriticalSection(&cs));
    try std.testing.expectEqual(@as(i32, 2), cs.recursion_count);
    leaveCriticalSection(&cs);
    leaveCriticalSection(&cs);
    try std.testing.expectEqual(@as(i32, 0), cs.recursion_count);
    deleteCriticalSection(&cs);

    // ConditionVariable pre-wake token + timeout
    var cv: CONDITION_VARIABLE = .{};
    initializeConditionVariable(&cv);
    acquireSRWLockExclusive(&srw);
    try std.testing.expect(!sleepConditionVariableSRW(&cv, &srw, 0, 0));
    try std.testing.expectEqual(ERROR_TIMEOUT, getLastError());
    wakeConditionVariable(&cv);
    try std.testing.expect(sleepConditionVariableSRW(&cv, &srw, 1, 0));
    releaseSRWLockExclusive(&srw);

    // INIT_ONCE
    var once: INIT_ONCE = .{};
    initOnceInitialize(&once);
    var calls: u32 = 0;
    var out_ctx: PVOID = null;
    try std.testing.expect(initOnceExecuteOnce(&once, &testInitOnceCb, &calls, &out_ctx));
    try std.testing.expect(initOnceExecuteOnce(&once, &testInitOnceCb, &calls, &out_ctx));
    try std.testing.expectEqual(@as(u32, 1), calls);
    try std.testing.expectEqual(@as(PVOID, @ptrCast(&calls)), out_ctx);

    // WaitOnAddress
    var val: u32 = 10;
    var cmp_diff: u32 = 99;
    var cmp_same: u32 = 10;
    try std.testing.expect(waitOnAddress(&val, &cmp_diff, 4, 0));
    try std.testing.expect(!waitOnAddress(&val, &cmp_same, 4, 0));
    try std.testing.expectEqual(ERROR_TIMEOUT, getLastError());
    wakeByAddressSingle(&val);
    wakeByAddressAll(&val);
}

fn testTpWorkCb(_: PVOID, ctx: PVOID, _: PVOID) callconv(win_cc) void {
    const acc: *u32 = @ptrCast(@alignCast(ctx.?));
    acc.* += 7;
}

const FiberTestState = struct {
    main_fiber: PVOID = null,
    steps: u32 = 0,
};

fn testFiberProc(param: PVOID) callconv(win_cc) void {
    const st: *FiberTestState = @ptrCast(@alignCast(param.?));
    st.steps += 1;
    switchToFiber(st.main_fiber);
    st.steps += 10;
    switchToFiber(st.main_fiber);
}

var g_fls_dtor_hits: u32 = 0;
fn testFlsDtor(data: PVOID) callconv(win_cc) void {
    if (data != null) g_fls_dtor_hits += 1;
}

test "nt_core ThreadPool, Fibers (inline asm context switch), TLS & FLS" {
    var total: u32 = 0;
    var work: PVOID = null;
    try std.testing.expectEqual(STATUS_SUCCESS, tpAllocWork(&work, &testTpWorkCb, &total, null));
    tpPostWork(work);
    tpPostWork(work);
    tpWaitForWork(work, 0);
    tpReleaseWork(work);
    try std.testing.expectEqual(@as(u32, 14), total);

    var grp: PVOID = null;
    try std.testing.expectEqual(STATUS_SUCCESS, tpAllocCleanupGroup(&grp));
    tpReleaseCleanupGroup(grp);

    // TLS
    const tslot = tlsAlloc();
    try std.testing.expect(tslot != TLS_OUT_OF_INDEXES);
    var sentinel: u32 = 0x1337;
    try std.testing.expect(tlsSetValue(tslot, &sentinel));
    try std.testing.expectEqual(@as(PVOID, @ptrCast(&sentinel)), tlsGetValue(tslot));
    try std.testing.expect(tlsFree(tslot));

    // FLS with destructor
    g_fls_dtor_hits = 0;
    const fslot = flsAlloc(&testFlsDtor);
    try std.testing.expect(fslot != FLS_OUT_OF_INDEXES);
    try std.testing.expect(flsSetValue(fslot, &sentinel));
    try std.testing.expectEqual(@as(PVOID, @ptrCast(&sentinel)), flsGetValue(fslot));
    try std.testing.expect(flsFree(fslot));
    try std.testing.expectEqual(@as(u32, 1), g_fls_dtor_hits);

    // Cooperative Fiber ping-pong via inline asm
    var fstate = FiberTestState{};
    const main_f = convertThreadToFiber(&fstate);
    try std.testing.expect(main_f != null);
    try std.testing.expect(isThreadAFiber());
    fstate.main_fiber = main_f;

    const worker_f = createFiber(0, &testFiberProc, &fstate);
    try std.testing.expect(worker_f != null);

    switchToFiber(worker_f);
    try std.testing.expectEqual(@as(u32, 1), fstate.steps);
    switchToFiber(worker_f);
    try std.testing.expectEqual(@as(u32, 11), fstate.steps);

    deleteFiber(worker_f);
    try std.testing.expect(convertFiberToThread());
    try std.testing.expect(!isThreadAFiber());
}

var g_veh_order: [4]u32 = @splat(0);
var g_veh_idx: usize = 0;

fn vehHandlerA(_: *EXCEPTION_POINTERS) callconv(win_cc) LONG {
    g_veh_order[g_veh_idx] = 1;
    g_veh_idx += 1;
    return EXCEPTION_CONTINUE_SEARCH;
}

fn vehHandlerB(_: *EXCEPTION_POINTERS) callconv(win_cc) LONG {
    g_veh_order[g_veh_idx] = 2;
    g_veh_idx += 1;
    return EXCEPTION_CONTINUE_EXECUTION;
}

test "nt_core VEH, Context capture, Bitmap, CRC32, PRNG, Time, Paths, NLS, Atoms, Env, QPC" {
    g_veh_idx = 0;
    const h_tail = rtlAddVectoredExceptionHandler(0, &vehHandlerB);
    const h_head = rtlAddVectoredExceptionHandler(1, &vehHandlerA);
    try std.testing.expect(h_tail != null and h_head != null);

    var rec = EXCEPTION_RECORD{ .exception_code = STATUS_ACCESS_VIOLATION };
    var ctx: CONTEXT = .{};
    rtlCaptureContext(&ctx);
    try std.testing.expect(ctx.ip != 0);
    try std.testing.expect(ctx.sp != 0);
    var ptrs = EXCEPTION_POINTERS{ .exception_record = &rec, .context_record = &ctx };
    try std.testing.expectEqual(EXCEPTION_CONTINUE_EXECUTION, rtlDispatchVectoredException(&ptrs));
    try std.testing.expectEqual(@as(u32, 1), g_veh_order[0]);
    try std.testing.expectEqual(@as(u32, 2), g_veh_order[1]);
    try std.testing.expectEqual(@as(ULONG, 1), rtlRemoveVectoredExceptionHandler(h_head));
    try std.testing.expectEqual(@as(ULONG, 1), rtlRemoveVectoredExceptionHandler(h_tail));

    // Bitmap
    var bm_buf = [_]u32{ 0, 0 };
    var bm: RTL_BITMAP = undefined;
    initializeBitMap(&bm, &bm_buf, 64);
    setBits(&bm, 4, 8);
    try std.testing.expectEqual(@as(BOOLEAN, 1), areBitsSet(&bm, 4, 8));
    try std.testing.expectEqual(@as(BOOLEAN, 1), areBitsClear(&bm, 12, 10));
    try std.testing.expectEqual(@as(ULONG, 8), numberOfSetBits(&bm));
    const run = findClearBitsAndSet(&bm, 6, 4);
    try std.testing.expectEqual(@as(ULONG, 12), run);
    try std.testing.expectEqual(@as(ULONG, 14), numberOfSetBits(&bm));
    clearBits(&bm, 4, 8);
    try std.testing.expectEqual(@as(ULONG, 6), numberOfSetBits(&bm));

    // IEEE 802.3 CRC-32 check vector
    try std.testing.expectEqual(@as(u32, 0xCBF43926), rtlComputeCrc32(0, "123456789", 9));

    // PRNG & 64-by-32 divide
    var seed: u32 = 12345;
    const r1 = rtlRandomEx(&seed);
    const r2 = rtlRandomEx(&seed);
    try std.testing.expect(r1 != r2);
    var rem: u32 = 0;
    try std.testing.expectEqual(@as(u64, 142857), rtlExtendedLargeIntegerDivide(1_000_002, 7, &rem));
    try std.testing.expectEqual(@as(u32, 3), rem);

    // 1601 FILETIME calendar math (1970-01-01 = Thursday, 116444736000000000)
    const unix_epoch_ft: i64 = 116_444_736_000_000_000;
    var tf: TIME_FIELDS = undefined;
    rtlTimeToTimeFields(&unix_epoch_ft, &tf);
    try std.testing.expectEqual(@as(i16, 1970), tf.Year);
    try std.testing.expectEqual(@as(i16, 1), tf.Month);
    try std.testing.expectEqual(@as(i16, 1), tf.Day);
    try std.testing.expectEqual(@as(i16, 4), tf.Weekday); // Thursday
    var round_ft: i64 = 0;
    try std.testing.expectEqual(@as(BOOLEAN, 1), rtlTimeFieldsToTime(&tf, &round_ft));
    try std.testing.expectEqual(unix_epoch_ft, round_ft);

    // Paths
    const dos = [_]WCHAR{ 'c', ':', '/', 'w', 'o', 'r', 'k', '/', '.', '.', '/', 'b', 'i', 'n' };
    var nt_out: [64]WCHAR = @splat(0);
    const nt_len = rtlDosPathNameToNtPathName(&dos, &nt_out) orelse return error.PathFailed;
    const expected_nt = [_]WCHAR{ '\\', '?', '?', '\\', 'C', ':', '\\', 'b', 'i', 'n' };
    try std.testing.expectEqualSlices(WCHAR, &expected_nt, nt_out[0..nt_len]);

    // NLS / Locale / CodePage
    const w_a = [_:0]WCHAR{ 'V', 'o', 'd', 'k', 'a' };
    const w_b = [_:0]WCHAR{ 'v', 'o', 'd', 'k', 'a' };
    try std.testing.expectEqual(CSTR_EQUAL, compareStringOrdinal(&w_a, -1, &w_b, -1, 1));
    try std.testing.expectEqual(CSTR_LESS_THAN, compareStringOrdinal(&w_a, -1, &w_b, -1, 0));

    var upper: [16]WCHAR = @splat(0);
    try std.testing.expectEqual(@as(i32, 6), lcMapStringEx(null, LCMAP_UPPERCASE, &w_b, -1, &upper, 16));
    try std.testing.expectEqual(@as(WCHAR, 'V'), upper[0]);
    try std.testing.expectEqual(@as(WCHAR, 'A'), upper[4]);

    const ja_loc = [_:0]WCHAR{ 'j', 'a', '-', 'J', 'P' };
    var loc_out: [32]WCHAR = @splat(0);
    const loc_n = getLocaleInfoEx(&ja_loc, LOCALE_SISO3166CTRYNAME, &loc_out, 32);
    try std.testing.expectEqual(@as(i32, 3), loc_n);
    try std.testing.expectEqual(@as(WCHAR, 'J'), loc_out[0]);
    try std.testing.expectEqual(@as(WCHAR, 'P'), loc_out[1]);

    try std.testing.expect(isValidCodePage(CP_UTF8));
    try std.testing.expect(!isValidCodePage(0));
    var cp_info: CPINFO = undefined;
    try std.testing.expect(getCPInfo(CP_UTF8, &cp_info));
    try std.testing.expectEqual(@as(u32, 4), cp_info.max_char_size);

    // Atom table (For Karl! Rock and Stone!)
    const drg_atom_name = [_]WCHAR{ 'R', 'o', 'c', 'k', 'A', 'n', 'd', 'S', 't', 'o', 'n', 'e' };
    const atom = addAtom(&drg_atom_name);
    try std.testing.expect(atom >= ATOM_BASE);
    try std.testing.expectEqual(atom, findAtom(&drg_atom_name));
    var got_atom: [32]WCHAR = @splat(0);
    try std.testing.expectEqual(@as(DWORD, 12), getAtomName(atom, &got_atom));
    try std.testing.expectEqual(@as(ATOM, 0), deleteAtom(atom));

    // Environment & QPC
    const env_k = [_]WCHAR{ 'V', 'O', 'D', 'K', 'A', '_', 'T', 'E', 'S', 'T' };
    const env_v = [_]WCHAR{ '4', '2' };
    try std.testing.expect(setEnvironmentVariable(&env_k, &env_v));
    const exp_in = [_]WCHAR{ '%', 'V', 'O', 'D', 'K', 'A', '_', 'T', 'E', 'S', 'T', '%', '!' };
    var exp_out: [32]WCHAR = @splat(0);
    const exp_n = expandEnvironmentStrings(&exp_in, &exp_out);
    try std.testing.expectEqual(@as(DWORD, 4), exp_n); // "42!\0"
    try std.testing.expectEqual(@as(WCHAR, '4'), exp_out[0]);
    try std.testing.expectEqual(@as(WCHAR, '2'), exp_out[1]);
    try std.testing.expectEqual(@as(WCHAR, '!'), exp_out[2]);

    var q1: i64 = 0;
    var q2: i64 = 0;
    var freq: i64 = 0;
    try std.testing.expect(queryPerformanceFrequency(&freq));
    try std.testing.expect(freq > 0);
    try std.testing.expect(queryPerformanceCounter(&q1));
    try std.testing.expect(queryPerformanceCounter(&q2));
    try std.testing.expect(q2 > q1);
}
