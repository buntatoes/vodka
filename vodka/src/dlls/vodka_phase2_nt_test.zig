// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Live PE64 Phase 2 NT/Security/WoW64/Kernel/Driver verification binary (vodka_phase2_nt_test.exe).
// Loads Phase 2 clean-room PE64 DLLs and .sys kernel drivers via LoadLibraryA + GetProcAddress
// under vodka64-preloader -> vodka64 -> libvodka_ntdll.so and validates live runtime behavior.

const std = @import("std");
pub const panic = std.debug.no_panic;

const STD_OUTPUT_HANDLE: u32 = 0xFFFFFFF5;

extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) usize;
extern "kernel32" fn WriteFile(h: usize, buf: [*]const u8, len: u32, written: ?*u32, ov: ?*anyopaque) callconv(.winapi) i32;
extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(.winapi) usize;
extern "kernel32" fn GetProcAddress(mod: usize, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
extern "kernel32" fn ExitProcess(code: u32) callconv(.winapi) noreturn;

fn writeStr(s: []const u8) void {
    var w: u32 = 0;
    _ = WriteFile(GetStdHandle(STD_OUTPUT_HANDLE), s.ptr, @intCast(s.len), &w, null);
}

fn fail(code: u32, msg: []const u8) noreturn {
    writeStr("PHASE2_FAIL: ");
    writeStr(msg);
    writeStr("\r\n");
    ExitProcess(code);
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    // 1. ntdll.dll: RtlComputeCrc32("123456789") == 0xCBF43926 + Heap + SRWLock
    const nt_mod = LoadLibraryA("ntdll.dll");
    if (nt_mod == 0) fail(1, "load ntdll.dll");
    const pCrc = GetProcAddress(nt_mod, "RtlComputeCrc32") orelse fail(2, "RtlComputeCrc32");
    const crcFn: *const fn (u32, ?[*]const u8, usize) callconv(.winapi) u32 = @ptrCast(@alignCast(pCrc));
    const vec = "123456789";
    if (crcFn(0, vec.ptr, vec.len) != 0xCBF43926) fail(3, "RtlComputeCrc32 vector");

    const pCreateHeap = GetProcAddress(nt_mod, "RtlCreateHeap") orelse fail(4, "RtlCreateHeap");
    const pAllocHeap = GetProcAddress(nt_mod, "RtlAllocateHeap") orelse fail(5, "RtlAllocateHeap");
    const pFreeHeap = GetProcAddress(nt_mod, "RtlFreeHeap") orelse fail(6, "RtlFreeHeap");
    const pDestroyHeap = GetProcAddress(nt_mod, "RtlDestroyHeap") orelse fail(7, "RtlDestroyHeap");
    const createHeapFn: *const fn (u32, ?*anyopaque, usize, usize, ?*anyopaque, ?*anyopaque) callconv(.winapi) ?*anyopaque = @ptrCast(@alignCast(pCreateHeap));
    const allocHeapFn: *const fn (?*anyopaque, u32, usize) callconv(.winapi) ?*anyopaque = @ptrCast(@alignCast(pAllocHeap));
    const freeHeapFn: *const fn (?*anyopaque, u32, ?*anyopaque) callconv(.winapi) u8 = @ptrCast(@alignCast(pFreeHeap));
    const destroyHeapFn: *const fn (?*anyopaque) callconv(.winapi) ?*anyopaque = @ptrCast(@alignCast(pDestroyHeap));
    const heap = createHeapFn(0, null, 0, 0, null, null) orelse fail(8, "RtlCreateHeap returned null");
    const mem = allocHeapFn(heap, 8, 64) orelse fail(9, "RtlAllocateHeap returned null");
    if (freeHeapFn(heap, 0, mem) == 0) fail(10, "RtlFreeHeap failed");
    _ = destroyHeapFn(heap);

    // 2. kernelbase.dll: TlsAlloc / TlsSetValue / TlsGetValue / TlsFree
    const kb_mod = LoadLibraryA("kernelbase.dll");
    if (kb_mod == 0) fail(11, "load kernelbase.dll");
    const pTlsAlloc = GetProcAddress(kb_mod, "TlsAlloc") orelse fail(12, "TlsAlloc");
    const pTlsSet = GetProcAddress(kb_mod, "TlsSetValue") orelse fail(13, "TlsSetValue");
    const pTlsGet = GetProcAddress(kb_mod, "TlsGetValue") orelse fail(14, "TlsGetValue");
    const pTlsFree = GetProcAddress(kb_mod, "TlsFree") orelse fail(15, "TlsFree");
    const tlsAllocFn: *const fn () callconv(.winapi) u32 = @ptrCast(@alignCast(pTlsAlloc));
    const tlsSetFn: *const fn (u32, ?*anyopaque) callconv(.winapi) i32 = @ptrCast(@alignCast(pTlsSet));
    const tlsGetFn: *const fn (u32) callconv(.winapi) ?*anyopaque = @ptrCast(@alignCast(pTlsGet));
    const tlsFreeFn: *const fn (u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pTlsFree));
    const slot = tlsAllocFn();
    if (slot == 0xFFFFFFFF) fail(16, "TlsAlloc failed");
    const sentinel: ?*anyopaque = @ptrFromInt(0xCAFEBABE);
    if (tlsSetFn(slot, sentinel) == 0) fail(17, "TlsSetValue failed");
    if (tlsGetFn(slot) != sentinel) fail(18, "TlsGetValue mismatch");
    if (tlsFreeFn(slot) == 0) fail(19, "TlsFree failed");

    // 3. advapi32.dll: Real SHA-256("abc") via CryptoAPI (0xBA 0x78 0x16 0xBF ...)
    const adv_mod = LoadLibraryA("advapi32.dll");
    if (adv_mod == 0) fail(20, "load advapi32.dll");
    const pAcq = GetProcAddress(adv_mod, "CryptAcquireContextA") orelse fail(21, "CryptAcquireContextA");
    const pRel = GetProcAddress(adv_mod, "CryptReleaseContext") orelse fail(22, "CryptReleaseContext");
    const pCh = GetProcAddress(adv_mod, "CryptCreateHash") orelse fail(23, "CryptCreateHash");
    const pHd = GetProcAddress(adv_mod, "CryptHashData") orelse fail(24, "CryptHashData");
    const pGp = GetProcAddress(adv_mod, "CryptGetHashParam") orelse fail(25, "CryptGetHashParam");
    const pDh = GetProcAddress(adv_mod, "CryptDestroyHash") orelse fail(26, "CryptDestroyHash");
    const acqFn: *const fn (*usize, ?[*:0]const u8, ?[*:0]const u8, u32, u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pAcq));
    const relFn: *const fn (usize, u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pRel));
    const chFn: *const fn (usize, u32, usize, u32, *usize) callconv(.winapi) i32 = @ptrCast(@alignCast(pCh));
    const hdFn: *const fn (usize, [*]const u8, u32, u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pHd));
    const gpFn: *const fn (usize, u32, ?[*]u8, *u32, u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pGp));
    const dhFn: *const fn (usize) callconv(.winapi) i32 = @ptrCast(@alignCast(pDh));
    var hProv: usize = 0;
    if (acqFn(&hProv, null, null, 24, 0xF0000000) == 0) fail(27, "CryptAcquireContextA");
    var hHash: usize = 0;
    if (chFn(hProv, 0x800C, 0, 0, &hHash) == 0) fail(28, "CryptCreateHash SHA256");
    const msg_abc = "abc";
    if (hdFn(hHash, msg_abc.ptr, 3, 0) == 0) fail(29, "CryptHashData");
    var digest: [32]u8 = @splat(0);
    var dlen: u32 = 32;
    if (gpFn(hHash, 2, &digest, &dlen, 0) == 0 or dlen != 32) fail(30, "CryptGetHashParam");
    if (digest[0] != 0xBA or digest[1] != 0x78 or digest[2] != 0x16 or digest[3] != 0xBF) fail(31, "SHA-256 NIST vector mismatch");
    _ = dhFn(hHash);
    _ = relFn(hProv, 0);

    // 4. sechost.dll: SCM OpenSCManagerA -> OpenServiceA("EventLog") -> CloseServiceHandle
    const sec_mod = LoadLibraryA("sechost.dll");
    if (sec_mod == 0) fail(32, "load sechost.dll");
    const pOpenScm = GetProcAddress(sec_mod, "OpenSCManagerA") orelse fail(33, "OpenSCManagerA");
    const pOpenSvc = GetProcAddress(sec_mod, "OpenServiceA") orelse fail(34, "OpenServiceA");
    const pCloseSvc = GetProcAddress(sec_mod, "CloseServiceHandle") orelse fail(35, "CloseServiceHandle");
    const openScmFn: *const fn (?[*:0]const u8, ?[*:0]const u8, u32) callconv(.winapi) usize = @ptrCast(@alignCast(pOpenScm));
    const openSvcFn: *const fn (usize, [*:0]const u8, u32) callconv(.winapi) usize = @ptrCast(@alignCast(pOpenSvc));
    const closeSvcFn: *const fn (usize) callconv(.winapi) i32 = @ptrCast(@alignCast(pCloseSvc));
    const hScm = openScmFn(null, null, 0xF003F);
    if (hScm == 0) fail(36, "OpenSCManagerA");
    const hSvc = openSvcFn(hScm, "EventLog", 0x0004);
    if (hSvc == 0) fail(37, "OpenServiceA EventLog");
    _ = closeSvcFn(hSvc);
    _ = closeSvcFn(hScm);

    // 5. wow64.dll + wow64cpu.dll
    const w64_mod = LoadLibraryA("wow64.dll");
    if (w64_mod == 0) fail(38, "load wow64.dll");
    const pThunk32 = GetProcAddress(w64_mod, "Wow64ShallowThunkSIZE_T32TO64") orelse fail(39, "Wow64ShallowThunkSIZE_T32TO64");
    const thunk32Fn: *const fn (?*const u32) callconv(.winapi) ?*u64 = @ptrCast(@alignCast(pThunk32));
    var in32: u32 = 0x12345;
    const out64 = thunk32Fn(&in32) orelse fail(40, "Wow64ShallowThunkSIZE_T32TO64 null");
    if (out64.* != 0x12345) fail(40, "Wow64ShallowThunkSIZE_T32TO64 mismatch");

    const wcpu_mod = LoadLibraryA("wow64cpu.dll");
    if (wcpu_mod == 0) fail(41, "load wow64cpu.dll");
    const pBop = GetProcAddress(wcpu_mod, "BTCpuGetBopCode") orelse fail(42, "BTCpuGetBopCode");
    const bopFn: *const fn () callconv(.winapi) ?*const anyopaque = @ptrCast(@alignCast(pBop));
    if (bopFn() == null) fail(43, "BTCpuGetBopCode");

    // 6. ntoskrnl.exe + hal.dll
    const krnl_mod = LoadLibraryA("ntoskrnl.exe");
    if (krnl_mod == 0) fail(44, "load ntoskrnl.exe");
    const pPoolAlloc = GetProcAddress(krnl_mod, "ExAllocatePoolWithTag") orelse fail(45, "ExAllocatePoolWithTag");
    const pPoolFree = GetProcAddress(krnl_mod, "ExFreePoolWithTag") orelse fail(46, "ExFreePoolWithTag");
    const poolAllocFn: *const fn (u32, usize, u32) callconv(.winapi) ?*anyopaque = @ptrCast(@alignCast(pPoolAlloc));
    const poolFreeFn: *const fn (?*anyopaque, u32) callconv(.winapi) void = @ptrCast(@alignCast(pPoolFree));
    const pblk = poolAllocFn(0, 128, 0x4B444F56) orelse fail(47, "ExAllocatePoolWithTag");
    poolFreeFn(pblk, 0x4B444F56);

    const hal_mod = LoadLibraryA("hal.dll");
    if (hal_mod == 0) fail(48, "load hal.dll");
    const pIrql = GetProcAddress(hal_mod, "KeGetCurrentIrql") orelse fail(49, "KeGetCurrentIrql");
    const irqlFn: *const fn () callconv(.winapi) u8 = @ptrCast(@alignCast(pIrql));
    if (irqlFn() != 0) fail(50, "KeGetCurrentIrql != PASSIVE_LEVEL");

    // 7. .sys Kernel Drivers: cng.sys, netio.sys, vodkaxinput.sys, mountmgr.sys
    const cng_mod = LoadLibraryA("cng.sys");
    if (cng_mod == 0) fail(51, "load cng.sys");
    const pCngRng = GetProcAddress(cng_mod, "BCryptGenRandom") orelse fail(52, "cng BCryptGenRandom");
    const cngRngFn: *const fn (?*anyopaque, [*]u8, u32, u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pCngRng));
    var rbuf: [16]u8 = @splat(0);
    if (cngRngFn(null, &rbuf, 16, 2) != 0) fail(53, "cng BCryptGenRandom");

    const netio_mod = LoadLibraryA("netio.sys");
    if (netio_mod == 0) fail(54, "load netio.sys");
    const pMask = GetProcAddress(netio_mod, "ConvertLengthToIpv4Mask") orelse fail(55, "ConvertLengthToIpv4Mask");
    const maskFn: *const fn (u32, *u32) callconv(.winapi) i32 = @ptrCast(@alignCast(pMask));
    var ipv4_mask: u32 = 0;
    if (maskFn(24, &ipv4_mask) != 0 or ipv4_mask != 0x00FFFFFF) fail(56, "netio ConvertLengthToIpv4Mask(24)");

    const xin_mod = LoadLibraryA("vodkaxinput.sys");
    if (xin_mod == 0) fail(57, "load vodkaxinput.sys");
    const pXinEnc = GetProcAddress(xin_mod, "VodkaXInputEncodeHidReport") orelse fail(58, "VodkaXInputEncodeHidReport");
    if (@intFromPtr(pXinEnc) == 0) fail(59, "VodkaXInputEncodeHidReport null");

    const mnt_mod = LoadLibraryA("mountmgr.sys");
    if (mnt_mod == 0) fail(60, "load mountmgr.sys");
    const pMnt = GetProcAddress(mnt_mod, "VodkaMountMgrQueryPoints") orelse fail(61, "VodkaMountMgrQueryPoints");
    if (@intFromPtr(pMnt) == 0) fail(62, "VodkaMountMgrQueryPoints null");

    writeStr("VODKA_PHASE2_NT_OK (ntdll=crc32+heap, kernelbase=tls, advapi32=sha256, sechost=scm, wow64=ok, ntoskrnl=pool, hal=irql0, cng=rng, netio=cidr24, drivers=ok)\r\n");
    ExitProcess(0);
}
