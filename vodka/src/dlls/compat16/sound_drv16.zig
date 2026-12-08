// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE sound.drv16 (x86_64, i386, aarch64).
// From-scratch 16-bit PC Speaker / Multi-Voice Sound Driver.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("compat16_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

var g_sound_open = std.atomic.Value(u32).init(0);
var g_note_count = std.atomic.Value(u32).init(0);
var g_threshold = std.atomic.Value(u32).init(0);

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn OpenSound16() callconv(win_cc) i16 {
    if (g_sound_open.swap(1, .acq_rel) != 0) return -1; // S_SERDVNA
    return 1; // 1 voice available
}

pub export fn CloseSound16() callconv(win_cc) void {
    g_sound_open.store(0, .monotonic);
    g_note_count.store(0, .monotonic);
}

pub export fn SetVoiceQueueSize16(_: u16, _: u16) callconv(win_cc) i16 {
    return 0;
}

pub export fn SetVoiceNote16(_: u16, _: u16, _: u16, _: u16) callconv(win_cc) i16 {
    _ = g_note_count.fetchAdd(1, .monotonic);
    return 0;
}

pub export fn SetVoiceAccent16(_: u16, _: u16, _: u16, _: u16, _: u16) callconv(win_cc) i16 {
    return 0;
}

pub export fn SetVoiceEnvelope16(_: u16, _: u16, _: u16) callconv(win_cc) i16 {
    return 0;
}

pub export fn SetSoundNoise16(_: u16, _: u16) callconv(win_cc) i16 {
    return 0;
}

pub export fn SetVoiceSound16(_: u16, _: u32, _: u16) callconv(win_cc) i16 {
    _ = g_note_count.fetchAdd(1, .monotonic);
    return 0;
}

pub export fn StartSound16() callconv(win_cc) i16 {
    g_note_count.store(0, .monotonic);
    return 0;
}

pub export fn StopSound16() callconv(win_cc) i16 {
    g_note_count.store(0, .monotonic);
    return 0;
}

pub export fn WaitSoundState16(_: u16) callconv(win_cc) i16 {
    return 0;
}

pub export fn SyncAllVoices16() callconv(win_cc) i16 {
    return 0;
}

pub export fn CountVoiceNotes16(_: u16) callconv(win_cc) i16 {
    return @intCast(g_note_count.load(.monotonic));
}

pub export fn GetThresholdEvent16() callconv(win_cc) u32 {
    return 0;
}

pub export fn GetThresholdStatus16() callconv(win_cc) i16 {
    return 0;
}

pub export fn SetVoiceThreshold16(_: u16, notes: u16) callconv(win_cc) i16 {
    g_threshold.store(notes, .monotonic);
    return 0;
}

pub export fn DoBeep16() callconv(win_cc) i16 {
    return 0;
}

test "sound_drv16 voice open, queue note, start, and close" {
    try std.testing.expectEqual(@as(i16, 1), OpenSound16());
    try std.testing.expectEqual(@as(i16, 0), SetVoiceNote16(1, 60, 4, 0));
    try std.testing.expectEqual(@as(i16, 1), CountVoiceNotes16(1));
    try std.testing.expectEqual(@as(i16, 0), StartSound16());
    try std.testing.expectEqual(@as(i16, 0), CountVoiceNotes16(1));
    CloseSound16();
}
