// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka NT Section / File Mapping object manager: page protection flags,
// SEC_COMMIT / SEC_RESERVE / SEC_IMAGE attributes, file-backed vs anonymous
// pagefile sections, section extension, and mapped view tracking.

const std = @import("std");

pub const PAGE_SIZE: u64 = 4096;
pub const ALLOCATION_GRANULARITY: u64 = 65536;

// Win32 / NT Page protection constants
pub const PAGE_NOACCESS: u32 = 0x01;
pub const PAGE_READONLY: u32 = 0x02;
pub const PAGE_READWRITE: u32 = 0x04;
pub const PAGE_WRITECOPY: u32 = 0x08;
pub const PAGE_EXECUTE: u32 = 0x10;
pub const PAGE_EXECUTE_READ: u32 = 0x20;
pub const PAGE_EXECUTE_READWRITE: u32 = 0x40;
pub const PAGE_EXECUTE_WRITECOPY: u32 = 0x80;
pub const PAGE_GUARD: u32 = 0x100;
pub const PAGE_NOCACHE: u32 = 0x200;
pub const PAGE_WRITECOMBINE: u32 = 0x400;

// NT Section allocation attributes
pub const SEC_FILE: u32 = 0x00800000;
pub const SEC_IMAGE: u32 = 0x01000000;
pub const SEC_PROTECTED_IMAGE: u32 = 0x02000000;
pub const SEC_RESERVE: u32 = 0x04000000;
pub const SEC_COMMIT: u32 = 0x08000000;
pub const SEC_NOCACHE: u32 = 0x10000000;
pub const SEC_WRITECOMBINE: u32 = 0x40000000;

pub const SectionError = error{
    InvalidProtection,
    InvalidAttributes,
    InvalidSize,
    InvalidOffset,
    ProtectionIncompatible,
    SectionNotExtendable,
    ViewNotFound,
    ViewOverlap,
    OutOfMemory,
};

pub fn isValidPageProtection(protect: u32) bool {
    const base = protect & 0xFF;
    return switch (base) {
        PAGE_NOACCESS,
        PAGE_READONLY,
        PAGE_READWRITE,
        PAGE_WRITECOPY,
        PAGE_EXECUTE,
        PAGE_EXECUTE_READ,
        PAGE_EXECUTE_READWRITE,
        PAGE_EXECUTE_WRITECOPY,
        => true,
        else => false,
    };
}

pub fn protectionAllowsWrite(protect: u32) bool {
    const base = protect & 0xFF;
    return base == PAGE_READWRITE or base == PAGE_WRITECOPY or
        base == PAGE_EXECUTE_READWRITE or base == PAGE_EXECUTE_WRITECOPY;
}

pub fn protectionAllowsExecute(protect: u32) bool {
    const base = protect & 0xFF;
    return base == PAGE_EXECUTE or base == PAGE_EXECUTE_READ or
        base == PAGE_EXECUTE_READWRITE or base == PAGE_EXECUTE_WRITECOPY;
}

pub fn isViewProtectionCompatible(section_prot: u32, view_prot: u32) bool {
    if (!isValidPageProtection(section_prot) or !isValidPageProtection(view_prot)) return false;
    if ((view_prot & 0xFF) == PAGE_NOACCESS) return true;
    if ((section_prot & 0xFF) == PAGE_NOACCESS) return false;
    if (protectionAllowsExecute(view_prot) and !protectionAllowsExecute(section_prot)) return false;
    // Copy-on-write views are allowed on read-only sections; direct write requires writable section
    const view_base = view_prot & 0xFF;
    if ((view_base == PAGE_READWRITE or view_base == PAGE_EXECUTE_READWRITE) and !protectionAllowsWrite(section_prot)) {
        return false;
    }
    return true;
}

pub inline fn alignUpPage(size: u64) u64 {
    return (size + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1);
}

pub const BackingKind = enum(u8) {
    pagefile = 0, // anonymous shared memory
    file = 1, // backed by an open file descriptor
    image = 2, // PE image section
};

pub const MappedView = struct {
    process_id: u32,
    base_address: u64,
    section_offset: u64,
    view_size: u64,
    protect: u32,
    inherit_disposition: u8 = 1, // 1 = ViewShare, 2 = ViewUnmap
};

