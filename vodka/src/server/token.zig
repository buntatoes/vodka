// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka NT Security Token, SID, LUID, Privilege, and DACL/ACE access-check engine.
// Implements standard NT SIDs (Everyone, Users, Administrators, LocalSystem),
// privilege enable/disable/check, primary & impersonation token duplication,
// and ordered Allow/Deny ACE evaluation.

const std = @import("std");

pub const MAX_SUB_AUTHORITIES: usize = 15;

pub const Luid = struct {
    low_part: u32,
    high_part: i32 = 0,

    pub fn eql(a: Luid, b: Luid) bool {
        return a.low_part == b.low_part and a.high_part == b.high_part;
    }
};

// Well-known NT Privilege LUIDs
pub const SE_BACKUP_PRIVILEGE = Luid{ .low_part = 17 };
pub const SE_RESTORE_PRIVILEGE = Luid{ .low_part = 18 };
pub const SE_SHUTDOWN_PRIVILEGE = Luid{ .low_part = 19 };
pub const SE_DEBUG_PRIVILEGE = Luid{ .low_part = 20 };
pub const SE_SECURITY_PRIVILEGE = Luid{ .low_part = 8 };
pub const SE_TAKE_OWNERSHIP_PRIVILEGE = Luid{ .low_part = 9 };
pub const SE_TCB_PRIVILEGE = Luid{ .low_part = 7 };
pub const SE_IMPERSONATE_PRIVILEGE = Luid{ .low_part = 29 };
pub const SE_CHANGE_NOTIFY_PRIVILEGE = Luid{ .low_part = 23 };
pub const SE_INCREASE_WORKING_SET_PRIVILEGE = Luid{ .low_part = 33 };

pub const SE_PRIVILEGE_ENABLED_BY_DEFAULT: u32 = 0x00000001;
pub const SE_PRIVILEGE_ENABLED: u32 = 0x00000002;
pub const SE_PRIVILEGE_REMOVED: u32 = 0x00000004;

pub const Privilege = struct {
    luid: Luid,
    attributes: u32 = 0,

    pub fn isEnabled(self: Privilege) bool {
        return (self.attributes & SE_PRIVILEGE_ENABLED) != 0;
    }
};

pub const Sid = struct {
    revision: u8 = 1,
    sub_authority_count: u8 = 0,
    identifier_authority: [6]u8 = .{ 0, 0, 0, 0, 0, 5 }, // SECURITY_NT_AUTHORITY
    sub_authorities: [MAX_SUB_AUTHORITIES]u32 = @splat(0),

    pub fn init(authority: [6]u8, subs: []const u32) Sid {
        var sid = Sid{
            .revision = 1,
            .sub_authority_count = @intCast(@min(subs.len, MAX_SUB_AUTHORITIES)),
            .identifier_authority = authority,
        };
        for (0..sid.sub_authority_count) |i| {
            sid.sub_authorities[i] = subs[i];
        }
        return sid;
    }

    pub fn eql(a: Sid, b: Sid) bool {
        if (a.revision != b.revision or a.sub_authority_count != b.sub_authority_count) return false;
        if (!std.mem.eql(u8, &a.identifier_authority, &b.identifier_authority)) return false;
        for (0..a.sub_authority_count) |i| {
            if (a.sub_authorities[i] != b.sub_authorities[i]) return false;
        }
        return true;
    }

    pub fn everyone() Sid {
        return Sid.init(.{ 0, 0, 0, 0, 0, 1 }, &.{0}); // S-1-1-0
    }

    pub fn authenticatedUsers() Sid {
        return Sid.init(.{ 0, 0, 0, 0, 0, 5 }, &.{11}); // S-1-5-11
    }

    pub fn localSystem() Sid {
        return Sid.init(.{ 0, 0, 0, 0, 0, 5 }, &.{18}); // S-1-5-18
    }

    pub fn builtinAdministrators() Sid {
        return Sid.init(.{ 0, 0, 0, 0, 0, 5 }, &.{ 32, 544 }); // S-1-5-32-544
    }

    pub fn builtinUsers() Sid {
        return Sid.init(.{ 0, 0, 0, 0, 0, 5 }, &.{ 32, 545 }); // S-1-5-32-545
    }

    pub fn defaultUser(rid: u32) Sid {
        return Sid.init(.{ 0, 0, 0, 0, 0, 5 }, &.{ 21, 0, 0, 0, rid }); // S-1-5-21-0-0-0-<rid>
    }

    pub fn formatBuf(self: Sid, out: []u8) ![]const u8 {
        var auth: u64 = 0;
        for (self.identifier_authority) |b| auth = (auth << 8) | b;
        var pos: usize = 0;
        const head = try std.fmt.bufPrint(out[pos..], "S-{d}-{d}", .{ self.revision, auth });
        pos += head.len;
        for (0..self.sub_authority_count) |i| {
            const part = try std.fmt.bufPrint(out[pos..], "-{d}", .{self.sub_authorities[i]});
            pos += part.len;
        }
        return out[0..pos];
    }
};

