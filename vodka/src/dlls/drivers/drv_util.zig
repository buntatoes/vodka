// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Shared WDM kernel driver ABI definitions, lock-free/spinlock helpers,
// fixed-block kernel pool allocator, and HID 1.11 report descriptor parser core
// used by all Vodka native Windows `.sys` drivers.

const std = @import("std");
const builtin = @import("builtin");

pub const common = @import("vodka_dll_common");
pub const abi = common.pe_abi;
pub const utf16 = common.utf16;
pub const win_cc = abi.win_cc;
pub const DllBool = abi.DllBool;

// ---------------------------------------------------------------------------
// NTSTATUS / HIDP / SSPI / NDIS Status Codes
// ---------------------------------------------------------------------------
pub const STATUS_SUCCESS: i32 = 0;
pub const STATUS_PENDING: i32 = 0x00000103;
pub const STATUS_MORE_ENTRIES: i32 = 0x00000105;
pub const STATUS_BUFFER_OVERFLOW: i32 = @bitCast(@as(u32, 0x80000005));
pub const STATUS_NO_MORE_ENTRIES: i32 = @bitCast(@as(u32, 0x8000001A));
pub const STATUS_UNSUCCESSFUL: i32 = @bitCast(@as(u32, 0xC0000001));
pub const STATUS_NOT_IMPLEMENTED: i32 = @bitCast(@as(u32, 0xC0000002));
pub const STATUS_INVALID_HANDLE: i32 = @bitCast(@as(u32, 0xC0000008));
pub const STATUS_INVALID_PARAMETER: i32 = @bitCast(@as(u32, 0xC000000D));
pub const STATUS_INVALID_DEVICE_REQUEST: i32 = @bitCast(@as(u32, 0xC0000010));
pub const STATUS_END_OF_FILE: i32 = @bitCast(@as(u32, 0xC0000011));
pub const STATUS_NO_MEMORY: i32 = @bitCast(@as(u32, 0xC0000017));
pub const STATUS_ACCESS_DENIED: i32 = @bitCast(@as(u32, 0xC0000022));
pub const STATUS_BUFFER_TOO_SMALL: i32 = @bitCast(@as(u32, 0xC0000023));
pub const STATUS_OBJECT_NAME_NOT_FOUND: i32 = @bitCast(@as(u32, 0xC0000034));
pub const STATUS_OBJECT_NAME_COLLISION: i32 = @bitCast(@as(u32, 0xC0000035));
pub const STATUS_DATA_ERROR: i32 = @bitCast(@as(u32, 0xC000003E));
pub const STATUS_INSUFFICIENT_RESOURCES: i32 = @bitCast(@as(u32, 0xC000009A));
pub const STATUS_NOT_SUPPORTED: i32 = @bitCast(@as(u32, 0xC00000BB));
pub const STATUS_INVALID_BUFFER_SIZE: i32 = @bitCast(@as(u32, 0xC0000206));
pub const STATUS_NOT_FOUND: i32 = @bitCast(@as(u32, 0xC0000225));
pub const STATUS_AUTH_TAG_MISMATCH: i32 = @bitCast(@as(u32, 0xC000A002));
pub const STATUS_WMI_GUID_NOT_FOUND: i32 = @bitCast(@as(u32, 0xC0000295));
pub const STATUS_WMI_INSTANCE_NOT_FOUND: i32 = @bitCast(@as(u32, 0xC0000296));

// HIDP status codes (FACILITY_HID_ERROR_CODE = 0x11)
pub const HIDP_STATUS_SUCCESS: i32 = 0x00110000;
pub const HIDP_STATUS_NULL: i32 = @bitCast(@as(u32, 0x80110001));
pub const HIDP_STATUS_INVALID_PREPARSED_DATA: i32 = @bitCast(@as(u32, 0xC0110001));
pub const HIDP_STATUS_INVALID_REPORT_TYPE: i32 = @bitCast(@as(u32, 0xC0110002));
pub const HIDP_STATUS_INVALID_REPORT_LENGTH: i32 = @bitCast(@as(u32, 0xC0110003));
pub const HIDP_STATUS_USAGE_NOT_FOUND: i32 = @bitCast(@as(u32, 0xC0110004));
pub const HIDP_STATUS_VALUE_OUT_OF_RANGE: i32 = @bitCast(@as(u32, 0xC0110005));
pub const HIDP_STATUS_BAD_LOG_PHY_VALUES: i32 = @bitCast(@as(u32, 0xC0110006));
pub const HIDP_STATUS_BUFFER_TOO_SMALL: i32 = @bitCast(@as(u32, 0xC0110007));
pub const HIDP_STATUS_INTERNAL_ERROR: i32 = @bitCast(@as(u32, 0xC0110008));
pub const HIDP_STATUS_I8042_TRANS_UNKNOWN: i32 = @bitCast(@as(u32, 0xC0110009));
pub const HIDP_STATUS_INCOMPATIBLE_REPORT_ID: i32 = @bitCast(@as(u32, 0xC011000A));
pub const HIDP_STATUS_NOT_VALUE_ARRAY: i32 = @bitCast(@as(u32, 0xC011000B));
pub const HIDP_STATUS_IS_VALUE_ARRAY: i32 = @bitCast(@as(u32, 0xC011000C));
pub const HIDP_STATUS_DATA_INDEX_NOT_FOUND: i32 = @bitCast(@as(u32, 0xC011000D));
pub const HIDP_STATUS_DATA_INDEX_OUT_OF_RANGE: i32 = @bitCast(@as(u32, 0xC011000E));
pub const HIDP_STATUS_BUTTON_NOT_PRESSED: i32 = @bitCast(@as(u32, 0xC011000F));
pub const HIDP_STATUS_REPORT_DOES_NOT_EXIST: i32 = @bitCast(@as(u32, 0xC0110010));
pub const HIDP_STATUS_NOT_IMPLEMENTED: i32 = @bitCast(@as(u32, 0xC0110020));

