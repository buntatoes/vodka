// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka CPUID / XGETBV(0) / Linux sysfs CPU topology & affinity engine.
// Exposes spec-accurate Win32 processor feature queries, XSTATE masks,
// GetLogicalProcessorInformation[Ex], GetSystemCpuSetInformation,
// SetProcessDefaultCpuSets, SetThreadSelectedCpuSets, and real Linux
// sched_setaffinity / sched_getaffinity / getcpu syscalls.

const std = @import("std");
const builtin = @import("builtin");

pub const MAX_CPUS: usize = 64;
pub const MAX_CORES: usize = 64;
pub const MAX_CACHES: usize = 256;
pub const MAX_PACKAGES: usize = 8;
pub const MAX_NUMA_NODES: usize = 8;

pub const LTP_PC_SMT: u8 = 1;

pub const RELATION_PROCESSOR_CORE: u32 = 0;
pub const RELATION_NUMA_NODE: u32 = 1;
pub const RELATION_CACHE: u32 = 2;
pub const RELATION_PROCESSOR_PACKAGE: u32 = 3;
pub const RELATION_GROUP: u32 = 4;
pub const RELATION_ALL: u32 = 0xFFFF;

pub const CACHE_UNIFIED: u32 = 0;
pub const CACHE_INSTRUCTION: u32 = 1;
pub const CACHE_DATA: u32 = 2;
pub const CACHE_TRACE: u32 = 3;

pub const CORE_TYPE_ATOM: u8 = 0x20;
pub const CORE_TYPE_CORE: u8 = 0x40;

pub const XSTATE_MASK_LEGACY_FLOATING_POINT: u64 = 0x01;
pub const XSTATE_MASK_LEGACY_SSE: u64 = 0x02;
pub const XSTATE_MASK_AVX: u64 = 0x04;
pub const XSTATE_MASK_AVX512: u64 = 0xE0;

pub const CPU_SET_ID_BASE: u32 = 0x100;

pub const CpuIdRegs = struct {
    eax: u32 = 0,
    ebx: u32 = 0,
    ecx: u32 = 0,
    edx: u32 = 0,
};

pub const CpuIdFeatures = struct {
    vendor_id: [12]u8 = @splat(0),
    max_basic_leaf: u32 = 0,
    max_ext_leaf: u32 = 0,
    level: u16 = 6,
    revision: u16 = 1,
    family: u16 = 6,
    model: u16 = 0,
    stepping: u8 = 1,
    leaf1_eax: u32 = 0,
    leaf1_ebx: u32 = 0,
    leaf1_ecx: u32 = 0,
    leaf1_edx: u32 = 0,
    leaf7_ebx: u32 = 0,
    leaf7_ecx: u32 = 0,
    leaf7_edx: u32 = 0,
    leaf7_1_eax: u32 = 0,
    leaf16_base_mhz: u16 = 0,
    leaf16_max_mhz: u16 = 0,
    leaf16_bus_mhz: u16 = 0,
    leaf1a_core_type: u8 = 0,
    leaf1a_native_model_id: u32 = 0,
    ext1_ecx: u32 = 0,
    ext1_edx: u32 = 0,
    /// Defaults to standard x87+SSE+AVX XCR0 (0x7) for synthetic structs that omit xcr0;
    /// probeHostCpuInfo() always overwrites this with real XGETBV(0) (or 0 when OSXSAVE=0).
    xcr0: u64 = XSTATE_MASK_LEGACY_FLOATING_POINT | XSTATE_MASK_LEGACY_SSE | XSTATE_MASK_AVX,

    pub fn hasOsXSave(self: CpuIdFeatures) bool {
        return (self.leaf1_ecx & (1 << 27)) != 0;
    }

    pub fn hasAvxOsState(self: CpuIdFeatures) bool {
        return self.hasOsXSave() and (self.xcr0 & 0x6) == 0x6;
    }

    pub fn hasAvx512OsState(self: CpuIdFeatures) bool {
        return self.hasOsXSave() and (self.xcr0 & 0xE6) == 0xE6;
    }

    pub fn isHybrid(self: CpuIdFeatures) bool {
        return (self.leaf7_edx & (1 << 15)) != 0;
    }

    pub fn hasShaNi(self: CpuIdFeatures) bool {
        return (self.leaf7_ebx & (1 << 29)) != 0;
    }

    pub fn hasAvxVnni(self: CpuIdFeatures) bool {
        return (self.leaf7_1_eax & (1 << 4)) != 0 and self.hasAvxOsState();
    }

    pub fn isIntel(self: CpuIdFeatures) bool {
        return std.mem.eql(u8, &self.vendor_id, "GenuineIntel");
    }

    pub fn isAmd(self: CpuIdFeatures) bool {
        return std.mem.eql(u8, &self.vendor_id, "AuthenticAMD");
    }
};

pub fn parseCpuIdSignature(eax: u32) struct { level: u16, revision: u16, family: u16, model: u16, stepping: u8 } {
    const stepping: u8 = @intCast(eax & 0xF);
    const base_model: u16 = @intCast((eax >> 4) & 0xF);
    const base_family: u16 = @intCast((eax >> 8) & 0xF);
    const ext_model: u16 = @intCast((eax >> 16) & 0xF);
    const ext_family: u16 = @intCast((eax >> 20) & 0xFF);
    const family: u16 = if (base_family == 0xF) base_family + ext_family else base_family;
    const model: u16 = if (base_family == 6 or base_family == 0xF) (ext_model << 4) | base_model else base_model;
    const level: u16 = if (family != 0) family else 6;
    return .{
        .level = level,
        .revision = (model << 8) | @as(u16, stepping),
        .family = level,
        .model = model,
        .stepping = stepping,
    };
}

pub fn cpuidRaw(leaf: u32, subleaf: u32) CpuIdRegs {
    if (builtin.cpu.arch != .x86_64) return .{};
    var eax: u32 = undefined;
    var ebx: u32 = undefined;
    var ecx: u32 = undefined;
    var edx: u32 = undefined;
    asm volatile ("cpuid"
        : [eax] "={eax}" (eax),
          [ebx] "={ebx}" (ebx),
          [ecx] "={ecx}" (ecx),
          [edx] "={edx}" (edx),
        : [in_eax] "{eax}" (leaf),
          [in_ecx] "{ecx}" (subleaf),
    );
    return .{ .eax = eax, .ebx = ebx, .ecx = ecx, .edx = edx };
}

pub fn xgetbv(xcr: u32) u64 {
    if (builtin.cpu.arch != .x86_64) return 0;
    var lo: u32 = undefined;
    var hi: u32 = undefined;
    asm volatile ("xgetbv"
        : [lo] "={eax}" (lo),
          [hi] "={edx}" (hi),
        : [xcr] "{ecx}" (xcr),
    );
    return (@as(u64, hi) << 32) | @as(u64, lo);
}

var g_cpu_probed = std.atomic.Value(u8).init(0);
var g_cpu_info: CpuIdFeatures = .{};