pub const AceType = enum(u8) {
    access_allowed = 0,
    access_denied = 1,
};

pub const Ace = struct {
    kind: AceType,
    flags: u8 = 0,
    access_mask: u32,
    sid: Sid,
};

pub const Acl = struct {
    allocator: std.mem.Allocator,
    aces: std.ArrayList(Ace) = .empty,

    pub fn init(allocator: std.mem.Allocator) Acl {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *Acl) void {
        self.aces.deinit(self.allocator);
    }

    pub fn addAllowedAce(self: *Acl, sid: Sid, access_mask: u32) !void {
        try self.aces.append(self.allocator, .{
            .kind = .access_allowed,
            .access_mask = access_mask,
            .sid = sid,
        });
    }

    pub fn addDeniedAce(self: *Acl, sid: Sid, access_mask: u32) !void {
        try self.aces.append(self.allocator, .{
            .kind = .access_denied,
            .access_mask = access_mask,
            .sid = sid,
        });
    }
};

pub const GroupEntry = struct {
    sid: Sid,
    attributes: u32 = SE_GROUP_ENABLED | SE_GROUP_ENABLED_BY_DEFAULT,
};

pub const SE_GROUP_MANDATORY: u32 = 0x00000001;
pub const SE_GROUP_ENABLED_BY_DEFAULT: u32 = 0x00000002;
pub const SE_GROUP_ENABLED: u32 = 0x00000004;
pub const SE_GROUP_OWNER: u32 = 0x00000008;
pub const SE_GROUP_USE_FOR_DENY_ONLY: u32 = 0x00000010;

pub const TokenType = enum(u8) {
    primary = 1,
    impersonation = 2,
};

pub const ImpersonationLevel = enum(u8) {
    anonymous = 0,
    identification = 1,
    impersonation = 2,
    delegation = 3,
};

pub const MAXIMUM_ALLOWED: u32 = 0x02000000;
pub const READ_CONTROL: u32 = 0x00020000;
pub const WRITE_DAC: u32 = 0x00040000;
pub const WRITE_OWNER: u32 = 0x00080000;

pub const AccessCheckResult = struct {
    granted_access: u32,
    allowed: bool,
};

