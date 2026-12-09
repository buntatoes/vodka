// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes

const std = @import("std");
const builtin = @import("builtin");
const dll_manifest = @import("vodka/build/dll_manifest.zig");

pub fn build(b: *std.Build) void {
    const default_query: std.Target.Query = if (builtin.cpu.arch == .x86_64)
        .{ .cpu_model = .{ .explicit = &std.Target.x86.cpu.x86_64_v2 } }
    else
        .{};
    const default_target = b.standardTargetOptions(.{ .default_target = default_query });
    const x86_64_cpu_model: std.Target.Query.CpuModel = if (default_target.result.cpu.arch == .x86_64 and default_target.query.cpu_model != .determined_by_arch_os)
        default_target.query.cpu_model
    else
        .{ .explicit = &std.Target.x86.cpu.x86_64_v2 };
    const optimize = b.standardOptimizeOption(.{});
    const glibc_compat = b.option(bool, "glibc-compat", "Target glibc 2.31 for broad SteamRT/Linux compatibility") orelse false;
    const multi_arch = b.option(bool, "multi-arch", "Cross-compile loader and preloader for x86_64, i386, and aarch64") orelse true;
    const with_pe_dlls = b.option(bool, "with-pe-dlls", "Cross-compile native Zig Windows PE DLLs (x86_64, i386, aarch64)") orelse true;
    const h_runtime_override = b.option([]const u8, "h-runtime", "Override path to libhl_runtime_h.o for cross-OS builds");
    const dll_set = b.option(dll_manifest.DllTier, "dll-set", "Windows PE DLL tier to build (core, gaming, full)") orelse .full;
    const bindir = b.option([]const u8, "bindir", "Configured installation bindir for vodka CLI") orelse "/usr/local/bin";
    const libdir = b.option([]const u8, "libdir", "Configured installation libdir for vodka CLI") orelse "/usr/local/lib";
    _ = bindir;
    _ = libdir;

    const host_target = resolveGnuTarget(b, default_target, glibc_compat);

    // 1. vodka-loader & vodka64 (host) — Freestanding H loaders
    const host_loader = addVodkaLoader(b, "vodka-loader", host_target, optimize);
    b.installArtifact(host_loader);

    const host_loader64 = addVodkaLoader64(b, "vodka64", host_target, optimize);
    b.installArtifact(host_loader64);

    // 2. vodka-preloader & vodka64-preloader (host) — Freestanding zero-libc H + asm preloaders
    if (default_target.result.os.tag == .linux or default_target.result.os.tag == .freebsd) {
        const host_preloader = addVodkaPreloader(b, "vodka-preloader", default_target.result.cpu.arch, default_target.result.os.tag, x86_64_cpu_model, optimize);
        const inst_host_preloader = b.addInstallBinFile(host_preloader, "vodka-preloader");
        b.getInstallStep().dependOn(&inst_host_preloader.step);

        const host_preloader64 = addVodkaPreloader(b, "vodka64-preloader", .x86_64, default_target.result.os.tag, x86_64_cpu_model, optimize);
        const inst_host_preloader64 = b.addInstallBinFile(host_preloader64, "vodka64-preloader");
        b.getInstallStep().dependOn(&inst_host_preloader64.step);
    }

    // Install Vodka prefix INF, XDG desktop entry, and bundle metadata
    const inst_inf = b.addInstallFileWithDir(b.path("vodka/src/loader/vodka.inf"), .{ .custom = "share/vodka" }, "vodka.inf");
    b.getInstallStep().dependOn(&inst_inf.step);
    const inst_desktop = b.addInstallFileWithDir(b.path("vodka/src/loader/vodka.desktop"), .{ .custom = "share/applications" }, "vodka.desktop");
    b.getInstallStep().dependOn(&inst_desktop.step);
    const inst_plist = b.addInstallFileWithDir(b.path("vodka/src/loader/vodka_info.plist.in"), .{ .custom = "share/vodka" }, "vodka_info.plist.in");
    b.getInstallStep().dependOn(&inst_plist.step);

    // Multi-arch loader + preloader artifacts under lib/vodka/<arch>-unix/
    if (multi_arch and (default_target.result.os.tag == .linux or default_target.result.os.tag == .freebsd)) {
        const ArchSpec = struct {
            arch: std.Target.Cpu.Arch,
            dir: []const u8,
        };
        const unix_os = default_target.result.os.tag;
        const arches_linux = [_]ArchSpec{
            .{ .arch = .x86_64, .dir = "x86_64-unix" },
            .{ .arch = .x86, .dir = "i386-unix" },
            .{ .arch = .aarch64, .dir = "aarch64-unix" },
        };
        const arches_bsd = [_]ArchSpec{
            .{ .arch = .x86_64, .dir = "x86_64-unix" },
            .{ .arch = .aarch64, .dir = "aarch64-unix" },
        };
        const arches: []const ArchSpec = if (unix_os == .freebsd) &arches_bsd else &arches_linux;
        for (arches) |spec| {
            const arch_target = b.resolveTargetQuery(.{
                .cpu_arch = spec.arch,
                .cpu_model = if (spec.arch == .x86_64) x86_64_cpu_model else .determined_by_arch_os,
                .os_tag = unix_os,
                .abi = if (unix_os == .linux) .gnu else .none,
                .glibc_version = if (glibc_compat and unix_os == .linux) .{ .major = 2, .minor = 31, .patch = 0 } else null,
            });
            const loader_exe = addVodkaLoader(b, b.fmt("vodka-loader-{s}", .{spec.dir}), arch_target, optimize);
            const install_loader = b.addInstallFileWithDir(
                loader_exe.getEmittedBin(),
                .{ .custom = b.fmt("lib/vodka/{s}", .{spec.dir}) },
                "vodka-loader",
            );
            b.getInstallStep().dependOn(&install_loader.step);

            const preloader_bin = addVodkaPreloader(b, b.fmt("vodka-preloader-{s}", .{spec.dir}), spec.arch, unix_os, x86_64_cpu_model, optimize);
            const install_preloader = b.addInstallFileWithDir(
                preloader_bin,
                .{ .custom = b.fmt("lib/vodka/{s}", .{spec.dir}) },
                "vodka-preloader",
            );
            b.getInstallStep().dependOn(&install_preloader.step);

            // Install 64-bit vodka64 + vodka64-preloader for 64-bit arches and dual-arch i386-unix bridge
            const loader64_arch: std.Target.Cpu.Arch = if (spec.arch == .aarch64) .aarch64 else .x86_64;
            const loader64_target = b.resolveTargetQuery(.{
                .cpu_arch = loader64_arch,
                .cpu_model = if (loader64_arch == .x86_64) x86_64_cpu_model else .determined_by_arch_os,
                .os_tag = unix_os,
                .abi = if (unix_os == .linux) .gnu else .none,
                .glibc_version = if (glibc_compat and unix_os == .linux) .{ .major = 2, .minor = 31, .patch = 0 } else null,
            });
            const loader64_exe = addVodkaLoader64(b, b.fmt("vodka64-{s}", .{spec.dir}), loader64_target, optimize);
            const install_loader64 = b.addInstallFileWithDir(
                loader64_exe.getEmittedBin(),
                .{ .custom = b.fmt("lib/vodka/{s}", .{spec.dir}) },
                "vodka64",
            );
            b.getInstallStep().dependOn(&install_loader64.step);

            const preloader64_bin = addVodkaPreloader(b, b.fmt("vodka64-preloader-{s}", .{spec.dir}), loader64_arch, unix_os, x86_64_cpu_model, optimize);
            const install_preloader64 = b.addInstallFileWithDir(
                preloader64_bin,
                .{ .custom = b.fmt("lib/vodka/{s}", .{spec.dir}) },
                "vodka64-preloader",
            );
            b.getInstallStep().dependOn(&install_preloader64.step);
        }
    }

    // 3. vodka — Top-level CLI launcher (standalone H)
    b.installArtifact(addHExecutable(b, "vodka", "vodka/src/cli/main.hln", "vodka/src/cli/core.hln", host_target, optimize, h_runtime_override));

    // 4. vodka-install — Atomic build installer (standalone H)
    b.installArtifact(addHExecutable(b, "vodka-install", "vodka/src/install/main.hln", "vodka/src/install/core.hln", host_target, optimize, h_runtime_override));

    // 5. vodka-proto — Native H protocol compiler: server/protocol.def parser & Zig generator
    b.installArtifact(addHExecutable(b, "vodka-proto", "vodka/src/server/protocol.hln", "vodka/src/server/protocol_core.hln", host_target, optimize, h_runtime_override));

    // 5b. vodka-triple — Native H target triple detector & canonicalizer
    b.installArtifact(addHExecutable(b, "vodka-triple", "vodka/src/tools/target_triple.hln", "vodka/src/tools/target_triple_core.hln", host_target, optimize, h_runtime_override));

    // Shared host Vulkan ICD & Wayland WSI vendor quirks + core freestanding H modules
    // Core logic compiled from H (.hln) to native LLVM objects alongside C11 headers (`--emit-c-header`).
    const vk_vendor_quirks_h_mod = addHModule(b, "vk_vendor_quirks_h", "vk_vendor_quirks_h", "vodka/src/vk_vendor_quirks.hln", host_target, optimize);
    const dll_domain_h_mod = addHModule(b, "dll_domain_h", "dll_domain_h", "vodka/src/ntdll/dll_domain.hln", host_target, optimize);
    const pe_core_h_mod = addHModule(b, "pe_core_h", "pe_core_h", "vodka/src/ntdll/pe_core.hln", host_target, optimize);
    const vm_core_h_mod = addHModule(b, "vm_core_h", "vm_core_h", "vodka/src/ntdll/vm_core.hln", host_target, optimize);
    const path_core_h_mod = addHModule(b, "path_core_h", "path_core_h", "vodka/src/ntdll/path_core.hln", host_target, optimize);
    const audio_thunks_h_mod = addHModule(b, "audio_thunks_h", "audio_thunks_h", "vodka/src/ntdll/audio_thunks.hln", host_target, optimize);
    const seh_core_h_mod = addHModule(b, "seh_core_h", "seh_core_h", "vodka/src/ntdll/seh_core.hln", host_target, optimize);
    const cpu_topology_core_h_mod = addHModule(b, "cpu_topology_core_h", "cpu_topology_core_h", "vodka/src/ntdll/cpu_topology_core.hln", host_target, optimize);

    // 6. vodkaserver — Standalone H NT kernel daemon
    const server_h_deps = [_][]const u8{
        "vodka/src/server/server_core.hln",
        "vodka/src/server/ntstatus.hln",
        "vodka/src/server/wire.hln",
        "vodka/src/server/object.hln",
        "vodka/src/server/handle.hln",
        "vodka/src/server/event_loop.hln",
        "vodka/src/server/sync.hln",
        "vodka/src/server/registry.hln",
        "vodka/src/server/process.hln",
        "vodka/src/server/atom.hln",
        "vodka/src/server/pipe.hln",
        "vodka/src/server/iocp.hln",
        "vodka/src/server/mapping.hln",
        "vodka/src/server/job.hln",
        "vodka/src/server/token.hln",
        "vodka/src/server/winstation.hln",
        "vodka/src/server/file_lock.hln",
        "vodka/src/server/mailslot.hln",
        "vodka/src/server/dispatch.hln",
        "vodka/src/server/cli.hln",
    };
    b.installArtifact(addHExecutableDeps(b, "vodkaserver", "vodka/src/server/main.hln", &server_h_deps, host_target, optimize, h_runtime_override));

    const vk_vendor_quirks_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/vk_vendor_quirks.zig"),
        .target = host_target,
        .optimize = optimize,
        .pic = true,
    });
    vk_vendor_quirks_mod.addImport("vk_vendor_quirks_h", vk_vendor_quirks_h_mod);

    // 7-8. vodka-wayland & libvodkawayland.so — Standalone H Wayland display driver & Unixlib
    const wayland_h_deps = [_][]const u8{
        "vodka/src/vk_vendor_quirks.hln",
        "vodka/src/wayland/wire_core.hln",
        "vodka/src/wayland/xkb_core.hln",
        "vodka/src/wayland/display_config_core.hln",
        "vodka/src/wayland/wire.hln",
        "vodka/src/wayland/protocol.hln",
        "vodka/src/wayland/display.hln",
        "vodka/src/wayland/display_config.hln",
        "vodka/src/wayland/shm.hln",
        "vodka/src/wayland/window.hln",
        "vodka/src/wayland/input.hln",
        "vodka/src/wayland/clipboard.hln",
        "vodka/src/wayland/pointer_constraints.hln",
        "vodka/src/wayland/xkb.hln",
        "vodka/src/wayland/cursor.hln",
        "vodka/src/wayland/surface_pool.hln",
        "vodka/src/wayland/vulkan.hln",
        "vodka/src/wayland/gui_bridge.hln",
    };
    b.installArtifact(addHExecutableDeps(b, "vodka-wayland", "vodka/src/wayland/main.hln", &wayland_h_deps, host_target, optimize, h_runtime_override));
    b.installArtifact(addHSharedLibrary(b, "vodkawayland", "vodka/src/wayland/unixlib.hln", &wayland_h_deps, host_target, optimize));

    // 9. libvodka_ntdll.so — ntdll Unix boundary shared library (PE loader, VM, TEB asm, syscalls)
    const ntdll_so_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/ntdll/main.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
        .pic = true,
        .strip = (optimize != .debug),
    });
    ntdll_so_mod.addImport("vk_vendor_quirks", vk_vendor_quirks_mod);
    ntdll_so_mod.addImport("dll_domain_h", dll_domain_h_mod);
    ntdll_so_mod.addImport("pe_core_h", pe_core_h_mod);
    ntdll_so_mod.addImport("vm_core_h", vm_core_h_mod);
    ntdll_so_mod.addImport("path_core_h", path_core_h_mod);
    ntdll_so_mod.addImport("audio_thunks_h", audio_thunks_h_mod);
    ntdll_so_mod.addImport("seh_core_h", seh_core_h_mod);
    ntdll_so_mod.addImport("cpu_topology_core_h", cpu_topology_core_h_mod);
    const ntdll_so = b.addLibrary(.{
        .name = "vodka_ntdll",
        .linkage = .dynamic,
        .root_module = ntdll_so_mod,
        .use_llvm = true,
    });
    b.installArtifact(ntdll_so);
    const host_unix_dir: []const u8 = switch (host_target.result.cpu.arch) {
        .x86_64 => "lib/vodka/x86_64-unix",
        .x86 => "lib/vodka/i386-unix",
        .aarch64 => "lib/vodka/aarch64-unix",
        else => "lib/vodka/x86_64-unix",
    };
    const inst_ntdll_unix = b.addInstallFileWithDir(
        ntdll_so.getEmittedBin(),
        .{ .custom = host_unix_dir },
        "ntdll.so",
    );
    b.getInstallStep().dependOn(&inst_ntdll_unix.step);

    // 9b. vodka-audio & libvodka_audio.so — Native PipeWire + ALSA WASAPI audio engine (standalone H)
    const audio_h_deps = [_][]const u8{
        "vodka/src/audio/ringbuf.hln",
        "vodka/src/audio/wasapi.hln",
        "vodka/src/audio/pipewire.hln",
        "vodka/src/audio/alsa.hln",
        "vodka/src/audio/unixlib.hln",
    };
    b.installArtifact(addHExecutableDeps(b, "vodka-audio", "vodka/src/audio/main.hln", &audio_h_deps, host_target, optimize, h_runtime_override));

    const audio_so_deps = [_][]const u8{
        "vodka/src/audio/ringbuf.hln",
        "vodka/src/audio/wasapi.hln",
        "vodka/src/audio/pipewire.hln",
        "vodka/src/audio/alsa.hln",
    };
    b.installArtifact(addHSharedLibrary(b, "vodka_audio", "vodka/src/audio/unixlib.hln", &audio_so_deps, host_target, optimize));

    // 10. vodka-pe — Windows PE32/PE64 inspector & export resolver CLI
    const pe_cli_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/ntdll/main.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
    });
    pe_cli_mod.addImport("vk_vendor_quirks", vk_vendor_quirks_mod);
    pe_cli_mod.addImport("dll_domain_h", dll_domain_h_mod);
    pe_cli_mod.addImport("pe_core_h", pe_core_h_mod);
    pe_cli_mod.addImport("vm_core_h", vm_core_h_mod);
    pe_cli_mod.addImport("path_core_h", path_core_h_mod);
    pe_cli_mod.addImport("audio_thunks_h", audio_thunks_h_mod);
    pe_cli_mod.addImport("seh_core_h", seh_core_h_mod);
    pe_cli_mod.addImport("cpu_topology_core_h", cpu_topology_core_h_mod);
    const pe_cli_exe = b.addExecutable(.{
        .name = "vodka-pe",
        .root_module = pe_cli_mod,
        .use_llvm = true,
    });
    b.installArtifact(pe_cli_exe);

    // 11. Native Zig Windows PE DLLs (x86_64-windows, i386-windows, aarch64-windows) via dll_manifest.zig
    if (with_pe_dlls) {
        const WinArch = struct { arch: std.Target.Cpu.Arch, dir: []const u8 };
        const win_arches = [_]WinArch{
            .{ .arch = .x86_64, .dir = "x86_64-windows" },
            .{ .arch = .x86, .dir = "i386-windows" },
            .{ .arch = .aarch64, .dir = "aarch64-windows" },
        };

        const h_dll_common_deps = [_][]const u8{
            "vodka/src/dlls/common/pe_abi.hln",
            "vodka/src/dlls/common/utf16.hln",
            "vodka/src/dlls/common/com_base.hln",
            "vodka/src/dlls/common/forwarder.hln",
        };
        for (win_arches) |wa| {
            const win_target = b.resolveTargetQuery(.{
                .cpu_arch = wa.arch,
                .cpu_model = if (wa.arch == .x86_64) x86_64_cpu_model else .determined_by_arch_os,
                .os_tag = .windows,
                .abi = .gnu,
            });
            const dll_common_mod = b.createModule(.{
                .root_source_file = b.path("vodka/src/dlls/common/root.zig"),
                .target = win_target,
                .optimize = optimize,
                .link_libc = false,
            });
            for (dll_manifest.all_dlls) |ds| {
                if (!dll_manifest.includesTier(dll_set, ds.tier)) continue;
                const is_h = std.mem.endsWith(u8, ds.src, ".hln");
                const dll_mod = b.createModule(.{
                    .root_source_file = if (is_h) null else b.path(ds.src),
                    .target = win_target,
                    .optimize = optimize,
                    .link_libc = false,
                    .strip = (optimize != .debug),
                });
                if (is_h) {
                    const h_cmd = b.addSystemCommand(&.{ "hlc", "-c", "--no-gc", "--freestanding", "--target", hWindowsTargetTriple(wa.arch) });
                    if (wa.arch == .x86_64) {
                        h_cmd.addArgs(&.{ "--cpu", "x86-64-v2" });
                    }
                    h_cmd.addArg(hOptFlag(optimize));
                    h_cmd.addArg("-I");
                    h_cmd.addDirectoryArg(b.path("vodka/src/dlls"));
                    h_cmd.addFileArg(b.path(ds.src));
                    for (h_dll_common_deps) |dep| {
                        h_cmd.addFileInput(b.path(dep));
                    }
                    for (ds.deps) |dep| {
                        h_cmd.addFileInput(b.path(dep));
                    }
                    h_cmd.addArg("-o");
                    const obj_file = h_cmd.addOutputFileArg(b.fmt("{s}_{s}.obj", .{ ds.name, @tagName(wa.arch) }));
                    dll_mod.addObjectFile(obj_file);
                } else {
                    dll_mod.addImport("vodka_dll_common", dll_common_mod);
                }
                for (ds.libs) |lib| {
                    dll_mod.linkSystemLibrary(lib, .{});
                }
                if (std.mem.eql(u8, ds.name, "nvapi64") or std.mem.eql(u8, ds.name, "nvapi")) {
                    dll_mod.linkSystemLibrary("kernel32", .{});
                }
                const dll_lib = b.addLibrary(.{
                    .name = ds.name,
                    .linkage = .dynamic,
                    .root_module = dll_mod,
                });
                if (is_h) {
                    dll_lib.entry = .{ .symbol_name = if (wa.arch == .x86) "DllMain@12" else "DllMain" };
                }
                const out_name = ds.out_file orelse b.fmt("{s}.dll", .{ds.name});
                const inst = b.addInstallFileWithDir(
                    dll_lib.getEmittedBin(),
                    .{ .custom = b.fmt("lib/vodka/{s}", .{wa.dir}) },
                    out_name,
                );
                b.getInstallStep().dependOn(&inst.step);
            }
        }

        // Cross-compiled Windows PE64 verification executables (smoke, multi-DLL, OS layer, Wayland GUI).
        const win64_target = b.resolveTargetQuery(.{
            .cpu_arch = .x86_64,
            .cpu_model = x86_64_cpu_model,
            .os_tag = .windows,
            .abi = .gnu,
        });
        const WinTestExe = struct {
            name: []const u8,
            src: []const u8,
            libs: []const []const u8,
        };
        const win_test_exes = [_]WinTestExe{
            .{ .name = "vodka_smoke", .src = "vodka/src/dlls/vodka_smoke.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodka_dll_test", .src = "vodka/src/dlls/vodka_dll_test.hln", .libs = &.{ "kernel32", "ntdll" } },
            .{ .name = "vodka_os_test", .src = "vodka/src/dlls/vodka_os_test.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodka_gui_smoke", .src = "vodka/src/dlls/vodka_gui_smoke.hln", .libs = &.{ "kernel32", "gdi32", "user32" } },
            .{ .name = "vodka_reg_test", .src = "vodka/src/dlls/vodka_reg_test.hln", .libs = &.{ "kernel32", "advapi32" } },
            .{ .name = "vodka_vk_test", .src = "vodka/src/dlls/vodka_vk_test.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodka_net_test", .src = "vodka/src/dlls/vodka_net_test.hln", .libs = &.{ "kernel32", "ws2_32", "winmm", "xinput1_4" } },
            .{ .name = "vodka_desktop_test", .src = "vodka/src/dlls/vodka_desktop_test.hln", .libs = &.{ "kernel32", "bcrypt", "ole32", "shell32", "shlwapi", "psapi" } },
            .{ .name = "vodka_wave8_test", .src = "vodka/src/dlls/vodka_wave8_test.hln", .libs = &.{ "kernel32", "crypt32", "iphlpapi", "setupapi", "winhttp" } },
            .{ .name = "vodka_vk_compute", .src = "vodka/src/dlls/vodka_vk_compute.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodka_vk_triangle", .src = "vodka/src/dlls/vodka_vk_triangle.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodka_vk_3d", .src = "vodka/src/dlls/vodka_vk_3d.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodka_server_rpc_test", .src = "vodka/src/dlls/vodka_server_rpc_test.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodka_dxgi_d3d11_test", .src = "vodka/src/dlls/vodka_dxgi_d3d11_test.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodka_phase1_dll_test", .src = "vodka/src/dlls/vodka_phase1_dll_test.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodka_phase2_nt_test", .src = "vodka/src/dlls/vodka_phase2_nt_test.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodka_phase3_crt_test", .src = "vodka/src/dlls/vodka_phase3_crt_test.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodka_phase4_gfx_test", .src = "vodka/src/dlls/vodka_phase4_gfx_test.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodka_phase5_media_test", .src = "vodka/src/dlls/vodka_phase5_media_test.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodka_phase6_sys_test", .src = "vodka/src/dlls/vodka_phase6_sys_test.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodka_phase7_winrt_web_test", .src = "vodka/src/dlls/vodka_phase7_winrt_web_test.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodka_phase8_final_dll_test", .src = "vodka/src/dlls/vodka_phase8_final_dll_test.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodka_wave9_test", .src = "vodka/src/dlls/vodka_wave9_test.hln", .libs = &.{"kernel32"} },
            .{ .name = "hostname", .src = "vodka/src/programs/hostname.hln", .libs = &.{"kernel32"} },
            .{ .name = "whoami", .src = "vodka/src/programs/whoami.hln", .libs = &.{ "kernel32", "advapi32" } },
            .{ .name = "cmd", .src = "vodka/src/programs/cmd.hln", .libs = &.{"kernel32"} },
            .{ .name = "timeout", .src = "vodka/src/programs/timeout.hln", .libs = &.{"kernel32"} },
            .{ .name = "where", .src = "vodka/src/programs/where.hln", .libs = &.{"kernel32"} },
            .{ .name = "find", .src = "vodka/src/programs/find.hln", .libs = &.{"kernel32"} },
            .{ .name = "sort", .src = "vodka/src/programs/sort.hln", .libs = &.{"kernel32"} },
            .{ .name = "reg", .src = "vodka/src/programs/reg.hln", .libs = &.{ "kernel32", "advapi32" } },
            .{ .name = "attrib", .src = "vodka/src/programs/attrib.hln", .libs = &.{"kernel32"} },
            .{ .name = "fc", .src = "vodka/src/programs/fc.hln", .libs = &.{"kernel32"} },
            .{ .name = "tasklist", .src = "vodka/src/programs/tasklist.hln", .libs = &.{"kernel32"} },
            .{ .name = "taskkill", .src = "vodka/src/programs/taskkill.hln", .libs = &.{"kernel32"} },
            .{ .name = "xcopy", .src = "vodka/src/programs/xcopy.hln", .libs = &.{"kernel32"} },
            .{ .name = "setx", .src = "vodka/src/programs/setx.hln", .libs = &.{ "kernel32", "advapi32" } },
            .{ .name = "shutdown", .src = "vodka/src/programs/shutdown.hln", .libs = &.{"kernel32"} },
            .{ .name = "subst", .src = "vodka/src/programs/subst.hln", .libs = &.{"kernel32"} },
            .{ .name = "systeminfo", .src = "vodka/src/programs/systeminfo.hln", .libs = &.{"kernel32"} },
            .{ .name = "ipconfig", .src = "vodka/src/programs/ipconfig.hln", .libs = &.{ "kernel32", "iphlpapi" } },
            .{ .name = "ping", .src = "vodka/src/programs/ping.hln", .libs = &.{ "kernel32", "ws2_32", "winmm" } },
            .{ .name = "arp", .src = "vodka/src/programs/arp.hln", .libs = &.{"kernel32"} },
            .{ .name = "chcp", .src = "vodka/src/programs/chcp.hln", .libs = &.{"kernel32"} },
            .{ .name = "eject", .src = "vodka/src/programs/eject.hln", .libs = &.{"kernel32"} },
            .{ .name = "expand", .src = "vodka/src/programs/expand.hln", .libs = &.{"kernel32"} },
            .{ .name = "findstr", .src = "vodka/src/programs/findstr.hln", .libs = &.{"kernel32"} },
            .{ .name = "fsutil", .src = "vodka/src/programs/fsutil.hln", .libs = &.{"kernel32"} },
            .{ .name = "netstat", .src = "vodka/src/programs/netstat.hln", .libs = &.{"kernel32"} },
            .{ .name = "regini", .src = "vodka/src/programs/regini.hln", .libs = &.{"kernel32"} },
            .{ .name = "start", .src = "vodka/src/programs/start.hln", .libs = &.{"kernel32"} },
            .{ .name = "winver", .src = "vodka/src/programs/winver.hln", .libs = &.{"kernel32"} },
            .{ .name = "cacls", .src = "vodka/src/programs/cacls.hln", .libs = &.{"kernel32"} },
            .{ .name = "icacls", .src = "vodka/src/programs/icacls.hln", .libs = &.{"kernel32"} },
            .{ .name = "dxdiag", .src = "vodka/src/programs/dxdiag.hln", .libs = &.{"kernel32"} },
            .{ .name = "certutil", .src = "vodka/src/programs/certutil.hln", .libs = &.{"kernel32"} },
            .{ .name = "cabarc", .src = "vodka/src/programs/cabarc.hln", .libs = &.{"kernel32"} },
            .{ .name = "makecab", .src = "vodka/src/programs/makecab.hln", .libs = &.{"kernel32"} },
            .{ .name = "extrac32", .src = "vodka/src/programs/extrac32.hln", .libs = &.{"kernel32"} },
            .{ .name = "robocopy", .src = "vodka/src/programs/robocopy.hln", .libs = &.{"kernel32"} },
            .{ .name = "rundll32", .src = "vodka/src/programs/rundll32.hln", .libs = &.{"kernel32"} },
            .{ .name = "regsvr32", .src = "vodka/src/programs/regsvr32.hln", .libs = &.{"kernel32"} },
            .{ .name = "sc", .src = "vodka/src/programs/sc.hln", .libs = &.{ "kernel32", "advapi32" } },
            .{ .name = "net", .src = "vodka/src/programs/net.hln", .libs = &.{ "kernel32", "advapi32" } },
            .{ .name = "conhost", .src = "vodka/src/programs/conhost.hln", .libs = &.{"kernel32"} },
            .{ .name = "wmic", .src = "vodka/src/programs/wmic.hln", .libs = &.{"kernel32"} },
            // Extended system & utility suite (73 native PE64 programs)
            .{ .name = "powershell", .src = "vodka/src/programs/powershell.hln", .libs = &.{"kernel32"} },
            .{ .name = "cscript", .src = "vodka/src/programs/cscript.hln", .libs = &.{"kernel32"} },
            .{ .name = "wscript", .src = "vodka/src/programs/wscript.hln", .libs = &.{"kernel32"} },
            .{ .name = "mshta", .src = "vodka/src/programs/mshta.hln", .libs = &.{"kernel32"} },
            .{ .name = "netsh", .src = "vodka/src/programs/netsh.hln", .libs = &.{"kernel32"} },
            .{ .name = "schtasks", .src = "vodka/src/programs/schtasks.hln", .libs = &.{"kernel32"} },
            .{ .name = "wevtutil", .src = "vodka/src/programs/wevtutil.hln", .libs = &.{"kernel32"} },
            .{ .name = "dism", .src = "vodka/src/programs/dism.hln", .libs = &.{"kernel32"} },
            .{ .name = "pnputil", .src = "vodka/src/programs/pnputil.hln", .libs = &.{"kernel32"} },
            .{ .name = "secedit", .src = "vodka/src/programs/secedit.hln", .libs = &.{"kernel32"} },
            .{ .name = "runas", .src = "vodka/src/programs/runas.hln", .libs = &.{"kernel32"} },
            .{ .name = "klist", .src = "vodka/src/programs/klist.hln", .libs = &.{"kernel32"} },
            .{ .name = "msiexec", .src = "vodka/src/programs/msiexec.hln", .libs = &.{"kernel32"} },
            .{ .name = "msidb", .src = "vodka/src/programs/msidb.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodkamsibuilder", .src = "vodka/src/programs/vodkamsibuilder.hln", .libs = &.{"kernel32"} },
            .{ .name = "uninstaller", .src = "vodka/src/programs/uninstaller.hln", .libs = &.{"kernel32"} },
            .{ .name = "wusa", .src = "vodka/src/programs/wusa.hln", .libs = &.{"kernel32"} },
            .{ .name = "sdbinst", .src = "vodka/src/programs/sdbinst.hln", .libs = &.{"kernel32"} },
            .{ .name = "aspnet_regiis", .src = "vodka/src/programs/aspnet_regiis.hln", .libs = &.{"kernel32"} },
            .{ .name = "dotnetfx35", .src = "vodka/src/programs/dotnetfx35.hln", .libs = &.{"kernel32"} },
            .{ .name = "ngen", .src = "vodka/src/programs/ngen.hln", .libs = &.{"kernel32"} },
            .{ .name = "regasm", .src = "vodka/src/programs/regasm.hln", .libs = &.{"kernel32"} },
            .{ .name = "regsvcs", .src = "vodka/src/programs/regsvcs.hln", .libs = &.{"kernel32"} },
            .{ .name = "servicemodelreg", .src = "vodka/src/programs/servicemodelreg.hln", .libs = &.{"kernel32"} },
            .{ .name = "services", .src = "vodka/src/programs/services.hln", .libs = &.{"kernel32"} },
            .{ .name = "svchost", .src = "vodka/src/programs/svchost.hln", .libs = &.{"kernel32"} },
            .{ .name = "rpcss", .src = "vodka/src/programs/rpcss.hln", .libs = &.{"kernel32"} },
            .{ .name = "dllhost", .src = "vodka/src/programs/dllhost.hln", .libs = &.{"kernel32"} },
            .{ .name = "spoolsv", .src = "vodka/src/programs/spoolsv.hln", .libs = &.{"kernel32"} },
            .{ .name = "plugplay", .src = "vodka/src/programs/plugplay.hln", .libs = &.{"kernel32"} },
            .{ .name = "termsv", .src = "vodka/src/programs/termsv.hln", .libs = &.{"kernel32"} },
            .{ .name = "winmgmt", .src = "vodka/src/programs/winmgmt.hln", .libs = &.{"kernel32"} },
            .{ .name = "wuauserv", .src = "vodka/src/programs/wuauserv.hln", .libs = &.{"kernel32"} },
            .{ .name = "presentationfontcache", .src = "vodka/src/programs/presentationfontcache.hln", .libs = &.{"kernel32"} },
            .{ .name = "lodctr", .src = "vodka/src/programs/lodctr.hln", .libs = &.{"kernel32"} },
            .{ .name = "unlodctr", .src = "vodka/src/programs/unlodctr.hln", .libs = &.{"kernel32"} },
            .{ .name = "mofcomp", .src = "vodka/src/programs/mofcomp.hln", .libs = &.{"kernel32"} },
            .{ .name = "msinfo32", .src = "vodka/src/programs/msinfo32.hln", .libs = &.{"kernel32"} },
            .{ .name = "getminidump", .src = "vodka/src/programs/getminidump.hln", .libs = &.{"kernel32"} },
            .{ .name = "icinfo", .src = "vodka/src/programs/icinfo.hln", .libs = &.{"kernel32"} },
            .{ .name = "belauncher", .src = "vodka/src/programs/belauncher.hln", .libs = &.{"kernel32"} },
            .{ .name = "dplaysvr", .src = "vodka/src/programs/dplaysvr.hln", .libs = &.{"kernel32"} },
            .{ .name = "dpnsvr", .src = "vodka/src/programs/dpnsvr.hln", .libs = &.{"kernel32"} },
            .{ .name = "dpvsetup", .src = "vodka/src/programs/dpvsetup.hln", .libs = &.{"kernel32"} },
            .{ .name = "rundll16", .src = "vodka/src/programs/rundll16.hln", .libs = &.{"kernel32"} },
            .{ .name = "winhelp16", .src = "vodka/src/programs/winhelp16.hln", .libs = &.{"kernel32"} },
            .{ .name = "winoldap16", .src = "vodka/src/programs/winoldap16.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodkavdm", .src = "vodka/src/programs/vodkavdm.hln", .libs = &.{"kernel32"} },
            .{ .name = "explorer", .src = "vodka/src/programs/explorer.hln", .libs = &.{"kernel32"} },
            .{ .name = "control", .src = "vodka/src/programs/control.hln", .libs = &.{"kernel32"} },
            .{ .name = "regedit", .src = "vodka/src/programs/regedit.hln", .libs = &.{"kernel32"} },
            .{ .name = "taskmgr", .src = "vodka/src/programs/taskmgr.hln", .libs = &.{"kernel32"} },
            .{ .name = "notepad", .src = "vodka/src/programs/notepad.hln", .libs = &.{"kernel32"} },
            .{ .name = "wordpad", .src = "vodka/src/programs/wordpad.hln", .libs = &.{"kernel32"} },
            .{ .name = "write", .src = "vodka/src/programs/write.hln", .libs = &.{"kernel32"} },
            .{ .name = "clock", .src = "vodka/src/programs/clock.hln", .libs = &.{"kernel32"} },
            .{ .name = "progman", .src = "vodka/src/programs/progman.hln", .libs = &.{"kernel32"} },
            .{ .name = "oleview", .src = "vodka/src/programs/oleview.hln", .libs = &.{"kernel32"} },
            .{ .name = "hh", .src = "vodka/src/programs/hh.hln", .libs = &.{"kernel32"} },
            .{ .name = "winhlp32", .src = "vodka/src/programs/winhlp32.hln", .libs = &.{"kernel32"} },
            .{ .name = "iexplore", .src = "vodka/src/programs/iexplore.hln", .libs = &.{"kernel32"} },
            .{ .name = "wmplayer", .src = "vodka/src/programs/wmplayer.hln", .libs = &.{"kernel32"} },
            .{ .name = "view", .src = "vodka/src/programs/view.hln", .libs = &.{"kernel32"} },
            .{ .name = "tabtip", .src = "vodka/src/programs/tabtip.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodkabrowser", .src = "vodka/src/programs/vodkabrowser.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodkacfg", .src = "vodka/src/programs/vodkacfg.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodkaconsole", .src = "vodka/src/programs/vodkaconsole.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodkadbg", .src = "vodka/src/programs/vodkadbg.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodkadevice", .src = "vodka/src/programs/vodkadevice.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodkafile", .src = "vodka/src/programs/vodkafile.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodkamenubuilder", .src = "vodka/src/programs/vodkamenubuilder.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodkamine", .src = "vodka/src/programs/vodkamine.hln", .libs = &.{"kernel32"} },
            .{ .name = "vodkatest", .src = "vodka/src/programs/vodkatest.hln", .libs = &.{"kernel32"} },
        };
        for (win_test_exes) |wte| {
            const win_exe = addHWindowsExecutable(b, wte.name, wte.src, wte.libs, win64_target, optimize);
            const inst_exe = b.addInstallFileWithDir(
                win_exe.getEmittedBin(),
                .{ .custom = "lib/vodka/x86_64-windows" },
                b.fmt("{s}.exe", .{wte.name}),
            );
            b.getInstallStep().dependOn(&inst_exe.step);
        }

        // Cross-compiled 32-bit x86 (i386-windows) WoW64 live verification PE32 executable
        const win32_target = b.resolveTargetQuery(.{
            .cpu_arch = .x86,
            .os_tag = .windows,
            .abi = .gnu,
        });
        const wow64_libs = [_][]const u8{"kernel32"};
        const wow64_smoke_exe = addHWindowsExecutable(
            b,
            "vodka_wow64_smoke",
            "vodka/src/dlls/vodka_wow64_smoke.hln",
            &wow64_libs,
            win32_target,
            optimize,
        );
        const inst_wow64_exe = b.addInstallFileWithDir(
            wow64_smoke_exe.getEmittedBin(),
            .{ .custom = "lib/vodka/i386-windows" },
            "vodka_wow64_smoke.exe",
        );
        b.getInstallStep().dependOn(&inst_wow64_exe.step);
    }

    // 12-20. Native H standalone CLI tools
    const HToolSpec = struct { name: []const u8, entry: []const u8, core: []const u8 };
    const h_standalone_tools = [_]HToolSpec{
        .{ .name = "vodka-xftmpl", .entry = "vodka/src/tools/xftmpl.hln", .core = "vodka/src/tools/xftmpl_core.hln" },
        .{ .name = "vodkapath", .entry = "vodka/src/tools/vodkapath.hln", .core = "vodka/src/tools/vodkapath_core.hln" },
        .{ .name = "vodkaboot", .entry = "vodka/src/tools/vodkaboot.hln", .core = "vodka/src/tools/vodkaboot_core.hln" },
        .{ .name = "vodka-sfnt2fon", .entry = "vodka/src/tools/sfnt2fon.hln", .core = "vodka/src/tools/sfnt2fon_core.hln" },
        .{ .name = "vodka-specgen", .entry = "vodka/src/tools/specgen.hln", .core = "vodka/src/tools/specgen_core.hln" },
        .{ .name = "vodka-dev", .entry = "vodka/src/tools/devutils.hln", .core = "vodka/src/tools/devutils_core.hln" },
        .{ .name = "vodka-makedep", .entry = "vodka/src/tools/makedep/main.hln", .core = "vodka/src/tools/makedep/core.hln" },
        .{ .name = "vodka-ci", .entry = "vodka/src/tools/ci/main.hln", .core = "vodka/src/tools/ci/pipeline.hln" },
        .{ .name = "vodka-gcc", .entry = "vodka/src/tools/gcc/main.hln", .core = "vodka/src/tools/gcc/core.hln" },
        .{ .name = "vodka-maker", .entry = "vodka/src/tools/maker/main.hln", .core = "vodka/src/tools/maker/core.hln" },
        .{ .name = "vodka-build", .entry = "vodka/src/tools/wbuild/main.hln", .core = "vodka/src/tools/wbuild/core.hln" },
        .{ .name = "vodka-mc", .entry = "vodka/src/tools/mc/main.hln", .core = "vodka/src/tools/mc/core.hln" },
        .{ .name = "vodka-dbg", .entry = "vodka/src/tools/debug/main.hln", .core = "vodka/src/tools/debug/core.hln" },
        .{ .name = "vodka-audio-diag", .entry = "vodka/src/tools/audio_diag/main.hln", .core = "vodka/src/ntdll/audio_thunks.hln" },
    };
    for (h_standalone_tools) |ht| {
        b.installArtifact(addHExecutable(b, ht.name, ht.entry, ht.core, host_target, optimize, h_runtime_override));
    }

    const winapi_h_deps = [_][]const u8{
        "vodka/src/tools/winapi/types.hln",
        "vodka/src/tools/winapi/parser.hln",
        "vodka/src/tools/winapi/checker.hln",
        "vodka/src/tools/winapi/testgen.hln",
        "vodka/src/tools/winapi/cli.hln",
    };
    b.installArtifact(addHExecutableDeps(b, "vodka-winapi", "vodka/src/tools/winapi/main.hln", &winapi_h_deps, host_target, optimize, h_runtime_override));

    const unicode_h_deps = [_][]const u8{
        "vodka/src/tools/unicode/ucd.hln",
        "vodka/src/tools/unicode/nls_compiler.hln",
    };
    const unicode_exe = addHExecutableDeps(b, "vodka-unicode", "vodka/src/tools/unicode/main.hln", &unicode_h_deps, host_target, optimize, h_runtime_override);
    b.installArtifact(unicode_exe);

    const idl_h_deps = [_][]const u8{
        "vodka/src/tools/idl/ast.hln",
        "vodka/src/tools/idl/lexer.hln",
        "vodka/src/tools/idl/parser.hln",
        "vodka/src/tools/idl/header_gen.hln",
        "vodka/src/tools/idl/guid_gen.hln",
        "vodka/src/tools/idl/typelib.hln",
    };
    b.installArtifact(addHExecutableDeps(b, "vodka-idl", "vodka/src/tools/idl/main.hln", &idl_h_deps, host_target, optimize, h_runtime_override));

    const dump_h_deps = [_][]const u8{
        "vodka/src/tools/dump/dump_util.hln",
        "vodka/src/tools/dump/pe_dump.hln",
        "vodka/src/tools/dump/coff_dump.hln",
        "vodka/src/tools/dump/ne_le_dump.hln",
        "vodka/src/tools/dump/res_dump.hln",
        "vodka/src/tools/dump/lnk_dump.hln",
        "vodka/src/tools/dump/emf_dump.hln",
        "vodka/src/tools/dump/pdb_dump.hln",
        "vodka/src/tools/dump/minidump.hln",
        "vodka/src/tools/dump/dump_core.hln",
    };
    b.installArtifact(addHExecutableDeps(b, "vodka-dump", "vodka/src/tools/dump/main.hln", &dump_h_deps, host_target, optimize, h_runtime_override));

    const rc_h_deps = [_][]const u8{
        "vodka/src/tools/rc/ast.hln",
        "vodka/src/tools/rc/lexer.hln",
        "vodka/src/tools/rc/preproc.hln",
        "vodka/src/tools/rc/parser.hln",
        "vodka/src/tools/rc/res_writer.hln",
    };
    b.installArtifact(addHExecutableDeps(b, "vodka-rc", "vodka/src/tools/rc/main.hln", &rc_h_deps, host_target, optimize, h_runtime_override));

    // 13. Standalone Windows .nls binary tables compiled directly by standalone H vodka-unicode
    {
        const is_cross_host = (host_target.result.os.tag != builtin.os.tag) or (host_target.result.cpu.arch != builtin.cpu.arch);
        const unicode_gen_exe = if (is_cross_host)
            addHExecutableDeps(b, "vodka-unicode-hostgen", "vodka/src/tools/unicode/main.hln", &unicode_h_deps, b.graph.host, optimize, null)
        else
            unicode_exe;
        const NlsSpec = struct { flag: []const u8, arg: ?[]const u8 = null, out: []const u8 };
        const nls_tables = [_]NlsSpec{
            .{ .flag = "--emit-casemap", .out = "l_intl.nls" },
            .{ .flag = "--emit-codepage", .arg = "1252", .out = "c_1252.nls" },
            .{ .flag = "--emit-codepage", .arg = "437", .out = "c_437.nls" },
            .{ .flag = "--emit-codepage", .arg = "28591", .out = "c_28591.nls" },
            .{ .flag = "--emit-codepage", .arg = "65001", .out = "c_65001.nls" },
            .{ .flag = "--emit-norm", .out = "normnfd.nls" },
            .{ .flag = "--emit-collation", .out = "sortdefault.nls" },
        };
        for (nls_tables) |spec| {
            const run_u = b.addRunArtifact(unicode_gen_exe);
            run_u.addArg(spec.flag);
            if (spec.arg) |a| run_u.addArg(a);
            const out_file = run_u.addOutputFileArg(spec.out);
            const inst = b.addInstallFileWithDir(out_file, .{ .custom = "share/vodka/nls" }, spec.out);
            b.getInstallStep().dependOn(&inst.step);
        }
    }

    // Unit tests
    const test_step = b.step("test", "Run Vodka Zig unit tests");

    const loader_test_cmd = b.addSystemCommand(&.{ "hlc", "test", "-I" });
    loader_test_cmd.addDirectoryArg(b.path("vodka/src/loader"));
    loader_test_cmd.addFileArg(b.path("vodka/src/loader/loader_test.hln"));
    loader_test_cmd.addFileInput(b.path("vodka/src/loader/loader_core.hln"));
    loader_test_cmd.addFileInput(b.path("vodka/src/loader/cpu64.hln"));
    test_step.dependOn(&loader_test_cmd.step);

    const inf_test_cmd = b.addSystemCommand(&.{ "hlc", "test" });
    inf_test_cmd.addFileArg(b.path("vodka/src/loader/inf_engine_test.hln"));
    inf_test_cmd.addFileInput(b.path("vodka/src/loader/inf_engine.hln"));
    inf_test_cmd.addFileInput(b.path("vodka/src/loader/vodka.inf"));
    test_step.dependOn(&inf_test_cmd.step);

    const bundle_test_cmd = b.addSystemCommand(&.{ "hlc", "test" });
    bundle_test_cmd.addFileArg(b.path("vodka/src/loader/desktop_bundle_test.hln"));
    bundle_test_cmd.addFileInput(b.path("vodka/src/loader/desktop_bundle.hln"));
    test_step.dependOn(&bundle_test_cmd.step);

    const unix_bridge_test_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/ntdll/unix_bridge.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = unix_bridge_test_mod })).step);

    const preloader_test_cmd = b.addSystemCommand(&.{ "hlc", "test", "-I" });
    preloader_test_cmd.addDirectoryArg(b.path("vodka/src/preloader"));
    preloader_test_cmd.addFileArg(b.path("vodka/src/preloader/preloader_test.hln"));
    preloader_test_cmd.addFileInput(b.path("vodka/src/preloader/elf_util.hln"));
    test_step.dependOn(&preloader_test_cmd.step);

    const cli_test_cmd = b.addSystemCommand(&.{ "hlc", "test" });
    cli_test_cmd.addFileArg(b.path("vodka/src/cli/cli_test.hln"));
    cli_test_cmd.addFileInput(b.path("vodka/src/cli/core.hln"));
    test_step.dependOn(&cli_test_cmd.step);

    const install_test_cmd = b.addSystemCommand(&.{ "hlc", "test" });
    install_test_cmd.addFileArg(b.path("vodka/src/install/install_test.hln"));
    install_test_cmd.addFileInput(b.path("vodka/src/install/core.hln"));
    test_step.dependOn(&install_test_cmd.step);

    const audio_engine_test_cmd = b.addSystemCommand(&.{ "hlc", "test" });
    audio_engine_test_cmd.addFileArg(b.path("vodka/src/audio/audio_test.hln"));
    for (audio_h_deps) |dep| {
        audio_engine_test_cmd.addFileInput(b.path(dep));
    }
    test_step.dependOn(&audio_engine_test_cmd.step);

    const audio_test_cmd = b.addSystemCommand(&.{ "hlc", "test" });
    audio_test_cmd.addFileArg(b.path("vodka/src/ntdll/audio_thunks_test.hln"));
    audio_test_cmd.addFileInput(b.path("vodka/src/ntdll/audio_thunks.hln"));
    test_step.dependOn(&audio_test_cmd.step);

    const proto_test_cmd = b.addSystemCommand(&.{ "hlc", "test" });
    proto_test_cmd.addFileArg(b.path("vodka/src/server/protocol_test.hln"));
    proto_test_cmd.addFileInput(b.path("vodka/src/server/protocol_core.hln"));
    test_step.dependOn(&proto_test_cmd.step);

    const triple_test_cmd = b.addSystemCommand(&.{ "hlc", "test" });
    triple_test_cmd.addFileArg(b.path("vodka/src/tools/target_triple_test.hln"));
    triple_test_cmd.addFileInput(b.path("vodka/src/tools/target_triple_core.hln"));
    test_step.dependOn(&triple_test_cmd.step);

    const server_test_cmd = b.addSystemCommand(&.{ "hlc", "test" });
    server_test_cmd.addFileArg(b.path("vodka/src/server/server_test.hln"));
    for (server_h_deps) |dep| {
        server_test_cmd.addFileInput(b.path(dep));
    }
    test_step.dependOn(&server_test_cmd.step);

    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = vk_vendor_quirks_mod })).step);

    const wayland_test_cmd = b.addSystemCommand(&.{ "hlc", "test", "-I" });
    wayland_test_cmd.addDirectoryArg(b.path("vodka/src"));
    wayland_test_cmd.addFileArg(b.path("vodka/src/wayland/wayland_test.hln"));
    wayland_test_cmd.addFileInput(b.path("vodka/src/wayland/unixlib.hln"));
    for (wayland_h_deps) |dep| {
        wayland_test_cmd.addFileInput(b.path(dep));
    }
    test_step.dependOn(&wayland_test_cmd.step);

    const ntdll_test_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/ntdll/main.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
    });
    ntdll_test_mod.addImport("vk_vendor_quirks", vk_vendor_quirks_mod);
    ntdll_test_mod.addImport("dll_domain_h", dll_domain_h_mod);
    ntdll_test_mod.addImport("pe_core_h", pe_core_h_mod);
    ntdll_test_mod.addImport("vm_core_h", vm_core_h_mod);
    ntdll_test_mod.addImport("path_core_h", path_core_h_mod);
    ntdll_test_mod.addImport("audio_thunks_h", audio_thunks_h_mod);
    ntdll_test_mod.addImport("seh_core_h", seh_core_h_mod);
    ntdll_test_mod.addImport("cpu_topology_core_h", cpu_topology_core_h_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{
        .root_module = ntdll_test_mod,
        .use_llvm = true,
    })).step);

    const cpu_topology_test_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/ntdll/cpu_topology.zig"),
        .target = host_target,
        .optimize = optimize,
    });
    cpu_topology_test_mod.addImport("cpu_topology_core_h", cpu_topology_core_h_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = cpu_topology_test_mod })).step);

    const host_dll_common_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/dlls/common/root.zig"),
        .target = host_target,
        .optimize = optimize,
    });
    for (dll_manifest.common_test_srcs) |src| {
        const mod = b.createModule(.{
            .root_source_file = b.path(src),
            .target = host_target,
            .optimize = optimize,
        });
        mod.addImport("vodka_dll_common", host_dll_common_mod);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
    }
    for (dll_manifest.h_core_test_srcs) |ht| {
        const cmd = b.addSystemCommand(&.{ "hlc", "test", "-I" });
        cmd.addDirectoryArg(b.path("vodka/src/dlls"));
        cmd.addFileArg(b.path(ht.test_src));
        for (ht.deps) |dep| {
            cmd.addFileInput(b.path(dep));
        }
        test_step.dependOn(&cmd.step);
    }
    for (dll_manifest.all_dlls) |ds| {
        if (!ds.has_test) continue;
        if (!dll_manifest.includesTier(dll_set, ds.tier)) continue;
        if (std.mem.endsWith(u8, ds.src, ".hln")) {
            const test_src = b.fmt("{s}_test.hln", .{ds.src[0 .. ds.src.len - 4]});
            const cmd = b.addSystemCommand(&.{ "hlc", "test", "-I" });
            cmd.addDirectoryArg(b.path("vodka/src/dlls"));
            cmd.addFileArg(b.path(test_src));
            cmd.addFileInput(b.path(ds.src));
            cmd.addFileInput(b.path("vodka/src/dlls/common/pe_abi.hln"));
            cmd.addFileInput(b.path("vodka/src/dlls/common/utf16.hln"));
            cmd.addFileInput(b.path("vodka/src/dlls/common/com_base.hln"));
            cmd.addFileInput(b.path("vodka/src/dlls/common/forwarder.hln"));
            for (ds.deps) |dep| {
                cmd.addFileInput(b.path(dep));
            }
            test_step.dependOn(&cmd.step);
            continue;
        }
        const mod = b.createModule(.{
            .root_source_file = b.path(ds.src),
            .target = host_target,
            .optimize = optimize,
        });
        mod.addImport("vodka_dll_common", host_dll_common_mod);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
    }

    const HTestSpec = struct { test_src: []const u8, core: []const u8 };
    const h_tool_tests = [_]HTestSpec{
        .{ .test_src = "vodka/src/tools/xftmpl_test.hln", .core = "vodka/src/tools/xftmpl_core.hln" },
        .{ .test_src = "vodka/src/tools/vodkapath_test.hln", .core = "vodka/src/tools/vodkapath_core.hln" },
        .{ .test_src = "vodka/src/tools/vodkaboot_test.hln", .core = "vodka/src/tools/vodkaboot_core.hln" },
        .{ .test_src = "vodka/src/tools/sfnt2fon_test.hln", .core = "vodka/src/tools/sfnt2fon_core.hln" },
        .{ .test_src = "vodka/src/tools/specgen_test.hln", .core = "vodka/src/tools/specgen_core.hln" },
        .{ .test_src = "vodka/src/tools/devutils_test.hln", .core = "vodka/src/tools/devutils_core.hln" },
        .{ .test_src = "vodka/src/tools/makedep/makedep_test.hln", .core = "vodka/src/tools/makedep/core.hln" },
        .{ .test_src = "vodka/src/tools/ci/ci_test.hln", .core = "vodka/src/tools/ci/pipeline.hln" },
        .{ .test_src = "vodka/src/tools/gcc/gcc_test.hln", .core = "vodka/src/tools/gcc/core.hln" },
        .{ .test_src = "vodka/src/tools/maker/maker_test.hln", .core = "vodka/src/tools/maker/core.hln" },
        .{ .test_src = "vodka/src/tools/wbuild/wbuild_test.hln", .core = "vodka/src/tools/wbuild/core.hln" },
        .{ .test_src = "vodka/src/tools/mc/mc_test.hln", .core = "vodka/src/tools/mc/core.hln" },
        .{ .test_src = "vodka/src/tools/debug/debug_test.hln", .core = "vodka/src/tools/debug/core.hln" },
        .{ .test_src = "vodka/src/tools/common_test.hln", .core = "vodka/src/tools/common.hln" },
    };
    for (h_tool_tests) |ht| {
        const cmd = b.addSystemCommand(&.{ "hlc", "test" });
        cmd.addFileArg(b.path(ht.test_src));
        cmd.addFileInput(b.path(ht.core));
        test_step.dependOn(&cmd.step);
    }

    const winapi_test_cmd = b.addSystemCommand(&.{ "hlc", "test" });
    winapi_test_cmd.addFileArg(b.path("vodka/src/tools/winapi/winapi_test.hln"));
    for (winapi_h_deps) |dep| {
        winapi_test_cmd.addFileInput(b.path(dep));
    }
    test_step.dependOn(&winapi_test_cmd.step);

    const unicode_test_cmd = b.addSystemCommand(&.{ "hlc", "test" });
    unicode_test_cmd.addFileArg(b.path("vodka/src/tools/unicode/unicode_test.hln"));
    for (unicode_h_deps) |dep| {
        unicode_test_cmd.addFileInput(b.path(dep));
    }
    test_step.dependOn(&unicode_test_cmd.step);

    const idl_test_cmd = b.addSystemCommand(&.{ "hlc", "test" });
    idl_test_cmd.addFileArg(b.path("vodka/src/tools/idl/idl_test.hln"));
    for (idl_h_deps) |dep| {
        idl_test_cmd.addFileInput(b.path(dep));
    }
    test_step.dependOn(&idl_test_cmd.step);

    const dump_test_cmd = b.addSystemCommand(&.{ "hlc", "test" });
    dump_test_cmd.addFileArg(b.path("vodka/src/tools/dump/dump_test.hln"));
    for (dump_h_deps) |dep| {
        dump_test_cmd.addFileInput(b.path(dep));
    }
    test_step.dependOn(&dump_test_cmd.step);

    const rc_test_cmd = b.addSystemCommand(&.{ "hlc", "test" });
    rc_test_cmd.addFileArg(b.path("vodka/src/tools/rc/rc_test.hln"));
    for (rc_h_deps) |dep| {
        rc_test_cmd.addFileInput(b.path(dep));
    }
    test_step.dependOn(&rc_test_cmd.step);
}

