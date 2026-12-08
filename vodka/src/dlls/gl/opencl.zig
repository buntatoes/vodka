// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE opencl.dll (x86_64, i386, aarch64 Windows PE).
// From-scratch OpenCL 1.2 / 3.0 ICD runtime with platform/device enumeration,
// refcounted contexts, queues, programs, kernels, user/command events, and
// real host buffer read/write/copy/fill/map backed by a thread-safe slab pool.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("vodka_dll_common");
const abi = common.pe_abi;
const utf16 = common.utf16;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const DllBool = abi.DllBool;

// ============================================================================
// SpinLock (32-bit atomic only, freestanding PE safe)
// ============================================================================

const SpinLock = struct {
    locked: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    fn lock(self: *SpinLock) void {
        while (self.locked.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    fn unlock(self: *SpinLock) void {
        self.locked.store(0, .release);
    }
};

var g_lock: SpinLock = .{};

// ============================================================================
// OpenCL Types & Constants
// ============================================================================

pub const cl_int = i32;
pub const cl_uint = u32;
pub const cl_ulong = u64;
pub const cl_bool = u32;
pub const cl_bitfield = u64;
pub const cl_device_type = u64;
pub const cl_platform_info = u32;
pub const cl_device_info = u32;
pub const cl_context_properties = isize;
pub const cl_context_info = u32;
pub const cl_command_queue_properties = u64;
pub const cl_queue_properties = u64;
pub const cl_command_queue_info = u32;
pub const cl_mem_flags = u64;
pub const cl_mem_info = u32;
pub const cl_map_flags = u64;
pub const cl_program_info = u32;
pub const cl_program_build_info = u32;
pub const cl_kernel_info = u32;
pub const cl_kernel_work_group_info = u32;
pub const cl_event_info = u32;

pub const cl_platform_id = ?*anyopaque;
pub const cl_device_id = ?*anyopaque;
pub const cl_context = ?*anyopaque;
pub const cl_command_queue = ?*anyopaque;
pub const cl_mem = ?*anyopaque;
pub const cl_program = ?*anyopaque;
pub const cl_kernel = ?*anyopaque;
pub const cl_event = ?*anyopaque;

// Error codes
pub const CL_SUCCESS: cl_int = 0;
pub const CL_DEVICE_NOT_FOUND: cl_int = -1;
pub const CL_OUT_OF_HOST_MEMORY: cl_int = -6;
pub const CL_BUILD_PROGRAM_FAILURE: cl_int = -11;
pub const CL_INVALID_VALUE: cl_int = -30;
pub const CL_INVALID_DEVICE_TYPE: cl_int = -31;
pub const CL_INVALID_PLATFORM: cl_int = -32;
pub const CL_INVALID_DEVICE: cl_int = -33;
pub const CL_INVALID_CONTEXT: cl_int = -34;
pub const CL_INVALID_COMMAND_QUEUE: cl_int = -36;
pub const CL_INVALID_HOST_PTR: cl_int = -37;
pub const CL_INVALID_MEM_OBJECT: cl_int = -38;
pub const CL_INVALID_BINARY: cl_int = -42;
pub const CL_INVALID_PROGRAM: cl_int = -44;
pub const CL_INVALID_PROGRAM_EXECUTABLE: cl_int = -45;
pub const CL_INVALID_KERNEL_NAME: cl_int = -46;
pub const CL_INVALID_KERNEL: cl_int = -48;
pub const CL_INVALID_ARG_INDEX: cl_int = -49;
pub const CL_INVALID_ARG_VALUE: cl_int = -50;
pub const CL_INVALID_WORK_DIMENSION: cl_int = -53;
pub const CL_INVALID_GLOBAL_WORK_SIZE: cl_int = -63;
pub const CL_INVALID_WORK_GROUP_SIZE: cl_int = -54;
pub const CL_INVALID_EVENT: cl_int = -58;
pub const CL_INVALID_OPERATION: cl_int = -59;
pub const CL_INVALID_BUFFER_SIZE: cl_int = -61;

// Device types
pub const CL_DEVICE_TYPE_DEFAULT: cl_device_type = 1 << 0;
pub const CL_DEVICE_TYPE_CPU: cl_device_type = 1 << 1;
pub const CL_DEVICE_TYPE_GPU: cl_device_type = 1 << 2;
pub const CL_DEVICE_TYPE_ALL: cl_device_type = 0xFFFFFFFF;

// Mem flags
pub const CL_MEM_READ_WRITE: cl_mem_flags = 1 << 0;
pub const CL_MEM_WRITE_ONLY: cl_mem_flags = 1 << 1;
pub const CL_MEM_READ_ONLY: cl_mem_flags = 1 << 2;
pub const CL_MEM_USE_HOST_PTR: cl_mem_flags = 1 << 3;
pub const CL_MEM_ALLOC_HOST_PTR: cl_mem_flags = 1 << 4;
pub const CL_MEM_COPY_HOST_PTR: cl_mem_flags = 1 << 5;

// Platform info
pub const CL_PLATFORM_PROFILE: cl_platform_info = 0x0900;
pub const CL_PLATFORM_VERSION: cl_platform_info = 0x0901;
pub const CL_PLATFORM_NAME: cl_platform_info = 0x0902;
pub const CL_PLATFORM_VENDOR: cl_platform_info = 0x0903;
pub const CL_PLATFORM_EXTENSIONS: cl_platform_info = 0x0904;
pub const CL_PLATFORM_HOST_TIMER_RESOLUTION: cl_platform_info = 0x0905;
pub const CL_PLATFORM_NUMERIC_VERSION: cl_platform_info = 0x0906;

// Device info
pub const CL_DEVICE_TYPE: cl_device_info = 0x1000;
pub const CL_DEVICE_VENDOR_ID: cl_device_info = 0x1001;
pub const CL_DEVICE_MAX_COMPUTE_UNITS: cl_device_info = 0x1002;
pub const CL_DEVICE_MAX_WORK_ITEM_DIMENSIONS: cl_device_info = 0x1003;
pub const CL_DEVICE_MAX_WORK_GROUP_SIZE: cl_device_info = 0x1004;
pub const CL_DEVICE_MAX_WORK_ITEM_SIZES: cl_device_info = 0x1005;
pub const CL_DEVICE_MAX_CLOCK_FREQUENCY: cl_device_info = 0x100C;
pub const CL_DEVICE_ADDRESS_BITS: cl_device_info = 0x100D;
pub const CL_DEVICE_MAX_MEM_ALLOC_SIZE: cl_device_info = 0x1010;
pub const CL_DEVICE_IMAGE_SUPPORT: cl_device_info = 0x1016;
pub const CL_DEVICE_GLOBAL_MEM_SIZE: cl_device_info = 0x101F;
pub const CL_DEVICE_LOCAL_MEM_SIZE: cl_device_info = 0x1023;
pub const CL_DEVICE_ENDIAN_LITTLE: cl_device_info = 0x1026;
pub const CL_DEVICE_AVAILABLE: cl_device_info = 0x1027;
pub const CL_DEVICE_COMPILER_AVAILABLE: cl_device_info = 0x1028;
pub const CL_DEVICE_NAME: cl_device_info = 0x102B;
pub const CL_DEVICE_VENDOR: cl_device_info = 0x102C;
pub const CL_DRIVER_VERSION: cl_device_info = 0x102D;
pub const CL_DEVICE_PROFILE: cl_device_info = 0x102E;
pub const CL_DEVICE_VERSION: cl_device_info = 0x102F;
pub const CL_DEVICE_EXTENSIONS: cl_device_info = 0x1030;
pub const CL_DEVICE_PLATFORM: cl_device_info = 0x1031;
pub const CL_DEVICE_OPENCL_C_VERSION: cl_device_info = 0x103D;
pub const CL_DEVICE_LINKER_AVAILABLE: cl_device_info = 0x103E;

// Context / Queue / Mem / Program / Kernel / Event info
pub const CL_CONTEXT_REFERENCE_COUNT: cl_context_info = 0x1080;
pub const CL_CONTEXT_DEVICES: cl_context_info = 0x1081;
pub const CL_CONTEXT_NUM_DEVICES: cl_context_info = 0x1083;

pub const CL_QUEUE_CONTEXT: cl_command_queue_info = 0x1090;
pub const CL_QUEUE_DEVICE: cl_command_queue_info = 0x1091;
pub const CL_QUEUE_REFERENCE_COUNT: cl_command_queue_info = 0x1092;
pub const CL_QUEUE_PROPERTIES: cl_command_queue_info = 0x1093;

pub const CL_MEM_TYPE: cl_mem_info = 0x1100;
pub const CL_MEM_FLAGS: cl_mem_info = 0x1101;
pub const CL_MEM_SIZE: cl_mem_info = 0x1102;
pub const CL_MEM_HOST_PTR: cl_mem_info = 0x1103;
pub const CL_MEM_MAP_COUNT: cl_mem_info = 0x1104;
pub const CL_MEM_REFERENCE_COUNT: cl_mem_info = 0x1105;
pub const CL_MEM_CONTEXT: cl_mem_info = 0x1106;
pub const CL_MEM_OBJECT_BUFFER: cl_uint = 0x10F0;

pub const CL_PROGRAM_REFERENCE_COUNT: cl_program_info = 0x1160;
pub const CL_PROGRAM_CONTEXT: cl_program_info = 0x1161;
pub const CL_PROGRAM_NUM_DEVICES: cl_program_info = 0x1162;
pub const CL_PROGRAM_DEVICES: cl_program_info = 0x1163;
pub const CL_PROGRAM_SOURCE: cl_program_info = 0x1164;
pub const CL_PROGRAM_NUM_KERNELS: cl_program_info = 0x1167;
pub const CL_PROGRAM_KERNEL_NAMES: cl_program_info = 0x1168;

pub const CL_PROGRAM_BUILD_STATUS: cl_program_build_info = 0x1181;
pub const CL_PROGRAM_BUILD_OPTIONS: cl_program_build_info = 0x1182;
pub const CL_PROGRAM_BUILD_LOG: cl_program_build_info = 0x1183;
pub const CL_BUILD_SUCCESS: cl_int = 0;
pub const CL_BUILD_NONE: cl_int = -1;
pub const CL_BUILD_ERROR: cl_int = -2;

pub const CL_KERNEL_FUNCTION_NAME: cl_kernel_info = 0x1190;
pub const CL_KERNEL_NUM_ARGS: cl_kernel_info = 0x1191;
pub const CL_KERNEL_REFERENCE_COUNT: cl_kernel_info = 0x1192;
pub const CL_KERNEL_CONTEXT: cl_kernel_info = 0x1193;
pub const CL_KERNEL_PROGRAM: cl_kernel_info = 0x1194;

pub const CL_KERNEL_WORK_GROUP_SIZE: cl_kernel_work_group_info = 0x11B0;
pub const CL_KERNEL_COMPILE_WORK_GROUP_SIZE: cl_kernel_work_group_info = 0x11B1;
pub const CL_KERNEL_LOCAL_MEM_SIZE: cl_kernel_work_group_info = 0x11B2;
pub const CL_KERNEL_PREFERRED_WORK_GROUP_SIZE_MULTIPLE: cl_kernel_work_group_info = 0x11B3;

pub const CL_EVENT_COMMAND_QUEUE: cl_event_info = 0x11D0;
pub const CL_EVENT_COMMAND_TYPE: cl_event_info = 0x11D1;
pub const CL_EVENT_REFERENCE_COUNT: cl_event_info = 0x11D2;
pub const CL_EVENT_COMMAND_EXECUTION_STATUS: cl_event_info = 0x11D3;
pub const CL_EVENT_CONTEXT: cl_event_info = 0x11D4;

pub const CL_COMPLETE: cl_int = 0x0;
pub const CL_SUBMITTED: cl_int = 0x2;
pub const CL_COMMAND_NDRANGE_KERNEL: cl_uint = 0x11F0;
pub const CL_COMMAND_TASK: cl_uint = 0x11F1;
pub const CL_COMMAND_READ_BUFFER: cl_uint = 0x11F3;
pub const CL_COMMAND_WRITE_BUFFER: cl_uint = 0x11F4;
pub const CL_COMMAND_COPY_BUFFER: cl_uint = 0x11F5;
pub const CL_COMMAND_MAP_BUFFER: cl_uint = 0x11FB;
pub const CL_COMMAND_UNMAP_MEM_OBJECT: cl_uint = 0x11FD;
pub const CL_COMMAND_USER: cl_uint = 0x1204;
pub const CL_COMMAND_FILL_BUFFER: cl_uint = 0x1207;

// ============================================================================
// Singletons & Slab Pools
// ============================================================================

const PlatformObj = struct { magic: u32 = 0x56434C50 };
const DeviceObj = struct { magic: u32 = 0x56434C44 };

var g_platform: PlatformObj = .{};
var g_device: DeviceObj = .{};

fn isValidPlatform(p: cl_platform_id) bool {
    return p == @as(cl_platform_id, @ptrCast(&g_platform));
}

fn isValidDevice(d: cl_device_id) bool {
    return d == @as(cl_device_id, @ptrCast(&g_device));
}

// Context Pool
const MAX_CONTEXTS = 32;
const ContextObj = struct {
    used: bool = false,
    ref_count: u32 = 0,
};
var g_contexts: [MAX_CONTEXTS]ContextObj = @splat(.{});

fn asContext(h: cl_context) ?*ContextObj {
    const p = h orelse return null;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_contexts[0]);
    const end = base + @sizeOf(@TypeOf(g_contexts));
    if (addr < base or addr >= end or (addr - base) % @sizeOf(ContextObj) != 0) return null;
    const obj: *ContextObj = @ptrCast(@alignCast(p));
    return if (obj.used and obj.ref_count > 0) obj else null;
}

// Queue Pool
const MAX_QUEUES = 64;
const QueueObj = struct {
    used: bool = false,
    ref_count: u32 = 0,
    context: cl_context = null,
    device: cl_device_id = null,
    properties: cl_command_queue_properties = 0,
    dispatches: u32 = 0,
};
var g_queues: [MAX_QUEUES]QueueObj = @splat(.{});

fn asQueue(h: cl_command_queue) ?*QueueObj {
    const p = h orelse return null;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_queues[0]);
    const end = base + @sizeOf(@TypeOf(g_queues));
    if (addr < base or addr >= end or (addr - base) % @sizeOf(QueueObj) != 0) return null;
    const obj: *QueueObj = @ptrCast(@alignCast(p));
    return if (obj.used and obj.ref_count > 0) obj else null;
}