pub const Token = struct {
    allocator: std.mem.Allocator,
    token_id: Luid,
    token_type: TokenType = .primary,
    impersonation_level: ImpersonationLevel = .impersonation,
    session_id: u32 = 1,
    elevated: bool = false,
    user: Sid,
    primary_group: Sid,
    groups: std.ArrayList(GroupEntry) = .empty,
    privileges: std.ArrayList(Privilege) = .empty,

    pub fn createDefaultAdmin(allocator: std.mem.Allocator) !Token {
        var tok = Token{
            .allocator = allocator,
            .token_id = .{ .low_part = 0x1001 },
            .elevated = true,
            .user = Sid.defaultUser(1000),
            .primary_group = Sid.builtinUsers(),
        };
        errdefer tok.deinit();

        try tok.groups.append(allocator, .{ .sid = Sid.everyone(), .attributes = SE_GROUP_MANDATORY | SE_GROUP_ENABLED });
        try tok.groups.append(allocator, .{ .sid = Sid.authenticatedUsers(), .attributes = SE_GROUP_MANDATORY | SE_GROUP_ENABLED });
        try tok.groups.append(allocator, .{ .sid = Sid.builtinUsers(), .attributes = SE_GROUP_MANDATORY | SE_GROUP_ENABLED });
        try tok.groups.append(allocator, .{
            .sid = Sid.builtinAdministrators(),
            .attributes = SE_GROUP_ENABLED | SE_GROUP_ENABLED_BY_DEFAULT | SE_GROUP_OWNER,
        });

        try tok.privileges.append(allocator, .{
            .luid = SE_CHANGE_NOTIFY_PRIVILEGE,
            .attributes = SE_PRIVILEGE_ENABLED | SE_PRIVILEGE_ENABLED_BY_DEFAULT,
        });
        try tok.privileges.append(allocator, .{ .luid = SE_DEBUG_PRIVILEGE, .attributes = 0 });
        try tok.privileges.append(allocator, .{ .luid = SE_BACKUP_PRIVILEGE, .attributes = 0 });
        try tok.privileges.append(allocator, .{ .luid = SE_RESTORE_PRIVILEGE, .attributes = 0 });
        try tok.privileges.append(allocator, .{ .luid = SE_SHUTDOWN_PRIVILEGE, .attributes = 0 });
        try tok.privileges.append(allocator, .{ .luid = SE_IMPERSONATE_PRIVILEGE, .attributes = SE_PRIVILEGE_ENABLED });
        return tok;
    }

    pub fn createDefaultUser(allocator: std.mem.Allocator) !Token {
        var tok = Token{
            .allocator = allocator,
            .token_id = .{ .low_part = 0x1002 },
            .elevated = false,
            .user = Sid.defaultUser(1001),
            .primary_group = Sid.builtinUsers(),
        };
        errdefer tok.deinit();

        try tok.groups.append(allocator, .{ .sid = Sid.everyone(), .attributes = SE_GROUP_MANDATORY | SE_GROUP_ENABLED });
        try tok.groups.append(allocator, .{ .sid = Sid.authenticatedUsers(), .attributes = SE_GROUP_MANDATORY | SE_GROUP_ENABLED });
        try tok.groups.append(allocator, .{ .sid = Sid.builtinUsers(), .attributes = SE_GROUP_MANDATORY | SE_GROUP_ENABLED });
        try tok.privileges.append(allocator, .{
            .luid = SE_CHANGE_NOTIFY_PRIVILEGE,
            .attributes = SE_PRIVILEGE_ENABLED | SE_PRIVILEGE_ENABLED_BY_DEFAULT,
        });
        return tok;
    }

    pub fn deinit(self: *Token) void {
        self.groups.deinit(self.allocator);
        self.privileges.deinit(self.allocator);
    }

    pub fn duplicate(
        self: *const Token,
        allocator: std.mem.Allocator,
        new_type: TokenType,
        level: ImpersonationLevel,
    ) !Token {
        var copy = Token{
            .allocator = allocator,
            .token_id = .{ .low_part = self.token_id.low_part +% 1, .high_part = self.token_id.high_part },
            .token_type = new_type,
            .impersonation_level = level,
            .session_id = self.session_id,
            .elevated = self.elevated,
            .user = self.user,
            .primary_group = self.primary_group,
        };
        errdefer copy.deinit();
        try copy.groups.appendSlice(allocator, self.groups.items);
        try copy.privileges.appendSlice(allocator, self.privileges.items);
        return copy;
    }

    pub fn adjustPrivilege(self: *Token, luid: Luid, enable: bool) bool {
        for (self.privileges.items) |*p| {
            if (p.luid.eql(luid)) {
                if (enable) {
                    p.attributes |= SE_PRIVILEGE_ENABLED;
                } else {
                    p.attributes &= ~SE_PRIVILEGE_ENABLED;
                }
                return true;
            }
        }
        return false;
    }

    pub fn disableAllPrivileges(self: *Token) void {
        for (self.privileges.items) |*p| {
            p.attributes &= ~SE_PRIVILEGE_ENABLED;
        }
    }

    pub fn hasPrivilege(self: *const Token, luid: Luid) bool {
        for (self.privileges.items) |p| {
            if (p.luid.eql(luid) and p.isEnabled()) return true;
        }
        return false;
    }

    pub fn matchesSidForAllow(self: *const Token, sid: Sid) bool {
        if (self.user.eql(sid)) return true;
        for (self.groups.items) |g| {
            if ((g.attributes & SE_GROUP_ENABLED) != 0 and
                (g.attributes & SE_GROUP_USE_FOR_DENY_ONLY) == 0 and
                g.sid.eql(sid))
            {
                return true;
            }
        }
        return false;
    }

    pub fn matchesSidForDeny(self: *const Token, sid: Sid) bool {
        if (self.user.eql(sid)) return true;
        for (self.groups.items) |g| {
            if (((g.attributes & SE_GROUP_ENABLED) != 0 or (g.attributes & SE_GROUP_USE_FOR_DENY_ONLY) != 0) and
                g.sid.eql(sid))
            {
                return true;
            }
        }
        return false;
    }

    pub fn isAdministrator(self: *const Token) bool {
        return self.matchesSidForAllow(Sid.builtinAdministrators());
    }

    /// Standard NT DACL access check (null DACL grants all requested rights; empty DACL denies all).
    pub fn accessCheck(
        self: *const Token,
        owner: ?Sid,
        dacl: ?*const Acl,
        desired_access: u32,
    ) AccessCheckResult {
        const want_max = (desired_access & MAXIMUM_ALLOWED) != 0;
        var remaining: u32 = desired_access & ~MAXIMUM_ALLOWED;
        var granted: u32 = 0;
        var denied: u32 = 0;

        // Owner implicitly gets READ_CONTROL and WRITE_DAC
        if (owner) |own| {
            if (self.matchesSidForAllow(own)) {
                granted |= READ_CONTROL | WRITE_DAC;
                remaining &= ~(READ_CONTROL | WRITE_DAC);
            }
        }

        if (dacl == null) {
            const final_mask = if (want_max) 0x001F_FFFF else desired_access;
            return .{ .granted_access = final_mask, .allowed = true };
        }

        for (dacl.?.aces.items) |ace| {
            switch (ace.kind) {
                .access_denied => {
                    if (self.matchesSidForDeny(ace.sid)) {
                        const newly_denied = ace.access_mask & ~granted;
                        denied |= newly_denied;
                        if (!want_max and (remaining & newly_denied) != 0) {
                            return .{ .granted_access = 0, .allowed = false };
                        }
                    }
                },
                .access_allowed => {
                    if (self.matchesSidForAllow(ace.sid)) {
                        const newly_granted = ace.access_mask & ~denied;
                        granted |= newly_granted;
                        remaining &= ~newly_granted;
                        if (!want_max and remaining == 0) {
                            return .{ .granted_access = desired_access, .allowed = true };
                        }
                    }
                },
            }
        }

        if (want_max) {
            return .{ .granted_access = granted, .allowed = granted != 0 };
        }
        if (remaining == 0) {
            return .{ .granted_access = desired_access, .allowed = true };
        }
        return .{ .granted_access = 0, .allowed = false };
    }
};

