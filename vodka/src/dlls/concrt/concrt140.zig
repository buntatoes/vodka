// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka from-scratch concrt140.dll — Microsoft Concurrency Runtime (VC++ 2015-2022).
// Portable across x86_64-windows, x86-windows, aarch64-windows, and host zig test.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("concrt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

// ============================================================================
// DLL Entry & Version Probe
// ============================================================================

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn VodkaGetConcrtVersion() callconv(.c) u32 {
    return 140;
}

// ============================================================================
// Fixed-Pool Suballocator
// ============================================================================

pub export fn ConcRT_Alloc(num_bytes: usize) callconv(.c) ?*anyopaque {
    return core.concrtAlloc(num_bytes);
}

pub export fn ConcRT_Free(ptr: ?*anyopaque) callconv(.c) void {
    core.concrtFree(ptr);
}

// ============================================================================
// SchedulerPolicy Key/Value Store
// ============================================================================

pub export fn ConcRT_SchedulerPolicy_Init(policy: ?*core.SchedulerPolicy) callconv(.c) void {
    core.schedulerPolicyInit(policy);
}

pub export fn ConcRT_SchedulerPolicy_GetPolicyValue(policy: ?*const core.SchedulerPolicy, key: u32) callconv(.c) u32 {
    return core.schedulerPolicyGetValue(policy, key);
}

pub export fn ConcRT_SchedulerPolicy_SetPolicyValue(policy: ?*core.SchedulerPolicy, key: u32, value: u32) callconv(.c) u32 {
    return core.schedulerPolicySetValue(policy, key, value);
}

pub export fn ConcRT_SchedulerPolicy_SetConcurrencyLimits(
    policy: ?*core.SchedulerPolicy,
    min_conc: u32,
    max_conc: u32,
) callconv(.c) i32 {
    return core.schedulerPolicySetConcurrencyLimits(policy, min_conc, max_conc);
}

// ============================================================================
// Scheduler & CurrentScheduler Lifecycle
// ============================================================================

pub export fn ConcRT_Scheduler_Create(policy: ?*const core.SchedulerPolicy) callconv(.c) ?*core.Scheduler {
    return core.schedulerCreate(policy);
}

pub export fn ConcRT_Scheduler_Attach(sched: ?*core.Scheduler) callconv(.c) void {
    core.schedulerAttach(sched);
}

pub export fn ConcRT_Scheduler_Reference(sched: ?*core.Scheduler) callconv(.c) u32 {
    return core.schedulerReference(sched);
}

pub export fn ConcRT_Scheduler_Release(sched: ?*core.Scheduler) callconv(.c) u32 {
    return core.schedulerRelease(sched);
}

pub export fn ConcRT_Scheduler_Id(sched: ?*const core.Scheduler) callconv(.c) u32 {
    return core.schedulerId(sched);
}

pub export fn ConcRT_Scheduler_GetNumberOfVirtualProcessors(sched: ?*const core.Scheduler) callconv(.c) u32 {
    return core.schedulerGetNumberOfVirtualProcessors(sched);
}

pub export fn ConcRT_Scheduler_RegisterShutdownEvent(sched: ?*core.Scheduler, event_handle: ?*anyopaque) callconv(.c) void {
    core.schedulerRegisterShutdownEvent(sched, event_handle);
}

pub export fn ConcRT_Scheduler_ScheduleTask(
    sched: ?*core.Scheduler,
    proc: ?core.TaskProc,
    data: ?*anyopaque,
) callconv(.c) void {
    core.schedulerScheduleTask(sched, proc, data);
}

pub export fn ConcRT_Scheduler_ResetDefaultSchedulerPolicy() callconv(.c) void {
    core.schedulerResetDefaultPolicy();
}

pub export fn ConcRT_Scheduler_SetDefaultSchedulerPolicy(policy: ?*const core.SchedulerPolicy) callconv(.c) void {
    core.schedulerSetDefaultPolicy(policy);
}

pub export fn ConcRT_CurrentScheduler_Create(policy: ?*const core.SchedulerPolicy) callconv(.c) void {
    core.currentSchedulerCreate(policy);
}

pub export fn ConcRT_CurrentScheduler_Detach() callconv(.c) void {
    core.currentSchedulerDetach();
}

pub export fn ConcRT_CurrentScheduler_Get() callconv(.c) ?*core.Scheduler {
    return core.currentSchedulerGet();
}

pub export fn ConcRT_CurrentScheduler_Id() callconv(.c) u32 {
    return core.currentSchedulerId();
}

pub export fn ConcRT_CurrentScheduler_GetNumberOfVirtualProcessors() callconv(.c) u32 {
    return core.currentSchedulerGetNumberOfVirtualProcessors();
}

