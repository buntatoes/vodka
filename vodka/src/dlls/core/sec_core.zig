// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Security, Registry, SCM, ETW, EventLog, Credential Manager,
// LSA, and CryptoAPI engine shared by advapi32.dll and sechost.dll.
// Zero OS syscalls, zero libc dependencies; portable across x86_64, i386, and aarch64 PE.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;

// ============================================================================
// Core Win32 Types & Error Constants
// ============================================================================

pub const BOOL = i32;
pub const BOOLEAN = u8;
pub const BYTE = u8;
pub const WORD = u16;
pub const DWORD = u32;
pub const LONG = i32;
pub const ULONG = u32;
pub const NTSTATUS = i32;
pub const WCHAR = u16;
pub const HANDLE = usize;
pub const HKEY = usize;
pub const SC_HANDLE = usize;
pub const SERVICE_STATUS_HANDLE = usize;
pub const SC_LOCK = usize;
pub const HCRYPTPROV = usize;
pub const HCRYPTHASH = usize;
pub const HCRYPTKEY = usize;
pub const LSA_HANDLE = usize;
pub const REGHANDLE = u64;
pub const TRACEHANDLE = u64;
pub const ALG_ID = u32;
pub const ACCESS_MASK = u32;
pub const SECURITY_INFORMATION = u32;
pub const Guid = abi.Guid;

pub const ERROR_SUCCESS: LONG = 0;
pub const ERROR_INVALID_FUNCTION: LONG = 1;
pub const ERROR_FILE_NOT_FOUND: LONG = 2;
pub const ERROR_ACCESS_DENIED: LONG = 5;
pub const ERROR_INVALID_HANDLE: LONG = 6;
pub const ERROR_NOT_ENOUGH_MEMORY: LONG = 8;
pub const ERROR_INVALID_DATA: LONG = 13;
pub const ERROR_OUTOFMEMORY: LONG = 14;
pub const ERROR_NOT_SUPPORTED: LONG = 50;
pub const ERROR_INVALID_PARAMETER: LONG = 87;
pub const ERROR_INSUFFICIENT_BUFFER: LONG = 122;
pub const ERROR_INVALID_NAME: LONG = 123;
pub const ERROR_ALREADY_EXISTS: LONG = 183;
pub const ERROR_MORE_DATA: LONG = 234;
pub const ERROR_NO_MORE_ITEMS: LONG = 259;
pub const ERROR_SERVICE_ALREADY_RUNNING: LONG = 1056;
pub const ERROR_SERVICE_DOES_NOT_EXIST: LONG = 1060;
pub const ERROR_SERVICE_NOT_ACTIVE: LONG = 1062;
pub const ERROR_SERVICE_EXISTS: LONG = 1073;
pub const ERROR_SERVICE_MARKED_FOR_DELETE: LONG = 1072;
pub const ERROR_NOT_FOUND: LONG = 1168;
pub const ERROR_NO_SUCH_PRIVILEGE: LONG = 1313;
pub const ERROR_NONE_MAPPED: LONG = 1332;
pub const ERROR_INVALID_SID: LONG = 1337;
pub const ERROR_UNSUPPORTED_TYPE: LONG = 1630;
pub const NTE_BAD_UID: u32 = 0x80090001;
pub const NTE_BAD_HASH: u32 = 0x80090002;
pub const NTE_BAD_ALGID: u32 = 0x80090008;
pub const NTE_BAD_TYPE: u32 = 0x8009000A;

pub const STATUS_SUCCESS: NTSTATUS = 0;
pub const STATUS_NOT_IMPLEMENTED: NTSTATUS = @bitCast(@as(u32, 0xC0000002));
pub const STATUS_INVALID_HANDLE: NTSTATUS = @bitCast(@as(u32, 0xC0000008));
pub const STATUS_INVALID_PARAMETER: NTSTATUS = @bitCast(@as(u32, 0xC000000D));
pub const STATUS_NO_MEMORY: NTSTATUS = @bitCast(@as(u32, 0xC0000017));
pub const STATUS_ACCESS_DENIED: NTSTATUS = @bitCast(@as(u32, 0xC0000022));
pub const STATUS_BUFFER_TOO_SMALL: NTSTATUS = @bitCast(@as(u32, 0xC0000023));
pub const STATUS_OBJECT_NAME_NOT_FOUND: NTSTATUS = @bitCast(@as(u32, 0xC0000034));
pub const STATUS_NONE_MAPPED: NTSTATUS = @bitCast(@as(u32, 0xC0000073));
pub const STATUS_SOME_NOT_MAPPED: NTSTATUS = @bitCast(@as(u32, 0x00000107));

// ============================================================================
// Lightweight SpinLock (zero OS syscalls, freestanding safe)
// ============================================================================

const SpinLock = struct {
    locked: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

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
// 1. SID / ACL / SECURITY_DESCRIPTOR Engine
// ============================================================================

pub const SID_REVISION: u8 = 1;
pub const SID_MAX_SUB_AUTHORITIES: u8 = 15;

pub const SID_IDENTIFIER_AUTHORITY = extern struct {
    value: [6]u8,
};

pub const SECURITY_NULL_SID_AUTHORITY = SID_IDENTIFIER_AUTHORITY{ .value = .{ 0, 0, 0, 0, 0, 0 } };
pub const SECURITY_WORLD_SID_AUTHORITY = SID_IDENTIFIER_AUTHORITY{ .value = .{ 0, 0, 0, 0, 0, 1 } };
pub const SECURITY_LOCAL_SID_AUTHORITY = SID_IDENTIFIER_AUTHORITY{ .value = .{ 0, 0, 0, 0, 0, 2 } };
pub const SECURITY_CREATOR_SID_AUTHORITY = SID_IDENTIFIER_AUTHORITY{ .value = .{ 0, 0, 0, 0, 0, 3 } };
pub const SECURITY_NT_AUTHORITY = SID_IDENTIFIER_AUTHORITY{ .value = .{ 0, 0, 0, 0, 0, 5 } };
pub const SECURITY_MANDATORY_LABEL_AUTHORITY = SID_IDENTIFIER_AUTHORITY{ .value = .{ 0, 0, 0, 0, 0, 16 } };

// WELL_KNOWN_SID_TYPE values
pub const WinNullSid: u32 = 0;
pub const WinWorldSid: u32 = 1;
pub const WinLocalSid: u32 = 2;
pub const WinCreatorOwnerSid: u32 = 3;
pub const WinCreatorGroupSid: u32 = 4;
pub const WinNtAuthoritySid: u32 = 7;
pub const WinAnonymousSid: u32 = 13;
pub const WinAuthenticatedUserSid: u32 = 17;
pub const WinLocalSystemSid: u32 = 22;
pub const WinLocalServiceSid: u32 = 23;
pub const WinNetworkServiceSid: u32 = 24;
pub const WinBuiltinDomainSid: u32 = 25;
pub const WinBuiltinAdministratorsSid: u32 = 26;
pub const WinBuiltinUsersSid: u32 = 27;
pub const WinBuiltinGuestsSid: u32 = 28;
pub const WinMediumLabelSid: u32 = 67;
pub const WinHighLabelSid: u32 = 68;

pub const ACL_REVISION: u8 = 2;
pub const ACL_REVISION_DS: u8 = 4;
pub const ACCESS_ALLOWED_ACE_TYPE: u8 = 0;
pub const ACCESS_DENIED_ACE_TYPE: u8 = 1;

pub const ACL = extern struct {
    acl_revision: u8,
    sbz1: u8,
    acl_size: u16,
    ace_count: u16,
    sbz2: u16,
};

pub const ACE_HEADER = extern struct {
    ace_type: u8,
    ace_flags: u8,
    ace_size: u16,
};

pub const ACCESS_ALLOWED_ACE = extern struct {
    header: ACE_HEADER,
    mask: ACCESS_MASK,
    sid_start: u32,
};

pub const ACL_REVISION_INFORMATION = extern struct {
    acl_revision: u32,
};

pub const ACL_SIZE_INFORMATION = extern struct {
    ace_count: u32,
    acl_bytes_in_use: u32,
    acl_bytes_free: u32,
};

pub const AclRevisionInformation: u32 = 1;
pub const AclSizeInformation: u32 = 2;

pub const SECURITY_DESCRIPTOR_REVISION: u32 = 1;
pub const SE_OWNER_DEFAULTED: u16 = 0x0001;
pub const SE_GROUP_DEFAULTED: u16 = 0x0002;
pub const SE_DACL_PRESENT: u16 = 0x0004;
pub const SE_DACL_DEFAULTED: u16 = 0x0008;
pub const SE_SACL_PRESENT: u16 = 0x0010;
pub const SE_SACL_DEFAULTED: u16 = 0x0020;
pub const SE_SELF_RELATIVE: u16 = 0x8000;

pub const SECURITY_DESCRIPTOR = extern struct {
    revision: u8,
    sbz1: u8,
    control: u16,
    owner: ?*anyopaque,
    group: ?*anyopaque,
    sacl: ?*ACL,
    dacl: ?*ACL,
};

pub const SECURITY_DESCRIPTOR_RELATIVE = extern struct {
    revision: u8,
    sbz1: u8,
    control: u16,
    owner: u32,
    group: u32,
    sacl: u32,
    dacl: u32,
};

const MAX_SID_BYTES: usize = 8 + 4 * SID_MAX_SUB_AUTHORITIES; // 68 bytes
const SID_POOL_COUNT: usize = 64;

const SidPoolSlot = struct {
    in_use: bool = false,
    bytes: [MAX_SID_BYTES]u8 align(4) = @splat(0),
};

var g_sid_lock: SpinLock = .{};
var g_sid_pool: [SID_POOL_COUNT]SidPoolSlot = @splat(.{});

const STR_POOL_COUNT: usize = 32;
var g_str_a_pool: [STR_POOL_COUNT][256]u8 = @splat(@splat(0));
var g_str_w_pool: [STR_POOL_COUNT][256]u16 = @splat(@splat(0));
var g_str_a_cursor: std.atomic.Value(usize) = std.atomic.Value(usize).init(0);
var g_str_w_cursor: std.atomic.Value(usize) = std.atomic.Value(usize).init(0);

const SD_POOL_COUNT: usize = 16;
var g_sd_pool: [SD_POOL_COUNT][256]u8 align(8) = @splat(@splat(0));
var g_sd_cursor: std.atomic.Value(usize) = std.atomic.Value(usize).init(0);

pub fn isValidSid(psid: ?*const anyopaque) bool {
    const p: [*]const u8 = @ptrCast(psid orelse return false);
    return p[0] == SID_REVISION and p[1] <= SID_MAX_SUB_AUTHORITIES;
}

pub fn getSidLengthRequired(sub_authority_count: u8) u32 {
    return 8 + @as(u32, sub_authority_count) * 4;
}

pub fn getLengthSid(psid: ?*const anyopaque) u32 {
    const p: [*]const u8 = @ptrCast(psid orelse return 0);
    return 8 + @as(u32, p[1]) * 4;
}

pub fn initializeSid(sid: ?*anyopaque, auth: ?*const SID_IDENTIFIER_AUTHORITY, sub_count: u8) bool {
    const out: [*]u8 = @ptrCast(sid orelse return false);
    const a = auth orelse return false;
    if (sub_count > SID_MAX_SUB_AUTHORITIES) return false;
    out[0] = SID_REVISION;
    out[1] = sub_count;
    @memcpy(out[2..8], &a.value);
    const sub_bytes: usize = @as(usize, sub_count) * 4;
    if (sub_bytes > 0) @memset(out[8 .. 8 + sub_bytes], 0);
    return true;
}

pub fn allocateAndInitializeSid(
    auth: ?*const SID_IDENTIFIER_AUTHORITY,
    sub_count: u8,
    sa0: u32,
    sa1: u32,
    sa2: u32,
    sa3: u32,
    sa4: u32,
    sa5: u32,
    sa6: u32,
    sa7: u32,
    out_sid: ?*?*anyopaque,
) bool {
    const a = auth orelse return false;
    const dst = out_sid orelse return false;
    if (sub_count > 8) return false;
    const subs = [8]u32{ sa0, sa1, sa2, sa3, sa4, sa5, sa6, sa7 };

    g_sid_lock.lock();
    defer g_sid_lock.unlock();

    for (&g_sid_pool) |*slot| {
        if (!slot.in_use) {
            slot.in_use = true;
            slot.bytes[0] = SID_REVISION;
            slot.bytes[1] = sub_count;
            @memcpy(slot.bytes[2..8], &a.value);
            var i: usize = 0;
            while (i < sub_count) : (i += 1) {
                std.mem.writeInt(u32, slot.bytes[8 + i * 4 ..][0..4], subs[i], .little);
            }
            dst.* = @ptrCast(&slot.bytes[0]);
            return true;
        }
    }
    return false;
}

pub fn freeSid(psid: ?*anyopaque) ?*anyopaque {
    const ptr = psid orelse return null;
    const addr = @intFromPtr(ptr);
    g_sid_lock.lock();
    defer g_sid_lock.unlock();
    for (&g_sid_pool) |*slot| {
        if (slot.in_use and @intFromPtr(&slot.bytes[0]) == addr) {
            slot.in_use = false;
            return null;
        }
    }
    return null;
}

fn allocPoolSid(bytes: []const u8) ?*anyopaque {
    if (bytes.len > MAX_SID_BYTES) return null;
    g_sid_lock.lock();
    defer g_sid_lock.unlock();
    for (&g_sid_pool) |*slot| {
        if (!slot.in_use) {
            slot.in_use = true;
            @memcpy(slot.bytes[0..bytes.len], bytes);
            return @ptrCast(&slot.bytes[0]);
        }
    }
    // Overwrite oldest slot 0 as ring fallback if pool full
    @memcpy(g_sid_pool[0].bytes[0..bytes.len], bytes);
    return @ptrCast(&g_sid_pool[0].bytes[0]);
}

pub fn copySid(dst_len: u32, dst: ?[*]u8, src: ?*const anyopaque) bool {
    const d = dst orelse return false;
    const s: [*]const u8 = @ptrCast(src orelse return false);
    if (!isValidSid(src)) return false;
    const needed = getLengthSid(src);
    if (dst_len < needed) return false;
    @memcpy(d[0..needed], s[0..needed]);
    return true;
}

pub fn equalSid(sid1: ?*const anyopaque, sid2: ?*const anyopaque) bool {
    if (!isValidSid(sid1) or !isValidSid(sid2)) return false;
    const p1: [*]const u8 = @ptrCast(sid1.?);
    const p2: [*]const u8 = @ptrCast(sid2.?);
    const len1 = getLengthSid(sid1);
    const len2 = getLengthSid(sid2);
    if (len1 != len2) return false;
    return std.mem.eql(u8, p1[0..len1], p2[0..len2]);
}

pub fn equalPrefixSid(sid1: ?*const anyopaque, sid2: ?*const anyopaque) bool {
    if (!isValidSid(sid1) or !isValidSid(sid2)) return false;
    const p1: [*]const u8 = @ptrCast(sid1.?);
    const p2: [*]const u8 = @ptrCast(sid2.?);
    if (p1[0] != p2[0] or p1[1] != p2[1]) return false;
    if (!std.mem.eql(u8, p1[2..8], p2[2..8])) return false;
    const count = p1[1];
    if (count <= 1) return true;
    const prefix_bytes: usize = @as(usize, count - 1) * 4;
    return std.mem.eql(u8, p1[8 .. 8 + prefix_bytes], p2[8 .. 8 + prefix_bytes]);
}

pub fn getSidSubAuthorityCount(psid: ?*anyopaque) ?*u8 {
    if (!isValidSid(psid)) return null;
    const p: [*]u8 = @ptrCast(psid.?);
    return &p[1];
}

pub fn getSidSubAuthority(psid: ?*anyopaque, idx: u32) ?*u32 {
    if (!isValidSid(psid)) return null;
    const p: [*]u8 = @ptrCast(psid.?);
    if (idx >= p[1]) return null;
    const byte_off: usize = 8 + @as(usize, idx) * 4;
    return @ptrCast(@alignCast(p + byte_off));
}

pub fn getSidIdentifierAuthority(psid: ?*anyopaque) ?*SID_IDENTIFIER_AUTHORITY {
    if (!isValidSid(psid)) return null;
    const p: [*]u8 = @ptrCast(psid.?);
    return @ptrCast(p + 2);
}

fn buildSidBytes(buf: []u8, auth: SID_IDENTIFIER_AUTHORITY, subs: []const u32) usize {
    const needed: usize = 8 + subs.len * 4;
    if (buf.len < needed) return 0;
    buf[0] = SID_REVISION;
    buf[1] = @intCast(subs.len);
    @memcpy(buf[2..8], &auth.value);
    for (subs, 0..) |sa, i| {
        std.mem.writeInt(u32, buf[8 + i * 4 ..][0..4], sa, .little);
    }
    return needed;
}

pub fn createWellKnownSid(
    sid_type: u32,
    _: ?*const anyopaque,
    out_sid: ?[*]u8,
    cb_sid: ?*u32,
) bool {
    const cb = cb_sid orelse return false;
    var tmp: [MAX_SID_BYTES]u8 = @splat(0);
    const len: usize = switch (sid_type) {
        WinNullSid => buildSidBytes(&tmp, SECURITY_NULL_SID_AUTHORITY, &.{0}),
        WinWorldSid => buildSidBytes(&tmp, SECURITY_WORLD_SID_AUTHORITY, &.{0}),
        WinLocalSid => buildSidBytes(&tmp, SECURITY_LOCAL_SID_AUTHORITY, &.{0}),
        WinCreatorOwnerSid => buildSidBytes(&tmp, SECURITY_CREATOR_SID_AUTHORITY, &.{0}),
        WinCreatorGroupSid => buildSidBytes(&tmp, SECURITY_CREATOR_SID_AUTHORITY, &.{1}),
        WinNtAuthoritySid => buildSidBytes(&tmp, SECURITY_NT_AUTHORITY, &.{}),
        WinAnonymousSid => buildSidBytes(&tmp, SECURITY_NT_AUTHORITY, &.{7}),
        WinAuthenticatedUserSid => buildSidBytes(&tmp, SECURITY_NT_AUTHORITY, &.{11}),
        WinLocalSystemSid => buildSidBytes(&tmp, SECURITY_NT_AUTHORITY, &.{18}),
        WinLocalServiceSid => buildSidBytes(&tmp, SECURITY_NT_AUTHORITY, &.{19}),
        WinNetworkServiceSid => buildSidBytes(&tmp, SECURITY_NT_AUTHORITY, &.{20}),
        WinBuiltinDomainSid => buildSidBytes(&tmp, SECURITY_NT_AUTHORITY, &.{32}),
        WinBuiltinAdministratorsSid => buildSidBytes(&tmp, SECURITY_NT_AUTHORITY, &.{ 32, 544 }),
        WinBuiltinUsersSid => buildSidBytes(&tmp, SECURITY_NT_AUTHORITY, &.{ 32, 545 }),
        WinBuiltinGuestsSid => buildSidBytes(&tmp, SECURITY_NT_AUTHORITY, &.{ 32, 546 }),
        WinMediumLabelSid => buildSidBytes(&tmp, SECURITY_MANDATORY_LABEL_AUTHORITY, &.{0x2000}),
        WinHighLabelSid => buildSidBytes(&tmp, SECURITY_MANDATORY_LABEL_AUTHORITY, &.{0x3000}),
        else => return false,
    };
    const needed: u32 = @intCast(len);
    if (out_sid == null or cb.* < needed) {
        cb.* = needed;
        return false;
    }
    @memcpy(out_sid.?[0..len], tmp[0..len]);
    cb.* = needed;
    return true;
}

fn appendDecU64(buf: []u8, pos: *usize, val: u64) bool {
    var digits: [24]u8 = undefined;
    var n: usize = 0;
    var v = val;
    if (v == 0) {
        digits[0] = '0';
        n = 1;
    } else {
        while (v > 0) : (v /= 10) {
            digits[n] = @as(u8, @intCast(v % 10)) + '0';
            n += 1;
        }
    }
    if (pos.* + n >= buf.len) return false;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        buf[pos.*] = digits[n - 1 - i];
        pos.* += 1;
    }
    return true;
}

pub fn formatSidAscii(psid: ?*const anyopaque, buf: []u8) ?usize {
    if (!isValidSid(psid)) return null;
    const p: [*]const u8 = @ptrCast(psid.?);
    var pos: usize = 0;
    if (buf.len < 8) return null;
    buf[pos] = 'S';
    pos += 1;
    buf[pos] = '-';
    pos += 1;
    if (!appendDecU64(buf, &pos, p[0])) return null;
    if (pos + 1 >= buf.len) return null;
    buf[pos] = '-';
    pos += 1;

    var auth_val: u64 = 0;
    for (p[2..8]) |b| {
        auth_val = (auth_val << 8) | @as(u64, b);
    }
    if (!appendDecU64(buf, &pos, auth_val)) return null;

    const count: usize = p[1];
    var i: usize = 0;
    while (i < count) : (i += 1) {
        if (pos + 1 >= buf.len) return null;
        buf[pos] = '-';
        pos += 1;
        const sa = std.mem.readInt(u32, p[8 + i * 4 ..][0..4], .little);
        if (!appendDecU64(buf, &pos, sa)) return null;
    }
    buf[pos] = 0;
    return pos;
}

pub fn convertSidToStringSidA(psid: ?*const anyopaque, out_str: ?*?[*:0]u8) bool {
    const out = out_str orelse return false;
    const slot_idx = g_str_a_cursor.fetchAdd(1, .monotonic) % STR_POOL_COUNT;
    const slot = &g_str_a_pool[slot_idx];
    const n = formatSidAscii(psid, slot) orelse return false;
    slot[n] = 0;
    out.* = @ptrCast(&slot[0]);
    return true;
}

pub fn convertSidToStringSidW(psid: ?*const anyopaque, out_str: ?*?[*:0]u16) bool {
    const out = out_str orelse return false;
    var tmp: [256]u8 = @splat(0);
    const n = formatSidAscii(psid, &tmp) orelse return false;
    const slot_idx = g_str_w_cursor.fetchAdd(1, .monotonic) % STR_POOL_COUNT;
    const slot = &g_str_w_pool[slot_idx];
    _ = utf16.asciiToUtf16Buf(tmp[0..n], slot);
    out.* = @ptrCast(&slot[0]);
    return true;
}

fn parseSidAscii(s: []const u8, out_buf: []u8) ?usize {
    // Support standard SDDL two-letter well-known SID aliases
    if (s.len == 2) {
        const wkt: ?u32 = if (utf16.eqlAsciiIgnoreCase(s, "WD"))
            WinWorldSid
        else if (utf16.eqlAsciiIgnoreCase(s, "SY"))
            WinLocalSystemSid
        else if (utf16.eqlAsciiIgnoreCase(s, "BA"))
            WinBuiltinAdministratorsSid
        else if (utf16.eqlAsciiIgnoreCase(s, "BU"))
            WinBuiltinUsersSid
        else if (utf16.eqlAsciiIgnoreCase(s, "AU"))
            WinAuthenticatedUserSid
        else if (utf16.eqlAsciiIgnoreCase(s, "LS"))
            WinLocalServiceSid
        else if (utf16.eqlAsciiIgnoreCase(s, "NS"))
            WinNetworkServiceSid
        else if (utf16.eqlAsciiIgnoreCase(s, "CO"))
            WinCreatorOwnerSid
        else if (utf16.eqlAsciiIgnoreCase(s, "CG"))
            WinCreatorGroupSid
        else
            null;
        if (wkt) |sid_t| {
            var cb: u32 = @intCast(out_buf.len);
            if (createWellKnownSid(sid_t, null, out_buf.ptr, &cb)) return cb;
            return null;
        }
    }

    if (s.len < 5) return null;
    if ((s[0] != 'S' and s[0] != 's') or s[1] != '-') return null;

    var it = std.mem.splitScalar(u8, s[2..], '-');
    const rev_str = it.next() orelse return null;
    const rev = std.fmt.parseInt(u8, rev_str, 10) catch return null;
    if (rev != SID_REVISION) return null;

    const auth_str = it.next() orelse return null;
    const auth_val: u64 = if (auth_str.len > 2 and auth_str[0] == '0' and (auth_str[1] == 'x' or auth_str[1] == 'X'))
        std.fmt.parseInt(u64, auth_str[2..], 16) catch return null
    else
        std.fmt.parseInt(u64, auth_str, 10) catch return null;
    if (auth_val > 0x0000_FFFF_FFFF_FFFF) return null;

    var auth = SID_IDENTIFIER_AUTHORITY{ .value = @splat(0) };
    var k: usize = 0;
    while (k < 6) : (k += 1) {
        const shift: u6 = @intCast((5 - k) * 8);
        auth.value[k] = @truncate(auth_val >> shift);
    }

    var subs: [SID_MAX_SUB_AUTHORITIES]u32 = @splat(0);
    var count: usize = 0;
    while (it.next()) |part| {
        if (part.len == 0 or count >= SID_MAX_SUB_AUTHORITIES) return null;
        subs[count] = std.fmt.parseInt(u32, part, 10) catch return null;
        count += 1;
    }

    const len = buildSidBytes(out_buf, auth, subs[0..count]);
    return if (len > 0) len else null;
}

pub fn convertStringSidToSidA(str: ?[*:0]const u8, out_sid: ?*?*anyopaque) bool {
    const s = str orelse return false;
    const dst = out_sid orelse return false;
    const slen = utf16.lenA(s);
    var tmp: [MAX_SID_BYTES]u8 = @splat(0);
    const sid_len = parseSidAscii(s[0..slen], &tmp) orelse return false;
    dst.* = allocPoolSid(tmp[0..sid_len]) orelse return false;
    return true;
}

