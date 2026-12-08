// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch XPS Print API (xpsprint.dll) for Vodka.
// Implements StartXpsPrintJob, StartXpsPrintJob1, in-memory XPS print job &
// sequential stream COM objects, and COM class factory entry points.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("vodka_dll_common").pe_abi;
const com = @import("vodka_dll_common").com_base;
const utf16 = @import("vodka_dll_common").utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

pub const XPS_JOB_COMPLETION = enum(u32) {
    in_progress = 0,
    completed = 1,
    cancelled = 2,
    failed = 3,
};

pub const XPS_JOB_STATUS = extern struct {
    jobId: u32,
    currentDocument: i32,
    currentPage: i32,
    currentPageTotal: i32,
    completion: u32,
    jobStatus: i32,
};

pub const IID_IXpsPrintJob = abi.Guid{
    .data1 = 0x5AB89B06,
    .data2 = 0x8194,
    .data3 = 0x425F,
    .data4 = .{ 0xAB, 0x3B, 0xD7, 0xA9, 0x6E, 0x35, 0x01, 0x61 },
};

pub const IID_IXpsPrintJobStream = abi.Guid{
    .data1 = 0x7A77DC5F,
    .data2 = 0x45D6,
    .data3 = 0x4DFF,
    .data4 = .{ 0x93, 0x07, 0xD8, 0xCB, 0x84, 0x63, 0x47, 0xCA },
};

pub const CLSID_XpsPrintFactory = abi.Guid{
    .data1 = 0x6B84F0F2,
    .data2 = 0x31E5,
    .data3 = 0x49B0,
    .data4 = .{ 0xA3, 0x91, 0x2F, 0x6A, 0x48, 0x7E, 0x10, 0x01 },
};

pub const IXpsPrintJobVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(abi.win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Release: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Cancel: *const fn (*anyopaque) callconv(abi.win_cc) i32,
    GetJobStatus: *const fn (*anyopaque, ?*XPS_JOB_STATUS) callconv(abi.win_cc) i32,
};

pub const IXpsPrintJobStreamVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, ?*const abi.Guid, *?*anyopaque) callconv(abi.win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Release: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Read: *const fn (*anyopaque, ?*anyopaque, u32, ?*u32) callconv(abi.win_cc) i32,
    Write: *const fn (*anyopaque, ?*const anyopaque, u32, ?*u32) callconv(abi.win_cc) i32,
    Close: *const fn (*anyopaque) callconv(abi.win_cc) i32,
};

const JobStream = extern struct {
    lpVtbl: *const IXpsPrintJobStreamVtbl,
    ref_count: u32,
    job_slot: u32,
    is_ticket: u32,
    bytes_written: u32,
    closed: u32,
};

const PrintJob = extern struct {
    lpVtbl: *const IXpsPrintJobVtbl,
    ref_count: u32,
    in_use: u32,
    job_id: u32,
    completion: u32,
    job_status: i32,
    doc_stream: JobStream,
    ticket_stream: JobStream,
};

const MAX_JOBS = 16;
var g_jobs: [MAX_JOBS]PrintJob = std.mem.zeroes([MAX_JOBS]PrintJob);
var g_next_job_id: u32 = 1;

