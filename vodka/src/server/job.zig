// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka NT Job Object manager: process membership list, active-process/memory/CPU
// limit enforcement, JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE, termination, and
// I/O Completion Port notifications.
// Leave No Dwarf Behind — unless JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE fires on the drop pod.

const std = @import("std");
const iocp_mod = @import("iocp.zig");
const ntstatus = @import("ntstatus.zig");

// Win32 Job Object limit flags
pub const JOB_OBJECT_LIMIT_WORKINGSET: u32 = 0x00000001;
pub const JOB_OBJECT_LIMIT_PROCESS_TIME: u32 = 0x00000002;
pub const JOB_OBJECT_LIMIT_JOB_TIME: u32 = 0x00000004;
pub const JOB_OBJECT_LIMIT_ACTIVE_PROCESS: u32 = 0x00000008;
pub const JOB_OBJECT_LIMIT_AFFINITY: u32 = 0x00000010;
pub const JOB_OBJECT_LIMIT_PRIORITY_CLASS: u32 = 0x00000020;
pub const JOB_OBJECT_LIMIT_PROCESS_MEMORY: u32 = 0x00000100;
pub const JOB_OBJECT_LIMIT_JOB_MEMORY: u32 = 0x00000200;
pub const JOB_OBJECT_LIMIT_DIE_ON_UNHANDLED_EXCEPTION: u32 = 0x00000400;
pub const JOB_OBJECT_LIMIT_BREAKAWAY_OK: u32 = 0x00000800;
pub const JOB_OBJECT_LIMIT_SILENT_BREAKAWAY_OK: u32 = 0x00001000;
pub const JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE: u32 = 0x00002000;

// Job notification message IDs posted to associated IOCP (lpOverlapped / apc carries PID or 0)
pub const JOB_OBJECT_MSG_END_OF_JOB_TIME: u32 = 1;
pub const JOB_OBJECT_MSG_END_OF_PROCESS_TIME: u32 = 2;
pub const JOB_OBJECT_MSG_ACTIVE_PROCESS_LIMIT: u32 = 3;
pub const JOB_OBJECT_MSG_ACTIVE_PROCESS_ZERO: u32 = 4;
pub const JOB_OBJECT_MSG_NEW_PROCESS: u32 = 6;
pub const JOB_OBJECT_MSG_EXIT_PROCESS: u32 = 7;
pub const JOB_OBJECT_MSG_ABNORMAL_EXIT_PROCESS: u32 = 8;
pub const JOB_OBJECT_MSG_PROCESS_MEMORY_LIMIT: u32 = 9;
pub const JOB_OBJECT_MSG_JOB_MEMORY_LIMIT: u32 = 10;

pub const JobLimits = struct {
    flags: u32 = 0,
    active_process_limit: u32 = 0,
    process_memory_limit: u64 = 0,
    job_memory_limit: u64 = 0,
    per_process_user_time_limit: i64 = 0, // 100ns ticks
    per_job_user_time_limit: i64 = 0, // 100ns ticks
    affinity_mask: usize = 0,
    priority_class: u8 = 0,
};

pub const JobMember = struct {
    pid: u32,
    memory_used: u64 = 0,
    user_time_ticks: i64 = 0,
    active: bool = true,
};

pub const JobError = error{
    JobTerminated,
    AlreadyInJob,
    NotInJob,
    ActiveProcessLimitExceeded,
    ProcessMemoryLimitExceeded,
    JobMemoryLimitExceeded,
    OutOfMemory,
};