pub fn convertStringSidToSidW(str: ?[*:0]const u16, out_sid: ?*?*anyopaque) bool {
    const s = str orelse return false;
    const dst = out_sid orelse return false;
    const wlen = utf16.lenW(s);
    var abuf: [256]u8 = @splat(0);
    const n = utf16.utf16ToAsciiBuf(s[0..wlen], &abuf);
    var tmp: [MAX_SID_BYTES]u8 = @splat(0);
    const sid_len = parseSidAscii(abuf[0..n], &tmp) orelse return false;
    dst.* = allocPoolSid(tmp[0..sid_len]) orelse return false;
    return true;
}

// --- ACL & ACE ---

fn aclUsedBytes(acl_bytes: [*]const u8, total_size: u16, ace_count: u16) ?usize {
    var off: usize = @sizeOf(ACL);
    var i: u16 = 0;
    while (i < ace_count) : (i += 1) {
        if (off + @sizeOf(ACE_HEADER) > total_size) return null;
        const ace_sz = std.mem.readInt(u16, acl_bytes[off + 2 ..][0..2], .little);
        if (ace_sz < @sizeOf(ACE_HEADER) or off + ace_sz > total_size) return null;
        off += ace_sz;
    }
    return off;
}

pub fn initializeAcl(acl_buf: ?[*]u8, acl_length: u32, acl_revision: u32) bool {
    const b = acl_buf orelse return false;
    if (acl_length < @sizeOf(ACL) or acl_length > 0xFFFF) return false;
    if (acl_revision != ACL_REVISION and acl_revision != ACL_REVISION_DS) return false;
    const aligned_len: u16 = @intCast(acl_length & ~@as(u32, 3));
    if (aligned_len < @sizeOf(ACL)) return false;
    @memset(b[0..aligned_len], 0);
    b[0] = @intCast(acl_revision);
    b[1] = 0;
    std.mem.writeInt(u16, b[2..4], aligned_len, .little);
    std.mem.writeInt(u16, b[4..6], 0, .little);
    std.mem.writeInt(u16, b[6..8], 0, .little);
    return true;
}

pub fn isValidAcl(acl_ptr: ?*const anyopaque) bool {
    const b: [*]const u8 = @ptrCast(acl_ptr orelse return false);
    const rev = b[0];
    if (rev != ACL_REVISION and rev != ACL_REVISION_DS) return false;
    const total_size = std.mem.readInt(u16, b[2..4], .little);
    const ace_count = std.mem.readInt(u16, b[4..6], .little);
    if (total_size < @sizeOf(ACL)) return false;
    return aclUsedBytes(b, total_size, ace_count) != null;
}

fn addAccessAce(acl_ptr: ?*anyopaque, ace_type: u8, ace_revision: u32, access_mask: u32, psid: ?*const anyopaque) bool {
    if (!isValidAcl(acl_ptr) or !isValidSid(psid)) return false;
    if (ace_revision != ACL_REVISION and ace_revision != ACL_REVISION_DS) return false;
    const b: [*]u8 = @ptrCast(acl_ptr.?);
    const total_size = std.mem.readInt(u16, b[2..4], .little);
    const ace_count = std.mem.readInt(u16, b[4..6], .little);
    const used = aclUsedBytes(b, total_size, ace_count) orelse return false;
    const sid_len: usize = getLengthSid(psid);
    const ace_size: usize = (8 + sid_len + 3) & ~@as(usize, 3);
    if (used + ace_size > total_size) return false;

    b[used] = ace_type;
    b[used + 1] = 0; // ace_flags
    std.mem.writeInt(u16, b[used + 2 ..][0..2], @intCast(ace_size), .little);
    std.mem.writeInt(u32, b[used + 4 ..][0..4], access_mask, .little);
    const sid_bytes: [*]const u8 = @ptrCast(psid.?);
    @memcpy(b[used + 8 .. used + 8 + sid_len], sid_bytes[0..sid_len]);
    if (ace_size > 8 + sid_len) {
        @memset(b[used + 8 + sid_len .. used + ace_size], 0);
    }
    std.mem.writeInt(u16, b[4..6], ace_count + 1, .little);
    return true;
}

pub fn addAccessAllowedAce(acl_ptr: ?*anyopaque, ace_revision: u32, access_mask: u32, psid: ?*const anyopaque) bool {
    return addAccessAce(acl_ptr, ACCESS_ALLOWED_ACE_TYPE, ace_revision, access_mask, psid);
}

pub fn addAccessDeniedAce(acl_ptr: ?*anyopaque, ace_revision: u32, access_mask: u32, psid: ?*const anyopaque) bool {
    return addAccessAce(acl_ptr, ACCESS_DENIED_ACE_TYPE, ace_revision, access_mask, psid);
}

pub fn getAce(acl_ptr: ?*const anyopaque, ace_index: u32, out_ace: ?*?*anyopaque) bool {
    const out = out_ace orelse return false;
    if (!isValidAcl(acl_ptr)) return false;
    const b: [*]const u8 = @ptrCast(acl_ptr.?);
    const total_size = std.mem.readInt(u16, b[2..4], .little);
    const ace_count = std.mem.readInt(u16, b[4..6], .little);
    if (ace_index >= ace_count) return false;
    var off: usize = @sizeOf(ACL);
    var i: u32 = 0;
    while (i < ace_index) : (i += 1) {
        const ace_sz = std.mem.readInt(u16, b[off + 2 ..][0..2], .little);
        if (off + ace_sz > total_size) return false;
        off += ace_sz;
    }
    out.* = @ptrFromInt(@intFromPtr(b) + off);
    return true;
}

pub fn getAclInformation(acl_ptr: ?*const anyopaque, out_info: ?*anyopaque, info_len: u32, info_class: u32) bool {
    if (!isValidAcl(acl_ptr)) return false;
    const dst: [*]u8 = @ptrCast(out_info orelse return false);
    const b: [*]const u8 = @ptrCast(acl_ptr.?);
    const total_size = std.mem.readInt(u16, b[2..4], .little);
    const ace_count = std.mem.readInt(u16, b[4..6], .little);
    const used = aclUsedBytes(b, total_size, ace_count) orelse return false;

    if (info_class == AclRevisionInformation) {
        if (info_len < @sizeOf(ACL_REVISION_INFORMATION)) return false;
        std.mem.writeInt(u32, dst[0..4], b[0], .little);
        return true;
    } else if (info_class == AclSizeInformation) {
        if (info_len < @sizeOf(ACL_SIZE_INFORMATION)) return false;
        std.mem.writeInt(u32, dst[0..4], ace_count, .little);
        std.mem.writeInt(u32, dst[4..8], @intCast(used), .little);
        std.mem.writeInt(u32, dst[8..12], @intCast(@as(usize, total_size) - used), .little);
        return true;
    }
    return false;
}

// --- SECURITY_DESCRIPTOR ---

pub fn initializeSecurityDescriptor(sd_ptr: ?*anyopaque, revision: u32) bool {
    if (revision != SECURITY_DESCRIPTOR_REVISION) return false;
    const sd: *align(1) SECURITY_DESCRIPTOR = @ptrCast(sd_ptr orelse return false);
    sd.* = .{
        .revision = SECURITY_DESCRIPTOR_REVISION,
        .sbz1 = 0,
        .control = 0,
        .owner = null,
        .group = null,
        .sacl = null,
        .dacl = null,
    };
    return true;
}

pub fn isValidSecurityDescriptor(sd_ptr: ?*const anyopaque) bool {
    const b: [*]const u8 = @ptrCast(sd_ptr orelse return false);
    if (b[0] != SECURITY_DESCRIPTOR_REVISION) return false;
    const ctrl = std.mem.readInt(u16, b[2..4], .little);
    if ((ctrl & SE_SELF_RELATIVE) != 0) {
        const rel: *align(1) const SECURITY_DESCRIPTOR_RELATIVE = @ptrCast(b);
        if (rel.owner != 0 and !isValidSid(@ptrFromInt(@intFromPtr(b) + rel.owner))) return false;
        if (rel.group != 0 and !isValidSid(@ptrFromInt(@intFromPtr(b) + rel.group))) return false;
        if (rel.dacl != 0 and !isValidAcl(@ptrFromInt(@intFromPtr(b) + rel.dacl))) return false;
        if (rel.sacl != 0 and !isValidAcl(@ptrFromInt(@intFromPtr(b) + rel.sacl))) return false;
        return true;
    } else {
        const sd: *align(1) const SECURITY_DESCRIPTOR = @ptrCast(b);
        if (sd.owner != null and !isValidSid(sd.owner)) return false;
        if (sd.group != null and !isValidSid(sd.group)) return false;
        if (sd.dacl != null and !isValidAcl(sd.dacl)) return false;
        if (sd.sacl != null and !isValidAcl(sd.sacl)) return false;
        return true;
    }
}

pub fn setSecurityDescriptorOwner(sd_ptr: ?*anyopaque, owner: ?*anyopaque, defaulted: bool) bool {
    const sd: *align(1) SECURITY_DESCRIPTOR = @ptrCast(sd_ptr orelse return false);
    if (sd.revision != SECURITY_DESCRIPTOR_REVISION or (sd.control & SE_SELF_RELATIVE) != 0) return false;
    if (owner != null and !isValidSid(owner)) return false;
    sd.owner = owner;
    if (defaulted) sd.control |= SE_OWNER_DEFAULTED else sd.control &= ~SE_OWNER_DEFAULTED;
    return true;
}

pub fn getSecurityDescriptorOwner(sd_ptr: ?*const anyopaque, out_owner: ?*?*anyopaque, out_defaulted: ?*BOOL) bool {
    const b: [*]const u8 = @ptrCast(sd_ptr orelse return false);
    if (b[0] != SECURITY_DESCRIPTOR_REVISION) return false;
    const ctrl = std.mem.readInt(u16, b[2..4], .little);
    if (out_defaulted) |d| d.* = if ((ctrl & SE_OWNER_DEFAULTED) != 0) 1 else 0;
    if (out_owner) |o| {
        if ((ctrl & SE_SELF_RELATIVE) != 0) {
            const rel: *align(1) const SECURITY_DESCRIPTOR_RELATIVE = @ptrCast(b);
            o.* = if (rel.owner != 0) @ptrFromInt(@intFromPtr(b) + rel.owner) else null;
        } else {
            const sd: *align(1) const SECURITY_DESCRIPTOR = @ptrCast(b);
            o.* = sd.owner;
        }
    }
    return true;
}

pub fn setSecurityDescriptorGroup(sd_ptr: ?*anyopaque, group: ?*anyopaque, defaulted: bool) bool {
    const sd: *align(1) SECURITY_DESCRIPTOR = @ptrCast(sd_ptr orelse return false);
    if (sd.revision != SECURITY_DESCRIPTOR_REVISION or (sd.control & SE_SELF_RELATIVE) != 0) return false;
    if (group != null and !isValidSid(group)) return false;
    sd.group = group;
    if (defaulted) sd.control |= SE_GROUP_DEFAULTED else sd.control &= ~SE_GROUP_DEFAULTED;
    return true;
}

pub fn getSecurityDescriptorGroup(sd_ptr: ?*const anyopaque, out_group: ?*?*anyopaque, out_defaulted: ?*BOOL) bool {
    const b: [*]const u8 = @ptrCast(sd_ptr orelse return false);
    if (b[0] != SECURITY_DESCRIPTOR_REVISION) return false;
    const ctrl = std.mem.readInt(u16, b[2..4], .little);
    if (out_defaulted) |d| d.* = if ((ctrl & SE_GROUP_DEFAULTED) != 0) 1 else 0;
    if (out_group) |g| {
        if ((ctrl & SE_SELF_RELATIVE) != 0) {
            const rel: *align(1) const SECURITY_DESCRIPTOR_RELATIVE = @ptrCast(b);
            g.* = if (rel.group != 0) @ptrFromInt(@intFromPtr(b) + rel.group) else null;
        } else {
            const sd: *align(1) const SECURITY_DESCRIPTOR = @ptrCast(b);
            g.* = sd.group;
        }
    }
    return true;
}

pub fn setSecurityDescriptorDacl(sd_ptr: ?*anyopaque, present: bool, dacl: ?*ACL, defaulted: bool) bool {
    const sd: *align(1) SECURITY_DESCRIPTOR = @ptrCast(sd_ptr orelse return false);
    if (sd.revision != SECURITY_DESCRIPTOR_REVISION or (sd.control & SE_SELF_RELATIVE) != 0) return false;
    if (present) {
        if (dacl != null and !isValidAcl(dacl)) return false;
        sd.control |= SE_DACL_PRESENT;
        sd.dacl = dacl;
        if (defaulted) sd.control |= SE_DACL_DEFAULTED else sd.control &= ~SE_DACL_DEFAULTED;
    } else {
        sd.control &= ~(SE_DACL_PRESENT | SE_DACL_DEFAULTED);
        sd.dacl = null;
    }
    return true;
}

pub fn getSecurityDescriptorDacl(sd_ptr: ?*const anyopaque, out_present: ?*BOOL, out_dacl: ?*?*ACL, out_defaulted: ?*BOOL) bool {
    const b: [*]const u8 = @ptrCast(sd_ptr orelse return false);
    if (b[0] != SECURITY_DESCRIPTOR_REVISION) return false;
    const ctrl = std.mem.readInt(u16, b[2..4], .little);
    const present = (ctrl & SE_DACL_PRESENT) != 0;
    if (out_present) |p| p.* = if (present) 1 else 0;
    if (out_defaulted) |d| d.* = if ((ctrl & SE_DACL_DEFAULTED) != 0) 1 else 0;
    if (out_dacl) |da| {
        if (!present) {
            da.* = null;
        } else if ((ctrl & SE_SELF_RELATIVE) != 0) {
            const rel: *align(1) const SECURITY_DESCRIPTOR_RELATIVE = @ptrCast(b);
            da.* = if (rel.dacl != 0) @ptrFromInt(@intFromPtr(b) + rel.dacl) else null;
        } else {
            const sd: *align(1) const SECURITY_DESCRIPTOR = @ptrCast(b);
            da.* = sd.dacl;
        }
    }
    return true;
}

pub fn setSecurityDescriptorSacl(sd_ptr: ?*anyopaque, present: bool, sacl: ?*ACL, defaulted: bool) bool {
    const sd: *align(1) SECURITY_DESCRIPTOR = @ptrCast(sd_ptr orelse return false);
    if (sd.revision != SECURITY_DESCRIPTOR_REVISION or (sd.control & SE_SELF_RELATIVE) != 0) return false;
    if (present) {
        if (sacl != null and !isValidAcl(sacl)) return false;
        sd.control |= SE_SACL_PRESENT;
        sd.sacl = sacl;
        if (defaulted) sd.control |= SE_SACL_DEFAULTED else sd.control &= ~SE_SACL_DEFAULTED;
    } else {
        sd.control &= ~(SE_SACL_PRESENT | SE_SACL_DEFAULTED);
        sd.sacl = null;
    }
    return true;
}

pub fn getSecurityDescriptorSacl(sd_ptr: ?*const anyopaque, out_present: ?*BOOL, out_sacl: ?*?*ACL, out_defaulted: ?*BOOL) bool {
    const b: [*]const u8 = @ptrCast(sd_ptr orelse return false);
    if (b[0] != SECURITY_DESCRIPTOR_REVISION) return false;
    const ctrl = std.mem.readInt(u16, b[2..4], .little);
    const present = (ctrl & SE_SACL_PRESENT) != 0;
    if (out_present) |p| p.* = if (present) 1 else 0;
    if (out_defaulted) |d| d.* = if ((ctrl & SE_SACL_DEFAULTED) != 0) 1 else 0;
    if (out_sacl) |sa| {
        if (!present) {
            sa.* = null;
        } else if ((ctrl & SE_SELF_RELATIVE) != 0) {
            const rel: *align(1) const SECURITY_DESCRIPTOR_RELATIVE = @ptrCast(b);
            sa.* = if (rel.sacl != 0) @ptrFromInt(@intFromPtr(b) + rel.sacl) else null;
        } else {
            const sd: *align(1) const SECURITY_DESCRIPTOR = @ptrCast(b);
            sa.* = sd.sacl;
        }
    }
    return true;
}

fn align4(n: usize) usize {
    return (n + 3) & ~@as(usize, 3);
}

fn aclTotalSize(acl_ptr: ?*const anyopaque) usize {
    const p: [*]const u8 = @ptrCast(acl_ptr orelse return 0);
    return std.mem.readInt(u16, p[2..4], .little);
}

pub fn getSecurityDescriptorLength(sd_ptr: ?*const anyopaque) u32 {
    if (!isValidSecurityDescriptor(sd_ptr)) return 0;
    const b: [*]const u8 = @ptrCast(sd_ptr.?);
    const ctrl = std.mem.readInt(u16, b[2..4], .little);
    if ((ctrl & SE_SELF_RELATIVE) != 0) {
        const rel: *align(1) const SECURITY_DESCRIPTOR_RELATIVE = @ptrCast(b);
        var end: usize = @sizeOf(SECURITY_DESCRIPTOR_RELATIVE);
        if (rel.owner != 0) {
            const sz = getLengthSid(@ptrFromInt(@intFromPtr(b) + rel.owner));
            end = @max(end, @as(usize, rel.owner) + sz);
        }
        if (rel.group != 0) {
            const sz = getLengthSid(@ptrFromInt(@intFromPtr(b) + rel.group));
            end = @max(end, @as(usize, rel.group) + sz);
        }
        if (rel.dacl != 0) {
            const sz = aclTotalSize(@ptrFromInt(@intFromPtr(b) + rel.dacl));
            end = @max(end, @as(usize, rel.dacl) + sz);
        }
        if (rel.sacl != 0) {
            const sz = aclTotalSize(@ptrFromInt(@intFromPtr(b) + rel.sacl));
            end = @max(end, @as(usize, rel.sacl) + sz);
        }
        return @intCast(align4(end));
    } else {
        const sd: *align(1) const SECURITY_DESCRIPTOR = @ptrCast(b);
        var total: usize = @sizeOf(SECURITY_DESCRIPTOR_RELATIVE);
        if (sd.owner) |o| total += align4(getLengthSid(o));
        if (sd.group) |g| total += align4(getLengthSid(g));
        if (sd.sacl) |s| total += align4(aclTotalSize(s));
        if (sd.dacl) |d| total += align4(aclTotalSize(d));
        return @intCast(total);
    }
}

pub fn makeSelfRelativeSD(abs_sd: ?*const anyopaque, rel_buf: ?[*]u8, buf_len: ?*u32) bool {
    const blen = buf_len orelse return false;
    if (!isValidSecurityDescriptor(abs_sd)) return false;
    const needed = getSecurityDescriptorLength(abs_sd);
    if (rel_buf == null or blen.* < needed) {
        blen.* = needed;
        return false;
    }

    const src_b: [*]const u8 = @ptrCast(abs_sd.?);
    const dst = rel_buf.?;
    const ctrl = std.mem.readInt(u16, src_b[2..4], .little);
    if ((ctrl & SE_SELF_RELATIVE) != 0) {
        @memcpy(dst[0..needed], src_b[0..needed]);
        blen.* = needed;
        return true;
    }

    const sd: *align(1) const SECURITY_DESCRIPTOR = @ptrCast(src_b);
    @memset(dst[0..needed], 0);
    var rel: *align(1) SECURITY_DESCRIPTOR_RELATIVE = @ptrCast(dst);
    rel.revision = SECURITY_DESCRIPTOR_REVISION;
    rel.sbz1 = 0;
    rel.control = sd.control | SE_SELF_RELATIVE;
    rel.owner = 0;
    rel.group = 0;
    rel.sacl = 0;
    rel.dacl = 0;

    var off: usize = @sizeOf(SECURITY_DESCRIPTOR_RELATIVE);
    if (sd.owner) |o| {
        const sz: usize = getLengthSid(o);
        const ob: [*]const u8 = @ptrCast(o);
        @memcpy(dst[off .. off + sz], ob[0..sz]);
        rel.owner = @intCast(off);
        off += align4(sz);
    }
    if (sd.group) |g| {
        const sz: usize = getLengthSid(g);
        const gb: [*]const u8 = @ptrCast(g);
        @memcpy(dst[off .. off + sz], gb[0..sz]);
        rel.group = @intCast(off);
        off += align4(sz);
    }
    if (sd.sacl) |s| {
        const sz: usize = aclTotalSize(s);
        const sb: [*]const u8 = @ptrCast(s);
        @memcpy(dst[off .. off + sz], sb[0..sz]);
        rel.sacl = @intCast(off);
        off += align4(sz);
    }
    if (sd.dacl) |d| {
        const sz: usize = aclTotalSize(d);
        const db: [*]const u8 = @ptrCast(d);
        @memcpy(dst[off .. off + sz], db[0..sz]);
        rel.dacl = @intCast(off);
        off += align4(sz);
    }
    blen.* = @intCast(off);
    return true;
}

pub fn convertSDToStringSDW(
    sd_ptr: ?*const anyopaque,
    sddl_rev: u32,
    sec_info: SECURITY_INFORMATION,
    out_str: ?*?[*:0]u16,
    out_len: ?*u32,
) bool {
    if (sddl_rev != 1 or !isValidSecurityDescriptor(sd_ptr)) return false;
    const out = out_str orelse return false;
    var abuf: [256]u8 = @splat(0);
    var pos: usize = 0;

    if ((sec_info & 0x1) != 0) { // OWNER_SECURITY_INFORMATION
        var owner: ?*anyopaque = null;
        var def: BOOL = 0;
        if (getSecurityDescriptorOwner(sd_ptr, &owner, &def) and owner != null) {
            var sid_s: [128]u8 = @splat(0);
            if (formatSidAscii(owner, &sid_s)) |sn| {
                if (pos + 2 + sn < abuf.len) {
                    abuf[pos] = 'O';
                    abuf[pos + 1] = ':';
                    pos += 2;
                    @memcpy(abuf[pos .. pos + sn], sid_s[0..sn]);
                    pos += sn;
                }
            }
        }
    }
    if ((sec_info & 0x2) != 0) { // GROUP_SECURITY_INFORMATION
        var grp: ?*anyopaque = null;
        var def: BOOL = 0;
        if (getSecurityDescriptorGroup(sd_ptr, &grp, &def) and grp != null) {
            var sid_s: [128]u8 = @splat(0);
            if (formatSidAscii(grp, &sid_s)) |sn| {
                if (pos + 2 + sn < abuf.len) {
                    abuf[pos] = 'G';
                    abuf[pos + 1] = ':';
                    pos += 2;
                    @memcpy(abuf[pos .. pos + sn], sid_s[0..sn]);
                    pos += sn;
                }
            }
        }
    }
    if ((sec_info & 0x4) != 0) { // DACL_SECURITY_INFORMATION
        var present: BOOL = 0;
        var dacl: ?*ACL = null;
        var def: BOOL = 0;
        if (getSecurityDescriptorDacl(sd_ptr, &present, &dacl, &def) and present != 0) {
            if (pos + 2 < abuf.len) {
                abuf[pos] = 'D';
                abuf[pos + 1] = ':';
                pos += 2;
            }
        }
    }

    const slot_idx = g_str_w_cursor.fetchAdd(1, .monotonic) % STR_POOL_COUNT;
    const slot = &g_str_w_pool[slot_idx];
    const wn = utf16.asciiToUtf16Buf(abuf[0..pos], slot);
    out.* = @ptrCast(&slot[0]);
    if (out_len) |l| l.* = @intCast(wn);
    return true;
}

pub fn convertStringSDToSDW(
    sddl_w: ?[*:0]const u16,
    sddl_rev: u32,
    out_sd: ?*?*anyopaque,
    out_size: ?*u32,
) bool {
    const s = sddl_w orelse return false;
    const dst = out_sd orelse return false;
    if (sddl_rev != 1) return false;
    const wlen = utf16.lenW(s);
    var abuf: [256]u8 = @splat(0);
    const n = utf16.utf16ToAsciiBuf(s[0..wlen], &abuf);

    var abs_sd: SECURITY_DESCRIPTOR = undefined;
    _ = initializeSecurityDescriptor(&abs_sd, SECURITY_DESCRIPTOR_REVISION);

    var owner_buf: [MAX_SID_BYTES]u8 align(4) = @splat(0);
    var group_buf: [MAX_SID_BYTES]u8 align(4) = @splat(0);
    var dacl_buf: [128]u8 align(4) = @splat(0);

    var i: usize = 0;
    while (i + 1 < n) {
        if (abuf[i + 1] == ':') {
            const tag = abuf[i];
            i += 2;
            const start = i;
            while (i < n) : (i += 1) {
                if (i + 1 < n and abuf[i + 1] == ':' and (abuf[i] == 'O' or abuf[i] == 'G' or abuf[i] == 'D' or abuf[i] == 'S')) {
                    break;
                }
            }
            const val = abuf[start..i];
            if (tag == 'O') {
                if (parseSidAscii(val, &owner_buf) != null) {
                    _ = setSecurityDescriptorOwner(&abs_sd, &owner_buf, false);
                }
            } else if (tag == 'G') {
                if (parseSidAscii(val, &group_buf) != null) {
                    _ = setSecurityDescriptorGroup(&abs_sd, &group_buf, false);
                }
            } else if (tag == 'D') {
                _ = initializeAcl(&dacl_buf, dacl_buf.len, ACL_REVISION);
                var wd: [16]u8 align(4) = @splat(0);
                var wd_cb: u32 = wd.len;
                if (createWellKnownSid(WinWorldSid, null, &wd, &wd_cb)) {
                    _ = addAccessAllowedAce(&dacl_buf, ACL_REVISION, 0x10000000, &wd);
                }
                _ = setSecurityDescriptorDacl(&abs_sd, true, @ptrCast(&dacl_buf), false);
            }
        } else {
            i += 1;
        }
    }

    const slot_idx = g_sd_cursor.fetchAdd(1, .monotonic) % SD_POOL_COUNT;
    const slot = &g_sd_pool[slot_idx];
    var sz: u32 = slot.len;
    if (!makeSelfRelativeSD(&abs_sd, slot, &sz)) return false;
    dst.* = @ptrCast(&slot[0]);
    if (out_size) |os| os.* = sz;
    return true;
}

// ============================================================================
// 2. LUID, Privileges, Accounts & Token Engine
// ============================================================================