pub fn probeHostCpuInfo() CpuIdFeatures {
    if (g_cpu_probed.load(.acquire) == 2) return g_cpu_info;
    var info: CpuIdFeatures = .{ .xcr0 = 0 };
    if (builtin.cpu.arch == .x86_64) {
        const l0 = cpuidRaw(0, 0);
        info.max_basic_leaf = l0.eax;
        @memcpy(info.vendor_id[0..4], std.mem.asBytes(&l0.ebx));
        @memcpy(info.vendor_id[4..8], std.mem.asBytes(&l0.edx));
        @memcpy(info.vendor_id[8..12], std.mem.asBytes(&l0.ecx));

        const l1 = cpuidRaw(1, 0);
        const sig = parseCpuIdSignature(l1.eax);
        info.level = sig.level;
        info.revision = sig.revision;
        info.family = sig.family;
        info.model = sig.model;
        info.stepping = sig.stepping;
        info.leaf1_eax = l1.eax;
        info.leaf1_ebx = l1.ebx;
        info.leaf1_ecx = l1.ecx;
        info.leaf1_edx = l1.edx;

        if (l0.eax >= 7) {
            const l7 = cpuidRaw(7, 0);
            info.leaf7_ebx = l7.ebx;
            info.leaf7_ecx = l7.ecx;
            info.leaf7_edx = l7.edx;
            if (l7.eax >= 1) {
                const l7_1 = cpuidRaw(7, 1);
                info.leaf7_1_eax = l7_1.eax;
            }
        }

        if (l0.eax >= 0x16) {
            const l16 = cpuidRaw(0x16, 0);
            info.leaf16_base_mhz = @truncate(l16.eax & 0xFFFF);
            info.leaf16_max_mhz = @truncate(l16.ebx & 0xFFFF);
            info.leaf16_bus_mhz = @truncate(l16.ecx & 0xFFFF);
        }

        if (l0.eax >= 0x1A) {
            const l1a = cpuidRaw(0x1A, 0);
            info.leaf1a_core_type = @truncate(l1a.eax >> 24);
            info.leaf1a_native_model_id = l1a.eax & 0x00FF_FFFF;
        }

        const le0 = cpuidRaw(0x80000000, 0);
        info.max_ext_leaf = le0.eax;
        if (le0.eax >= 0x80000001) {
            const le1 = cpuidRaw(0x80000001, 0);
            info.ext1_ecx = le1.ecx;
            info.ext1_edx = le1.edx;
        }

        if ((l1.ecx & (1 << 27)) != 0) {
            info.xcr0 = xgetbv(0);
        }
    }
    g_cpu_info = info;
    g_cpu_probed.store(2, .release);
    return g_cpu_info;
}

pub fn evalProcessorFeature(cpu: CpuIdFeatures, feature: u32) i32 {
    return switch (feature) {
        6 => if ((cpu.leaf1_edx & (1 << 25)) != 0) 1 else 0, // PF_XMMI_INSTRUCTIONS_AVAILABLE (SSE)
        8 => if ((cpu.leaf1_edx & (1 << 4)) != 0) 1 else 0, // PF_RDTSC_INSTRUCTION_AVAILABLE
        10 => if ((cpu.leaf1_edx & (1 << 26)) != 0) 1 else 0, // PF_XMMI64_INSTRUCTIONS_AVAILABLE (SSE2)
        12 => 1, // PF_NX_ENABLED
        13 => if ((cpu.leaf1_ecx & (1 << 0)) != 0) 1 else 0, // PF_SSE3_INSTRUCTIONS_AVAILABLE
        14 => if ((cpu.leaf1_ecx & (1 << 13)) != 0) 1 else 0, // PF_COMPARE_EXCHANGE128
        17 => if (cpu.hasOsXSave()) 1 else 0, // PF_XSAVE_ENABLED
        23 => 1, // PF_FASTFAIL_AVAILABLE
        32 => if ((cpu.ext1_edx & (1 << 27)) != 0) 1 else 0, // PF_RDTSCP_INSTRUCTION_AVAILABLE
        36 => if ((cpu.leaf1_ecx & (1 << 9)) != 0) 1 else 0, // PF_SSSE3_INSTRUCTIONS_AVAILABLE
        37 => if ((cpu.leaf1_ecx & (1 << 19)) != 0) 1 else 0, // PF_SSE4_1_INSTRUCTIONS_AVAILABLE
        38 => if ((cpu.leaf1_ecx & (1 << 20)) != 0) 1 else 0, // PF_SSE4_2_INSTRUCTIONS_AVAILABLE
        39 => if ((cpu.leaf1_ecx & (1 << 28)) != 0 and cpu.hasAvxOsState()) 1 else 0, // PF_AVX_INSTRUCTIONS_AVAILABLE
        40 => if ((cpu.leaf7_ebx & (1 << 5)) != 0 and cpu.hasAvxOsState()) 1 else 0, // PF_AVX2_INSTRUCTIONS_AVAILABLE
        41 => if ((cpu.leaf7_ebx & (1 << 16)) != 0 and cpu.hasAvx512OsState()) 1 else 0, // PF_AVX512F_INSTRUCTIONS_AVAILABLE
        else => 0,
    };
}

pub fn getEnabledXStateFeatures(cpu: CpuIdFeatures) u64 {
    if (cpu.hasOsXSave() and cpu.xcr0 != 0) {
        var mask: u64 = cpu.xcr0 & (XSTATE_MASK_LEGACY_FLOATING_POINT | XSTATE_MASK_LEGACY_SSE);
        if (cpu.hasAvxOsState() and (cpu.leaf1_ecx & (1 << 28)) != 0) {
            mask |= XSTATE_MASK_AVX;
        }
        if (cpu.hasAvx512OsState() and (cpu.leaf7_ebx & (1 << 16)) != 0) {
            mask |= XSTATE_MASK_AVX512;
        }
        return mask;
    }
    var base_mask: u64 = 0;
    if ((cpu.leaf1_edx & (1 << 0)) != 0) base_mask |= XSTATE_MASK_LEGACY_FLOATING_POINT;
    if ((cpu.leaf1_edx & (1 << 25)) != 0) base_mask |= XSTATE_MASK_LEGACY_SSE;
    return base_mask;
}

// ============================================================================
// Linux Sysfs CPU Topology Representation & Parser
// ============================================================================

pub const LogicalCpu = struct {
    id: u8 = 0,
    core_id: u16 = 0,
    package_id: u16 = 0,
    numa_node: u8 = 0,
    cluster_id: u16 = 0,
    thread_siblings_mask: u64 = 0,
    efficiency_class: u8 = 0,
    scheduling_class: u8 = 128,
    llc_index: u8 = 0,
    core_index: u8 = 0,
    online: bool = false,
};

pub const CoreEntry = struct {
    mask: u64 = 0,
    flags: u8 = 0,
    efficiency_class: u8 = 0,
    package_id: u16 = 0,
};

pub const CacheEntry = struct {
    level: u8 = 1,
    cache_type: u32 = CACHE_DATA,
    associativity: u8 = 8,
    line_size: u16 = 64,
    size_bytes: u32 = 32768,
    shared_mask: u64 = 0,
};

pub const PackageEntry = struct {
    package_id: u16 = 0,
    mask: u64 = 0,
};

pub const NumaNodeEntry = struct {
    node_id: u32 = 0,
    mask: u64 = 0,
};

pub const Topology = struct {
    cpus: [MAX_CPUS]LogicalCpu = @splat(.{}),
    logical_count: u32 = 0,
    all_online_mask: u64 = 0,
    is_hybrid: bool = false,

    cores: [MAX_CORES]CoreEntry = @splat(.{}),
    core_count: u32 = 0,

    caches: [MAX_CACHES]CacheEntry = @splat(.{}),
    cache_count: u32 = 0,

    packages: [MAX_PACKAGES]PackageEntry = @splat(.{}),
    package_count: u32 = 0,

    numa_nodes: [MAX_NUMA_NODES]NumaNodeEntry = @splat(.{}),
    numa_count: u32 = 0,

    pub fn logicalSlice(self: *const Topology) []const LogicalCpu {
        return self.cpus[0..self.logical_count];
    }

    pub fn coreSlice(self: *const Topology) []const CoreEntry {
        return self.cores[0..self.core_count];
    }

    pub fn cacheSlice(self: *const Topology) []const CacheEntry {
        return self.caches[0..self.cache_count];
    }

    pub fn packageSlice(self: *const Topology) []const PackageEntry {
        return self.packages[0..self.package_count];
    }

    pub fn numaSlice(self: *const Topology) []const NumaNodeEntry {
        return self.numa_nodes[0..self.numa_count];
    }
};

pub fn parseCpuList(text: []const u8) u64 {
    const trimmed = std.mem.trim(u8, text, " \t\r\n");
    if (trimmed.len == 0) return 0;
    var mask: u64 = 0;
    var it = std.mem.splitScalar(u8, trimmed, ',');
    while (it.next()) |part_raw| {
        const part = std.mem.trim(u8, part_raw, " \t");
        if (part.len == 0) continue;
        if (std.mem.indexOfScalar(u8, part, '-')) |dash| {
            const start = std.fmt.parseInt(u32, part[0..dash], 10) catch continue;
            const end = std.fmt.parseInt(u32, part[dash + 1 ..], 10) catch continue;
            if (start > end) continue;
            var cpu = start;
            while (cpu <= end and cpu < MAX_CPUS) : (cpu += 1) {
                mask |= @as(u64, 1) << @intCast(cpu);
            }
        } else {
            const cpu = std.fmt.parseInt(u32, part, 10) catch continue;
            if (cpu < MAX_CPUS) {
                mask |= @as(u64, 1) << @intCast(cpu);
            }
        }
    }
    return mask;
}