fn resolveGnuTarget(
    b: *std.Build,
    default_target: std.Build.ResolvedTarget,
    glibc_compat: bool,
) std.Build.ResolvedTarget {
    if (glibc_compat and default_target.result.os.tag == .linux) {
        return b.resolveTargetQuery(.{
            .cpu_arch = default_target.result.cpu.arch,
            .cpu_model = default_target.query.cpu_model,
            .cpu_features_add = default_target.query.cpu_features_add,
            .cpu_features_sub = default_target.query.cpu_features_sub,
            .os_tag = .linux,
            .abi = .gnu,
            .glibc_version = .{ .major = 2, .minor = 31, .patch = 0 },
        });
    }
    return default_target;
}

fn hUnixTargetTriple(target: std.Build.ResolvedTarget) []const u8 {
    const arch = target.result.cpu.arch;
    return switch (target.result.os.tag) {
        .freebsd => switch (arch) {
            .x86_64 => "x86_64-unknown-freebsd",
            .aarch64 => "aarch64-unknown-freebsd",
            .x86 => "i686-unknown-freebsd",
            else => "x86_64-unknown-freebsd",
        },
        .macos => switch (arch) {
            .aarch64 => "aarch64-apple-darwin",
            else => "x86_64-apple-darwin",
        },
        else => switch (arch) {
            .x86_64 => "x86_64-linux-gnu",
            .x86 => "i686-linux-gnu",
            .aarch64 => "aarch64-linux-gnu",
            .arm => "armv7a-linux-gnueabihf",
            else => "x86_64-linux-gnu",
        },
    };
}

