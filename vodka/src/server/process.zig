// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka NT Process & Thread table: PID/TID allocation (multiples of 4),
// parent/child hierarchy, startup info, thread suspension, priority,
// CPU affinity masks, thread enumeration, and process termination.

const std = @import("std");
const ntstatus = @import("ntstatus.zig");
const handle_mod = @import("handle.zig");

pub const ProcessId = u32;
pub const ThreadId = u32;

pub const STILL_ACTIVE: u32 = 259; // STATUS_PENDING

pub const PriorityClass = enum(u8) {
    idle = 1,
    normal = 2,
    high = 3,
    realtime = 4,
    below_normal = 5,
    above_normal = 6,
};

pub const ThreadState = enum(u8) {
    initialized = 0,
    running = 1,
    suspended = 2,
    terminated = 3,
};

pub const ProcessState = enum(u8) {
    running = 0,
    terminating = 1,
    terminated = 2,
};

pub const StartupInfo = struct {
    allocator: std.mem.Allocator,
    image_path: []u8,
    command_line: []u8,
    working_dir: []u8,
    desktop_name: []u8,
    stdin_handle: handle_mod.Handle = 0,
    stdout_handle: handle_mod.Handle = 0,
    stderr_handle: handle_mod.Handle = 0,
    show_window: u16 = 1, // SW_SHOWNORMAL
    flags: u32 = 0,

    pub fn init(
        allocator: std.mem.Allocator,
        image_path: []const u8,
        command_line: []const u8,
        working_dir: []const u8,
        desktop_name: []const u8,
    ) !StartupInfo {
        const img = try allocator.dupe(u8, image_path);
        errdefer allocator.free(img);
        const cmd = try allocator.dupe(u8, command_line);
        errdefer allocator.free(cmd);
        const cwd = try allocator.dupe(u8, working_dir);
        errdefer allocator.free(cwd);
        const desk = try allocator.dupe(u8, desktop_name);
        return .{
            .allocator = allocator,
            .image_path = img,
            .command_line = cmd,
            .working_dir = cwd,
            .desktop_name = desk,
        };
    }

    pub fn deinit(self: *StartupInfo) void {
        self.allocator.free(self.image_path);
        self.allocator.free(self.command_line);
        self.allocator.free(self.working_dir);
        self.allocator.free(self.desktop_name);
    }
};

pub const Thread = struct {
    tid: ThreadId,
    pid: ProcessId,
    state: ThreadState = .running,
    exit_code: u32 = STILL_ACTIVE,
    suspend_count: u32 = 0,
    priority: i8 = 0, // -15..+15 NT thread relative priority
    base_priority: i8 = 8,
    affinity_mask: usize = std.math.maxInt(usize),
    teb_address: u64 = 0,
    start_address: u64 = 0,
    create_time: i64 = 0,
    exit_time: i64 = 0,
    unix_tid: i32 = 0,

    pub const MAX_SUSPEND_COUNT: u32 = 127;

    pub fn suspendThread(self: *Thread) !u32 {
        if (self.state == .terminated) return error.ThreadTerminated;
        if (self.suspend_count >= MAX_SUSPEND_COUNT) return error.SuspendCountExceeded;
        const prev = self.suspend_count;
        self.suspend_count += 1;
        self.state = .suspended;
        return prev;
    }

    pub fn resumeThread(self: *Thread) !u32 {
        if (self.state == .terminated) return error.ThreadTerminated;
        const prev = self.suspend_count;
        if (self.suspend_count > 0) {
            self.suspend_count -= 1;
            if (self.suspend_count == 0) {
                self.state = .running;
            }
        }
        return prev;
    }

    pub fn setPriority(self: *Thread, prio: i8) !void {
        if (prio < -15 or prio > 15) return error.InvalidPriority;
        self.priority = prio;
    }

    pub fn setAffinity(self: *Thread, mask: usize, process_affinity: usize) !usize {
        if (mask == 0 or (mask & ~process_affinity) != 0) return error.InvalidAffinity;
        const prev = self.affinity_mask;
        self.affinity_mask = mask;
        return prev;
    }

    pub fn terminate(self: *Thread, exit_code: u32) void {
        if (self.state == .terminated) return;
        self.exit_code = exit_code;
        self.state = .terminated;
        self.suspend_count = 0;
        self.exit_time = ntstatus.currentNtTime();
    }
};