// Memory Buffer Pool + Thread-Safe 1 MiB Slab Pool (256 x 4 KiB pages)
const MAX_MEMS = 128;
const SLAB_PAGES = 256;
const SLAB_PAGE_SIZE = 4096;

const MemObj = struct {
    used: bool = false,
    ref_count: u32 = 0,
    context: cl_context = null,
    flags: cl_mem_flags = 0,
    size: usize = 0,
    host_ptr: ?[*]u8 = null,
    use_host_ptr: bool = false,
    slab_start: u16 = 0,
    slab_pages: u16 = 0,
    map_count: u32 = 0,

    fn dataPtr(self: *MemObj) ?[*]u8 {
        if (self.use_host_ptr) return self.host_ptr;
        if (self.slab_pages == 0) return null;
        const off = @as(usize, self.slab_start) * SLAB_PAGE_SIZE;
        return @ptrCast(&g_slab_pool[off]);
    }
};

var g_mems: [MAX_MEMS]MemObj = @splat(.{});
var g_slab_pool: [SLAB_PAGES * SLAB_PAGE_SIZE]u8 = @splat(0);
var g_slab_used: [SLAB_PAGES]bool = @splat(false);

fn allocSlabPages(size: usize) ?u16 {
    const needed: usize = (size + SLAB_PAGE_SIZE - 1) / SLAB_PAGE_SIZE;
    if (needed == 0 or needed > SLAB_PAGES) return null;
    var run: usize = 0;
    var start: usize = 0;
    for (0..SLAB_PAGES) |i| {
        if (!g_slab_used[i]) {
            if (run == 0) start = i;
            run += 1;
            if (run == needed) {
                for (start..start + needed) |p| g_slab_used[p] = true;
                return @intCast(start);
            }
        } else {
            run = 0;
        }
    }
    return null;
}

fn freeSlabPages(start: u16, count: u16) void {
    if (count == 0) return;
    const s: usize = start;
    const e: usize = @min(s + count, SLAB_PAGES);
    for (s..e) |p| g_slab_used[p] = false;
}

fn asMem(h: cl_mem) ?*MemObj {
    const p = h orelse return null;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_mems[0]);
    const end = base + @sizeOf(@TypeOf(g_mems));
    if (addr < base or addr >= end or (addr - base) % @sizeOf(MemObj) != 0) return null;
    const obj: *MemObj = @ptrCast(@alignCast(p));
    return if (obj.used and obj.ref_count > 0) obj else null;
}

// Program Pool
const MAX_PROGRAMS = 32;
const MAX_PROG_SOURCE = 4096;
const MAX_KERNELS_PER_PROG = 16;
const MAX_KERNEL_NAME = 64;

const ProgramObj = struct {
    used: bool = false,
    ref_count: u32 = 0,
    context: cl_context = null,
    source: [MAX_PROG_SOURCE]u8 = @splat(0),
    source_len: usize = 0,
    is_binary: bool = false,
    build_status: cl_int = CL_BUILD_NONE,
    build_options: [256]u8 = @splat(0),
    build_options_len: usize = 0,
    build_log: [256]u8 = @splat(0),
    build_log_len: usize = 0,
    kernel_names: [MAX_KERNELS_PER_PROG][MAX_KERNEL_NAME]u8 = @splat(@splat(0)),
    kernel_name_lens: [MAX_KERNELS_PER_PROG]usize = @splat(0),
    kernel_count: usize = 0,
};
var g_programs: [MAX_PROGRAMS]ProgramObj = @splat(.{});

fn asProgram(h: cl_program) ?*ProgramObj {
    const p = h orelse return null;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_programs[0]);
    const end = base + @sizeOf(@TypeOf(g_programs));
    if (addr < base or addr >= end or (addr - base) % @sizeOf(ProgramObj) != 0) return null;
    const obj: *ProgramObj = @ptrCast(@alignCast(p));
    return if (obj.used and obj.ref_count > 0) obj else null;
}

// Kernel Pool
const MAX_KERNELS = 64;
const MAX_KERNEL_ARGS = 16;

const KernelArg = struct {
    set: bool = false,
    size: usize = 0,
    data: [64]u8 = @splat(0),
};

const KernelObj = struct {
    used: bool = false,
    ref_count: u32 = 0,
    context: cl_context = null,
    program: cl_program = null,
    name: [MAX_KERNEL_NAME]u8 = @splat(0),
    name_len: usize = 0,
    args: [MAX_KERNEL_ARGS]KernelArg = @splat(.{}),
    arg_count: u32 = 0,
    enqueued_count: u32 = 0,
};
var g_kernels: [MAX_KERNELS]KernelObj = @splat(.{});

fn asKernel(h: cl_kernel) ?*KernelObj {
    const p = h orelse return null;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_kernels[0]);
    const end = base + @sizeOf(@TypeOf(g_kernels));
    if (addr < base or addr >= end or (addr - base) % @sizeOf(KernelObj) != 0) return null;
    const obj: *KernelObj = @ptrCast(@alignCast(p));
    return if (obj.used and obj.ref_count > 0) obj else null;
}

// Event Pool
const MAX_EVENTS = 128;
const EventObj = struct {
    used: bool = false,
    ref_count: u32 = 0,
    context: cl_context = null,
    queue: cl_command_queue = null,
    command_type: cl_uint = 0,
    status: cl_int = CL_COMPLETE,
};
var g_events: [MAX_EVENTS]EventObj = @splat(.{});