pub const JobObject = struct {
    allocator: std.mem.Allocator,
    limits: JobLimits = .{},
    members: std.ArrayList(JobMember) = .empty,
    total_processes_ever: u32 = 0,
    active_processes: u32 = 0,
    total_terminated: u32 = 0,
    total_user_time_ticks: i64 = 0,
    peak_job_memory: u64 = 0,
    terminated: bool = false,
    termination_exit_code: u32 = 0,
    completion_port: ?*iocp_mod.IoCompletionPort = null,
    completion_key: usize = 0,

    pub fn init(allocator: std.mem.Allocator) JobObject {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *JobObject) void {
        self.members.deinit(self.allocator);
    }

    pub fn setCompletionPort(self: *JobObject, port: ?*iocp_mod.IoCompletionPort, key: usize) void {
        self.completion_port = port;
        self.completion_key = key;
    }

    fn notify(self: *JobObject, msg_id: u32, pid_or_zero: usize) void {
        if (self.completion_port) |port| {
            port.postStatus(self.completion_key, pid_or_zero, ntstatus.STATUS_SUCCESS, msg_id) catch {};
        }
    }

    pub fn setLimits(self: *JobObject, limits: JobLimits) void {
        self.limits = limits;
    }

    pub fn killOnClose(self: *const JobObject) bool {
        return (self.limits.flags & JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE) != 0;
    }

    pub fn containsProcess(self: *const JobObject, pid: u32) bool {
        for (self.members.items) |m| {
            if (m.pid == pid and m.active) return true;
        }
        return false;
    }

    pub fn assignProcess(self: *JobObject, pid: u32) JobError!void {
        if (self.terminated) return error.JobTerminated;
        if (self.containsProcess(pid)) return error.AlreadyInJob;

        if ((self.limits.flags & JOB_OBJECT_LIMIT_ACTIVE_PROCESS) != 0 and
            self.active_processes >= self.limits.active_process_limit)
        {
            self.notify(JOB_OBJECT_MSG_ACTIVE_PROCESS_LIMIT, pid);
            return error.ActiveProcessLimitExceeded;
        }

        try self.members.append(self.allocator, .{ .pid = pid });
        self.total_processes_ever += 1;
        self.active_processes += 1;
        self.notify(JOB_OBJECT_MSG_NEW_PROCESS, pid);
    }

    pub fn currentJobMemory(self: *const JobObject) u64 {
        var total: u64 = 0;
        for (self.members.items) |m| {
            if (m.active) total +|= m.memory_used;
        }
        return total;
    }

    pub fn chargeMemory(self: *JobObject, pid: u32, new_process_bytes: u64) JobError!void {
        var member: ?*JobMember = null;
        for (self.members.items) |*m| {
            if (m.pid == pid and m.active) {
                member = m;
                break;
            }
        }
        const m = member orelse return error.NotInJob;

        if ((self.limits.flags & JOB_OBJECT_LIMIT_PROCESS_MEMORY) != 0 and
            new_process_bytes > self.limits.process_memory_limit)
        {
            self.notify(JOB_OBJECT_MSG_PROCESS_MEMORY_LIMIT, pid);
            return error.ProcessMemoryLimitExceeded;
        }

        const projected_job = self.currentJobMemory() - m.memory_used +| new_process_bytes;
        if ((self.limits.flags & JOB_OBJECT_LIMIT_JOB_MEMORY) != 0 and
            projected_job > self.limits.job_memory_limit)
        {
            self.notify(JOB_OBJECT_MSG_JOB_MEMORY_LIMIT, pid);
            return error.JobMemoryLimitExceeded;
        }

        m.memory_used = new_process_bytes;
        if (projected_job > self.peak_job_memory) {
            self.peak_job_memory = projected_job;
        }
    }

    /// Record CPU time ticks for a member process; returns true if a CPU limit was exceeded.
    pub fn recordCpuTime(self: *JobObject, pid: u32, delta_ticks: i64) JobError!bool {
        if (delta_ticks <= 0) return false;
        for (self.members.items) |*m| {
            if (m.pid == pid and m.active) {
                m.user_time_ticks +|= delta_ticks;
                self.total_user_time_ticks +|= delta_ticks;

                var exceeded = false;
                if ((self.limits.flags & JOB_OBJECT_LIMIT_PROCESS_TIME) != 0 and
                    m.user_time_ticks >= self.limits.per_process_user_time_limit)
                {
                    self.notify(JOB_OBJECT_MSG_END_OF_PROCESS_TIME, pid);
                    exceeded = true;
                }
                if ((self.limits.flags & JOB_OBJECT_LIMIT_JOB_TIME) != 0 and
                    self.total_user_time_ticks >= self.limits.per_job_user_time_limit)
                {
                    self.notify(JOB_OBJECT_MSG_END_OF_JOB_TIME, 0);
                    exceeded = true;
                }
                return exceeded;
            }
        }
        return error.NotInJob;
    }

    pub fn notifyProcessExit(self: *JobObject, pid: u32, abnormal: bool) bool {
        for (self.members.items) |*m| {
            if (m.pid == pid and m.active) {
                m.active = false;
                m.memory_used = 0;
                if (self.active_processes > 0) self.active_processes -= 1;
                self.notify(if (abnormal) JOB_OBJECT_MSG_ABNORMAL_EXIT_PROCESS else JOB_OBJECT_MSG_EXIT_PROCESS, pid);
                if (self.active_processes == 0) {
                    self.notify(JOB_OBJECT_MSG_ACTIVE_PROCESS_ZERO, 0);
                }
                return true;
            }
        }
        return false;
    }

    /// Terminate all active member processes, filling `killed_pids` with the PIDs to terminate.
    pub fn terminateAll(self: *JobObject, exit_code: u32, killed_pids: *std.ArrayList(u32)) !usize {
        self.terminated = true;
        self.termination_exit_code = exit_code;
        var count: usize = 0;
        for (self.members.items) |*m| {
            if (m.active) {
                m.active = false;
                m.memory_used = 0;
                try killed_pids.append(self.allocator, m.pid);
                count += 1;
                self.total_terminated += 1;
            }
        }
        self.active_processes = 0;
        if (count > 0) {
            self.notify(JOB_OBJECT_MSG_ACTIVE_PROCESS_ZERO, 0);
        }
        return count;
    }

    /// Handle last handle close on the job object: kills members if KILL_ON_JOB_CLOSE is set.
    pub fn onLastHandleClosed(self: *JobObject, killed_pids: *std.ArrayList(u32)) !usize {
        if (self.killOnClose()) {
            return try self.terminateAll(0, killed_pids);
        }
        return 0;
    }
};