pub export fn ConcRT_CurrentScheduler_RegisterShutdownEvent(event_handle: ?*anyopaque) callconv(.c) void {
    core.currentSchedulerRegisterShutdownEvent(event_handle);
}

pub export fn ConcRT_CurrentScheduler_ScheduleTask(proc: ?core.TaskProc, data: ?*anyopaque) callconv(.c) void {
    core.currentSchedulerScheduleTask(proc, data);
}

pub export fn ConcRT_CurrentScheduler_GetPolicy(out_policy: ?*core.SchedulerPolicy) callconv(.c) void {
    core.currentSchedulerGetPolicy(out_policy);
}

// ============================================================================
// Context Lifecycle
// ============================================================================

pub export fn ConcRT_Context_CurrentContext() callconv(.c) *core.Context {
    return core.contextCurrentContext();
}

pub export fn ConcRT_Context_Block() callconv(.c) void {
    core.contextBlock();
}

pub export fn ConcRT_Context_Unblock(ctx: ?*core.Context) callconv(.c) void {
    core.contextUnblock(ctx);
}

pub export fn ConcRT_Context_Yield() callconv(.c) void {
    core.contextYield();
}

pub export fn ConcRT_Context_Oversubscribe(begin_oversubscription: i32) callconv(.c) void {
    core.contextOversubscribe(begin_oversubscription);
}

pub export fn ConcRT_Context_Id() callconv(.c) u32 {
    return core.contextId();
}

pub export fn ConcRT_Context_ScheduleGroupId() callconv(.c) u32 {
    return core.contextScheduleGroupId();
}

pub export fn ConcRT_Context_VirtualProcessorId() callconv(.c) u32 {
    return core.contextVirtualProcessorId();
}

pub export fn ConcRT_Context_IsCurrentTaskCollectionCanceling() callconv(.c) i32 {
    return core.contextIsCurrentTaskCollectionCanceling();
}

pub export fn ConcRT_Context_IsSynchronouslyBlocked(ctx: ?*const core.Context) callconv(.c) i32 {
    return core.contextIsSynchronouslyBlocked(ctx);
}

// ============================================================================
// Synchronization Primitives: critical_section, reader_writer_lock, event
// ============================================================================

pub export fn ConcRT_CriticalSection_Init(cs: ?*core.ConcRtCriticalSection) callconv(.c) void {
    core.criticalSectionInit(cs);
}

pub export fn ConcRT_CriticalSection_Destroy(cs: ?*core.ConcRtCriticalSection) callconv(.c) void {
    core.criticalSectionDestroy(cs);
}

pub export fn ConcRT_CriticalSection_Lock(cs: ?*core.ConcRtCriticalSection) callconv(.c) void {
    core.criticalSectionLock(cs);
}

pub export fn ConcRT_CriticalSection_TryLock(cs: ?*core.ConcRtCriticalSection) callconv(.c) i32 {
    return core.criticalSectionTryLock(cs);
}

pub export fn ConcRT_CriticalSection_TryLockFor(cs: ?*core.ConcRtCriticalSection, timeout_ms: u32) callconv(.c) i32 {
    return core.criticalSectionTryLockFor(cs, timeout_ms);
}

pub export fn ConcRT_CriticalSection_Unlock(cs: ?*core.ConcRtCriticalSection) callconv(.c) void {
    core.criticalSectionUnlock(cs);
}

pub export fn ConcRT_ReaderWriterLock_Init(rw: ?*core.ConcRtReaderWriterLock) callconv(.c) void {
    core.rwLockInit(rw);
}

pub export fn ConcRT_ReaderWriterLock_Destroy(rw: ?*core.ConcRtReaderWriterLock) callconv(.c) void {
    core.rwLockDestroy(rw);
}

pub export fn ConcRT_ReaderWriterLock_Lock(rw: ?*core.ConcRtReaderWriterLock) callconv(.c) void {
    core.rwLockLock(rw);
}

pub export fn ConcRT_ReaderWriterLock_LockRead(rw: ?*core.ConcRtReaderWriterLock) callconv(.c) void {
    core.rwLockLockRead(rw);
}

pub export fn ConcRT_ReaderWriterLock_TryLock(rw: ?*core.ConcRtReaderWriterLock) callconv(.c) i32 {
    return core.rwLockTryLock(rw);
}

pub export fn ConcRT_ReaderWriterLock_TryLockRead(rw: ?*core.ConcRtReaderWriterLock) callconv(.c) i32 {
    return core.rwLockTryLockRead(rw);
}

pub export fn ConcRT_ReaderWriterLock_Unlock(rw: ?*core.ConcRtReaderWriterLock) callconv(.c) void {
    core.rwLockUnlock(rw);
}