fn hOptFlag(optimize: std.builtin.OptimizeMode) []const u8 {
    return switch (optimize) {
        .debug => "-O0",
        .safe, .small => "-O2",
        .fast => "-O3",
    };
}

fn hWindowsTargetTriple(arch: std.Target.Cpu.Arch) []const u8 {
    return switch (arch) {
        .x86_64 => "x86_64-w64-windows-gnu",
        .x86 => "i686-w64-windows-gnu",
        .aarch64 => "aarch64-w64-windows-gnu",
        else => "x86_64-w64-windows-gnu",
    };
}

fn addHWindowsExecutable(
    b: *std.Build,
    name: []const u8,
    src_path: []const u8,
    libs: []const []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    const h_cmd = b.addSystemCommand(&.{ "hlc", "-c", "--no-gc", "--freestanding", "--target", hWindowsTargetTriple(target.result.cpu.arch) });
    if (target.result.cpu.arch == .x86_64) {
        h_cmd.addArgs(&.{ "--cpu", "x86-64-v2" });
    }
    h_cmd.addArg(hOptFlag(optimize));
    h_cmd.addArg("-I");
    h_cmd.addDirectoryArg(b.path("vodka/src/programs"));
    h_cmd.addArg("-I");
    h_cmd.addDirectoryArg(b.path("vodka/src/dlls"));
    h_cmd.addFileArg(b.path(src_path));
    h_cmd.addFileInput(b.path("vodka/src/programs/win_rt.hln"));
    h_cmd.addFileInput(b.path("vodka/src/dlls/win_test_rt.hln"));
    h_cmd.addFileInput(b.path("vodka/src/dlls/vk_test_rt.hln"));
    h_cmd.addArg("-o");
    const obj_file = h_cmd.addOutputFileArg(b.fmt("{s}.obj", .{name}));

    const exe_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = false,
        .strip = (optimize != .debug),
    });
    exe_mod.addObjectFile(obj_file);
    for (libs) |lib| exe_mod.linkSystemLibrary(lib, .{});
    const win_exe = b.addExecutable(.{
        .name = name,
        .root_module = exe_mod,
    });
    win_exe.entry = .{ .symbol_name = if (target.result.cpu.arch == .x86) "wWinMainCRTStartup@0" else "wWinMainCRTStartup" };
    win_exe.subsystem = .console;
    return win_exe;
}