test "Token SIDs, privileges, duplication, and ordered DACL Allow/Deny access check" {
    const allocator = std.testing.allocator;
    var admin = try Token.createDefaultAdmin(allocator);
    defer admin.deinit();
    var user = try Token.createDefaultUser(allocator);
    defer user.deinit();

    // SID formatting
    var sid_buf: [64]u8 = undefined;
    const admin_sid_str = try Sid.builtinAdministrators().formatBuf(&sid_buf);
    try std.testing.expectEqualStrings("S-1-5-32-544", admin_sid_str);

    try std.testing.expect(admin.isAdministrator());
    try std.testing.expect(!user.isAdministrator());

    // Privilege toggle
    try std.testing.expect(!admin.hasPrivilege(SE_DEBUG_PRIVILEGE));
    try std.testing.expect(admin.adjustPrivilege(SE_DEBUG_PRIVILEGE, true));
    try std.testing.expect(admin.hasPrivilege(SE_DEBUG_PRIVILEGE));

    // Duplication preserves privileges & changes token type
    var imp = try admin.duplicate(allocator, .impersonation, .delegation);
    defer imp.deinit();
    try std.testing.expectEqual(TokenType.impersonation, imp.token_type);
    try std.testing.expect(imp.hasPrivilege(SE_DEBUG_PRIVILEGE));
    imp.disableAllPrivileges();
    try std.testing.expect(!imp.hasPrivilege(SE_DEBUG_PRIVILEGE));
    try std.testing.expect(admin.hasPrivilege(SE_DEBUG_PRIVILEGE));

    // DACL evaluation: deny Users WRITE (0x2), allow Everyone READ|WRITE (0x3), allow Admins ALL (0xF)
    var dacl = Acl.init(allocator);
    defer dacl.deinit();
    try dacl.addDeniedAce(Sid.builtinUsers(), 0x0002);
    try dacl.addAllowedAce(Sid.everyone(), 0x0003);
    try dacl.addAllowedAce(Sid.builtinAdministrators(), 0x000F);

    // Standard user gets READ (0x1), denied WRITE (0x2)
    try std.testing.expect(user.accessCheck(null, &dacl, 0x0001).allowed);
    try std.testing.expect(!user.accessCheck(null, &dacl, 0x0002).allowed);

    // MAXIMUM_ALLOWED returns granted mask minus denied bits
    const max_res = user.accessCheck(null, &dacl, MAXIMUM_ALLOWED);
    try std.testing.expect(max_res.allowed);
    try std.testing.expectEqual(@as(u32, 0x0001), max_res.granted_access);

    // Null DACL grants full access
    try std.testing.expect(user.accessCheck(null, null, 0x001F0003).allowed);
}