pub const SectionMapping = struct {
    allocator: std.mem.Allocator,
    id: u32,
    backing: BackingKind,
    backing_fd: c_int = -1,
    max_size: u64,
    committed_size: u64,
    protect: u32,
    attributes: u32,
    views: std.ArrayList(MappedView) = .empty,

    pub fn init(
        allocator: std.mem.Allocator,
        id: u32,
        max_size: u64,
        protect: u32,
        attributes: u32,
        backing_fd: c_int,
    ) SectionError!SectionMapping {
        if (!isValidPageProtection(protect)) return error.InvalidProtection;
        const attrs = if ((attributes & (SEC_COMMIT | SEC_RESERVE | SEC_IMAGE)) == 0)
            attributes | SEC_COMMIT
        else
            attributes;
        if ((attrs & SEC_COMMIT) != 0 and (attrs & SEC_RESERVE) != 0) {
            return error.InvalidAttributes;
        }
        if (backing_fd < 0 and max_size == 0) return error.InvalidSize;

        const aligned_max = if (max_size > 0) alignUpPage(max_size) else 0;
        const committed = if ((attrs & SEC_RESERVE) != 0) 0 else aligned_max;
        const backing: BackingKind = if ((attrs & SEC_IMAGE) != 0)
            .image
        else if (backing_fd >= 0)
            .file
        else
            .pagefile;

        return .{
            .allocator = allocator,
            .id = id,
            .backing = backing,
            .backing_fd = backing_fd,
            .max_size = aligned_max,
            .committed_size = committed,
            .protect = protect,
            .attributes = attrs,
        };
    }

    pub fn deinit(self: *SectionMapping) void {
        self.views.deinit(self.allocator);
    }

    pub fn extend(self: *SectionMapping, new_size: u64) SectionError!u64 {
        if (self.backing == .image) return error.SectionNotExtendable;
        const aligned = alignUpPage(new_size);
        if (aligned > self.max_size) {
            self.max_size = aligned;
            if ((self.attributes & SEC_COMMIT) != 0) {
                self.committed_size = aligned;
            }
        }
        return self.max_size;
    }

    pub fn commitRange(self: *SectionMapping, offset: u64, size: u64) SectionError!void {
        const end = alignUpPage(offset +| size);
        if (end > self.max_size) return error.InvalidSize;
        if (end > self.committed_size) self.committed_size = end;
    }

    pub fn mapView(
        self: *SectionMapping,
        process_id: u32,
        base_address: u64,
        section_offset: u64,
        requested_size: u64,
        protect: u32,
    ) SectionError!MappedView {
        if (!isViewProtectionCompatible(self.protect, protect)) {
            return error.ProtectionIncompatible;
        }
        if ((section_offset & (ALLOCATION_GRANULARITY - 1)) != 0) {
            return error.InvalidOffset;
        }
        if (section_offset >= self.max_size and self.max_size > 0) {
            return error.InvalidOffset;
        }
        const effective_size = if (requested_size == 0)
            self.max_size - section_offset
        else
            alignUpPage(requested_size);

        if (effective_size == 0 or section_offset + effective_size > self.max_size) {
            return error.InvalidSize;
        }

        const view_end = base_address +| effective_size;
        for (self.views.items) |v| {
            if (v.process_id != process_id) continue;
            const existing_end = v.base_address +| v.view_size;
            if (base_address < existing_end and view_end > v.base_address) {
                return error.ViewOverlap;
            }
        }

        const view = MappedView{
            .process_id = process_id,
            .base_address = base_address,
            .section_offset = section_offset,
            .view_size = effective_size,
            .protect = protect,
        };
        try self.views.append(self.allocator, view);
        return view;
    }

    pub fn unmapView(self: *SectionMapping, process_id: u32, base_address: u64) SectionError!void {
        for (self.views.items, 0..) |v, idx| {
            if (v.process_id == process_id and v.base_address == base_address) {
                _ = self.views.swapRemove(idx);
                return;
            }
        }
        return error.ViewNotFound;
    }

    pub fn unmapProcessViews(self: *SectionMapping, process_id: u32) usize {
        var removed: usize = 0;
        var i: usize = 0;
        while (i < self.views.items.len) {
            if (self.views.items[i].process_id == process_id) {
                _ = self.views.swapRemove(i);
                removed += 1;
            } else {
                i += 1;
            }
        }
        return removed;
    }
};

test "SectionMapping pagefile vs file sections, protection checks, extension, and views" {
    const allocator = std.testing.allocator;

    // Anonymous pagefile reserved section
    var sec = try SectionMapping.init(allocator, 1, 128 * 1024, PAGE_READWRITE, SEC_RESERVE, -1);
    defer sec.deinit();
    try std.testing.expectEqual(BackingKind.pagefile, sec.backing);
    try std.testing.expectEqual(@as(u64, 0), sec.committed_size);

    try sec.commitRange(0, 8192);
    try std.testing.expectEqual(@as(u64, 8192), sec.committed_size);

    // Map views in two processes
    const v1 = try sec.mapView(4, 0x0000_0001_0000_0000, 0, 65536, PAGE_READWRITE);
    try std.testing.expectEqual(@as(u64, 65536), v1.view_size);

    // Execute protection denied on non-executable section
    try std.testing.expectError(
        error.ProtectionIncompatible,
        sec.mapView(4, 0x0000_0002_0000_0000, 0, 65536, PAGE_EXECUTE_READ),
    );
    // Overlap detection within same process
    try std.testing.expectError(
        error.ViewOverlap,
        sec.mapView(4, 0x0000_0001_0000_8000, 0, 4096, PAGE_READONLY),
    );
    // Same virtual address is legal in a different process
    _ = try sec.mapView(8, 0x0000_0001_0000_0000, 65536, 0, PAGE_READONLY);
    try std.testing.expectEqual(@as(usize, 2), sec.views.items.len);

    // Extend section
    try std.testing.expectEqual(@as(u64, 256 * 1024), try sec.extend(256 * 1024));

    try sec.unmapView(4, 0x0000_0001_0000_0000);
    try std.testing.expectEqual(@as(usize, 1), sec.unmapProcessViews(8));
    try std.testing.expectEqual(@as(usize, 0), sec.views.items.len);

    // Read-only file section allows WRITECOPY but rejects READWRITE
    var fsec = try SectionMapping.init(allocator, 2, 65536, PAGE_READONLY, SEC_COMMIT, 7);
    defer fsec.deinit();
    try std.testing.expectEqual(BackingKind.file, fsec.backing);
    try std.testing.expectError(error.ProtectionIncompatible, fsec.mapView(4, 0x100000, 0, 4096, PAGE_READWRITE));
    _ = try fsec.mapView(4, 0x100000, 0, 4096, PAGE_WRITECOPY);
}