pub const LUID = extern struct {
    low_part: u32,
    high_part: i32,
};

pub const LUID_AND_ATTRIBUTES = extern struct {
    luid: LUID,
    attributes: u32,
};

pub const TOKEN_PRIVILEGES = extern struct {
    privilege_count: u32,
    privileges: [1]LUID_AND_ATTRIBUTES,
};

pub const SID_AND_ATTRIBUTES = extern struct {
    sid: ?*anyopaque,
    attributes: u32,
};

pub const SE_PRIVILEGE_ENABLED_BY_DEFAULT: u32 = 0x00000001;
pub const SE_PRIVILEGE_ENABLED: u32 = 0x00000002;
pub const SE_PRIVILEGE_REMOVED: u32 = 0x00000004;

pub const TokenUser: u32 = 1;
pub const TokenGroups: u32 = 2;
pub const TokenPrivileges: u32 = 3;
pub const TokenOwner: u32 = 4;
pub const TokenPrimaryGroup: u32 = 5;
pub const TokenType: u32 = 8;
pub const TokenImpersonationLevel: u32 = 9;
pub const TokenElevationType: u32 = 18;
pub const TokenElevation: u32 = 20;
pub const TokenIntegrityLevel: u32 = 25;
pub const TokenIsAppContainer: u32 = 29;

const PrivilegeEntry = struct {
    name: []const u8,
    low_part: u32,
};

const PRIVILEGE_TABLE = [_]PrivilegeEntry{
    .{ .name = "SeCreateTokenPrivilege", .low_part = 2 },
    .{ .name = "SeAssignPrimaryTokenPrivilege", .low_part = 3 },
    .{ .name = "SeLockMemoryPrivilege", .low_part = 4 },
    .{ .name = "SeIncreaseQuotaPrivilege", .low_part = 5 },
    .{ .name = "SeTcbPrivilege", .low_part = 7 },
    .{ .name = "SeSecurityPrivilege", .low_part = 8 },
    .{ .name = "SeTakeOwnershipPrivilege", .low_part = 9 },
    .{ .name = "SeLoadDriverPrivilege", .low_part = 10 },
    .{ .name = "SeSystemProfilePrivilege", .low_part = 11 },
    .{ .name = "SeSystemtimePrivilege", .low_part = 12 },
    .{ .name = "SeBackupPrivilege", .low_part = 17 },
    .{ .name = "SeRestorePrivilege", .low_part = 18 },
    .{ .name = "SeShutdownPrivilege", .low_part = 19 },
    .{ .name = "SeDebugPrivilege", .low_part = 20 },
    .{ .name = "SeAuditPrivilege", .low_part = 21 },
    .{ .name = "SeSystemEnvironmentPrivilege", .low_part = 22 },
    .{ .name = "SeChangeNotifyPrivilege", .low_part = 23 },
    .{ .name = "SeManageVolumePrivilege", .low_part = 28 },
    .{ .name = "SeImpersonatePrivilege", .low_part = 29 },
    .{ .name = "SeCreateGlobalPrivilege", .low_part = 30 },
    .{ .name = "SeCreateSymbolicLinkPrivilege", .low_part = 35 },
};

var g_luid_counter: std.atomic.Value(u32) = std.atomic.Value(u32).init(0x1000);

pub fn allocateLocallyUniqueId(out_luid: ?*LUID) bool {
    const out = out_luid orelse return false;
    const next = g_luid_counter.fetchAdd(1, .monotonic);
    out.low_part = next;
    out.high_part = 0;
    return true;
}

pub fn lookupPrivilegeValueAscii(name: []const u8, out_luid: ?*LUID) bool {
    const out = out_luid orelse return false;
    for (PRIVILEGE_TABLE) |entry| {
        if (utf16.eqlAsciiIgnoreCase(name, entry.name)) {
            out.low_part = entry.low_part;
            out.high_part = 0;
            return true;
        }
    }
    return false;
}

pub fn lookupPrivilegeValueA(_: ?[*:0]const u8, name: ?[*:0]const u8, out_luid: ?*LUID) bool {
    const n = name orelse return false;
    return lookupPrivilegeValueAscii(n[0..utf16.lenA(n)], out_luid);
}

pub fn lookupPrivilegeValueW(_: ?[*:0]const u16, name: ?[*:0]const u16, out_luid: ?*LUID) bool {
    const n = name orelse return false;
    var abuf: [128]u8 = @splat(0);
    const len = utf16.utf16ToAsciiBuf(n[0..utf16.lenW(n)], &abuf);
    return lookupPrivilegeValueAscii(abuf[0..len], out_luid);
}

fn findPrivilegeName(luid: LUID) ?[]const u8 {
    if (luid.high_part != 0) return null;
    for (PRIVILEGE_TABLE) |entry| {
        if (entry.low_part == luid.low_part) return entry.name;
    }
    return null;
}

pub fn lookupPrivilegeNameA(_: ?[*:0]const u8, luid: ?*const LUID, out_name: ?[*]u8, cch_name: ?*u32) bool {
    const l = luid orelse return false;
    const cch = cch_name orelse return false;
    const pname = findPrivilegeName(l.*) orelse return false;
    const needed: u32 = @intCast(pname.len + 1);
    if (out_name == null or cch.* < needed) {
        cch.* = needed;
        return false;
    }
    @memcpy(out_name.?[0..pname.len], pname);
    out_name.?[pname.len] = 0;
    cch.* = @intCast(pname.len);
    return true;
}

pub fn lookupPrivilegeNameW(_: ?[*:0]const u16, luid: ?*const LUID, out_name: ?[*]u16, cch_name: ?*u32) bool {
    const l = luid orelse return false;
    const cch = cch_name orelse return false;
    const pname = findPrivilegeName(l.*) orelse return false;
    const needed: u32 = @intCast(pname.len + 1);
    if (out_name == null or cch.* < needed) {
        cch.* = needed;
        return false;
    }
    _ = utf16.asciiToUtf16Buf(pname, out_name.?[0..needed]);
    cch.* = @intCast(pname.len);
    return true;
}

// --- Token Table ---

const MAX_TOKENS: usize = 64;
const TOKEN_HANDLE_BASE: HANDLE = 0x5400_0001;
const MAX_TOKEN_PRIVS: usize = 16;

// Default user SID: S-1-5-21-1000-2000-3000-1001
var g_default_user_sid: [28]u8 align(4) = blk: {
    var b: [28]u8 = @splat(0);
    b[0] = 1;
    b[1] = 5;
    b[7] = 5; // NT Authority
    std.mem.writeInt(u32, b[8..12], 21, .little);
    std.mem.writeInt(u32, b[12..16], 1000, .little);
    std.mem.writeInt(u32, b[16..20], 2000, .little);
    std.mem.writeInt(u32, b[20..24], 3000, .little);
    std.mem.writeInt(u32, b[24..28], 1001, .little);
    break :blk b;
};

var g_admin_sid: [16]u8 align(4) = blk: {
    var b: [16]u8 = @splat(0);
    b[0] = 1;
    b[1] = 2;
    b[7] = 5;
    std.mem.writeInt(u32, b[8..12], 32, .little);
    std.mem.writeInt(u32, b[12..16], 544, .little);
    break :blk b;
};

var g_users_sid: [16]u8 align(4) = blk: {
    var b: [16]u8 = @splat(0);
    b[0] = 1;
    b[1] = 2;
    b[7] = 5;
    std.mem.writeInt(u32, b[8..12], 32, .little);
    std.mem.writeInt(u32, b[12..16], 545, .little);
    break :blk b;
};

var g_auth_users_sid: [12]u8 align(4) = blk: {
    var b: [12]u8 = @splat(0);
    b[0] = 1;
    b[1] = 1;
    b[7] = 5;
    std.mem.writeInt(u32, b[8..12], 11, .little);
    break :blk b;
};

var g_everyone_sid: [12]u8 align(4) = blk: {
    var b: [12]u8 = @splat(0);
    b[0] = 1;
    b[1] = 1;
    b[7] = 1;
    std.mem.writeInt(u32, b[8..12], 0, .little);
    break :blk b;
};

var g_system_sid: [12]u8 align(4) = blk: {
    var b: [12]u8 = @splat(0);
    b[0] = 1;
    b[1] = 1;
    b[7] = 5;
    std.mem.writeInt(u32, b[8..12], 18, .little);
    break :blk b;
};

var g_high_integrity_sid: [12]u8 align(4) = blk: {
    var b: [12]u8 = @splat(0);
    b[0] = 1;
    b[1] = 1;
    b[7] = 16;
    std.mem.writeInt(u32, b[8..12], 0x3000, .little);
    break :blk b;
};

const TokenSlot = struct {
    in_use: bool = false,
    token_type: u32 = 1, // 1 = TokenPrimary, 2 = TokenImpersonation
    impersonation_level: u32 = 2, // SecurityImpersonation
    elevated: bool = true,
    priv_count: usize = 0,
    privs: [MAX_TOKEN_PRIVS]LUID_AND_ATTRIBUTES = @splat(.{
        .luid = .{ .low_part = 0, .high_part = 0 },
        .attributes = 0,
    }),
};

var g_token_lock: SpinLock = .{};
var g_tokens: [MAX_TOKENS]TokenSlot = @splat(.{});
var g_impersonating_token: HANDLE = 0;

fn initDefaultTokenSlot(slot: *TokenSlot, token_type: u32, imp_level: u32) void {
    slot.* = .{
        .in_use = true,
        .token_type = token_type,
        .impersonation_level = imp_level,
        .elevated = true,
        .priv_count = 6,
    };
    const defaults = [_]struct { low: u32, attr: u32 }{
        .{ .low = 23, .attr = SE_PRIVILEGE_ENABLED | SE_PRIVILEGE_ENABLED_BY_DEFAULT }, // SeChangeNotifyPrivilege
        .{ .low = 20, .attr = 0 }, // SeDebugPrivilege
        .{ .low = 17, .attr = 0 }, // SeBackupPrivilege
        .{ .low = 18, .attr = 0 }, // SeRestorePrivilege
        .{ .low = 19, .attr = 0 }, // SeShutdownPrivilege
        .{ .low = 29, .attr = SE_PRIVILEGE_ENABLED }, // SeImpersonatePrivilege
    };
    for (defaults, 0..) |d, i| {
        slot.privs[i] = .{ .luid = .{ .low_part = d.low, .high_part = 0 }, .attributes = d.attr };
    }
}

fn findTokenSlotLocked(h: HANDLE) ?*TokenSlot {
    if (h < TOKEN_HANDLE_BASE) return null;
    const idx = h - TOKEN_HANDLE_BASE;
    if (idx >= MAX_TOKENS) return null;
    if (!g_tokens[idx].in_use) return null;
    return &g_tokens[idx];
}

pub fn openProcessToken(proc_handle: HANDLE, _: u32, out_token: ?*HANDLE) bool {
    const out = out_token orelse return false;
    if (proc_handle == 0) return false;
    g_token_lock.lock();
    defer g_token_lock.unlock();
    for (&g_tokens, 0..) |*slot, i| {
        if (!slot.in_use) {
            initDefaultTokenSlot(slot, 1, 2);
            out.* = TOKEN_HANDLE_BASE + i;
            return true;
        }
    }
    return false;
}

pub fn openThreadToken(thread_handle: HANDLE, _: u32, _: BOOL, out_token: ?*HANDLE) bool {
    const out = out_token orelse return false;
    if (thread_handle == 0) return false;
    g_token_lock.lock();
    defer g_token_lock.unlock();
    for (&g_tokens, 0..) |*slot, i| {
        if (!slot.in_use) {
            initDefaultTokenSlot(slot, 2, 2);
            out.* = TOKEN_HANDLE_BASE + i;
            return true;
        }
    }
    return false;
}

pub fn duplicateTokenEx(
    existing: HANDLE,
    _: u32,
    _: ?*anyopaque,
    imp_level: u32,
    token_type: u32,
    out_token: ?*HANDLE,
) bool {
    const out = out_token orelse return false;
    g_token_lock.lock();
    defer g_token_lock.unlock();
    const src = findTokenSlotLocked(existing) orelse return false;
    for (&g_tokens, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = src.*;
            slot.in_use = true;
            slot.token_type = if (token_type != 0) token_type else src.token_type;
            slot.impersonation_level = imp_level;
            out.* = TOKEN_HANDLE_BASE + i;
            return true;
        }
    }
    return false;
}

pub fn closeTokenHandle(h: HANDLE) bool {
    g_token_lock.lock();
    defer g_token_lock.unlock();
    const slot = findTokenSlotLocked(h) orelse return false;
    slot.in_use = false;
    if (g_impersonating_token == h) g_impersonating_token = 0;
    return true;
}

pub fn impersonateLoggedOnUser(h: HANDLE) bool {
    g_token_lock.lock();
    defer g_token_lock.unlock();
    if (findTokenSlotLocked(h) == null) return false;
    g_impersonating_token = h;
    return true;
}

pub fn revertToSelf() bool {
    g_token_lock.lock();
    defer g_token_lock.unlock();
    g_impersonating_token = 0;
    return true;
}

pub fn adjustTokenPrivileges(
    token: HANDLE,
    disable_all: BOOL,
    new_state: ?*const TOKEN_PRIVILEGES,
    buf_len: u32,
    prev_state: ?*TOKEN_PRIVILEGES,
    ret_len: ?*u32,
) bool {
    g_token_lock.lock();
    defer g_token_lock.unlock();
    const slot = findTokenSlotLocked(token) orelse return false;

    if (prev_state != null and ret_len != null) {
        const needed: u32 = @intCast(4 + slot.priv_count * @sizeOf(LUID_AND_ATTRIBUTES));
        ret_len.?.* = needed;
        if (buf_len >= needed) {
            const p: [*]u8 = @ptrCast(prev_state.?);
            std.mem.writeInt(u32, p[0..4], @intCast(slot.priv_count), .little);
            const entries: [*]align(1) LUID_AND_ATTRIBUTES = @ptrCast(p + 4);
            for (0..slot.priv_count) |i| entries[i] = slot.privs[i];
        }
    }

    if (disable_all != 0) {
        for (0..slot.priv_count) |i| {
            slot.privs[i].attributes &= ~SE_PRIVILEGE_ENABLED;
        }
        return true;
    }

    const ns = new_state orelse return true;
    const raw: [*]const u8 = @ptrCast(ns);
    const count = std.mem.readInt(u32, raw[0..4], .little);
    const items: [*]align(1) const LUID_AND_ATTRIBUTES = @ptrCast(raw + 4);
    for (0..count) |i| {
        const req = items[i];
        var found = false;
        for (0..slot.priv_count) |j| {
            if (slot.privs[j].luid.low_part == req.luid.low_part and slot.privs[j].luid.high_part == req.luid.high_part) {
                if ((req.attributes & SE_PRIVILEGE_REMOVED) != 0) {
                    slot.privs[j].attributes = 0;
                } else if ((req.attributes & SE_PRIVILEGE_ENABLED) != 0) {
                    slot.privs[j].attributes |= SE_PRIVILEGE_ENABLED;
                } else {
                    slot.privs[j].attributes &= ~SE_PRIVILEGE_ENABLED;
                }
                found = true;
                break;
            }
        }
        if (!found and slot.priv_count < MAX_TOKEN_PRIVS) {
            slot.privs[slot.priv_count] = req;
            slot.priv_count += 1;
        }
    }
    return true;
}

pub fn getTokenInformation(
    token: HANDLE,
    info_class: u32,
    out_buf: ?[*]u8,
    buf_len: u32,
    ret_len: ?*u32,
) bool {
    const rl = ret_len orelse return false;
    g_token_lock.lock();
    defer g_token_lock.unlock();
    const slot = findTokenSlotLocked(token) orelse return false;

    switch (info_class) {
        TokenUser => {
            const needed: u32 = @intCast(@sizeOf(SID_AND_ATTRIBUTES) + g_default_user_sid.len);
            rl.* = needed;
            if (out_buf == null or buf_len < needed) return false;
            const dst = out_buf.?;
            const sid_off: usize = @sizeOf(SID_AND_ATTRIBUTES);
            @memcpy(dst[sid_off .. sid_off + g_default_user_sid.len], &g_default_user_sid);
            const entry: *align(1) SID_AND_ATTRIBUTES = @ptrCast(dst);
            entry.* = .{ .sid = @ptrFromInt(@intFromPtr(dst) + sid_off), .attributes = 0 };
            return true;
        },
        TokenOwner => {
            const needed: u32 = @intCast(@sizeOf(?*anyopaque) + g_admin_sid.len);
            rl.* = needed;
            if (out_buf == null or buf_len < needed) return false;
            const dst = out_buf.?;
            const sid_off: usize = @sizeOf(?*anyopaque);
            @memcpy(dst[sid_off .. sid_off + g_admin_sid.len], &g_admin_sid);
            const ptr_slot: *align(1) ?*anyopaque = @ptrCast(dst);
            ptr_slot.* = @ptrFromInt(@intFromPtr(dst) + sid_off);
            return true;
        },
        TokenPrimaryGroup => {
            const needed: u32 = @intCast(@sizeOf(?*anyopaque) + g_users_sid.len);
            rl.* = needed;
            if (out_buf == null or buf_len < needed) return false;
            const dst = out_buf.?;
            const sid_off: usize = @sizeOf(?*anyopaque);
            @memcpy(dst[sid_off .. sid_off + g_users_sid.len], &g_users_sid);
            const ptr_slot: *align(1) ?*anyopaque = @ptrCast(dst);
            ptr_slot.* = @ptrFromInt(@intFromPtr(dst) + sid_off);
            return true;
        },
        TokenGroups => {
            const group_sids = [_][]const u8{ &g_admin_sid, &g_users_sid, &g_auth_users_sid, &g_everyone_sid };
            const hdr_size: usize = @sizeOf(usize) + group_sids.len * @sizeOf(SID_AND_ATTRIBUTES);
            var total: usize = hdr_size;
            for (group_sids) |gs| total += gs.len;
            rl.* = @intCast(total);
            if (out_buf == null or buf_len < total) return false;
            const dst = out_buf.?;
            @memset(dst[0..hdr_size], 0);
            std.mem.writeInt(u32, dst[0..4], @intCast(group_sids.len), .little);
            const arr: [*]align(1) SID_AND_ATTRIBUTES = @ptrCast(dst + @sizeOf(usize));
            var off: usize = hdr_size;
            for (group_sids, 0..) |gs, i| {
                @memcpy(dst[off .. off + gs.len], gs);
                arr[i] = .{ .sid = @ptrFromInt(@intFromPtr(dst) + off), .attributes = 0x00000007 };
                off += gs.len;
            }
            return true;
        },
        TokenPrivileges => {
            const needed: u32 = @intCast(4 + slot.priv_count * @sizeOf(LUID_AND_ATTRIBUTES));
            rl.* = needed;
            if (out_buf == null or buf_len < needed) return false;
            const dst = out_buf.?;
            std.mem.writeInt(u32, dst[0..4], @intCast(slot.priv_count), .little);
            const arr: [*]align(1) LUID_AND_ATTRIBUTES = @ptrCast(dst + 4);
            for (0..slot.priv_count) |i| arr[i] = slot.privs[i];
            return true;
        },
        TokenType => {
            rl.* = 4;
            if (out_buf == null or buf_len < 4) return false;
            std.mem.writeInt(u32, out_buf.?[0..4], slot.token_type, .little);
            return true;
        },
        TokenImpersonationLevel => {
            rl.* = 4;
            if (out_buf == null or buf_len < 4) return false;
            std.mem.writeInt(u32, out_buf.?[0..4], slot.impersonation_level, .little);
            return true;
        },
        TokenElevationType => {
            rl.* = 4;
            if (out_buf == null or buf_len < 4) return false;
            std.mem.writeInt(u32, out_buf.?[0..4], if (slot.elevated) 2 else 1, .little);
            return true;
        },
        TokenElevation => {
            rl.* = 4;
            if (out_buf == null or buf_len < 4) return false;
            std.mem.writeInt(u32, out_buf.?[0..4], if (slot.elevated) 1 else 0, .little);
            return true;
        },
        TokenIntegrityLevel => {
            const needed: u32 = @intCast(@sizeOf(SID_AND_ATTRIBUTES) + g_high_integrity_sid.len);
            rl.* = needed;
            if (out_buf == null or buf_len < needed) return false;
            const dst = out_buf.?;
            const sid_off: usize = @sizeOf(SID_AND_ATTRIBUTES);
            @memcpy(dst[sid_off .. sid_off + g_high_integrity_sid.len], &g_high_integrity_sid);
            const entry: *align(1) SID_AND_ATTRIBUTES = @ptrCast(dst);
            entry.* = .{ .sid = @ptrFromInt(@intFromPtr(dst) + sid_off), .attributes = 0x00000060 };
            return true;
        },
        TokenIsAppContainer => {
            rl.* = 4;
            if (out_buf == null or buf_len < 4) return false;
            std.mem.writeInt(u32, out_buf.?[0..4], 0, .little);
            return true;
        },
        else => return false,
    }
}

pub fn checkTokenMembership(token: HANDLE, sid_to_check: ?*const anyopaque, out_member: ?*BOOL) bool {
    const out = out_member orelse return false;
    if (!isValidSid(sid_to_check)) return false;
    if (token != 0) {
        g_token_lock.lock();
        const valid = findTokenSlotLocked(token) != null;
        g_token_lock.unlock();
        if (!valid) return false;
    }
    const is_member = equalSid(sid_to_check, &g_default_user_sid) or
        equalSid(sid_to_check, &g_admin_sid) or
        equalSid(sid_to_check, &g_users_sid) or
        equalSid(sid_to_check, &g_auth_users_sid) or
        equalSid(sid_to_check, &g_everyone_sid);
    out.* = if (is_member) 1 else 0;
    return true;
}

// --- Accounts & UserName ---

const AccountRecord = struct {
    name: []const u8,
    domain: []const u8,
    sid_bytes: []const u8,
    sid_use: u32, // 1=User, 2=Group, 4=Alias, 5=WellKnownGroup
};

fn getAccountRecords() [6]AccountRecord {
    return .{
        .{ .name = "vodka", .domain = "VODKA", .sid_bytes = &g_default_user_sid, .sid_use = 1 },
        .{ .name = "Administrators", .domain = "BUILTIN", .sid_bytes = &g_admin_sid, .sid_use = 4 },
        .{ .name = "Users", .domain = "BUILTIN", .sid_bytes = &g_users_sid, .sid_use = 4 },
        .{ .name = "Everyone", .domain = "", .sid_bytes = &g_everyone_sid, .sid_use = 5 },
        .{ .name = "Authenticated Users", .domain = "NT AUTHORITY", .sid_bytes = &g_auth_users_sid, .sid_use = 5 },
        .{ .name = "SYSTEM", .domain = "NT AUTHORITY", .sid_bytes = &g_system_sid, .sid_use = 5 },
    };
}

pub fn getUserNameA(buf: ?[*]u8, cch: ?*u32) bool {
    const len_p = cch orelse return false;
    const uname = "vodka";
    const needed: u32 = uname.len + 1;
    if (buf == null or len_p.* < needed) {
        len_p.* = needed;
        return false;
    }
    @memcpy(buf.?[0..uname.len], uname);
    buf.?[uname.len] = 0;
    len_p.* = needed;
    return true;
}

pub fn getUserNameW(buf: ?[*]u16, cch: ?*u32) bool {
    const len_p = cch orelse return false;
    const uname = "vodka";
    const needed: u32 = uname.len + 1;
    if (buf == null or len_p.* < needed) {
        len_p.* = needed;
        return false;
    }
    _ = utf16.asciiToUtf16Buf(uname, buf.?[0..needed]);
    len_p.* = needed;
    return true;
}

fn findAccountByName(raw_name: []const u8) ?AccountRecord {
    // Strip optional DOMAIN\ prefix
    const name = if (std.mem.lastIndexOfScalar(u8, raw_name, '\\')) |idx| raw_name[idx + 1 ..] else raw_name;
    for (getAccountRecords()) |rec| {
        if (utf16.eqlAsciiIgnoreCase(name, rec.name)) return rec;
    }
    return null;
}

fn findAccountBySid(psid: ?*const anyopaque) ?AccountRecord {
    if (!isValidSid(psid)) return null;
    for (getAccountRecords()) |rec| {
        if (equalSid(psid, rec.sid_bytes.ptr)) return rec;
    }
    return null;
}

pub fn lookupAccountNameA(
    _: ?[*:0]const u8,
    acct_name: ?[*:0]const u8,
    out_sid: ?[*]u8,
    cb_sid: ?*u32,
    out_dom: ?[*]u8,
    cch_dom: ?*u32,
    out_use: ?*u32,
) bool {
    const name_p = acct_name orelse return false;
    const cb = cb_sid orelse return false;
    const cd = cch_dom orelse return false;
    const rec = findAccountByName(name_p[0..utf16.lenA(name_p)]) orelse return false;
    const sid_needed: u32 = @intCast(rec.sid_bytes.len);
    const dom_needed: u32 = @intCast(rec.domain.len + 1);
    if (out_sid == null or out_dom == null or cb.* < sid_needed or cd.* < dom_needed) {
        cb.* = sid_needed;
        cd.* = dom_needed;
        return false;
    }
    @memcpy(out_sid.?[0..rec.sid_bytes.len], rec.sid_bytes);
    cb.* = sid_needed;
    @memcpy(out_dom.?[0..rec.domain.len], rec.domain);
    out_dom.?[rec.domain.len] = 0;
    cd.* = @intCast(rec.domain.len);
    if (out_use) |u| u.* = rec.sid_use;
    return true;
}

