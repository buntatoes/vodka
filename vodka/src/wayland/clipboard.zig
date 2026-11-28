// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 3: Wayland wl_data_device / wl_data_source / wl_data_offer clipboard and
// drag-and-drop engine. Maps MIME types <-> Win32 clipboard formats (CF_TEXT,
// CF_UNICODETEXT, CF_HDROP, CF_DIB), tracks selection & DnD offers, and encodes
// Wayland data-device wire requests.
// Arthur's orders: whatever crosses the Garrison clipboard arrives intact.

const std = @import("std");
const wire = @import("wire.zig");
const protocol = @import("protocol.zig");

// Win32 standard clipboard formats
pub const CF_TEXT: u32 = 1;
pub const CF_BITMAP: u32 = 2;
pub const CF_OEMTEXT: u32 = 7;
pub const CF_DIB: u32 = 8;
pub const CF_UNICODETEXT: u32 = 13;
pub const CF_HDROP: u32 = 15;
pub const CF_DIBV5: u32 = 17;

// Wayland wl_data_device_manager / source / offer / device opcodes
pub const DataDeviceManagerOp = struct {
    pub const create_data_source: u16 = 0;
    pub const get_data_device: u16 = 1;
};

pub const DataSourceOp = struct {
    pub const offer: u16 = 0;
    pub const destroy: u16 = 1;
    pub const set_actions: u16 = 2;
};

pub const DataSourceEvent = struct {
    pub const target: u16 = 0;
    pub const send: u16 = 1;
    pub const cancelled: u16 = 2;
    pub const dnd_drop_performed: u16 = 3;
    pub const dnd_finished: u16 = 4;
    pub const action: u16 = 5;
};

pub const DataOfferOp = struct {
    pub const accept: u16 = 0;
    pub const receive: u16 = 1;
    pub const destroy: u16 = 2;
    pub const finish: u16 = 3;
    pub const set_actions: u16 = 4;
};

pub const DataOfferEvent = struct {
    pub const offer: u16 = 0;
    pub const source_actions: u16 = 1;
    pub const action: u16 = 2;
};

pub const DataDeviceOp = struct {
    pub const start_drag: u16 = 0;
    pub const set_selection: u16 = 1;
    pub const release: u16 = 2;
};

pub const DataDeviceEvent = struct {
    pub const data_offer: u16 = 0;
    pub const enter: u16 = 1;
    pub const leave: u16 = 2;
    pub const motion: u16 = 3;
    pub const drop: u16 = 4;
    pub const selection: u16 = 5;
};

pub const DndAction = struct {
    pub const none: u32 = 0;
    pub const copy: u32 = 1;
    pub const move: u32 = 2;
    pub const ask: u32 = 4;
};

pub const FormatMapping = struct {
    cf_format: u32,
    mime: []const u8,
};

pub const STANDARD_FORMAT_TABLE = [_]FormatMapping{
    .{ .cf_format = CF_UNICODETEXT, .mime = "text/plain;charset=utf-8" },
    .{ .cf_format = CF_TEXT, .mime = "text/plain" },
    .{ .cf_format = CF_HDROP, .mime = "text/uri-list" },
    .{ .cf_format = CF_DIB, .mime = "image/bmp" },
    .{ .cf_format = CF_DIBV5, .mime = "image/png" },
};

pub fn mimeToWin32Format(mime: []const u8) ?u32 {
    if (std.mem.eql(u8, mime, "text/plain;charset=utf-8") or std.mem.eql(u8, mime, "UTF8_STRING")) {
        return CF_UNICODETEXT;
    }
    if (std.mem.eql(u8, mime, "text/plain") or std.mem.eql(u8, mime, "STRING")) {
        return CF_TEXT;
    }
    if (std.mem.eql(u8, mime, "text/uri-list")) {
        return CF_HDROP;
    }
    if (std.mem.eql(u8, mime, "image/bmp") or std.mem.eql(u8, mime, "image/x-bmp")) {
        return CF_DIB;
    }
    if (std.mem.eql(u8, mime, "image/png")) {
        return CF_DIBV5;
    }
    return null;
}

