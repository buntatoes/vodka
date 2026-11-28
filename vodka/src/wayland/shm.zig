// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 3: Wayland wl_shm pixel buffer allocator backed by Linux memfd_create + mmap.

const std = @import("std");

const MFD_CLOEXEC: c_uint = 0x0001;
const PROT_READ: c_int = 0x1;
const PROT_WRITE: c_int = 0x2;
const MAP_SHARED: c_int = 0x01;
const MAP_FAILED: usize = std.math.maxInt(usize);

extern "c" fn memfd_create(name: [*:0]const u8, flags: c_uint) c_int;
extern "c" fn ftruncate(fd: c_int, length: i64) c_int;
extern "c" fn mmap(addr: ?*anyopaque, len: usize, prot: c_int, flags: c_int, fd: c_int, offset: i64) usize;
extern "c" fn munmap(addr: ?*anyopaque, len: usize) c_int;
extern "c" fn close(fd: c_int) c_int;

pub const BYTES_PER_PIXEL: u32 = 4;

pub const ShmBuffer = struct {
    fd: c_int,
    width: u32,
    height: u32,
    stride: u32,
    byte_len: usize,
    pixels: [*]u8,

    pub fn create(width: u32, height: u32) !ShmBuffer {
        if (width == 0 or height == 0) return error.InvalidDimensions;
        const stride = width * BYTES_PER_PIXEL;
        const byte_len: usize = @as(usize, stride) * @as(usize, height);

        const fd = memfd_create("vodka-wayland-shm", MFD_CLOEXEC);
        if (fd < 0) return error.MemfdFailed;
        errdefer _ = close(fd);

        if (ftruncate(fd, @intCast(byte_len)) != 0) return error.TruncateFailed;

        const mapped = mmap(null, byte_len, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
        if (mapped == MAP_FAILED) return error.MmapFailed;

        return .{
            .fd = fd,
            .width = width,
            .height = height,
            .stride = stride,
            .byte_len = byte_len,
            .pixels = @ptrFromInt(mapped),
        };
    }

    pub fn slice(self: *const ShmBuffer) []u8 {
        return self.pixels[0..self.byte_len];
    }

    pub fn fillArgb(self: *ShmBuffer, argb: u32) void {
        const px: [*]u32 = @ptrCast(@alignCast(self.pixels));
        const count = @as(usize, self.width) * @as(usize, self.height);
        for (0..count) |i| px[i] = argb;
    }

    pub fn deinit(self: *ShmBuffer) void {
        if (self.byte_len > 0) {
            _ = munmap(@ptrCast(self.pixels), self.byte_len);
            self.byte_len = 0;
        }
        if (self.fd >= 0) {
            _ = close(self.fd);
            self.fd = -1;
        }
    }
};

test "ShmBuffer allocates memfd-backed 32-bpp surface and writes pixels" {
    var buf = try ShmBuffer.create(64, 32);
    defer buf.deinit();

    try std.testing.expectEqual(@as(u32, 256), buf.stride);
    try std.testing.expectEqual(@as(usize, 64 * 32 * 4), buf.byte_len);
    buf.fillArgb(0xff38bdf8);
    const first_px = std.mem.readInt(u32, buf.slice()[0..4], .little);
    try std.testing.expectEqual(@as(u32, 0xff38bdf8), first_px);
}