pub const Process = struct {
    allocator: std.mem.Allocator,
    pid: ProcessId,
    parent_pid: ProcessId = 0,
    session_id: u32 = 1,
    state: ProcessState = .running,
    exit_code: u32 = STILL_ACTIVE,
    priority_class: PriorityClass = .normal,
    affinity_mask: usize = std.math.maxInt(usize),
    peb_address: u64 = 0,
    create_time: i64 = 0,
    exit_time: i64 = 0,
    unix_pid: i32 = 0,
    is_wow64: bool = false,
    startup_info: StartupInfo,
    handles: handle_mod.HandleTable,
    thread_ids: std.ArrayList(ThreadId) = .empty,
    child_pids: std.ArrayList(ProcessId) = .empty,

    pub fn init(
        allocator: std.mem.Allocator,
        pid: ProcessId,
        parent_pid: ProcessId,
        startup_info: StartupInfo,
    ) Process {
        return .{
            .allocator = allocator,
            .pid = pid,
            .parent_pid = parent_pid,
            .create_time = ntstatus.currentNtTime(),
            .startup_info = startup_info,
            .handles = handle_mod.HandleTable.init(allocator),
        };
    }

    pub fn deinit(self: *Process) void {
        self.startup_info.deinit();
        self.handles.deinit();
        self.thread_ids.deinit(self.allocator);
        self.child_pids.deinit(self.allocator);
    }

    pub fn setAffinity(self: *Process, mask: usize, system_affinity: usize) !usize {
        if (mask == 0 or (mask & ~system_affinity) != 0) return error.InvalidAffinity;
        const prev = self.affinity_mask;
        self.affinity_mask = mask;
        return prev;
    }

    pub fn activeThreadCount(self: *const Process, table: *const ProcessTable) usize {
        var count: usize = 0;
        for (self.thread_ids.items) |tid| {
            if (table.getThread(tid)) |t| {
                if (t.state != .terminated) count += 1;
            }
        }
        return count;
    }
};

pub const ThreadIterator = struct {
    table: *const ProcessTable,
    tids: []const ThreadId,
    index: usize = 0,

    pub fn next(self: *ThreadIterator) ?*Thread {
        while (self.index < self.tids.len) {
            const tid = self.tids[self.index];
            self.index += 1;
            if (self.table.getThread(tid)) |t| return t;
        }
        return null;
    }
};