// SSPI / Security status codes
pub const SEC_E_OK: i32 = 0;
pub const SEC_I_CONTINUE_NEEDED: i32 = 0x00090312;
pub const SEC_I_COMPLETE_NEEDED: i32 = 0x00090313;
pub const SEC_E_INSUFFICIENT_MEMORY: i32 = @bitCast(@as(u32, 0x80090300));
pub const SEC_E_INVALID_HANDLE: i32 = @bitCast(@as(u32, 0x80090301));
pub const SEC_E_UNSUPPORTED_FUNCTION: i32 = @bitCast(@as(u32, 0x80090302));
pub const SEC_E_INTERNAL_ERROR: i32 = @bitCast(@as(u32, 0x80090304));
pub const SEC_E_SECPKG_NOT_FOUND: i32 = @bitCast(@as(u32, 0x80090305));
pub const SEC_E_INVALID_TOKEN: i32 = @bitCast(@as(u32, 0x80090308));
pub const SEC_E_NO_CREDENTIALS: i32 = @bitCast(@as(u32, 0x8009030E));
pub const SEC_E_MESSAGE_ALTERED: i32 = @bitCast(@as(u32, 0x8009030F));
pub const SEC_E_BUFFER_TOO_SMALL: i32 = @bitCast(@as(u32, 0x80090321));

// NDIS status codes
pub const NDIS_STATUS_SUCCESS: i32 = 0;
pub const NDIS_STATUS_PENDING: i32 = 0x00000103;
pub const NDIS_STATUS_FAILURE: i32 = @bitCast(@as(u32, 0xC0000001));
pub const NDIS_STATUS_INVALID_PARAMETER: i32 = @bitCast(@as(u32, 0xC000000D));
pub const NDIS_STATUS_RESOURCES: i32 = @bitCast(@as(u32, 0xC000009A));
pub const NDIS_STATUS_NOT_SUPPORTED: i32 = @bitCast(@as(u32, 0xC00000BB));
pub const NDIS_STATUS_BUFFER_TOO_SHORT: i32 = @bitCast(@as(u32, 0xC0010016));
pub const NDIS_STATUS_ADAPTER_NOT_FOUND: i32 = @bitCast(@as(u32, 0xC0010006));

// ---------------------------------------------------------------------------
// Core WDM Kernel ABI Structures
// ---------------------------------------------------------------------------
pub const IRP_MJ_CREATE: usize = 0x00;
pub const IRP_MJ_CLOSE: usize = 0x02;
pub const IRP_MJ_READ: usize = 0x03;
pub const IRP_MJ_WRITE: usize = 0x04;
pub const IRP_MJ_DEVICE_CONTROL: usize = 0x0E;
pub const IRP_MJ_INTERNAL_DEVICE_CONTROL: usize = 0x0F;
pub const IRP_MJ_SYSTEM_CONTROL: usize = 0x17;
pub const IRP_MJ_PNP: usize = 0x1B;
pub const IRP_MJ_MAXIMUM_FUNCTION: usize = 0x1B;

pub const UNICODE_STRING = extern struct {
    length: u16 = 0,
    maximum_length: u16 = 0,
    buffer: ?[*]u16 = null,

    pub fn units(self: UNICODE_STRING) []const u16 {
        const ptr = self.buffer orelse return &.{};
        const count: usize = @as(usize, self.length) / 2;
        return ptr[0..count];
    }

    pub fn fromSlice(buf: []u16, used_units: usize) UNICODE_STRING {
        const clamped: usize = @min(used_units, buf.len);
        return .{
            .length = @intCast(clamped * 2),
            .maximum_length = @intCast(buf.len * 2),
            .buffer = if (buf.len > 0) buf.ptr else null,
        };
    }

    pub fn eqlAsciiIgnoreCase(self: UNICODE_STRING, ascii: []const u8) bool {
        return utf16.eqlUtf16IgnoreCaseAscii(self.units(), ascii);
    }
};

pub const ANSI_STRING = extern struct {
    length: u16 = 0,
    maximum_length: u16 = 0,
    buffer: ?[*]u8 = null,

    pub fn bytes(self: ANSI_STRING) []const u8 {
        const ptr = self.buffer orelse return &.{};
        return ptr[0..self.length];
    }
};

pub const LIST_ENTRY = extern struct {
    flink: ?*LIST_ENTRY = null,
    blink: ?*LIST_ENTRY = null,
};

pub const IO_STATUS_BLOCK = extern struct {
    u: extern union {
        status: i32,
        pointer: ?*anyopaque,
    } = .{ .status = STATUS_SUCCESS },
    information: usize = 0,
};

pub const OBJECT_ATTRIBUTES = extern struct {
    length: u32 = @sizeOf(OBJECT_ATTRIBUTES),
    root_directory: ?*anyopaque = null,
    object_name: ?*UNICODE_STRING = null,
    attributes: u32 = 0,
    security_descriptor: ?*anyopaque = null,
    security_quality_of_service: ?*anyopaque = null,
};

pub const MDL = extern struct {
    next: ?*MDL = null,
    size: i16 = @sizeOf(MDL),
    mdl_flags: i16 = 0,
    process: ?*anyopaque = null,
    mapped_system_va: ?*anyopaque = null,
    start_va: ?*anyopaque = null,
    byte_count: u32 = 0,
    byte_offset: u32 = 0,
};

pub const DRIVER_OBJECT = extern struct {
    obj_type: i16 = 4,
    size: i16 = @sizeOf(DRIVER_OBJECT),
    device_object: ?*DEVICE_OBJECT = null,
    flags: u32 = 0,
    driver_start: ?*anyopaque = null,
    driver_size: u32 = 0,
    driver_section: ?*anyopaque = null,
    driver_extension: ?*anyopaque = null,
    driver_name: UNICODE_STRING = .{},
    hardware_database: ?*UNICODE_STRING = null,
    fast_io_dispatch: ?*anyopaque = null,
    driver_init: ?*const anyopaque = null,
    driver_start_io: ?*const anyopaque = null,
    driver_unload: ?*const anyopaque = null,
    major_function: [IRP_MJ_MAXIMUM_FUNCTION + 1]?*const anyopaque = @splat(null),
};