test "JobObject membership, limits, kill-on-close, and IOCP notifications" {
    const allocator = std.testing.allocator;
    var port = iocp_mod.IoCompletionPort.init(allocator, 1);
    defer port.deinit();

    var job = JobObject.init(allocator);
    defer job.deinit();

    job.setCompletionPort(&port, 0xCAFE);
    job.setLimits(.{
        .flags = JOB_OBJECT_LIMIT_ACTIVE_PROCESS |
            JOB_OBJECT_LIMIT_PROCESS_MEMORY |
            JOB_OBJECT_LIMIT_JOB_MEMORY |
            JOB_OBJECT_LIMIT_PROCESS_TIME |
            JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE,
        .active_process_limit = 2,
        .process_memory_limit = 1024 * 1024,
        .job_memory_limit = 1500 * 1024,
        .per_process_user_time_limit = 5000,
    });

    try job.assignProcess(4);
    try job.assignProcess(8);
    try std.testing.expectError(error.ActiveProcessLimitExceeded, job.assignProcess(12));

    try job.chargeMemory(4, 900 * 1024);
    try std.testing.expectError(error.ProcessMemoryLimitExceeded, job.chargeMemory(8, 2 * 1024 * 1024));
    try std.testing.expectError(error.JobMemoryLimitExceeded, job.chargeMemory(8, 700 * 1024));
    try job.chargeMemory(8, 500 * 1024);
    try std.testing.expectEqual(@as(u64, 1400 * 1024), job.peak_job_memory);

    try std.testing.expect(!try job.recordCpuTime(4, 3000));
    try std.testing.expect(try job.recordCpuTime(4, 2500));

    var killed: std.ArrayList(u32) = .empty;
    defer killed.deinit(allocator);
    const n = try job.onLastHandleClosed(&killed);
    try std.testing.expectEqual(@as(usize, 2), n);
    try std.testing.expectEqual(@as(u32, 0), job.active_processes);

    // Verify IOCP received job notifications
    var packets: [16]iocp_mod.CompletionPacket = undefined;
    const drained = port.drain(&packets);
    try std.testing.expect(drained >= 6);
    try std.testing.expectEqual(@as(usize, 0xCAFE), packets[0].key);
    try std.testing.expectEqual(@as(usize, JOB_OBJECT_MSG_NEW_PROCESS), packets[0].information);
    try std.testing.expectEqual(@as(usize, 4), packets[0].apc);
}