pub fn lookupAccountNameW(
    _: ?[*:0]const u16,
    acct_name: ?[*:0]const u16,
    out_sid: ?[*]u8,
    cb_sid: ?*u32,
    out_dom: ?[*]u16,
    cch_dom: ?*u32,
    out_use: ?*u32,
) bool {
    const name_p = acct_name orelse return false;
    const cb = cb_sid orelse return false;
    const cd = cch_dom orelse return false;
    var abuf: [128]u8 = @splat(0);
    const an = utf16.utf16ToAsciiBuf(name_p[0..utf16.lenW(name_p)], &abuf);
    const rec = findAccountByName(abuf[0..an]) orelse return false;
    const sid_needed: u32 = @intCast(rec.sid_bytes.len);
    const dom_needed: u32 = @intCast(rec.domain.len + 1);
    if (out_sid == null or out_dom == null or cb.* < sid_needed or cd.* < dom_needed) {
        cb.* = sid_needed;
        cd.* = dom_needed;
        return false;
    }
    @memcpy(out_sid.?[0..rec.sid_bytes.len], rec.sid_bytes);
    cb.* = sid_needed;
    _ = utf16.asciiToUtf16Buf(rec.domain, out_dom.?[0..dom_needed]);
    cd.* = @intCast(rec.domain.len);
    if (out_use) |u| u.* = rec.sid_use;
    return true;
}

pub fn lookupAccountSidA(
    _: ?[*:0]const u8,
    psid: ?*const anyopaque,
    out_name: ?[*]u8,
    cch_name: ?*u32,
    out_dom: ?[*]u8,
    cch_dom: ?*u32,
    out_use: ?*u32,
) bool {
    const cn = cch_name orelse return false;
    const cd = cch_dom orelse return false;
    const rec = findAccountBySid(psid) orelse return false;
    const name_needed: u32 = @intCast(rec.name.len + 1);
    const dom_needed: u32 = @intCast(rec.domain.len + 1);
    if (out_name == null or out_dom == null or cn.* < name_needed or cd.* < dom_needed) {
        cn.* = name_needed;
        cd.* = dom_needed;
        return false;
    }
    @memcpy(out_name.?[0..rec.name.len], rec.name);
    out_name.?[rec.name.len] = 0;
    cn.* = @intCast(rec.name.len);
    @memcpy(out_dom.?[0..rec.domain.len], rec.domain);
    out_dom.?[rec.domain.len] = 0;
    cd.* = @intCast(rec.domain.len);
    if (out_use) |u| u.* = rec.sid_use;
    return true;
}

pub fn lookupAccountSidW(
    _: ?[*:0]const u16,
    psid: ?*const anyopaque,
    out_name: ?[*]u16,
    cch_name: ?*u32,
    out_dom: ?[*]u16,
    cch_dom: ?*u32,
    out_use: ?*u32,
) bool {
    const cn = cch_name orelse return false;
    const cd = cch_dom orelse return false;
    const rec = findAccountBySid(psid) orelse return false;
    const name_needed: u32 = @intCast(rec.name.len + 1);
    const dom_needed: u32 = @intCast(rec.domain.len + 1);
    if (out_name == null or out_dom == null or cn.* < name_needed or cd.* < dom_needed) {
        cn.* = name_needed;
        cd.* = dom_needed;
        return false;
    }
    _ = utf16.asciiToUtf16Buf(rec.name, out_name.?[0..name_needed]);
    cn.* = @intCast(rec.name.len);
    _ = utf16.asciiToUtf16Buf(rec.domain, out_dom.?[0..dom_needed]);
    cd.* = @intCast(rec.domain.len);
    if (out_use) |u| u.* = rec.sid_use;
    return true;
}

// ============================================================================
// 3. Hierarchical In-Memory Registry Store
// ============================================================================

pub const HKEY_CLASSES_ROOT: HKEY = 0x80000000;
pub const HKEY_CURRENT_USER: HKEY = 0x80000001;
pub const HKEY_LOCAL_MACHINE: HKEY = 0x80000002;
pub const HKEY_USERS: HKEY = 0x80000003;
pub const HKEY_CURRENT_CONFIG: HKEY = 0x80000005;

pub const REG_NONE: DWORD = 0;
pub const REG_SZ: DWORD = 1;
pub const REG_EXPAND_SZ: DWORD = 2;
pub const REG_BINARY: DWORD = 3;
pub const REG_DWORD: DWORD = 4;
pub const REG_MULTI_SZ: DWORD = 7;
pub const REG_QWORD: DWORD = 11;

pub const REG_CREATED_NEW_KEY: DWORD = 1;
pub const REG_OPENED_EXISTING_KEY: DWORD = 2;

pub const RRF_RT_REG_NONE: DWORD = 0x00000001;
pub const RRF_RT_REG_SZ: DWORD = 0x00000002;
pub const RRF_RT_REG_EXPAND_SZ: DWORD = 0x00000004;
pub const RRF_RT_REG_BINARY: DWORD = 0x00000008;
pub const RRF_RT_REG_DWORD: DWORD = 0x00000010;
pub const RRF_RT_REG_MULTI_SZ: DWORD = 0x00000020;
pub const RRF_RT_REG_QWORD: DWORD = 0x00000040;
pub const RRF_RT_ANY: DWORD = 0x0000FFFF;

const MAX_REG_KEYS: usize = 256;
const MAX_REG_VALUES: usize = 512;
const MAX_REG_HANDLES: usize = 128;
const REG_HANDLE_BASE: HKEY = 0x5200_0001;
const NO_PARENT: u16 = 0xFFFF;

const RegKeyNode = struct {
    used: bool = false,
    parent: u16 = NO_PARENT,
    name_len: u8 = 0,
    name: [96]u8 = @splat(0),
    class_len: u8 = 0,
    class_name: [32]u8 = @splat(0),
};

const RegValueNode = struct {
    used: bool = false,
    key_idx: u16 = 0,
    name_len: u8 = 0,
    name: [64]u8 = @splat(0),
    val_type: DWORD = REG_NONE,
    data_len: u16 = 0,
    data: [256]u8 = @splat(0),
};

const RegHandleSlot = struct {
    in_use: bool = false,
    key_idx: u16 = 0,
    sam: DWORD = 0,
};

var g_reg_lock: SpinLock = .{};
var g_reg_initialized: bool = false;
var g_reg_keys: [MAX_REG_KEYS]RegKeyNode = @splat(.{});
var g_reg_values: [MAX_REG_VALUES]RegValueNode = @splat(.{});
var g_reg_handles: [MAX_REG_HANDLES]RegHandleSlot = @splat(.{});

fn seedKeyPathLocked(root_idx: u16, path: []const u8) ?u16 {
    var cur = root_idx;
    var it = std.mem.splitScalar(u8, path, '\\');
    while (it.next()) |seg| {
        if (seg.len == 0) continue;
        if (findChildKeyLocked(cur, seg)) |child| {
            cur = child;
        } else {
            cur = allocKeyNodeLocked(cur, seg, "") orelse return null;
        }
    }
    return cur;
}

fn seedStringValueLocked(key_idx: u16, name: []const u8, val_type: DWORD, text: []const u8) void {
    _ = setValueBytesLocked(key_idx, name, val_type, text, false);
}

fn seedDwordValueLocked(key_idx: u16, name: []const u8, value: u32) void {
    var b: [4]u8 = undefined;
    std.mem.writeInt(u32, &b, value, .little);
    _ = setValueBytesLocked(key_idx, name, REG_DWORD, &b, false);
}

fn ensureRegInitLocked() void {
    if (g_reg_initialized) return;
    g_reg_initialized = true;

    // Predefined hive roots at indices 0..4
    const roots = [_][]const u8{
        "HKEY_CLASSES_ROOT",
        "HKEY_CURRENT_USER",
        "HKEY_LOCAL_MACHINE",
        "HKEY_USERS",
        "HKEY_CURRENT_CONFIG",
    };
    for (roots, 0..) |rname, i| {
        g_reg_keys[i].used = true;
        g_reg_keys[i].parent = NO_PARENT;
        const n: usize = @min(rname.len, g_reg_keys[i].name.len);
        @memcpy(g_reg_keys[i].name[0..n], rname[0..n]);
        g_reg_keys[i].name_len = @intCast(n);
    }

    // Seed standard Windows NT CurrentVersion keys
    if (seedKeyPathLocked(2, "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion")) |cv| {
        seedStringValueLocked(cv, "ProductName", REG_SZ, "Windows 10");
        seedStringValueLocked(cv, "CurrentBuild", REG_SZ, "19045");
        seedStringValueLocked(cv, "CurrentBuildNumber", REG_SZ, "19045");
        seedStringValueLocked(cv, "CurrentVersion", REG_SZ, "6.3");
        seedDwordValueLocked(cv, "CurrentMajorVersionNumber", 10);
        seedDwordValueLocked(cv, "CurrentMinorVersionNumber", 0);
        seedStringValueLocked(cv, "SystemRoot", REG_SZ, "C:\\Windows");
        seedStringValueLocked(cv, "EditionID", REG_SZ, "Professional");
    }

    // Seed Session Manager Environment
    if (seedKeyPathLocked(2, "SYSTEM\\CurrentControlSet\\Control\\Session Manager\\Environment")) |env| {
        seedStringValueLocked(env, "OS", REG_SZ, "Windows_NT");
        seedStringValueLocked(env, "PROCESSOR_ARCHITECTURE", REG_SZ, "AMD64");
        seedStringValueLocked(env, "Path", REG_EXPAND_SZ, "C:\\Windows\\system32;C:\\Windows");
        seedStringValueLocked(env, "TEMP", REG_EXPAND_SZ, "C:\\Windows\\Temp");
    }

    _ = seedKeyPathLocked(2, "SOFTWARE\\Classes");
    _ = seedKeyPathLocked(1, "Software\\Microsoft\\Windows\\CurrentVersion");
    _ = seedKeyPathLocked(1, "Environment");
}

fn resolveRootKeyLocked(hkey: HKEY) ?u16 {
    return switch (hkey) {
        HKEY_CLASSES_ROOT => 0,
        HKEY_CURRENT_USER => 1,
        HKEY_LOCAL_MACHINE => 2,
        HKEY_USERS => 3,
        HKEY_CURRENT_CONFIG => 4,
        else => blk: {
            if (hkey < REG_HANDLE_BASE) break :blk null;
            const idx = hkey - REG_HANDLE_BASE;
            if (idx >= MAX_REG_HANDLES or !g_reg_handles[idx].in_use) break :blk null;
            const kidx = g_reg_handles[idx].key_idx;
            if (kidx >= MAX_REG_KEYS or !g_reg_keys[kidx].used) break :blk null;
            break :blk kidx;
        },
    };
}

fn findChildKeyLocked(parent: u16, seg: []const u8) ?u16 {
    for (&g_reg_keys, 0..) |*k, i| {
        if (k.used and k.parent == parent and utf16.eqlAsciiIgnoreCase(k.name[0..k.name_len], seg)) {
            return @intCast(i);
        }
    }
    return null;
}

fn allocKeyNodeLocked(parent: u16, seg: []const u8, cls: []const u8) ?u16 {
    var i: usize = 5;
    while (i < MAX_REG_KEYS) : (i += 1) {
        if (!g_reg_keys[i].used) {
            g_reg_keys[i] = .{};
            g_reg_keys[i].used = true;
            g_reg_keys[i].parent = parent;
            const n: usize = @min(seg.len, g_reg_keys[i].name.len);
            @memcpy(g_reg_keys[i].name[0..n], seg[0..n]);
            g_reg_keys[i].name_len = @intCast(n);
            const cn: usize = @min(cls.len, g_reg_keys[i].class_name.len);
            @memcpy(g_reg_keys[i].class_name[0..cn], cls[0..cn]);
            g_reg_keys[i].class_len = @intCast(cn);
            return @intCast(i);
        }
    }
    return null;
}

fn allocRegHandleLocked(key_idx: u16, sam: DWORD) ?HKEY {
    for (&g_reg_handles, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.in_use = true;
            slot.key_idx = key_idx;
            slot.sam = sam;
            return REG_HANDLE_BASE + i;
        }
    }
    return null;
}

fn setValueBytesLocked(key_idx: u16, name: []const u8, val_type: DWORD, raw: []const u8, is_wide: bool) LONG {
    // Convert string types to canonical UTF-8/ASCII internally (without trailing NUL) for seamless A/W interop.
    var conv_buf: [256]u8 = @splat(0);
    var store_slice: []const u8 = raw;

    if (val_type == REG_SZ or val_type == REG_EXPAND_SZ) {
        if (is_wide) {
            const wcount: usize = raw.len / 2;
            var out_len: usize = 0;
            var i: usize = 0;
            while (i < wcount and out_len < conv_buf.len) : (i += 1) {
                const ch = std.mem.readInt(u16, raw[i * 2 ..][0..2], .little);
                if (ch == 0) break;
                conv_buf[out_len] = if (ch < 0x80) @truncate(ch) else '?';
                out_len += 1;
            }
            store_slice = conv_buf[0..out_len];
        } else {
            var slen = raw.len;
            while (slen > 0 and raw[slen - 1] == 0) slen -= 1;
            const n: usize = @min(slen, conv_buf.len);
            @memcpy(conv_buf[0..n], raw[0..n]);
            store_slice = conv_buf[0..n];
        }
    } else if (val_type == REG_MULTI_SZ) {
        if (is_wide) {
            const wcount: usize = raw.len / 2;
            const n: usize = @min(wcount, conv_buf.len);
            for (0..n) |i| {
                const ch = std.mem.readInt(u16, raw[i * 2 ..][0..2], .little);
                conv_buf[i] = if (ch < 0x80) @truncate(ch) else '?';
            }
            store_slice = conv_buf[0..n];
        } else {
            const n: usize = @min(raw.len, conv_buf.len);
            @memcpy(conv_buf[0..n], raw[0..n]);
            store_slice = conv_buf[0..n];
        }
    } else {
        if (raw.len > 256) return ERROR_OUTOFMEMORY;
    }

    // Update existing value if present
    for (&g_reg_values) |*v| {
        if (v.used and v.key_idx == key_idx and utf16.eqlAsciiIgnoreCase(v.name[0..v.name_len], name)) {
            v.val_type = val_type;
            const n: usize = @min(store_slice.len, v.data.len);
            @memcpy(v.data[0..n], store_slice[0..n]);
            v.data_len = @intCast(n);
            return ERROR_SUCCESS;
        }
    }

    // Allocate new value slot
    for (&g_reg_values) |*v| {
        if (!v.used) {
            v.* = .{};
            v.used = true;
            v.key_idx = key_idx;
            const nn: usize = @min(name.len, v.name.len);
            @memcpy(v.name[0..nn], name[0..nn]);
            v.name_len = @intCast(nn);
            v.val_type = val_type;
            const dn: usize = @min(store_slice.len, v.data.len);
            @memcpy(v.data[0..dn], store_slice[0..dn]);
            v.data_len = @intCast(dn);
            return ERROR_SUCCESS;
        }
    }
    return ERROR_NOT_ENOUGH_MEMORY;
}

fn readValueToCallerLocked(v: *const RegValueNode, is_wide: bool, out_data: ?[*]u8, cb_data: ?*DWORD) LONG {
    if (v.val_type == REG_SZ or v.val_type == REG_EXPAND_SZ) {
        const needed: u32 = if (is_wide) @intCast((@as(usize, v.data_len) + 1) * 2) else @intCast(@as(usize, v.data_len) + 1);
        if (out_data == null) {
            if (cb_data) |cb| cb.* = needed;
            return ERROR_SUCCESS;
        }
        const cb = cb_data orelse return ERROR_INVALID_PARAMETER;
        if (cb.* < needed) {
            cb.* = needed;
            return ERROR_MORE_DATA;
        }
        const dst = out_data.?;
        if (is_wide) {
            for (0..v.data_len) |i| {
                std.mem.writeInt(u16, dst[i * 2 ..][0..2], v.data[i], .little);
            }
            std.mem.writeInt(u16, dst[@as(usize, v.data_len) * 2 ..][0..2], 0, .little);
        } else {
            @memcpy(dst[0..v.data_len], v.data[0..v.data_len]);
            dst[v.data_len] = 0;
        }
        cb.* = needed;
        return ERROR_SUCCESS;
    } else if (v.val_type == REG_MULTI_SZ) {
        const needed: u32 = if (is_wide) @intCast(@as(usize, v.data_len) * 2) else @intCast(v.data_len);
        if (out_data == null) {
            if (cb_data) |cb| cb.* = needed;
            return ERROR_SUCCESS;
        }
        const cb = cb_data orelse return ERROR_INVALID_PARAMETER;
        if (cb.* < needed) {
            cb.* = needed;
            return ERROR_MORE_DATA;
        }
        const dst = out_data.?;
        if (is_wide) {
            for (0..v.data_len) |i| {
                std.mem.writeInt(u16, dst[i * 2 ..][0..2], v.data[i], .little);
            }
        } else {
            @memcpy(dst[0..v.data_len], v.data[0..v.data_len]);
        }
        cb.* = needed;
        return ERROR_SUCCESS;
    } else {
        const needed: u32 = v.data_len;
        if (out_data == null) {
            if (cb_data) |cb| cb.* = needed;
            return ERROR_SUCCESS;
        }
        const cb = cb_data orelse return ERROR_INVALID_PARAMETER;
        if (cb.* < needed) {
            cb.* = needed;
            return ERROR_MORE_DATA;
        }
        @memcpy(out_data.?[0..v.data_len], v.data[0..v.data_len]);
        cb.* = needed;
        return ERROR_SUCCESS;
    }
}

pub fn regCreateKeyExAscii(
    hkey: HKEY,
    subkey: []const u8,
    class_str: []const u8,
    sam: DWORD,
    out_result: ?*HKEY,
    out_disp: ?*DWORD,
) LONG {
    const res = out_result orelse return ERROR_INVALID_PARAMETER;
    g_reg_lock.lock();
    defer g_reg_lock.unlock();
    ensureRegInitLocked();

    var cur = resolveRootKeyLocked(hkey) orelse return ERROR_INVALID_HANDLE;
    var created = false;
    var it = std.mem.splitScalar(u8, subkey, '\\');
    while (it.next()) |seg| {
        if (seg.len == 0) continue;
        if (findChildKeyLocked(cur, seg)) |child| {
            cur = child;
        } else {
            cur = allocKeyNodeLocked(cur, seg, class_str) orelse return ERROR_NOT_ENOUGH_MEMORY;
            created = true;
        }
    }

    const handle = allocRegHandleLocked(cur, sam) orelse return ERROR_NOT_ENOUGH_MEMORY;
    res.* = handle;
    if (out_disp) |d| d.* = if (created) REG_CREATED_NEW_KEY else REG_OPENED_EXISTING_KEY;
    return ERROR_SUCCESS;
}

pub fn regOpenKeyExAscii(hkey: HKEY, subkey: []const u8, sam: DWORD, out_result: ?*HKEY) LONG {
    const res = out_result orelse return ERROR_INVALID_PARAMETER;
    g_reg_lock.lock();
    defer g_reg_lock.unlock();
    ensureRegInitLocked();

    var cur = resolveRootKeyLocked(hkey) orelse return ERROR_INVALID_HANDLE;
    var it = std.mem.splitScalar(u8, subkey, '\\');
    while (it.next()) |seg| {
        if (seg.len == 0) continue;
        cur = findChildKeyLocked(cur, seg) orelse return ERROR_FILE_NOT_FOUND;
    }

    const handle = allocRegHandleLocked(cur, sam) orelse return ERROR_NOT_ENOUGH_MEMORY;
    res.* = handle;
    return ERROR_SUCCESS;
}

pub fn regSetValueExAscii(hkey: HKEY, name: []const u8, val_type: DWORD, data: ?[*]const u8, cb_data: DWORD, is_wide: bool) LONG {
    g_reg_lock.lock();
    defer g_reg_lock.unlock();
    ensureRegInitLocked();
    const kidx = resolveRootKeyLocked(hkey) orelse return ERROR_INVALID_HANDLE;
    const slice: []const u8 = if (data) |p| p[0..cb_data] else &.{};
    return setValueBytesLocked(kidx, name, val_type, slice, is_wide);
}

pub fn regQueryValueExAscii(
    hkey: HKEY,
    name: []const u8,
    out_type: ?*DWORD,
    out_data: ?[*]u8,
    cb_data: ?*DWORD,
    is_wide: bool,
) LONG {
    g_reg_lock.lock();
    defer g_reg_lock.unlock();
    ensureRegInitLocked();
    const kidx = resolveRootKeyLocked(hkey) orelse return ERROR_INVALID_HANDLE;

    for (&g_reg_values) |*v| {
        if (v.used and v.key_idx == kidx and utf16.eqlAsciiIgnoreCase(v.name[0..v.name_len], name)) {
            if (out_type) |t| t.* = v.val_type;
            return readValueToCallerLocked(v, is_wide, out_data, cb_data);
        }
    }
    return ERROR_FILE_NOT_FOUND;
}

fn typeAllowedByFlags(val_type: DWORD, flags: DWORD) bool {
    const mask = flags & 0xFFFF;
    if (mask == 0 or mask == RRF_RT_ANY) return true;
    return switch (val_type) {
        REG_NONE => (mask & RRF_RT_REG_NONE) != 0,
        REG_SZ => (mask & RRF_RT_REG_SZ) != 0,
        REG_EXPAND_SZ => (mask & (RRF_RT_REG_EXPAND_SZ | RRF_RT_REG_SZ)) != 0,
        REG_BINARY => (mask & RRF_RT_REG_BINARY) != 0,
        REG_DWORD => (mask & RRF_RT_REG_DWORD) != 0,
        REG_MULTI_SZ => (mask & RRF_RT_REG_MULTI_SZ) != 0,
        REG_QWORD => (mask & RRF_RT_REG_QWORD) != 0,
        else => false,
    };
}

pub fn regGetValueAscii(
    hkey: HKEY,
    subkey: []const u8,
    val_name: []const u8,
    flags: DWORD,
    out_type: ?*DWORD,
    out_data: ?[*]u8,
    cb_data: ?*DWORD,
    is_wide: bool,
) LONG {
    g_reg_lock.lock();
    defer g_reg_lock.unlock();
    ensureRegInitLocked();
    var kidx = resolveRootKeyLocked(hkey) orelse return ERROR_INVALID_HANDLE;
    if (subkey.len > 0) {
        var it = std.mem.splitScalar(u8, subkey, '\\');
        while (it.next()) |seg| {
            if (seg.len == 0) continue;
            kidx = findChildKeyLocked(kidx, seg) orelse return ERROR_FILE_NOT_FOUND;
        }
    }
    for (&g_reg_values) |*v| {
        if (v.used and v.key_idx == kidx and utf16.eqlAsciiIgnoreCase(v.name[0..v.name_len], val_name)) {
            if (!typeAllowedByFlags(v.val_type, flags)) return ERROR_UNSUPPORTED_TYPE;
            if (out_type) |t| t.* = v.val_type;
            return readValueToCallerLocked(v, is_wide, out_data, cb_data);
        }
    }
    return ERROR_FILE_NOT_FOUND;
}

pub fn regEnumKeyExAscii(
    hkey: HKEY,
    index: DWORD,
    out_name_a: ?[*]u8,
    out_name_w: ?[*]u16,
    cch_name: ?*DWORD,
    is_wide: bool,
) LONG {
    const cch = cch_name orelse return ERROR_INVALID_PARAMETER;
    g_reg_lock.lock();
    defer g_reg_lock.unlock();
    ensureRegInitLocked();
    const kidx = resolveRootKeyLocked(hkey) orelse return ERROR_INVALID_HANDLE;

    var seen: DWORD = 0;
    for (&g_reg_keys) |*k| {
        if (k.used and k.parent == kidx) {
            if (seen == index) {
                const needed: DWORD = @as(DWORD, k.name_len) + 1;
                if (cch.* < needed) {
                    cch.* = k.name_len;
                    return ERROR_MORE_DATA;
                }
                if (is_wide) {
                    const w = out_name_w orelse return ERROR_INVALID_PARAMETER;
                    _ = utf16.asciiToUtf16Buf(k.name[0..k.name_len], w[0..needed]);
                } else {
                    const a = out_name_a orelse return ERROR_INVALID_PARAMETER;
                    @memcpy(a[0..k.name_len], k.name[0..k.name_len]);
                    a[k.name_len] = 0;
                }
                cch.* = k.name_len;
                return ERROR_SUCCESS;
            }
            seen += 1;
        }
    }
    return ERROR_NO_MORE_ITEMS;
}

pub fn regEnumValueAscii(
    hkey: HKEY,
    index: DWORD,
    out_name_a: ?[*]u8,
    out_name_w: ?[*]u16,
    cch_name: ?*DWORD,
    out_type: ?*DWORD,
    out_data: ?[*]u8,
    cb_data: ?*DWORD,
    is_wide: bool,
) LONG {
    const cch = cch_name orelse return ERROR_INVALID_PARAMETER;
    g_reg_lock.lock();
    defer g_reg_lock.unlock();
    ensureRegInitLocked();
    const kidx = resolveRootKeyLocked(hkey) orelse return ERROR_INVALID_HANDLE;

    var seen: DWORD = 0;
    for (&g_reg_values) |*v| {
        if (v.used and v.key_idx == kidx) {
            if (seen == index) {
                const name_needed: DWORD = @as(DWORD, v.name_len) + 1;
                if (cch.* < name_needed) {
                    cch.* = v.name_len;
                    return ERROR_MORE_DATA;
                }
                if (is_wide) {
                    const w = out_name_w orelse return ERROR_INVALID_PARAMETER;
                    _ = utf16.asciiToUtf16Buf(v.name[0..v.name_len], w[0..name_needed]);
                } else {
                    const a = out_name_a orelse return ERROR_INVALID_PARAMETER;
                    @memcpy(a[0..v.name_len], v.name[0..v.name_len]);
                    a[v.name_len] = 0;
                }
                cch.* = v.name_len;
                if (out_type) |t| t.* = v.val_type;
                if (out_data != null or cb_data != null) {
                    return readValueToCallerLocked(v, is_wide, out_data, cb_data);
                }
                return ERROR_SUCCESS;
            }
            seen += 1;
        }
    }
    return ERROR_NO_MORE_ITEMS;
}