fn asEvent(h: cl_event) ?*EventObj {
    const p = h orelse return null;
    const addr = @intFromPtr(p);
    const base = @intFromPtr(&g_events[0]);
    const end = base + @sizeOf(@TypeOf(g_events));
    if (addr < base or addr >= end or (addr - base) % @sizeOf(EventObj) != 0) return null;
    const obj: *EventObj = @ptrCast(@alignCast(p));
    return if (obj.used and obj.ref_count > 0) obj else null;
}

fn createCompletedEvent(ctx: cl_context, queue: cl_command_queue, cmd_type: cl_uint) cl_event {
    for (&g_events) |*e| {
        if (!e.used) {
            e.* = .{
                .used = true,
                .ref_count = 1,
                .context = ctx,
                .queue = queue,
                .command_type = cmd_type,
                .status = CL_COMPLETE,
            };
            return @ptrCast(e);
        }
    }
    return null;
}

// ============================================================================
// Info Query Helpers
// ============================================================================

fn writeInfoBytes(src: []const u8, param_value_size: usize, param_value: ?*anyopaque, param_value_size_ret: ?*usize) cl_int {
    if (param_value_size_ret) |ret| ret.* = src.len;
    if (param_value) |dst| {
        if (param_value_size < src.len) return CL_INVALID_VALUE;
        const out: [*]u8 = @ptrCast(dst);
        @memcpy(out[0..src.len], src);
    }
    return CL_SUCCESS;
}

fn writeInfoStr(s: []const u8, param_value_size: usize, param_value: ?*anyopaque, param_value_size_ret: ?*usize) cl_int {
    const total = s.len + 1;
    if (param_value_size_ret) |ret| ret.* = total;
    if (param_value) |dst| {
        if (param_value_size < total) return CL_INVALID_VALUE;
        const out: [*]u8 = @ptrCast(dst);
        @memcpy(out[0..s.len], s);
        out[s.len] = 0;
    }
    return CL_SUCCESS;
}

fn writeInfoVal(comptime T: type, val: T, param_value_size: usize, param_value: ?*anyopaque, param_value_size_ret: ?*usize) cl_int {
    const bytes = std.mem.asBytes(&val);
    return writeInfoBytes(bytes, param_value_size, param_value, param_value_size_ret);
}

// ============================================================================
// DllMain
// ============================================================================

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) DllBool {
    return abi.dllTrue();
}

// ============================================================================
// Platform & Device API
// ============================================================================

pub export fn clGetPlatformIDs(num_entries: cl_uint, platforms: ?[*]cl_platform_id, num_platforms: ?*cl_uint) callconv(win_cc) cl_int {
    if ((num_entries == 0 and platforms != null) or (platforms == null and num_platforms == null)) {
        return CL_INVALID_VALUE;
    }
    if (platforms) |out| {
        if (num_entries >= 1) out[0] = @ptrCast(&g_platform);
    }
    if (num_platforms) |n| n.* = 1;
    return CL_SUCCESS;
}

pub export fn clGetPlatformInfo(
    platform: cl_platform_id,
    param_name: cl_platform_info,
    param_value_size: usize,
    param_value: ?*anyopaque,
    param_value_size_ret: ?*usize,
) callconv(win_cc) cl_int {
    if (platform != null and !isValidPlatform(platform)) return CL_INVALID_PLATFORM;
    return switch (param_name) {
        CL_PLATFORM_PROFILE => writeInfoStr("FULL_PROFILE", param_value_size, param_value, param_value_size_ret),
        CL_PLATFORM_VERSION => writeInfoStr("OpenCL 3.0 Vodka", param_value_size, param_value, param_value_size_ret),
        CL_PLATFORM_NAME => writeInfoStr("Vodka OpenCL Runtime", param_value_size, param_value, param_value_size_ret),
        CL_PLATFORM_VENDOR => writeInfoStr("Vodka Project", param_value_size, param_value, param_value_size_ret),
        CL_PLATFORM_EXTENSIONS => writeInfoStr(
            "cl_khr_icd cl_khr_global_int32_base_atomics cl_khr_local_int32_base_atomics cl_khr_byte_addressable_store cl_khr_fp64",
            param_value_size,
            param_value,
            param_value_size_ret,
        ),
        CL_PLATFORM_HOST_TIMER_RESOLUTION => writeInfoVal(cl_ulong, 1000, param_value_size, param_value, param_value_size_ret),
        CL_PLATFORM_NUMERIC_VERSION => writeInfoVal(cl_uint, 3 << 22, param_value_size, param_value, param_value_size_ret),
        else => CL_INVALID_VALUE,
    };
}

pub export fn clGetDeviceIDs(
    platform: cl_platform_id,
    device_type: cl_device_type,
    num_entries: cl_uint,
    devices: ?[*]cl_device_id,
    num_devices: ?*cl_uint,
) callconv(win_cc) cl_int {
    if (platform != null and !isValidPlatform(platform)) return CL_INVALID_PLATFORM;
    if ((num_entries == 0 and devices != null) or (devices == null and num_devices == null)) {
        return CL_INVALID_VALUE;
    }
    const supported = CL_DEVICE_TYPE_DEFAULT | CL_DEVICE_TYPE_CPU | CL_DEVICE_TYPE_GPU;
    if ((device_type & supported) == 0) return CL_DEVICE_NOT_FOUND;

    if (devices) |out| {
        if (num_entries >= 1) out[0] = @ptrCast(&g_device);
    }
    if (num_devices) |n| n.* = 1;
    return CL_SUCCESS;
}

