// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch Windows Volume Mount Manager driver (mountmgr.sys).
// Maintains a live mount-point registry pre-seeded with C: -> \Device\HarddiskVolume1
// and Z: -> \Device\VodkaUnixRoot and dispatches MountMgr IOCTLs.

const std = @import("std");
const builtin = @import("builtin");
const drv = @import("drv_util.zig");

const abi = @import("vodka_dll_common").pe_abi;
const utf16 = @import("vodka_dll_common").utf16;
const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

// ---------------------------------------------------------------------------
// MountMgr IOCTL Codes
// ---------------------------------------------------------------------------
pub const IOCTL_MOUNTMGR_CREATE_POINT: u32 = 0x006DC000;
pub const IOCTL_MOUNTMGR_DELETE_POINTS: u32 = 0x006DC004;
pub const IOCTL_MOUNTMGR_QUERY_POINTS: u32 = 0x006D0008;
pub const IOCTL_MOUNTMGR_QUERY_DOS_VOLUME_PATH: u32 = 0x006D0030;
pub const IOCTL_MOUNTMGR_QUERY_AUTO_MOUNT: u32 = 0x006D003C;
pub const IOCTL_MOUNTMGR_SET_AUTO_MOUNT: u32 = 0x006DC040;

pub const MOUNTMGR_MOUNT_POINTS_HEADER = extern struct {
    size: u32 = 0,
    number_of_mount_points: u32 = 0,
};

// ---------------------------------------------------------------------------
// Mount Point Registry
// ---------------------------------------------------------------------------
const MAX_MOUNT_POINTS: usize = 32;
const MAX_NAME_UNITS: usize = 64;

const MountEntry = struct {
    in_use: bool = false,
    symlink_len: usize = 0,
    symlink: [MAX_NAME_UNITS]u16 = @splat(0),
    device_len: usize = 0,
    device: [MAX_NAME_UNITS]u16 = @splat(0),
    unique_id_len: usize = 0,
    unique_id: [32]u8 = @splat(0),
};

var g_lock: drv.SpinLock = .{};
var g_initialized: bool = false;
var g_auto_mount: u32 = 1; // Enabled
var g_mounts: [MAX_MOUNT_POINTS]MountEntry = @splat(.{});

fn seedDefaultsLocked() void {
    if (g_initialized) return;
    g_initialized = true;
    addSeedEntry(0, "\\DosDevices\\C:", "\\Device\\HarddiskVolume1", "VDK-VOL-C001");
    addSeedEntry(1, "\\DosDevices\\Z:", "\\Device\\VodkaUnixRoot", "VDK-VOL-Z999");
}

fn addSeedEntry(idx: usize, sym: []const u8, dev: []const u8, uid: []const u8) void {
    var e = &g_mounts[idx];
    e.* = .{ .in_use = true };
    e.symlink_len = utf16.asciiToUtf16Buf(sym, &e.symlink);
    e.device_len = utf16.asciiToUtf16Buf(dev, &e.device);
    const un: usize = @min(uid.len, e.unique_id.len);
    @memcpy(e.unique_id[0..un], uid[0..un]);
    e.unique_id_len = un;
}

fn eqlU16SliceIgnoreCase(a: []const u16, b: []const u16) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        const la: u16 = if (ca >= 'A' and ca <= 'Z') ca + 32 else ca;
        const lb: u16 = if (cb >= 'A' and cb <= 'Z') cb + 32 else cb;
        if (la != lb) return false;
    }
    return true;
}

// ---------------------------------------------------------------------------
// Exported Driver Entry & MountMgr Functions (7 exports)
// ---------------------------------------------------------------------------
pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

pub export fn DriverEntry(driver_object: ?*drv.DRIVER_OBJECT, registry_path: ?*drv.UNICODE_STRING) callconv(win_cc) i32 {
    g_lock.lock();
    seedDefaultsLocked();
    g_lock.unlock();
    return drv.defaultDriverEntry(driver_object, registry_path);
}