pub fn parseCacheSize(text: []const u8) u32 {
    const trimmed = std.mem.trim(u8, text, " \t\r\n");
    if (trimmed.len == 0) return 0;
    const last = trimmed[trimmed.len - 1];
    var mult: u64 = 1;
    var num_str = trimmed;
    if (last == 'K' or last == 'k') {
        mult = 1024;
        num_str = trimmed[0 .. trimmed.len - 1];
    } else if (last == 'M' or last == 'm') {
        mult = 1024 * 1024;
        num_str = trimmed[0 .. trimmed.len - 1];
    } else if (last == 'G' or last == 'g') {
        mult = 1024 * 1024 * 1024;
        num_str = trimmed[0 .. trimmed.len - 1];
    }
    const val = std.fmt.parseInt(u64, num_str, 10) catch return 0;
    return @intCast(@min(val *| mult, std.math.maxInt(u32)));
}

pub fn parseCacheType(text: []const u8) u32 {
    const trimmed = std.mem.trim(u8, text, " \t\r\n");
    if (std.ascii.eqlIgnoreCase(trimmed, "Unified")) return CACHE_UNIFIED;
    if (std.ascii.eqlIgnoreCase(trimmed, "Instruction")) return CACHE_INSTRUCTION;
    if (std.ascii.eqlIgnoreCase(trimmed, "Data")) return CACHE_DATA;
    if (std.ascii.eqlIgnoreCase(trimmed, "Trace")) return CACHE_TRACE;
    return CACHE_UNIFIED;
}

fn readSmallFile(path_z: [*:0]const u8, buf: []u8) ?[]const u8 {
    if (builtin.os.tag != .linux) return null;
    const O_RDONLY: usize = 0;
    const O_CLOEXEC: usize = 0o2000000;
    const rc = std.os.linux.syscall3(.openat, @as(usize, @bitCast(@as(isize, -100))), @intFromPtr(path_z), O_RDONLY | O_CLOEXEC);
    if (std.os.linux.errno(rc) != .SUCCESS) return null;
    const fd: i32 = @intCast(rc);
    defer _ = std.os.linux.syscall1(.close, @as(usize, @intCast(fd)));
    const nrc = std.os.linux.syscall3(.read, @as(usize, @intCast(fd)), @intFromPtr(buf.ptr), buf.len);
    if (std.os.linux.errno(nrc) != .SUCCESS) return null;
    return buf[0..nrc];
}

fn pathExistsLinux(path_z: [*:0]const u8) bool {
    if (builtin.os.tag != .linux) return false;
    const rc = std.os.linux.syscall3(.faccessat, @as(usize, @bitCast(@as(isize, -100))), @intFromPtr(path_z), 0);
    return std.os.linux.errno(rc) == .SUCCESS;
}

fn bufPrintZ(buf: []u8, comptime fmt: []const u8, args: anytype) ?[:0]const u8 {
    if (buf.len == 0) return null;
    const s = std.fmt.bufPrint(buf[0 .. buf.len - 1], fmt, args) catch return null;
    buf[s.len] = 0;
    return buf[0..s.len :0];
}

fn readSysfsStr(buf: []u8, comptime fmt: []const u8, args: anytype) ?[]const u8 {
    var path_buf: [512]u8 = undefined;
    const path_z = bufPrintZ(&path_buf, fmt, args) orelse return null;
    return readSmallFile(path_z.ptr, buf);
}

fn readSysfsU32(comptime fmt: []const u8, args: anytype) ?u32 {
    var buf: [64]u8 = undefined;
    const s = readSysfsStr(&buf, fmt, args) orelse return null;
    const trimmed = std.mem.trim(u8, s, " \t\r\n");
    return std.fmt.parseInt(u32, trimmed, 10) catch null;
}

fn addUniqueCache(topo: *Topology, entry: CacheEntry) void {
    if (entry.shared_mask == 0 or entry.size_bytes == 0) return;
    for (topo.caches[0..topo.cache_count]) |existing| {
        if (existing.level == entry.level and
            existing.cache_type == entry.cache_type and
            existing.shared_mask == entry.shared_mask)
        {
            return;
        }
    }
    if (topo.cache_count < MAX_CACHES) {
        topo.caches[topo.cache_count] = entry;
        topo.cache_count += 1;
    }
}