pub fn win32FormatToMime(cf_format: u32) ?[]const u8 {
    for (STANDARD_FORMAT_TABLE) |entry| {
        if (entry.cf_format == cf_format) return entry.mime;
    }
    return null;
}

pub const DataOffer = struct {
    allocator: std.mem.Allocator,
    object_id: wire.ObjectId,
    mime_types: std.ArrayList([]u8) = .empty,
    source_actions: u32 = DndAction.none,
    chosen_action: u32 = DndAction.none,

    pub fn init(allocator: std.mem.Allocator, object_id: wire.ObjectId) DataOffer {
        return .{ .allocator = allocator, .object_id = object_id };
    }

    pub fn deinit(self: *DataOffer) void {
        for (self.mime_types.items) |m| self.allocator.free(m);
        self.mime_types.deinit(self.allocator);
    }

    pub fn addMime(self: *DataOffer, mime: []const u8) !void {
        for (self.mime_types.items) |existing| {
            if (std.mem.eql(u8, existing, mime)) return;
        }
        try self.mime_types.append(self.allocator, try self.allocator.dupe(u8, mime));
    }

    pub fn hasWin32Format(self: *const DataOffer, cf_format: u32) bool {
        for (self.mime_types.items) |m| {
            if (mimeToWin32Format(m)) |cf| {
                if (cf == cf_format) return true;
            }
        }
        return false;
    }

    pub fn bestMimeForFormat(self: *const DataOffer, cf_format: u32) ?[]const u8 {
        for (self.mime_types.items) |m| {
            if (mimeToWin32Format(m)) |cf| {
                if (cf == cf_format) return m;
            }
        }
        return null;
    }
};

pub const DndSession = struct {
    active: bool = false,
    serial: u32 = 0,
    surface_id: wire.ObjectId = 0,
    offer_id: wire.ObjectId = 0,
    x: f64 = 0,
    y: f64 = 0,
    dropped: bool = false,
};

