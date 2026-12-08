// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE twinapi.appcore.dll (x86_64, i386, aarch64).
// From-scratch AppCore lifecycle notifications, PSM queries, and WinRT activation server.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("winrt_core.zig");

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = core.win_cc;
const DllBool = core.DllBool;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return core.dllTrue();
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return core.S_FALSE;
}

pub export fn DllGetClassObject(_: ?*const core.Guid, _: ?*const core.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
    if (ppv) |p| p.* = null;
    return core.CLASS_E_CLASSNOTAVAILABLE;
}

pub export fn DllGetActivationFactory(activatable_class_id: ?*anyopaque, factory: ?*?*anyopaque) callconv(win_cc) i32 {
    const prefixes = [_][]const u8{
        "Windows.ApplicationModel.Core",
        "Windows.UI.Core",
        "Windows.UI.ViewManagement",
        "Windows.Graphics.Display",
        "Windows.System.Display",
    };
    return core.dllGetActivationFactoryForNamespaces(&prefixes, activatable_class_id, factory);
}

pub export fn RegisterAppStateChangeNotification(cb: ?*const anyopaque, ctx: ?*anyopaque, reg: ?*?*anyopaque) callconv(win_cc) u32 {
    return core.registerAppStateChangeNotification(cb, ctx, reg);
}

pub export fn UnregisterAppStateChangeNotification(reg: ?*anyopaque) callconv(win_cc) void {
    core.unregisterAppStateChangeNotification(reg);
}

pub export fn RegisterAppConstrainedChangeNotification(cb: ?*const anyopaque, ctx: ?*anyopaque, reg: ?*?*anyopaque) callconv(win_cc) u32 {
    return core.registerAppStateChangeNotification(cb, ctx, reg);
}

pub export fn UnregisterAppConstrainedChangeNotification(reg: ?*anyopaque) callconv(win_cc) void {
    core.unregisterAppStateChangeNotification(reg);
}

pub export fn PsmQueryCurrentAppState(_: ?*anyopaque, state: ?*u32) callconv(win_cc) u32 {
    if (state) |s| s.* = 0; // Running
    return core.ERROR_SUCCESS;
}

pub export fn PsmIsProcessInApplication(_: usize, in_app: ?*u8) callconv(win_cc) u32 {
    if (in_app) |p| p.* = 0;
    return core.ERROR_SUCCESS;
}

pub export fn PsmIsProcessInApplication2(h: usize, in_app: ?*u8) callconv(win_cc) u32 {
    return PsmIsProcessInApplication(h, in_app);
}