pub fn parseFromSysfs(sysfs_root: []const u8, fallback_cpu_count: u32) Topology {
    var topo = Topology{};
    var tmp: [256]u8 = undefined;

    // Detect Intel 12th-15th Gen hybrid P-core / E-core PMU masks.
    const p_core_mask: u64 = if (readSysfsStr(&tmp, "{s}/devices/cpu_core/cpus", .{sysfs_root})) |s| parseCpuList(s) else 0;
    const e_core_mask: u64 = if (readSysfsStr(&tmp, "{s}/devices/cpu_atom/cpus", .{sysfs_root})) |s| parseCpuList(s) else 0;
    topo.is_hybrid = (p_core_mask != 0 and e_core_mask != 0);

    // Tell Windows which cores are the beefy P-cores and which are the little E-core gremlins living in the walls, otherwise some DX12 engine is gonna schedule its main render thread on an Atom core and run like hot ass.
    var cpu_idx: u32 = 0;
    while (cpu_idx < MAX_CPUS) : (cpu_idx += 1) {
        var dir_buf: [512]u8 = undefined;
        const cpu_dir_z = bufPrintZ(&dir_buf, "{s}/devices/system/cpu/cpu{d}/topology", .{ sysfs_root, cpu_idx }) orelse continue;
        if (!pathExistsLinux(cpu_dir_z.ptr)) continue;

        if (readSysfsU32("{s}/devices/system/cpu/cpu{d}/online", .{ sysfs_root, cpu_idx })) |on| {
            if (on == 0) continue;
        }

        const core_id: u16 = @intCast(readSysfsU32("{s}/devices/system/cpu/cpu{d}/topology/core_id", .{ sysfs_root, cpu_idx }) orelse cpu_idx);
        const pkg_id: u16 = @intCast(readSysfsU32("{s}/devices/system/cpu/cpu{d}/topology/physical_package_id", .{ sysfs_root, cpu_idx }) orelse 0);
        const cluster_id: u16 = @intCast(readSysfsU32("{s}/devices/system/cpu/cpu{d}/topology/cluster_id", .{ sysfs_root, cpu_idx }) orelse 0);

        const bit: u64 = @as(u64, 1) << @intCast(cpu_idx);
        var sib_mask: u64 = if (readSysfsStr(&tmp, "{s}/devices/system/cpu/cpu{d}/topology/thread_siblings_list", .{ sysfs_root, cpu_idx })) |s|
            parseCpuList(s)
        else
            bit;
        if (sib_mask == 0) sib_mask = bit;

        var numa_node: u8 = 0;
        var n_idx: u32 = 0;
        while (n_idx < MAX_NUMA_NODES) : (n_idx += 1) {
            const node_z = bufPrintZ(&dir_buf, "{s}/devices/system/cpu/cpu{d}/node{d}", .{ sysfs_root, cpu_idx, n_idx }) orelse break;
            if (pathExistsLinux(node_z.ptr)) {
                numa_node = @intCast(n_idx);
                break;
            }
        }

        const eff_class: u8 = if (topo.is_hybrid)
            (if ((p_core_mask & bit) != 0) 1 else 0)
        else
            0;
        const sched_class: u8 = if (topo.is_hybrid)
            (if (eff_class == 1) 128 else 64)
        else
            128;

        topo.cpus[topo.logical_count] = .{
            .id = @intCast(cpu_idx),
            .core_id = core_id,
            .package_id = pkg_id,
            .numa_node = numa_node,
            .cluster_id = cluster_id,
            .thread_siblings_mask = sib_mask,
            .efficiency_class = eff_class,
            .scheduling_class = sched_class,
            .online = true,
        };
        topo.logical_count += 1;
        topo.all_online_mask |= bit;

        // Parse L1/L2/L3 cache descriptors (supports both shared L3 and AMD X3D dual-CCD V-Cache domains).
        var c_idx: u32 = 0;
        while (c_idx < 8) : (c_idx += 1) {
            const level = readSysfsU32("{s}/devices/system/cpu/cpu{d}/cache/index{d}/level", .{ sysfs_root, cpu_idx, c_idx }) orelse break;
            const ctype_str = readSysfsStr(&tmp, "{s}/devices/system/cpu/cpu{d}/cache/index{d}/type", .{ sysfs_root, cpu_idx, c_idx }) orelse "Unified";
            const ctype = parseCacheType(ctype_str);
            const size_str = readSysfsStr(&tmp, "{s}/devices/system/cpu/cpu{d}/cache/index{d}/size", .{ sysfs_root, cpu_idx, c_idx }) orelse "32K";
            const size_bytes = parseCacheSize(size_str);
            const line_size: u16 = @intCast(readSysfsU32("{s}/devices/system/cpu/cpu{d}/cache/index{d}/coherency_line_size", .{ sysfs_root, cpu_idx, c_idx }) orelse 64);
            const ways_raw = readSysfsU32("{s}/devices/system/cpu/cpu{d}/cache/index{d}/ways_of_associativity", .{ sysfs_root, cpu_idx, c_idx }) orelse 8;
            const ways: u8 = if (ways_raw == 0 or ways_raw > 0xFF) 0xFF else @intCast(ways_raw);
            const shared_mask = if (readSysfsStr(&tmp, "{s}/devices/system/cpu/cpu{d}/cache/index{d}/shared_cpu_list", .{ sysfs_root, cpu_idx, c_idx })) |s|
                parseCpuList(s)
            else
                sib_mask;

            addUniqueCache(&topo, .{
                .level = @intCast(@min(level, 0xFF)),
                .cache_type = ctype,
                .associativity = ways,
                .line_size = line_size,
                .size_bytes = size_bytes,
                .shared_mask = shared_mask,
            });
        }
    }

    if (topo.logical_count == 0) {
        return buildFallbackTopology(fallback_cpu_count);
    }

    // Clamp sibling and cache masks to online CPUs, then aggregate physical cores, packages, and NUMA nodes.
    for (topo.cpus[0..topo.logical_count]) |*cpu| {
        const bit = @as(u64, 1) << @intCast(cpu.id);
        cpu.thread_siblings_mask = (cpu.thread_siblings_mask & topo.all_online_mask) | bit;

        // Deduplicate physical cores by sibling mask.
        var found_core: ?u8 = null;
        for (topo.cores[0..topo.core_count], 0..) |core, ci| {
            if (core.mask == cpu.thread_siblings_mask) {
                found_core = @intCast(ci);
                break;
            }
        }
        if (found_core) |ci| {
            cpu.core_index = ci;
        } else if (topo.core_count < MAX_CORES) {
            const ci: u8 = @intCast(topo.core_count);
            topo.cores[topo.core_count] = .{
                .mask = cpu.thread_siblings_mask,
                .flags = if (@popCount(cpu.thread_siblings_mask) > 1) LTP_PC_SMT else 0,
                .efficiency_class = cpu.efficiency_class,
                .package_id = cpu.package_id,
            };
            topo.core_count += 1;
            cpu.core_index = ci;
        }

        // Aggregate packages.
        var pkg_found = false;
        for (topo.packages[0..topo.package_count]) |*pkg| {
            if (pkg.package_id == cpu.package_id) {
                pkg.mask |= bit;
                pkg_found = true;
                break;
            }
        }
        if (!pkg_found and topo.package_count < MAX_PACKAGES) {
            topo.packages[topo.package_count] = .{ .package_id = cpu.package_id, .mask = bit };
            topo.package_count += 1;
        }

        // Aggregate NUMA nodes.
        var numa_found = false;
        for (topo.numa_nodes[0..topo.numa_count]) |*node| {
            if (node.node_id == cpu.numa_node) {
                node.mask |= bit;
                numa_found = true;
                break;
            }
        }
        if (!numa_found and topo.numa_count < MAX_NUMA_NODES) {
            topo.numa_nodes[topo.numa_count] = .{ .node_id = cpu.numa_node, .mask = bit };
            topo.numa_count += 1;
        }
    }

    // Clamp cache masks to online CPUs and assign LastLevelCacheIndex per logical CPU.
    var max_cache_level: u8 = 0;
    for (topo.caches[0..topo.cache_count]) |*c| {
        c.shared_mask &= topo.all_online_mask;
        if (c.shared_mask != 0 and c.level > max_cache_level) {
            max_cache_level = c.level;
        }
    }

    if (max_cache_level > 0) {
        var llc_masks: [MAX_CPUS]u64 = @splat(0);
        var llc_count: u8 = 0;
        for (topo.caches[0..topo.cache_count]) |c| {
            if (c.level != max_cache_level or c.shared_mask == 0) continue;
            var dup = false;
            for (llc_masks[0..llc_count]) |m| {
                if (m == c.shared_mask) {
                    dup = true;
                    break;
                }
            }
            if (!dup and llc_count < MAX_CPUS) {
                llc_masks[llc_count] = c.shared_mask;
                llc_count += 1;
            }
        }
        for (topo.cpus[0..topo.logical_count]) |*cpu| {
            const bit = @as(u64, 1) << @intCast(cpu.id);
            for (llc_masks[0..llc_count], 0..) |m, li| {
                if ((m & bit) != 0) {
                    cpu.llc_index = @intCast(li);
                    break;
                }
            }
        }
    } else {
        // Synthesize minimal L1d cache if sysfs cache hierarchy was absent.
        addUniqueCache(&topo, .{
            .level = 1,
            .cache_type = CACHE_DATA,
            .associativity = 8,
            .line_size = 64,
            .size_bytes = 32768,
            .shared_mask = topo.all_online_mask,
        });
    }

    return topo;
}

pub fn buildFallbackTopology(cpu_count_raw: u32) Topology {
    var topo = Topology{};
    const n: u32 = @max(@as(u32, 1), @min(cpu_count_raw, @as(u32, MAX_CPUS)));
    topo.logical_count = n;
    topo.core_count = n;
    topo.all_online_mask = if (n >= 64) std.math.maxInt(u64) else (@as(u64, 1) << @intCast(n)) - 1;
    for (0..n) |i| {
        const bit = @as(u64, 1) << @intCast(i);
        topo.cpus[i] = .{
            .id = @intCast(i),
            .core_id = @intCast(i),
            .package_id = 0,
            .numa_node = 0,
            .thread_siblings_mask = bit,
            .efficiency_class = 0,
            .scheduling_class = 128,
            .llc_index = 0,
            .core_index = @intCast(i),
            .online = true,
        };
        topo.cores[i] = .{
            .mask = bit,
            .flags = 0,
            .efficiency_class = 0,
            .package_id = 0,
        };
    }
    topo.packages[0] = .{ .package_id = 0, .mask = topo.all_online_mask };
    topo.package_count = 1;
    topo.numa_nodes[0] = .{ .node_id = 0, .mask = topo.all_online_mask };
    topo.numa_count = 1;
    topo.caches[0] = .{
        .level = 1,
        .cache_type = CACHE_DATA,
        .associativity = 8,
        .line_size = 64,
        .size_bytes = 32768,
        .shared_mask = topo.all_online_mask,
    };
    topo.cache_count = 1;
    return topo;
}

var g_topo_state = std.atomic.Value(u8).init(0);
var g_host_topo: Topology = .{};

fn fallbackOnlineCpuCount() u32 {
    if (getThreadAffinityMaskLinux(0)) |mask| {
        const n = @popCount(mask);
        if (n > 0) return @intCast(n);
    }
    return 4;
}

pub fn getHostTopology() *const Topology {
    if (g_topo_state.load(.acquire) == 2) return &g_host_topo;
    if (g_topo_state.cmpxchgStrong(0, 1, .acq_rel, .acquire) == null) {
        g_host_topo = parseFromSysfs("/sys", fallbackOnlineCpuCount());
        g_topo_state.store(2, .release);
        return &g_host_topo;
    }
    while (g_topo_state.load(.acquire) != 2) {
        std.atomic.spinLoopHint();
    }
    return &g_host_topo;
}

