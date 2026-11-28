// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Wave 2 / Wave 11: vodkaserver live binary RPC request dispatcher.
// Serves concurrent clients over AF_UNIX sockets using 64-byte GenericRequest /
// GenericReply frames backed by Vodka's NT Object, HandleTable, Sync, Registry,
// Process, Atom, Pipe, IOCP, Mapping, Job, Token, WindowStation, FileLock, and
// Mailslot kernel subsystems.
// No fighting on the socket — unless an unprivileged token tries to enter Small Heath.

const std = @import("std");
const ntstatus = @import("ntstatus.zig");
const object = @import("object.zig");
const handle = @import("handle.zig");
const sync = @import("sync.zig");
const registry = @import("registry.zig");
const wire = @import("wire.zig");
const process = @import("process.zig");
const atom = @import("atom.zig");
const pipe_mod = @import("pipe.zig");
const iocp = @import("iocp.zig");
const mapping = @import("mapping.zig");
const job = @import("job.zig");
const token = @import("token.zig");
const winstation = @import("winstation.zig");
const file_lock = @import("file_lock.zig");
const mailslot = @import("mailslot.zig");

pub const STATUS_FILE_LOCK_CONFLICT: ntstatus.Status = 0xC0000054;
pub const STATUS_RANGE_NOT_LOCKED: ntstatus.Status = 0xC000007E;

pub const RpcOpcode = enum(i32) {
    ping = 0,
    init_first_thread = 1,
    create_event = 2,
    event_op = 3,
    close_handle = 4,
    reg_set_value = 5,
    reg_get_value = 6,
    create_mutex = 7,
    release_mutex = 8,
    create_semaphore = 9,
    release_semaphore = 10,
    dup_handle = 11,
    flush_registry = 12,
    reg_delete_value = 13,
    // Wave 11 live NT kernel subsystem opcodes
    create_process = 14,
    terminate_process = 15,
    query_process = 16,
    add_atom = 17,
    find_atom = 18,
    get_atom_name = 19,
    delete_atom = 20,
    create_pipe = 21,
    pipe_write = 22,
    pipe_read = 23,
    create_iocp = 24,
    post_iocp = 25,
    dequeue_iocp = 26,
    create_mapping = 27,
    query_mapping = 28,
    create_job = 29,
    assign_job = 30,
    query_job = 31,
    create_token = 32,
    check_privilege = 33,
    open_winstation = 34,
    set_clipboard = 35,
    get_clipboard = 36,
    lock_file = 37,
    unlock_file = 38,
    create_mailslot = 39,
    mailslot_write = 40,
    mailslot_read = 41,
    get_kernel_stats = 42,
    _,
};

pub const EventOpKind = enum(u32) {
    pulse = 0,
    set = 1,
    reset = 2,
};