pub export fn VodkaMountMgrQueryPoints(
    filter_symlink: ?[*]const u16,
    filter_symlink_units: u32,
    out_buf: ?[*]u8,
    out_buf_len: u32,
    bytes_returned: ?*u32,
) callconv(win_cc) i32 {
    g_lock.lock();
    defer g_lock.unlock();
    seedDefaultsLocked();

    const filter_slice: []const u16 = if (filter_symlink) |p| p[0..filter_symlink_units] else &.{};

    var count: usize = 0;
    var payload_bytes: usize = 0;
    for (&g_mounts) |*m| {
        if (!m.in_use) continue;
        if (filter_slice.len > 0 and !eqlU16SliceIgnoreCase(m.symlink[0..m.symlink_len], filter_slice)) continue;
        count += 1;
        payload_bytes += m.symlink_len * 2 + m.unique_id_len + m.device_len * 2;
    }

    const header_size: usize = @sizeOf(MOUNTMGR_MOUNT_POINTS_HEADER);
    const table_size: usize = count * @sizeOf(drv.MOUNTMGR_MOUNT_POINT);
    const total_size: usize = header_size + table_size + payload_bytes;

    if (bytes_returned) |br| br.* = @intCast(total_size);
    const dst = out_buf orelse return drv.STATUS_BUFFER_OVERFLOW;
    if (out_buf_len < header_size) return drv.STATUS_BUFFER_TOO_SMALL;

    std.mem.writeInt(u32, dst[0..4], @intCast(total_size), .little);
    std.mem.writeInt(u32, dst[4..8], @intCast(count), .little);
    if (out_buf_len < total_size) return drv.STATUS_BUFFER_OVERFLOW;

    var data_cursor: usize = header_size + table_size;
    var entry_idx: usize = 0;
    for (&g_mounts) |*m| {
        if (!m.in_use) continue;
        if (filter_slice.len > 0 and !eqlU16SliceIgnoreCase(m.symlink[0..m.symlink_len], filter_slice)) continue;

        const sym_off = data_cursor;
        const sym_bytes = m.symlink_len * 2;
        for (0..m.symlink_len) |i| {
            std.mem.writeInt(u16, dst[data_cursor + i * 2 ..][0..2], m.symlink[i], .little);
        }
        data_cursor += sym_bytes;

        const uid_off = data_cursor;
        @memcpy(dst[data_cursor .. data_cursor + m.unique_id_len], m.unique_id[0..m.unique_id_len]);
        data_cursor += m.unique_id_len;

        const dev_off = data_cursor;
        const dev_bytes = m.device_len * 2;
        for (0..m.device_len) |i| {
            std.mem.writeInt(u16, dst[data_cursor + i * 2 ..][0..2], m.device[i], .little);
        }
        data_cursor += dev_bytes;

        const mp = drv.MOUNTMGR_MOUNT_POINT{
            .symbolic_link_name_offset = @intCast(sym_off),
            .symbolic_link_name_length = @intCast(sym_bytes),
            .unique_id_offset = @intCast(uid_off),
            .unique_id_length = @intCast(m.unique_id_len),
            .device_name_offset = @intCast(dev_off),
            .device_name_length = @intCast(dev_bytes),
        };
        const mp_off = header_size + entry_idx * @sizeOf(drv.MOUNTMGR_MOUNT_POINT);
        @memcpy(dst[mp_off .. mp_off + @sizeOf(drv.MOUNTMGR_MOUNT_POINT)], std.mem.asBytes(&mp));
        entry_idx += 1;
    }

    return drv.STATUS_SUCCESS;
}

