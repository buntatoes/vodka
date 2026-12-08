// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE xmllite.dll (x86_64, i386, aarch64).
// From-scratch XmlLite pull parser (IXmlReader) & serializer (IXmlWriter).

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const wc = @import("web_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = wc.win_cc;
const DllBool = wc.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return wc.dllTrue();
}

pub export fn CreateXmlReader(riid: ?*const wc.Guid, ppvObject: ?*?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return wc.createXmlReader(riid, ppvObject);
}

pub export fn CreateXmlReaderInputWithEncodingCodePage(
    pInputStream: ?*anyopaque,
    _: ?*anyopaque,
    nEncodingCodePage: u32,
    _: DllBool,
    pwszBaseUri: ?[*:0]const u16,
    ppInput: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return wc.createXmlReaderInput(pInputStream, nEncodingCodePage, pwszBaseUri, ppInput);
}

pub export fn CreateXmlReaderInputWithEncodingName(
    pInputStream: ?*anyopaque,
    _: ?*anyopaque,
    pwszEncodingName: ?[*:0]const u16,
    _: DllBool,
    pwszBaseUri: ?[*:0]const u16,
    ppInput: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return wc.createXmlReaderInputByName(pInputStream, pwszEncodingName, pwszBaseUri, ppInput);
}

pub export fn CreateXmlWriter(riid: ?*const wc.Guid, ppvObject: ?*?*anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
    return wc.createXmlWriter(riid, ppvObject);
}

pub export fn CreateXmlWriterOutputWithEncodingCodePage(
    pOutputStream: ?*anyopaque,
    _: ?*anyopaque,
    nEncodingCodePage: u32,
    ppOutput: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return wc.createXmlWriterOutput(pOutputStream, nEncodingCodePage, ppOutput);
}

pub export fn CreateXmlWriterOutputWithEncodingName(
    pOutputStream: ?*anyopaque,
    _: ?*anyopaque,
    pwszEncodingName: ?[*:0]const u16,
    ppOutput: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return wc.createXmlWriterOutputByName(pOutputStream, pwszEncodingName, ppOutput);
}

test "xmllite UTF-16 round-trip via CreateXmlWriter and CreateXmlReader" {
    const stm = wc.createMemStream(&.{}) orelse return error.OutOfMemory;
    defer _ = stm.lpVtbl.Release(stm);

    const enc_w = [_:0]u16{ 'u', 't', 'f', '-', '1', '6' };
    var wout: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, CreateXmlWriterOutputWithEncodingName(stm, null, &enc_w, &wout));
    defer {
        const obj: *wc.ComObject = @ptrCast(@alignCast(wout.?));
        const vtbl: *const wc.IUnknownVtbl = @ptrCast(@alignCast(obj.lpVtbl));
        _ = vtbl.Release(wout.?);
    }

    var wraw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, CreateXmlWriter(&wc.IID_IXmlWriter, &wraw, null));
    const writer: *wc.XmlWriter = @ptrCast(@alignCast(wraw.?));
    defer _ = writer.lpVtbl.Release(writer);

    try std.testing.expectEqual(wc.S_OK, writer.lpVtbl.SetOutput(writer, wout));
    const tag_w = [_:0]u16{ 'p', 'i', 'n', 'g' };
    const val_w = [_:0]u16{ 'o', 'k' };
    try std.testing.expectEqual(wc.S_OK, writer.lpVtbl.WriteElementString(writer, null, &tag_w, null, &val_w));
    try std.testing.expectEqual(wc.S_OK, writer.lpVtbl.Flush(writer));

    // Rewind stream and parse with CreateXmlReaderInputWithEncodingCodePage(1200)
    try std.testing.expectEqual(wc.S_OK, stm.lpVtbl.Seek(stm, 0, 0, null));
    var rin: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, CreateXmlReaderInputWithEncodingCodePage(stm, null, 1200, wc.dllTrue(), null, &rin));
    defer {
        const obj: *wc.ComObject = @ptrCast(@alignCast(rin.?));
        const vtbl: *const wc.IUnknownVtbl = @ptrCast(@alignCast(obj.lpVtbl));
        _ = vtbl.Release(rin.?);
    }

    var rraw: ?*anyopaque = null;
    try std.testing.expectEqual(wc.S_OK, CreateXmlReader(&wc.IID_IXmlReader, &rraw, null));
    const reader: *wc.XmlReader = @ptrCast(@alignCast(rraw.?));
    defer _ = reader.lpVtbl.Release(reader);

    try std.testing.expectEqual(wc.S_OK, reader.lpVtbl.SetInput(reader, rin));
    var nt: u32 = 0;
    try std.testing.expectEqual(wc.S_OK, reader.lpVtbl.Read(reader, &nt));
    try std.testing.expectEqual(@intFromEnum(wc.XmlNodeType.Element), nt);
    var qptr: ?[*:0]const u16 = null;
    var qlen: u32 = 0;
    try std.testing.expectEqual(wc.S_OK, reader.lpVtbl.GetLocalName(reader, &qptr, &qlen));
    try std.testing.expect(common.utf16.eqlUtf16IgnoreCaseAscii(qptr.?[0..qlen], "ping"));
}