pub const ServerKernel = struct {
    allocator: std.mem.Allocator,
    namespace: object.Namespace,
    handles: handle.HandleTable,
    reg: registry.Registry,
    proc_table: process.ProcessTable,
    atoms: atom.AtomTable,
    pipes: pipe_mod.PipeManager,
    pipe_instances: std.AutoHashMapUnmanaged(u32, *pipe_mod.PipeInstance) = .empty,
    iocps: std.AutoHashMapUnmanaged(u32, *iocp.IoCompletionPort) = .empty,
    mappings: std.AutoHashMapUnmanaged(u32, *mapping.SectionMapping) = .empty,
    jobs: std.AutoHashMapUnmanaged(u32, *job.JobObject) = .empty,
    tokens: std.AutoHashMapUnmanaged(u32, *token.Token) = .empty,
    winstations: std.ArrayList(*winstation.WindowStation) = .empty,
    clipboard_data: std.AutoHashMapUnmanaged(u32, []u8) = .empty,
    locks: file_lock.FileLockTable,
    mailslots: mailslot.MailslotManager,
    mailslot_handles: std.AutoHashMapUnmanaged(u32, *mailslot.Mailslot) = .empty,
    server_start: i64,
    next_pid: u32 = 100,
    next_tid: u32 = 104,
    next_obj_id: u32 = 1,
    requests_served: u64 = 0,

    pub fn init(allocator: std.mem.Allocator) !ServerKernel {
        var reg = try registry.Registry.init(allocator);
        errdefer reg.deinit();

        var winstations: std.ArrayList(*winstation.WindowStation) = .empty;
        errdefer {
            for (winstations.items) |ws| {
                ws.deinit();
                allocator.destroy(ws);
            }
            winstations.deinit(allocator);
        }

        // Pre-populate default interactive WindowStation "WinSta0"
        const default_name = try object.utf8ToUtf16Alloc(allocator, "WinSta0");
        defer allocator.free(default_name);
        const ws = try allocator.create(winstation.WindowStation);
        errdefer allocator.destroy(ws);
        ws.* = try winstation.WindowStation.init(allocator, default_name);
        try winstations.append(allocator, ws);

        return .{
            .allocator = allocator,
            .namespace = object.Namespace.init(allocator),
            .handles = handle.HandleTable.init(allocator),
            .reg = reg,
            .proc_table = process.ProcessTable.init(allocator),
            .atoms = atom.AtomTable.init(allocator),
            .pipes = pipe_mod.PipeManager.init(allocator),
            .winstations = winstations,
            .locks = file_lock.FileLockTable.init(allocator),
            .mailslots = mailslot.MailslotManager.init(allocator),
            .server_start = ntstatus.currentNtTime(),
        };
    }

    pub fn deinit(self: *ServerKernel) void {
        self.pipe_instances.deinit(self.allocator);
        self.pipes.deinit();

        var iocp_it = self.iocps.valueIterator();
        while (iocp_it.next()) |p| {
            p.*.deinit();
            self.allocator.destroy(p.*);
        }
        self.iocps.deinit(self.allocator);

        var map_it = self.mappings.valueIterator();
        while (map_it.next()) |m| {
            m.*.deinit();
            self.allocator.destroy(m.*);
        }
        self.mappings.deinit(self.allocator);

        var job_it = self.jobs.valueIterator();
        while (job_it.next()) |j| {
            j.*.deinit();
            self.allocator.destroy(j.*);
        }
        self.jobs.deinit(self.allocator);

        var tok_it = self.tokens.valueIterator();
        while (tok_it.next()) |t| {
            t.*.deinit();
            self.allocator.destroy(t.*);
        }
        self.tokens.deinit(self.allocator);

        for (self.winstations.items) |ws| {
            ws.deinit();
            self.allocator.destroy(ws);
        }
        self.winstations.deinit(self.allocator);

        var clip_it = self.clipboard_data.valueIterator();
        while (clip_it.next()) |buf| {
            self.allocator.free(buf.*);
        }
        self.clipboard_data.deinit(self.allocator);

        self.locks.deinit();
        self.mailslot_handles.deinit(self.allocator);
        self.mailslots.deinit();
        self.atoms.deinit();
        self.proc_table.deinit();
        self.handles.deinit();
        self.namespace.deinit();
        self.reg.deinit();
    }

    fn allocObjId(self: *ServerKernel) u32 {
        const id = self.next_obj_id;
        self.next_obj_id +%= 1;
        if (self.next_obj_id == 0) self.next_obj_id = 1;
        return id;
    }

    fn activeHandleCount(self: *const ServerKernel) u32 {
        var count: u32 = 0;
        for (self.handles.entries.items) |e| {
            if (e.ptr != null) count += 1;
        }
        return count;
    }

    fn destroyEvent(obj: *object.Object) void {
        if (obj.payload) |p| {
            const ev: *sync.Event = @ptrCast(@alignCast(p));
            obj.allocator.destroy(ev);
        }
    }

    fn destroyMutex(obj: *object.Object) void {
        if (obj.payload) |p| {
            const mtx: *sync.Mutex = @ptrCast(@alignCast(p));
            obj.allocator.destroy(mtx);
        }
    }

    fn destroySemaphore(obj: *object.Object) void {
        if (obj.payload) |p| {
            const sem: *sync.Semaphore = @ptrCast(@alignCast(p));
            obj.allocator.destroy(sem);
        }
    }

    pub fn dispatch(
        self: *ServerKernel,
        req: *const wire.GenericRequest,
        req_vararg: []const u8,
        reply_vararg: *std.ArrayList(u8),
    ) wire.GenericReply {
        self.requests_served += 1;
        reply_vararg.clearRetainingCapacity();

        var rep: wire.GenericReply = .{ .raw = @splat(0) };
        const op: RpcOpcode = @enumFromInt(req.header.req);

        switch (op) {
            .ping => {
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], 0x564F444B, .little); // "VODK"
                std.mem.writeInt(u64, rep.raw[16..24], self.requests_served, .little);
                return rep;
            },
            .init_first_thread => {
                const pid = self.next_pid;
                const tid = self.next_tid;
                self.next_pid += 4;
                self.next_tid += 4;
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], pid, .little);
                std.mem.writeInt(u32, rep.raw[12..16], tid, .little);
                std.mem.writeInt(i64, rep.raw[16..24], self.server_start, .little);
                return rep;
            },
            .create_event => {
                const manual = std.mem.readInt(u32, req.raw[12..16], .little) != 0;
                const init_state = std.mem.readInt(u32, req.raw[16..20], .little) != 0;
                const access = std.mem.readInt(u32, req.raw[20..24], .little);

                const ev = self.allocator.create(sync.Event) catch return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                ev.* = .{ .manual_reset = manual, .signaled = init_state };

                const obj = object.Object.create(self.allocator, .event, ev, destroyEvent) catch {
                    self.allocator.destroy(ev);
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                };
                defer obj.release();

                if (req_vararg.len > 0) {
                    const name16 = object.utf8ToUtf16Alloc(self.allocator, req_vararg) catch
                        return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                    defer self.allocator.free(name16);
                    self.namespace.link(obj, name16, true) catch
                        return wire.makeErrorReply(ntstatus.STATUS_OBJECT_NAME_COLLISION);
                }

                const h = self.handles.allocHandle(obj, if (access != 0) access else 0x001f0003, 0) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], h, .little);
                return rep;
            },
            .event_op => {
                const h = std.mem.readInt(u32, req.raw[12..16], .little);
                const kind: EventOpKind = @enumFromInt(std.mem.readInt(u32, req.raw[16..20], .little));
                const obj = self.handles.getObject(h, 0, .event) catch
                    return wire.makeErrorReply(ntstatus.STATUS_INVALID_HANDLE);
                const ev: *sync.Event = @ptrCast(@alignCast(obj.payload.?));
                const prev = switch (kind) {
                    .set => ev.set(),
                    .reset => ev.reset(),
                    .pulse => blk: {
                        const p = ev.set();
                        _ = ev.reset();
                        break :blk p;
                    },
                };
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], @intFromBool(prev), .little);
                return rep;
            },
            .close_handle => {
                const h = std.mem.readInt(u32, req.raw[12..16], .little);
                self.handles.closeHandle(h) catch |err| {
                    return wire.makeErrorReply(switch (err) {
                        error.NotClosable => ntstatus.STATUS_HANDLE_NOT_CLOSABLE,
                        else => ntstatus.STATUS_INVALID_HANDLE,
                    });
                };
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                return rep;
            },
            .reg_set_value => {
                // Vararg format: "path\0name\0value"; optional type in req.raw[12..16] (defaults to REG_SZ)
                var it = std.mem.splitScalar(u8, req_vararg, 0);
                const path = it.next() orelse return wire.makeErrorReply(ntstatus.STATUS_INVALID_PARAMETER);
                const name = it.next() orelse return wire.makeErrorReply(ntstatus.STATUS_INVALID_PARAMETER);
                const val = it.rest();
                const raw_type = std.mem.readInt(u32, req.raw[12..16], .little);
                const rtype: registry.RegType = if (raw_type == 0) .sz else @enumFromInt(raw_type);
                const key = self.reg.root.openOrCreatePath(path) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                key.setValue(name, rtype, val) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                return rep;
            },
            .reg_get_value => {
                // Vararg format: "path\0name"
                var it = std.mem.splitScalar(u8, req_vararg, 0);
                const path = it.next() orelse return wire.makeErrorReply(ntstatus.STATUS_INVALID_PARAMETER);
                const name = it.next() orelse return wire.makeErrorReply(ntstatus.STATUS_INVALID_PARAMETER);
                const key = (self.reg.root.openPath(path) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY)) orelse
                    return wire.makeErrorReply(ntstatus.STATUS_OBJECT_NAME_NOT_FOUND);
                const val = (key.getValue(name) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY)) orelse
                    return wire.makeErrorReply(ntstatus.STATUS_OBJECT_NAME_NOT_FOUND);
                if (val.data.len > req.header.reply_size) {
                    rep.header.@"error" = ntstatus.STATUS_BUFFER_TOO_SMALL;
                    std.mem.writeInt(u32, rep.raw[8..12], @intCast(val.data.len), .little);
                    std.mem.writeInt(u32, rep.raw[12..16], @intFromEnum(val.reg_type), .little);
                    return rep;
                }
                reply_vararg.appendSlice(self.allocator, val.data) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                rep.header.reply_size = @intCast(val.data.len);
                std.mem.writeInt(u32, rep.raw[12..16], @intFromEnum(val.reg_type), .little);
                return rep;
            },
            .reg_delete_value => {
                var it = std.mem.splitScalar(u8, req_vararg, 0);
                const path = it.next() orelse return wire.makeErrorReply(ntstatus.STATUS_INVALID_PARAMETER);
                const name = it.next() orelse return wire.makeErrorReply(ntstatus.STATUS_INVALID_PARAMETER);
                const key = (self.reg.root.openPath(path) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY)) orelse
                    return wire.makeErrorReply(ntstatus.STATUS_OBJECT_NAME_NOT_FOUND);
                const removed = key.deleteValue(name) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                if (!removed) return wire.makeErrorReply(ntstatus.STATUS_OBJECT_NAME_NOT_FOUND);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                return rep;
            },
            .create_mutex => {
                const owned = std.mem.readInt(u32, req.raw[12..16], .little) != 0;
                const tid = std.mem.readInt(u32, req.raw[16..20], .little);
                const mtx = self.allocator.create(sync.Mutex) catch return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                mtx.* = .{};
                if (owned) _ = mtx.acquire(if (tid != 0) tid else 1);
                const obj = object.Object.create(self.allocator, .mutex, mtx, destroyMutex) catch {
                    self.allocator.destroy(mtx);
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                };
                defer obj.release();
                const h = self.handles.allocHandle(obj, 0x001f0001, 0) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], h, .little);
                return rep;
            },
            .release_mutex => {
                const h = std.mem.readInt(u32, req.raw[12..16], .little);
                const tid = std.mem.readInt(u32, req.raw[16..20], .little);
                const obj = self.handles.getObject(h, 0, .mutex) catch
                    return wire.makeErrorReply(ntstatus.STATUS_INVALID_HANDLE);
                const mtx: *sync.Mutex = @ptrCast(@alignCast(obj.payload.?));
                const prev = mtx.release(if (tid != 0) tid else 1) catch
                    return wire.makeErrorReply(ntstatus.STATUS_MUTANT_NOT_OWNED);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], prev, .little);
                return rep;
            },
            .create_semaphore => {
                const init_count = std.mem.readInt(u32, req.raw[12..16], .little);
                const max_count = std.mem.readInt(u32, req.raw[16..20], .little);
                if (max_count == 0 or init_count > max_count) return wire.makeErrorReply(ntstatus.STATUS_INVALID_PARAMETER);
                const sem = self.allocator.create(sync.Semaphore) catch return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                sem.* = .{ .count = init_count, .max = max_count };
                const obj = object.Object.create(self.allocator, .semaphore, sem, destroySemaphore) catch {
                    self.allocator.destroy(sem);
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                };
                defer obj.release();
                const h = self.handles.allocHandle(obj, 0x001f0003, 0) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], h, .little);
                return rep;
            },
            .release_semaphore => {
                const h = std.mem.readInt(u32, req.raw[12..16], .little);
                const add_count = std.mem.readInt(u32, req.raw[16..20], .little);
                const obj = self.handles.getObject(h, 0, .semaphore) catch
                    return wire.makeErrorReply(ntstatus.STATUS_INVALID_HANDLE);
                const sem: *sync.Semaphore = @ptrCast(@alignCast(obj.payload.?));
                const prev = sem.release(add_count) catch
                    return wire.makeErrorReply(ntstatus.STATUS_SEMAPHORE_LIMIT_EXCEEDED);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], prev, .little);
                return rep;
            },
            .dup_handle => {
                const src_h = std.mem.readInt(u32, req.raw[12..16], .little);
                const opts = std.mem.readInt(u32, req.raw[16..20], .little);
                const new_h = self.handles.duplicateHandle(src_h, &self.handles, 0, 0, opts | handle.DUPLICATE_SAME_ACCESS) catch
                    return wire.makeErrorReply(ntstatus.STATUS_INVALID_HANDLE);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], new_h, .little);
                return rep;
            },
            .flush_registry => {
                const text = self.reg.serializeRegText(self.allocator) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                defer self.allocator.free(text);
                if (text.len <= req.header.reply_size) {
                    reply_vararg.appendSlice(self.allocator, text) catch
                        return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                    rep.header.reply_size = @intCast(text.len);
                }
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                return rep;
            },

            // ---- Wave 11: Process subsystem (14..16) ----
            .create_process => {
                const parent_pid = std.mem.readInt(u32, req.raw[12..16], .little);
                const inherit = std.mem.readInt(u32, req.raw[16..20], .little) != 0;
                const image_name = if (req_vararg.len > 0) req_vararg else "vodka.exe";
                const proc = self.proc_table.createProcess(
                    parent_pid,
                    image_name,
                    image_name,
                    "C:\\",
                    "Default",
                    inherit,
                ) catch return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                const thr = self.proc_table.createThread(proc.pid, 0, false) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], proc.pid, .little);
                std.mem.writeInt(u32, rep.raw[12..16], thr.tid, .little);
                return rep;
            },
            .terminate_process => {
                const pid = std.mem.readInt(u32, req.raw[12..16], .little);
                const exit_code = std.mem.readInt(u32, req.raw[16..20], .little);
                self.proc_table.terminateProcess(pid, exit_code) catch
                    return wire.makeErrorReply(ntstatus.STATUS_OBJECT_NAME_NOT_FOUND);
                _ = self.locks.releaseProcessLocks(pid);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                return rep;
            },
            .query_process => {
                const pid = std.mem.readInt(u32, req.raw[12..16], .little);
                const proc = self.proc_table.getProcess(pid) orelse
                    return wire.makeErrorReply(ntstatus.STATUS_OBJECT_NAME_NOT_FOUND);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], proc.pid, .little);
                std.mem.writeInt(u32, rep.raw[12..16], proc.parent_pid, .little);
                std.mem.writeInt(u32, rep.raw[16..20], @intFromEnum(proc.state), .little);
                std.mem.writeInt(u32, rep.raw[20..24], proc.exit_code, .little);
                std.mem.writeInt(u32, rep.raw[24..28], @intCast(proc.thread_ids.items.len), .little);
                const img = proc.startup_info.image_path;
                if (img.len > 0 and img.len <= req.header.reply_size) {
                    reply_vararg.appendSlice(self.allocator, img) catch
                        return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                    rep.header.reply_size = @intCast(img.len);
                }
                return rep;
            },

            // ---- Wave 11: Atom subsystem (17..20) ----
            .add_atom => {
                if (req_vararg.len == 0) return wire.makeErrorReply(ntstatus.STATUS_INVALID_PARAMETER);
                const atom_val = self.atoms.addAtomUtf8(req_vararg) catch |err| {
                    return wire.makeErrorReply(switch (err) {
                        error.OutOfMemory => ntstatus.STATUS_NO_MEMORY,
                        else => ntstatus.STATUS_INVALID_PARAMETER,
                    });
                };
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], atom_val, .little);
                return rep;
            },
            .find_atom => {
                if (req_vararg.len == 0) return wire.makeErrorReply(ntstatus.STATUS_INVALID_PARAMETER);
                const atom_val = self.atoms.findAtomUtf8(req_vararg) catch |err| {
                    return wire.makeErrorReply(switch (err) {
                        error.AtomNotFound => ntstatus.STATUS_OBJECT_NAME_NOT_FOUND,
                        error.OutOfMemory => ntstatus.STATUS_NO_MEMORY,
                        else => ntstatus.STATUS_INVALID_PARAMETER,
                    });
                };
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], atom_val, .little);
                return rep;
            },
            .get_atom_name => {
                const raw_atom = std.mem.readInt(u32, req.raw[12..16], .little);
                if (raw_atom == 0 or raw_atom > 0xFFFF) return wire.makeErrorReply(ntstatus.STATUS_INVALID_PARAMETER);
                var wbuf: [atom.MAX_ATOM_NAME_CHARS]u16 = undefined;
                const wlen = self.atoms.getAtomName(@intCast(raw_atom), &wbuf) catch |err| {
                    return wire.makeErrorReply(switch (err) {
                        error.AtomNotFound => ntstatus.STATUS_OBJECT_NAME_NOT_FOUND,
                        error.BufferTooSmall => ntstatus.STATUS_BUFFER_TOO_SMALL,
                        else => ntstatus.STATUS_INVALID_PARAMETER,
                    });
                };
                const utf8 = std.unicode.utf16LeToUtf8Alloc(self.allocator, wbuf[0..wlen]) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                defer self.allocator.free(utf8);
                if (utf8.len > req.header.reply_size) {
                    rep.header.@"error" = ntstatus.STATUS_BUFFER_TOO_SMALL;
                    std.mem.writeInt(u32, rep.raw[8..12], @intCast(utf8.len), .little);
                    return rep;
                }
                reply_vararg.appendSlice(self.allocator, utf8) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                rep.header.reply_size = @intCast(utf8.len);
                std.mem.writeInt(u32, rep.raw[8..12], @intCast(utf8.len), .little);
                return rep;
            },
            .delete_atom => {
                const raw_atom = std.mem.readInt(u32, req.raw[12..16], .little);
                if (raw_atom == 0 or raw_atom > 0xFFFF) return wire.makeErrorReply(ntstatus.STATUS_INVALID_PARAMETER);
                self.atoms.deleteAtom(@intCast(raw_atom)) catch |err| {
                    return wire.makeErrorReply(switch (err) {
                        error.AtomNotFound => ntstatus.STATUS_OBJECT_NAME_NOT_FOUND,
                        else => ntstatus.STATUS_INVALID_PARAMETER,
                    });
                };
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                return rep;
            },

            // ---- Wave 11: Named Pipe subsystem (21..23) ----
            .create_pipe => {
                if (req_vararg.len == 0) return wire.makeErrorReply(ntstatus.STATUS_INVALID_PARAMETER);
                const raw_buf = std.mem.readInt(u32, req.raw[12..16], .little);
                const buf_size: usize = if (raw_buf == 0) 4096 else raw_buf;
                const mode_raw = std.mem.readInt(u32, req.raw[16..20], .little);
                const pmode: pipe_mod.PipeMode = if (mode_raw == 1) .message else .byte;
                const max_inst_raw = std.mem.readInt(u32, req.raw[20..24], .little);
                const max_inst: u32 = if (max_inst_raw == 0) pipe_mod.UNLIMITED_INSTANCES else max_inst_raw;

                const name16 = object.utf8ToUtf16Alloc(self.allocator, req_vararg) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                defer self.allocator.free(name16);

                const inst = self.pipes.createNamedPipe(name16, pmode, .duplex, max_inst, buf_size, buf_size) catch |err| {
                    return wire.makeErrorReply(switch (err) {
                        error.OutOfMemory => ntstatus.STATUS_NO_MEMORY,
                        error.MaxInstancesReached => ntstatus.STATUS_ACCESS_DENIED,
                        else => ntstatus.STATUS_INVALID_PARAMETER,
                    });
                };
                inst.acceptClient() catch {};

                const pipe_id = self.allocObjId();
                self.pipe_instances.put(self.allocator, pipe_id, inst) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], pipe_id, .little);
                return rep;
            },
            .pipe_write => {
                const pipe_id = std.mem.readInt(u32, req.raw[12..16], .little);
                const sender_raw = std.mem.readInt(u32, req.raw[16..20], .little);
                const sender: pipe_mod.PipeEnd = if (sender_raw == 1) .server else .client;
                const inst = self.pipe_instances.get(pipe_id) orelse
                    return wire.makeErrorReply(ntstatus.STATUS_INVALID_HANDLE);
                const written = inst.write(sender, req_vararg) catch |err| {
                    return wire.makeErrorReply(switch (err) {
                        error.BufferFull => ntstatus.STATUS_BUFFER_OVERFLOW,
                        error.OutOfMemory => ntstatus.STATUS_NO_MEMORY,
                        else => ntstatus.STATUS_UNSUCCESSFUL,
                    });
                };
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], @intCast(written), .little);
                return rep;
            },
            .pipe_read => {
                const pipe_id = std.mem.readInt(u32, req.raw[12..16], .little);
                const reader_raw = std.mem.readInt(u32, req.raw[16..20], .little);
                const reader: pipe_mod.PipeEnd = if (reader_raw == 1) .client else .server;
                const inst = self.pipe_instances.get(pipe_id) orelse
                    return wire.makeErrorReply(ntstatus.STATUS_INVALID_HANDLE);
                const cap: usize = @min(@as(usize, req.header.reply_size), 64 * 1024);
                if (cap == 0) return wire.makeErrorReply(ntstatus.STATUS_BUFFER_TOO_SMALL);

                const tmp = self.allocator.alloc(u8, cap) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                defer self.allocator.free(tmp);

                const res = inst.read(reader, tmp) catch |err| {
                    return wire.makeErrorReply(switch (err) {
                        error.BufferEmpty => ntstatus.STATUS_NO_MORE_ENTRIES,
                        else => ntstatus.STATUS_UNSUCCESSFUL,
                    });
                };
                reply_vararg.appendSlice(self.allocator, tmp[0..res.bytes_read]) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                rep.header.reply_size = @intCast(res.bytes_read);
                std.mem.writeInt(u32, rep.raw[8..12], @intCast(res.bytes_read), .little);
                std.mem.writeInt(u32, rep.raw[12..16], @intFromBool(res.more_data), .little);
                return rep;
            },

            // ---- Wave 11: IOCP subsystem (24..26) ----
            .create_iocp => {
                const max_conc = std.mem.readInt(u32, req.raw[12..16], .little);
                const port = self.allocator.create(iocp.IoCompletionPort) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                port.* = iocp.IoCompletionPort.init(self.allocator, max_conc);
                const iocp_id = self.allocObjId();
                self.iocps.put(self.allocator, iocp_id, port) catch {
                    port.deinit();
                    self.allocator.destroy(port);
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                };
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], iocp_id, .little);
                return rep;
            },
            .post_iocp => {
                const iocp_id = std.mem.readInt(u32, req.raw[12..16], .little);
                const key = std.mem.readInt(u64, req.raw[16..24], .little);
                const bytes = std.mem.readInt(u64, req.raw[24..32], .little);
                const overlapped = std.mem.readInt(u64, req.raw[32..40], .little);
                const status = std.mem.readInt(u32, req.raw[40..44], .little);
                const port = self.iocps.get(iocp_id) orelse
                    return wire.makeErrorReply(ntstatus.STATUS_INVALID_HANDLE);
                port.postStatus(@truncate(key), @truncate(overlapped), status, @truncate(bytes)) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                return rep;
            },
            .dequeue_iocp => {
                const iocp_id = std.mem.readInt(u32, req.raw[12..16], .little);
                const enforce = std.mem.readInt(u32, req.raw[16..20], .little) != 0;
                const port = self.iocps.get(iocp_id) orelse
                    return wire.makeErrorReply(ntstatus.STATUS_INVALID_HANDLE);
                const pkt = port.dequeue(enforce) orelse
                    return wire.makeErrorReply(ntstatus.STATUS_TIMEOUT);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u64, rep.raw[8..16], pkt.key, .little);
                std.mem.writeInt(u64, rep.raw[16..24], pkt.information, .little);
                std.mem.writeInt(u64, rep.raw[24..32], pkt.apc, .little);
                std.mem.writeInt(u32, rep.raw[32..36], pkt.status, .little);
                return rep;
            },

            // ---- Wave 11: Section / File Mapping subsystem (27..28) ----
            .create_mapping => {
                const max_size = std.mem.readInt(u64, req.raw[12..20], .little);
                const raw_prot = std.mem.readInt(u32, req.raw[20..24], .little);
                const raw_attr = std.mem.readInt(u32, req.raw[24..28], .little);
                const protect = if (raw_prot == 0) mapping.PAGE_READWRITE else raw_prot;
                const attrs = if (raw_attr == 0) mapping.SEC_COMMIT else raw_attr;

                const map_id = self.allocObjId();
                const sec = self.allocator.create(mapping.SectionMapping) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                sec.* = mapping.SectionMapping.init(self.allocator, map_id, max_size, protect, attrs, -1) catch {
                    self.allocator.destroy(sec);
                    return wire.makeErrorReply(ntstatus.STATUS_INVALID_PARAMETER);
                };
                self.mappings.put(self.allocator, map_id, sec) catch {
                    sec.deinit();
                    self.allocator.destroy(sec);
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                };
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], map_id, .little);
                std.mem.writeInt(u64, rep.raw[16..24], sec.max_size, .little);
                return rep;
            },
            .query_mapping => {
                const map_id = std.mem.readInt(u32, req.raw[12..16], .little);
                const sec = self.mappings.get(map_id) orelse
                    return wire.makeErrorReply(ntstatus.STATUS_INVALID_HANDLE);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u64, rep.raw[8..16], sec.max_size, .little);
                std.mem.writeInt(u64, rep.raw[16..24], sec.committed_size, .little);
                std.mem.writeInt(u32, rep.raw[24..28], sec.protect, .little);
                std.mem.writeInt(u32, rep.raw[28..32], sec.attributes, .little);
                std.mem.writeInt(u32, rep.raw[32..36], @intFromEnum(sec.backing), .little);
                std.mem.writeInt(u32, rep.raw[36..40], @intCast(sec.views.items.len), .little);
                return rep;
            },

            // ---- Wave 11: Job Object subsystem (29..31) ----
            .create_job => {
                const limit_flags = std.mem.readInt(u32, req.raw[12..16], .little);
                const active_limit = std.mem.readInt(u32, req.raw[16..20], .little);
                const jb = self.allocator.create(job.JobObject) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                jb.* = job.JobObject.init(self.allocator);
                if (limit_flags != 0) {
                    jb.setLimits(.{
                        .flags = limit_flags,
                        .active_process_limit = active_limit,
                    });
                }
                const job_id = self.allocObjId();
                self.jobs.put(self.allocator, job_id, jb) catch {
                    jb.deinit();
                    self.allocator.destroy(jb);
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                };
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], job_id, .little);
                return rep;
            },
            .assign_job => {
                const job_id = std.mem.readInt(u32, req.raw[12..16], .little);
                const pid = std.mem.readInt(u32, req.raw[16..20], .little);
                const jb = self.jobs.get(job_id) orelse
                    return wire.makeErrorReply(ntstatus.STATUS_INVALID_HANDLE);
                jb.assignProcess(pid) catch |err| {
                    return wire.makeErrorReply(switch (err) {
                        error.OutOfMemory => ntstatus.STATUS_NO_MEMORY,
                        else => ntstatus.STATUS_ACCESS_DENIED,
                    });
                };
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], jb.active_processes, .little);
                return rep;
            },
            .query_job => {
                const job_id = std.mem.readInt(u32, req.raw[12..16], .little);
                const jb = self.jobs.get(job_id) orelse
                    return wire.makeErrorReply(ntstatus.STATUS_INVALID_HANDLE);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], jb.active_processes, .little);
                std.mem.writeInt(u32, rep.raw[12..16], jb.total_processes_ever, .little);
                std.mem.writeInt(u32, rep.raw[16..20], @intFromBool(jb.terminated), .little);
                std.mem.writeInt(u32, rep.raw[20..24], jb.limits.flags, .little);
                std.mem.writeInt(u64, rep.raw[24..32], jb.peak_job_memory, .little);
                return rep;
            },

            // ---- Wave 11: Security Token subsystem (32..33) ----
            .create_token => {
                const pid = std.mem.readInt(u32, req.raw[12..16], .little);
                const user_only = std.mem.readInt(u32, req.raw[16..20], .little) != 0;
                const tok = self.allocator.create(token.Token) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                tok.* = (if (user_only)
                    token.Token.createDefaultUser(self.allocator)
                else
                    token.Token.createDefaultAdmin(self.allocator)) catch {
                    self.allocator.destroy(tok);
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                };
                if (pid != 0) tok.token_id.low_part +%= pid;
                const tok_id = self.allocObjId();
                self.tokens.put(self.allocator, tok_id, tok) catch {
                    tok.deinit();
                    self.allocator.destroy(tok);
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                };
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], tok_id, .little);
                std.mem.writeInt(u32, rep.raw[12..16], @intFromBool(tok.isAdministrator()), .little);
                return rep;
            },
            .check_privilege => {
                const tok_id = std.mem.readInt(u32, req.raw[12..16], .little);
                const low = std.mem.readInt(u32, req.raw[16..20], .little);
                const high = std.mem.readInt(i32, req.raw[20..24], .little);
                const tok = self.tokens.get(tok_id) orelse
                    return wire.makeErrorReply(ntstatus.STATUS_INVALID_HANDLE);
                const has_priv = tok.hasPrivilege(.{ .low_part = low, .high_part = high });
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], @intFromBool(has_priv), .little);
                return rep;
            },

            // ---- Wave 11: WindowStation & Clipboard subsystem (34..36) ----
            .open_winstation => {
                const ws_name = if (req_vararg.len > 0) req_vararg else "WinSta0";
                const name16 = object.utf8ToUtf16Alloc(self.allocator, ws_name) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                defer self.allocator.free(name16);

                for (self.winstations.items, 0..) |ws, idx| {
                    if (object.utf16Eql(ws.name, name16, true)) {
                        rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                        std.mem.writeInt(u32, rep.raw[8..12], @intCast(idx + 1), .little);
                        std.mem.writeInt(u32, rep.raw[12..16], ws.clipboard_seq_num, .little);
                        return rep;
                    }
                }
                const ws = self.allocator.create(winstation.WindowStation) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                ws.* = winstation.WindowStation.init(self.allocator, name16) catch {
                    self.allocator.destroy(ws);
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                };
                self.winstations.append(self.allocator, ws) catch {
                    ws.deinit();
                    self.allocator.destroy(ws);
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                };
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], @intCast(self.winstations.items.len), .little);
                std.mem.writeInt(u32, rep.raw[12..16], ws.clipboard_seq_num, .little);
                return rep;
            },
            .set_clipboard => {
                const fmt = std.mem.readInt(u32, req.raw[12..16], .little);
                const dup = self.allocator.dupe(u8, req_vararg) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                if (self.clipboard_data.fetchPut(self.allocator, fmt, dup) catch {
                    self.allocator.free(dup);
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                }) |old_kv| {
                    self.allocator.free(old_kv.value);
                }
                var seq: u32 = 1;
                if (self.winstations.items.len > 0) {
                    self.winstations.items[0].clipboard_seq_num +%= 1;
                    seq = self.winstations.items[0].clipboard_seq_num;
                }
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], seq, .little);
                return rep;
            },
            .get_clipboard => {
                const fmt = std.mem.readInt(u32, req.raw[12..16], .little);
                const data = self.clipboard_data.get(fmt) orelse
                    return wire.makeErrorReply(ntstatus.STATUS_OBJECT_NAME_NOT_FOUND);
                if (data.len > req.header.reply_size) {
                    rep.header.@"error" = ntstatus.STATUS_BUFFER_TOO_SMALL;
                    std.mem.writeInt(u32, rep.raw[8..12], @intCast(data.len), .little);
                    return rep;
                }
                reply_vararg.appendSlice(self.allocator, data) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                rep.header.reply_size = @intCast(data.len);
                std.mem.writeInt(u32, rep.raw[8..12], @intCast(data.len), .little);
                return rep;
            },

            // ---- Wave 11: Byte-Range File Lock subsystem (37..38) ----
            .lock_file => {
                const file_id = std.mem.readInt(u64, req.raw[12..20], .little);
                const offset = std.mem.readInt(u64, req.raw[20..28], .little);
                const length = std.mem.readInt(u64, req.raw[28..36], .little);
                const exclusive = std.mem.readInt(u32, req.raw[36..40], .little) != 0;
                const raw_pid = std.mem.readInt(u32, req.raw[40..44], .little);
                const raw_handle = std.mem.readInt(u32, req.raw[44..48], .little);
                const owner_pid = if (raw_pid == 0) @as(u32, 1) else raw_pid;
                const owner_handle = if (raw_handle == 0) @as(u32, 4) else raw_handle;
                self.locks.lockRange(file_id, owner_pid, owner_handle, offset, length, exclusive) catch |err| {
                    return wire.makeErrorReply(switch (err) {
                        error.LockConflict => STATUS_FILE_LOCK_CONFLICT,
                        error.OutOfMemory => ntstatus.STATUS_NO_MEMORY,
                        else => ntstatus.STATUS_UNSUCCESSFUL,
                    });
                };
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                return rep;
            },
            .unlock_file => {
                const file_id = std.mem.readInt(u64, req.raw[12..20], .little);
                const offset = std.mem.readInt(u64, req.raw[20..28], .little);
                const length = std.mem.readInt(u64, req.raw[28..36], .little);
                const raw_pid = std.mem.readInt(u32, req.raw[36..40], .little);
                const raw_handle = std.mem.readInt(u32, req.raw[40..44], .little);
                const owner_pid = if (raw_pid == 0) @as(u32, 1) else raw_pid;
                const owner_handle = if (raw_handle == 0) @as(u32, 4) else raw_handle;
                self.locks.unlockRange(file_id, owner_pid, owner_handle, offset, length) catch |err| {
                    return wire.makeErrorReply(switch (err) {
                        error.RangeNotLocked => STATUS_RANGE_NOT_LOCKED,
                        error.OutOfMemory => ntstatus.STATUS_NO_MEMORY,
                        else => ntstatus.STATUS_UNSUCCESSFUL,
                    });
                };
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                return rep;
            },

            // ---- Wave 11: Mailslot subsystem (39..41) ----
            .create_mailslot => {
                if (req_vararg.len == 0) return wire.makeErrorReply(ntstatus.STATUS_INVALID_PARAMETER);
                const max_msg_size = std.mem.readInt(u32, req.raw[12..16], .little);
                const read_timeout = std.mem.readInt(i64, req.raw[16..24], .little);
                const name16 = object.utf8ToUtf16Alloc(self.allocator, req_vararg) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                defer self.allocator.free(name16);

                const ms = self.mailslots.create(name16, max_msg_size, read_timeout) catch |err| {
                    return wire.makeErrorReply(switch (err) {
                        error.MailslotExists => ntstatus.STATUS_OBJECT_NAME_COLLISION,
                        error.OutOfMemory => ntstatus.STATUS_NO_MEMORY,
                        else => ntstatus.STATUS_INVALID_PARAMETER,
                    });
                };
                const slot_id = self.allocObjId();
                self.mailslot_handles.put(self.allocator, slot_id, ms) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], slot_id, .little);
                return rep;
            },
            .mailslot_write => {
                const slot_id = std.mem.readInt(u32, req.raw[12..16], .little);
                const ms = self.mailslot_handles.get(slot_id) orelse
                    return wire.makeErrorReply(ntstatus.STATUS_INVALID_HANDLE);
                ms.writeMessage(req_vararg) catch |err| {
                    return wire.makeErrorReply(switch (err) {
                        error.MessageTooLarge => ntstatus.STATUS_BUFFER_OVERFLOW,
                        error.OutOfMemory => ntstatus.STATUS_NO_MEMORY,
                        else => ntstatus.STATUS_UNSUCCESSFUL,
                    });
                };
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], @intCast(req_vararg.len), .little);
                return rep;
            },
            .mailslot_read => {
                const slot_id = std.mem.readInt(u32, req.raw[12..16], .little);
                const ms = self.mailslot_handles.get(slot_id) orelse
                    return wire.makeErrorReply(ntstatus.STATUS_INVALID_HANDLE);
                const peeked = ms.peekMessage() orelse
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MORE_ENTRIES);
                if (peeked.len > req.header.reply_size) {
                    rep.header.@"error" = ntstatus.STATUS_BUFFER_TOO_SMALL;
                    std.mem.writeInt(u32, rep.raw[8..12], @intCast(peeked.len), .little);
                    return rep;
                }
                const tmp = self.allocator.alloc(u8, peeked.len) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                defer self.allocator.free(tmp);
                const n = ms.readMessage(tmp) catch
                    return wire.makeErrorReply(ntstatus.STATUS_UNSUCCESSFUL);
                reply_vararg.appendSlice(self.allocator, tmp[0..n]) catch
                    return wire.makeErrorReply(ntstatus.STATUS_NO_MEMORY);
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                rep.header.reply_size = @intCast(n);
                std.mem.writeInt(u32, rep.raw[8..12], @intCast(n), .little);
                return rep;
            },

            // ---- Wave 11: Kernel Telemetry / Stats (42) ----
            .get_kernel_stats => {
                rep.header.@"error" = ntstatus.STATUS_SUCCESS;
                std.mem.writeInt(u32, rep.raw[8..12], @intCast(self.proc_table.processCount()), .little);
                std.mem.writeInt(u32, rep.raw[12..16], @intCast(self.atoms.activeStringAtomCount()), .little);
                std.mem.writeInt(u32, rep.raw[16..20], @intCast(self.pipe_instances.count()), .little);
                std.mem.writeInt(u32, rep.raw[20..24], @intCast(self.iocps.count()), .little);
                std.mem.writeInt(u32, rep.raw[24..28], @intCast(self.mappings.count()), .little);
                std.mem.writeInt(u32, rep.raw[28..32], @intCast(self.jobs.count()), .little);
                std.mem.writeInt(u32, rep.raw[32..36], @intCast(self.tokens.count()), .little);
                std.mem.writeInt(u32, rep.raw[36..40], @intCast(self.locks.count()), .little);
                std.mem.writeInt(u32, rep.raw[40..44], @intCast(self.mailslots.slots.items.len), .little);
                std.mem.writeInt(u32, rep.raw[44..48], self.activeHandleCount(), .little);
                std.mem.writeInt(u32, rep.raw[48..52], @intCast(self.winstations.items.len), .little);
                std.mem.writeInt(u64, rep.raw[56..64], self.requests_served, .little);
                return rep;
            },

            else => return wire.makeErrorReply(ntstatus.STATUS_NOT_IMPLEMENTED),
        }
    }
};