fn addHLoaderExecutable(
    b: *std.Build,
    name: []const u8,
    entry_src: []const u8,
    dep_srcs: []const []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    const cmd = b.addSystemCommand(&.{ "hlc", "-c", "--no-gc", "--freestanding", "--pic" });
    cmd.addArg(hOptFlag(optimize));
    cmd.addArgs(&.{ "--target", hUnixTargetTriple(target) });
    if (target.result.cpu.arch == .x86_64) {
        cmd.addArgs(&.{ "--cpu", "x86-64-v2" });
    }
    cmd.addArg("-I");
    cmd.addDirectoryArg(b.path("vodka/src/loader"));
    cmd.addFileArg(b.path(entry_src));
    for (dep_srcs) |dep| {
        cmd.addFileInput(b.path(dep));
    }
    cmd.addArg("-o");
    const obj_file = cmd.addOutputFileArg(b.fmt("{s}.o", .{name}));

    const mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .pic = true,
        .strip = (optimize != .debug),
    });
    mod.addObjectFile(obj_file);
    mod.linkSystemLibrary("pthread", .{});
    const exe = b.addExecutable(.{
        .name = name,
        .root_module = mod,
    });
    exe.pie = true;
    exe.rdynamic = true;
    return exe;
}

fn addVodkaLoader(
    b: *std.Build,
    name: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    const deps = [_][]const u8{"vodka/src/loader/loader_core.hln"};
    return addHLoaderExecutable(b, name, "vodka/src/loader/main.hln", &deps, target, optimize);
}