pub export fn clGetDeviceInfo(
    device: cl_device_id,
    param_name: cl_device_info,
    param_value_size: usize,
    param_value: ?*anyopaque,
    param_value_size_ret: ?*usize,
) callconv(win_cc) cl_int {
    if (!isValidDevice(device)) return CL_INVALID_DEVICE;
    const work_sizes = [3]usize{ 256, 256, 256 };
    return switch (param_name) {
        CL_DEVICE_TYPE => writeInfoVal(cl_device_type, CL_DEVICE_TYPE_GPU | CL_DEVICE_TYPE_DEFAULT, param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_VENDOR_ID => writeInfoVal(cl_uint, 0x564F444B, param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_MAX_COMPUTE_UNITS => writeInfoVal(cl_uint, 8, param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_MAX_WORK_ITEM_DIMENSIONS => writeInfoVal(cl_uint, 3, param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_MAX_WORK_GROUP_SIZE => writeInfoVal(usize, 256, param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_MAX_WORK_ITEM_SIZES => writeInfoBytes(std.mem.asBytes(&work_sizes), param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_MAX_CLOCK_FREQUENCY => writeInfoVal(cl_uint, 2400, param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_ADDRESS_BITS => writeInfoVal(cl_uint, @bitSizeOf(usize), param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_MAX_MEM_ALLOC_SIZE => writeInfoVal(cl_ulong, SLAB_PAGES * SLAB_PAGE_SIZE, param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_IMAGE_SUPPORT => writeInfoVal(cl_bool, 0, param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_GLOBAL_MEM_SIZE => writeInfoVal(cl_ulong, 256 * 1024 * 1024, param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_LOCAL_MEM_SIZE => writeInfoVal(cl_ulong, 32768, param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_ENDIAN_LITTLE => writeInfoVal(cl_bool, 1, param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_AVAILABLE => writeInfoVal(cl_bool, 1, param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_COMPILER_AVAILABLE => writeInfoVal(cl_bool, 1, param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_LINKER_AVAILABLE => writeInfoVal(cl_bool, 1, param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_NAME => writeInfoStr("Vodka Compute Device", param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_VENDOR => writeInfoStr("Vodka Project", param_value_size, param_value, param_value_size_ret),
        CL_DRIVER_VERSION => writeInfoStr("3.0.0", param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_PROFILE => writeInfoStr("FULL_PROFILE", param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_VERSION => writeInfoStr("OpenCL 3.0 Vodka", param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_OPENCL_C_VERSION => writeInfoStr("OpenCL C 3.0", param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_EXTENSIONS => writeInfoStr("cl_khr_global_int32_base_atomics cl_khr_local_int32_base_atomics cl_khr_byte_addressable_store cl_khr_fp64", param_value_size, param_value, param_value_size_ret),
        CL_DEVICE_PLATFORM => writeInfoVal(cl_platform_id, @ptrCast(&g_platform), param_value_size, param_value, param_value_size_ret),
        else => CL_INVALID_VALUE,
    };
}

// ============================================================================
// Context API
// ============================================================================

pub export fn clCreateContext(
    properties: ?[*]const cl_context_properties,
    num_devices: cl_uint,
    devices: ?[*]const cl_device_id,
    pfn_notify: ?*const anyopaque,
    user_data: ?*anyopaque,
    errcode_ret: ?*cl_int,
) callconv(win_cc) cl_context {
    _ = properties;
    _ = pfn_notify;
    _ = user_data;
    if (num_devices == 0 or devices == null) {
        if (errcode_ret) |e| e.* = CL_INVALID_VALUE;
        return null;
    }
    if (!isValidDevice(devices.?[0])) {
        if (errcode_ret) |e| e.* = CL_INVALID_DEVICE;
        return null;
    }
    g_lock.lock();
    defer g_lock.unlock();
    for (&g_contexts) |*c| {
        if (!c.used) {
            c.* = .{ .used = true, .ref_count = 1 };
            if (errcode_ret) |e| e.* = CL_SUCCESS;
            return @ptrCast(c);
        }
    }
    if (errcode_ret) |e| e.* = CL_OUT_OF_HOST_MEMORY;
    return null;
}

pub export fn clCreateContextFromType(
    properties: ?[*]const cl_context_properties,
    device_type: cl_device_type,
    pfn_notify: ?*const anyopaque,
    user_data: ?*anyopaque,
    errcode_ret: ?*cl_int,
) callconv(win_cc) cl_context {
    if ((device_type & (CL_DEVICE_TYPE_DEFAULT | CL_DEVICE_TYPE_CPU | CL_DEVICE_TYPE_GPU)) == 0) {
        if (errcode_ret) |e| e.* = CL_DEVICE_NOT_FOUND;
        return null;
    }
    const dev = [_]cl_device_id{@ptrCast(&g_device)};
    return clCreateContext(properties, 1, &dev, pfn_notify, user_data, errcode_ret);
}

pub export fn clRetainContext(context: cl_context) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const c = asContext(context) orelse return CL_INVALID_CONTEXT;
    c.ref_count += 1;
    return CL_SUCCESS;
}

pub export fn clReleaseContext(context: cl_context) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const c = asContext(context) orelse return CL_INVALID_CONTEXT;
    c.ref_count -= 1;
    if (c.ref_count == 0) c.used = false;
    return CL_SUCCESS;
}

pub export fn clGetContextInfo(
    context: cl_context,
    param_name: cl_context_info,
    param_value_size: usize,
    param_value: ?*anyopaque,
    param_value_size_ret: ?*usize,
) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const c = asContext(context) orelse return CL_INVALID_CONTEXT;
    return switch (param_name) {
        CL_CONTEXT_REFERENCE_COUNT => writeInfoVal(cl_uint, c.ref_count, param_value_size, param_value, param_value_size_ret),
        CL_CONTEXT_NUM_DEVICES => writeInfoVal(cl_uint, 1, param_value_size, param_value, param_value_size_ret),
        CL_CONTEXT_DEVICES => writeInfoVal(cl_device_id, @ptrCast(&g_device), param_value_size, param_value, param_value_size_ret),
        else => CL_INVALID_VALUE,
    };
}

// ============================================================================
// Command Queue API
// ============================================================================

pub export fn clCreateCommandQueue(
    context: cl_context,
    device: cl_device_id,
    properties: cl_command_queue_properties,
    errcode_ret: ?*cl_int,
) callconv(win_cc) cl_command_queue {
    g_lock.lock();
    defer g_lock.unlock();
    if (asContext(context) == null) {
        if (errcode_ret) |e| e.* = CL_INVALID_CONTEXT;
        return null;
    }
    if (!isValidDevice(device)) {
        if (errcode_ret) |e| e.* = CL_INVALID_DEVICE;
        return null;
    }
    for (&g_queues) |*q| {
        if (!q.used) {
            q.* = .{
                .used = true,
                .ref_count = 1,
                .context = context,
                .device = device,
                .properties = properties,
            };
            if (errcode_ret) |e| e.* = CL_SUCCESS;
            return @ptrCast(q);
        }
    }
    if (errcode_ret) |e| e.* = CL_OUT_OF_HOST_MEMORY;
    return null;
}

pub export fn clCreateCommandQueueWithProperties(
    context: cl_context,
    device: cl_device_id,
    properties: ?[*]const cl_queue_properties,
    errcode_ret: ?*cl_int,
) callconv(win_cc) cl_command_queue {
    var props: cl_command_queue_properties = 0;
    if (properties) |p| {
        var i: usize = 0;
        while (i < 32 and p[i] != 0) : (i += 2) {
            if (p[i] == CL_QUEUE_PROPERTIES) props = p[i + 1];
        }
    }
    return clCreateCommandQueue(context, device, props, errcode_ret);
}

pub export fn clRetainCommandQueue(queue: cl_command_queue) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const q = asQueue(queue) orelse return CL_INVALID_COMMAND_QUEUE;
    q.ref_count += 1;
    return CL_SUCCESS;
}

pub export fn clReleaseCommandQueue(queue: cl_command_queue) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const q = asQueue(queue) orelse return CL_INVALID_COMMAND_QUEUE;
    q.ref_count -= 1;
    if (q.ref_count == 0) q.used = false;
    return CL_SUCCESS;
}

pub export fn clGetCommandQueueInfo(
    queue: cl_command_queue,
    param_name: cl_command_queue_info,
    param_value_size: usize,
    param_value: ?*anyopaque,
    param_value_size_ret: ?*usize,
) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const q = asQueue(queue) orelse return CL_INVALID_COMMAND_QUEUE;
    return switch (param_name) {
        CL_QUEUE_CONTEXT => writeInfoVal(cl_context, q.context, param_value_size, param_value, param_value_size_ret),
        CL_QUEUE_DEVICE => writeInfoVal(cl_device_id, q.device, param_value_size, param_value, param_value_size_ret),
        CL_QUEUE_REFERENCE_COUNT => writeInfoVal(cl_uint, q.ref_count, param_value_size, param_value, param_value_size_ret),
        CL_QUEUE_PROPERTIES => writeInfoVal(cl_command_queue_properties, q.properties, param_value_size, param_value, param_value_size_ret),
        else => CL_INVALID_VALUE,
    };
}

pub export fn clFlush(queue: cl_command_queue) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    if (asQueue(queue) == null) return CL_INVALID_COMMAND_QUEUE;
    return CL_SUCCESS;
}

pub export fn clFinish(queue: cl_command_queue) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    if (asQueue(queue) == null) return CL_INVALID_COMMAND_QUEUE;
    return CL_SUCCESS;
}

// ============================================================================
// Memory Buffer API (Thread-Safe Slab Pool Backed)
// ============================================================================

pub export fn clCreateBuffer(
    context: cl_context,
    flags: cl_mem_flags,
    size: usize,
    host_ptr: ?*anyopaque,
    errcode_ret: ?*cl_int,
) callconv(win_cc) cl_mem {
    g_lock.lock();
    defer g_lock.unlock();
    if (asContext(context) == null) {
        if (errcode_ret) |e| e.* = CL_INVALID_CONTEXT;
        return null;
    }
    if (size == 0) {
        if (errcode_ret) |e| e.* = CL_INVALID_BUFFER_SIZE;
        return null;
    }
    const use_host = (flags & CL_MEM_USE_HOST_PTR) != 0;
    const copy_host = (flags & CL_MEM_COPY_HOST_PTR) != 0;
    if ((use_host or copy_host) and host_ptr == null) {
        if (errcode_ret) |e| e.* = CL_INVALID_HOST_PTR;
        return null;
    }
    if (!use_host and !copy_host and host_ptr != null) {
        if (errcode_ret) |e| e.* = CL_INVALID_HOST_PTR;
        return null;
    }

    for (&g_mems) |*m| {
        if (!m.used) {
            if (use_host) {
                m.* = .{
                    .used = true,
                    .ref_count = 1,
                    .context = context,
                    .flags = flags,
                    .size = size,
                    .host_ptr = @ptrCast(host_ptr.?),
                    .use_host_ptr = true,
                };
            } else {
                const start_page = allocSlabPages(size) orelse {
                    if (errcode_ret) |e| e.* = CL_OUT_OF_HOST_MEMORY;
                    return null;
                };
                const pages: u16 = @intCast((size + SLAB_PAGE_SIZE - 1) / SLAB_PAGE_SIZE);
                const off = @as(usize, start_page) * SLAB_PAGE_SIZE;
                if (copy_host) {
                    const src: [*]const u8 = @ptrCast(host_ptr.?);
                    @memcpy(g_slab_pool[off .. off + size], src[0..size]);
                } else {
                    @memset(g_slab_pool[off .. off + size], 0);
                }
                m.* = .{
                    .used = true,
                    .ref_count = 1,
                    .context = context,
                    .flags = flags,
                    .size = size,
                    .host_ptr = if (host_ptr) |hp| @ptrCast(hp) else null,
                    .use_host_ptr = false,
                    .slab_start = start_page,
                    .slab_pages = pages,
                };
            }
            if (errcode_ret) |e| e.* = CL_SUCCESS;
            return @ptrCast(m);
        }
    }
    if (errcode_ret) |e| e.* = CL_OUT_OF_HOST_MEMORY;
    return null;
}

pub export fn clRetainMemObject(memobj: cl_mem) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const m = asMem(memobj) orelse return CL_INVALID_MEM_OBJECT;
    m.ref_count += 1;
    return CL_SUCCESS;
}

pub export fn clReleaseMemObject(memobj: cl_mem) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const m = asMem(memobj) orelse return CL_INVALID_MEM_OBJECT;
    m.ref_count -= 1;
    if (m.ref_count == 0) {
        freeSlabPages(m.slab_start, m.slab_pages);
        m.* = .{};
    }
    return CL_SUCCESS;
}

pub export fn clGetMemObjectInfo(
    memobj: cl_mem,
    param_name: cl_mem_info,
    param_value_size: usize,
    param_value: ?*anyopaque,
    param_value_size_ret: ?*usize,
) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const m = asMem(memobj) orelse return CL_INVALID_MEM_OBJECT;
    return switch (param_name) {
        CL_MEM_TYPE => writeInfoVal(cl_uint, CL_MEM_OBJECT_BUFFER, param_value_size, param_value, param_value_size_ret),
        CL_MEM_FLAGS => writeInfoVal(cl_mem_flags, m.flags, param_value_size, param_value, param_value_size_ret),
        CL_MEM_SIZE => writeInfoVal(usize, m.size, param_value_size, param_value, param_value_size_ret),
        CL_MEM_HOST_PTR => writeInfoVal(?*anyopaque, if (m.host_ptr) |p| @ptrCast(p) else null, param_value_size, param_value, param_value_size_ret),
        CL_MEM_MAP_COUNT => writeInfoVal(cl_uint, m.map_count, param_value_size, param_value, param_value_size_ret),
        CL_MEM_REFERENCE_COUNT => writeInfoVal(cl_uint, m.ref_count, param_value_size, param_value, param_value_size_ret),
        CL_MEM_CONTEXT => writeInfoVal(cl_context, m.context, param_value_size, param_value, param_value_size_ret),
        else => CL_INVALID_VALUE,
    };
}

pub export fn clEnqueueReadBuffer(
    queue: cl_command_queue,
    buffer: cl_mem,
    blocking_read: cl_bool,
    offset: usize,
    size: usize,
    ptr: ?*anyopaque,
    num_events_in_wait_list: cl_uint,
    event_wait_list: ?[*]const cl_event,
    event: ?*cl_event,
) callconv(win_cc) cl_int {
    _ = blocking_read;
    _ = num_events_in_wait_list;
    _ = event_wait_list;
    g_lock.lock();
    defer g_lock.unlock();
    const q = asQueue(queue) orelse return CL_INVALID_COMMAND_QUEUE;
    const m = asMem(buffer) orelse return CL_INVALID_MEM_OBJECT;
    const dst = ptr orelse return CL_INVALID_VALUE;
    if (offset > m.size or size > m.size - offset) return CL_INVALID_VALUE;
    const src = m.dataPtr() orelse return CL_INVALID_MEM_OBJECT;
    const out: [*]u8 = @ptrCast(dst);
    @memcpy(out[0..size], src[offset .. offset + size]);
    if (event) |ev| ev.* = createCompletedEvent(q.context, queue, CL_COMMAND_READ_BUFFER);
    return CL_SUCCESS;
}

pub export fn clEnqueueWriteBuffer(
    queue: cl_command_queue,
    buffer: cl_mem,
    blocking_write: cl_bool,
    offset: usize,
    size: usize,
    ptr: ?*const anyopaque,
    num_events_in_wait_list: cl_uint,
    event_wait_list: ?[*]const cl_event,
    event: ?*cl_event,
) callconv(win_cc) cl_int {
    _ = blocking_write;
    _ = num_events_in_wait_list;
    _ = event_wait_list;
    g_lock.lock();
    defer g_lock.unlock();
    const q = asQueue(queue) orelse return CL_INVALID_COMMAND_QUEUE;
    const m = asMem(buffer) orelse return CL_INVALID_MEM_OBJECT;
    const src = ptr orelse return CL_INVALID_VALUE;
    if (offset > m.size or size > m.size - offset) return CL_INVALID_VALUE;
    const dst = m.dataPtr() orelse return CL_INVALID_MEM_OBJECT;
    const inp: [*]const u8 = @ptrCast(src);
    @memcpy(dst[offset .. offset + size], inp[0..size]);
    if (event) |ev| ev.* = createCompletedEvent(q.context, queue, CL_COMMAND_WRITE_BUFFER);
    return CL_SUCCESS;
}

pub export fn clEnqueueCopyBuffer(
    queue: cl_command_queue,
    src_buffer: cl_mem,
    dst_buffer: cl_mem,
    src_offset: usize,
    dst_offset: usize,
    size: usize,
    num_events_in_wait_list: cl_uint,
    event_wait_list: ?[*]const cl_event,
    event: ?*cl_event,
) callconv(win_cc) cl_int {
    _ = num_events_in_wait_list;
    _ = event_wait_list;
    g_lock.lock();
    defer g_lock.unlock();
    const q = asQueue(queue) orelse return CL_INVALID_COMMAND_QUEUE;
    const sm = asMem(src_buffer) orelse return CL_INVALID_MEM_OBJECT;
    const dm = asMem(dst_buffer) orelse return CL_INVALID_MEM_OBJECT;
    if (src_offset > sm.size or size > sm.size - src_offset) return CL_INVALID_VALUE;
    if (dst_offset > dm.size or size > dm.size - dst_offset) return CL_INVALID_VALUE;
    const sp = sm.dataPtr() orelse return CL_INVALID_MEM_OBJECT;
    const dp = dm.dataPtr() orelse return CL_INVALID_MEM_OBJECT;
    // Overlap-safe byte copy
    if (sm == dm and dst_offset > src_offset and dst_offset < src_offset + size) {
        var i: usize = size;
        while (i > 0) {
            i -= 1;
            dp[dst_offset + i] = sp[src_offset + i];
        }
    } else {
        for (0..size) |i| dp[dst_offset + i] = sp[src_offset + i];
    }
    if (event) |ev| ev.* = createCompletedEvent(q.context, queue, CL_COMMAND_COPY_BUFFER);
    return CL_SUCCESS;
}

pub export fn clEnqueueFillBuffer(
    queue: cl_command_queue,
    buffer: cl_mem,
    pattern: ?*const anyopaque,
    pattern_size: usize,
    offset: usize,
    size: usize,
    num_events_in_wait_list: cl_uint,
    event_wait_list: ?[*]const cl_event,
    event: ?*cl_event,
) callconv(win_cc) cl_int {
    _ = num_events_in_wait_list;
    _ = event_wait_list;
    g_lock.lock();
    defer g_lock.unlock();
    const q = asQueue(queue) orelse return CL_INVALID_COMMAND_QUEUE;
    const m = asMem(buffer) orelse return CL_INVALID_MEM_OBJECT;
    const pat_ptr = pattern orelse return CL_INVALID_VALUE;
    if (pattern_size == 0 or pattern_size > 128 or (pattern_size & (pattern_size - 1)) != 0) return CL_INVALID_VALUE;
    if (offset % pattern_size != 0 or size % pattern_size != 0) return CL_INVALID_VALUE;
    if (offset > m.size or size > m.size - offset) return CL_INVALID_VALUE;
    const dp = m.dataPtr() orelse return CL_INVALID_MEM_OBJECT;
    const pat: [*]const u8 = @ptrCast(pat_ptr);
    var pos: usize = 0;
    while (pos < size) : (pos += pattern_size) {
        @memcpy(dp[offset + pos .. offset + pos + pattern_size], pat[0..pattern_size]);
    }
    if (event) |ev| ev.* = createCompletedEvent(q.context, queue, CL_COMMAND_FILL_BUFFER);
    return CL_SUCCESS;
}

pub export fn clEnqueueMapBuffer(
    queue: cl_command_queue,
    buffer: cl_mem,
    blocking_map: cl_bool,
    map_flags: cl_map_flags,
    offset: usize,
    size: usize,
    num_events_in_wait_list: cl_uint,
    event_wait_list: ?[*]const cl_event,
    event: ?*cl_event,
    errcode_ret: ?*cl_int,
) callconv(win_cc) ?*anyopaque {
    _ = blocking_map;
    _ = map_flags;
    _ = num_events_in_wait_list;
    _ = event_wait_list;
    g_lock.lock();
    defer g_lock.unlock();
    const q = asQueue(queue) orelse {
        if (errcode_ret) |e| e.* = CL_INVALID_COMMAND_QUEUE;
        return null;
    };
    const m = asMem(buffer) orelse {
        if (errcode_ret) |e| e.* = CL_INVALID_MEM_OBJECT;
        return null;
    };
    if (offset > m.size or size > m.size - offset) {
        if (errcode_ret) |e| e.* = CL_INVALID_VALUE;
        return null;
    }
    const base = m.dataPtr() orelse {
        if (errcode_ret) |e| e.* = CL_INVALID_MEM_OBJECT;
        return null;
    };
    m.map_count += 1;
    if (event) |ev| ev.* = createCompletedEvent(q.context, queue, CL_COMMAND_MAP_BUFFER);
    if (errcode_ret) |e| e.* = CL_SUCCESS;
    return @ptrCast(base + offset);
}

pub export fn clEnqueueUnmapMemObject(
    queue: cl_command_queue,
    memobj: cl_mem,
    mapped_ptr: ?*anyopaque,
    num_events_in_wait_list: cl_uint,
    event_wait_list: ?[*]const cl_event,
    event: ?*cl_event,
) callconv(win_cc) cl_int {
    _ = mapped_ptr;
    _ = num_events_in_wait_list;
    _ = event_wait_list;
    g_lock.lock();
    defer g_lock.unlock();
    const q = asQueue(queue) orelse return CL_INVALID_COMMAND_QUEUE;
    const m = asMem(memobj) orelse return CL_INVALID_MEM_OBJECT;
    if (m.map_count > 0) m.map_count -= 1;
    if (event) |ev| ev.* = createCompletedEvent(q.context, queue, CL_COMMAND_UNMAP_MEM_OBJECT);
    return CL_SUCCESS;
}

// ============================================================================
// Program & Kernel API
// ============================================================================

fn isIdentChar(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_';
}

/// Scans OpenCL C source for `__kernel` or `kernel` function declarations.
fn parseKernelNames(prog: *ProgramObj) void {
    prog.kernel_count = 0;
    const src = prog.source[0..prog.source_len];
    var i: usize = 0;
    while (i < src.len and prog.kernel_count < MAX_KERNELS_PER_PROG) {
        const kw_pos = std.mem.indexOfPos(u8, src, i, "kernel") orelse break;
        const after_kw = kw_pos + 6;
        // Must be bounded before by non-ident (or "__") and after by whitespace
        const before_ok = (kw_pos == 0) or !isIdentChar(src[kw_pos - 1]) or
            (kw_pos >= 2 and src[kw_pos - 1] == '_' and src[kw_pos - 2] == '_');
        const after_ok = after_kw < src.len and std.ascii.isWhitespace(src[after_kw]);
        if (!before_ok or !after_ok) {
            i = after_kw;
            continue;
        }
        // Scan forward to '(' to find the function name immediately preceding '('
        const paren = std.mem.indexOfScalarPos(u8, src, after_kw, '(') orelse break;
        var end = paren;
        while (end > after_kw and std.ascii.isWhitespace(src[end - 1])) : (end -= 1) {}
        var start = end;
        while (start > after_kw and isIdentChar(src[start - 1])) : (start -= 1) {}
        if (end > start) {
            const nm = src[start..end];
            const n: usize = @min(nm.len, MAX_KERNEL_NAME - 1);
            @memcpy(prog.kernel_names[prog.kernel_count][0..n], nm[0..n]);
            prog.kernel_names[prog.kernel_count][n] = 0;
            prog.kernel_name_lens[prog.kernel_count] = n;
            prog.kernel_count += 1;
        }
        i = paren + 1;
    }
}

pub export fn clCreateProgramWithSource(
    context: cl_context,
    count: cl_uint,
    strings: ?[*]const ?[*]const u8,
    lengths: ?[*]const usize,
    errcode_ret: ?*cl_int,
) callconv(win_cc) cl_program {
    g_lock.lock();
    defer g_lock.unlock();
    if (asContext(context) == null) {
        if (errcode_ret) |e| e.* = CL_INVALID_CONTEXT;
        return null;
    }
    if (count == 0 or strings == null) {
        if (errcode_ret) |e| e.* = CL_INVALID_VALUE;
        return null;
    }
    for (&g_programs) |*p| {
        if (!p.used) {
            p.* = .{ .used = true, .ref_count = 1, .context = context };
            var pos: usize = 0;
            const arr = strings.?;
            for (0..count) |i| {
                const seg = arr[i] orelse {
                    p.* = .{};
                    if (errcode_ret) |e| e.* = CL_INVALID_VALUE;
                    return null;
                };
                var slen: usize = 0;
                if (lengths != null and lengths.?[i] != 0) {
                    slen = lengths.?[i];
                } else {
                    while (seg[slen] != 0) : (slen += 1) {}
                }
                const avail = if (pos < MAX_PROG_SOURCE - 1) (MAX_PROG_SOURCE - 1) - pos else 0;
                const copy_n: usize = @min(slen, avail);
                @memcpy(p.source[pos .. pos + copy_n], seg[0..copy_n]);
                pos += copy_n;
            }
            p.source[pos] = 0;
            p.source_len = pos;
            if (errcode_ret) |e| e.* = CL_SUCCESS;
            return @ptrCast(p);
        }
    }
    if (errcode_ret) |e| e.* = CL_OUT_OF_HOST_MEMORY;
    return null;
}

pub export fn clCreateProgramWithBinary(
    context: cl_context,
    num_devices: cl_uint,
    device_list: ?[*]const cl_device_id,
    lengths: ?[*]const usize,
    binaries: ?[*]const ?[*]const u8,
    binary_status: ?[*]cl_int,
    errcode_ret: ?*cl_int,
) callconv(win_cc) cl_program {
    g_lock.lock();
    defer g_lock.unlock();
    if (asContext(context) == null) {
        if (errcode_ret) |e| e.* = CL_INVALID_CONTEXT;
        return null;
    }
    if (num_devices == 0 or device_list == null or lengths == null or binaries == null) {
        if (errcode_ret) |e| e.* = CL_INVALID_VALUE;
        return null;
    }
    if (lengths.?[0] == 0 or binaries.?[0] == null) {
        if (binary_status) |bs| bs[0] = CL_INVALID_BINARY;
        if (errcode_ret) |e| e.* = CL_INVALID_BINARY;
        return null;
    }
    for (&g_programs) |*p| {
        if (!p.used) {
            p.* = .{ .used = true, .ref_count = 1, .context = context, .is_binary = true };
            const copy_n: usize = @min(lengths.?[0], MAX_PROG_SOURCE - 1);
            @memcpy(p.source[0..copy_n], binaries.?[0].?[0..copy_n]);
            p.source_len = copy_n;
            if (binary_status) |bs| bs[0] = CL_SUCCESS;
            if (errcode_ret) |e| e.* = CL_SUCCESS;
            return @ptrCast(p);
        }
    }
    if (errcode_ret) |e| e.* = CL_OUT_OF_HOST_MEMORY;
    return null;
}

pub export fn clRetainProgram(program: cl_program) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const p = asProgram(program) orelse return CL_INVALID_PROGRAM;
    p.ref_count += 1;
    return CL_SUCCESS;
}

pub export fn clReleaseProgram(program: cl_program) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const p = asProgram(program) orelse return CL_INVALID_PROGRAM;
    p.ref_count -= 1;
    if (p.ref_count == 0) p.* = .{};
    return CL_SUCCESS;
}

const ProgramBuildNotifyFn = *const fn (cl_program, ?*anyopaque) callconv(win_cc) void;

pub export fn clBuildProgram(
    program: cl_program,
    num_devices: cl_uint,
    device_list: ?[*]const cl_device_id,
    options: ?[*:0]const u8,
    pfn_notify: ?*const anyopaque,
    user_data: ?*anyopaque,
) callconv(win_cc) cl_int {
    _ = num_devices;
    _ = device_list;
    var notify_fn: ?ProgramBuildNotifyFn = null;
    var status: cl_int = CL_SUCCESS;
    {
        g_lock.lock();
        defer g_lock.unlock();
        const p = asProgram(program) orelse return CL_INVALID_PROGRAM;
        if (options) |opt| {
            const len = utf16.lenA(opt);
            const n: usize = @min(len, p.build_options.len - 1);
            @memcpy(p.build_options[0..n], opt[0..n]);
            p.build_options[n] = 0;
            p.build_options_len = n;
        }
        if (p.source_len == 0) {
            p.build_status = CL_BUILD_ERROR;
            const msg = "ERROR: empty OpenCL program source";
            @memcpy(p.build_log[0..msg.len], msg);
            p.build_log[msg.len] = 0;
            p.build_log_len = msg.len;
            status = CL_BUILD_PROGRAM_FAILURE;
        } else {
            if (!p.is_binary) parseKernelNames(p);
            p.build_status = CL_BUILD_SUCCESS;
            const msg = "Build succeeded (Vodka OpenCL C 3.0)";
            @memcpy(p.build_log[0..msg.len], msg);
            p.build_log[msg.len] = 0;
            p.build_log_len = msg.len;
            status = CL_SUCCESS;
        }
        if (pfn_notify) |cb| notify_fn = @ptrCast(@alignCast(cb));
    }
    if (notify_fn) |cb| cb(program, user_data);
    return status;
}

pub export fn clGetProgramInfo(
    program: cl_program,
    param_name: cl_program_info,
    param_value_size: usize,
    param_value: ?*anyopaque,
    param_value_size_ret: ?*usize,
) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const p = asProgram(program) orelse return CL_INVALID_PROGRAM;
    return switch (param_name) {
        CL_PROGRAM_REFERENCE_COUNT => writeInfoVal(cl_uint, p.ref_count, param_value_size, param_value, param_value_size_ret),
        CL_PROGRAM_CONTEXT => writeInfoVal(cl_context, p.context, param_value_size, param_value, param_value_size_ret),
        CL_PROGRAM_NUM_DEVICES => writeInfoVal(cl_uint, 1, param_value_size, param_value, param_value_size_ret),
        CL_PROGRAM_DEVICES => writeInfoVal(cl_device_id, @ptrCast(&g_device), param_value_size, param_value, param_value_size_ret),
        CL_PROGRAM_SOURCE => writeInfoStr(p.source[0..p.source_len], param_value_size, param_value, param_value_size_ret),
        CL_PROGRAM_NUM_KERNELS => writeInfoVal(usize, p.kernel_count, param_value_size, param_value, param_value_size_ret),
        CL_PROGRAM_KERNEL_NAMES => blk: {
            var buf: [512]u8 = @splat(0);
            var pos: usize = 0;
            for (0..p.kernel_count) |k| {
                if (k > 0 and pos + 1 < buf.len) {
                    buf[pos] = ';';
                    pos += 1;
                }
                const kl = p.kernel_name_lens[k];
                const n: usize = @min(kl, buf.len - 1 - pos);
                @memcpy(buf[pos .. pos + n], p.kernel_names[k][0..n]);
                pos += n;
            }
            break :blk writeInfoStr(buf[0..pos], param_value_size, param_value, param_value_size_ret);
        },
        else => CL_INVALID_VALUE,
    };
}

pub export fn clGetProgramBuildInfo(
    program: cl_program,
    device: cl_device_id,
    param_name: cl_program_build_info,
    param_value_size: usize,
    param_value: ?*anyopaque,
    param_value_size_ret: ?*usize,
) callconv(win_cc) cl_int {
    if (!isValidDevice(device)) return CL_INVALID_DEVICE;
    g_lock.lock();
    defer g_lock.unlock();
    const p = asProgram(program) orelse return CL_INVALID_PROGRAM;
    return switch (param_name) {
        CL_PROGRAM_BUILD_STATUS => writeInfoVal(cl_int, p.build_status, param_value_size, param_value, param_value_size_ret),
        CL_PROGRAM_BUILD_OPTIONS => writeInfoStr(p.build_options[0..p.build_options_len], param_value_size, param_value, param_value_size_ret),
        CL_PROGRAM_BUILD_LOG => writeInfoStr(p.build_log[0..p.build_log_len], param_value_size, param_value, param_value_size_ret),
        else => CL_INVALID_VALUE,
    };
}

pub export fn clCreateKernel(program: cl_program, kernel_name: ?[*:0]const u8, errcode_ret: ?*cl_int) callconv(win_cc) cl_kernel {
    const nm_p = kernel_name orelse {
        if (errcode_ret) |e| e.* = CL_INVALID_VALUE;
        return null;
    };
    const nm_len = utf16.lenA(nm_p);
    if (nm_len == 0) {
        if (errcode_ret) |e| e.* = CL_INVALID_VALUE;
        return null;
    }
    const nm = nm_p[0..nm_len];

    g_lock.lock();
    defer g_lock.unlock();
    const p = asProgram(program) orelse {
        if (errcode_ret) |e| e.* = CL_INVALID_PROGRAM;
        return null;
    };
    if (p.build_status != CL_BUILD_SUCCESS) {
        if (errcode_ret) |e| e.* = CL_INVALID_PROGRAM_EXECUTABLE;
        return null;
    }
    if (p.kernel_count > 0) {
        var found = false;
        for (0..p.kernel_count) |i| {
            if (p.kernel_name_lens[i] == nm.len and std.mem.eql(u8, p.kernel_names[i][0..nm.len], nm)) {
                found = true;
                break;
            }
        }
        if (!found) {
            if (errcode_ret) |e| e.* = CL_INVALID_KERNEL_NAME;
            return null;
        }
    }

    for (&g_kernels) |*k| {
        if (!k.used) {
            const n: usize = @min(nm.len, MAX_KERNEL_NAME - 1);
            k.* = .{
                .used = true,
                .ref_count = 1,
                .context = p.context,
                .program = program,
                .name_len = n,
            };
            @memcpy(k.name[0..n], nm[0..n]);
            if (errcode_ret) |e| e.* = CL_SUCCESS;
            return @ptrCast(k);
        }
    }
    if (errcode_ret) |e| e.* = CL_OUT_OF_HOST_MEMORY;
    return null;
}

pub export fn clCreateKernelsInProgram(
    program: cl_program,
    num_kernels: cl_uint,
    kernels: ?[*]cl_kernel,
    num_kernels_ret: ?*cl_uint,
) callconv(win_cc) cl_int {
    g_lock.lock();
    const p = asProgram(program) orelse {
        g_lock.unlock();
        return CL_INVALID_PROGRAM;
    };
    if (p.build_status != CL_BUILD_SUCCESS) {
        g_lock.unlock();
        return CL_INVALID_PROGRAM_EXECUTABLE;
    }
    const total: cl_uint = @intCast(p.kernel_count);
    var names_copy: [MAX_KERNELS_PER_PROG][MAX_KERNEL_NAME]u8 = p.kernel_names;
    g_lock.unlock();

    if (num_kernels_ret) |n| n.* = total;
    if (kernels) |out| {
        if (num_kernels < total) return CL_INVALID_VALUE;
        for (0..total) |i| {
            var err: cl_int = CL_SUCCESS;
            out[i] = clCreateKernel(program, @ptrCast(&names_copy[i]), &err);
            if (err != CL_SUCCESS) return err;
        }
    }
    return CL_SUCCESS;
}

pub export fn clRetainKernel(kernel: cl_kernel) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const k = asKernel(kernel) orelse return CL_INVALID_KERNEL;
    k.ref_count += 1;
    return CL_SUCCESS;
}

pub export fn clReleaseKernel(kernel: cl_kernel) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const k = asKernel(kernel) orelse return CL_INVALID_KERNEL;
    k.ref_count -= 1;
    if (k.ref_count == 0) k.* = .{};
    return CL_SUCCESS;
}

pub export fn clSetKernelArg(kernel: cl_kernel, arg_index: cl_uint, arg_size: usize, arg_value: ?*const anyopaque) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const k = asKernel(kernel) orelse return CL_INVALID_KERNEL;
    if (arg_index >= MAX_KERNEL_ARGS) return CL_INVALID_ARG_INDEX;
    const slot = &k.args[arg_index];
    slot.set = true;
    slot.size = arg_size;
    if (arg_value) |val| {
        const bytes: [*]const u8 = @ptrCast(val);
        const n: usize = @min(arg_size, slot.data.len);
        @memcpy(slot.data[0..n], bytes[0..n]);
    } else {
        @memset(&slot.data, 0);
    }
    if (arg_index + 1 > k.arg_count) k.arg_count = arg_index + 1;
    return CL_SUCCESS;
}

pub export fn clGetKernelInfo(
    kernel: cl_kernel,
    param_name: cl_kernel_info,
    param_value_size: usize,
    param_value: ?*anyopaque,
    param_value_size_ret: ?*usize,
) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const k = asKernel(kernel) orelse return CL_INVALID_KERNEL;
    return switch (param_name) {
        CL_KERNEL_FUNCTION_NAME => writeInfoStr(k.name[0..k.name_len], param_value_size, param_value, param_value_size_ret),
        CL_KERNEL_NUM_ARGS => writeInfoVal(cl_uint, k.arg_count, param_value_size, param_value, param_value_size_ret),
        CL_KERNEL_REFERENCE_COUNT => writeInfoVal(cl_uint, k.ref_count, param_value_size, param_value, param_value_size_ret),
        CL_KERNEL_CONTEXT => writeInfoVal(cl_context, k.context, param_value_size, param_value, param_value_size_ret),
        CL_KERNEL_PROGRAM => writeInfoVal(cl_program, k.program, param_value_size, param_value, param_value_size_ret),
        else => CL_INVALID_VALUE,
    };
}

pub export fn clGetKernelWorkGroupInfo(
    kernel: cl_kernel,
    device: cl_device_id,
    param_name: cl_kernel_work_group_info,
    param_value_size: usize,
    param_value: ?*anyopaque,
    param_value_size_ret: ?*usize,
) callconv(win_cc) cl_int {
    if (device != null and !isValidDevice(device)) return CL_INVALID_DEVICE;
    g_lock.lock();
    defer g_lock.unlock();
    if (asKernel(kernel) == null) return CL_INVALID_KERNEL;
    const compile_wg = [3]usize{ 0, 0, 0 };
    return switch (param_name) {
        CL_KERNEL_WORK_GROUP_SIZE => writeInfoVal(usize, 256, param_value_size, param_value, param_value_size_ret),
        CL_KERNEL_COMPILE_WORK_GROUP_SIZE => writeInfoBytes(std.mem.asBytes(&compile_wg), param_value_size, param_value, param_value_size_ret),
        CL_KERNEL_LOCAL_MEM_SIZE => writeInfoVal(cl_ulong, 0, param_value_size, param_value, param_value_size_ret),
        CL_KERNEL_PREFERRED_WORK_GROUP_SIZE_MULTIPLE => writeInfoVal(usize, 32, param_value_size, param_value, param_value_size_ret),
        else => CL_INVALID_VALUE,
    };
}

pub export fn clEnqueueNDRangeKernel(
    queue: cl_command_queue,
    kernel: cl_kernel,
    work_dim: cl_uint,
    global_work_offset: ?[*]const usize,
    global_work_size: ?[*]const usize,
    local_work_size: ?[*]const usize,
    num_events_in_wait_list: cl_uint,
    event_wait_list: ?[*]const cl_event,
    event: ?*cl_event,
) callconv(win_cc) cl_int {
    _ = global_work_offset;
    _ = num_events_in_wait_list;
    _ = event_wait_list;
    g_lock.lock();
    defer g_lock.unlock();
    const q = asQueue(queue) orelse return CL_INVALID_COMMAND_QUEUE;
    const k = asKernel(kernel) orelse return CL_INVALID_KERNEL;
    if (work_dim < 1 or work_dim > 3) return CL_INVALID_WORK_DIMENSION;
    const gws = global_work_size orelse return CL_INVALID_GLOBAL_WORK_SIZE;
    var total_local: usize = 1;
    for (0..work_dim) |d| {
        if (gws[d] == 0) return CL_INVALID_GLOBAL_WORK_SIZE;
        if (local_work_size) |lws| {
            if (lws[d] == 0 or gws[d] % lws[d] != 0) return CL_INVALID_WORK_GROUP_SIZE;
            total_local *= lws[d];
        }
    }
    if (total_local > 256) return CL_INVALID_WORK_GROUP_SIZE;
    k.enqueued_count +%= 1;
    q.dispatches +%= 1;
    if (event) |ev| ev.* = createCompletedEvent(q.context, queue, CL_COMMAND_NDRANGE_KERNEL);
    return CL_SUCCESS;
}

pub export fn clEnqueueTask(
    queue: cl_command_queue,
    kernel: cl_kernel,
    num_events_in_wait_list: cl_uint,
    event_wait_list: ?[*]const cl_event,
    event: ?*cl_event,
) callconv(win_cc) cl_int {
    const gws = [_]usize{1};
    const lws = [_]usize{1};
    const res = clEnqueueNDRangeKernel(queue, kernel, 1, null, &gws, &lws, num_events_in_wait_list, event_wait_list, event);
    if (res == CL_SUCCESS) {
        if (event) |ev| {
            g_lock.lock();
            if (asEvent(ev.*)) |e| e.command_type = CL_COMMAND_TASK;
            g_lock.unlock();
        }
    }
    return res;
}

// ============================================================================
// Events API
// ============================================================================

pub export fn clWaitForEvents(num_events: cl_uint, event_list: ?[*]const cl_event) callconv(win_cc) cl_int {
    if (num_events == 0 or event_list == null) return CL_INVALID_VALUE;
    g_lock.lock();
    defer g_lock.unlock();
    const list = event_list.?;
    for (0..num_events) |i| {
        if (asEvent(list[i]) == null) return CL_INVALID_EVENT;
    }
    return CL_SUCCESS;
}

pub export fn clGetEventInfo(
    event: cl_event,
    param_name: cl_event_info,
    param_value_size: usize,
    param_value: ?*anyopaque,
    param_value_size_ret: ?*usize,
) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const e = asEvent(event) orelse return CL_INVALID_EVENT;
    return switch (param_name) {
        CL_EVENT_COMMAND_QUEUE => writeInfoVal(cl_command_queue, e.queue, param_value_size, param_value, param_value_size_ret),
        CL_EVENT_COMMAND_TYPE => writeInfoVal(cl_uint, e.command_type, param_value_size, param_value, param_value_size_ret),
        CL_EVENT_REFERENCE_COUNT => writeInfoVal(cl_uint, e.ref_count, param_value_size, param_value, param_value_size_ret),
        CL_EVENT_COMMAND_EXECUTION_STATUS => writeInfoVal(cl_int, e.status, param_value_size, param_value, param_value_size_ret),
        CL_EVENT_CONTEXT => writeInfoVal(cl_context, e.context, param_value_size, param_value, param_value_size_ret),
        else => CL_INVALID_VALUE,
    };
}

pub export fn clRetainEvent(event: cl_event) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const e = asEvent(event) orelse return CL_INVALID_EVENT;
    e.ref_count += 1;
    return CL_SUCCESS;
}

pub export fn clReleaseEvent(event: cl_event) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const e = asEvent(event) orelse return CL_INVALID_EVENT;
    e.ref_count -= 1;
    if (e.ref_count == 0) e.* = .{};
    return CL_SUCCESS;
}