pub fn regQueryInfoKey(
    hkey: HKEY,
    out_subkeys: ?*DWORD,
    out_max_subkey_len: ?*DWORD,
    out_max_class_len: ?*DWORD,
    out_values: ?*DWORD,
    out_max_val_name_len: ?*DWORD,
    out_max_val_len: ?*DWORD,
    is_wide: bool,
) LONG {
    g_reg_lock.lock();
    defer g_reg_lock.unlock();
    ensureRegInitLocked();
    const kidx = resolveRootKeyLocked(hkey) orelse return ERROR_INVALID_HANDLE;

    var subkeys: DWORD = 0;
    var max_sub: DWORD = 0;
    var max_cls: DWORD = 0;
    for (&g_reg_keys) |*k| {
        if (k.used and k.parent == kidx) {
            subkeys += 1;
            max_sub = @max(max_sub, k.name_len);
            max_cls = @max(max_cls, k.class_len);
        }
    }

    var values: DWORD = 0;
    var max_vname: DWORD = 0;
    var max_vdata: DWORD = 0;
    for (&g_reg_values) |*v| {
        if (v.used and v.key_idx == kidx) {
            values += 1;
            max_vname = @max(max_vname, v.name_len);
            const dlen: DWORD = if ((v.val_type == REG_SZ or v.val_type == REG_EXPAND_SZ) and is_wide)
                (@as(DWORD, v.data_len) + 1) * 2
            else if (v.val_type == REG_SZ or v.val_type == REG_EXPAND_SZ)
                @as(DWORD, v.data_len) + 1
            else
                v.data_len;
            max_vdata = @max(max_vdata, dlen);
        }
    }

    if (out_subkeys) |p| p.* = subkeys;
    if (out_max_subkey_len) |p| p.* = max_sub;
    if (out_max_class_len) |p| p.* = max_cls;
    if (out_values) |p| p.* = values;
    if (out_max_val_name_len) |p| p.* = max_vname;
    if (out_max_val_len) |p| p.* = max_vdata;
    return ERROR_SUCCESS;
}

pub fn regDeleteKeyAscii(hkey: HKEY, subkey: []const u8) LONG {
    g_reg_lock.lock();
    defer g_reg_lock.unlock();
    ensureRegInitLocked();
    var target = resolveRootKeyLocked(hkey) orelse return ERROR_INVALID_HANDLE;
    if (subkey.len == 0) return ERROR_INVALID_PARAMETER;
    var it = std.mem.splitScalar(u8, subkey, '\\');
    while (it.next()) |seg| {
        if (seg.len == 0) continue;
        target = findChildKeyLocked(target, seg) orelse return ERROR_FILE_NOT_FOUND;
    }
    if (target < 5) return ERROR_ACCESS_DENIED;
    for (&g_reg_keys) |*k| {
        if (k.used and k.parent == target) return ERROR_ACCESS_DENIED;
    }
    for (&g_reg_values) |*v| {
        if (v.used and v.key_idx == target) v.used = false;
    }
    g_reg_keys[target].used = false;
    return ERROR_SUCCESS;
}

pub fn regDeleteValueAscii(hkey: HKEY, name: []const u8) LONG {
    g_reg_lock.lock();
    defer g_reg_lock.unlock();
    ensureRegInitLocked();
    const kidx = resolveRootKeyLocked(hkey) orelse return ERROR_INVALID_HANDLE;
    for (&g_reg_values) |*v| {
        if (v.used and v.key_idx == kidx and utf16.eqlAsciiIgnoreCase(v.name[0..v.name_len], name)) {
            v.used = false;
            return ERROR_SUCCESS;
        }
    }
    return ERROR_FILE_NOT_FOUND;
}

pub fn regFlushKey(hkey: HKEY) LONG {
    g_reg_lock.lock();
    defer g_reg_lock.unlock();
    ensureRegInitLocked();
    if (resolveRootKeyLocked(hkey) == null) return ERROR_INVALID_HANDLE;
    return ERROR_SUCCESS;
}

pub fn regCloseKey(hkey: HKEY) LONG {
    if (hkey == 0) return ERROR_INVALID_HANDLE;
    if (hkey >= HKEY_CLASSES_ROOT and hkey <= 0x80000007) return ERROR_SUCCESS;
    g_reg_lock.lock();
    defer g_reg_lock.unlock();
    if (hkey >= REG_HANDLE_BASE) {
        const idx = hkey - REG_HANDLE_BASE;
        if (idx < MAX_REG_HANDLES and g_reg_handles[idx].in_use) {
            g_reg_handles[idx].in_use = false;
            return ERROR_SUCCESS;
        }
    }
    return ERROR_INVALID_HANDLE;
}

// ============================================================================
// 4. Service Control Manager (SCM) State Machine
// ============================================================================

pub const SERVICE_STOPPED: DWORD = 1;
pub const SERVICE_START_PENDING: DWORD = 2;
pub const SERVICE_STOP_PENDING: DWORD = 3;
pub const SERVICE_RUNNING: DWORD = 4;
pub const SERVICE_CONTINUE_PENDING: DWORD = 5;
pub const SERVICE_PAUSE_PENDING: DWORD = 6;
pub const SERVICE_PAUSED: DWORD = 7;

pub const SERVICE_CONTROL_STOP: DWORD = 1;
pub const SERVICE_CONTROL_PAUSE: DWORD = 2;
pub const SERVICE_CONTROL_CONTINUE: DWORD = 3;
pub const SERVICE_CONTROL_INTERROGATE: DWORD = 4;
pub const SERVICE_CONTROL_SHUTDOWN: DWORD = 5;

pub const SERVICE_WIN32_OWN_PROCESS: DWORD = 0x00000010;
pub const SERVICE_WIN32_SHARE_PROCESS: DWORD = 0x00000020;
pub const SERVICE_WIN32: DWORD = SERVICE_WIN32_OWN_PROCESS | SERVICE_WIN32_SHARE_PROCESS;
pub const SERVICE_AUTO_START: DWORD = 2;
pub const SERVICE_DEMAND_START: DWORD = 3;
pub const SERVICE_ERROR_NORMAL: DWORD = 1;
pub const SERVICE_ACCEPT_STOP: DWORD = 0x00000001;
pub const SERVICE_ACCEPT_PAUSE_CONTINUE: DWORD = 0x00000002;
pub const SERVICE_ACCEPT_SHUTDOWN: DWORD = 0x00000004;
pub const SERVICE_NO_CHANGE: DWORD = 0xFFFFFFFF;

pub const SERVICE_ACTIVE: DWORD = 1;
pub const SERVICE_INACTIVE: DWORD = 2;
pub const SERVICE_STATE_ALL: DWORD = 3;

pub const SERVICE_STATUS = extern struct {
    service_type: DWORD,
    current_state: DWORD,
    controls_accepted: DWORD,
    win32_exit_code: DWORD,
    service_specific_exit_code: DWORD,
    check_point: DWORD,
    wait_hint: DWORD,
};

pub const SERVICE_STATUS_PROCESS = extern struct {
    service_type: DWORD,
    current_state: DWORD,
    controls_accepted: DWORD,
    win32_exit_code: DWORD,
    service_specific_exit_code: DWORD,
    check_point: DWORD,
    wait_hint: DWORD,
    process_id: DWORD,
    service_flags: DWORD,
};

pub const QUERY_SERVICE_CONFIGA = extern struct {
    service_type: DWORD,
    start_type: DWORD,
    error_control: DWORD,
    binary_path_name: ?[*:0]u8,
    load_order_group: ?[*:0]u8,
    tag_id: DWORD,
    dependencies: ?[*:0]u8,
    service_start_name: ?[*:0]u8,
    display_name: ?[*:0]u8,
};

pub const QUERY_SERVICE_CONFIGW = extern struct {
    service_type: DWORD,
    start_type: DWORD,
    error_control: DWORD,
    binary_path_name: ?[*:0]u16,
    load_order_group: ?[*:0]u16,
    tag_id: DWORD,
    dependencies: ?[*:0]u16,
    service_start_name: ?[*:0]u16,
    display_name: ?[*:0]u16,
};

pub const ENUM_SERVICE_STATUS_PROCESSA = extern struct {
    service_name: ?[*:0]u8,
    display_name: ?[*:0]u8,
    service_status_process: SERVICE_STATUS_PROCESS,
};

pub const ENUM_SERVICE_STATUS_PROCESSW = extern struct {
    service_name: ?[*:0]u16,
    display_name: ?[*:0]u16,
    service_status_process: SERVICE_STATUS_PROCESS,
};

const MAX_SERVICES: usize = 64;
const MAX_SCM_HANDLES: usize = 128;
const SCM_MGR_BASE: SC_HANDLE = 0x5C00_0001;
const SCM_SVC_BASE: SC_HANDLE = 0x5C10_0001;
const SCM_STATUS_BASE: SERVICE_STATUS_HANDLE = 0x5C20_0001;
const SCM_LOCK_HANDLE: SC_LOCK = 0x5C30_0001;

const ServiceRecord = struct {
    used: bool = false,
    marked_for_delete: bool = false,
    name_len: u8 = 0,
    name: [64]u8 = @splat(0),
    display_len: u8 = 0,
    display_name: [96]u8 = @splat(0),
    binary_len: u8 = 0,
    binary_path: [128]u8 = @splat(0),
    desc_len: u8 = 0,
    description: [128]u8 = @splat(0),
    account_len: u8 = 0,
    account_name: [48]u8 = @splat(0),
    service_type: DWORD = SERVICE_WIN32_OWN_PROCESS,
    start_type: DWORD = SERVICE_DEMAND_START,
    error_control: DWORD = SERVICE_ERROR_NORMAL,
    current_state: DWORD = SERVICE_STOPPED,
    controls_accepted: DWORD = SERVICE_ACCEPT_STOP | SERVICE_ACCEPT_PAUSE_CONTINUE | SERVICE_ACCEPT_SHUTDOWN,
    win32_exit_code: DWORD = 0,
    svc_exit_code: DWORD = 0,
    check_point: DWORD = 0,
    wait_hint: DWORD = 0,
    pid: DWORD = 0,
};

const ScmHandleSlot = struct {
    in_use: bool = false,
    is_manager: bool = false,
    svc_idx: u16 = 0,
    access: DWORD = 0,
};

var g_scm_lock: SpinLock = .{};
var g_scm_initialized: bool = false;
var g_scm_db_locked: bool = false;
var g_services: [MAX_SERVICES]ServiceRecord = @splat(.{});
var g_scm_handles: [MAX_SCM_HANDLES]ScmHandleSlot = @splat(.{});

fn seedServiceLocked(idx: usize, name: []const u8, display: []const u8, bin_path: []const u8, svc_type: DWORD, pid: DWORD) void {
    var s = &g_services[idx];
    s.* = .{};
    s.used = true;
    const nn: usize = @min(name.len, s.name.len);
    @memcpy(s.name[0..nn], name[0..nn]);
    s.name_len = @intCast(nn);
    const dn: usize = @min(display.len, s.display_name.len);
    @memcpy(s.display_name[0..dn], display[0..dn]);
    s.display_len = @intCast(dn);
    const bn: usize = @min(bin_path.len, s.binary_path.len);
    @memcpy(s.binary_path[0..bn], bin_path[0..bn]);
    s.binary_len = @intCast(bn);
    const acct = "LocalSystem";
    @memcpy(s.account_name[0..acct.len], acct);
    s.account_len = acct.len;
    s.service_type = svc_type;
    s.start_type = SERVICE_AUTO_START;
    s.error_control = SERVICE_ERROR_NORMAL;
    s.current_state = SERVICE_RUNNING;
    s.pid = pid;
}

fn ensureScmInitLocked() void {
    if (g_scm_initialized) return;
    g_scm_initialized = true;
    seedServiceLocked(0, "RpcSs", "Remote Procedure Call (RPC)", "C:\\Windows\\system32\\svchost.exe -k rpcss", SERVICE_WIN32_SHARE_PROCESS, 404);
    seedServiceLocked(1, "EventLog", "Windows Event Log", "C:\\Windows\\system32\\svchost.exe -k LocalServiceNetworkRestricted", SERVICE_WIN32_SHARE_PROCESS, 408);
    seedServiceLocked(2, "PlugPlay", "Plug and Play", "C:\\Windows\\system32\\svchost.exe -k DcomLaunch", SERVICE_WIN32_SHARE_PROCESS, 412);
    seedServiceLocked(3, "Spooler", "Print Spooler", "C:\\Windows\\system32\\spoolsv.exe", SERVICE_WIN32_OWN_PROCESS, 416);
    seedServiceLocked(4, "Winmgmt", "Windows Management Instrumentation", "C:\\Windows\\system32\\svchost.exe -k netsvcs", SERVICE_WIN32_SHARE_PROCESS, 420);
    seedServiceLocked(5, "Dhcp", "DHCP Client", "C:\\Windows\\system32\\svchost.exe -k LocalServiceNetworkRestricted", SERVICE_WIN32_SHARE_PROCESS, 424);
    seedServiceLocked(6, "Dnscache", "DNS Client", "C:\\Windows\\system32\\svchost.exe -k NetworkService", SERVICE_WIN32_SHARE_PROCESS, 428);
    seedServiceLocked(7, "Audiosrv", "Windows Audio", "C:\\Windows\\system32\\svchost.exe -k LocalServiceNetworkRestricted", SERVICE_WIN32_OWN_PROCESS, 432);
    seedServiceLocked(8, "LanmanWorkstation", "Workstation", "C:\\Windows\\system32\\svchost.exe -k NetworkService", SERVICE_WIN32_SHARE_PROCESS, 436);
    seedServiceLocked(9, "BFE", "Base Filtering Engine", "C:\\Windows\\system32\\svchost.exe -k LocalServiceNoNetwork", SERVICE_WIN32_SHARE_PROCESS, 440);
}

fn findServiceByNameLocked(name: []const u8) ?u16 {
    for (&g_services, 0..) |*s, i| {
        if (s.used and utf16.eqlAsciiIgnoreCase(s.name[0..s.name_len], name)) return @intCast(i);
    }
    return null;
}

fn resolveScmManagerLocked(h: SC_HANDLE) bool {
    if (h < SCM_MGR_BASE or h >= SCM_SVC_BASE) return false;
    const idx = h - SCM_MGR_BASE;
    return idx < MAX_SCM_HANDLES and g_scm_handles[idx].in_use and g_scm_handles[idx].is_manager;
}

fn resolveServiceHandleLocked(h: SC_HANDLE) ?*ServiceRecord {
    if (h >= SCM_STATUS_BASE and h < SCM_LOCK_HANDLE) {
        const idx = h - SCM_STATUS_BASE;
        if (idx < MAX_SERVICES and g_services[idx].used) return &g_services[idx];
        return null;
    }
    if (h < SCM_SVC_BASE or h >= SCM_STATUS_BASE) return null;
    const idx = h - SCM_SVC_BASE;
    if (idx >= MAX_SCM_HANDLES or !g_scm_handles[idx].in_use or g_scm_handles[idx].is_manager) return null;
    const sidx = g_scm_handles[idx].svc_idx;
    if (sidx >= MAX_SERVICES or !g_services[sidx].used) return null;
    return &g_services[sidx];
}

pub fn openSCManager(access: DWORD) SC_HANDLE {
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    ensureScmInitLocked();
    for (&g_scm_handles, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .is_manager = true, .svc_idx = 0, .access = access };
            return SCM_MGR_BASE + i;
        }
    }
    return 0;
}

pub fn createServiceAscii(
    h_scm: SC_HANDLE,
    name: []const u8,
    display: []const u8,
    access: DWORD,
    service_type: DWORD,
    start_type: DWORD,
    error_control: DWORD,
    binary_path: []const u8,
    start_name: []const u8,
) SC_HANDLE {
    if (name.len == 0) return 0;
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    ensureScmInitLocked();
    if (!resolveScmManagerLocked(h_scm)) return 0;
    if (findServiceByNameLocked(name) != null) return 0;

    var svc_idx: ?u16 = null;
    for (&g_services, 0..) |*s, i| {
        if (!s.used) {
            s.* = .{};
            s.used = true;
            const nn: usize = @min(name.len, s.name.len);
            @memcpy(s.name[0..nn], name[0..nn]);
            s.name_len = @intCast(nn);
            const disp_src = if (display.len > 0) display else name;
            const dn: usize = @min(disp_src.len, s.display_name.len);
            @memcpy(s.display_name[0..dn], disp_src[0..dn]);
            s.display_len = @intCast(dn);
            const bn: usize = @min(binary_path.len, s.binary_path.len);
            @memcpy(s.binary_path[0..bn], binary_path[0..bn]);
            s.binary_len = @intCast(bn);
            const acct = if (start_name.len > 0) start_name else "LocalSystem";
            const an: usize = @min(acct.len, s.account_name.len);
            @memcpy(s.account_name[0..an], acct[0..an]);
            s.account_len = @intCast(an);
            s.service_type = if (service_type != 0) service_type else SERVICE_WIN32_OWN_PROCESS;
            s.start_type = start_type;
            s.error_control = error_control;
            s.current_state = SERVICE_STOPPED;
            s.pid = 0;
            svc_idx = @intCast(i);
            break;
        }
    }
    const si = svc_idx orelse return 0;
    for (&g_scm_handles, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .is_manager = false, .svc_idx = si, .access = access };
            return SCM_SVC_BASE + i;
        }
    }
    g_services[si].used = false;
    return 0;
}

pub fn openServiceAscii(h_scm: SC_HANDLE, name: []const u8, access: DWORD) SC_HANDLE {
    if (name.len == 0) return 0;
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    ensureScmInitLocked();
    if (!resolveScmManagerLocked(h_scm)) return 0;
    const si = findServiceByNameLocked(name) orelse return 0;
    for (&g_scm_handles, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .is_manager = false, .svc_idx = si, .access = access };
            return SCM_SVC_BASE + i;
        }
    }
    return 0;
}

pub fn startService(h_svc: SC_HANDLE) bool {
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    const s = resolveServiceHandleLocked(h_svc) orelse return false;
    if (s.marked_for_delete or s.current_state == SERVICE_RUNNING) return false;
    s.current_state = SERVICE_RUNNING;
    if (s.pid == 0) s.pid = 500 + @as(DWORD, @intCast((@intFromPtr(s) - @intFromPtr(&g_services[0])) / @sizeOf(ServiceRecord))) * 4;
    return true;
}

pub fn controlService(h_svc: SC_HANDLE, control: DWORD, out_status: ?*SERVICE_STATUS) bool {
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    const s = resolveServiceHandleLocked(h_svc) orelse return false;
    switch (control) {
        SERVICE_CONTROL_STOP, SERVICE_CONTROL_SHUTDOWN => {
            s.current_state = SERVICE_STOPPED;
            s.pid = 0;
        },
        SERVICE_CONTROL_PAUSE => {
            if (s.current_state != SERVICE_RUNNING) return false;
            s.current_state = SERVICE_PAUSED;
        },
        SERVICE_CONTROL_CONTINUE => {
            if (s.current_state != SERVICE_PAUSED) return false;
            s.current_state = SERVICE_RUNNING;
        },
        SERVICE_CONTROL_INTERROGATE => {},
        else => {},
    }
    if (out_status) |st| {
        st.* = .{
            .service_type = s.service_type,
            .current_state = s.current_state,
            .controls_accepted = s.controls_accepted,
            .win32_exit_code = s.win32_exit_code,
            .service_specific_exit_code = s.svc_exit_code,
            .check_point = s.check_point,
            .wait_hint = s.wait_hint,
        };
    }
    return true;
}

pub fn queryServiceStatus(h_svc: SC_HANDLE, out_status: ?*SERVICE_STATUS) bool {
    const st = out_status orelse return false;
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    const s = resolveServiceHandleLocked(h_svc) orelse return false;
    st.* = .{
        .service_type = s.service_type,
        .current_state = s.current_state,
        .controls_accepted = s.controls_accepted,
        .win32_exit_code = s.win32_exit_code,
        .service_specific_exit_code = s.svc_exit_code,
        .check_point = s.check_point,
        .wait_hint = s.wait_hint,
    };
    return true;
}

pub fn queryServiceStatusEx(
    h_svc: SC_HANDLE,
    info_level: u32,
    out_buf: ?[*]u8,
    buf_size: DWORD,
    bytes_needed: ?*DWORD,
) bool {
    if (info_level != 0) return false; // SC_STATUS_PROCESS_INFO = 0
    const bn = bytes_needed orelse return false;
    bn.* = @sizeOf(SERVICE_STATUS_PROCESS);
    if (out_buf == null or buf_size < @sizeOf(SERVICE_STATUS_PROCESS)) return false;
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    const s = resolveServiceHandleLocked(h_svc) orelse return false;
    const dst: *align(1) SERVICE_STATUS_PROCESS = @ptrCast(out_buf.?);
    dst.* = .{
        .service_type = s.service_type,
        .current_state = s.current_state,
        .controls_accepted = s.controls_accepted,
        .win32_exit_code = s.win32_exit_code,
        .service_specific_exit_code = s.svc_exit_code,
        .check_point = s.check_point,
        .wait_hint = s.wait_hint,
        .process_id = s.pid,
        .service_flags = 0,
    };
    return true;
}

pub fn queryServiceConfigA(h_svc: SC_HANDLE, out_buf: ?[*]u8, buf_size: DWORD, bytes_needed: ?*DWORD) bool {
    const bn = bytes_needed orelse return false;
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    const s = resolveServiceHandleLocked(h_svc) orelse return false;
    const needed: usize = @sizeOf(QUERY_SERVICE_CONFIGA) +
        (@as(usize, s.binary_len) + 1) +
        (@as(usize, s.account_len) + 1) +
        (@as(usize, s.display_len) + 1) + 2;
    bn.* = @intCast(needed);
    if (out_buf == null or buf_size < needed) return false;

    const dst = out_buf.?;
    var off: usize = @sizeOf(QUERY_SERVICE_CONFIGA);
    const bin_ptr: [*:0]u8 = @ptrCast(dst + off);
    @memcpy(dst[off .. off + s.binary_len], s.binary_path[0..s.binary_len]);
    dst[off + s.binary_len] = 0;
    off += @as(usize, s.binary_len) + 1;

    const acct_ptr: [*:0]u8 = @ptrCast(dst + off);
    @memcpy(dst[off .. off + s.account_len], s.account_name[0..s.account_len]);
    dst[off + s.account_len] = 0;
    off += @as(usize, s.account_len) + 1;

    const disp_ptr: [*:0]u8 = @ptrCast(dst + off);
    @memcpy(dst[off .. off + s.display_len], s.display_name[0..s.display_len]);
    dst[off + s.display_len] = 0;
    off += @as(usize, s.display_len) + 1;

    const empty_ptr: [*:0]u8 = @ptrCast(dst + off);
    dst[off] = 0;
    dst[off + 1] = 0;

    const cfg: *align(1) QUERY_SERVICE_CONFIGA = @ptrCast(dst);
    cfg.* = .{
        .service_type = s.service_type,
        .start_type = s.start_type,
        .error_control = s.error_control,
        .binary_path_name = bin_ptr,
        .load_order_group = empty_ptr,
        .tag_id = 0,
        .dependencies = empty_ptr,
        .service_start_name = acct_ptr,
        .display_name = disp_ptr,
    };
    return true;
}

pub fn queryServiceConfigW(h_svc: SC_HANDLE, out_buf: ?[*]u8, buf_size: DWORD, bytes_needed: ?*DWORD) bool {
    const bn = bytes_needed orelse return false;
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    const s = resolveServiceHandleLocked(h_svc) orelse return false;
    const needed: usize = @sizeOf(QUERY_SERVICE_CONFIGW) +
        (@as(usize, s.binary_len) + 1) * 2 +
        (@as(usize, s.account_len) + 1) * 2 +
        (@as(usize, s.display_len) + 1) * 2 + 4;
    bn.* = @intCast(needed);
    if (out_buf == null or buf_size < needed) return false;

    const dst = out_buf.?;
    var off: usize = @sizeOf(QUERY_SERVICE_CONFIGW);
    const bin_ptr: [*:0]u16 = @ptrCast(@alignCast(dst + off));
    _ = utf16.asciiToUtf16Buf(s.binary_path[0..s.binary_len], bin_ptr[0 .. @as(usize, s.binary_len) + 1]);
    off += (@as(usize, s.binary_len) + 1) * 2;

    const acct_ptr: [*:0]u16 = @ptrCast(@alignCast(dst + off));
    _ = utf16.asciiToUtf16Buf(s.account_name[0..s.account_len], acct_ptr[0 .. @as(usize, s.account_len) + 1]);
    off += (@as(usize, s.account_len) + 1) * 2;

    const disp_ptr: [*:0]u16 = @ptrCast(@alignCast(dst + off));
    _ = utf16.asciiToUtf16Buf(s.display_name[0..s.display_len], disp_ptr[0 .. @as(usize, s.display_len) + 1]);
    off += (@as(usize, s.display_len) + 1) * 2;

    const empty_ptr: [*:0]u16 = @ptrCast(@alignCast(dst + off));
    empty_ptr[0] = 0;
    empty_ptr[1] = 0;

    const cfg: *align(1) QUERY_SERVICE_CONFIGW = @ptrCast(dst);
    cfg.* = .{
        .service_type = s.service_type,
        .start_type = s.start_type,
        .error_control = s.error_control,
        .binary_path_name = bin_ptr,
        .load_order_group = empty_ptr,
        .tag_id = 0,
        .dependencies = empty_ptr,
        .service_start_name = acct_ptr,
        .display_name = disp_ptr,
    };
    return true;
}