// ============================================================================
// Exact Win32 x86_64 Topology & CPU Set ABI Structures
// ============================================================================

pub const GroupAffinity = extern struct {
    Mask: u64 = 0,
    Group: u16 = 0,
    Reserved: [3]u16 = @splat(0),
};

pub const ProcessorRelationshipEx = extern struct {
    Relationship: u32 = RELATION_PROCESSOR_CORE,
    Size: u32 = 48,
    Flags: u8 = 0,
    EfficiencyClass: u8 = 0,
    Reserved: [20]u8 = @splat(0),
    GroupCount: u16 = 1,
    GroupMask: GroupAffinity = .{},
};

pub const NumaNodeRelationshipEx = extern struct {
    Relationship: u32 = RELATION_NUMA_NODE,
    Size: u32 = 48,
    NodeNumber: u32 = 0,
    Reserved: [18]u8 = @splat(0),
    GroupCount: u16 = 1,
    GroupMask: GroupAffinity = .{},
};

pub const CacheRelationshipEx = extern struct {
    Relationship: u32 = RELATION_CACHE,
    Size: u32 = 56,
    Level: u8 = 1,
    Associativity: u8 = 8,
    LineSize: u16 = 64,
    CacheSize: u32 = 32768,
    CacheType: u32 = CACHE_DATA,
    Reserved: [18]u8 = @splat(0),
    GroupCount: u16 = 1,
    GroupMask: GroupAffinity = .{},
};

pub const ProcessorGroupInfo = extern struct {
    MaximumProcessorCount: u8 = 0,
    ActiveProcessorCount: u8 = 0,
    Reserved: [38]u8 = @splat(0),
    ActiveProcessorMask: u64 = 0,
};

pub const GroupRelationshipEx = extern struct {
    Relationship: u32 = RELATION_GROUP,
    Size: u32 = 80,
    MaximumGroupCount: u16 = 1,
    ActiveGroupCount: u16 = 1,
    Reserved: [20]u8 = @splat(0),
    GroupInfo: ProcessorGroupInfo = .{},
};

pub const CacheDescriptorLegacy = extern struct {
    Level: u8 = 0,
    Associativity: u8 = 0,
    LineSize: u16 = 0,
    Size: u32 = 0,
    Type: u32 = 0,
};

pub const SystemLogicalProcessorInformation = extern struct {
    ProcessorMask: u64 = 0,
    Relationship: u32 = 0,
    _pad: u32 = 0,
    Data: [16]u8 = @splat(0),
};

pub const SystemCpuSetInformation = extern struct {
    Size: u32 = 32,
    Type: u32 = 0, // CpuSetInformation
    Id: u32 = 0,
    Group: u16 = 0,
    LogicalProcessorIndex: u8 = 0,
    CoreIndex: u8 = 0,
    LastLevelCacheIndex: u8 = 0,
    NumaNodeIndex: u8 = 0,
    EfficiencyClass: u8 = 0,
    AllFlags: u8 = 0,
    SchedulingClass: u8 = 0,
    Reserved: [3]u8 = @splat(0),
    AllocationTag: u64 = 0,
};

comptime {
    std.debug.assert(@sizeOf(GroupAffinity) == 16);
    std.debug.assert(@sizeOf(ProcessorRelationshipEx) == 48);
    std.debug.assert(@sizeOf(NumaNodeRelationshipEx) == 48);
    std.debug.assert(@sizeOf(CacheRelationshipEx) == 56);
    std.debug.assert(@sizeOf(GroupRelationshipEx) == 80);
    std.debug.assert(@sizeOf(SystemLogicalProcessorInformation) == 32);
    std.debug.assert(@sizeOf(SystemCpuSetInformation) == 32);
}

pub const WriteStatus = enum { ok, insufficient_buffer };

pub fn writeLogicalProcessorInfoEx(
    topo: *const Topology,
    rel_type: u32,
    buf_opt: ?[*]u8,
    ret_len: *u32,
) WriteStatus {
    var needed: u32 = 0;
    if (rel_type == RELATION_PROCESSOR_CORE or rel_type == RELATION_ALL) {
        needed += topo.core_count * @sizeOf(ProcessorRelationshipEx);
    }
    if (rel_type == RELATION_NUMA_NODE or rel_type == RELATION_ALL) {
        needed += topo.numa_count * @sizeOf(NumaNodeRelationshipEx);
    }
    if (rel_type == RELATION_CACHE or rel_type == RELATION_ALL) {
        needed += topo.cache_count * @sizeOf(CacheRelationshipEx);
    }
    if (rel_type == RELATION_PROCESSOR_PACKAGE or rel_type == RELATION_ALL) {
        needed += topo.package_count * @sizeOf(ProcessorRelationshipEx);
    }
    if (rel_type == RELATION_GROUP or rel_type == RELATION_ALL) {
        needed += @sizeOf(GroupRelationshipEx);
    }

    const avail = ret_len.*;
    ret_len.* = needed;
    if (buf_opt == null or avail < needed) {
        return .insufficient_buffer;
    }

    const dst = buf_opt.?;
    var off: usize = 0;

    if (rel_type == RELATION_PROCESSOR_CORE or rel_type == RELATION_ALL) {
        for (topo.coreSlice()) |core| {
            const rec = ProcessorRelationshipEx{
                .Relationship = RELATION_PROCESSOR_CORE,
                .Size = @sizeOf(ProcessorRelationshipEx),
                .Flags = core.flags,
                .EfficiencyClass = core.efficiency_class,
                .GroupCount = 1,
                .GroupMask = .{ .Mask = core.mask, .Group = 0 },
            };
            @memcpy(dst[off .. off + @sizeOf(ProcessorRelationshipEx)], std.mem.asBytes(&rec));
            off += @sizeOf(ProcessorRelationshipEx);
        }
    }

    if (rel_type == RELATION_NUMA_NODE or rel_type == RELATION_ALL) {
        for (topo.numaSlice()) |node| {
            const rec = NumaNodeRelationshipEx{
                .Relationship = RELATION_NUMA_NODE,
                .Size = @sizeOf(NumaNodeRelationshipEx),
                .NodeNumber = node.node_id,
                .GroupCount = 1,
                .GroupMask = .{ .Mask = node.mask, .Group = 0 },
            };
            @memcpy(dst[off .. off + @sizeOf(NumaNodeRelationshipEx)], std.mem.asBytes(&rec));
            off += @sizeOf(NumaNodeRelationshipEx);
        }
    }

    if (rel_type == RELATION_CACHE or rel_type == RELATION_ALL) {
        for (topo.cacheSlice()) |cache| {
            const rec = CacheRelationshipEx{
                .Relationship = RELATION_CACHE,
                .Size = @sizeOf(CacheRelationshipEx),
                .Level = cache.level,
                .Associativity = cache.associativity,
                .LineSize = cache.line_size,
                .CacheSize = cache.size_bytes,
                .CacheType = cache.cache_type,
                .GroupCount = 1,
                .GroupMask = .{ .Mask = cache.shared_mask, .Group = 0 },
            };
            @memcpy(dst[off .. off + @sizeOf(CacheRelationshipEx)], std.mem.asBytes(&rec));
            off += @sizeOf(CacheRelationshipEx);
        }
    }

    if (rel_type == RELATION_PROCESSOR_PACKAGE or rel_type == RELATION_ALL) {
        for (topo.packageSlice()) |pkg| {
            const rec = ProcessorRelationshipEx{
                .Relationship = RELATION_PROCESSOR_PACKAGE,
                .Size = @sizeOf(ProcessorRelationshipEx),
                .Flags = 0,
                .EfficiencyClass = 0,
                .GroupCount = 1,
                .GroupMask = .{ .Mask = pkg.mask, .Group = 0 },
            };
            @memcpy(dst[off .. off + @sizeOf(ProcessorRelationshipEx)], std.mem.asBytes(&rec));
            off += @sizeOf(ProcessorRelationshipEx);
        }
    }

    if (rel_type == RELATION_GROUP or rel_type == RELATION_ALL) {
        const ncpu: u8 = @intCast(@min(topo.logical_count, 64));
        const rec = GroupRelationshipEx{
            .Relationship = RELATION_GROUP,
            .Size = @sizeOf(GroupRelationshipEx),
            .MaximumGroupCount = 1,
            .ActiveGroupCount = 1,
            .GroupInfo = .{
                .MaximumProcessorCount = ncpu,
                .ActiveProcessorCount = ncpu,
                .ActiveProcessorMask = topo.all_online_mask,
            },
        };
        @memcpy(dst[off .. off + @sizeOf(GroupRelationshipEx)], std.mem.asBytes(&rec));
    }

    return .ok;
}

