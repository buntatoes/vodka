// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE appxdeploymentclient.dll (x86_64, i386, aarch64).
// From-scratch AppX deployment client and Windows.Management.Deployment activation server.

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
        "Windows.Management.Deployment",
        "Windows.ApplicationModel.Store",
    };
    return core.dllGetActivationFactoryForNamespaces(&prefixes, activatable_class_id, factory);
}

pub export fn IsPackageInstalled(_: ?[*:0]const u16, installed: ?*i32) callconv(win_cc) i32 {
    if (installed) |p| p.* = 0;
    return core.S_OK;
}
pub export fn IsSharedAppsEnabled(enabled: ?*i32) callconv(win_cc) i32 {
    if (enabled) |p| p.* = 0;
    return core.S_OK;
}
pub export fn HasPackageFamilyBeenRegisteredForUser(_: ?*anyopaque, _: ?[*:0]const u16, registered: ?*i32) callconv(win_cc) i32 {
    if (registered) |p| p.* = 0;
    return core.S_OK;
}
pub export fn GetApplicability() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetApplicability2() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetApplicability4() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetApplicability5() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn AppxCreateSharedLocalFolder() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn AppxPackageRepositoryRecoverStagedPackages() callconv(win_cc) i32 { return core.S_OK; }
pub export fn AppxPackageRepositoryRecoverUserInstalls() callconv(win_cc) i32 { return core.S_OK; }
pub export fn AppxRecoverUserInstallsForUpgrade() callconv(win_cc) i32 { return core.S_OK; }
pub export fn AppxDeletePackageFiles() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn AppxRequestRemovePackageForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn RDSRecoverRequests() callconv(win_cc) i32 { return core.S_OK; }
pub export fn AppxPreStageCleanupRunTask() callconv(win_cc) i32 { return core.S_OK; }
pub export fn AppxPreRegisterPackage() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ReArmAppxPreStageCleanupTask() callconv(win_cc) i32 { return core.S_OK; }
pub export fn AppxAddPackageToAllUserStoreForPbr() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GetPackageApplicabilityForUserLogon() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn AppxStagePackage() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn AppxGetPackageInstalledLocation() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn AppxDestagePackage() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn AppxGetStagedPackageFullNameFromFamilyName() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn AppxIsStagedPackageStoreSigned() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn RegisterNotification() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn UnregisterNotification() callconv(win_cc) i32 { return core.S_OK; }
pub export fn GetNotificationPayload() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn NotifyPackageStatusChanged() callconv(win_cc) i32 { return core.S_OK; }
pub export fn VerifyPackage() callconv(win_cc) i32 { return core.S_OK; }
pub export fn AppxPreRegisterAllInboxPackages() callconv(win_cc) i32 { return core.S_OK; }
pub export fn AppxValidatePackagesWithOptions() callconv(win_cc) i32 { return core.S_OK; }
pub export fn AppxRemovePackageForAllUsers() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn RequestContentGroups() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn RequestContentGroupsForFullTrust() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn GeneratePreInstalledPriFiles() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn PopulateProtocolAndFTA() callconv(win_cc) i32 { return core.S_OK; }
pub export fn FixJunctionsForAppsIfNecessary() callconv(win_cc) i32 { return core.S_OK; }
pub export fn AppxRemovePackageForUserSid() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn CreateCanonicalPriFile() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn RegisterNotificationForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn UnregisterNotificationForUser() callconv(win_cc) i32 { return core.S_OK; }
pub export fn GetNotificationPayloadForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn AppxCleanupWCIReparsePoints() callconv(win_cc) i32 { return core.S_OK; }
pub export fn RepairPackageFileAcls() callconv(win_cc) i32 { return core.S_OK; }
pub export fn EnsurePackageFamilyIsRegisteredBeforeActivation() callconv(win_cc) i32 { return core.S_OK; }
pub export fn AppxCleanupSystemAppsMigratedToFOD() callconv(win_cc) i32 { return core.S_OK; }
pub export fn AppxCleanupOrphanPackages() callconv(win_cc) i32 { return core.S_OK; }
pub export fn CheckComCallerHasCapabilities() callconv(win_cc) i32 { return core.S_OK; }
pub export fn GetBundleApplicablePackages() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn DeleteApplicabilityInfoArray() callconv(win_cc) void {}
pub export fn UpdateAgentCreateDownload() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn UpdateAgentGetDownloadRanges() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn UpdateAgentCancelAllDownloads() callconv(win_cc) i32 { return core.S_OK; }
pub export fn UpdateDataSourceRegister() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn UpdateDataSourceAddRange() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn UpdateDataSourceRun() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn UpdateDataSourceCancelRun() callconv(win_cc) i32 { return core.S_OK; }
pub export fn GetPackageRegistrationStatusForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn AppInstallerUpdateAllTask() callconv(win_cc) i32 { return core.S_OK; }
pub export fn CheckAppInstallerUpdateAvailability() callconv(win_cc) i32 { return core.S_OK; }
pub export fn UpdateAgentFreeDownloadRanges() callconv(win_cc) void {}
pub export fn AppxRegisterPackage() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn IsPackageMetadataUnderSystemMetadata() callconv(win_cc) i32 { return core.S_OK; }
pub export fn GetMetadataRootForPackage() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ClientGetAllPackagesToBeInstalledForUser() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn ClientDeleteAllPackagesFromMainPackageArray() callconv(win_cc) void {}
pub export fn GetPackageRegistrationStatusForUserAndDefaultAccount() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn UpdateAgentGetDownloadingPackageCount() callconv(win_cc) i32 { return core.S_OK; }
pub export fn PreRegisterPackagesInContainer() callconv(win_cc) i32 { return core.S_OK; }
pub export fn EnsurePackageFamiliesAreRegisteredInContainer() callconv(win_cc) i32 { return core.S_OK; }
pub export fn RemovePackageFromContainer() callconv(win_cc) i32 { return core.S_OK; }
pub export fn CleanupProfileForUser() callconv(win_cc) i32 { return core.S_OK; }
pub export fn AppxRemoveAllPackagesForUserSid() callconv(win_cc) i32 { return core.S_OK; }
pub export fn AppxCreateSharedLocalFolderForFamilyName() callconv(win_cc) i32 { return core.E_NOTIMPL; }
pub export fn AppxDoesSharedLocalFolderExistForFamilyName() callconv(win_cc) i32 { return core.S_OK; }
pub export fn AppxValidatePackages() callconv(win_cc) i32 { return core.S_OK; }
pub export fn CheckForUpdatesAndWaitForInstallerIfNeeded() callconv(win_cc) i32 { return core.S_OK; }