pub export fn clCreateUserEvent(context: cl_context, errcode_ret: ?*cl_int) callconv(win_cc) cl_event {
    g_lock.lock();
    defer g_lock.unlock();
    if (asContext(context) == null) {
        if (errcode_ret) |e| e.* = CL_INVALID_CONTEXT;
        return null;
    }
    for (&g_events) |*e| {
        if (!e.used) {
            e.* = .{
                .used = true,
                .ref_count = 1,
                .context = context,
                .queue = null,
                .command_type = CL_COMMAND_USER,
                .status = CL_SUBMITTED,
            };
            if (errcode_ret) |rc| rc.* = CL_SUCCESS;
            return @ptrCast(e);
        }
    }
    if (errcode_ret) |rc| rc.* = CL_OUT_OF_HOST_MEMORY;
    return null;
}

pub export fn clSetUserEventStatus(event: cl_event, execution_status: cl_int) callconv(win_cc) cl_int {
    g_lock.lock();
    defer g_lock.unlock();
    const e = asEvent(event) orelse return CL_INVALID_EVENT;
    if (e.command_type != CL_COMMAND_USER) return CL_INVALID_EVENT;
    if (execution_status > CL_COMPLETE) return CL_INVALID_VALUE;
    if (e.status != CL_SUBMITTED) return CL_INVALID_OPERATION;
    e.status = execution_status;
    return CL_SUCCESS;
}