fn addVodkaLoader64(
    b: *std.Build,
    name: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    const deps = [_][]const u8{ "vodka/src/loader/loader_core.hln", "vodka/src/loader/cpu64.hln" };
    return addHLoaderExecutable(b, name, "vodka/src/loader/loader64.hln", &deps, target, optimize);
}

fn hFreestandingUnixTriple(arch: std.Target.Cpu.Arch, os_tag: std.Target.Os.Tag) []const u8 {
    if (os_tag == .freebsd) {
        return switch (arch) {
            .x86_64 => "x86_64-freebsd-none",
            .aarch64 => "aarch64-freebsd-none",
            .x86 => "i686-freebsd-none",
            else => "x86_64-freebsd-none",
        };
    }
    return switch (arch) {
        .x86_64 => "x86_64-linux-none",
        .x86 => "i686-linux-none",
        .aarch64 => "aarch64-linux-none",
        .arm => "armv7a-linux-none",
        else => "x86_64-linux-none",
    };
}

fn addVodkaPreloader(
    b: *std.Build,
    name: []const u8,
    arch: std.Target.Cpu.Arch,
    os_tag: std.Target.Os.Tag,
    x86_64_cpu_model: std.Target.Query.CpuModel,
    optimize: std.builtin.OptimizeMode,
) std.Build.LazyPath {
    const is_32bit_fixed = (arch == .x86 or arch == .arm);
    const effective_opt: std.builtin.OptimizeMode = if (optimize == .debug) .small else optimize;
    const cmd = b.addSystemCommand(&.{ "hlc", "-c", "--no-gc", "--freestanding" });
    cmd.addArg(if (is_32bit_fixed) "--no-pic" else "--pic");
    cmd.addArg(hOptFlag(effective_opt));
    cmd.addArgs(&.{ "--target", hFreestandingUnixTriple(arch, os_tag) });
    if (arch == .x86_64) {
        cmd.addArgs(&.{ "--cpu", "x86-64-v2" });
    }
    cmd.addArg("-I");
    cmd.addDirectoryArg(b.path("vodka/src/preloader"));
    cmd.addFileArg(b.path("vodka/src/preloader/main.hln"));
    cmd.addFileInput(b.path("vodka/src/preloader/elf_util.hln"));
    cmd.addArg("-o");
    const obj_file = cmd.addOutputFileArg(b.fmt("{s}.o", .{name}));

    if (os_tag == .freebsd) {
        const emul = switch (arch) {
            .x86_64 => "elf_x86_64_fbsd",
            .aarch64 => "aarch64elf_fbsd",
            else => @panic("unsupported FreeBSD preloader architecture"),
        };
        const ld_cmd = b.addSystemCommand(&.{
            "ld.lld",
            "-m",
            emul,
            "-e",
            "_start",
            "-static",
            "-pie",
            "--no-dynamic-linker",
            "-z",
            "text",
            "-z",
            "noexecstack",
        });
        if (optimize != .debug) {
            ld_cmd.addArg("-s");
        }
        ld_cmd.addArg("-o");
        const out_bin = ld_cmd.addOutputFileArg(name);
        ld_cmd.addFileArg(obj_file);
        return out_bin;
    }

    const freestanding_target = b.resolveTargetQuery(.{
        .cpu_arch = arch,
        .cpu_model = if (arch == .x86_64) x86_64_cpu_model else .determined_by_arch_os,
        .os_tag = os_tag,
        .abi = .none,
    });
    const mod = b.createModule(.{
        .target = freestanding_target,
        .optimize = effective_opt,
        .link_libc = false,
        .pic = !is_32bit_fixed,
        .stack_protector = false,
        .stack_check = false,
        .red_zone = false,
        .omit_frame_pointer = false,
        .strip = (optimize != .debug),
    });
    mod.addObjectFile(obj_file);
    const exe = b.addExecutable(.{
        .name = name,
        .root_module = mod,
    });
    exe.entry = .{ .symbol_name = "_start" };
    exe.linkage = .static;
    if (is_32bit_fixed) {
        exe.pie = false;
        exe.image_base = 0x7d400000;
    } else {
        exe.pie = true;
    }
    return exe.getEmittedBin();
}