pub export fn VodkaMountMgrCreatePoint(
    symlink: ?[*]const u16,
    symlink_units: u32,
    device_name: ?[*]const u16,
    device_units: u32,
) callconv(win_cc) i32 {
    const sp = symlink orelse return drv.STATUS_INVALID_PARAMETER;
    const dp = device_name orelse return drv.STATUS_INVALID_PARAMETER;
    if (symlink_units == 0 or device_units == 0) return drv.STATUS_INVALID_PARAMETER;

    g_lock.lock();
    defer g_lock.unlock();
    seedDefaultsLocked();

    const s_slice = sp[0..@min(@as(usize, symlink_units), MAX_NAME_UNITS - 1)];
    const d_slice = dp[0..@min(@as(usize, device_units), MAX_NAME_UNITS - 1)];

    // Update existing entry if symlink matches
    for (&g_mounts) |*m| {
        if (m.in_use and eqlU16SliceIgnoreCase(m.symlink[0..m.symlink_len], s_slice)) {
            for (0..d_slice.len) |i| m.device[i] = d_slice[i];
            m.device[d_slice.len] = 0;
            m.device_len = d_slice.len;
            return drv.STATUS_SUCCESS;
        }
    }

    for (&g_mounts, 0..) |*m, idx| {
        if (!m.in_use) {
            m.* = .{ .in_use = true };
            for (0..s_slice.len) |i| m.symlink[i] = s_slice[i];
            m.symlink[s_slice.len] = 0;
            m.symlink_len = s_slice.len;
            for (0..d_slice.len) |i| m.device[i] = d_slice[i];
            m.device[d_slice.len] = 0;
            m.device_len = d_slice.len;
            m.unique_id[0] = 'V';
            m.unique_id[1] = 'D';
            m.unique_id[2] = 'K';
            m.unique_id[3] = @intCast(idx);
            m.unique_id_len = 4;
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_INSUFFICIENT_RESOURCES;
}

pub export fn VodkaMountMgrDeletePoints(
    symlink: ?[*]const u16,
    symlink_units: u32,
    deleted_count: ?*u32,
) callconv(win_cc) i32 {
    const sp = symlink orelse return drv.STATUS_INVALID_PARAMETER;
    if (symlink_units == 0) return drv.STATUS_INVALID_PARAMETER;

    g_lock.lock();
    defer g_lock.unlock();
    seedDefaultsLocked();

    const target = sp[0..symlink_units];
    var removed: u32 = 0;
    for (&g_mounts) |*m| {
        if (m.in_use and eqlU16SliceIgnoreCase(m.symlink[0..m.symlink_len], target)) {
            m.in_use = false;
            removed += 1;
        }
    }
    if (deleted_count) |dc| dc.* = removed;
    return if (removed > 0) drv.STATUS_SUCCESS else drv.STATUS_OBJECT_NAME_NOT_FOUND;
}

pub export fn VodkaMountMgrQueryDosVolumePath(
    device_name: ?[*]const u16,
    device_units: u32,
    out_dos_path: ?[*]u16,
    out_cap_units: u32,
    out_units: ?*u32,
) callconv(win_cc) i32 {
    const dp = device_name orelse return drv.STATUS_INVALID_PARAMETER;
    if (device_units == 0) return drv.STATUS_INVALID_PARAMETER;

    g_lock.lock();
    defer g_lock.unlock();
    seedDefaultsLocked();

    const target = dp[0..device_units];
    for (&g_mounts) |*m| {
        if (m.in_use and eqlU16SliceIgnoreCase(m.device[0..m.device_len], target)) {
            // Convert "\DosDevices\C:" -> "C:"
            var start: usize = 0;
            if (m.symlink_len >= 12 and utf16.eqlUtf16IgnoreCaseAscii(m.symlink[0..12], "\\DosDevices\\")) {
                start = 12;
            }
            const len: usize = m.symlink_len - start;
            if (out_units) |ou| ou.* = @intCast(len);
            const dst = out_dos_path orelse return drv.STATUS_BUFFER_TOO_SMALL;
            if (out_cap_units < len + 1) return drv.STATUS_BUFFER_TOO_SMALL;
            for (0..len) |i| dst[i] = m.symlink[start + i];
            dst[len] = 0;
            return drv.STATUS_SUCCESS;
        }
    }
    return drv.STATUS_OBJECT_NAME_NOT_FOUND;
}

pub export fn VodkaMountMgrDispatchIoctl(
    ioctl_code: u32,
    in_buf: ?[*]const u8,
    in_len: u32,
    out_buf: ?[*]u8,
    out_len: u32,
    bytes_returned: ?*u32,
) callconv(win_cc) i32 {
    switch (ioctl_code) {
        IOCTL_MOUNTMGR_QUERY_POINTS => {
            return VodkaMountMgrQueryPoints(null, 0, out_buf, out_len, bytes_returned);
        },
        IOCTL_MOUNTMGR_CREATE_POINT => {
            // Input layout: u16 sym_off, u16 sym_len, u16 dev_off, u16 dev_len
            const ib = in_buf orelse return drv.STATUS_INVALID_PARAMETER;
            if (in_len < 8) return drv.STATUS_INVALID_PARAMETER;
            const sym_off: usize = std.mem.readInt(u16, ib[0..2], .little);
            const sym_bytes: usize = std.mem.readInt(u16, ib[2..4], .little);
            const dev_off: usize = std.mem.readInt(u16, ib[4..6], .little);
            const dev_bytes: usize = std.mem.readInt(u16, ib[6..8], .little);
            if (sym_off + sym_bytes > in_len or dev_off + dev_bytes > in_len) return drv.STATUS_INVALID_PARAMETER;
            var s_u16: [MAX_NAME_UNITS]u16 = @splat(0);
            var d_u16: [MAX_NAME_UNITS]u16 = @splat(0);
            const sn: usize = @min(sym_bytes / 2, MAX_NAME_UNITS - 1);
            const dn: usize = @min(dev_bytes / 2, MAX_NAME_UNITS - 1);
            for (0..sn) |i| s_u16[i] = std.mem.readInt(u16, ib[sym_off + i * 2 ..][0..2], .little);
            for (0..dn) |i| d_u16[i] = std.mem.readInt(u16, ib[dev_off + i * 2 ..][0..2], .little);
            if (bytes_returned) |br| br.* = 0;
            return VodkaMountMgrCreatePoint(&s_u16, @intCast(sn), &d_u16, @intCast(dn));
        },
        IOCTL_MOUNTMGR_DELETE_POINTS => {
            const ib = in_buf orelse return drv.STATUS_INVALID_PARAMETER;
            if (in_len < 8) return drv.STATUS_INVALID_PARAMETER;
            const sym_off: usize = std.mem.readInt(u32, ib[0..4], .little);
            const sym_bytes: usize = std.mem.readInt(u16, ib[4..6], .little);
            if (sym_off + sym_bytes > in_len) return drv.STATUS_INVALID_PARAMETER;
            var s_u16: [MAX_NAME_UNITS]u16 = @splat(0);
            const sn: usize = @min(sym_bytes / 2, MAX_NAME_UNITS - 1);
            for (0..sn) |i| s_u16[i] = std.mem.readInt(u16, ib[sym_off + i * 2 ..][0..2], .little);
            var deleted: u32 = 0;
            const st = VodkaMountMgrDeletePoints(&s_u16, @intCast(sn), &deleted);
            if (bytes_returned) |br| br.* = 0;
            return st;
        },
        IOCTL_MOUNTMGR_QUERY_DOS_VOLUME_PATH => {
            const ib = in_buf orelse return drv.STATUS_INVALID_PARAMETER;
            const ob = out_buf orelse return drv.STATUS_INVALID_PARAMETER;
            if (in_len < 2 or out_len < 8) return drv.STATUS_BUFFER_TOO_SMALL;
            const name_bytes: usize = std.mem.readInt(u16, ib[0..2], .little);
            if (2 + name_bytes > in_len) return drv.STATUS_INVALID_PARAMETER;
            var d_u16: [MAX_NAME_UNITS]u16 = @splat(0);
            const dn: usize = @min(name_bytes / 2, MAX_NAME_UNITS - 1);
            for (0..dn) |i| d_u16[i] = std.mem.readInt(u16, ib[2 + i * 2 ..][0..2], .little);
            var path_u16: [MAX_NAME_UNITS]u16 = @splat(0);
            var out_u: u32 = 0;
            const st = VodkaMountMgrQueryDosVolumePath(&d_u16, @intCast(dn), &path_u16, MAX_NAME_UNITS, &out_u);
            if (st != drv.STATUS_SUCCESS) return st;
            const needed: usize = 4 + (@as(usize, out_u) + 2) * 2;
            if (out_len < needed) return drv.STATUS_BUFFER_TOO_SMALL;
            std.mem.writeInt(u32, ob[0..4], @intCast((@as(usize, out_u) + 2) * 2), .little);
            for (0..out_u) |i| std.mem.writeInt(u16, ob[4 + i * 2 ..][0..2], path_u16[i], .little);
            std.mem.writeInt(u16, ob[4 + @as(usize, out_u) * 2 ..][0..2], 0, .little);
            std.mem.writeInt(u16, ob[4 + (@as(usize, out_u) + 1) * 2 ..][0..2], 0, .little);
            if (bytes_returned) |br| br.* = @intCast(needed);
            return drv.STATUS_SUCCESS;
        },
        IOCTL_MOUNTMGR_QUERY_AUTO_MOUNT => {
            const ob = out_buf orelse return drv.STATUS_INVALID_PARAMETER;
            if (out_len < 4) return drv.STATUS_BUFFER_TOO_SMALL;
            g_lock.lock();
            const v = g_auto_mount;
            g_lock.unlock();
            std.mem.writeInt(u32, ob[0..4], v, .little);
            if (bytes_returned) |br| br.* = 4;
            return drv.STATUS_SUCCESS;
        },
        IOCTL_MOUNTMGR_SET_AUTO_MOUNT => {
            const ib = in_buf orelse return drv.STATUS_INVALID_PARAMETER;
            if (in_len < 4) return drv.STATUS_INVALID_PARAMETER;
            g_lock.lock();
            g_auto_mount = std.mem.readInt(u32, ib[0..4], .little);
            g_lock.unlock();
            if (bytes_returned) |br| br.* = 0;
            return drv.STATUS_SUCCESS;
        },
        else => return drv.STATUS_INVALID_DEVICE_REQUEST,
    }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "mountmgr pre-seeded volumes, create/delete points, and IOCTL dispatch" {
    try std.testing.expectEqual(drv.STATUS_SUCCESS, DriverEntry(null, null));

    var buf: [1024]u8 = @splat(0);
    var ret: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaMountMgrDispatchIoctl(IOCTL_MOUNTMGR_QUERY_POINTS, null, 0, &buf, buf.len, &ret));
    try std.testing.expect(ret > 8);
    const num = std.mem.readInt(u32, buf[4..8], .little);
    try std.testing.expectEqual(@as(u32, 2), num);

    // Query DOS path for \Device\VodkaUnixRoot -> Z:
    var dev_w: [32]u16 = @splat(0);
    const dn = utf16.asciiToUtf16Buf("\\Device\\VodkaUnixRoot", &dev_w);
    var dos_w: [16]u16 = @splat(0);
    var dos_len: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaMountMgrQueryDosVolumePath(&dev_w, @intCast(dn), &dos_w, 16, &dos_len));
    try std.testing.expect(utf16.eqlUtf16IgnoreCaseAscii(dos_w[0..dos_len], "Z:"));

    // Create and delete a D: mount point
    var sym_d: [32]u16 = @splat(0);
    var dev_d: [32]u16 = @splat(0);
    const sn_d = utf16.asciiToUtf16Buf("\\DosDevices\\D:", &sym_d);
    const dn_d = utf16.asciiToUtf16Buf("\\Device\\HarddiskVolume2", &dev_d);
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaMountMgrCreatePoint(&sym_d, @intCast(sn_d), &dev_d, @intCast(dn_d)));
    var del_count: u32 = 0;
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaMountMgrDeletePoints(&sym_d, @intCast(sn_d), &del_count));
    try std.testing.expectEqual(@as(u32, 1), del_count);

    // Auto-mount IOCTL toggle
    var auto_in: [4]u8 = .{ 0, 0, 0, 0 };
    var auto_out: [4]u8 = .{ 1, 1, 1, 1 };
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaMountMgrDispatchIoctl(IOCTL_MOUNTMGR_SET_AUTO_MOUNT, &auto_in, 4, null, 0, &ret));
    try std.testing.expectEqual(drv.STATUS_SUCCESS, VodkaMountMgrDispatchIoctl(IOCTL_MOUNTMGR_QUERY_AUTO_MOUNT, null, 0, &auto_out, 4, &ret));
    try std.testing.expectEqual(@as(u32, 0), std.mem.readInt(u32, &auto_out, .little));
}