test "ServerKernel binary RPC dispatch for ping, init_first_thread, events, and registry" {
    const allocator = std.testing.allocator;
    var kernel = try ServerKernel.init(allocator);
    defer kernel.deinit();

    var vararg_out: std.ArrayList(u8) = .empty;
    defer vararg_out.deinit(allocator);

    // 1. Ping
    var req = wire.GenericRequest{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.ping);
    const ping_rep = kernel.dispatch(&req, "", &vararg_out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, ping_rep.header.@"error");
    try std.testing.expectEqual(@as(u32, 0x564F444B), std.mem.readInt(u32, ping_rep.raw[8..12], .little));

    // 2. Create Event + Set + Close
    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.create_event);
    std.mem.writeInt(u32, req.raw[12..16], 1, .little); // manual_reset
    std.mem.writeInt(u32, req.raw[16..20], 0, .little); // unsignaled
    const ev_rep = kernel.dispatch(&req, "VodkaTestEvent", &vararg_out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, ev_rep.header.@"error");
    const h = std.mem.readInt(u32, ev_rep.raw[8..12], .little);
    try std.testing.expectEqual(@as(u32, 0x0004), h);

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.event_op);
    std.mem.writeInt(u32, req.raw[12..16], h, .little);
    std.mem.writeInt(u32, req.raw[16..20], @intFromEnum(EventOpKind.set), .little);
    const set_rep = kernel.dispatch(&req, "", &vararg_out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, set_rep.header.@"error");
    try std.testing.expectEqual(@as(u32, 0), std.mem.readInt(u32, set_rep.raw[8..12], .little));

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.close_handle);
    std.mem.writeInt(u32, req.raw[12..16], h, .little);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, kernel.dispatch(&req, "", &vararg_out).header.@"error");

    // 3. Registry Set + Get via binary RPC
    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.reg_set_value);
    const set_payload = "Machine\\Software\\Vodka\x00Mode\x00NativeZig";
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, kernel.dispatch(&req, set_payload, &vararg_out).header.@"error");

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.reg_get_value);
    req.header.reply_size = 64;
    const get_rep = kernel.dispatch(&req, "Machine\\Software\\Vodka\x00Mode", &vararg_out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, get_rep.header.@"error");
    try std.testing.expectEqualStrings("NativeZig", vararg_out.items);
}