pub export fn ConcRT_Event_Init(ev: ?*core.ConcRtEvent) callconv(.c) void {
    core.eventInit(ev);
}

pub export fn ConcRT_Event_Destroy(ev: ?*core.ConcRtEvent) callconv(.c) void {
    core.eventDestroy(ev);
}

pub export fn ConcRT_Event_Wait(ev: ?*core.ConcRtEvent, timeout_ms: u32) callconv(.c) usize {
    return core.eventWait(ev, timeout_ms);
}

pub export fn ConcRT_Event_WaitForMultiple(
    events: ?[*]?*core.ConcRtEvent,
    count: usize,
    wait_all: i32,
    timeout_ms: u32,
) callconv(.c) usize {
    return core.eventWaitForMultiple(events, count, wait_all, timeout_ms);
}

pub export fn ConcRT_Event_Set(ev: ?*core.ConcRtEvent) callconv(.c) void {
    core.eventSet(ev);
}

pub export fn ConcRT_Event_Reset(ev: ?*core.ConcRtEvent) callconv(.c) void {
    core.eventReset(ev);
}

// ============================================================================
// Resource Manager, Topology, Tracing & Cooperative Wait
// ============================================================================

pub export fn GetProcessorCount() callconv(.c) u32 {
    return core.getProcessorCount();
}

pub export fn GetProcessorNodeCount() callconv(.c) u32 {
    return core.getProcessorNodeCount();
}

pub export fn GetOSVersion() callconv(.c) u32 {
    return core.getOSVersion();
}

pub export fn CreateResourceManager() callconv(.c) *core.ResourceManager {
    return core.createResourceManager();
}

pub export fn GetExecutionContextId() callconv(.c) u32 {
    return core.getExecutionContextId();
}

pub export fn GetSchedulerId() callconv(.c) u32 {
    return core.getSchedulerId();
}

pub export fn GetSharedTimerQueue() callconv(.c) ?*anyopaque {
    return core.getSharedTimerQueue();
}

pub export fn EnableTracing() callconv(.c) i32 {
    return core.enableTracing();
}

pub export fn DisableTracing() callconv(.c) i32 {
    return core.disableTracing();
}

pub export fn _ConcRT_Trace(event_type: i32, level: u8) callconv(.c) void {
    core.concrtTrace(event_type, level);
}

pub export fn ConcRT_Wait(milliseconds: u32) callconv(.c) void {
    core.concrtWait(milliseconds);
}

// ============================================================================
// Unit Tests
// ============================================================================

test "concrt140.dll exports smoke test" {
    try std.testing.expectEqual(@as(u32, 140), VodkaGetConcrtVersion());
    try std.testing.expectEqual(core.dllTrue(), DllMain(null, 1, null));

    const mem = ConcRT_Alloc(64) orelse return error.TestUnexpectedResult;
    ConcRT_Free(mem);

    var policy: core.SchedulerPolicy = undefined;
    ConcRT_SchedulerPolicy_Init(&policy);
    try std.testing.expectEqual(@as(i32, 1), ConcRT_SchedulerPolicy_SetConcurrencyLimits(&policy, 2, 6));
    try std.testing.expectEqual(@as(u32, 6), ConcRT_SchedulerPolicy_GetPolicyValue(&policy, @intFromEnum(core.PolicyElementKey.MaxConcurrency)));

    ConcRT_CurrentScheduler_Create(&policy);
    try std.testing.expectEqual(@as(u32, 6), ConcRT_CurrentScheduler_GetNumberOfVirtualProcessors());
    ConcRT_CurrentScheduler_Detach();

    var cs: core.ConcRtCriticalSection = undefined;
    ConcRT_CriticalSection_Init(&cs);
    try std.testing.expectEqual(@as(i32, 1), ConcRT_CriticalSection_TryLock(&cs));
    ConcRT_CriticalSection_Unlock(&cs);
    ConcRT_CriticalSection_Destroy(&cs);

    var ev: core.ConcRtEvent = undefined;
    ConcRT_Event_Init(&ev);
    ConcRT_Event_Set(&ev);
    try std.testing.expectEqual(@as(usize, 0), ConcRT_Event_Wait(&ev, 0));
    ConcRT_Event_Destroy(&ev);

    try std.testing.expect(GetProcessorCount() >= 1);
    try std.testing.expect(GetSharedTimerQueue() != null);
    try std.testing.expectEqual(core.S_OK, EnableTracing());
    _ConcRT_Trace(1, 1);
    try std.testing.expectEqual(core.S_OK, DisableTracing());
    ConcRT_Wait(0);
}