pub fn writeLogicalProcessorInfo(
    topo: *const Topology,
    buf_opt: ?[*]u8,
    ret_len: *u32,
) WriteStatus {
    const entry_sz: u32 = @sizeOf(SystemLogicalProcessorInformation);
    const total_entries: u32 = topo.core_count + topo.numa_count + topo.cache_count + topo.package_count;
    const needed: u32 = total_entries * entry_sz;

    const avail = ret_len.*;
    ret_len.* = needed;
    if (buf_opt == null or avail < needed) {
        return .insufficient_buffer;
    }

    const dst = buf_opt.?;
    var off: usize = 0;

    for (topo.coreSlice()) |core| {
        var rec = SystemLogicalProcessorInformation{
            .ProcessorMask = core.mask,
            .Relationship = RELATION_PROCESSOR_CORE,
        };
        rec.Data[0] = core.flags;
        @memcpy(dst[off .. off + entry_sz], std.mem.asBytes(&rec));
        off += entry_sz;
    }

    for (topo.numaSlice()) |node| {
        var rec = SystemLogicalProcessorInformation{
            .ProcessorMask = node.mask,
            .Relationship = RELATION_NUMA_NODE,
        };
        @memcpy(rec.Data[0..4], std.mem.asBytes(&node.node_id));
        @memcpy(dst[off .. off + entry_sz], std.mem.asBytes(&rec));
        off += entry_sz;
    }

    for (topo.cacheSlice()) |cache| {
        var rec = SystemLogicalProcessorInformation{
            .ProcessorMask = cache.shared_mask,
            .Relationship = RELATION_CACHE,
        };
        const cd = CacheDescriptorLegacy{
            .Level = cache.level,
            .Associativity = cache.associativity,
            .LineSize = cache.line_size,
            .Size = cache.size_bytes,
            .Type = cache.cache_type,
        };
        @memcpy(rec.Data[0..@sizeOf(CacheDescriptorLegacy)], std.mem.asBytes(&cd));
        @memcpy(dst[off .. off + entry_sz], std.mem.asBytes(&rec));
        off += entry_sz;
    }

    for (topo.packageSlice()) |pkg| {
        const rec = SystemLogicalProcessorInformation{
            .ProcessorMask = pkg.mask,
            .Relationship = RELATION_PROCESSOR_PACKAGE,
        };
        @memcpy(dst[off .. off + entry_sz], std.mem.asBytes(&rec));
        off += entry_sz;
    }

    return .ok;
}

pub fn writeSystemCpuSetInfo(
    topo: *const Topology,
    buf_opt: ?[*]u8,
    buf_len: u32,
    ret_len: *u32,
) WriteStatus {
    const entry_sz: u32 = @sizeOf(SystemCpuSetInformation);
    const needed: u32 = topo.logical_count * entry_sz;
    ret_len.* = needed;
    if (buf_opt == null or buf_len < needed) {
        return .insufficient_buffer;
    }

    const dst = buf_opt.?;
    var off: usize = 0;
    for (topo.logicalSlice()) |cpu| {
        const rec = SystemCpuSetInformation{
            .Size = entry_sz,
            .Type = 0,
            .Id = CPU_SET_ID_BASE + @as(u32, cpu.id),
            .Group = 0,
            .LogicalProcessorIndex = cpu.id,
            .CoreIndex = cpu.core_index,
            .LastLevelCacheIndex = cpu.llc_index,
            .NumaNodeIndex = cpu.numa_node,
            .EfficiencyClass = cpu.efficiency_class,
            .AllFlags = 0,
            .SchedulingClass = cpu.scheduling_class,
            .AllocationTag = 0,
        };
        @memcpy(dst[off .. off + entry_sz], std.mem.asBytes(&rec));
        off += entry_sz;
    }
    return .ok;
}

pub fn cpuSetIdsToMask(topo: *const Topology, ids: []const u32) ?u64 {
    if (ids.len == 0) return topo.all_online_mask;
    var mask: u64 = 0;
    for (ids) |id| {
        var matched = false;
        for (topo.logicalSlice()) |cpu| {
            if (id == CPU_SET_ID_BASE + @as(u32, cpu.id) or id == @as(u32, cpu.id)) {
                mask |= @as(u64, 1) << @intCast(cpu.id);
                matched = true;
                break;
            }
        }
        if (!matched) return null;
    }
    return mask;
}

// ============================================================================
// Real Linux Affinity & Current CPU Syscalls
// ============================================================================

const CPU_SET_WORDS = 16; // 128 bytes = 1024 CPUs (standard glibc/Linux cpu_set_t)

pub fn getThreadAffinityMaskLinux(tid: i32) ?u64 {
    if (builtin.os.tag != .linux) return null;
    var set: [CPU_SET_WORDS]u64 = @splat(0);
    const rc = std.os.linux.syscall3(
        .sched_getaffinity,
        @as(usize, @bitCast(@as(isize, tid))),
        @sizeOf(@TypeOf(set)),
        @intFromPtr(&set),
    );
    if (std.os.linux.errno(rc) != .SUCCESS) return null;
    return set[0];
}

pub fn setThreadAffinityMaskLinux(tid: i32, mask: u64) bool {
    if (builtin.os.tag != .linux) return true;
    if (mask == 0) return false;
    var set: [CPU_SET_WORDS]u64 = @splat(0);
    set[0] = mask;
    const rc = std.os.linux.syscall3(
        .sched_setaffinity,
        @as(usize, @bitCast(@as(isize, tid))),
        @sizeOf(@TypeOf(set)),
        @intFromPtr(&set),
    );
    return std.os.linux.errno(rc) == .SUCCESS;
}

pub fn getCurrentCpuLinux() u32 {
    if (builtin.os.tag != .linux) return 0;
    var cpu: u32 = 0;
    const rc = std.os.linux.syscall3(.getcpu, @intFromPtr(&cpu), 0, 0);
    if (std.os.linux.errno(rc) != .SUCCESS) return 0;
    return cpu;
}

const CURRENT_THREAD_PSEUDO_HANDLE: usize = std.math.maxInt(usize) - 1; // (HANDLE)-2

var g_process_default_cpuset_mask = std.atomic.Value(u64).init(0);

pub fn setThreadAffinityMask(h_thread: usize, mask: usize) ?usize {
    if (mask == 0) return null;
    const topo = getHostTopology();
    const allowed: u64 = getThreadAffinityMaskLinux(0) orelse topo.all_online_mask;
    const prev_mask: usize = @truncate(allowed);

    const req64: u64 = @intCast(mask);
    const effective = req64 & topo.all_online_mask;
    if (effective == 0) return null;

    // Apply to calling thread via Linux sched_setaffinity(0, ...) when targeting the current thread
    // (or pseudo-handle -2 / 0 / OpenThread stub 0x4F10).
    if (h_thread == 0 or h_thread == CURRENT_THREAD_PSEUDO_HANDLE or h_thread == 0x4F10) {
        _ = setThreadAffinityMaskLinux(0, effective);
    }
    return if (prev_mask != 0) prev_mask else 1;
}

pub fn getProcessAffinityMask(proc_mask: ?*usize, sys_mask: ?*usize) bool {
    const topo = getHostTopology();
    const s_mask: u64 = if (topo.all_online_mask != 0) topo.all_online_mask else 1;
    const raw_proc: u64 = getThreadAffinityMaskLinux(0) orelse s_mask;
    const p_mask: u64 = if ((raw_proc & s_mask) != 0) (raw_proc & s_mask) else s_mask;
    if (proc_mask) |pm| pm.* = @truncate(p_mask);
    if (sys_mask) |sm| sm.* = @truncate(s_mask);
    return true;
}