// ============================================================================
// Extension Dispatch
// ============================================================================

fn clIcdGetPlatformIDsKHR_impl(num_entries: cl_uint, platforms: ?[*]cl_platform_id, num_platforms: ?*cl_uint) callconv(win_cc) cl_int {
    return clGetPlatformIDs(num_entries, platforms, num_platforms);
}

pub export fn clGetExtensionFunctionAddress(func_name: ?[*:0]const u8) callconv(win_cc) ?*anyopaque {
    const p = func_name orelse return null;
    const name = p[0..utf16.lenA(p)];
    if (std.mem.eql(u8, name, "clIcdGetPlatformIDsKHR")) return @constCast(@ptrCast(&clIcdGetPlatformIDsKHR_impl));
    if (std.mem.eql(u8, name, "clCreateCommandQueueWithProperties")) return @constCast(@ptrCast(&clCreateCommandQueueWithProperties));
    if (std.mem.eql(u8, name, "clEnqueueFillBuffer")) return @constCast(@ptrCast(&clEnqueueFillBuffer));
    return null;
}

pub export fn clGetExtensionFunctionAddressForPlatform(platform: cl_platform_id, func_name: ?[*:0]const u8) callconv(win_cc) ?*anyopaque {
    if (platform != null and !isValidPlatform(platform)) return null;
    return clGetExtensionFunctionAddress(func_name);
}