fn addHModule(
    b: *std.Build,
    out_name: []const u8,
    sym_prefix: []const u8,
    h_src: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Module {
    const is_win = target.result.os.tag == .windows;
    const cmd = b.addSystemCommand(&.{ "hlc", "-c", "--no-gc", "--freestanding" });
    if (!is_win) {
        cmd.addArgs(&.{ "--pic", "--target", hUnixTargetTriple(target) });
    } else {
        const triple: []const u8 = switch (target.result.cpu.arch) {
            .x86_64 => "x86_64-w64-windows-gnu",
            .x86 => "i686-w64-windows-gnu",
            .aarch64 => "aarch64-w64-windows-gnu",
            else => "x86_64-w64-windows-gnu",
        };
        cmd.addArgs(&.{ "--target", triple });
    }
    switch (optimize) {
        .Debug => cmd.addArg("-O0"),
        .ReleaseSafe, .ReleaseSmall => cmd.addArg("-O2"),
        .ReleaseFast => cmd.addArg("-O3"),
    }
    if (target.result.cpu.arch == .x86_64) {
        cmd.addArgs(&.{ "--cpu", "x86-64-v2" });
    }
    cmd.addArgs(&.{ "--symbol-prefix", b.fmt("{s}__", .{sym_prefix}) });
    cmd.addArg("--emit-c-header");
    const hdr_h = cmd.addOutputFileArg(b.fmt("{s}.h", .{out_name}));
    cmd.addFileArg(b.path(h_src));
    cmd.addArg("-o");
    const obj_file = cmd.addOutputFileArg(if (is_win) b.fmt("{s}.obj", .{out_name}) else b.fmt("{s}.o", .{out_name}));

    const tc = b.addTranslateC(.{
        .root_source_file = hdr_h,
        .target = target,
        .optimize = optimize,
        .link_libc = false,
    });
    const mod = tc.createModule();
    mod.pic = if (is_win) null else true;
    mod.addObjectFile(obj_file);
    return mod;
}

fn hArchName(arch: std.Target.Cpu.Arch) []const u8 {
    return switch (arch) {
        .x86_64 => "x86_64",
        .x86 => "x86",
        .aarch64 => "aarch64",
        .arm => "arm",
        else => "x86_64",
    };
}

fn hOsName(os_tag: std.Target.Os.Tag) []const u8 {
    return switch (os_tag) {
        .freebsd => "freebsd",
        .macos => "macos",
        .linux => "linux",
        else => @tagName(os_tag),
    };
}

fn resolveHRuntimeObj(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    override: ?[]const u8,
) []const u8 {
    if (override) |p| {
        if (p.len > 0) return p;
    }
    const is_cross = (target.result.os.tag != builtin.os.tag) or (target.result.cpu.arch != builtin.cpu.arch);
    const os_name = hOsName(target.result.os.tag);
    const arch_name = hArchName(target.result.cpu.arch);
    if (b.graph.environ_map.get("H_HOME")) |h_home| {
        if (h_home.len > 0) {
            if (is_cross) return b.fmt("{s}/libhl_runtime_{s}_{s}.o", .{ h_home, os_name, arch_name });
            return b.fmt("{s}/libhl_runtime_h.o", .{h_home});
        }
    }
    if (b.graph.environ_map.get("HOME")) |home| {
        if (is_cross) return b.fmt("{s}/.local/share/h/libhl_runtime_{s}_{s}.o", .{ home, os_name, arch_name });
        return b.fmt("{s}/.local/share/h/libhl_runtime_h.o", .{home});
    }
    if (is_cross) return b.fmt("/usr/local/share/h/libhl_runtime_{s}_{s}.o", .{ os_name, arch_name });
    return "/usr/local/share/h/libhl_runtime_h.o";
}

fn addHExecutable(
    b: *std.Build,
    name: []const u8,
    entry_src: []const u8,
    core_src: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    h_runtime_override: ?[]const u8,
) *std.Build.Step.Compile {
    const deps = [_][]const u8{core_src};
    return addHExecutableDeps(b, name, entry_src, &deps, target, optimize, h_runtime_override);
}

fn addHExecutableDeps(
    b: *std.Build,
    name: []const u8,
    entry_src: []const u8,
    dep_srcs: []const []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    h_runtime_override: ?[]const u8,
) *std.Build.Step.Compile {
    const h_rt_obj = resolveHRuntimeObj(b, target, h_runtime_override);
    const cmd = b.addSystemCommand(&.{ "hlc", "-c", "-O2", "--target", hUnixTargetTriple(target), "-I" });
    cmd.addDirectoryArg(b.path("vodka/src"));
    if (target.result.cpu.arch == .x86_64) {
        cmd.addArgs(&.{ "--cpu", "x86-64-v2" });
    }
    cmd.addFileArg(b.path(entry_src));
    for (dep_srcs) |dep| {
        cmd.addFileInput(b.path(dep));
    }
    cmd.addArg("-o");
    const obj_file = cmd.addOutputFileArg(b.fmt("{s}.o", .{name}));

    const mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
    });
    mod.addObjectFile(obj_file);
    mod.addObjectFile(.{ .cwd_relative = h_rt_obj });
    mod.linkSystemLibrary("m", .{});
    mod.linkSystemLibrary("pthread", .{});
    if (target.result.os.tag == .linux) {
        mod.linkSystemLibrary("dl", .{});
    }

    return b.addExecutable(.{
        .name = name,
        .root_module = mod,
    });
}