pub fn setProcessDefaultCpuSets(ids_opt: ?[*]const u32, count: u32) bool {
    const topo = getHostTopology();
    if (ids_opt == null or count == 0) {
        g_process_default_cpuset_mask.store(topo.all_online_mask, .release);
        _ = setThreadAffinityMaskLinux(0, topo.all_online_mask);
        return true;
    }
    const mask = cpuSetIdsToMask(topo, ids_opt.?[0..count]) orelse return false;
    if (mask == 0) return false;
    g_process_default_cpuset_mask.store(mask, .release);
    _ = setThreadAffinityMaskLinux(0, mask);
    return true;
}

pub fn setThreadSelectedCpuSets(h_thread: usize, ids_opt: ?[*]const u32, count: u32) bool {
    const topo = getHostTopology();
    const target_mask: u64 = if (ids_opt == null or count == 0) blk: {
        const proc_def = g_process_default_cpuset_mask.load(.acquire);
        break :blk if (proc_def != 0) proc_def else topo.all_online_mask;
    } else (cpuSetIdsToMask(topo, ids_opt.?[0..count]) orelse return false);

    if (target_mask == 0) return false;
    if (h_thread == 0 or h_thread == CURRENT_THREAD_PSEUDO_HANDLE or h_thread == 0x4F10) {
        _ = setThreadAffinityMaskLinux(0, target_mask);
    }
    return true;
}

// ============================================================================
// Unit Tests
// ============================================================================

fn writeTestFile(dir: std.Io.Dir, rel_path: []const u8, contents: []const u8) !void {
    if (std.fs.path.dirname(rel_path)) |parent| {
        try dir.createDirPath(std.testing.io, parent);
    }
    try dir.writeFile(std.testing.io, .{ .sub_path = rel_path, .data = contents });
}

test "cpu_topology XGETBV(0) gates AVX, AVX2, AVX-512 and GetEnabledXStateFeatures" {
    const base_hw = CpuIdFeatures{
        .vendor_id = "GenuineIntel".*,
        .leaf1_ecx = (1 << 0) | (1 << 9) | (1 << 13) | (1 << 19) | (1 << 20) | (1 << 27) | (1 << 28),
        .leaf1_edx = (1 << 0) | (1 << 4) | (1 << 25) | (1 << 26),
        .leaf7_ebx = (1 << 5) | (1 << 16) | (1 << 29),
        .leaf7_edx = (1 << 15),
        .leaf7_1_eax = (1 << 4),
        .leaf16_base_mhz = 3200,
        .leaf16_max_mhz = 6000,
        .leaf16_bus_mhz = 100,
        .leaf1a_core_type = CORE_TYPE_CORE,
        .ext1_edx = (1 << 27),
        .xcr0 = 0x3, // OS enabled x87 + SSE only, NOT AVX!
    };

    // Without XCR0 AVX bit (0x6), AVX/AVX2/AVX-512 MUST report 0 even though CPUID advertises them.
    try std.testing.expectEqual(@as(i32, 1), evalProcessorFeature(base_hw, 38)); // SSE4.2
    try std.testing.expectEqual(@as(i32, 0), evalProcessorFeature(base_hw, 39)); // AVX gated
    try std.testing.expectEqual(@as(i32, 0), evalProcessorFeature(base_hw, 40)); // AVX2 gated
    try std.testing.expectEqual(@as(i32, 0), evalProcessorFeature(base_hw, 41)); // AVX-512 gated
    try std.testing.expectEqual(@as(u64, 0x3), getEnabledXStateFeatures(base_hw));
    try std.testing.expect(!base_hw.hasAvxVnni());

    // With XCR0 = 0x7 (x87 + SSE + AVX), AVX and AVX2 are enabled; AVX-512 remains gated.
    var avx_hw = base_hw;
    avx_hw.xcr0 = 0x7;
    try std.testing.expectEqual(@as(i32, 1), evalProcessorFeature(avx_hw, 39));
    try std.testing.expectEqual(@as(i32, 1), evalProcessorFeature(avx_hw, 40));
    try std.testing.expectEqual(@as(i32, 0), evalProcessorFeature(avx_hw, 41));
    try std.testing.expectEqual(@as(u64, 0x7), getEnabledXStateFeatures(avx_hw));
    try std.testing.expect(avx_hw.hasAvxVnni());
    try std.testing.expect(avx_hw.hasShaNi());
    try std.testing.expect(avx_hw.isHybrid());

    // With XCR0 = 0xE7 (AVX-512 opmask + ZMM_Hi256 + Hi16_ZMM), AVX-512F is enabled.
    var avx512_hw = base_hw;
    avx512_hw.xcr0 = 0xE7;
    try std.testing.expectEqual(@as(i32, 1), evalProcessorFeature(avx512_hw, 41));
    try std.testing.expectEqual(@as(u64, 0xE7), getEnabledXStateFeatures(avx512_hw));
}

test "cpu_topology cpulist, cache size, and cache type parsers" {
    try std.testing.expectEqual(@as(u64, 0x0000_0000_0000_00FF), parseCpuList("0-7\n"));
    try std.testing.expectEqual(@as(u64, (1 << 0) | (1 << 8)), parseCpuList("0,8"));
    try std.testing.expectEqual(@as(u64, 0x00FF_00FF), parseCpuList("0-7,16-23"));
    try std.testing.expectEqual(@as(u32, 32 * 1024), parseCacheSize("32K\n"));
    try std.testing.expectEqual(@as(u32, 96 * 1024 * 1024), parseCacheSize("98304K"));
    try std.testing.expectEqual(@as(u32, 32 * 1024 * 1024), parseCacheSize("32M"));
    try std.testing.expectEqual(CACHE_DATA, parseCacheType("Data\n"));
    try std.testing.expectEqual(CACHE_INSTRUCTION, parseCacheType("Instruction"));
    try std.testing.expectEqual(CACHE_UNIFIED, parseCacheType("Unified"));
}

test "cpu_topology synthetic Intel Kaby Lake 7700K (4C/8T) homogeneous sysfs" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var root_buf: [256]u8 = undefined;
    const root_path = try std.fmt.bufPrint(&root_buf, ".zig-cache/tmp/{s}", .{tmp.sub_path});

    // 4 physical cores, 2 threads each: (0,4), (1,5), (2,6), (3,7), shared 8 MiB L3.
    var pbuf: [256]u8 = undefined;
    var vbuf: [64]u8 = undefined;
    for (0..8) |cpu| {
        const core = cpu % 4;
        const sib = try std.fmt.bufPrint(&vbuf, "{d},{d}\n", .{ core, core + 4 });
        const cid = try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/topology/core_id", .{cpu});
        var cval: [16]u8 = undefined;
        try writeTestFile(tmp.dir, cid, try std.fmt.bufPrint(&cval, "{d}\n", .{core}));
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/topology/physical_package_id", .{cpu}), "0\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/topology/thread_siblings_list", .{cpu}), sib);
        // L1d 32K, L2 256K, L3 8192K shared across 0-7
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index0/level", .{cpu}), "1\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index0/type", .{cpu}), "Data\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index0/size", .{cpu}), "32K\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index0/shared_cpu_list", .{cpu}), sib);
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index1/level", .{cpu}), "2\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index1/type", .{cpu}), "Unified\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index1/size", .{cpu}), "256K\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index1/shared_cpu_list", .{cpu}), sib);
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index2/level", .{cpu}), "3\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index2/type", .{cpu}), "Unified\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index2/size", .{cpu}), "8192K\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index2/shared_cpu_list", .{cpu}), "0-7\n");
    }

    const topo = parseFromSysfs(root_path, 4);
    try std.testing.expect(!topo.is_hybrid);
    try std.testing.expectEqual(@as(u32, 8), topo.logical_count);
    try std.testing.expectEqual(@as(u32, 4), topo.core_count);
    for (topo.coreSlice()) |core| {
        try std.testing.expectEqual(LTP_PC_SMT, core.flags);
        try std.testing.expectEqual(@as(u8, 0), core.efficiency_class);
        try std.testing.expectEqual(@as(u32, 2), @popCount(core.mask));
    }
    // 4 L1d + 4 L2 + 1 L3 = 9 unique caches
    try std.testing.expectEqual(@as(u32, 9), topo.cache_count);
}