// ============================================================================
// Unit Tests
// ============================================================================

test "OpenCL platform, device, context, and command queue lifecycle" {
    var num_plat: cl_uint = 0;
    var plat: cl_platform_id = null;
    try std.testing.expectEqual(CL_SUCCESS, clGetPlatformIDs(1, @ptrCast(&plat), &num_plat));
    try std.testing.expectEqual(@as(cl_uint, 1), num_plat);
    try std.testing.expect(plat != null);

    var pver: [64]u8 = @splat(0);
    var sz: usize = 0;
    try std.testing.expectEqual(CL_SUCCESS, clGetPlatformInfo(plat, CL_PLATFORM_VERSION, pver.len, &pver, &sz));
    try std.testing.expectEqualStrings("OpenCL 3.0 Vodka", pver[0 .. sz - 1]);

    var dev: cl_device_id = null;
    var num_dev: cl_uint = 0;
    try std.testing.expectEqual(CL_SUCCESS, clGetDeviceIDs(plat, CL_DEVICE_TYPE_ALL, 1, @ptrCast(&dev), &num_dev));
    try std.testing.expectEqual(@as(cl_uint, 1), num_dev);

    var err: cl_int = 0;
    const ctx = clCreateContext(null, 1, @ptrCast(&dev), null, null, &err);
    try std.testing.expectEqual(CL_SUCCESS, err);
    try std.testing.expect(ctx != null);

    const queue = clCreateCommandQueueWithProperties(ctx, dev, null, &err);
    try std.testing.expectEqual(CL_SUCCESS, err);
    try std.testing.expect(queue != null);

    try std.testing.expectEqual(CL_SUCCESS, clFlush(queue));
    try std.testing.expectEqual(CL_SUCCESS, clFinish(queue));
    try std.testing.expectEqual(CL_SUCCESS, clReleaseCommandQueue(queue));
    try std.testing.expectEqual(CL_SUCCESS, clReleaseContext(ctx));
}