/// Global NT Process & Thread table with monotonic multiple-of-4 ID allocator.
pub const ProcessTable = struct {
    allocator: std.mem.Allocator,
    next_id: u32 = 4, // NT PIDs & TIDs share a unified ID space, multiples of 4
    system_affinity_mask: usize = 0xFFFF,
    processes: std.AutoHashMapUnmanaged(ProcessId, *Process) = .empty,
    threads: std.AutoHashMapUnmanaged(ThreadId, *Thread) = .empty,

    pub fn init(allocator: std.mem.Allocator) ProcessTable {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *ProcessTable) void {
        var pit = self.processes.valueIterator();
        while (pit.next()) |p| {
            p.*.deinit();
            self.allocator.destroy(p.*);
        }
        self.processes.deinit(self.allocator);

        var tit = self.threads.valueIterator();
        while (tit.next()) |t| {
            self.allocator.destroy(t.*);
        }
        self.threads.deinit(self.allocator);
    }

    pub fn allocId(self: *ProcessTable) u32 {
        const id = self.next_id;
        self.next_id +%= 4;
        if (self.next_id == 0) self.next_id = 4;
        return id;
    }

    pub fn createProcess(
        self: *ProcessTable,
        parent_pid: ProcessId,
        image_path: []const u8,
        command_line: []const u8,
        working_dir: []const u8,
        desktop_name: []const u8,
        inherit_handles: bool,
    ) !*Process {
        const pid = self.allocId();
        var startup = try StartupInfo.init(self.allocator, image_path, command_line, working_dir, desktop_name);
        errdefer startup.deinit();

        const proc = try self.allocator.create(Process);
        errdefer self.allocator.destroy(proc);
        proc.* = Process.init(self.allocator, pid, parent_pid, startup);
        proc.affinity_mask = self.system_affinity_mask;

        if (parent_pid != 0) {
            if (self.processes.get(parent_pid)) |parent| {
                proc.session_id = parent.session_id;
                proc.affinity_mask = parent.affinity_mask;
                if (inherit_handles) {
                    try proc.handles.copyInheritableFrom(&parent.handles);
                }
                try parent.child_pids.append(self.allocator, pid);
            }
        }

        try self.processes.put(self.allocator, pid, proc);
        return proc;
    }

    pub fn createThread(
        self: *ProcessTable,
        pid: ProcessId,
        start_address: u64,
        suspended: bool,
    ) !*Thread {
        const proc = self.processes.get(pid) orelse return error.ProcessNotFound;
        if (proc.state == .terminated) return error.ProcessTerminated;

        const tid = self.allocId();
        const thr = try self.allocator.create(Thread);
        errdefer self.allocator.destroy(thr);

        thr.* = .{
            .tid = tid,
            .pid = pid,
            .state = if (suspended) .suspended else .running,
            .suspend_count = if (suspended) 1 else 0,
            .affinity_mask = proc.affinity_mask,
            .start_address = start_address,
            .create_time = ntstatus.currentNtTime(),
        };

        try self.threads.put(self.allocator, tid, thr);
        errdefer _ = self.threads.remove(tid);
        try proc.thread_ids.append(self.allocator, tid);
        return thr;
    }

    pub fn getProcess(self: *const ProcessTable, pid: ProcessId) ?*Process {
        return self.processes.get(pid);
    }

    pub fn getThread(self: *const ProcessTable, tid: ThreadId) ?*Thread {
        return self.threads.get(tid);
    }

    pub fn iterateProcessThreads(self: *const ProcessTable, pid: ProcessId) !ThreadIterator {
        const proc = self.processes.get(pid) orelse return error.ProcessNotFound;
        return .{
            .table = self,
            .tids = proc.thread_ids.items,
        };
    }

    pub fn setProcessAffinity(self: *ProcessTable, pid: ProcessId, mask: usize) !usize {
        const proc = self.processes.get(pid) orelse return error.ProcessNotFound;
        const prev = try proc.setAffinity(mask, self.system_affinity_mask);
        // Clamp every thread's affinity mask to remain a subset of the new process affinity.
        for (proc.thread_ids.items) |tid| {
            if (self.threads.get(tid)) |t| {
                const clamped = t.affinity_mask & mask;
                t.affinity_mask = if (clamped != 0) clamped else mask;
            }
        }
        return prev;
    }

    pub fn terminateThread(self: *ProcessTable, tid: ThreadId, exit_code: u32) !void {
        const thr = self.threads.get(tid) orelse return error.ThreadNotFound;
        thr.terminate(exit_code);
        if (self.processes.get(thr.pid)) |proc| {
            if (proc.state == .running and proc.activeThreadCount(self) == 0) {
                proc.exit_code = exit_code;
                proc.state = .terminated;
                proc.exit_time = ntstatus.currentNtTime();
            }
        }
    }

    pub fn terminateProcess(self: *ProcessTable, pid: ProcessId, exit_code: u32) !void {
        const proc = self.processes.get(pid) orelse return error.ProcessNotFound;
        if (proc.state == .terminated) return;
        proc.state = .terminating;
        proc.exit_code = exit_code;

        for (proc.thread_ids.items) |tid| {
            if (self.threads.get(tid)) |t| {
                t.terminate(exit_code);
            }
        }

        proc.state = .terminated;
        proc.exit_time = ntstatus.currentNtTime();
    }

    pub fn destroyProcess(self: *ProcessTable, pid: ProcessId) bool {
        const kv = self.processes.fetchRemove(pid) orelse return false;
        const proc = kv.value;

        // Unlink from parent's child list.
        if (proc.parent_pid != 0) {
            if (self.processes.get(proc.parent_pid)) |parent| {
                for (parent.child_pids.items, 0..) |cpid, idx| {
                    if (cpid == pid) {
                        _ = parent.child_pids.swapRemove(idx);
                        break;
                    }
                }
            }
        }

        // Remove owned thread entries.
        for (proc.thread_ids.items) |tid| {
            if (self.threads.fetchRemove(tid)) |tkv| {
                self.allocator.destroy(tkv.value);
            }
        }

        proc.deinit();
        self.allocator.destroy(proc);
        return true;
    }

    pub fn processCount(self: *const ProcessTable) usize {
        return self.processes.count();
    }

    pub fn threadCount(self: *const ProcessTable) usize {
        return self.threads.count();
    }
};