pub const ClipboardEngine = struct {
    allocator: std.mem.Allocator,
    data_device_mgr_id: wire.ObjectId = 0,
    data_device_id: wire.ObjectId = 0,
    active_source_id: wire.ObjectId = 0,
    selection_offer_id: wire.ObjectId = 0,
    offers: std.AutoHashMapUnmanaged(wire.ObjectId, *DataOffer) = .empty,
    dnd: DndSession = .{},
    sequence_number: u32 = 1,

    pub fn init(allocator: std.mem.Allocator) ClipboardEngine {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *ClipboardEngine) void {
        var it = self.offers.valueIterator();
        while (it.next()) |offer_ptr| {
            offer_ptr.*.deinit();
            self.allocator.destroy(offer_ptr.*);
        }
        self.offers.deinit(self.allocator);
    }

    pub fn registerOffer(self: *ClipboardEngine, offer_id: wire.ObjectId) !*DataOffer {
        if (self.offers.get(offer_id)) |existing| return existing;
        const offer = try self.allocator.create(DataOffer);
        errdefer self.allocator.destroy(offer);
        offer.* = DataOffer.init(self.allocator, offer_id);
        try self.offers.put(self.allocator, offer_id, offer);
        return offer;
    }

    pub fn recordOfferMime(self: *ClipboardEngine, offer_id: wire.ObjectId, mime: []const u8) !void {
        const offer = try self.registerOffer(offer_id);
        try offer.addMime(mime);
    }

    pub fn setSelectionOffer(self: *ClipboardEngine, offer_id: wire.ObjectId) void {
        if (self.selection_offer_id != 0 and self.selection_offer_id != offer_id and self.selection_offer_id != self.dnd.offer_id) {
            self.destroyOffer(self.selection_offer_id);
        }
        self.selection_offer_id = offer_id;
        self.sequence_number +%= 1;
    }

    pub fn currentSelectionOffer(self: *const ClipboardEngine) ?*DataOffer {
        if (self.selection_offer_id == 0) return null;
        return self.offers.get(self.selection_offer_id);
    }

    pub fn onDndEnter(self: *ClipboardEngine, serial: u32, surface_id: wire.ObjectId, sx: wire.Fixed, sy: wire.Fixed, offer_id: wire.ObjectId) void {
        self.dnd = .{
            .active = true,
            .serial = serial,
            .surface_id = surface_id,
            .offer_id = offer_id,
            .x = wire.fixedToF64(sx),
            .y = wire.fixedToF64(sy),
            .dropped = false,
        };
    }

    pub fn onDndMotion(self: *ClipboardEngine, sx: wire.Fixed, sy: wire.Fixed) void {
        if (!self.dnd.active) return;
        self.dnd.x = wire.fixedToF64(sx);
        self.dnd.y = wire.fixedToF64(sy);
    }

    pub fn onDndDrop(self: *ClipboardEngine) void {
        if (self.dnd.active) self.dnd.dropped = true;
    }

    pub fn onDndLeave(self: *ClipboardEngine) void {
        if (self.dnd.offer_id != 0 and self.dnd.offer_id != self.selection_offer_id) {
            self.destroyOffer(self.dnd.offer_id);
        }
        self.dnd = .{};
    }

    pub fn destroyOffer(self: *ClipboardEngine, offer_id: wire.ObjectId) void {
        if (self.offers.fetchRemove(offer_id)) |kv| {
            kv.value.deinit();
            self.allocator.destroy(kv.value);
        }
    }

    pub fn encodeGetDataDevice(
        self: *ClipboardEngine,
        state: *protocol.ClientState,
        b: *wire.MessageBuilder,
        seat_id: wire.ObjectId,
    ) !wire.ObjectId {
        if (self.data_device_mgr_id == 0 or seat_id == 0) return error.MissingGlobals;
        const dev_id = state.allocId();
        const s = try b.begin(self.data_device_mgr_id, DataDeviceManagerOp.get_data_device);
        try b.putU32(dev_id);
        try b.putU32(seat_id);
        try b.finish(s);
        self.data_device_id = dev_id;
        return dev_id;
    }

    /// Create a wl_data_source, advertise MIME types for the requested Win32 CF_* formats,
    /// and publish it as the active Wayland clipboard selection.
    pub fn encodePublishSelection(
        self: *ClipboardEngine,
        state: *protocol.ClientState,
        b: *wire.MessageBuilder,
        cf_formats: []const u32,
        serial: u32,
    ) !wire.ObjectId {
        if (self.data_device_mgr_id == 0 or self.data_device_id == 0) return error.MissingGlobals;
        const src_id = state.allocId();
        {
            const s = try b.begin(self.data_device_mgr_id, DataDeviceManagerOp.create_data_source);
            try b.putU32(src_id);
            try b.finish(s);
        }
        for (cf_formats) |cf| {
            if (win32FormatToMime(cf)) |mime| {
                const s = try b.begin(src_id, DataSourceOp.offer);
                try b.putString(mime);
                try b.finish(s);
            }
        }
        {
            const s = try b.begin(self.data_device_id, DataDeviceOp.set_selection);
            try b.putU32(src_id);
            try b.putU32(serial);
            try b.finish(s);
        }
        self.active_source_id = src_id;
        self.sequence_number +%= 1;
        return src_id;
    }

    pub fn encodeOfferReceive(b: *wire.MessageBuilder, offer_id: wire.ObjectId, mime: []const u8, write_fd: c_int) !void {
        const s = try b.begin(offer_id, DataOfferOp.receive);
        try b.putString(mime);
        try b.putFd(write_fd);
        try b.finish(s);
    }

    pub fn encodeOfferAccept(b: *wire.MessageBuilder, offer_id: wire.ObjectId, serial: u32, mime: ?[]const u8) !void {
        const s = try b.begin(offer_id, DataOfferOp.accept);
        try b.putU32(serial);
        if (mime) |m| {
            try b.putString(m);
        } else {
            try b.putU32(0); // null Wayland string
        }
        try b.finish(s);
    }

    pub fn encodeOfferSetActions(b: *wire.MessageBuilder, offer_id: wire.ObjectId, dnd_actions: u32, preferred: u32) !void {
        const s = try b.begin(offer_id, DataOfferOp.set_actions);
        try b.putU32(dnd_actions);
        try b.putU32(preferred);
        try b.finish(s);
    }
};