test "ServerKernel Wave 11 live RPC dispatch across all 10 NT kernel subsystems" {
    const allocator = std.testing.allocator;
    var kernel = try ServerKernel.init(allocator);
    defer kernel.deinit();

    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    // 1. Process: create -> query -> terminate -> query terminated
    var req = wire.GenericRequest{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.create_process);
    const cp_rep = kernel.dispatch(&req, "C:\\vodka\\app.exe", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, cp_rep.header.@"error");
    const pid = std.mem.readInt(u32, cp_rep.raw[8..12], .little);
    try std.testing.expect(pid >= 4);

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.query_process);
    req.header.reply_size = 128;
    std.mem.writeInt(u32, req.raw[12..16], pid, .little);
    const qp_rep = kernel.dispatch(&req, "", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, qp_rep.header.@"error");
    try std.testing.expectEqual(@as(u32, @intFromEnum(process.ProcessState.running)), std.mem.readInt(u32, qp_rep.raw[16..20], .little));
    try std.testing.expectEqualStrings("C:\\vodka\\app.exe", out.items);

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.terminate_process);
    std.mem.writeInt(u32, req.raw[12..16], pid, .little);
    std.mem.writeInt(u32, req.raw[16..20], 77, .little);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, kernel.dispatch(&req, "", &out).header.@"error");

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.query_process);
    std.mem.writeInt(u32, req.raw[12..16], pid, .little);
    const qp2_rep = kernel.dispatch(&req, "", &out);
    try std.testing.expectEqual(@as(u32, 77), std.mem.readInt(u32, qp2_rep.raw[20..24], .little));

    // 2. Atom: add -> find (case-insensitive) -> get_name -> delete -> verify gone
    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.add_atom);
    const aa_rep = kernel.dispatch(&req, "VodkaKernelAtom", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, aa_rep.header.@"error");
    const atom_id = std.mem.readInt(u32, aa_rep.raw[8..12], .little);
    try std.testing.expect(atom_id >= atom.MIN_STRING_ATOM);

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.find_atom);
    const fa_rep = kernel.dispatch(&req, "vodkakernelatom", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, fa_rep.header.@"error");
    try std.testing.expectEqual(atom_id, std.mem.readInt(u32, fa_rep.raw[8..12], .little));

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.get_atom_name);
    req.header.reply_size = 64;
    std.mem.writeInt(u32, req.raw[12..16], atom_id, .little);
    const gn_rep = kernel.dispatch(&req, "", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, gn_rep.header.@"error");
    try std.testing.expectEqualStrings("VodkaKernelAtom", out.items);

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.delete_atom);
    std.mem.writeInt(u32, req.raw[12..16], atom_id, .little);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, kernel.dispatch(&req, "", &out).header.@"error");

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.find_atom);
    try std.testing.expectEqual(ntstatus.STATUS_OBJECT_NAME_NOT_FOUND, kernel.dispatch(&req, "VodkaKernelAtom", &out).header.@"error");

    // 3. Named Pipe: create -> write -> read
    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.create_pipe);
    std.mem.writeInt(u32, req.raw[12..16], 1024, .little);
    const pipe_rep = kernel.dispatch(&req, "\\\\.\\pipe\\vodka_test", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, pipe_rep.header.@"error");
    const pipe_id = std.mem.readInt(u32, pipe_rep.raw[8..12], .little);

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.pipe_write);
    std.mem.writeInt(u32, req.raw[12..16], pipe_id, .little);
    const pw_rep = kernel.dispatch(&req, "PipePayload123", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, pw_rep.header.@"error");
    try std.testing.expectEqual(@as(u32, 14), std.mem.readInt(u32, pw_rep.raw[8..12], .little));

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.pipe_read);
    req.header.reply_size = 64;
    std.mem.writeInt(u32, req.raw[12..16], pipe_id, .little);
    const pr_rep = kernel.dispatch(&req, "", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, pr_rep.header.@"error");
    try std.testing.expectEqualStrings("PipePayload123", out.items);

    // 4. IOCP: create -> post -> dequeue -> timeout on empty
    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.create_iocp);
    std.mem.writeInt(u32, req.raw[12..16], 4, .little);
    const iocp_rep = kernel.dispatch(&req, "", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, iocp_rep.header.@"error");
    const iocp_id = std.mem.readInt(u32, iocp_rep.raw[8..12], .little);

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.post_iocp);
    std.mem.writeInt(u32, req.raw[12..16], iocp_id, .little);
    std.mem.writeInt(u64, req.raw[16..24], 0xCAFE, .little);
    std.mem.writeInt(u64, req.raw[24..32], 1337, .little);
    std.mem.writeInt(u64, req.raw[32..40], 0x1234, .little);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, kernel.dispatch(&req, "", &out).header.@"error");

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.dequeue_iocp);
    std.mem.writeInt(u32, req.raw[12..16], iocp_id, .little);
    const dq_rep = kernel.dispatch(&req, "", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, dq_rep.header.@"error");
    try std.testing.expectEqual(@as(u64, 0xCAFE), std.mem.readInt(u64, dq_rep.raw[8..16], .little));
    try std.testing.expectEqual(@as(u64, 1337), std.mem.readInt(u64, dq_rep.raw[16..24], .little));
    try std.testing.expectEqual(@as(u64, 0x1234), std.mem.readInt(u64, dq_rep.raw[24..32], .little));
    try std.testing.expectEqual(ntstatus.STATUS_TIMEOUT, kernel.dispatch(&req, "", &out).header.@"error");

    // 5. Section Mapping: create -> query
    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.create_mapping);
    std.mem.writeInt(u64, req.raw[12..20], 8192, .little);
    std.mem.writeInt(u32, req.raw[20..24], mapping.PAGE_READWRITE, .little);
    const map_rep = kernel.dispatch(&req, "VodkaSharedMem", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, map_rep.header.@"error");
    const map_id = std.mem.readInt(u32, map_rep.raw[8..12], .little);

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.query_mapping);
    std.mem.writeInt(u32, req.raw[12..16], map_id, .little);
    const qm_rep = kernel.dispatch(&req, "", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, qm_rep.header.@"error");
    try std.testing.expectEqual(@as(u64, 8192), std.mem.readInt(u64, qm_rep.raw[8..16], .little));

    // 6. Job Object: create -> assign -> query
    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.create_job);
    const job_rep = kernel.dispatch(&req, "VodkaJobObj", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, job_rep.header.@"error");
    const job_id = std.mem.readInt(u32, job_rep.raw[8..12], .little);

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.assign_job);
    std.mem.writeInt(u32, req.raw[12..16], job_id, .little);
    std.mem.writeInt(u32, req.raw[16..20], pid, .little);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, kernel.dispatch(&req, "", &out).header.@"error");

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.query_job);
    std.mem.writeInt(u32, req.raw[12..16], job_id, .little);
    const qj_rep = kernel.dispatch(&req, "", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, qj_rep.header.@"error");
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, qj_rep.raw[8..12], .little));

    // 7. Security Token: create -> check_privilege (enabled vs disabled)
    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.create_token);
    std.mem.writeInt(u32, req.raw[12..16], pid, .little);
    const tok_rep = kernel.dispatch(&req, "", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, tok_rep.header.@"error");
    const tok_id = std.mem.readInt(u32, tok_rep.raw[8..12], .little);

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.check_privilege);
    std.mem.writeInt(u32, req.raw[12..16], tok_id, .little);
    std.mem.writeInt(u32, req.raw[16..20], token.SE_CHANGE_NOTIFY_PRIVILEGE.low_part, .little);
    const cp_ok = kernel.dispatch(&req, "", &out);
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, cp_ok.raw[8..12], .little));

    std.mem.writeInt(u32, req.raw[16..20], token.SE_DEBUG_PRIVILEGE.low_part, .little);
    const cp_no = kernel.dispatch(&req, "", &out);
    try std.testing.expectEqual(@as(u32, 0), std.mem.readInt(u32, cp_no.raw[8..12], .little));

    // 8. WindowStation & Clipboard: open -> set -> get
    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.open_winstation);
    const ws_rep = kernel.dispatch(&req, "WinSta0", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, ws_rep.header.@"error");
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, ws_rep.raw[8..12], .little));

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.set_clipboard);
    std.mem.writeInt(u32, req.raw[12..16], 1, .little); // CF_TEXT
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, kernel.dispatch(&req, "VodkaClipData", &out).header.@"error");

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.get_clipboard);
    req.header.reply_size = 64;
    std.mem.writeInt(u32, req.raw[12..16], 1, .little);
    const gc_rep = kernel.dispatch(&req, "", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, gc_rep.header.@"error");
    try std.testing.expectEqualStrings("VodkaClipData", out.items);

    // 9. Byte-Range File Lock: lock -> conflict -> unlock
    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.lock_file);
    std.mem.writeInt(u64, req.raw[12..20], 99, .little);
    std.mem.writeInt(u64, req.raw[20..28], 100, .little);
    std.mem.writeInt(u64, req.raw[28..36], 50, .little);
    std.mem.writeInt(u32, req.raw[36..40], 1, .little);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, kernel.dispatch(&req, "", &out).header.@"error");
    try std.testing.expectEqual(STATUS_FILE_LOCK_CONFLICT, kernel.dispatch(&req, "", &out).header.@"error");

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.unlock_file);
    std.mem.writeInt(u64, req.raw[12..20], 99, .little);
    std.mem.writeInt(u64, req.raw[20..28], 100, .little);
    std.mem.writeInt(u64, req.raw[28..36], 50, .little);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, kernel.dispatch(&req, "", &out).header.@"error");

    // 10. Mailslot: create -> write -> read
    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.create_mailslot);
    std.mem.writeInt(u32, req.raw[12..16], 256, .little);
    const ms_rep = kernel.dispatch(&req, "\\\\.\\mailslot\\vodka_rpc", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, ms_rep.header.@"error");
    const slot_id = std.mem.readInt(u32, ms_rep.raw[8..12], .little);

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.mailslot_write);
    std.mem.writeInt(u32, req.raw[12..16], slot_id, .little);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, kernel.dispatch(&req, "SlotDatagram", &out).header.@"error");

    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.mailslot_read);
    req.header.reply_size = 64;
    std.mem.writeInt(u32, req.raw[12..16], slot_id, .little);
    const mr_rep = kernel.dispatch(&req, "", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, mr_rep.header.@"error");
    try std.testing.expectEqualStrings("SlotDatagram", out.items);

    // 11. Kernel Stats telemetry
    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(RpcOpcode.get_kernel_stats);
    const st_rep = kernel.dispatch(&req, "", &out);
    try std.testing.expectEqual(ntstatus.STATUS_SUCCESS, st_rep.header.@"error");
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, st_rep.raw[8..12], .little)); // processes
    try std.testing.expectEqual(@as(u32, 0), std.mem.readInt(u32, st_rep.raw[12..16], .little)); // atoms (deleted)
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, st_rep.raw[16..20], .little)); // pipes
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, st_rep.raw[20..24], .little)); // iocps
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, st_rep.raw[24..28], .little)); // mappings
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, st_rep.raw[28..32], .little)); // jobs
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, st_rep.raw[32..36], .little)); // tokens
    try std.testing.expectEqual(@as(u32, 0), std.mem.readInt(u32, st_rep.raw[36..40], .little)); // locks (unlocked)
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, st_rep.raw[40..44], .little)); // mailslots
    try std.testing.expect(std.mem.readInt(u64, st_rep.raw[56..64], .little) >= 20);
}