fn addHSharedLibrary(
    b: *std.Build,
    name: []const u8,
    entry_src: []const u8,
    dep_srcs: []const []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    const cmd = b.addSystemCommand(&.{ "hlc", "-c", "--no-gc", "--freestanding", "--pic", "--target", hUnixTargetTriple(target), "-I" });
    cmd.addDirectoryArg(b.path("vodka/src"));
    switch (optimize) {
        .Debug => cmd.addArg("-O0"),
        .ReleaseSafe, .ReleaseSmall => cmd.addArg("-O2"),
        .ReleaseFast => cmd.addArg("-O3"),
    }
    if (target.result.cpu.arch == .x86_64) {
        cmd.addArgs(&.{ "--cpu", "x86-64-v2" });
    }
    cmd.addFileArg(b.path(entry_src));
    for (dep_srcs) |dep| {
        cmd.addFileInput(b.path(dep));
    }
    cmd.addArg("-o");
    const obj_file = cmd.addOutputFileArg(b.fmt("lib{s}.o", .{name}));

    const mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .pic = true,
        .strip = (optimize != .debug),
    });
    mod.addObjectFile(obj_file);
    if (target.result.os.tag == .linux) {
        mod.linkSystemLibrary("dl", .{});
    }

    return b.addLibrary(.{
        .name = name,
        .linkage = .dynamic,
        .root_module = mod,
    });
}