pub fn queryServiceConfig2(h_svc: SC_HANDLE, info_level: DWORD, out_buf: ?[*]u8, buf_size: DWORD, bytes_needed: ?*DWORD, is_wide: bool) bool {
    const bn = bytes_needed orelse return false;
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    const s = resolveServiceHandleLocked(h_svc) orelse return false;
    if (info_level == 1) { // SERVICE_CONFIG_DESCRIPTION
        const str_bytes: usize = if (is_wide) (@as(usize, s.desc_len) + 1) * 2 else @as(usize, s.desc_len) + 1;
        const needed: usize = @sizeOf(?*anyopaque) + str_bytes;
        bn.* = @intCast(needed);
        if (out_buf == null or buf_size < needed) return false;
        const dst = out_buf.?;
        const str_off = @sizeOf(?*anyopaque);
        if (is_wide) {
            const w: [*]u16 = @ptrCast(@alignCast(dst + str_off));
            _ = utf16.asciiToUtf16Buf(s.description[0..s.desc_len], w[0 .. @as(usize, s.desc_len) + 1]);
        } else {
            @memcpy(dst[str_off .. str_off + s.desc_len], s.description[0..s.desc_len]);
            dst[str_off + s.desc_len] = 0;
        }
        const ptr_slot: *align(1) ?*anyopaque = @ptrCast(dst);
        ptr_slot.* = @ptrFromInt(@intFromPtr(dst) + str_off);
        return true;
    }
    bn.* = 4;
    if (out_buf == null or buf_size < 4) return false;
    @memset(out_buf.?[0..4], 0);
    return true;
}

pub fn changeServiceConfigAscii(
    h_svc: SC_HANDLE,
    service_type: DWORD,
    start_type: DWORD,
    error_control: DWORD,
    binary_path: ?[]const u8,
    display_name: ?[]const u8,
) bool {
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    const s = resolveServiceHandleLocked(h_svc) orelse return false;
    if (service_type != SERVICE_NO_CHANGE) s.service_type = service_type;
    if (start_type != SERVICE_NO_CHANGE) s.start_type = start_type;
    if (error_control != SERVICE_NO_CHANGE) s.error_control = error_control;
    if (binary_path) |bp| {
        const n: usize = @min(bp.len, s.binary_path.len);
        @memcpy(s.binary_path[0..n], bp[0..n]);
        s.binary_len = @intCast(n);
    }
    if (display_name) |dn| {
        const n: usize = @min(dn.len, s.display_name.len);
        @memcpy(s.display_name[0..n], dn[0..n]);
        s.display_len = @intCast(n);
    }
    return true;
}

pub fn changeServiceConfig2Ascii(h_svc: SC_HANDLE, info_level: DWORD, desc: ?[]const u8) bool {
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    const s = resolveServiceHandleLocked(h_svc) orelse return false;
    if (info_level == 1) {
        if (desc) |d| {
            const n: usize = @min(d.len, s.description.len);
            @memcpy(s.description[0..n], d[0..n]);
            s.desc_len = @intCast(n);
        }
    }
    return true;
}

pub fn enumServicesStatusEx(
    h_scm: SC_HANDLE,
    svc_type_mask: DWORD,
    svc_state_mask: DWORD,
    out_buf: ?[*]u8,
    buf_size: DWORD,
    bytes_needed: ?*DWORD,
    services_returned: ?*DWORD,
    is_wide: bool,
) bool {
    const bn = bytes_needed orelse return false;
    const sr = services_returned orelse return false;
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    ensureScmInitLocked();
    if (!resolveScmManagerLocked(h_scm)) return false;

    const entry_sz: usize = if (is_wide) @sizeOf(ENUM_SERVICE_STATUS_PROCESSW) else @sizeOf(ENUM_SERVICE_STATUS_PROCESSA);
    var count: usize = 0;
    var str_bytes: usize = 0;
    for (&g_services) |*s| {
        if (!s.used) continue;
        if (svc_type_mask != 0 and (s.service_type & svc_type_mask) == 0) continue;
        const active = (s.current_state != SERVICE_STOPPED);
        if ((svc_state_mask == SERVICE_ACTIVE and !active) or (svc_state_mask == SERVICE_INACTIVE and active)) continue;
        count += 1;
        const mult: usize = if (is_wide) 2 else 1;
        str_bytes += (@as(usize, s.name_len) + 1) * mult + (@as(usize, s.display_len) + 1) * mult;
    }

    const total: usize = count * entry_sz + str_bytes;
    if (out_buf == null or buf_size < total) {
        bn.* = @intCast(total);
        sr.* = 0;
        return false;
    }

    const dst = out_buf.?;
    var str_off: usize = count * entry_sz;
    var idx: usize = 0;
    for (&g_services) |*s| {
        if (!s.used) continue;
        if (svc_type_mask != 0 and (s.service_type & svc_type_mask) == 0) continue;
        const active = (s.current_state != SERVICE_STOPPED);
        if ((svc_state_mask == SERVICE_ACTIVE and !active) or (svc_state_mask == SERVICE_INACTIVE and active)) continue;

        const ssp = SERVICE_STATUS_PROCESS{
            .service_type = s.service_type,
            .current_state = s.current_state,
            .controls_accepted = s.controls_accepted,
            .win32_exit_code = s.win32_exit_code,
            .service_specific_exit_code = s.svc_exit_code,
            .check_point = s.check_point,
            .wait_hint = s.wait_hint,
            .process_id = s.pid,
            .service_flags = 0,
        };

        if (is_wide) {
            const name_w: [*:0]u16 = @ptrCast(@alignCast(dst + str_off));
            _ = utf16.asciiToUtf16Buf(s.name[0..s.name_len], name_w[0 .. @as(usize, s.name_len) + 1]);
            str_off += (@as(usize, s.name_len) + 1) * 2;
            const disp_w: [*:0]u16 = @ptrCast(@alignCast(dst + str_off));
            _ = utf16.asciiToUtf16Buf(s.display_name[0..s.display_len], disp_w[0 .. @as(usize, s.display_len) + 1]);
            str_off += (@as(usize, s.display_len) + 1) * 2;
            const item: *align(1) ENUM_SERVICE_STATUS_PROCESSW = @ptrCast(dst + idx * entry_sz);
            item.* = .{ .service_name = name_w, .display_name = disp_w, .service_status_process = ssp };
        } else {
            const name_a: [*:0]u8 = @ptrCast(dst + str_off);
            @memcpy(dst[str_off .. str_off + s.name_len], s.name[0..s.name_len]);
            dst[str_off + s.name_len] = 0;
            str_off += @as(usize, s.name_len) + 1;
            const disp_a: [*:0]u8 = @ptrCast(dst + str_off);
            @memcpy(dst[str_off .. str_off + s.display_len], s.display_name[0..s.display_len]);
            dst[str_off + s.display_len] = 0;
            str_off += @as(usize, s.display_len) + 1;
            const item: *align(1) ENUM_SERVICE_STATUS_PROCESSA = @ptrCast(dst + idx * entry_sz);
            item.* = .{ .service_name = name_a, .display_name = disp_a, .service_status_process = ssp };
        }
        idx += 1;
    }

    bn.* = 0;
    sr.* = @intCast(idx);
    return true;
}

pub fn deleteService(h_svc: SC_HANDLE) bool {
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    const s = resolveServiceHandleLocked(h_svc) orelse return false;
    s.marked_for_delete = true;
    return true;
}

pub fn closeServiceHandle(h: SC_HANDLE) bool {
    if (h == 0) return false;
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    if (h >= SCM_MGR_BASE and h < SCM_SVC_BASE) {
        const idx = h - SCM_MGR_BASE;
        if (idx < MAX_SCM_HANDLES and g_scm_handles[idx].in_use and g_scm_handles[idx].is_manager) {
            g_scm_handles[idx].in_use = false;
            return true;
        }
        return false;
    }
    if (h >= SCM_SVC_BASE and h < SCM_STATUS_BASE) {
        const idx = h - SCM_SVC_BASE;
        if (idx < MAX_SCM_HANDLES and g_scm_handles[idx].in_use and !g_scm_handles[idx].is_manager) {
            const sidx = g_scm_handles[idx].svc_idx;
            g_scm_handles[idx].in_use = false;
            // Finalize deletion if no other handles reference this service
            if (sidx < MAX_SERVICES and g_services[sidx].used and g_services[sidx].marked_for_delete) {
                var refs: usize = 0;
                for (&g_scm_handles) |*slot| {
                    if (slot.in_use and !slot.is_manager and slot.svc_idx == sidx) refs += 1;
                }
                if (refs == 0) g_services[sidx].used = false;
            }
            return true;
        }
        return false;
    }
    return false;
}

pub fn lockServiceDatabase(h_scm: SC_HANDLE) SC_LOCK {
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    if (!resolveScmManagerLocked(h_scm) or g_scm_db_locked) return 0;
    g_scm_db_locked = true;
    return SCM_LOCK_HANDLE;
}

pub fn unlockServiceDatabase(lock_handle: SC_LOCK) bool {
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    if (lock_handle != SCM_LOCK_HANDLE or !g_scm_db_locked) return false;
    g_scm_db_locked = false;
    return true;
}

pub fn registerServiceCtrlHandlerAscii(name: []const u8) SERVICE_STATUS_HANDLE {
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    ensureScmInitLocked();
    if (findServiceByNameLocked(name)) |si| return SCM_STATUS_BASE + si;
    // Register ephemeral handle mapped to slot 0 if service wasn't pre-created
    return SCM_STATUS_BASE;
}

pub fn setServiceStatus(h_status: SERVICE_STATUS_HANDLE, status: ?*const SERVICE_STATUS) bool {
    const st = status orelse return false;
    g_scm_lock.lock();
    defer g_scm_lock.unlock();
    const s = resolveServiceHandleLocked(h_status) orelse return false;
    s.service_type = st.service_type;
    s.current_state = st.current_state;
    s.controls_accepted = st.controls_accepted;
    s.win32_exit_code = st.win32_exit_code;
    s.svc_exit_code = st.service_specific_exit_code;
    s.check_point = st.check_point;
    s.wait_hint = st.wait_hint;
    return true;
}

// ============================================================================
// 5. ETW, WMI Tracing & Event Log
// ============================================================================

pub const EVENT_DESCRIPTOR = extern struct {
    id: u16,
    version: u8,
    channel: u8,
    level: u8,
    opcode: u8,
    task: u16,
    keyword: u64,
};

pub const EVENT_ACTIVITY_CTRL_GET_ID: u32 = 1;
pub const EVENT_ACTIVITY_CTRL_SET_ID: u32 = 2;
pub const EVENT_ACTIVITY_CTRL_CREATE_ID: u32 = 3;
pub const EVENT_ACTIVITY_CTRL_GET_SET_ID: u32 = 4;
pub const EVENT_ACTIVITY_CTRL_CREATE_SET_ID: u32 = 5;

const MAX_ETW_PROVIDERS: usize = 64;
const ETW_HANDLE_BASE: REGHANDLE = 0x5E00_0001;

const EtwProviderSlot = struct {
    in_use: bool = false,
    provider_id: Guid = .{ .data1 = 0, .data2 = 0, .data3 = 0, .data4 = @splat(0) },
    enabled: bool = true,
    level: u8 = 5, // TRACE_LEVEL_VERBOSE
    keyword: u64 = 0xFFFF_FFFF_FFFF_FFFF,
    events_written: u64 = 0,
};

const MAX_TRACE_SESSIONS: usize = 32;
const TRACE_HANDLE_BASE: TRACEHANDLE = 0x5F00_0001;

const TraceSessionSlot = struct {
    in_use: bool = false,
    name_len: u8 = 0,
    name: [64]u8 = @splat(0),
    enable_level: u8 = 4,
    enable_flags: u32 = 0xFFFFFFFF,
};

const MAX_EVENT_SOURCES: usize = 32;
const EVTSRC_HANDLE_BASE: HANDLE = 0x5D00_0001;

const EventSourceSlot = struct {
    in_use: bool = false,
    name_len: u8 = 0,
    name: [64]u8 = @splat(0),
    events_reported: u32 = 0,
};

var g_etw_lock: SpinLock = .{};
var g_etw_providers: [MAX_ETW_PROVIDERS]EtwProviderSlot = @splat(.{});
var g_trace_sessions: [MAX_TRACE_SESSIONS]TraceSessionSlot = @splat(.{});
var g_event_sources: [MAX_EVENT_SOURCES]EventSourceSlot = @splat(.{});
var g_current_activity_id: Guid = .{ .data1 = 0, .data2 = 0, .data3 = 0, .data4 = @splat(0) };
var g_total_event_log_reports: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);

pub fn eventRegister(provider_id: ?*const Guid, out_handle: ?*REGHANDLE) u32 {
    const pid = provider_id orelse return @intCast(ERROR_INVALID_PARAMETER);
    const out = out_handle orelse return @intCast(ERROR_INVALID_PARAMETER);
    g_etw_lock.lock();
    defer g_etw_lock.unlock();
    for (&g_etw_providers, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .provider_id = pid.* };
            out.* = ETW_HANDLE_BASE + i;
            return @intCast(ERROR_SUCCESS);
        }
    }
    return @intCast(ERROR_NOT_ENOUGH_MEMORY);
}

pub fn eventUnregister(reg_handle: REGHANDLE) u32 {
    if (reg_handle < ETW_HANDLE_BASE) return @intCast(ERROR_INVALID_HANDLE);
    const idx = reg_handle - ETW_HANDLE_BASE;
    if (idx >= MAX_ETW_PROVIDERS) return @intCast(ERROR_INVALID_HANDLE);
    g_etw_lock.lock();
    defer g_etw_lock.unlock();
    if (!g_etw_providers[@intCast(idx)].in_use) return @intCast(ERROR_INVALID_HANDLE);
    g_etw_providers[@intCast(idx)].in_use = false;
    return @intCast(ERROR_SUCCESS);
}

pub fn eventEnabled(reg_handle: REGHANDLE, desc: ?*const EVENT_DESCRIPTOR) BOOLEAN {
    const d = desc orelse return 0;
    return eventProviderEnabled(reg_handle, d.level, d.keyword);
}

pub fn eventProviderEnabled(reg_handle: REGHANDLE, level: u8, keyword: u64) BOOLEAN {
    if (reg_handle < ETW_HANDLE_BASE) return 0;
    const idx = reg_handle - ETW_HANDLE_BASE;
    if (idx >= MAX_ETW_PROVIDERS) return 0;
    g_etw_lock.lock();
    defer g_etw_lock.unlock();
    const slot = &g_etw_providers[@intCast(idx)];
    if (!slot.in_use or !slot.enabled) return 0;
    if (level > slot.level and slot.level != 0) return 0;
    if (keyword != 0 and (keyword & slot.keyword) == 0) return 0;
    return 1;
}

pub fn eventWrite(reg_handle: REGHANDLE) u32 {
    if (reg_handle < ETW_HANDLE_BASE) return @intCast(ERROR_INVALID_HANDLE);
    const idx = reg_handle - ETW_HANDLE_BASE;
    if (idx >= MAX_ETW_PROVIDERS) return @intCast(ERROR_INVALID_HANDLE);
    g_etw_lock.lock();
    defer g_etw_lock.unlock();
    const slot = &g_etw_providers[@intCast(idx)];
    if (!slot.in_use) return @intCast(ERROR_INVALID_HANDLE);
    slot.events_written += 1;
    return @intCast(ERROR_SUCCESS);
}

pub fn eventActivityIdControl(control_code: u32, activity_id: ?*Guid) u32 {
    const id = activity_id orelse return @intCast(ERROR_INVALID_PARAMETER);
    g_etw_lock.lock();
    defer g_etw_lock.unlock();
    switch (control_code) {
        EVENT_ACTIVITY_CTRL_GET_ID => id.* = g_current_activity_id,
        EVENT_ACTIVITY_CTRL_SET_ID => g_current_activity_id = id.*,
        EVENT_ACTIVITY_CTRL_CREATE_ID => {
            var bytes: [16]u8 = undefined;
            fillCryptoRandom(&bytes);
            bytes[6] = (bytes[6] & 0x0F) | 0x40; // RFC 4122 v4
            bytes[8] = (bytes[8] & 0x3F) | 0x80;
            id.* = .{
                .data1 = std.mem.readInt(u32, bytes[0..4], .little),
                .data2 = std.mem.readInt(u16, bytes[4..6], .little),
                .data3 = std.mem.readInt(u16, bytes[6..8], .little),
                .data4 = bytes[8..16].*,
            };
        },
        EVENT_ACTIVITY_CTRL_GET_SET_ID => {
            const prev = g_current_activity_id;
            g_current_activity_id = id.*;
            id.* = prev;
        },
        EVENT_ACTIVITY_CTRL_CREATE_SET_ID => {
            const prev = g_current_activity_id;
            var bytes: [16]u8 = undefined;
            fillCryptoRandom(&bytes);
            bytes[6] = (bytes[6] & 0x0F) | 0x40;
            bytes[8] = (bytes[8] & 0x3F) | 0x80;
            g_current_activity_id = .{
                .data1 = std.mem.readInt(u32, bytes[0..4], .little),
                .data2 = std.mem.readInt(u16, bytes[4..6], .little),
                .data3 = std.mem.readInt(u16, bytes[6..8], .little),
                .data4 = bytes[8..16].*,
            };
            id.* = prev;
        },
        else => return @intCast(ERROR_INVALID_PARAMETER),
    }
    return @intCast(ERROR_SUCCESS);
}

pub fn registerEventSourceAscii(source_name: []const u8) HANDLE {
    if (source_name.len == 0) return 0;
    g_etw_lock.lock();
    defer g_etw_lock.unlock();
    for (&g_event_sources, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true };
            const n: usize = @min(source_name.len, slot.name.len);
            @memcpy(slot.name[0..n], source_name[0..n]);
            slot.name_len = @intCast(n);
            return EVTSRC_HANDLE_BASE + i;
        }
    }
    return 0;
}

pub fn deregisterEventSource(h: HANDLE) bool {
    if (h < EVTSRC_HANDLE_BASE) return false;
    const idx = h - EVTSRC_HANDLE_BASE;
    if (idx >= MAX_EVENT_SOURCES) return false;
    g_etw_lock.lock();
    defer g_etw_lock.unlock();
    if (!g_event_sources[idx].in_use) return false;
    g_event_sources[idx].in_use = false;
    return true;
}

pub fn reportEvent(h: HANDLE) bool {
    if (h < EVTSRC_HANDLE_BASE) return false;
    const idx = h - EVTSRC_HANDLE_BASE;
    if (idx >= MAX_EVENT_SOURCES) return false;
    g_etw_lock.lock();
    defer g_etw_lock.unlock();
    if (!g_event_sources[idx].in_use) return false;
    g_event_sources[idx].events_reported += 1;
    _ = g_total_event_log_reports.fetchAdd(1, .monotonic);
    return true;
}

pub fn startTraceAscii(out_handle: ?*TRACEHANDLE, name: []const u8) u32 {
    const out = out_handle orelse return @intCast(ERROR_INVALID_PARAMETER);
    if (name.len == 0) return @intCast(ERROR_INVALID_PARAMETER);
    g_etw_lock.lock();
    defer g_etw_lock.unlock();
    for (&g_trace_sessions, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true };
            const n: usize = @min(name.len, slot.name.len);
            @memcpy(slot.name[0..n], name[0..n]);
            slot.name_len = @intCast(n);
            out.* = TRACE_HANDLE_BASE + i;
            return @intCast(ERROR_SUCCESS);
        }
    }
    return @intCast(ERROR_NOT_ENOUGH_MEMORY);
}

pub fn stopTrace(handle: TRACEHANDLE, name: ?[]const u8) u32 {
    g_etw_lock.lock();
    defer g_etw_lock.unlock();
    if (handle >= TRACE_HANDLE_BASE) {
        const idx = handle - TRACE_HANDLE_BASE;
        if (idx < MAX_TRACE_SESSIONS and g_trace_sessions[@intCast(idx)].in_use) {
            g_trace_sessions[@intCast(idx)].in_use = false;
            return @intCast(ERROR_SUCCESS);
        }
    }
    if (name) |nm| {
        for (&g_trace_sessions) |*slot| {
            if (slot.in_use and utf16.eqlAsciiIgnoreCase(slot.name[0..slot.name_len], nm)) {
                slot.in_use = false;
                return @intCast(ERROR_SUCCESS);
            }
        }
    }
    return @intCast(ERROR_NOT_FOUND);
}

// ============================================================================
// 6. CryptoAPI (Real std.crypto Hashing + Hardware-Seeded CSPRNG)
// ============================================================================

pub const CALG_MD5: ALG_ID = 0x00008003;
pub const CALG_SHA1: ALG_ID = 0x00008004;
pub const CALG_SHA_256: ALG_ID = 0x0000800C;
pub const CALG_SHA_384: ALG_ID = 0x0000800D;
pub const CALG_SHA_512: ALG_ID = 0x0000800E;
pub const CALG_AES_128: ALG_ID = 0x0000660E;
pub const CALG_AES_256: ALG_ID = 0x00006610;

pub const HP_ALGID: DWORD = 0x0001;
pub const HP_HASHVAL: DWORD = 0x0002;
pub const HP_HASHSIZE: DWORD = 0x0004;

pub const PP_IMPTYPE: DWORD = 3;
pub const PP_NAME: DWORD = 4;
pub const PP_VERSION: DWORD = 5;
pub const PP_CONTAINER: DWORD = 6;
pub const PP_PROVTYPE: DWORD = 16;

const MAX_CRYPTO_PROVS: usize = 32;
const MAX_CRYPTO_HASHES: usize = 64;
const MAX_CRYPTO_KEYS: usize = 64;
const PROV_HANDLE_BASE: HCRYPTPROV = 0x5A00_0001;
const HASH_HANDLE_BASE: HCRYPTHASH = 0x5A10_0001;
const KEY_HANDLE_BASE: HCRYPTKEY = 0x5A20_0001;

const CryptoProvSlot = struct {
    in_use: bool = false,
    prov_type: DWORD = 24, // PROV_RSA_AES
    container_len: u8 = 0,
    container: [64]u8 = @splat(0),
};

const HashState = union(enum) {
    none: void,
    md5: std.crypto.hash.Md5,
    sha1: std.crypto.hash.Sha1,
    sha256: std.crypto.hash.sha2.Sha256,
    sha384: std.crypto.hash.sha2.Sha384,
    sha512: std.crypto.hash.sha2.Sha512,
};

const CryptoHashSlot = struct {
    in_use: bool = false,
    alg_id: ALG_ID = 0,
    state: HashState = .none,
};

const CryptoKeySlot = struct {
    in_use: bool = false,
    alg_id: ALG_ID = 0,
    key_len: u8 = 32,
    key_bytes: [64]u8 = @splat(0),
};

var g_crypto_lock: SpinLock = .{};
var g_crypto_provs: [MAX_CRYPTO_PROVS]CryptoProvSlot = @splat(.{});
var g_crypto_hashes: [MAX_CRYPTO_HASHES]CryptoHashSlot = @splat(.{});
var g_crypto_keys: [MAX_CRYPTO_KEYS]CryptoKeySlot = @splat(.{});
var g_prng_counter: std.atomic.Value(u32) = std.atomic.Value(u32).init(1);
var g_prng_state: [32]u8 = .{
    0x56, 0x6F, 0x64, 0x6B, 0x61, 0x53, 0x65, 0x63,
    0x32, 0x30, 0x32, 0x36, 0x9E, 0x37, 0x79, 0xB9,
    0x7F, 0x4A, 0x7C, 0x15, 0xC6, 0xA4, 0xA7, 0x93,
    0x5B, 0xD1, 0xE9, 0x95, 0xD1, 0xB5, 0x4A, 0x32,
};

fn readHardwareEntropy() u64 {
    if (builtin.cpu.arch == .x86_64 or builtin.cpu.arch == .x86) {
        var lo: u32 = undefined;
        var hi: u32 = undefined;
        asm volatile ("rdtsc"
            : [lo] "={eax}" (lo),
              [hi] "={edx}" (hi),
        );
        return (@as(u64, hi) << 32) | @as(u64, lo);
    } else if (builtin.cpu.arch == .aarch64) {
        var v: u64 = undefined;
        asm volatile ("mrs %[v], cntvct_el0"
            : [v] "=r" (v),
        );
        return v;
    } else {
        return 0xA5A5_5A5A_1234_5678;
    }
}

/// Cryptographically strong PRNG via Blake3-XOF keyed by hardware cycle counter + atomic counter.
/// Zero OS syscalls; safe on freestanding Windows PE across x86_64, i386, and aarch64.
pub fn fillCryptoRandom(buf: []u8) void {
    const seq: u64 = g_prng_counter.fetchAdd(1, .monotonic);
    const tsc = readHardwareEntropy();
    const stack_addr: u64 = @intFromPtr(&seq);

    g_crypto_lock.lock();
    var hasher = std.crypto.hash.Blake3.init(.{});
    hasher.update(&g_prng_state);
    var seed_mix: [24]u8 = undefined;
    std.mem.writeInt(u64, seed_mix[0..8], tsc, .little);
    std.mem.writeInt(u64, seed_mix[8..16], seq, .little);
    std.mem.writeInt(u64, seed_mix[16..24], stack_addr, .little);
    hasher.update(&seed_mix);

    var block_key: [64]u8 = undefined;
    hasher.final(&block_key);
    @memcpy(&g_prng_state, block_key[0..32]);
    g_crypto_lock.unlock();

    // Expand keystream using Blake3 in counter mode
    var offset: usize = 0;
    var blk_idx: u64 = 0;
    while (offset < buf.len) : (blk_idx += 1) {
        var h = std.crypto.hash.Blake3.init(.{});
        h.update(block_key[32..64]);
        var ctr: [8]u8 = undefined;
        std.mem.writeInt(u64, &ctr, blk_idx, .little);
        h.update(&ctr);
        var chunk: [64]u8 = undefined;
        h.final(&chunk);
        const take: usize = @min(buf.len - offset, chunk.len);
        @memcpy(buf[offset .. offset + take], chunk[0..take]);
        offset += take;
    }
}

pub fn cryptAcquireContextAscii(out_prov: ?*HCRYPTPROV, container: []const u8, prov_type: DWORD) bool {
    const out = out_prov orelse return false;
    g_crypto_lock.lock();
    defer g_crypto_lock.unlock();
    for (&g_crypto_provs, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .prov_type = if (prov_type != 0) prov_type else 24 };
            const src = if (container.len > 0) container else "VodkaDefaultContainer";
            const n: usize = @min(src.len, slot.container.len);
            @memcpy(slot.container[0..n], src[0..n]);
            slot.container_len = @intCast(n);
            out.* = PROV_HANDLE_BASE + i;
            return true;
        }
    }
    return false;
}