test "ProcessTable lifecycle, parent/child tree, suspension, affinity, and termination" {
    const allocator = std.testing.allocator;
    var pt = ProcessTable.init(allocator);
    defer pt.deinit();
    pt.system_affinity_mask = 0xFF;

    const parent = try pt.createProcess(0, "C:\\vodka\\init.exe", "init.exe", "C:\\vodka", "Default", false);
    try std.testing.expectEqual(@as(ProcessId, 4), parent.pid);
    try std.testing.expectEqual(STILL_ACTIVE, parent.exit_code);

    const child = try pt.createProcess(parent.pid, "C:\\app\\game.exe", "game.exe -dx12", "C:\\app", "Default", true);
    try std.testing.expectEqual(@as(ProcessId, 8), child.pid);
    try std.testing.expectEqual(parent.pid, child.parent_pid);
    try std.testing.expectEqual(@as(usize, 1), parent.child_pids.items.len);
    try std.testing.expectEqual(child.pid, parent.child_pids.items[0]);

    const t1 = try pt.createThread(child.pid, 0x140001000, false);
    const t2 = try pt.createThread(child.pid, 0x140002000, true);
    try std.testing.expectEqual(@as(ThreadId, 12), t1.tid);
    try std.testing.expectEqual(@as(ThreadId, 16), t2.tid);
    try std.testing.expectEqual(ThreadState.suspended, t2.state);
    try std.testing.expectEqual(@as(u32, 1), t2.suspend_count);

    // Suspend / resume
    try std.testing.expectEqual(@as(u32, 0), try t1.suspendThread());
    try std.testing.expectEqual(@as(u32, 1), try t1.suspendThread());
    try std.testing.expectEqual(ThreadState.suspended, t1.state);
    try std.testing.expectEqual(@as(u32, 2), try t1.resumeThread());
    try std.testing.expectEqual(ThreadState.suspended, t1.state);
    try std.testing.expectEqual(@as(u32, 1), try t1.resumeThread());
    try std.testing.expectEqual(ThreadState.running, t1.state);

    // Priority and affinity
    try t1.setPriority(2);
    try std.testing.expectError(error.InvalidPriority, t1.setPriority(20));
    _ = try pt.setProcessAffinity(child.pid, 0x0F);
    try std.testing.expectEqual(@as(usize, 0x0F), t1.affinity_mask);
    try std.testing.expectError(error.InvalidAffinity, t1.setAffinity(0x80, child.affinity_mask));
    _ = try t1.setAffinity(0x03, child.affinity_mask);
    try std.testing.expectEqual(@as(usize, 0x03), t1.affinity_mask);

    // Thread iteration
    var iter = try pt.iterateProcessThreads(child.pid);
    var seen: usize = 0;
    while (iter.next()) |_| seen += 1;
    try std.testing.expectEqual(@as(usize, 2), seen);

    // Process termination cascades to all threads
    try pt.terminateProcess(child.pid, 42);
    try std.testing.expectEqual(ProcessState.terminated, child.state);
    try std.testing.expectEqual(@as(u32, 42), child.exit_code);
    try std.testing.expectEqual(ThreadState.terminated, t1.state);
    try std.testing.expectEqual(ThreadState.terminated, t2.state);

    try std.testing.expect(pt.destroyProcess(child.pid));
    try std.testing.expectEqual(@as(usize, 0), parent.child_pids.items.len);
    try std.testing.expectEqual(@as(usize, 1), pt.processCount());
    try std.testing.expectEqual(@as(usize, 0), pt.threadCount());
}