pub export fn ValidateSystemShutdown() callconv(win_cc) i32 { return core.S_OK; }
pub export fn BiActivateWorkItemForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiChangeApplicationStateForPackageName() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiChangeApplicationStateForPackageNameForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiChangeApplicationStateForPsmKey() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiChangeApplicationStateForPsmKeyForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiChangeSessionState() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiChangeUserState() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiEnumerateWorkItemsForPackageNameAndUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiGetActiveBackgroundTasksEvent() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiGetActiveBackgroundTasksEventForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiGetCancellationTimeoutInMs() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiIsApplicationTerminateSensitive() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiIsApplicationTerminateSensitiveForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiNotifyNewSession() callconv(win_cc) i32 { return core.S_OK; }
pub export fn BiNotifyNewSessionComplete() callconv(win_cc) i32 { return core.S_OK; }
pub export fn BiNotifyNewUser() callconv(win_cc) i32 { return core.S_OK; }
pub export fn BiPlmFreeMemory(_: ?*anyopaque) callconv(win_cc) void {}
pub export fn BiPtActivateDeferredWorkItem() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtActivateInBackground() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtActivateInBackgroundEx() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtActivateWorkItem() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtAssociateActivationProxy() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtAssociateApplicationEntryPoint() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtAssociateApplicationExtensionClass() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtCancelWorkItem() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtCancelWorkItemEx() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtCreateEvent() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtCreateEventForApp() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtCreateEventForPackageName() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtDeleteEvent() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtDisableWorkItem() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtDisassociateWorkItem() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtDisassociateWorkItemEx() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtEnableWorkItem() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtEnumerateBrokeredEvents() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtEnumerateBrokeredEventsEx() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtEnumerateWorkItemsForPackageName() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtEnumerateWorkItemsForPackageNameEx() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtFreeMemory(_: ?*anyopaque) callconv(win_cc) void {}
pub export fn BiPtGetStatusStateNameFromBrokerEventId() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtQueryBrokerEventId() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtQueryBrokeredEvent() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtQuerySystemStateBroadcastChannels() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtQueryWorkItem() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtQueryWorkItemEx() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtQueryWorkItemStatusStateName() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtSignalEvent() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtSignalEventEx() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtSignalMultipleEvents() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtSignalTriggerEvent() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiPtSignalTriggerEventEx() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiQueryWorkItemForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn BiResetActiveSessionForPackage() callconv(win_cc) i32 { return core.S_OK; }
pub export fn BiResetActiveUserForPackage() callconv(win_cc) i32 { return core.S_OK; }
pub export fn BiSetActiveSessionForPackage() callconv(win_cc) i32 { return core.S_OK; }
pub export fn BiSetActiveUserForPackage() callconv(win_cc) i32 { return core.S_OK; }
pub export fn BiTerminateApplicationHost() callconv(win_cc) i32 { return core.S_OK; }
pub export fn BiTerminateApplicationHost2() callconv(win_cc) i32 { return core.S_OK; }
pub export fn BiTerminateApplicationHostForUser() callconv(win_cc) i32 { return core.S_OK; }
pub export fn BiUpdateBackgroundAccessApplicationsForUser() callconv(win_cc) i32 { return core.S_OK; }
pub export fn BiUpdateLockScreenApplications() callconv(win_cc) i32 { return core.S_OK; }
pub export fn PsmApplyTaskCompletion() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmBlockAppStateChangeCompletion() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmDisconnect() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmGetSessionInfo() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmInitializeExtension() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmQueryApplicationInformation() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryApplicationInformation2() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryApplicationInterferenceCount() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryApplicationInterferenceCount2() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryApplicationList() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryApplicationList2() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryApplicationProperties() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryApplicationProperties2() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryApplicationProperties3() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryApplicationPropertiesByUser() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryApplicationResourceUsage() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryApplicationResourceUsage2() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryApplicationResourceUsageForTimer() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryMaxMemoryUsage() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryMaxMemoryUsage2() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryMemoryUsage() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryMemoryUsage2() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryMemoryUsageByUser() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryProcessList() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryProcessList2() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQuerySharedCommitByUser() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryTaskCompletionInformation() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmQueryTaskCompletionInformation2() callconv(win_cc) u32 { return core.ERROR_NOT_FOUND; }
pub export fn PsmRegisterAppPriorityNotification() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmRegisterAppStateChangeNotification(cb: ?*const anyopaque, ctx: ?*anyopaque, reg: ?*?*anyopaque) callconv(win_cc) u32 {
    return core.registerAppStateChangeNotification(cb, ctx, reg);
}
pub export fn PsmRegisterApplicationNotification() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmRegisterApplicationNotification2() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmRegisterDynamicProcess() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmRegisterKeyNotification() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmRegisterManagerType() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmResetMaxMemoryUsage() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmResetMaxMemoryUsage2() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmResetMaxMemoryUsageByUser() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmSetApplicationPriority() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmSetApplicationPriority2() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmSetApplicationProperties() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmSetApplicationProperties2() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmSetApplicationProperties3() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmSetApplicationPropertiesByUser() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmSetApplicationState() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmSetApplicationState2() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmShutdownApplication() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmTimerCleanup() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmTimerElapsedResourceTimeGet() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmTimerInitialize() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmTimerRemainingResourceTimeGet() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmTimerStart() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmUnblockAppStateChangeCompletion() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
pub export fn PsmUnregisterAppStateChangeNotification(reg: ?*anyopaque) callconv(win_cc) void {
    core.unregisterAppStateChangeNotification(reg);
}
pub export fn PsmWaitForAppResume() callconv(win_cc) u32 { return core.ERROR_SUCCESS; }