pub fn cryptReleaseContext(hprov: HCRYPTPROV) bool {
    if (hprov < PROV_HANDLE_BASE) return false;
    const idx = hprov - PROV_HANDLE_BASE;
    if (idx >= MAX_CRYPTO_PROVS) return false;
    g_crypto_lock.lock();
    defer g_crypto_lock.unlock();
    if (!g_crypto_provs[idx].in_use) return false;
    g_crypto_provs[idx].in_use = false;
    return true;
}

pub fn cryptGetProvParam(hprov: HCRYPTPROV, param: DWORD, out_data: ?[*]u8, data_len: ?*DWORD) bool {
    const dl = data_len orelse return false;
    if (hprov < PROV_HANDLE_BASE) return false;
    const idx = hprov - PROV_HANDLE_BASE;
    if (idx >= MAX_CRYPTO_PROVS) return false;
    g_crypto_lock.lock();
    defer g_crypto_lock.unlock();
    const slot = &g_crypto_provs[idx];
    if (!slot.in_use) return false;

    switch (param) {
        PP_NAME => {
            const pname = "Vodka Enhanced RSA and AES Cryptographic Provider";
            const needed: DWORD = pname.len + 1;
            if (out_data == null or dl.* < needed) {
                dl.* = needed;
                return out_data == null;
            }
            @memcpy(out_data.?[0..pname.len], pname);
            out_data.?[pname.len] = 0;
            dl.* = needed;
            return true;
        },
        PP_CONTAINER => {
            const needed: DWORD = @as(DWORD, slot.container_len) + 1;
            if (out_data == null or dl.* < needed) {
                dl.* = needed;
                return out_data == null;
            }
            @memcpy(out_data.?[0..slot.container_len], slot.container[0..slot.container_len]);
            out_data.?[slot.container_len] = 0;
            dl.* = needed;
            return true;
        },
        PP_PROVTYPE => {
            if (out_data == null or dl.* < 4) {
                dl.* = 4;
                return out_data == null;
            }
            std.mem.writeInt(u32, out_data.?[0..4], slot.prov_type, .little);
            dl.* = 4;
            return true;
        },
        PP_VERSION => {
            if (out_data == null or dl.* < 4) {
                dl.* = 4;
                return out_data == null;
            }
            std.mem.writeInt(u32, out_data.?[0..4], 0x00000200, .little);
            dl.* = 4;
            return true;
        },
        PP_IMPTYPE => {
            if (out_data == null or dl.* < 4) {
                dl.* = 4;
                return out_data == null;
            }
            std.mem.writeInt(u32, out_data.?[0..4], 2, .little); // CRYPT_IMPL_SOFTWARE
            dl.* = 4;
            return true;
        },
        else => return false,
    }
}

pub fn cryptGenRandom(hprov: HCRYPTPROV, len: DWORD, buf: ?[*]u8) bool {
    const b = buf orelse return false;
    if (hprov != 0) {
        if (hprov < PROV_HANDLE_BASE) return false;
        const idx = hprov - PROV_HANDLE_BASE;
        if (idx >= MAX_CRYPTO_PROVS) return false;
        g_crypto_lock.lock();
        const ok = g_crypto_provs[idx].in_use;
        g_crypto_lock.unlock();
        if (!ok) return false;
    }
    if (len > 0) fillCryptoRandom(b[0..len]);
    return true;
}

pub fn cryptCreateHash(hprov: HCRYPTPROV, alg_id: ALG_ID, out_hash: ?*HCRYPTHASH) bool {
    const out = out_hash orelse return false;
    if (hprov < PROV_HANDLE_BASE) return false;
    const pidx = hprov - PROV_HANDLE_BASE;
    if (pidx >= MAX_CRYPTO_PROVS) return false;

    const initial: HashState = switch (alg_id) {
        CALG_MD5 => .{ .md5 = std.crypto.hash.Md5.init(.{}) },
        CALG_SHA1 => .{ .sha1 = std.crypto.hash.Sha1.init(.{}) },
        CALG_SHA_256 => .{ .sha256 = std.crypto.hash.sha2.Sha256.init(.{}) },
        CALG_SHA_384 => .{ .sha384 = std.crypto.hash.sha2.Sha384.init(.{}) },
        CALG_SHA_512 => .{ .sha512 = std.crypto.hash.sha2.Sha512.init(.{}) },
        else => return false,
    };

    g_crypto_lock.lock();
    defer g_crypto_lock.unlock();
    if (!g_crypto_provs[pidx].in_use) return false;

    for (&g_crypto_hashes, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{ .in_use = true, .alg_id = alg_id, .state = initial };
            out.* = HASH_HANDLE_BASE + i;
            return true;
        }
    }
    return false;
}

pub fn cryptHashData(hhash: HCRYPTHASH, data: ?[*]const u8, data_len: DWORD) bool {
    if (hhash < HASH_HANDLE_BASE) return false;
    const idx = hhash - HASH_HANDLE_BASE;
    if (idx >= MAX_CRYPTO_HASHES) return false;
    if (data_len > 0 and data == null) return false;

    g_crypto_lock.lock();
    defer g_crypto_lock.unlock();
    const slot = &g_crypto_hashes[idx];
    if (!slot.in_use) return false;
    if (data_len == 0) return true;
    const slice = data.?[0..data_len];

    switch (slot.state) {
        .md5 => |*h| h.update(slice),
        .sha1 => |*h| h.update(slice),
        .sha256 => |*h| h.update(slice),
        .sha384 => |*h| h.update(slice),
        .sha512 => |*h| h.update(slice),
        .none => return false,
    }
    return true;
}

pub fn cryptGetHashParam(hhash: HCRYPTHASH, param: DWORD, out_data: ?[*]u8, data_len: ?*DWORD) bool {
    const dl = data_len orelse return false;
    if (hhash < HASH_HANDLE_BASE) return false;
    const idx = hhash - HASH_HANDLE_BASE;
    if (idx >= MAX_CRYPTO_HASHES) return false;

    g_crypto_lock.lock();
    defer g_crypto_lock.unlock();
    const slot = &g_crypto_hashes[idx];
    if (!slot.in_use) return false;

    const digest_size: DWORD = switch (slot.state) {
        .md5 => 16,
        .sha1 => 20,
        .sha256 => 32,
        .sha384 => 48,
        .sha512 => 64,
        .none => return false,
    };

    switch (param) {
        HP_ALGID => {
            if (out_data == null or dl.* < 4) {
                dl.* = 4;
                return out_data == null;
            }
            std.mem.writeInt(u32, out_data.?[0..4], slot.alg_id, .little);
            dl.* = 4;
            return true;
        },
        HP_HASHSIZE => {
            if (out_data == null or dl.* < 4) {
                dl.* = 4;
                return out_data == null;
            }
            std.mem.writeInt(u32, out_data.?[0..4], digest_size, .little);
            dl.* = 4;
            return true;
        },
        HP_HASHVAL => {
            if (out_data == null) {
                dl.* = digest_size;
                return true;
            }
            if (dl.* < digest_size) {
                dl.* = digest_size;
                return false;
            }
            // Finalize a copy so callers may query HP_HASHVAL safely
            var digest: [64]u8 = @splat(0);
            switch (slot.state) {
                .md5 => |h| {
                    var copy = h;
                    copy.final(digest[0..16]);
                },
                .sha1 => |h| {
                    var copy = h;
                    copy.final(digest[0..20]);
                },
                .sha256 => |h| {
                    var copy = h;
                    copy.final(digest[0..32]);
                },
                .sha384 => |h| {
                    var copy = h;
                    copy.final(digest[0..48]);
                },
                .sha512 => |h| {
                    var copy = h;
                    copy.final(digest[0..64]);
                },
                .none => return false,
            }
            @memcpy(out_data.?[0..digest_size], digest[0..digest_size]);
            dl.* = digest_size;
            return true;
        },
        else => return false,
    }
}

pub fn cryptDuplicateHash(hhash: HCRYPTHASH, out_hash: ?*HCRYPTHASH) bool {
    const out = out_hash orelse return false;
    if (hhash < HASH_HANDLE_BASE) return false;
    const idx = hhash - HASH_HANDLE_BASE;
    if (idx >= MAX_CRYPTO_HASHES) return false;
    g_crypto_lock.lock();
    defer g_crypto_lock.unlock();
    if (!g_crypto_hashes[idx].in_use) return false;
    for (&g_crypto_hashes, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = g_crypto_hashes[idx];
            out.* = HASH_HANDLE_BASE + i;
            return true;
        }
    }
    return false;
}

pub fn cryptDestroyHash(hhash: HCRYPTHASH) bool {
    if (hhash < HASH_HANDLE_BASE) return false;
    const idx = hhash - HASH_HANDLE_BASE;
    if (idx >= MAX_CRYPTO_HASHES) return false;
    g_crypto_lock.lock();
    defer g_crypto_lock.unlock();
    if (!g_crypto_hashes[idx].in_use) return false;
    g_crypto_hashes[idx] = .{};
    return true;
}

pub fn cryptGenKey(hprov: HCRYPTPROV, alg_id: ALG_ID, out_key: ?*HCRYPTKEY) bool {
    const out = out_key orelse return false;
    if (hprov < PROV_HANDLE_BASE) return false;
    const pidx = hprov - PROV_HANDLE_BASE;
    if (pidx >= MAX_CRYPTO_PROVS) return false;

    var key_material: [64]u8 = @splat(0);
    fillCryptoRandom(&key_material);

    g_crypto_lock.lock();
    defer g_crypto_lock.unlock();
    if (!g_crypto_provs[pidx].in_use) return false;
    for (&g_crypto_keys, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .alg_id = alg_id,
                .key_len = if (alg_id == CALG_AES_128) 16 else 32,
                .key_bytes = key_material,
            };
            out.* = KEY_HANDLE_BASE + i;
            return true;
        }
    }
    return false;
}

pub fn cryptDestroyKey(hkey: HCRYPTKEY) bool {
    if (hkey < KEY_HANDLE_BASE) return false;
    const idx = hkey - KEY_HANDLE_BASE;
    if (idx >= MAX_CRYPTO_KEYS) return false;
    g_crypto_lock.lock();
    defer g_crypto_lock.unlock();
    if (!g_crypto_keys[idx].in_use) return false;
    @memset(&g_crypto_keys[idx].key_bytes, 0);
    g_crypto_keys[idx].in_use = false;
    return true;
}

// --- Legacy advapi32 MD5Init/Update/Final & A_SHAInit/Update/Final ---

pub const MD5_CTX = extern struct {
    i: [2]u32,
    buf: [4]u32,
    in: [64]u8,
    digest: [16]u8,
};

fn md5Transform(state: *[4]u32, block: *const [64]u8) void {
    const k = [64]u32{
        0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
        0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be, 0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
        0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
        0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
        0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c, 0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
        0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
        0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
        0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1, 0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
    };
    const s = [64]u5{
        7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
        5, 9,  14, 20, 5, 9,  14, 20, 5, 9,  14, 20, 5, 9,  14, 20,
        4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
        6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
    };
    var m: [16]u32 = undefined;
    for (0..16) |idx| m[idx] = std.mem.readInt(u32, block[idx * 4 ..][0..4], .little);
    var a = state[0];
    var b = state[1];
    var c = state[2];
    var d = state[3];
    for (0..64) |idx| {
        var f: u32 = undefined;
        var g: usize = undefined;
        if (idx < 16) {
            f = (b & c) | ((~b) & d);
            g = idx;
        } else if (idx < 32) {
            f = (d & b) | ((~d) & c);
            g = (5 * idx + 1) % 16;
        } else if (idx < 48) {
            f = b ^ c ^ d;
            g = (3 * idx + 5) % 16;
        } else {
            f = c ^ (b | (~d));
            g = (7 * idx) % 16;
        }
        const tmp = d;
        d = c;
        c = b;
        b = b +% std.math.rotl(u32, a +% f +% k[idx] +% m[g], s[idx]);
        a = tmp;
    }
    state[0] +%= a;
    state[1] +%= b;
    state[2] +%= c;
    state[3] +%= d;
}

pub fn md5Init(ctx: ?*MD5_CTX) void {
    const c = ctx orelse return;
    c.i = .{ 0, 0 };
    c.buf = .{ 0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476 };
    @memset(&c.in, 0);
    @memset(&c.digest, 0);
}

pub fn md5Update(ctx: ?*MD5_CTX, input: ?[*]const u8, len: u32) void {
    const c = ctx orelse return;
    if (len == 0) return;
    const data = input orelse return;
    var index: usize = (c.i[0] >> 3) & 0x3F;
    const bit_lo = c.i[0] +% (len << 3);
    if (bit_lo < c.i[0]) c.i[1] +%= 1;
    c.i[0] = bit_lo;
    c.i[1] +%= len >> 29;

    var off: usize = 0;
    const total: usize = len;
    if (index > 0) {
        const take: usize = @min(64 - index, total);
        @memcpy(c.in[index .. index + take], data[0..take]);
        index += take;
        off += take;
        if (index == 64) {
            md5Transform(&c.buf, &c.in);
            index = 0;
        }
    }
    while (off + 64 <= total) : (off += 64) {
        md5Transform(&c.buf, data[off .. off + 64][0..64]);
    }
    if (off < total) {
        @memcpy(c.in[0 .. total - off], data[off..total]);
    }
}

pub fn md5Final(ctx: ?*MD5_CTX) void {
    const c = ctx orelse return;
    var bits: [8]u8 = undefined;
    std.mem.writeInt(u32, bits[0..4], c.i[0], .little);
    std.mem.writeInt(u32, bits[4..8], c.i[1], .little);
    const index: usize = (c.i[0] >> 3) & 0x3F;
    const pad_len: u32 = if (index < 56) @intCast(56 - index) else @intCast(120 - index);
    var pad: [64]u8 = @splat(0);
    pad[0] = 0x80;
    md5Update(c, &pad, pad_len);
    md5Update(c, &bits, 8);
    for (0..4) |idx| {
        std.mem.writeInt(u32, c.digest[idx * 4 ..][0..4], c.buf[idx], .little);
    }
}

pub const A_SHA_CTX = extern struct {
    buffer: [64]u8,
    state: [5]u32,
    count: [2]u32,
};