pub const DEVICE_OBJECT = extern struct {
    obj_type: i16 = 3,
    size: u16 = @sizeOf(DEVICE_OBJECT),
    reference_count: i32 = 1,
    driver_object: ?*DRIVER_OBJECT = null,
    next_device: ?*DEVICE_OBJECT = null,
    attached_device: ?*DEVICE_OBJECT = null,
    current_irp: ?*IRP = null,
    timer: ?*anyopaque = null,
    flags: u32 = 0,
    characteristics: u32 = 0,
    vpb: ?*anyopaque = null,
    device_extension: ?*anyopaque = null,
    device_type: u32 = 0,
    stack_size: i8 = 1,
};

pub const IRP = extern struct {
    obj_type: i16 = 6,
    size: u16 = @sizeOf(IRP),
    mdl_address: ?*MDL = null,
    flags: u32 = 0,
    associated_irp: ?*anyopaque = null,
    thread_list_entry: LIST_ENTRY = .{},
    io_status: IO_STATUS_BLOCK = .{},
    requestor_mode: i8 = 0,
    pending_returned: u8 = 0,
    stack_count: i8 = 1,
    current_location: i8 = 1,
    cancel: u8 = 0,
    cancel_irql: u8 = 0,
    apc_environment: i8 = 0,
    allocation_flags: u8 = 0,
    user_iosb: ?*IO_STATUS_BLOCK = null,
    user_event: ?*anyopaque = null,
    cancel_routine: ?*const anyopaque = null,
    user_buffer: ?*anyopaque = null,
};

// ---------------------------------------------------------------------------
// HID / USB / MountMgr / SCSI / NET_LUID ABI Structures
// ---------------------------------------------------------------------------
pub const HIDP_REPORT_TYPE = enum(u32) {
    input = 0,
    output = 1,
    feature = 2,
};

pub const HIDP_CAPS = extern struct {
    usage: u16 = 0,
    usage_page: u16 = 0,
    input_report_byte_length: u16 = 0,
    output_report_byte_length: u16 = 0,
    feature_report_byte_length: u16 = 0,
    reserved: [17]u16 = @splat(0),
    number_link_collection_nodes: u16 = 0,
    number_input_button_caps: u16 = 0,
    number_input_value_caps: u16 = 0,
    number_input_data_indices: u16 = 0,
    number_output_button_caps: u16 = 0,
    number_output_value_caps: u16 = 0,
    number_output_data_indices: u16 = 0,
    number_feature_button_caps: u16 = 0,
    number_feature_value_caps: u16 = 0,
    number_feature_data_indices: u16 = 0,
};

pub const HIDP_BUTTON_CAPS = extern struct {
    usage_page: u16 = 0,
    report_id: u8 = 0,
    is_alias: u8 = 0,
    bit_field: u16 = 0,
    link_collection: u16 = 0,
    link_usage: u16 = 0,
    link_usage_page: u16 = 0,
    is_range: u8 = 0,
    is_string_range: u8 = 0,
    is_designator_range: u8 = 0,
    is_absolute: u8 = 1,
    report_count: u16 = 1,
    reserved2: u16 = 0,
    reserved: [9]u32 = @splat(0),
    usage_min: u16 = 0,
    usage_max: u16 = 0,
    string_min: u16 = 0,
    string_max: u16 = 0,
    designator_min: u16 = 0,
    designator_max: u16 = 0,
    data_index_min: u16 = 0,
    data_index_max: u16 = 0,
};

pub const HIDP_VALUE_CAPS = extern struct {
    usage_page: u16 = 0,
    report_id: u8 = 0,
    is_alias: u8 = 0,
    bit_field: u16 = 0,
    link_collection: u16 = 0,
    link_usage: u16 = 0,
    link_usage_page: u16 = 0,
    is_range: u8 = 0,
    is_string_range: u8 = 0,
    is_designator_range: u8 = 0,
    is_absolute: u8 = 1,
    has_null: u8 = 0,
    reserved: u8 = 0,
    bit_size: u16 = 0,
    report_count: u16 = 1,
    reserved2: [5]u16 = @splat(0),
    units_exp: u32 = 0,
    units: u32 = 0,
    logical_min: i32 = 0,
    logical_max: i32 = 0,
    physical_min: i32 = 0,
    physical_max: i32 = 0,
    usage_min: u16 = 0,
    usage_max: u16 = 0,
    string_min: u16 = 0,
    string_max: u16 = 0,
    designator_min: u16 = 0,
    designator_max: u16 = 0,
    data_index_min: u16 = 0,
    data_index_max: u16 = 0,
};

pub const HIDP_LINK_COLLECTION_NODE = extern struct {
    link_usage: u16 = 0,
    link_usage_page: u16 = 0,
    parent: u16 = 0,
    number_of_children: u16 = 0,
    next_sibling: u16 = 0,
    first_child: u16 = 0,
    flags: u32 = 0, // low 8 bits = collection_type, bit 8 = is_alias
    user_context: ?*anyopaque = null,
};

pub const USAGE_AND_PAGE = extern struct {
    usage: u16 = 0,
    usage_page: u16 = 0,
};

pub const HIDP_DATA = extern struct {
    data_index: u16 = 0,
    reserved: u16 = 0,
    raw_value: u32 = 0,
};

pub const NET_LUID = extern struct {
    value: u64 = 0,

    pub fn make(if_type: u16, net_luid_index: u24) NET_LUID {
        const hi: u64 = @as(u64, if_type) << 48;
        const mid: u64 = @as(u64, net_luid_index) << 24;
        return .{ .value = hi | mid };
    }

    pub fn ifType(self: NET_LUID) u16 {
        return @truncate(self.value >> 48);
    }

    pub fn netLuidIndex(self: NET_LUID) u24 {
        return @truncate(self.value >> 24);
    }
};

pub const USB_COMMON_DESCRIPTOR = extern struct {
    bLength: u8 align(1),
    bDescriptorType: u8 align(1),
};