test "cpu_topology synthetic Intel Raptor Lake Hybrid (8P+16E) EfficiencyClass" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var root_buf: [256]u8 = undefined;
    const root_path = try std.fmt.bufPrint(&root_buf, ".zig-cache/tmp/{s}", .{tmp.sub_path});

    // 8 P-cores (CPUs 0-15, SMT pairs (0,1),(2,3)...(14,15)) + 16 E-cores (CPUs 16-31, no SMT)
    try writeTestFile(tmp.dir, "devices/cpu_core/cpus", "0-15\n");
    try writeTestFile(tmp.dir, "devices/cpu_atom/cpus", "16-31\n");

    var pbuf: [256]u8 = undefined;
    var vbuf: [64]u8 = undefined;
    for (0..32) |cpu| {
        const is_p = cpu < 16;
        const core_id = if (is_p) (cpu / 2) else (8 + (cpu - 16));
        const sib = if (is_p)
            try std.fmt.bufPrint(&vbuf, "{d},{d}\n", .{ (cpu / 2) * 2, (cpu / 2) * 2 + 1 })
        else
            try std.fmt.bufPrint(&vbuf, "{d}\n", .{cpu});
        var cval: [16]u8 = undefined;
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/topology/core_id", .{cpu}), try std.fmt.bufPrint(&cval, "{d}\n", .{core_id}));
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/topology/physical_package_id", .{cpu}), "0\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/topology/thread_siblings_list", .{cpu}), sib);
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index0/level", .{cpu}), "3\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index0/type", .{cpu}), "Unified\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index0/size", .{cpu}), "36864K\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index0/shared_cpu_list", .{cpu}), "0-31\n");
    }

    const topo = parseFromSysfs(root_path, 4);
    try std.testing.expect(topo.is_hybrid);
    try std.testing.expectEqual(@as(u32, 32), topo.logical_count);
    try std.testing.expectEqual(@as(u32, 24), topo.core_count); // 8 P + 16 E

    var p_cores: u32 = 0;
    var e_cores: u32 = 0;
    for (topo.coreSlice()) |core| {
        if (core.efficiency_class == 1) {
            p_cores += 1;
            try std.testing.expectEqual(LTP_PC_SMT, core.flags);
        } else {
            e_cores += 1;
            try std.testing.expectEqual(@as(u8, 0), core.flags);
        }
    }
    try std.testing.expectEqual(@as(u32, 8), p_cores);
    try std.testing.expectEqual(@as(u32, 16), e_cores);

    // Verify GetSystemCpuSetInformation serialization
    var cs_buf: [32 * @sizeOf(SystemCpuSetInformation)]u8 align(8) = undefined;
    var ret_len: u32 = 0;
    try std.testing.expectEqual(WriteStatus.ok, writeSystemCpuSetInfo(&topo, &cs_buf, cs_buf.len, &ret_len));
    try std.testing.expectEqual(@as(u32, 32 * 32), ret_len);
    const sets: [*]const SystemCpuSetInformation = @ptrCast(&cs_buf);
    try std.testing.expectEqual(@as(u8, 1), sets[0].EfficiencyClass); // P-core thread 0
    try std.testing.expectEqual(@as(u8, 128), sets[0].SchedulingClass);
    try std.testing.expectEqual(@as(u8, 0), sets[16].EfficiencyClass); // E-core thread 16
    try std.testing.expectEqual(@as(u8, 64), sets[16].SchedulingClass);
}

test "cpu_topology synthetic AMD Ryzen 9 7950X3D dual-CCD V-Cache L3 domains" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var root_buf: [256]u8 = undefined;
    const root_path = try std.fmt.bufPrint(&root_buf, ".zig-cache/tmp/{s}", .{tmp.sub_path});

    // 16C/32T: CCD0 = CPUs 0-7 + 16-23 (96 MiB 3D V-Cache), CCD1 = CPUs 8-15 + 24-31 (32 MiB L3)
    var pbuf: [256]u8 = undefined;
    var vbuf: [64]u8 = undefined;
    for (0..32) |cpu| {
        const core = cpu % 16;
        const is_ccd0 = core < 8;
        const sib = try std.fmt.bufPrint(&vbuf, "{d},{d}\n", .{ core, core + 16 });
        var cval: [16]u8 = undefined;
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/topology/core_id", .{cpu}), try std.fmt.bufPrint(&cval, "{d}\n", .{core}));
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/topology/physical_package_id", .{cpu}), "0\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/topology/thread_siblings_list", .{cpu}), sib);
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index0/level", .{cpu}), "3\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index0/type", .{cpu}), "Unified\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index0/size", .{cpu}), if (is_ccd0) "98304K\n" else "32768K\n");
        try writeTestFile(tmp.dir, try std.fmt.bufPrint(&pbuf, "devices/system/cpu/cpu{d}/cache/index0/shared_cpu_list", .{cpu}), if (is_ccd0) "0-7,16-23\n" else "8-15,24-31\n");
    }

    const topo = parseFromSysfs(root_path, 4);
    try std.testing.expect(!topo.is_hybrid);
    try std.testing.expectEqual(@as(u32, 16), topo.core_count);
    try std.testing.expectEqual(@as(u32, 2), topo.cache_count); // 2 distinct L3 CCD domains!
    try std.testing.expectEqual(@as(u32, 96 * 1024 * 1024), topo.caches[0].size_bytes);
    try std.testing.expectEqual(@as(u32, 32 * 1024 * 1024), topo.caches[1].size_bytes);
    // Verify CCD0 CPUs vs CCD1 CPUs report distinct LastLevelCacheIndex values
    try std.testing.expectEqual(@as(u8, 0), topo.cpus[0].llc_index);
    try std.testing.expectEqual(@as(u8, 0), topo.cpus[16].llc_index);
    try std.testing.expectEqual(@as(u8, 1), topo.cpus[8].llc_index);
    try std.testing.expectEqual(@as(u8, 1), topo.cpus[24].llc_index);

    // Verify GetLogicalProcessorInformationEx RelationCache serialization
    var ex_len: u32 = 0;
    try std.testing.expectEqual(WriteStatus.insufficient_buffer, writeLogicalProcessorInfoEx(&topo, RELATION_CACHE, null, &ex_len));
    try std.testing.expectEqual(@as(u32, 2 * @sizeOf(CacheRelationshipEx)), ex_len);
    var ex_buf: [2 * @sizeOf(CacheRelationshipEx)]u8 align(8) = undefined;
    try std.testing.expectEqual(WriteStatus.ok, writeLogicalProcessorInfoEx(&topo, RELATION_CACHE, &ex_buf, &ex_len));
    const caches: [*]const CacheRelationshipEx = @ptrCast(&ex_buf);
    try std.testing.expectEqual(@as(u8, 3), caches[0].Level);
    try std.testing.expectEqual(@as(u32, 96 * 1024 * 1024), caches[0].CacheSize);
    try std.testing.expectEqual(@as(u32, 32 * 1024 * 1024), caches[1].CacheSize);
}

test "cpu_topology live host topology, GetCurrentCpu, and affinity roundtrip" {
    const topo = getHostTopology();
    try std.testing.expect(topo.logical_count >= 1);
    try std.testing.expect(topo.core_count >= 1);
    try std.testing.expect(topo.all_online_mask != 0);

    var pmask: usize = 0;
    var smask: usize = 0;
    try std.testing.expect(getProcessAffinityMask(&pmask, &smask));
    try std.testing.expect(pmask != 0);
    try std.testing.expect(smask != 0);

    const cur_cpu = getCurrentCpuLinux();
    try std.testing.expect(cur_cpu < 1024);

    // Preserve and restore original affinity mask
    const prev = setThreadAffinityMask(CURRENT_THREAD_PSEUDO_HANDLE, pmask);
    try std.testing.expect(prev != null);
    try std.testing.expect(setThreadAffinityMask(CURRENT_THREAD_PSEUDO_HANDLE, 0) == null);

    const id0 = [_]u32{CPU_SET_ID_BASE + @as(u32, topo.cpus[0].id)};
    try std.testing.expect(setThreadSelectedCpuSets(CURRENT_THREAD_PSEUDO_HANDLE, &id0, 1));
    // Restore full process affinity
    try std.testing.expect(setProcessDefaultCpuSets(null, 0));
    _ = setThreadAffinityMask(CURRENT_THREAD_PSEUDO_HANDLE, pmask);
}