test "ClipboardEngine MIME<->CF mapping, selection tracking, DnD lifecycle, and wire encoding" {
    const allocator = std.testing.allocator;
    var state = protocol.ClientState.init(allocator);
    defer state.deinit();
    var clip = ClipboardEngine.init(allocator);
    defer clip.deinit();

    clip.data_device_mgr_id = state.allocId();
    const seat_id = state.allocId();

    var b = wire.MessageBuilder.init(allocator);
    defer b.deinit();
    const dev_id = try clip.encodeGetDataDevice(&state, &b, seat_id);
    try std.testing.expect(dev_id != 0);

    // Format mapping round-trips
    try std.testing.expectEqual(@as(?u32, CF_UNICODETEXT), mimeToWin32Format("text/plain;charset=utf-8"));
    try std.testing.expectEqual(@as(?u32, CF_TEXT), mimeToWin32Format("text/plain"));
    try std.testing.expectEqual(@as(?u32, CF_HDROP), mimeToWin32Format("text/uri-list"));
    try std.testing.expectEqual(@as(?u32, CF_DIB), mimeToWin32Format("image/bmp"));
    try std.testing.expectEqualStrings("text/uri-list", win32FormatToMime(CF_HDROP).?);

    // Remote selection offer
    const offer_id: wire.ObjectId = 0xFF000001;
    try clip.recordOfferMime(offer_id, "text/plain;charset=utf-8");
    try clip.recordOfferMime(offer_id, "image/bmp");
    clip.setSelectionOffer(offer_id);

    const sel = clip.currentSelectionOffer().?;
    try std.testing.expect(sel.hasWin32Format(CF_UNICODETEXT));
    try std.testing.expect(sel.hasWin32Format(CF_DIB));
    try std.testing.expect(!sel.hasWin32Format(CF_HDROP));

    // Publish local clipboard selection
    b.reset();
    const src_id = try clip.encodePublishSelection(&state, &b, &.{ CF_UNICODETEXT, CF_TEXT }, 99);
    try std.testing.expect(src_id != 0);
    try std.testing.expect(b.buf.items.len >= 48);

    // Receive request records fd in SCM_RIGHTS list
    b.reset();
    try ClipboardEngine.encodeOfferReceive(&b, offer_id, "text/plain;charset=utf-8", 42);
    try std.testing.expectEqual(@as(usize, 1), b.fds.items.len);
    try std.testing.expectEqual(@as(c_int, 42), b.fds.items[0]);

    // DnD enter -> motion -> drop -> leave
    const dnd_offer: wire.ObjectId = 0xFF000002;
    try clip.recordOfferMime(dnd_offer, "text/uri-list");
    clip.onDndEnter(7, 10, wire.f64ToFixed(100.5), wire.f64ToFixed(200.25), dnd_offer);
    try std.testing.expect(clip.dnd.active);
    try std.testing.expectApproxEqAbs(@as(f64, 100.5), clip.dnd.x, 0.01);
    clip.onDndMotion(wire.f64ToFixed(150.0), wire.f64ToFixed(250.0));
    clip.onDndDrop();
    try std.testing.expect(clip.dnd.dropped);
    clip.onDndLeave();
    try std.testing.expect(!clip.dnd.active);
}