fn jobQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IXpsPrintJob)) {
        const job: *PrintJob = @ptrCast(@alignCast(self));
        job.ref_count += 1;
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn jobAddRef(self: *anyopaque) callconv(abi.win_cc) u32 {
    const job: *PrintJob = @ptrCast(@alignCast(self));
    job.ref_count += 1;
    return job.ref_count;
}

fn jobRelease(self: *anyopaque) callconv(abi.win_cc) u32 {
    const job: *PrintJob = @ptrCast(@alignCast(self));
    if (job.ref_count > 0) job.ref_count -= 1;
    if (job.ref_count == 0 and job.doc_stream.ref_count == 0 and job.ticket_stream.ref_count == 0) {
        job.in_use = 0;
    }
    return job.ref_count;
}

fn jobCancel(self: *anyopaque) callconv(abi.win_cc) i32 {
    const job: *PrintJob = @ptrCast(@alignCast(self));
    job.completion = @intFromEnum(XPS_JOB_COMPLETION.cancelled);
    job.job_status = abi.E_ABORT;
    job.doc_stream.closed = 1;
    job.ticket_stream.closed = 1;
    return abi.S_OK;
}

fn jobGetJobStatus(self: *anyopaque, out_status: ?*XPS_JOB_STATUS) callconv(abi.win_cc) i32 {
    const st = out_status orelse return abi.E_POINTER;
    const job: *PrintJob = @ptrCast(@alignCast(self));
    st.* = .{
        .jobId = job.job_id,
        .currentDocument = if (job.doc_stream.bytes_written > 0) 1 else 0,
        .currentPage = if (job.doc_stream.bytes_written > 0) 1 else 0,
        .currentPageTotal = if (job.doc_stream.bytes_written > 0) 1 else 0,
        .completion = job.completion,
        .jobStatus = job.job_status,
    };
    return abi.S_OK;
}

const g_job_vtbl = IXpsPrintJobVtbl{
    .QueryInterface = jobQueryInterface,
    .AddRef = jobAddRef,
    .Release = jobRelease,
    .Cancel = jobCancel,
    .GetJobStatus = jobGetJobStatus,
};

fn streamQueryInterface(self: *anyopaque, riid: ?*const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
    const id = riid orelse {
        ppv.* = null;
        return abi.E_POINTER;
    };
    if (id.eql(abi.IID_IUnknown) or id.eql(IID_IXpsPrintJobStream)) {
        const s: *JobStream = @ptrCast(@alignCast(self));
        s.ref_count += 1;
        ppv.* = self;
        return abi.S_OK;
    }
    ppv.* = null;
    return abi.E_NOINTERFACE;
}

fn streamAddRef(self: *anyopaque) callconv(abi.win_cc) u32 {
    const s: *JobStream = @ptrCast(@alignCast(self));
    s.ref_count += 1;
    return s.ref_count;
}

fn streamRelease(self: *anyopaque) callconv(abi.win_cc) u32 {
    const s: *JobStream = @ptrCast(@alignCast(self));
    if (s.ref_count > 0) s.ref_count -= 1;
    const slot = s.job_slot;
    if (slot < MAX_JOBS) {
        const job = &g_jobs[slot];
        if (job.ref_count == 0 and job.doc_stream.ref_count == 0 and job.ticket_stream.ref_count == 0) {
            job.in_use = 0;
        }
    }
    return s.ref_count;
}

fn streamRead(_: *anyopaque, _: ?*anyopaque, _: u32, pcbRead: ?*u32) callconv(abi.win_cc) i32 {
    if (pcbRead) |p| p.* = 0;
    return abi.E_NOTIMPL;
}

fn streamWrite(self: *anyopaque, pv: ?*const anyopaque, cb: u32, pcbWritten: ?*u32) callconv(abi.win_cc) i32 {
    const s: *JobStream = @ptrCast(@alignCast(self));
    if (cb > 0 and pv == null) return abi.E_POINTER;
    if (s.closed != 0) {
        if (pcbWritten) |p| p.* = 0;
        return abi.E_FAIL;
    }
    s.bytes_written +|= cb;
    if (pcbWritten) |p| p.* = cb;
    return abi.S_OK;
}

fn streamClose(self: *anyopaque) callconv(abi.win_cc) i32 {
    const s: *JobStream = @ptrCast(@alignCast(self));
    s.closed = 1;
    const slot = s.job_slot;
    if (slot < MAX_JOBS) {
        const job = &g_jobs[slot];
        if (job.completion == @intFromEnum(XPS_JOB_COMPLETION.in_progress) and s.is_ticket == 0) {
            job.completion = @intFromEnum(XPS_JOB_COMPLETION.completed);
            job.job_status = abi.S_OK;
        }
    }
    return abi.S_OK;
}

const g_stream_vtbl = IXpsPrintJobStreamVtbl{
    .QueryInterface = streamQueryInterface,
    .AddRef = streamAddRef,
    .Release = streamRelease,
    .Read = streamRead,
    .Write = streamWrite,
    .Close = streamClose,
};

fn allocateJob() ?*PrintJob {
    for (&g_jobs, 0..) |*job, idx| {
        if (job.in_use == 0) {
            const id = g_next_job_id;
            g_next_job_id +%= 1;
            if (g_next_job_id == 0) g_next_job_id = 1;
            job.* = .{
                .lpVtbl = &g_job_vtbl,
                .ref_count = 0,
                .in_use = 1,
                .job_id = id,
                .completion = @intFromEnum(XPS_JOB_COMPLETION.in_progress),
                .job_status = abi.S_OK,
                .doc_stream = .{
                    .lpVtbl = &g_stream_vtbl,
                    .ref_count = 0,
                    .job_slot = @intCast(idx),
                    .is_ticket = 0,
                    .bytes_written = 0,
                    .closed = 0,
                },
                .ticket_stream = .{
                    .lpVtbl = &g_stream_vtbl,
                    .ref_count = 0,
                    .job_slot = @intCast(idx),
                    .is_ticket = 1,
                    .bytes_written = 0,
                    .closed = 0,
                },
            };
            return job;
        }
    }
    return null;
}

const g_servers = [_]com.SimpleComServer{
    .{
        .clsid = CLSID_XpsPrintFactory,
        .iid = IID_IXpsPrintJob,
        .instance = &com.g_empty_factory,
    },
};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(abi.win_cc) abi.DllBool {
    return abi.dllTrue();
}

pub export fn StartXpsPrintJob(
    printerName: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: ?[*]const u8,
    _: u32,
    xpsPrintJob: ?*?*anyopaque,
    documentStream: ?*?*anyopaque,
    printTicketStream: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    if (xpsPrintJob) |p| p.* = null;
    if (documentStream) |p| p.* = null;
    if (printTicketStream) |p| p.* = null;

    if (printerName == null or utf16.lenW(printerName) == 0) return abi.E_INVALIDARG;
    if (xpsPrintJob == null) return abi.E_POINTER;

    const job = allocateJob() orelse return abi.E_OUTOFMEMORY;
    job.ref_count = 1;
    xpsPrintJob.?.* = @ptrCast(job);

    if (documentStream) |ds| {
        job.doc_stream.ref_count = 1;
        ds.* = @ptrCast(&job.doc_stream);
    }
    if (printTicketStream) |ts| {
        job.ticket_stream.ref_count = 1;
        ts.* = @ptrCast(&job.ticket_stream);
    }
    return abi.S_OK;
}

pub export fn StartXpsPrintJob1(
    printerName: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?[*:0]const u16,
    _: ?*anyopaque,
    _: ?*anyopaque,
    xpsPrintJob: ?*?*anyopaque,
    printContentReceiver: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    if (xpsPrintJob) |p| p.* = null;
    if (printContentReceiver) |p| p.* = null;

    if (printerName == null or utf16.lenW(printerName) == 0) return abi.E_INVALIDARG;
    if (xpsPrintJob == null) return abi.E_POINTER;

    const job = allocateJob() orelse return abi.E_OUTOFMEMORY;
    job.ref_count = 1;
    xpsPrintJob.?.* = @ptrCast(job);

    if (printContentReceiver) |rc| {
        job.doc_stream.ref_count = 1;
        rc.* = @ptrCast(&job.doc_stream);
    }
    return abi.S_OK;
}

pub export fn DllGetClassObject(
    rclsid: ?*const abi.Guid,
    riid: ?*const abi.Guid,
    ppv: ?*?*anyopaque,
) callconv(abi.win_cc) i32 {
    return com.defaultGetClassObject(&g_servers, rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(abi.win_cc) i32 {
    for (&g_jobs) |*job| {
        if (job.in_use != 0) return abi.S_FALSE;
    }
    return abi.S_OK;
}

test "xpsprint job lifecycle, stream write, close, cancel, and COM class object" {
    const printer = [_:0]u16{ 'X', 'P', 'S', 0 };
    var job_ptr: ?*anyopaque = null;
    var doc_ptr: ?*anyopaque = null;
    var ticket_ptr: ?*anyopaque = null;

    try std.testing.expectEqual(abi.E_INVALIDARG, StartXpsPrintJob(null, null, null, null, null, null, 0, &job_ptr, &doc_ptr, null));
    try std.testing.expectEqual(abi.S_OK, StartXpsPrintJob(&printer, null, null, null, null, null, 0, &job_ptr, &doc_ptr, &ticket_ptr));
    try std.testing.expect(job_ptr != null);
    try std.testing.expect(doc_ptr != null);
    try std.testing.expect(ticket_ptr != null);
    try std.testing.expectEqual(abi.S_FALSE, DllCanUnloadNow());

    const job: *PrintJob = @ptrCast(@alignCast(job_ptr.?));
    const doc: *JobStream = @ptrCast(@alignCast(doc_ptr.?));
    const ticket: *JobStream = @ptrCast(@alignCast(ticket_ptr.?));

    const payload = "XPSDOC";
    var written: u32 = 0;
    try std.testing.expectEqual(abi.S_OK, doc.lpVtbl.Write(doc_ptr.?, payload.ptr, payload.len, &written));
    try std.testing.expectEqual(@as(u32, 6), written);
    try std.testing.expectEqual(abi.S_OK, doc.lpVtbl.Close(doc_ptr.?));

    var status: XPS_JOB_STATUS = undefined;
    try std.testing.expectEqual(abi.S_OK, job.lpVtbl.GetJobStatus(job_ptr.?, &status));
    try std.testing.expectEqual(@intFromEnum(XPS_JOB_COMPLETION.completed), status.completion);
    try std.testing.expectEqual(@as(i32, 1), status.currentPage);

    try std.testing.expectEqual(@as(u32, 0), doc.lpVtbl.Release(doc_ptr.?));
    try std.testing.expectEqual(@as(u32, 0), ticket.lpVtbl.Release(ticket_ptr.?));
    try std.testing.expectEqual(@as(u32, 0), job.lpVtbl.Release(job_ptr.?));
    try std.testing.expectEqual(abi.S_OK, DllCanUnloadNow());

    var job1_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, StartXpsPrintJob1(&printer, null, null, null, null, &job1_ptr, null));
    const job1: *PrintJob = @ptrCast(@alignCast(job1_ptr.?));
    try std.testing.expectEqual(abi.S_OK, job1.lpVtbl.Cancel(job1_ptr.?));
    try std.testing.expectEqual(abi.S_OK, job1.lpVtbl.GetJobStatus(job1_ptr.?, &status));
    try std.testing.expectEqual(@intFromEnum(XPS_JOB_COMPLETION.cancelled), status.completion);
    _ = job1.lpVtbl.Release(job1_ptr.?);

    var cls_out: ?*anyopaque = null;
    try std.testing.expectEqual(abi.S_OK, DllGetClassObject(&CLSID_XpsPrintFactory, &abi.IID_IClassFactory, &cls_out));
    try std.testing.expect(cls_out != null);
}