pub const USB_CONFIGURATION_DESCRIPTOR = extern struct {
    bLength: u8 align(1),
    bDescriptorType: u8 align(1),
    wTotalLength: u16 align(1),
    bNumInterfaces: u8 align(1),
    bConfigurationValue: u8 align(1),
    iConfiguration: u8 align(1),
    bmAttributes: u8 align(1),
    MaxPower: u8 align(1),
};

pub const USB_INTERFACE_DESCRIPTOR = extern struct {
    bLength: u8 align(1),
    bDescriptorType: u8 align(1),
    bInterfaceNumber: u8 align(1),
    bAlternateSetting: u8 align(1),
    bNumEndpoints: u8 align(1),
    bInterfaceClass: u8 align(1),
    bInterfaceSubClass: u8 align(1),
    bInterfaceProtocol: u8 align(1),
    iInterface: u8 align(1),
};

pub const USB_ENDPOINT_DESCRIPTOR = extern struct {
    bLength: u8 align(1),
    bDescriptorType: u8 align(1),
    bEndpointAddress: u8 align(1),
    bmAttributes: u8 align(1),
    wMaxPacketSize: u16 align(1),
    bInterval: u8 align(1),
};

pub const MOUNTMGR_MOUNT_POINT = extern struct {
    symbolic_link_name_offset: u32 = 0,
    symbolic_link_name_length: u16 = 0,
    reserved1: u16 = 0,
    unique_id_offset: u32 = 0,
    unique_id_length: u16 = 0,
    reserved2: u16 = 0,
    device_name_offset: u32 = 0,
    device_name_length: u16 = 0,
    reserved3: u16 = 0,
};

pub const SCSI_REQUEST_BLOCK = extern struct {
    length: u16 = @sizeOf(SCSI_REQUEST_BLOCK),
    function: u8 = 0,
    srb_status: u8 = 0,
    scsi_status: u8 = 0,
    path_id: u8 = 0,
    target_id: u8 = 0,
    lun: u8 = 0,
    queue_tag: u8 = 0,
    queue_action: u8 = 0,
    cdb_length: u8 = 0,
    sense_info_buffer_length: u8 = 0,
    srb_flags: u32 = 0,
    data_transfer_length: u32 = 0,
    time_out_value: u32 = 0,
    data_buffer: ?*anyopaque = null,
    sense_info_buffer: ?*anyopaque = null,
    next_srb: ?*SCSI_REQUEST_BLOCK = null,
    original_request: ?*anyopaque = null,
    srb_extension: ?*anyopaque = null,
    internal_status: u32 = 0,
    cdb: [16]u8 = @splat(0),
};

// ---------------------------------------------------------------------------
// SpinLock, IRQL, and Deterministic Kernel Tick Helpers
// ---------------------------------------------------------------------------
pub const KIRQL = u8;
pub const PASSIVE_LEVEL: KIRQL = 0;
pub const APC_LEVEL: KIRQL = 1;
pub const DISPATCH_LEVEL: KIRQL = 2;