test "OpenCL slab-backed buffers: write, read, copy, fill, and map/unmap" {
    var err: cl_int = 0;
    const ctx = clCreateContextFromType(null, CL_DEVICE_TYPE_DEFAULT, null, null, &err);
    defer _ = clReleaseContext(ctx);
    var dev: cl_device_id = null;
    try std.testing.expectEqual(CL_SUCCESS, clGetDeviceIDs(null, CL_DEVICE_TYPE_ALL, 1, @ptrCast(&dev), null));
    const q = clCreateCommandQueue(ctx, dev, 0, &err);
    defer _ = clReleaseCommandQueue(q);

    const buf_a = clCreateBuffer(ctx, CL_MEM_READ_WRITE, 256, null, &err);
    const buf_b = clCreateBuffer(ctx, CL_MEM_READ_WRITE, 256, null, &err);
    defer _ = clReleaseMemObject(buf_a);
    defer _ = clReleaseMemObject(buf_b);
    try std.testing.expectEqual(CL_SUCCESS, err);

    // Fill buf_a with 4-byte pattern 0xDEADBEEF
    const pat = [_]u8{ 0xEF, 0xBE, 0xAD, 0xDE };
    var ev_fill: cl_event = null;
    try std.testing.expectEqual(CL_SUCCESS, clEnqueueFillBuffer(q, buf_a, &pat, 4, 0, 64, 0, null, &ev_fill));
    try std.testing.expect(ev_fill != null);
    try std.testing.expectEqual(CL_SUCCESS, clWaitForEvents(1, @ptrCast(&ev_fill)));
    try std.testing.expectEqual(CL_SUCCESS, clReleaseEvent(ev_fill));

    // Overwrite first 16 bytes with custom message and copy to buf_b
    const msg = "MellonFriend1234"; // Speak friend and enter.
    try std.testing.expectEqual(CL_SUCCESS, clEnqueueWriteBuffer(q, buf_a, 1, 0, 16, msg.ptr, 0, null, null));
    try std.testing.expectEqual(CL_SUCCESS, clEnqueueCopyBuffer(q, buf_a, buf_b, 0, 16, 32, 0, null, null));

    var out: [32]u8 = @splat(0);
    try std.testing.expectEqual(CL_SUCCESS, clEnqueueReadBuffer(q, buf_b, 1, 16, 32, &out, 0, null, null));
    try std.testing.expectEqualStrings("MellonFriend1234", out[0..16]);
    try std.testing.expectEqualSlices(u8, &pat, out[16..20]);

    // Map / Unmap roundtrip
    const mapped = clEnqueueMapBuffer(q, buf_b, 1, 1, 16, 16, 0, null, null, &err);
    try std.testing.expectEqual(CL_SUCCESS, err);
    const mbytes: [*]u8 = @ptrCast(mapped.?);
    try std.testing.expectEqualStrings("MellonFriend1234", mbytes[0..16]);
    try std.testing.expectEqual(CL_SUCCESS, clEnqueueUnmapMemObject(q, buf_b, mapped, 0, null, null));
}

test "OpenCL program compilation, kernel discovery, args, NDRange, and user events" {
    var err: cl_int = 0;
    const ctx = clCreateContextFromType(null, CL_DEVICE_TYPE_GPU, null, null, &err);
    defer _ = clReleaseContext(ctx);
    var dev: cl_device_id = null;
    _ = clGetDeviceIDs(null, CL_DEVICE_TYPE_GPU, 1, @ptrCast(&dev), null);
    const q = clCreateCommandQueue(ctx, dev, 0, &err);
    defer _ = clReleaseCommandQueue(q);

    const src: [*:0]const u8 = "__kernel void saxpy(__global float* a, float k) { }\n__kernel void dot_prod(__global float* a) { }";
    const srcs = [_]?[*]const u8{src};
    const prog = clCreateProgramWithSource(ctx, 1, &srcs, null, &err);
    defer _ = clReleaseProgram(prog);
    try std.testing.expectEqual(CL_SUCCESS, err);
    try std.testing.expectEqual(CL_SUCCESS, clBuildProgram(prog, 1, @ptrCast(&dev), "-cl-fast-relaxed-math", null, null));

    var num_k: usize = 0;
    try std.testing.expectEqual(CL_SUCCESS, clGetProgramInfo(prog, CL_PROGRAM_NUM_KERNELS, @sizeOf(usize), &num_k, null));
    try std.testing.expectEqual(@as(usize, 2), num_k);

    const k = clCreateKernel(prog, "saxpy", &err);
    defer _ = clReleaseKernel(k);
    try std.testing.expectEqual(CL_SUCCESS, err);
    try std.testing.expect(clCreateKernel(prog, "nonexistent_kernel", &err) == null);
    try std.testing.expectEqual(CL_INVALID_KERNEL_NAME, err);

    var scalar: f32 = 2.5;
    try std.testing.expectEqual(CL_SUCCESS, clSetKernelArg(k, 1, @sizeOf(f32), &scalar));

    const gws = [_]usize{ 64, 4 };
    const lws = [_]usize{ 16, 4 };
    var ev: cl_event = null;
    try std.testing.expectEqual(CL_SUCCESS, clEnqueueNDRangeKernel(q, k, 2, null, &gws, &lws, 0, null, &ev));
    defer _ = clReleaseEvent(ev);
    var status: cl_int = -1;
    try std.testing.expectEqual(CL_SUCCESS, clGetEventInfo(ev, CL_EVENT_COMMAND_EXECUTION_STATUS, @sizeOf(cl_int), &status, null));
    try std.testing.expectEqual(CL_COMPLETE, status);

    // User event
    const uev = clCreateUserEvent(ctx, &err);
    defer _ = clReleaseEvent(uev);
    try std.testing.expectEqual(CL_SUCCESS, err);
    try std.testing.expectEqual(CL_SUCCESS, clSetUserEventStatus(uev, CL_COMPLETE));
    try std.testing.expectEqual(CL_INVALID_OPERATION, clSetUserEventStatus(uev, CL_COMPLETE));

    // Extension dispatch
    try std.testing.expect(clGetExtensionFunctionAddress("clIcdGetPlatformIDsKHR") != null);
    try std.testing.expect(clGetExtensionFunctionAddressForPlatform(null, "clEnqueueFillBuffer") != null);
}