fn sha1Transform(state: *[5]u32, block: *const [64]u8) void {
    var w: [80]u32 = undefined;
    for (0..16) |i| w[i] = std.mem.readInt(u32, block[i * 4 ..][0..4], .big);
    for (16..80) |i| w[i] = std.math.rotl(u32, w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
    var a = state[0];
    var b = state[1];
    var c = state[2];
    var d = state[3];
    var e = state[4];
    for (0..80) |i| {
        var f: u32 = undefined;
        var k: u32 = undefined;
        if (i < 20) {
            f = (b & c) | ((~b) & d);
            k = 0x5A827999;
        } else if (i < 40) {
            f = b ^ c ^ d;
            k = 0x6ED9EBA1;
        } else if (i < 60) {
            f = (b & c) | (b & d) | (c & d);
            k = 0x8F1BBCDC;
        } else {
            f = b ^ c ^ d;
            k = 0xCA62C1D6;
        }
        const temp = std.math.rotl(u32, a, 5) +% f +% e +% k +% w[i];
        e = d;
        d = c;
        c = std.math.rotl(u32, b, 30);
        b = a;
        a = temp;
    }
    state[0] +%= a;
    state[1] +%= b;
    state[2] +%= c;
    state[3] +%= d;
    state[4] +%= e;
}

pub fn shaInit(ctx: ?*A_SHA_CTX) void {
    const c = ctx orelse return;
    c.state = .{ 0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0 };
    c.count = .{ 0, 0 };
    @memset(&c.buffer, 0);
}

pub fn shaUpdate(ctx: ?*A_SHA_CTX, input: ?[*]const u8, len: u32) void {
    const c = ctx orelse return;
    if (len == 0) return;
    const data = input orelse return;
    var index: usize = (c.count[0] >> 3) & 0x3F;
    const bit_lo = c.count[0] +% (len << 3);
    if (bit_lo < c.count[0]) c.count[1] +%= 1;
    c.count[0] = bit_lo;
    c.count[1] +%= len >> 29;

    var off: usize = 0;
    const total: usize = len;
    if (index > 0) {
        const take: usize = @min(64 - index, total);
        @memcpy(c.buffer[index .. index + take], data[0..take]);
        index += take;
        off += take;
        if (index == 64) {
            sha1Transform(&c.state, &c.buffer);
            index = 0;
        }
    }
    while (off + 64 <= total) : (off += 64) {
        sha1Transform(&c.state, data[off .. off + 64][0..64]);
    }
    if (off < total) {
        @memcpy(c.buffer[0 .. total - off], data[off..total]);
    }
}

pub fn shaFinal(ctx: ?*A_SHA_CTX, out_digest: ?[*]u8) void {
    const c = ctx orelse return;
    const out = out_digest orelse return;
    var bits: [8]u8 = undefined;
    std.mem.writeInt(u32, bits[0..4], c.count[1], .big);
    std.mem.writeInt(u32, bits[4..8], c.count[0], .big);
    const index: usize = (c.count[0] >> 3) & 0x3F;
    const pad_len: u32 = if (index < 56) @intCast(56 - index) else @intCast(120 - index);
    var pad: [64]u8 = @splat(0);
    pad[0] = 0x80;
    shaUpdate(c, &pad, pad_len);
    shaUpdate(c, &bits, 8);
    for (0..5) |i| {
        std.mem.writeInt(u32, out[i * 4 ..][0..4], c.state[i], .big);
    }
}

// ============================================================================
// 7. Credential Manager & Local Security Authority (LSA)
// ============================================================================

pub const FILETIME = extern struct {
    low_date_time: DWORD,
    high_date_time: DWORD,
};

pub const CREDENTIALA = extern struct {
    flags: DWORD,
    cred_type: DWORD,
    target_name: ?[*:0]u8,
    comment: ?[*:0]u8,
    last_written: FILETIME,
    credential_blob_size: DWORD,
    credential_blob: ?[*]u8,
    persist: DWORD,
    attribute_count: DWORD,
    attributes: ?*anyopaque,
    target_alias: ?[*:0]u8,
    user_name: ?[*:0]u8,
};

pub const CREDENTIALW = extern struct {
    flags: DWORD,
    cred_type: DWORD,
    target_name: ?[*:0]u16,
    comment: ?[*:0]u16,
    last_written: FILETIME,
    credential_blob_size: DWORD,
    credential_blob: ?[*]u8,
    persist: DWORD,
    attribute_count: DWORD,
    attributes: ?*anyopaque,
    target_alias: ?[*:0]u16,
    user_name: ?[*:0]u16,
};

const MAX_CREDS: usize = 32;

const CredEntry = struct {
    used: bool = false,
    flags: DWORD = 0,
    cred_type: DWORD = 1,
    persist: DWORD = 2,
    target_len: u8 = 0,
    target_name: [96]u8 = @splat(0),
    user_len: u8 = 0,
    user_name: [64]u8 = @splat(0),
    comment_len: u8 = 0,
    comment: [64]u8 = @splat(0),
    blob_len: u16 = 0,
    blob: [256]u8 = @splat(0),
};

const CredViewSlot = struct {
    in_use: bool = false,
    is_wide: bool = false,
    cred_a: CREDENTIALA = std.mem.zeroes(CREDENTIALA),
    cred_w: CREDENTIALW = std.mem.zeroes(CREDENTIALW),
    target_a: [97]u8 = @splat(0),
    user_a: [65]u8 = @splat(0),
    comment_a: [65]u8 = @splat(0),
    target_w: [97]u16 = @splat(0),
    user_w: [65]u16 = @splat(0),
    comment_w: [65]u16 = @splat(0),
    blob: [256]u8 = @splat(0),
};

const CredEnumPool = struct {
    in_use: bool = false,
    ptrs: [MAX_CREDS]?*anyopaque = @splat(null),
    slots: [MAX_CREDS]CredViewSlot = @splat(.{}),
};

var g_cred_lock: SpinLock = .{};
var g_creds: [MAX_CREDS]CredEntry = @splat(.{});
var g_cred_views: [16]CredViewSlot = @splat(.{});
var g_cred_enum_pool: CredEnumPool = .{};

fn populateCredView(slot: *CredViewSlot, e: *const CredEntry, is_wide: bool) *anyopaque {
    slot.in_use = true;
    slot.is_wide = is_wide;
    @memcpy(slot.blob[0..e.blob_len], e.blob[0..e.blob_len]);
    if (is_wide) {
        _ = utf16.asciiToUtf16Buf(e.target_name[0..e.target_len], &slot.target_w);
        _ = utf16.asciiToUtf16Buf(e.user_name[0..e.user_len], &slot.user_w);
        _ = utf16.asciiToUtf16Buf(e.comment[0..e.comment_len], &slot.comment_w);
        slot.cred_w = .{
            .flags = e.flags,
            .cred_type = e.cred_type,
            .target_name = @ptrCast(&slot.target_w[0]),
            .comment = if (e.comment_len > 0) @ptrCast(&slot.comment_w[0]) else null,
            .last_written = .{ .low_date_time = 0, .high_date_time = 0 },
            .credential_blob_size = e.blob_len,
            .credential_blob = if (e.blob_len > 0) &slot.blob else null,
            .persist = e.persist,
            .attribute_count = 0,
            .attributes = null,
            .target_alias = null,
            .user_name = if (e.user_len > 0) @ptrCast(&slot.user_w[0]) else null,
        };
        return @ptrCast(&slot.cred_w);
    } else {
        @memcpy(slot.target_a[0..e.target_len], e.target_name[0..e.target_len]);
        slot.target_a[e.target_len] = 0;
        @memcpy(slot.user_a[0..e.user_len], e.user_name[0..e.user_len]);
        slot.user_a[e.user_len] = 0;
        @memcpy(slot.comment_a[0..e.comment_len], e.comment[0..e.comment_len]);
        slot.comment_a[e.comment_len] = 0;
        slot.cred_a = .{
            .flags = e.flags,
            .cred_type = e.cred_type,
            .target_name = @ptrCast(&slot.target_a[0]),
            .comment = if (e.comment_len > 0) @ptrCast(&slot.comment_a[0]) else null,
            .last_written = .{ .low_date_time = 0, .high_date_time = 0 },
            .credential_blob_size = e.blob_len,
            .credential_blob = if (e.blob_len > 0) &slot.blob else null,
            .persist = e.persist,
            .attribute_count = 0,
            .attributes = null,
            .target_alias = null,
            .user_name = if (e.user_len > 0) @ptrCast(&slot.user_a[0]) else null,
        };
        return @ptrCast(&slot.cred_a);
    }
}

pub fn credWriteAscii(
    flags: DWORD,
    cred_type: DWORD,
    target: []const u8,
    user: []const u8,
    comment: []const u8,
    blob: []const u8,
    persist: DWORD,
) bool {
    if (target.len == 0 or blob.len > 256) return false;
    g_cred_lock.lock();
    defer g_cred_lock.unlock();

    for (&g_creds) |*e| {
        if (e.used and e.cred_type == cred_type and utf16.eqlAsciiIgnoreCase(e.target_name[0..e.target_len], target)) {
            e.flags = flags;
            e.persist = persist;
            const un: usize = @min(user.len, e.user_name.len);
            @memcpy(e.user_name[0..un], user[0..un]);
            e.user_len = @intCast(un);
            const cn: usize = @min(comment.len, e.comment.len);
            @memcpy(e.comment[0..cn], comment[0..cn]);
            e.comment_len = @intCast(cn);
            const bn: usize = @min(blob.len, e.blob.len);
            @memcpy(e.blob[0..bn], blob[0..bn]);
            e.blob_len = @intCast(bn);
            return true;
        }
    }
    for (&g_creds) |*e| {
        if (!e.used) {
            e.* = .{ .used = true, .flags = flags, .cred_type = cred_type, .persist = persist };
            const tn: usize = @min(target.len, e.target_name.len);
            @memcpy(e.target_name[0..tn], target[0..tn]);
            e.target_len = @intCast(tn);
            const un: usize = @min(user.len, e.user_name.len);
            @memcpy(e.user_name[0..un], user[0..un]);
            e.user_len = @intCast(un);
            const cn: usize = @min(comment.len, e.comment.len);
            @memcpy(e.comment[0..cn], comment[0..cn]);
            e.comment_len = @intCast(cn);
            const bn: usize = @min(blob.len, e.blob.len);
            @memcpy(e.blob[0..bn], blob[0..bn]);
            e.blob_len = @intCast(bn);
            return true;
        }
    }
    return false;
}

pub fn credReadAscii(target: []const u8, cred_type: DWORD, is_wide: bool, out_cred: ?*?*anyopaque) bool {
    const out = out_cred orelse return false;
    g_cred_lock.lock();
    defer g_cred_lock.unlock();
    for (&g_creds) |*e| {
        if (e.used and e.cred_type == cred_type and utf16.eqlAsciiIgnoreCase(e.target_name[0..e.target_len], target)) {
            for (&g_cred_views) |*v| {
                if (!v.in_use) {
                    out.* = populateCredView(v, e, is_wide);
                    return true;
                }
            }
            out.* = populateCredView(&g_cred_views[0], e, is_wide);
            return true;
        }
    }
    return false;
}

pub fn credDeleteAscii(target: []const u8, cred_type: DWORD) bool {
    g_cred_lock.lock();
    defer g_cred_lock.unlock();
    for (&g_creds) |*e| {
        if (e.used and e.cred_type == cred_type and utf16.eqlAsciiIgnoreCase(e.target_name[0..e.target_len], target)) {
            e.used = false;
            return true;
        }
    }
    return false;
}

fn matchSimpleWildcard(pattern: []const u8, text: []const u8) bool {
    if (pattern.len == 0 or (pattern.len == 1 and pattern[0] == '*')) return true;
    if (pattern[pattern.len - 1] == '*') {
        const prefix = pattern[0 .. pattern.len - 1];
        if (text.len < prefix.len) return false;
        return utf16.eqlAsciiIgnoreCase(text[0..prefix.len], prefix);
    }
    return utf16.eqlAsciiIgnoreCase(text, pattern);
}

pub fn credEnumerateAscii(filter: []const u8, is_wide: bool, out_count: ?*DWORD, out_creds: ?*?*?*anyopaque) bool {
    const cnt = out_count orelse return false;
    const out = out_creds orelse return false;
    g_cred_lock.lock();
    defer g_cred_lock.unlock();
    var matched: usize = 0;
    for (&g_creds) |*e| {
        if (e.used and matchSimpleWildcard(filter, e.target_name[0..e.target_len])) {
            g_cred_enum_pool.ptrs[matched] = populateCredView(&g_cred_enum_pool.slots[matched], e, is_wide);
            matched += 1;
        }
    }
    if (matched == 0) {
        cnt.* = 0;
        out.* = null;
        return false;
    }
    g_cred_enum_pool.in_use = true;
    cnt.* = @intCast(matched);
    out.* = @ptrCast(&g_cred_enum_pool.ptrs[0]);
    return true;
}

pub fn credFree(buf: ?*anyopaque) void {
    const p = buf orelse return;
    const addr = @intFromPtr(p);
    g_cred_lock.lock();
    defer g_cred_lock.unlock();
    if (addr == @intFromPtr(&g_cred_enum_pool.ptrs[0])) {
        g_cred_enum_pool.in_use = false;
        return;
    }
    for (&g_cred_views) |*v| {
        if (v.in_use and (addr == @intFromPtr(&v.cred_a) or addr == @intFromPtr(&v.cred_w))) {
            v.in_use = false;
            return;
        }
    }
}

// --- LSA ---

pub const LSA_UNICODE_STRING = extern struct {
    length: u16,
    maximum_length: u16,
    buffer: ?[*]u16,
};

pub const LSA_TRUST_INFORMATION = extern struct {
    name: LSA_UNICODE_STRING,
    sid: ?*anyopaque,
};

pub const LSA_REFERENCED_DOMAIN_LIST = extern struct {
    entries: u32,
    domains: ?[*]LSA_TRUST_INFORMATION,
};

pub const LSA_TRANSLATED_SID = extern struct {
    use: u32,
    relative_id: u32,
    domain_index: i32,
};

pub const LSA_TRANSLATED_SID2 = extern struct {
    use: u32,
    sid: ?*anyopaque,
    domain_index: i32,
    flags: u32,
};

pub const LSA_TRANSLATED_NAME = extern struct {
    use: u32,
    name: LSA_UNICODE_STRING,
    domain_index: i32,
};

const MAX_LSA_POLICIES: usize = 16;
const LSA_HANDLE_BASE: LSA_HANDLE = 0x5B00_0001;
var g_lsa_lock: SpinLock = .{};
var g_lsa_policies: [MAX_LSA_POLICIES]bool = @splat(false);

var g_lsa_dom_name_w: [16]u16 = .{ 'V', 'O', 'D', 'K', 'A', 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 };
var g_lsa_dom_info: [1]LSA_TRUST_INFORMATION = .{.{
    .name = .{ .length = 10, .maximum_length = 12, .buffer = null },
    .sid = null,
}};
var g_lsa_dom_list: LSA_REFERENCED_DOMAIN_LIST = .{ .entries = 1, .domains = null };
var g_lsa_sids1: [16]LSA_TRANSLATED_SID = @splat(.{ .use = 8, .relative_id = 0, .domain_index = -1 });
var g_lsa_sids2: [16]LSA_TRANSLATED_SID2 = @splat(.{ .use = 8, .sid = null, .domain_index = -1, .flags = 0 });
var g_lsa_names: [16]LSA_TRANSLATED_NAME = @splat(.{
    .use = 8,
    .name = .{ .length = 0, .maximum_length = 0, .buffer = null },
    .domain_index = -1,
});
var g_lsa_name_bufs: [16][64]u16 = @splat(@splat(0));

pub fn lsaOpenPolicy(out_handle: ?*LSA_HANDLE) NTSTATUS {
    const out = out_handle orelse return STATUS_INVALID_PARAMETER;
    g_lsa_lock.lock();
    defer g_lsa_lock.unlock();
    for (&g_lsa_policies, 0..) |*used, i| {
        if (!used.*) {
            used.* = true;
            out.* = LSA_HANDLE_BASE + i;
            return STATUS_SUCCESS;
        }
    }
    return STATUS_NO_MEMORY;
}

pub fn lsaClose(h: LSA_HANDLE) NTSTATUS {
    if (h < LSA_HANDLE_BASE) return STATUS_INVALID_HANDLE;
    const idx = h - LSA_HANDLE_BASE;
    if (idx >= MAX_LSA_POLICIES) return STATUS_INVALID_HANDLE;
    g_lsa_lock.lock();
    defer g_lsa_lock.unlock();
    if (!g_lsa_policies[idx]) return STATUS_INVALID_HANDLE;
    g_lsa_policies[idx] = false;
    return STATUS_SUCCESS;
}

fn isValidLsaPolicyLocked(h: LSA_HANDLE) bool {
    if (h < LSA_HANDLE_BASE) return false;
    const idx = h - LSA_HANDLE_BASE;
    return idx < MAX_LSA_POLICIES and g_lsa_policies[idx];
}

pub fn lsaLookupNames(
    h: LSA_HANDLE,
    count: u32,
    names: ?[*]const LSA_UNICODE_STRING,
    out_domains: ?*?*LSA_REFERENCED_DOMAIN_LIST,
    out_sids: ?*?*LSA_TRANSLATED_SID,
) NTSTATUS {
    const nm = names orelse return STATUS_INVALID_PARAMETER;
    const doms = out_domains orelse return STATUS_INVALID_PARAMETER;
    const sids = out_sids orelse return STATUS_INVALID_PARAMETER;
    g_lsa_lock.lock();
    defer g_lsa_lock.unlock();
    if (!isValidLsaPolicyLocked(h)) return STATUS_INVALID_HANDLE;

    g_lsa_dom_info[0].name.buffer = &g_lsa_dom_name_w;
    g_lsa_dom_info[0].sid = &g_default_user_sid;
    g_lsa_dom_list = .{ .entries = 1, .domains = &g_lsa_dom_info };

    const n: usize = @min(@as(usize, count), g_lsa_sids1.len);
    var mapped: usize = 0;
    for (0..n) |i| {
        var abuf: [128]u8 = @splat(0);
        const wlen: usize = nm[i].length / 2;
        const an = if (nm[i].buffer) |b| utf16.utf16ToAsciiBuf(b[0..wlen], &abuf) else 0;
        if (findAccountByName(abuf[0..an])) |rec| {
            const sub_cnt = rec.sid_bytes[1];
            const rid = if (sub_cnt > 0) std.mem.readInt(u32, rec.sid_bytes[8 + (@as(usize, sub_cnt) - 1) * 4 ..][0..4], .little) else 0;
            g_lsa_sids1[i] = .{ .use = rec.sid_use, .relative_id = rid, .domain_index = 0 };
            mapped += 1;
        } else {
            g_lsa_sids1[i] = .{ .use = 8, .relative_id = 0, .domain_index = -1 };
        }
    }
    doms.* = &g_lsa_dom_list;
    sids.* = &g_lsa_sids1[0];
    if (mapped == 0 and n > 0) return STATUS_NONE_MAPPED;
    if (mapped < n) return STATUS_SOME_NOT_MAPPED;
    return STATUS_SUCCESS;
}

pub fn lsaLookupNames2(
    h: LSA_HANDLE,
    count: u32,
    names: ?[*]const LSA_UNICODE_STRING,
    out_domains: ?*?*LSA_REFERENCED_DOMAIN_LIST,
    out_sids: ?*?*LSA_TRANSLATED_SID2,
) NTSTATUS {
    const nm = names orelse return STATUS_INVALID_PARAMETER;
    const doms = out_domains orelse return STATUS_INVALID_PARAMETER;
    const sids = out_sids orelse return STATUS_INVALID_PARAMETER;
    g_lsa_lock.lock();
    defer g_lsa_lock.unlock();
    if (!isValidLsaPolicyLocked(h)) return STATUS_INVALID_HANDLE;

    g_lsa_dom_info[0].name.buffer = &g_lsa_dom_name_w;
    g_lsa_dom_info[0].sid = &g_default_user_sid;
    g_lsa_dom_list = .{ .entries = 1, .domains = &g_lsa_dom_info };

    const n: usize = @min(@as(usize, count), g_lsa_sids2.len);
    var mapped: usize = 0;
    for (0..n) |i| {
        var abuf: [128]u8 = @splat(0);
        const wlen: usize = nm[i].length / 2;
        const an = if (nm[i].buffer) |b| utf16.utf16ToAsciiBuf(b[0..wlen], &abuf) else 0;
        if (findAccountByName(abuf[0..an])) |rec| {
            g_lsa_sids2[i] = .{
                .use = rec.sid_use,
                .sid = @ptrCast(@constCast(rec.sid_bytes.ptr)),
                .domain_index = 0,
                .flags = 0,
            };
            mapped += 1;
        } else {
            g_lsa_sids2[i] = .{ .use = 8, .sid = null, .domain_index = -1, .flags = 0 };
        }
    }
    doms.* = &g_lsa_dom_list;
    sids.* = &g_lsa_sids2[0];
    if (mapped == 0 and n > 0) return STATUS_NONE_MAPPED;
    if (mapped < n) return STATUS_SOME_NOT_MAPPED;
    return STATUS_SUCCESS;
}

pub fn lsaLookupSids(
    h: LSA_HANDLE,
    count: u32,
    sids_in: ?[*]const ?*const anyopaque,
    out_domains: ?*?*LSA_REFERENCED_DOMAIN_LIST,
    out_names: ?*?*LSA_TRANSLATED_NAME,
) NTSTATUS {
    const sin = sids_in orelse return STATUS_INVALID_PARAMETER;
    const doms = out_domains orelse return STATUS_INVALID_PARAMETER;
    const names = out_names orelse return STATUS_INVALID_PARAMETER;
    g_lsa_lock.lock();
    defer g_lsa_lock.unlock();
    if (!isValidLsaPolicyLocked(h)) return STATUS_INVALID_HANDLE;

    g_lsa_dom_info[0].name.buffer = &g_lsa_dom_name_w;
    g_lsa_dom_info[0].sid = &g_default_user_sid;
    g_lsa_dom_list = .{ .entries = 1, .domains = &g_lsa_dom_info };

    const n: usize = @min(@as(usize, count), g_lsa_names.len);
    var mapped: usize = 0;
    for (0..n) |i| {
        if (findAccountBySid(sin[i])) |rec| {
            const wn = utf16.asciiToUtf16Buf(rec.name, &g_lsa_name_bufs[i]);
            g_lsa_names[i] = .{
                .use = rec.sid_use,
                .name = .{
                    .length = @intCast(wn * 2),
                    .maximum_length = @intCast((wn + 1) * 2),
                    .buffer = &g_lsa_name_bufs[i],
                },
                .domain_index = 0,
            };
            mapped += 1;
        } else {
            g_lsa_names[i] = .{
                .use = 8,
                .name = .{ .length = 0, .maximum_length = 0, .buffer = null },
                .domain_index = -1,
            };
        }
    }
    doms.* = &g_lsa_dom_list;
    names.* = &g_lsa_names[0];
    if (mapped == 0 and n > 0) return STATUS_NONE_MAPPED;
    if (mapped < n) return STATUS_SOME_NOT_MAPPED;
    return STATUS_SUCCESS;
}

pub fn lsaNtStatusToWinError(status: NTSTATUS) ULONG {
    return switch (status) {
        STATUS_SUCCESS => @intCast(ERROR_SUCCESS),
        STATUS_NOT_IMPLEMENTED => @intCast(ERROR_INVALID_FUNCTION),
        STATUS_INVALID_HANDLE => @intCast(ERROR_INVALID_HANDLE),
        STATUS_INVALID_PARAMETER => @intCast(ERROR_INVALID_PARAMETER),
        STATUS_NO_MEMORY => @intCast(ERROR_NOT_ENOUGH_MEMORY),
        STATUS_ACCESS_DENIED => @intCast(ERROR_ACCESS_DENIED),
        STATUS_BUFFER_TOO_SMALL => @intCast(ERROR_INSUFFICIENT_BUFFER),
        STATUS_OBJECT_NAME_NOT_FOUND => @intCast(ERROR_FILE_NOT_FOUND),
        STATUS_NONE_MAPPED => @intCast(ERROR_NONE_MAPPED),
        STATUS_SOME_NOT_MAPPED => @intCast(ERROR_SUCCESS),
        else => @intCast(ERROR_INVALID_PARAMETER),
    };
}

// ============================================================================
// Unit Tests
// ============================================================================

test "sec_core SID, ACL, and Security Descriptor round-trip" {
    var admin_sid: [32]u8 align(4) = @splat(0);
    var admin_cb: u32 = admin_sid.len;
    try std.testing.expect(createWellKnownSid(WinBuiltinAdministratorsSid, null, &admin_sid, &admin_cb));
    try std.testing.expectEqual(@as(u32, 16), admin_cb);
    try std.testing.expect(isValidSid(&admin_sid));

    var sid_str: ?[*:0]u8 = null;
    try std.testing.expect(convertSidToStringSidA(&admin_sid, &sid_str));
    try std.testing.expectEqualStrings("S-1-5-32-544", std.mem.span(sid_str.?));

    var parsed_sid: ?*anyopaque = null;
    try std.testing.expect(convertStringSidToSidA("S-1-5-32-544", &parsed_sid));
    try std.testing.expect(equalSid(&admin_sid, parsed_sid));
    _ = freeSid(parsed_sid);

    var users_sid: [32]u8 align(4) = @splat(0);
    var users_cb: u32 = users_sid.len;
    try std.testing.expect(createWellKnownSid(WinBuiltinUsersSid, null, &users_sid, &users_cb));
    try std.testing.expect(equalPrefixSid(&admin_sid, &users_sid));
    try std.testing.expect(!equalSid(&admin_sid, &users_sid));

    // ACL + ACE
    var acl_buf: [128]u8 align(4) = @splat(0);
    try std.testing.expect(initializeAcl(&acl_buf, acl_buf.len, ACL_REVISION));
    try std.testing.expect(isValidAcl(&acl_buf));
    try std.testing.expect(addAccessAllowedAce(&acl_buf, ACL_REVISION, 0x10000000, &admin_sid));
    try std.testing.expect(addAccessDeniedAce(&acl_buf, ACL_REVISION, 0x40000000, &users_sid));

    var size_info: ACL_SIZE_INFORMATION = undefined;
    try std.testing.expect(getAclInformation(&acl_buf, &size_info, @sizeOf(ACL_SIZE_INFORMATION), AclSizeInformation));
    try std.testing.expectEqual(@as(u32, 2), size_info.ace_count);

    var ace0: ?*anyopaque = null;
    try std.testing.expect(getAce(&acl_buf, 0, &ace0));
    const hdr0: *align(1) const ACE_HEADER = @ptrCast(ace0.?);
    try std.testing.expectEqual(ACCESS_ALLOWED_ACE_TYPE, hdr0.ace_type);

    // Absolute SD -> Self-Relative SD
    var sd: SECURITY_DESCRIPTOR = undefined;
    try std.testing.expect(initializeSecurityDescriptor(&sd, SECURITY_DESCRIPTOR_REVISION));
    try std.testing.expect(setSecurityDescriptorOwner(&sd, &admin_sid, false));
    try std.testing.expect(setSecurityDescriptorGroup(&sd, &users_sid, false));
    try std.testing.expect(setSecurityDescriptorDacl(&sd, true, @ptrCast(&acl_buf), false));
    try std.testing.expect(isValidSecurityDescriptor(&sd));

    var rel_buf: [256]u8 align(4) = @splat(0);
    var rel_len: u32 = rel_buf.len;
    try std.testing.expect(makeSelfRelativeSD(&sd, &rel_buf, &rel_len));
    try std.testing.expect(isValidSecurityDescriptor(&rel_buf));

    var rel_owner: ?*anyopaque = null;
    var def_flag: BOOL = 0;
    try std.testing.expect(getSecurityDescriptorOwner(&rel_buf, &rel_owner, &def_flag));
    try std.testing.expect(equalSid(&admin_sid, rel_owner));
}

test "sec_core Registry hierarchy, seeded keys, and A/W interop" {
    var cv_key: HKEY = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, regOpenKeyExAscii(HKEY_LOCAL_MACHINE, "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion", 0, &cv_key));
    defer _ = regCloseKey(cv_key);

    var prod: [64]u8 = @splat(0);
    var prod_len: DWORD = prod.len;
    var val_type: DWORD = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, regQueryValueExAscii(cv_key, "ProductName", &val_type, &prod, &prod_len, false));
    try std.testing.expectEqual(REG_SZ, val_type);
    try std.testing.expectEqualStrings("Windows 10", prod[0 .. prod_len - 1]);

    // By order of the Peaky Blinders: Shelby Company Ltd registry fixture
    var shelby_key: HKEY = 0;
    var disp: DWORD = 0;
    try std.testing.expectEqual(ERROR_SUCCESS, regCreateKeyExAscii(HKEY_CURRENT_USER, "Software\\ShelbyCompany\\Garrison", "", 0, &shelby_key, &disp));
    try std.testing.expectEqual(REG_CREATED_NEW_KEY, disp);
    defer _ = regCloseKey(shelby_key);

    try std.testing.expectEqual(ERROR_SUCCESS, regSetValueExAscii(shelby_key, "Director", REG_SZ, "Thomas Shelby".ptr, 14, false));

    // Read back via UTF-16LE (W)
    var wbuf: [64]u8 = @splat(0);
    var wlen: DWORD = wbuf.len;
    try std.testing.expectEqual(ERROR_SUCCESS, regQueryValueExAscii(shelby_key, "Director", &val_type, &wbuf, &wlen, true));
    try std.testing.expectEqual(@as(DWORD, 28), wlen);
    try std.testing.expectEqual(@as(u16, 'T'), std.mem.readInt(u16, wbuf[0..2], .little));
    try std.testing.expectEqual(@as(u16, 'y'), std.mem.readInt(u16, wbuf[24..26], .little));
    try std.testing.expectEqual(@as(u16, 0), std.mem.readInt(u16, wbuf[26..28], .little));

    try std.testing.expectEqual(ERROR_SUCCESS, regDeleteValueAscii(shelby_key, "Director"));
    try std.testing.expectEqual(ERROR_SUCCESS, regDeleteKeyAscii(HKEY_CURRENT_USER, "Software\\ShelbyCompany\\Garrison"));
}

test "sec_core SCM lifecycle and seeded services" {
    const scm = openSCManager(0xF003F);
    try std.testing.expect(scm != 0);
    defer _ = closeServiceHandle(scm);

    const rpcss = openServiceAscii(scm, "RpcSs", 0x0004);
    try std.testing.expect(rpcss != 0);
    var st: SERVICE_STATUS = undefined;
    try std.testing.expect(queryServiceStatus(rpcss, &st));
    try std.testing.expectEqual(SERVICE_RUNNING, st.current_state);
    try std.testing.expect(closeServiceHandle(rpcss));

    const svc = createServiceAscii(scm, "TolucaLakeSvc", "Silent Hill Fog Daemon", 0xF01FF, SERVICE_WIN32_OWN_PROCESS, SERVICE_DEMAND_START, SERVICE_ERROR_NORMAL, "C:\\Windows\\toluca.exe", "LocalSystem");
    try std.testing.expect(svc != 0);
    try std.testing.expect(startService(svc));
    try std.testing.expect(controlService(svc, SERVICE_CONTROL_PAUSE, &st));
    try std.testing.expectEqual(SERVICE_PAUSED, st.current_state);
    try std.testing.expect(controlService(svc, SERVICE_CONTROL_CONTINUE, &st));
    try std.testing.expectEqual(SERVICE_RUNNING, st.current_state);
    try std.testing.expect(controlService(svc, SERVICE_CONTROL_STOP, &st));
    try std.testing.expectEqual(SERVICE_STOPPED, st.current_state);
    try std.testing.expect(deleteService(svc));
    try std.testing.expect(closeServiceHandle(svc));
}

test "sec_core CryptoAPI SHA-256, SHA-1, MD5 NIST vectors and CSPRNG" {
    var prov: HCRYPTPROV = 0;
    try std.testing.expect(cryptAcquireContextAscii(&prov, "TestContainer", 24));
    defer _ = cryptReleaseContext(prov);

    // Real SHA-256("abc") = ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
    var h256: HCRYPTHASH = 0;
    try std.testing.expect(cryptCreateHash(prov, CALG_SHA_256, &h256));
    defer _ = cryptDestroyHash(h256);
    try std.testing.expect(cryptHashData(h256, "ab".ptr, 2));
    var h256_dup: HCRYPTHASH = 0;
    try std.testing.expect(cryptDuplicateHash(h256, &h256_dup));
    defer _ = cryptDestroyHash(h256_dup);
    try std.testing.expect(cryptHashData(h256_dup, "c".ptr, 1));

    var digest: [32]u8 = @splat(0);
    var dlen: DWORD = digest.len;
    try std.testing.expect(cryptGetHashParam(h256_dup, HP_HASHVAL, &digest, &dlen));
    try std.testing.expectEqual(@as(DWORD, 32), dlen);
    const expected_sha256 = [_]u8{
        0xba, 0x78, 0x16, 0xbf, 0x8f, 0x01, 0xcf, 0xea, 0x41, 0x41, 0x40, 0xde, 0x5d, 0xae, 0x22, 0x23,
        0xb0, 0x03, 0x61, 0xa3, 0x96, 0x17, 0x7a, 0x9c, 0xb4, 0x10, 0xff, 0x61, 0xf2, 0x00, 0x15, 0xad,
    };
    try std.testing.expectEqualSlices(u8, &expected_sha256, &digest);

    // Real MD5("abc") = 900150983cd24fb0d6963f7d28e17f72 via legacy MD5_CTX
    var md5_ctx: MD5_CTX = undefined;
    md5Init(&md5_ctx);
    md5Update(&md5_ctx, "abc".ptr, 3);
    md5Final(&md5_ctx);
    const expected_md5 = [_]u8{
        0x90, 0x01, 0x50, 0x98, 0x3c, 0xd2, 0x4f, 0xb0, 0xd6, 0x96, 0x3f, 0x7d, 0x28, 0xe1, 0x7f, 0x72,
    };
    try std.testing.expectEqualSlices(u8, &expected_md5, &md5_ctx.digest);

    // Real SHA-1("abc") = a9993e364706816aba3e25717850c26c9cd0d89d via A_SHA_CTX
    var sha_ctx: A_SHA_CTX = undefined;
    shaInit(&sha_ctx);
    shaUpdate(&sha_ctx, "abc".ptr, 3);
    var sha1_out: [20]u8 = @splat(0);
    shaFinal(&sha_ctx, &sha1_out);
    const expected_sha1 = [_]u8{
        0xa9, 0x99, 0x3e, 0x36, 0x47, 0x06, 0x81, 0x6a, 0xba, 0x3e,
        0x25, 0x71, 0x78, 0x50, 0xc2, 0x6c, 0x9c, 0xd0, 0xd8, 0x9d,
    };
    try std.testing.expectEqualSlices(u8, &expected_sha1, &sha1_out);

    // CSPRNG uniqueness
    var r1: [32]u8 = @splat(0);
    var r2: [32]u8 = @splat(0);
    try std.testing.expect(cryptGenRandom(prov, 32, &r1));
    try std.testing.expect(cryptGenRandom(prov, 32, &r2));
    try std.testing.expect(!std.mem.eql(u8, &r1, &r2));
}

test "sec_core Tokens, Privileges, ETW, Creds & LSA" {
    var luid1: LUID = undefined;
    var luid2: LUID = undefined;
    try std.testing.expect(allocateLocallyUniqueId(&luid1));
    try std.testing.expect(allocateLocallyUniqueId(&luid2));
    try std.testing.expect(luid1.low_part != luid2.low_part);

    var dbg_luid: LUID = undefined;
    try std.testing.expect(lookupPrivilegeValueAscii("SeDebugPrivilege", &dbg_luid));
    try std.testing.expectEqual(@as(u32, 20), dbg_luid.low_part);

    var tok: HANDLE = 0;
    try std.testing.expect(openProcessToken(0xFFFFFFFF, 0x000F01FF, &tok));
    defer _ = closeTokenHandle(tok);

    var elev: [4]u8 = @splat(0);
    var rl: u32 = 0;
    try std.testing.expect(getTokenInformation(tok, TokenElevation, &elev, 4, &rl));
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, &elev, .little));

    var is_admin: BOOL = 0;
    try std.testing.expect(checkTokenMembership(tok, &g_admin_sid, &is_admin));
    try std.testing.expectEqual(@as(BOOL, 1), is_admin);

    // Credentials round-trip
    try std.testing.expect(credWriteAscii(0, 1, "VodkaVault", "vodka", "session", "secret123", 2));
    var out_cred: ?*anyopaque = null;
    try std.testing.expect(credReadAscii("VodkaVault", 1, false, &out_cred));
    const ca: *const CREDENTIALA = @ptrCast(@alignCast(out_cred.?));
    try std.testing.expectEqual(@as(DWORD, 9), ca.credential_blob_size);
    credFree(out_cred);
    try std.testing.expect(credDeleteAscii("VodkaVault", 1));

    // LSA Policy
    var pol: LSA_HANDLE = 0;
    try std.testing.expectEqual(STATUS_SUCCESS, lsaOpenPolicy(&pol));
    try std.testing.expectEqual(@as(ULONG, 0), lsaNtStatusToWinError(STATUS_SUCCESS));
    try std.testing.expectEqual(STATUS_SUCCESS, lsaClose(pol));
}