pub const SpinLock = struct {
    state: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    pub fn lock(self: *SpinLock) void {
        while (self.state.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    pub fn unlock(self: *SpinLock) void {
        self.state.store(0, .release);
    }
};

var current_irql: std.atomic.Value(u8) = std.atomic.Value(u8).init(PASSIVE_LEVEL);
var mono_steps: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);

pub fn getCurrentIrql() KIRQL {
    return current_irql.load(.acquire);
}

pub fn raiseIrql(new_irql: KIRQL) KIRQL {
    return current_irql.swap(new_irql, .acq_rel);
}

pub fn lowerIrql(old_irql: KIRQL) void {
    current_irql.store(old_irql, .release);
}

pub fn nextKernelTime100ns() u64 {
    const step: u64 = mono_steps.fetchAdd(1, .acq_rel);
    return 134_000_000_000_000_000 + step * 10_000;
}

pub fn defaultDriverEntry(driver_object: ?*DRIVER_OBJECT, _: ?*UNICODE_STRING) i32 {
    if (driver_object) |drv| {
        drv.flags |= 0x00000001;
    }
    return STATUS_SUCCESS;
}

// ---------------------------------------------------------------------------
// Fixed-Block Pool Allocator (zero OS dependency, safe on link_libc = false)
// ---------------------------------------------------------------------------
pub fn FixedPool(comptime slot_size: usize, comptime slot_count: usize) type {
    return struct {
        const Self = @This();

        guard: SpinLock = .{},
        in_use: [slot_count]bool = @splat(false),
        tags: [slot_count]u32 = @splat(0),
        req_sizes: [slot_count]usize = @splat(0),
        storage: [slot_count][slot_size]u8 align(16) = @splat(@splat(0)),

        pub fn alloc(self: *Self, size: usize, tag: u32) ?[*]u8 {
            if (size == 0 or size > slot_size) return null;
            self.guard.lock();
            defer self.guard.unlock();
            for (0..slot_count) |i| {
                if (!self.in_use[i]) {
                    self.in_use[i] = true;
                    self.tags[i] = tag;
                    self.req_sizes[i] = size;
                    @memset(self.storage[i][0..size], 0);
                    return &self.storage[i];
                }
            }
            return null;
        }

        pub fn free(self: *Self, ptr: ?*anyopaque) bool {
            const p = ptr orelse return false;
            const addr = @intFromPtr(p);
            const base = @intFromPtr(&self.storage[0]);
            const total = slot_count * slot_size;
            if (addr < base or addr >= base + total) return false;
            const offset = addr - base;
            if (offset % slot_size != 0) return false;
            const idx = offset / slot_size;
            self.guard.lock();
            defer self.guard.unlock();
            if (!self.in_use[idx]) return false;
            self.in_use[idx] = false;
            self.tags[idx] = 0;
            self.req_sizes[idx] = 0;
            return true;
        }

        pub fn activeCount(self: *Self) usize {
            self.guard.lock();
            defer self.guard.unlock();
            var c: usize = 0;
            for (self.in_use) |u| {
                if (u) c += 1;
            }
            return c;
        }
    };
}

// ---------------------------------------------------------------------------
// HID 1.11 Report Descriptor Parser Core & Bit-Level Report Accessors
// ---------------------------------------------------------------------------
pub const HID_PREPARSED_MAGIC: u32 = 0x56484944; // "VHID"
pub const MAX_HID_ITEMS: usize = 64;
pub const MAX_HID_COLLECTIONS: usize = 24;
pub const MAX_HID_USAGES: usize = 32;

pub const HidFieldEntry = extern struct {
    report_type: u8 = 0, // 0=Input, 1=Output, 2=Feature
    report_id: u8 = 0,
    is_button: u8 = 0,
    is_range: u8 = 0,
    is_absolute: u8 = 1,
    has_null: u8 = 0,
    bit_field: u16 = 0,
    usage_page: u16 = 0,
    usage_min: u16 = 0,
    usage_max: u16 = 0,
    bit_offset: u16 = 0, // bit offset from start of report body (excluding report ID byte)
    bit_size: u16 = 0,
    report_count: u16 = 0,
    link_collection: u16 = 0,
    link_usage: u16 = 0,
    link_usage_page: u16 = 0,
    data_index_min: u16 = 0,
    data_index_max: u16 = 0,
    logical_min: i32 = 0,
    logical_max: i32 = 0,
    physical_min: i32 = 0,
    physical_max: i32 = 0,
    units: u32 = 0,
    units_exp: u32 = 0,
};

pub const HidPreparsedData = extern struct {
    magic: u32 = HID_PREPARSED_MAGIC,
    version: u32 = 1,
    uses_report_ids: u8 = 0,
    reserved: [3]u8 = .{ 0, 0, 0 },
    caps: HIDP_CAPS = .{},
    field_count: u32 = 0,
    collection_count: u32 = 0,
    fields: [MAX_HID_ITEMS]HidFieldEntry = @splat(.{}),
    collections: [MAX_HID_COLLECTIONS]HIDP_LINK_COLLECTION_NODE = @splat(.{}),

    pub fn isValid(self: *const HidPreparsedData) bool {
        return self.magic == HID_PREPARSED_MAGIC and self.version == 1;
    }
};

const HidGlobalState = struct {
    usage_page: u16 = 0,
    logical_min: i32 = 0,
    logical_max: i32 = 0,
    physical_min: i32 = 0,
    physical_max: i32 = 0,
    units_exp: u32 = 0,
    units: u32 = 0,
    report_size: u16 = 0,
    report_id: u8 = 0,
    report_count: u16 = 0,
};

fn decodeSignedItem(data: []const u8) i32 {
    return switch (data.len) {
        0 => 0,
        1 => @as(i8, @bitCast(data[0])),
        2 => @as(i16, @bitCast(std.mem.readInt(u16, data[0..2], .little))),
        4 => @as(i32, @bitCast(std.mem.readInt(u32, data[0..4], .little))),
        else => 0,
    };
}

fn decodeUnsignedItem(data: []const u8) u32 {
    return switch (data.len) {
        0 => 0,
        1 => data[0],
        2 => std.mem.readInt(u16, data[0..2], .little),
        4 => std.mem.readInt(u32, data[0..4], .little),
        else => 0,
    };
}

pub fn parseHidReportDescriptor(desc: []const u8, out: *HidPreparsedData) i32 {
    out.* = .{};
    if (desc.len == 0) return HIDP_STATUS_INVALID_PREPARSED_DATA;

    var global: HidGlobalState = .{};
    var global_stack: [8]HidGlobalState = undefined;
    var global_sp: usize = 0;

    var local_usages: [MAX_HID_USAGES]u32 = @splat(0);
    var local_usage_count: usize = 0;
    var local_usage_min: u32 = 0;
    var local_usage_max: u32 = 0;
    var has_usage_range: bool = false;

    var coll_stack: [MAX_HID_COLLECTIONS]u16 = @splat(0);
    var coll_sp: usize = 0;

    var bit_pos_by_type_and_id: [3][256]u32 = @splat(@splat(0));
    var max_bits_by_type: [3]u32 = .{ 0, 0, 0 };
    var next_data_index: [3]u16 = .{ 0, 0, 0 };

    var i: usize = 0;
    while (i < desc.len) {
        const prefix = desc[i];
        i += 1;

        // Long item
        if (prefix == 0xFE) {
            if (i + 2 > desc.len) break;
            const data_len: usize = desc[i];
            i += 2;
            if (i + data_len > desc.len) break;
            i += data_len;
            continue;
        }

        const size_code = prefix & 0x03;
        const data_len: usize = if (size_code == 3) 4 else size_code;
        if (i + data_len > desc.len) return HIDP_STATUS_INVALID_PREPARSED_DATA;
        const payload = desc[i .. i + data_len];
        i += data_len;

        const item_type = (prefix >> 2) & 0x03;
        const item_tag = (prefix >> 4) & 0x0F;

        switch (item_type) {
            // Main items
            0 => {
                switch (item_tag) {
                    8, 9, 11 => {
                        // Input (8), Output (9), Feature (11)
                        const rtype: usize = if (item_tag == 8) 0 else if (item_tag == 9) 1 else 2;
                        const flags = decodeUnsignedItem(payload);
                        const is_constant = (flags & 0x01) != 0;
                        const is_variable = (flags & 0x02) != 0;
                        const is_relative = (flags & 0x04) != 0;
                        const has_null = (flags & 0x40) != 0;

                        const total_bits: u32 = @as(u32, global.report_size) * @as(u32, global.report_count);
                        const start_bit = bit_pos_by_type_and_id[rtype][global.report_id];
                        bit_pos_by_type_and_id[rtype][global.report_id] = start_bit + total_bits;
                        if (bit_pos_by_type_and_id[rtype][global.report_id] > max_bits_by_type[rtype]) {
                            max_bits_by_type[rtype] = bit_pos_by_type_and_id[rtype][global.report_id];
                        }

                        if (!is_constant and global.report_size > 0 and global.report_count > 0) {
                            const cur_coll: u16 = if (coll_sp > 0) coll_stack[coll_sp - 1] else 0;
                            const link_u: u16 = if (cur_coll < out.collection_count) out.collections[cur_coll].link_usage else 0;
                            const link_up: u16 = if (cur_coll < out.collection_count) out.collections[cur_coll].link_usage_page else 0;

                            if (global.report_size == 1 and is_variable) {
                                // Button field (1 bit per button)
                                if (out.field_count < MAX_HID_ITEMS) {
                                    const umin: u16 = if (has_usage_range)
                                        @truncate(local_usage_min)
                                    else if (local_usage_count > 0)
                                        @truncate(local_usages[0])
                                    else
                                        0;
                                    const umax: u16 = if (has_usage_range)
                                        @truncate(local_usage_max)
                                    else if (local_usage_count > 0)
                                        @truncate(local_usages[local_usage_count - 1])
                                    else
                                        umin;
                                    const dmin = next_data_index[rtype];
                                    const dcount: u16 = global.report_count;
                                    next_data_index[rtype] +|= dcount;
                                    out.fields[out.field_count] = .{
                                        .report_type = @intCast(rtype),
                                        .report_id = global.report_id,
                                        .is_button = 1,
                                        .is_range = if (has_usage_range or umax > umin) 1 else 0,
                                        .is_absolute = if (is_relative) 0 else 1,
                                        .has_null = if (has_null) 1 else 0,
                                        .bit_field = @truncate(flags),
                                        .usage_page = global.usage_page,
                                        .usage_min = umin,
                                        .usage_max = umax,
                                        .bit_offset = @intCast(start_bit),
                                        .bit_size = 1,
                                        .report_count = global.report_count,
                                        .link_collection = cur_coll,
                                        .link_usage = link_u,
                                        .link_usage_page = link_up,
                                        .data_index_min = dmin,
                                        .data_index_max = dmin +| (dcount -| 1),
                                        .logical_min = global.logical_min,
                                        .logical_max = global.logical_max,
                                        .physical_min = global.physical_min,
                                        .physical_max = global.physical_max,
                                        .units = global.units,
                                        .units_exp = global.units_exp,
                                    };
                                    out.field_count += 1;
                                    switch (rtype) {
                                        0 => out.caps.number_input_button_caps += 1,
                                        1 => out.caps.number_output_button_caps += 1,
                                        else => out.caps.number_feature_button_caps += 1,
                                    }
                                }
                            } else if (!is_variable) {
                                // Array item (e.g., keyboard keycodes): represent as a button cap range
                                if (out.field_count < MAX_HID_ITEMS) {
                                    const umin: u16 = if (has_usage_range) @truncate(local_usage_min) else if (local_usage_count > 0) @truncate(local_usages[0]) else 0;
                                    const umax: u16 = if (has_usage_range) @truncate(local_usage_max) else umin;
                                    const span: u16 = if (umax >= umin) (umax - umin +| 1) else 1;
                                    const dmin = next_data_index[rtype];
                                    next_data_index[rtype] +|= span;
                                    out.fields[out.field_count] = .{
                                        .report_type = @intCast(rtype),
                                        .report_id = global.report_id,
                                        .is_button = 1,
                                        .is_range = 1,
                                        .is_absolute = if (is_relative) 0 else 1,
                                        .has_null = if (has_null) 1 else 0,
                                        .bit_field = @truncate(flags),
                                        .usage_page = global.usage_page,
                                        .usage_min = umin,
                                        .usage_max = umax,
                                        .bit_offset = @intCast(start_bit),
                                        .bit_size = global.report_size,
                                        .report_count = global.report_count,
                                        .link_collection = cur_coll,
                                        .link_usage = link_u,
                                        .link_usage_page = link_up,
                                        .data_index_min = dmin,
                                        .data_index_max = dmin +| (span -| 1),
                                        .logical_min = global.logical_min,
                                        .logical_max = global.logical_max,
                                        .physical_min = global.physical_min,
                                        .physical_max = global.physical_max,
                                        .units = global.units,
                                        .units_exp = global.units_exp,
                                    };
                                    out.field_count += 1;
                                    switch (rtype) {
                                        0 => out.caps.number_input_button_caps += 1,
                                        1 => out.caps.number_output_button_caps += 1,
                                        else => out.caps.number_feature_button_caps += 1,
                                    }
                                }
                            } else {
                                // Variable multi-bit value(s): emit one entry per usage if multiple usages listed
                                const count: usize = global.report_count;
                                if (local_usage_count > 1 and !has_usage_range) {
                                    for (0..count) |k| {
                                        if (out.field_count >= MAX_HID_ITEMS) break;
                                        const raw_u = local_usages[@min(k, local_usage_count - 1)];
                                        const u_val: u16 = @truncate(raw_u);
                                        const dmin = next_data_index[rtype];
                                        next_data_index[rtype] +|= 1;
                                        out.fields[out.field_count] = .{
                                            .report_type = @intCast(rtype),
                                            .report_id = global.report_id,
                                            .is_button = 0,
                                            .is_range = 0,
                                            .is_absolute = if (is_relative) 0 else 1,
                                            .has_null = if (has_null) 1 else 0,
                                            .bit_field = @truncate(flags),
                                            .usage_page = global.usage_page,
                                            .usage_min = u_val,
                                            .usage_max = u_val,
                                            .bit_offset = @intCast(start_bit + @as(u32, @intCast(k)) * @as(u32, global.report_size)),
                                            .bit_size = global.report_size,
                                            .report_count = 1,
                                            .link_collection = cur_coll,
                                            .link_usage = link_u,
                                            .link_usage_page = link_up,
                                            .data_index_min = dmin,
                                            .data_index_max = dmin,
                                            .logical_min = global.logical_min,
                                            .logical_max = global.logical_max,
                                            .physical_min = global.physical_min,
                                            .physical_max = global.physical_max,
                                            .units = global.units,
                                            .units_exp = global.units_exp,
                                        };
                                        out.field_count += 1;
                                        switch (rtype) {
                                            0 => out.caps.number_input_value_caps += 1,
                                            1 => out.caps.number_output_value_caps += 1,
                                            else => out.caps.number_feature_value_caps += 1,
                                        }
                                    }
                                } else if (out.field_count < MAX_HID_ITEMS) {
                                    const umin: u16 = if (has_usage_range)
                                        @truncate(local_usage_min)
                                    else if (local_usage_count > 0)
                                        @truncate(local_usages[0])
                                    else
                                        0;
                                    const umax: u16 = if (has_usage_range) @truncate(local_usage_max) else umin;
                                    const dmin = next_data_index[rtype];
                                    next_data_index[rtype] +|= 1;
                                    out.fields[out.field_count] = .{
                                        .report_type = @intCast(rtype),
                                        .report_id = global.report_id,
                                        .is_button = 0,
                                        .is_range = if (has_usage_range and umax > umin) 1 else 0,
                                        .is_absolute = if (is_relative) 0 else 1,
                                        .has_null = if (has_null) 1 else 0,
                                        .bit_field = @truncate(flags),
                                        .usage_page = global.usage_page,
                                        .usage_min = umin,
                                        .usage_max = umax,
                                        .bit_offset = @intCast(start_bit),
                                        .bit_size = global.report_size,
                                        .report_count = global.report_count,
                                        .link_collection = cur_coll,
                                        .link_usage = link_u,
                                        .link_usage_page = link_up,
                                        .data_index_min = dmin,
                                        .data_index_max = dmin,
                                        .logical_min = global.logical_min,
                                        .logical_max = global.logical_max,
                                        .physical_min = global.physical_min,
                                        .physical_max = global.physical_max,
                                        .units = global.units,
                                        .units_exp = global.units_exp,
                                    };
                                    out.field_count += 1;
                                    switch (rtype) {
                                        0 => out.caps.number_input_value_caps += 1,
                                        1 => out.caps.number_output_value_caps += 1,
                                        else => out.caps.number_feature_value_caps += 1,
                                    }
                                }
                            }
                        }
                    },
                    10 => {
                        // Collection
                        const coll_type = decodeUnsignedItem(payload) & 0xFF;
                        const coll_usage: u16 = if (local_usage_count > 0) @truncate(local_usages[0]) else 0;
                        if (out.collection_count == 0) {
                            out.caps.usage = coll_usage;
                            out.caps.usage_page = global.usage_page;
                        }
                        if (out.collection_count < MAX_HID_COLLECTIONS) {
                            const idx: u16 = @intCast(out.collection_count);
                            const parent: u16 = if (coll_sp > 0) coll_stack[coll_sp - 1] else 0;
                            out.collections[idx] = .{
                                .link_usage = coll_usage,
                                .link_usage_page = global.usage_page,
                                .parent = parent,
                                .number_of_children = 0,
                                .next_sibling = 0,
                                .first_child = 0,
                                .flags = coll_type,
                                .user_context = null,
                            };
                            if (coll_sp > 0) {
                                const p = &out.collections[parent];
                                out.collections[idx].next_sibling = p.first_child;
                                p.first_child = idx;
                                p.number_of_children += 1;
                            }
                            out.collection_count += 1;
                            if (coll_sp < coll_stack.len) {
                                coll_stack[coll_sp] = idx;
                                coll_sp += 1;
                            }
                        }
                    },
                    12 => {
                        // End Collection
                        if (coll_sp > 0) coll_sp -= 1;
                    },
                    else => {},
                }
                // Clear local state after every Main item
                local_usage_count = 0;
                local_usage_min = 0;
                local_usage_max = 0;
                has_usage_range = false;
            },
            // Global items
            1 => {
                switch (item_tag) {
                    0 => global.usage_page = @truncate(decodeUnsignedItem(payload)),
                    1 => global.logical_min = decodeSignedItem(payload),
                    2 => global.logical_max = decodeSignedItem(payload),
                    3 => global.physical_min = decodeSignedItem(payload),
                    4 => global.physical_max = decodeSignedItem(payload),
                    5 => global.units_exp = decodeUnsignedItem(payload),
                    6 => global.units = decodeUnsignedItem(payload),
                    7 => global.report_size = @truncate(decodeUnsignedItem(payload)),
                    8 => {
                        global.report_id = @truncate(decodeUnsignedItem(payload));
                        if (global.report_id != 0) out.uses_report_ids = 1;
                    },
                    9 => global.report_count = @truncate(decodeUnsignedItem(payload)),
                    10 => {
                        if (global_sp < global_stack.len) {
                            global_stack[global_sp] = global;
                            global_sp += 1;
                        }
                    },
                    11 => {
                        if (global_sp > 0) {
                            global_sp -= 1;
                            global = global_stack[global_sp];
                        }
                    },
                    else => {},
                }
            },
            // Local items
            2 => {
                switch (item_tag) {
                    0 => {
                        if (local_usage_count < MAX_HID_USAGES) {
                            local_usages[local_usage_count] = decodeUnsignedItem(payload);
                            local_usage_count += 1;
                        }
                    },
                    1 => {
                        local_usage_min = decodeUnsignedItem(payload);
                        has_usage_range = true;
                    },
                    2 => {
                        local_usage_max = decodeUnsignedItem(payload);
                        has_usage_range = true;
                    },
                    else => {},
                }
            },
            else => {},
        }
    }

    // Windows HID reports ALWAYS include a 1-byte Report ID prefix (0 if implicit).
    out.caps.input_report_byte_length = if (max_bits_by_type[0] > 0) @intCast(1 + (max_bits_by_type[0] + 7) / 8) else 0;
    out.caps.output_report_byte_length = if (max_bits_by_type[1] > 0) @intCast(1 + (max_bits_by_type[1] + 7) / 8) else 0;
    out.caps.feature_report_byte_length = if (max_bits_by_type[2] > 0) @intCast(1 + (max_bits_by_type[2] + 7) / 8) else 0;
    out.caps.number_link_collection_nodes = @intCast(out.collection_count);
    out.caps.number_input_data_indices = next_data_index[0];
    out.caps.number_output_data_indices = next_data_index[1];
    out.caps.number_feature_data_indices = next_data_index[2];

    return HIDP_STATUS_SUCCESS;
}

pub fn readHidBits(report: []const u8, bit_offset: usize, bit_size: usize) u32 {
    if (bit_size == 0 or bit_size > 32) return 0;
    var val: u32 = 0;
    for (0..bit_size) |b| {
        const pos = bit_offset + b;
        const byte_idx = pos / 8;
        const bit_idx: u3 = @intCast(pos % 8);
        if (byte_idx < report.len) {
            const bit: u32 = (report[byte_idx] >> bit_idx) & 1;
            val |= bit << @as(u5, @intCast(b));
        }
    }
    return val;
}

pub fn writeHidBits(report: []u8, bit_offset: usize, bit_size: usize, value: u32) void {
    if (bit_size == 0 or bit_size > 32) return;
    for (0..bit_size) |b| {
        const pos = bit_offset + b;
        const byte_idx = pos / 8;
        const bit_idx: u3 = @intCast(pos % 8);
        if (byte_idx < report.len) {
            const bit: u8 = @intCast((value >> @as(u5, @intCast(b))) & 1);
            const mask: u8 = @as(u8, 1) << bit_idx;
            if (bit != 0) {
                report[byte_idx] |= mask;
            } else {
                report[byte_idx] &= ~mask;
            }
        }
    }
}

pub fn signExtendHid(raw: u32, bit_size: usize) i32 {
    if (bit_size == 0 or bit_size >= 32) return @bitCast(raw);
    const shift: u5 = @intCast(32 - bit_size);
    const signed: i32 = @bitCast(raw << shift);
    return signed >> shift;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
test "FixedPool alloc, free, and bounds validation" {
    var pool: FixedPool(64, 4) = .{};
    const p1 = pool.alloc(32, 0x56444B41) orelse return error.TestUnexpectedResult;
    const p2 = pool.alloc(64, 0x56444B42) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(usize, 2), pool.activeCount());
    try std.testing.expect(pool.alloc(65, 1) == null);
    try std.testing.expect(pool.free(p1));
    try std.testing.expect(!pool.free(p1));
    try std.testing.expect(pool.free(p2));
    try std.testing.expectEqual(@as(usize, 0), pool.activeCount());
}

test "NET_LUID encode/decode and SpinLock/IRQL" {
    const luid = NET_LUID.make(6, 0x001234);
    try std.testing.expectEqual(@as(u16, 6), luid.ifType());
    try std.testing.expectEqual(@as(u24, 0x001234), luid.netLuidIndex());
    const prev = raiseIrql(DISPATCH_LEVEL);
    try std.testing.expectEqual(DISPATCH_LEVEL, getCurrentIrql());
    lowerIrql(prev);
    try std.testing.expectEqual(PASSIVE_LEVEL, getCurrentIrql());
}

test "HID report descriptor parser decodes boot mouse and extracts bits" {
    // Standard USB HID 3-button + X/Y relative mouse report descriptor
    const mouse_desc = [_]u8{
        0x05, 0x01, // Usage Page (Generic Desktop)
        0x09, 0x02, // Usage (Mouse)
        0xA1, 0x01, // Collection (Application)
        0x09, 0x01, //   Usage (Pointer)
        0xA1, 0x00, //   Collection (Physical)
        0x05, 0x09, //     Usage Page (Button)
        0x19, 0x01, //     Usage Minimum (1)
        0x29, 0x03, //     Usage Maximum (3)
        0x15, 0x00, //     Logical Minimum (0)
        0x25, 0x01, //     Logical Maximum (1)
        0x95, 0x03, //     Report Count (3)
        0x75, 0x01, //     Report Size (1)
        0x81, 0x02, //     Input (Data,Var,Abs)
        0x95, 0x01, //     Report Count (1)
        0x75, 0x05, //     Report Size (5)
        0x81, 0x03, //     Input (Const,Var,Abs)
        0x05, 0x01, //     Usage Page (Generic Desktop)
        0x09, 0x30, //     Usage (X)
        0x09, 0x31, //     Usage (Y)
        0x15, 0x81, //     Logical Minimum (-127)
        0x25, 0x7F, //     Logical Maximum (127)
        0x75, 0x08, //     Report Size (8)
        0x95, 0x02, //     Report Count (2)
        0x81, 0x06, //     Input (Data,Var,Rel)
        0xC0, //         End Collection
        0xC0, //       End Collection
    };

    var ppd: HidPreparsedData = .{};
    try std.testing.expectEqual(HIDP_STATUS_SUCCESS, parseHidReportDescriptor(&mouse_desc, &ppd));
    try std.testing.expectEqual(@as(u16, 0x01), ppd.caps.usage_page);
    try std.testing.expectEqual(@as(u16, 0x02), ppd.caps.usage);
    // 1 byte report ID + 3 bytes data = 4
    try std.testing.expectEqual(@as(u16, 4), ppd.caps.input_report_byte_length);
    try std.testing.expectEqual(@as(u16, 1), ppd.caps.number_input_button_caps);
    try std.testing.expectEqual(@as(u16, 2), ppd.caps.number_input_value_caps);
    try std.testing.expectEqual(@as(u16, 2), ppd.caps.number_link_collection_nodes);

    // Check bit extraction and sign extension
    var report = [_]u8{ 0x00, 0x05, 0xF6, 0x0A }; // buttons=1|4, dx=-10, dy=+10
    try std.testing.expectEqual(@as(u32, 5), readHidBits(report[1..], 0, 3));
    try std.testing.expectEqual(@as(i32, -10), signExtendHid(readHidBits(report[1..], 8, 8), 8));
    try std.testing.expectEqual(@as(i32, 10), signExtendHid(readHidBits(report[1..], 16, 8), 8));
    writeHidBits(report[1..], 16, 8, 0x2A);
    try std.testing.expectEqual(@as(u8, 0x2A), report[3]);
}
