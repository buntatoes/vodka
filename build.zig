// SPDX-License-Identifier: Apache-2.0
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
    const dll_set = b.option(dll_manifest.DllTier, "dll-set", "Windows PE DLL tier to build (core, gaming, full)") orelse .full;
    const bindir = b.option([]const u8, "bindir", "Configured installation bindir for vodka CLI") orelse "/usr/local/bin";
    const libdir = b.option([]const u8, "libdir", "Configured installation libdir for vodka CLI") orelse "/usr/local/lib";

    const host_target = resolveGnuTarget(b, default_target, glibc_compat);

    const cli_options = b.addOptions();
    cli_options.addOption([]const u8, "bindir", bindir);
    cli_options.addOption([]const u8, "libdir", libdir);

    // 1. vodka-loader & vodka64 (host) — Native Zig + inline-asm loaders (replaces loader/ & loader64/)
    const host_loader = addVodkaLoader(b, "vodka-loader", host_target, optimize);
    b.installArtifact(host_loader);

    const host_loader64 = addVodkaLoader64(b, "vodka64", host_target, optimize);
    b.installArtifact(host_loader64);

    // 2. vodka-preloader & vodka64-preloader (host) — Freestanding zero-libc Zig + asm preloaders
    if (default_target.result.os.tag == .linux) {
        const host_preloader = addVodkaPreloader(b, "vodka-preloader", default_target.result.cpu.arch, x86_64_cpu_model, optimize);
        b.installArtifact(host_preloader);

        const host_preloader64 = addVodkaPreloader(b, "vodka64-preloader", .x86_64, x86_64_cpu_model, optimize);
        b.installArtifact(host_preloader64);
    }

    // Install Vodka prefix INF, XDG desktop entry, and bundle metadata
    const inst_inf = b.addInstallFileWithDir(b.path("vodka/src/loader/vodka.inf"), .{ .custom = "share/vodka" }, "vodka.inf");
    b.getInstallStep().dependOn(&inst_inf.step);
    const inst_desktop = b.addInstallFileWithDir(b.path("vodka/src/loader/vodka.desktop"), .{ .custom = "share/applications" }, "vodka.desktop");
    b.getInstallStep().dependOn(&inst_desktop.step);
    const inst_plist = b.addInstallFileWithDir(b.path("vodka/src/loader/vodka_info.plist.in"), .{ .custom = "share/vodka" }, "vodka_info.plist.in");
    b.getInstallStep().dependOn(&inst_plist.step);

    // Multi-arch loader + preloader artifacts under lib/vodka/<arch>-unix/
    if (multi_arch) {
        const ArchSpec = struct {
            arch: std.Target.Cpu.Arch,
            dir: []const u8,
        };
        const arches = [_]ArchSpec{
            .{ .arch = .x86_64, .dir = "x86_64-unix" },
            .{ .arch = .x86, .dir = "i386-unix" },
            .{ .arch = .aarch64, .dir = "aarch64-unix" },
        };
        for (arches) |spec| {
            const arch_gnu = b.resolveTargetQuery(.{
                .cpu_arch = spec.arch,
                .cpu_model = if (spec.arch == .x86_64) x86_64_cpu_model else .determined_by_arch_os,
                .os_tag = .linux,
                .abi = .gnu,
                .glibc_version = if (glibc_compat) .{ .major = 2, .minor = 31, .patch = 0 } else null,
            });
            const loader_exe = addVodkaLoader(b, b.fmt("vodka-loader-{s}", .{spec.dir}), arch_gnu, optimize);
            const install_loader = b.addInstallFileWithDir(
                loader_exe.getEmittedBin(),
                .{ .custom = b.fmt("lib/vodka/{s}", .{spec.dir}) },
                "vodka-loader",
            );
            b.getInstallStep().dependOn(&install_loader.step);

            const preloader_exe = addVodkaPreloader(b, b.fmt("vodka-preloader-{s}", .{spec.dir}), spec.arch, x86_64_cpu_model, optimize);
            const install_preloader = b.addInstallFileWithDir(
                preloader_exe.getEmittedBin(),
                .{ .custom = b.fmt("lib/vodka/{s}", .{spec.dir}) },
                "vodka-preloader",
            );
            b.getInstallStep().dependOn(&install_preloader.step);

            // Install 64-bit vodka64 + vodka64-preloader for 64-bit arches and dual-arch i386-unix bridge
            const loader64_arch: std.Target.Cpu.Arch = if (spec.arch == .aarch64) .aarch64 else .x86_64;
            const loader64_gnu = b.resolveTargetQuery(.{
                .cpu_arch = loader64_arch,
                .cpu_model = if (loader64_arch == .x86_64) x86_64_cpu_model else .determined_by_arch_os,
                .os_tag = .linux,
                .abi = .gnu,
                .glibc_version = if (glibc_compat) .{ .major = 2, .minor = 31, .patch = 0 } else null,
            });
            const loader64_exe = addVodkaLoader64(b, b.fmt("vodka64-{s}", .{spec.dir}), loader64_gnu, optimize);
            const install_loader64 = b.addInstallFileWithDir(
                loader64_exe.getEmittedBin(),
                .{ .custom = b.fmt("lib/vodka/{s}", .{spec.dir}) },
                "vodka64",
            );
            b.getInstallStep().dependOn(&install_loader64.step);

            const preloader64_exe = addVodkaPreloader(b, b.fmt("vodka64-preloader-{s}", .{spec.dir}), loader64_arch, x86_64_cpu_model, optimize);
            const install_preloader64 = b.addInstallFileWithDir(
                preloader64_exe.getEmittedBin(),
                .{ .custom = b.fmt("lib/vodka/{s}", .{spec.dir}) },
                "vodka64-preloader",
            );
            b.getInstallStep().dependOn(&install_preloader64.step);
        }
    }

    // 3. vodka — Top-level CLI launcher
    const cli_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/cli/main.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
    });
    cli_mod.addOptions("build_options", cli_options);
    const cli_exe = b.addExecutable(.{
        .name = "vodka",
        .root_module = cli_mod,
    });
    b.installArtifact(cli_exe);

    // 4. vodka-install — Atomic build installer
    const install_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/install/main.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
    });
    const install_exe = b.addExecutable(.{
        .name = "vodka-install",
        .root_module = install_mod,
    });
    b.installArtifact(install_exe);

    // 5. vodka-proto — Native H protocol compiler: server/protocol.def parser & Zig generator
    b.installArtifact(addHExecutable(b, "vodka-proto", "vodka/src/server/protocol.hln", "vodka/src/server/protocol_core.hln", host_target, optimize));

    // 5b. vodka-triple — Native H target triple detector & canonicalizer
    b.installArtifact(addHExecutable(b, "vodka-triple", "vodka/src/tools/target_triple.hln", "vodka/src/tools/target_triple_core.hln", host_target, optimize));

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
    const xaudio_dsp_core_h_host = addHModule(b, "xaudio_dsp_core_h", "xaudio_dsp_core_h", "vodka/src/dlls/xaudio/xaudio_dsp_core.hln", host_target, optimize);
    const dxbc_core_h_host = addHModule(b, "dxbc_core_h", "dxbc_core_h", "vodka/src/dlls/gfx/dxbc_core.hln", host_target, optimize);
    const xkb_core_h_mod = addHModule(b, "xkb_core_h", "xkb_core_h", "vodka/src/wayland/xkb_core.hln", host_target, optimize);
    const wire_core_h_mod = addHModule(b, "wire_core_h", "wire_core_h", "vodka/src/wayland/wire_core.hln", host_target, optimize);
    const display_config_core_h_mod = addHModule(b, "display_config_core_h", "display_config_core_h", "vodka/src/wayland/display_config_core.hln", host_target, optimize);
    const server_core_h_mod = addHModule(b, "server_core_h", "server_core_h", "vodka/src/server/server_core.hln", host_target, optimize);

    // 6. vodkaserver — Native Zig NT kernel daemon
    const server_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/server/main.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
    });
    server_mod.addImport("server_core_h", server_core_h_mod);
    const server_exe = b.addExecutable(.{
        .name = "vodkaserver",
        .root_module = server_mod,
    });
    b.installArtifact(server_exe);

    const vk_vendor_quirks_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/vk_vendor_quirks.zig"),
        .target = host_target,
        .optimize = optimize,
        .pic = true,
    });
    vk_vendor_quirks_mod.addImport("vk_vendor_quirks_h", vk_vendor_quirks_h_mod);

    // 7. vodka-wayland — Pure-Zig Wayland display driver & compositor engine
    const wayland_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/wayland/main.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
    });
    wayland_mod.addImport("vk_vendor_quirks", vk_vendor_quirks_mod);
    wayland_mod.addImport("xkb_core_h", xkb_core_h_mod);
    wayland_mod.addImport("wire_core_h", wire_core_h_mod);
    wayland_mod.addImport("display_config_core_h", display_config_core_h_mod);
    const wayland_exe = b.addExecutable(.{
        .name = "vodka-wayland",
        .root_module = wayland_mod,
    });
    b.installArtifact(wayland_exe);

    // 8. libvodkawayland.so — Wayland Unixlib shared library
    const wayland_so_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/wayland/unixlib.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
        .pic = true,
        .strip = (optimize != .debug),
    });
    wayland_so_mod.addImport("vk_vendor_quirks", vk_vendor_quirks_mod);
    wayland_so_mod.addImport("xkb_core_h", xkb_core_h_mod);
    wayland_so_mod.addImport("wire_core_h", wire_core_h_mod);
    wayland_so_mod.addImport("display_config_core_h", display_config_core_h_mod);
    const wayland_so = b.addLibrary(.{
        .name = "vodkawayland",
        .linkage = .dynamic,
        .root_module = wayland_so_mod,
    });
    b.installArtifact(wayland_so);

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

    // 9b. vodka-audio & libvodka_audio.so — Native PipeWire + ALSA WASAPI audio engine
    const audio_exe_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/audio/main.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
    });
    const audio_exe = b.addExecutable(.{
        .name = "vodka-audio",
        .root_module = audio_exe_mod,
    });
    b.installArtifact(audio_exe);

    const audio_so_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/audio/unixlib.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
        .pic = true,
        .strip = (optimize != .debug),
    });
    const audio_so = b.addLibrary(.{
        .name = "vodka_audio",
        .linkage = .dynamic,
        .root_module = audio_so_mod,
    });
    b.installArtifact(audio_so);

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
            const xaudio_dsp_core_h_win = addHModule(
                b,
                b.fmt("xaudio_dsp_core_h_{s}", .{@tagName(wa.arch)}),
                "xaudio_dsp_core_h",
                "vodka/src/dlls/xaudio/xaudio_dsp_core.hln",
                win_target,
                optimize,
            );
            const dxbc_core_h_win = addHModule(
                b,
                b.fmt("dxbc_core_h_{s}", .{@tagName(wa.arch)}),
                "dxbc_core_h",
                "vodka/src/dlls/gfx/dxbc_core.hln",
                win_target,
                optimize,
            );
            for (dll_manifest.all_dlls) |ds| {
                if (!dll_manifest.includesTier(dll_set, ds.tier)) continue;
                const dll_mod = b.createModule(.{
                    .root_source_file = b.path(ds.src),
                    .target = win_target,
                    .optimize = optimize,
                    .link_libc = false,
                    .strip = (optimize != .debug),
                });
                dll_mod.addImport("vodka_dll_common", dll_common_mod);
                if (std.mem.indexOf(u8, ds.src, "xaudio") != null) {
                    dll_mod.addImport("xaudio_dsp_core_h", xaudio_dsp_core_h_win);
                }
                if (needsDxbcCoreH(ds.src)) {
                    dll_mod.addImport("dxbc_core_h", dxbc_core_h_win);
                }
                if (std.mem.startsWith(u8, ds.name, "xaudio2_")) {
                    dll_mod.linkSystemLibrary("kernel32", .{});
                    dll_mod.linkSystemLibrary("ole32", .{});
                } else if (std.mem.eql(u8, ds.name, "nvapi64") or std.mem.eql(u8, ds.name, "nvapi")) {
                    dll_mod.linkSystemLibrary("kernel32", .{});
                }
                const dll_lib = b.addLibrary(.{
                    .name = ds.name,
                    .linkage = .dynamic,
                    .root_module = dll_mod,
                });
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
            .{ .name = "vodka_smoke", .src = "vodka/src/dlls/vodka_smoke.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodka_dll_test", .src = "vodka/src/dlls/vodka_dll_test.zig", .libs = &.{ "kernel32", "ntdll" } },
            .{ .name = "vodka_os_test", .src = "vodka/src/dlls/vodka_os_test.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodka_gui_smoke", .src = "vodka/src/dlls/vodka_gui_smoke.zig", .libs = &.{ "kernel32", "gdi32", "user32" } },
            .{ .name = "vodka_reg_test", .src = "vodka/src/dlls/vodka_reg_test.zig", .libs = &.{ "kernel32", "advapi32" } },
            .{ .name = "vodka_vk_test", .src = "vodka/src/dlls/vodka_vk_test.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodka_net_test", .src = "vodka/src/dlls/vodka_net_test.zig", .libs = &.{ "kernel32", "ws2_32", "winmm", "xinput1_4" } },
            .{ .name = "vodka_desktop_test", .src = "vodka/src/dlls/vodka_desktop_test.zig", .libs = &.{ "kernel32", "bcrypt", "ole32", "shell32", "shlwapi", "psapi" } },
            .{ .name = "vodka_wave8_test", .src = "vodka/src/dlls/vodka_wave8_test.zig", .libs = &.{ "kernel32", "crypt32", "iphlpapi", "setupapi", "winhttp" } },
            .{ .name = "vodka_vk_compute", .src = "vodka/src/dlls/vodka_vk_compute.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodka_vk_triangle", .src = "vodka/src/dlls/vodka_vk_triangle.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodka_vk_3d", .src = "vodka/src/dlls/vodka_vk_3d.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodka_server_rpc_test", .src = "vodka/src/dlls/vodka_server_rpc_test.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodka_dxgi_d3d11_test", .src = "vodka/src/dlls/vodka_dxgi_d3d11_test.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodka_phase1_dll_test", .src = "vodka/src/dlls/vodka_phase1_dll_test.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodka_phase2_nt_test", .src = "vodka/src/dlls/vodka_phase2_nt_test.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodka_phase3_crt_test", .src = "vodka/src/dlls/vodka_phase3_crt_test.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodka_phase4_gfx_test", .src = "vodka/src/dlls/vodka_phase4_gfx_test.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodka_phase5_media_test", .src = "vodka/src/dlls/vodka_phase5_media_test.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodka_phase6_sys_test", .src = "vodka/src/dlls/vodka_phase6_sys_test.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodka_phase7_winrt_web_test", .src = "vodka/src/dlls/vodka_phase7_winrt_web_test.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodka_phase8_final_dll_test", .src = "vodka/src/dlls/vodka_phase8_final_dll_test.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodka_wave9_test", .src = "vodka/src/dlls/vodka_wave9_test.zig", .libs = &.{"kernel32"} },
            .{ .name = "hostname", .src = "vodka/src/programs/hostname.zig", .libs = &.{"kernel32"} },
            .{ .name = "whoami", .src = "vodka/src/programs/whoami.zig", .libs = &.{ "kernel32", "advapi32" } },
            .{ .name = "cmd", .src = "vodka/src/programs/cmd.zig", .libs = &.{"kernel32"} },
            .{ .name = "timeout", .src = "vodka/src/programs/timeout.zig", .libs = &.{"kernel32"} },
            .{ .name = "where", .src = "vodka/src/programs/where.zig", .libs = &.{"kernel32"} },
            .{ .name = "find", .src = "vodka/src/programs/find.zig", .libs = &.{"kernel32"} },
            .{ .name = "sort", .src = "vodka/src/programs/sort.zig", .libs = &.{"kernel32"} },
            .{ .name = "reg", .src = "vodka/src/programs/reg.zig", .libs = &.{ "kernel32", "advapi32" } },
            .{ .name = "attrib", .src = "vodka/src/programs/attrib.zig", .libs = &.{"kernel32"} },
            .{ .name = "fc", .src = "vodka/src/programs/fc.zig", .libs = &.{"kernel32"} },
            .{ .name = "tasklist", .src = "vodka/src/programs/tasklist.zig", .libs = &.{"kernel32"} },
            .{ .name = "taskkill", .src = "vodka/src/programs/taskkill.zig", .libs = &.{"kernel32"} },
            .{ .name = "xcopy", .src = "vodka/src/programs/xcopy.zig", .libs = &.{"kernel32"} },
            .{ .name = "setx", .src = "vodka/src/programs/setx.zig", .libs = &.{ "kernel32", "advapi32" } },
            .{ .name = "shutdown", .src = "vodka/src/programs/shutdown.zig", .libs = &.{"kernel32"} },
            .{ .name = "subst", .src = "vodka/src/programs/subst.zig", .libs = &.{"kernel32"} },
            .{ .name = "systeminfo", .src = "vodka/src/programs/systeminfo.zig", .libs = &.{"kernel32"} },
            .{ .name = "ipconfig", .src = "vodka/src/programs/ipconfig.zig", .libs = &.{ "kernel32", "iphlpapi" } },
            .{ .name = "ping", .src = "vodka/src/programs/ping.zig", .libs = &.{ "kernel32", "ws2_32", "winmm" } },
            .{ .name = "arp", .src = "vodka/src/programs/arp.zig", .libs = &.{"kernel32"} },
            .{ .name = "chcp", .src = "vodka/src/programs/chcp.zig", .libs = &.{"kernel32"} },
            .{ .name = "eject", .src = "vodka/src/programs/eject.zig", .libs = &.{"kernel32"} },
            .{ .name = "expand", .src = "vodka/src/programs/expand.zig", .libs = &.{"kernel32"} },
            .{ .name = "findstr", .src = "vodka/src/programs/findstr.zig", .libs = &.{"kernel32"} },
            .{ .name = "fsutil", .src = "vodka/src/programs/fsutil.zig", .libs = &.{"kernel32"} },
            .{ .name = "netstat", .src = "vodka/src/programs/netstat.zig", .libs = &.{"kernel32"} },
            .{ .name = "regini", .src = "vodka/src/programs/regini.zig", .libs = &.{"kernel32"} },
            .{ .name = "start", .src = "vodka/src/programs/start.zig", .libs = &.{"kernel32"} },
            .{ .name = "winver", .src = "vodka/src/programs/winver.zig", .libs = &.{"kernel32"} },
            .{ .name = "cacls", .src = "vodka/src/programs/cacls.zig", .libs = &.{"kernel32"} },
            .{ .name = "icacls", .src = "vodka/src/programs/icacls.zig", .libs = &.{"kernel32"} },
            .{ .name = "dxdiag", .src = "vodka/src/programs/dxdiag.zig", .libs = &.{"kernel32"} },
            .{ .name = "certutil", .src = "vodka/src/programs/certutil.zig", .libs = &.{"kernel32"} },
            .{ .name = "cabarc", .src = "vodka/src/programs/cabarc.zig", .libs = &.{"kernel32"} },
            .{ .name = "makecab", .src = "vodka/src/programs/makecab.zig", .libs = &.{"kernel32"} },
            .{ .name = "extrac32", .src = "vodka/src/programs/extrac32.zig", .libs = &.{"kernel32"} },
            .{ .name = "robocopy", .src = "vodka/src/programs/robocopy.zig", .libs = &.{"kernel32"} },
            .{ .name = "rundll32", .src = "vodka/src/programs/rundll32.zig", .libs = &.{"kernel32"} },
            .{ .name = "regsvr32", .src = "vodka/src/programs/regsvr32.zig", .libs = &.{"kernel32"} },
            .{ .name = "sc", .src = "vodka/src/programs/sc.zig", .libs = &.{ "kernel32", "advapi32" } },
            .{ .name = "net", .src = "vodka/src/programs/net.zig", .libs = &.{ "kernel32", "advapi32" } },
            .{ .name = "conhost", .src = "vodka/src/programs/conhost.zig", .libs = &.{"kernel32"} },
            .{ .name = "wmic", .src = "vodka/src/programs/wmic.zig", .libs = &.{"kernel32"} },
            // Extended system & utility suite (73 native PE64 programs)
            .{ .name = "powershell", .src = "vodka/src/programs/powershell.zig", .libs = &.{"kernel32"} },
            .{ .name = "cscript", .src = "vodka/src/programs/cscript.zig", .libs = &.{"kernel32"} },
            .{ .name = "wscript", .src = "vodka/src/programs/wscript.zig", .libs = &.{"kernel32"} },
            .{ .name = "mshta", .src = "vodka/src/programs/mshta.zig", .libs = &.{"kernel32"} },
            .{ .name = "netsh", .src = "vodka/src/programs/netsh.zig", .libs = &.{"kernel32"} },
            .{ .name = "schtasks", .src = "vodka/src/programs/schtasks.zig", .libs = &.{"kernel32"} },
            .{ .name = "wevtutil", .src = "vodka/src/programs/wevtutil.zig", .libs = &.{"kernel32"} },
            .{ .name = "dism", .src = "vodka/src/programs/dism.zig", .libs = &.{"kernel32"} },
            .{ .name = "pnputil", .src = "vodka/src/programs/pnputil.zig", .libs = &.{"kernel32"} },
            .{ .name = "secedit", .src = "vodka/src/programs/secedit.zig", .libs = &.{"kernel32"} },
            .{ .name = "runas", .src = "vodka/src/programs/runas.zig", .libs = &.{"kernel32"} },
            .{ .name = "klist", .src = "vodka/src/programs/klist.zig", .libs = &.{"kernel32"} },
            .{ .name = "msiexec", .src = "vodka/src/programs/msiexec.zig", .libs = &.{"kernel32"} },
            .{ .name = "msidb", .src = "vodka/src/programs/msidb.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodkamsibuilder", .src = "vodka/src/programs/vodkamsibuilder.zig", .libs = &.{"kernel32"} },
            .{ .name = "uninstaller", .src = "vodka/src/programs/uninstaller.zig", .libs = &.{"kernel32"} },
            .{ .name = "wusa", .src = "vodka/src/programs/wusa.zig", .libs = &.{"kernel32"} },
            .{ .name = "sdbinst", .src = "vodka/src/programs/sdbinst.zig", .libs = &.{"kernel32"} },
            .{ .name = "aspnet_regiis", .src = "vodka/src/programs/aspnet_regiis.zig", .libs = &.{"kernel32"} },
            .{ .name = "dotnetfx35", .src = "vodka/src/programs/dotnetfx35.zig", .libs = &.{"kernel32"} },
            .{ .name = "ngen", .src = "vodka/src/programs/ngen.zig", .libs = &.{"kernel32"} },
            .{ .name = "regasm", .src = "vodka/src/programs/regasm.zig", .libs = &.{"kernel32"} },
            .{ .name = "regsvcs", .src = "vodka/src/programs/regsvcs.zig", .libs = &.{"kernel32"} },
            .{ .name = "servicemodelreg", .src = "vodka/src/programs/servicemodelreg.zig", .libs = &.{"kernel32"} },
            .{ .name = "services", .src = "vodka/src/programs/services.zig", .libs = &.{"kernel32"} },
            .{ .name = "svchost", .src = "vodka/src/programs/svchost.zig", .libs = &.{"kernel32"} },
            .{ .name = "rpcss", .src = "vodka/src/programs/rpcss.zig", .libs = &.{"kernel32"} },
            .{ .name = "dllhost", .src = "vodka/src/programs/dllhost.zig", .libs = &.{"kernel32"} },
            .{ .name = "spoolsv", .src = "vodka/src/programs/spoolsv.zig", .libs = &.{"kernel32"} },
            .{ .name = "plugplay", .src = "vodka/src/programs/plugplay.zig", .libs = &.{"kernel32"} },
            .{ .name = "termsv", .src = "vodka/src/programs/termsv.zig", .libs = &.{"kernel32"} },
            .{ .name = "winmgmt", .src = "vodka/src/programs/winmgmt.zig", .libs = &.{"kernel32"} },
            .{ .name = "wuauserv", .src = "vodka/src/programs/wuauserv.zig", .libs = &.{"kernel32"} },
            .{ .name = "presentationfontcache", .src = "vodka/src/programs/presentationfontcache.zig", .libs = &.{"kernel32"} },
            .{ .name = "lodctr", .src = "vodka/src/programs/lodctr.zig", .libs = &.{"kernel32"} },
            .{ .name = "unlodctr", .src = "vodka/src/programs/unlodctr.zig", .libs = &.{"kernel32"} },
            .{ .name = "mofcomp", .src = "vodka/src/programs/mofcomp.zig", .libs = &.{"kernel32"} },
            .{ .name = "msinfo32", .src = "vodka/src/programs/msinfo32.zig", .libs = &.{"kernel32"} },
            .{ .name = "getminidump", .src = "vodka/src/programs/getminidump.zig", .libs = &.{"kernel32"} },
            .{ .name = "icinfo", .src = "vodka/src/programs/icinfo.zig", .libs = &.{"kernel32"} },
            .{ .name = "belauncher", .src = "vodka/src/programs/belauncher.zig", .libs = &.{"kernel32"} },
            .{ .name = "dplaysvr", .src = "vodka/src/programs/dplaysvr.zig", .libs = &.{"kernel32"} },
            .{ .name = "dpnsvr", .src = "vodka/src/programs/dpnsvr.zig", .libs = &.{"kernel32"} },
            .{ .name = "dpvsetup", .src = "vodka/src/programs/dpvsetup.zig", .libs = &.{"kernel32"} },
            .{ .name = "rundll16", .src = "vodka/src/programs/rundll16.zig", .libs = &.{"kernel32"} },
            .{ .name = "winhelp16", .src = "vodka/src/programs/winhelp16.zig", .libs = &.{"kernel32"} },
            .{ .name = "winoldap16", .src = "vodka/src/programs/winoldap16.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodkavdm", .src = "vodka/src/programs/vodkavdm.zig", .libs = &.{"kernel32"} },
            .{ .name = "explorer", .src = "vodka/src/programs/explorer.zig", .libs = &.{"kernel32"} },
            .{ .name = "control", .src = "vodka/src/programs/control.zig", .libs = &.{"kernel32"} },
            .{ .name = "regedit", .src = "vodka/src/programs/regedit.zig", .libs = &.{"kernel32"} },
            .{ .name = "taskmgr", .src = "vodka/src/programs/taskmgr.zig", .libs = &.{"kernel32"} },
            .{ .name = "notepad", .src = "vodka/src/programs/notepad.zig", .libs = &.{"kernel32"} },
            .{ .name = "wordpad", .src = "vodka/src/programs/wordpad.zig", .libs = &.{"kernel32"} },
            .{ .name = "write", .src = "vodka/src/programs/write.zig", .libs = &.{"kernel32"} },
            .{ .name = "clock", .src = "vodka/src/programs/clock.zig", .libs = &.{"kernel32"} },
            .{ .name = "progman", .src = "vodka/src/programs/progman.zig", .libs = &.{"kernel32"} },
            .{ .name = "oleview", .src = "vodka/src/programs/oleview.zig", .libs = &.{"kernel32"} },
            .{ .name = "hh", .src = "vodka/src/programs/hh.zig", .libs = &.{"kernel32"} },
            .{ .name = "winhlp32", .src = "vodka/src/programs/winhlp32.zig", .libs = &.{"kernel32"} },
            .{ .name = "iexplore", .src = "vodka/src/programs/iexplore.zig", .libs = &.{"kernel32"} },
            .{ .name = "wmplayer", .src = "vodka/src/programs/wmplayer.zig", .libs = &.{"kernel32"} },
            .{ .name = "view", .src = "vodka/src/programs/view.zig", .libs = &.{"kernel32"} },
            .{ .name = "tabtip", .src = "vodka/src/programs/tabtip.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodkabrowser", .src = "vodka/src/programs/vodkabrowser.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodkacfg", .src = "vodka/src/programs/vodkacfg.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodkaconsole", .src = "vodka/src/programs/vodkaconsole.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodkadbg", .src = "vodka/src/programs/vodkadbg.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodkadevice", .src = "vodka/src/programs/vodkadevice.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodkafile", .src = "vodka/src/programs/vodkafile.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodkamenubuilder", .src = "vodka/src/programs/vodkamenubuilder.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodkamine", .src = "vodka/src/programs/vodkamine.zig", .libs = &.{"kernel32"} },
            .{ .name = "vodkatest", .src = "vodka/src/programs/vodkatest.zig", .libs = &.{"kernel32"} },
        };
        for (win_test_exes) |wte| {
            const exe_mod = b.createModule(.{
                .root_source_file = b.path(wte.src),
                .target = win64_target,
                .optimize = optimize,
                .link_libc = false,
                .strip = (optimize != .debug),
            });
            for (wte.libs) |lib| exe_mod.linkSystemLibrary(lib, .{});
            const win_exe = b.addExecutable(.{
                .name = wte.name,
                .root_module = exe_mod,
            });
            win_exe.subsystem = .console;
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
        const wow64_smoke_mod = b.createModule(.{
            .root_source_file = b.path("vodka/src/dlls/vodka_wow64_smoke.zig"),
            .target = win32_target,
            .optimize = optimize,
            .link_libc = false,
            .strip = (optimize != .debug),
        });
        wow64_smoke_mod.linkSystemLibrary("kernel32", .{});
        const wow64_smoke_exe = b.addExecutable(.{
            .name = "vodka_wow64_smoke",
            .root_module = wow64_smoke_mod,
        });
        wow64_smoke_exe.subsystem = .console;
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
        b.installArtifact(addHExecutable(b, ht.name, ht.entry, ht.core, host_target, optimize));
    }

    // 16-30. Pure-Zig Windows build, analysis, Unicode/NLS, debug, and CI toolchain
    const HostToolSpec = struct { name: []const u8, src: []const u8 };
    const toolchain_tools = [_]HostToolSpec{
        .{ .name = "vodka-rc", .src = "vodka/src/tools/rc/main.zig" },
        .{ .name = "vodka-dump", .src = "vodka/src/tools/dump/main.zig" },
        .{ .name = "vodka-idl", .src = "vodka/src/tools/idl/main.zig" },
        .{ .name = "vodka-unicode", .src = "vodka/src/tools/unicode/main.zig" },
        .{ .name = "vodka-winapi", .src = "vodka/src/tools/winapi/main.zig" },
    };
    var unicode_exe: ?*std.Build.Step.Compile = null;
    for (toolchain_tools) |tool| {
        const mod = b.createModule(.{
            .root_source_file = b.path(tool.src),
            .target = host_target,
            .optimize = optimize,
            .link_libc = true,
            .strip = (optimize != .debug),
        });
        const exe = b.addExecutable(.{
            .name = tool.name,
            .root_module = mod,
        });
        b.installArtifact(exe);
        if (std.mem.eql(u8, tool.name, "vodka-unicode")) {
            unicode_exe = exe;
        }
    }

    // 13. Standalone Windows .nls binary tables compiled directly by vodka-unicode
    if (unicode_exe) |uexe| {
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
            const run_u = b.addRunArtifact(uexe);
            run_u.addArg(spec.flag);
            if (spec.arg) |a| run_u.addArg(a);
            const out_file = run_u.addOutputFileArg(spec.out);
            const inst = b.addInstallFileWithDir(out_file, .{ .custom = "share/vodka/nls" }, spec.out);
            b.getInstallStep().dependOn(&inst.step);
        }
    }

    // Unit tests
    const test_step = b.step("test", "Run Vodka Zig unit tests");

    const loader_test_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/loader/main.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
    });
    loader_test_mod.linkSystemLibrary("pthread", .{});
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = loader_test_mod })).step);

    const loader64_test_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/loader/loader64.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
    });
    loader64_test_mod.linkSystemLibrary("pthread", .{});
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = loader64_test_mod })).step);

    const inf_test_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/loader/inf_engine.zig"),
        .target = host_target,
        .optimize = optimize,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = inf_test_mod })).step);

    const bundle_test_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/loader/desktop_bundle.zig"),
        .target = host_target,
        .optimize = optimize,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = bundle_test_mod })).step);

    const unix_bridge_test_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/ntdll/unix_bridge.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = unix_bridge_test_mod })).step);

    const preloader_elf_test_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/preloader/elf_util.zig"),
        .target = host_target,
        .optimize = optimize,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = preloader_elf_test_mod })).step);

    const cli_test_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/cli/main.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
    });
    cli_test_mod.addOptions("build_options", cli_options);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = cli_test_mod })).step);

    const install_test_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/install/main.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = install_test_mod })).step);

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

    const server_test_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/server/main.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
    });
    server_test_mod.addImport("server_core_h", server_core_h_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = server_test_mod })).step);

    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = vk_vendor_quirks_mod })).step);

    const wayland_test_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/wayland/main.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
    });
    wayland_test_mod.addImport("vk_vendor_quirks", vk_vendor_quirks_mod);
    wayland_test_mod.addImport("xkb_core_h", xkb_core_h_mod);
    wayland_test_mod.addImport("wire_core_h", wire_core_h_mod);
    wayland_test_mod.addImport("display_config_core_h", display_config_core_h_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = wayland_test_mod })).step);

    const wayland_unixlib_test_mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/wayland/unixlib.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
    });
    wayland_unixlib_test_mod.addImport("vk_vendor_quirks", vk_vendor_quirks_mod);
    wayland_unixlib_test_mod.addImport("xkb_core_h", xkb_core_h_mod);
    wayland_unixlib_test_mod.addImport("wire_core_h", wire_core_h_mod);
    wayland_unixlib_test_mod.addImport("display_config_core_h", display_config_core_h_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = wayland_unixlib_test_mod })).step);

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
        if (std.mem.indexOf(u8, src, "xaudio") != null) {
            mod.addImport("xaudio_dsp_core_h", xaudio_dsp_core_h_host);
        }
        if (needsDxbcCoreH(src)) {
            mod.addImport("dxbc_core_h", dxbc_core_h_host);
        }
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
    }
    for (dll_manifest.all_dlls) |ds| {
        if (!ds.has_test) continue;
        if (!dll_manifest.includesTier(dll_set, ds.tier)) continue;
        const mod = b.createModule(.{
            .root_source_file = b.path(ds.src),
            .target = host_target,
            .optimize = optimize,
        });
        mod.addImport("vodka_dll_common", host_dll_common_mod);
        if (std.mem.indexOf(u8, ds.src, "xaudio") != null) {
            mod.addImport("xaudio_dsp_core_h", xaudio_dsp_core_h_host);
        }
        if (needsDxbcCoreH(ds.src)) {
            mod.addImport("dxbc_core_h", dxbc_core_h_host);
        }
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
    };
    for (h_tool_tests) |ht| {
        const cmd = b.addSystemCommand(&.{ "hlc", "test" });
        cmd.addFileArg(b.path(ht.test_src));
        cmd.addFileInput(b.path(ht.core));
        test_step.dependOn(&cmd.step);
    }

    const toolchain_test_srcs = [_][]const u8{
        "vodka/src/tools/rc/main.zig",
        "vodka/src/tools/dump/main.zig",
        "vodka/src/tools/idl/main.zig",
        "vodka/src/tools/common.zig",
        "vodka/src/tools/unicode/main.zig",
        "vodka/src/tools/winapi/main.zig",
        "vodka/src/audio/main.zig",
        "vodka/src/audio/unixlib.zig",
        "vodka/src/server/dispatch.zig",
        "vodka/src/server/process.zig",
        "vodka/src/server/atom.zig",
        "vodka/src/server/pipe.zig",
        "vodka/src/server/iocp.zig",
        "vodka/src/server/mapping.zig",
        "vodka/src/server/job.zig",
        "vodka/src/server/token.zig",
        "vodka/src/server/winstation.zig",
        "vodka/src/server/file_lock.zig",
        "vodka/src/server/mailslot.zig",
        "vodka/src/wayland/clipboard.zig",
        "vodka/src/wayland/pointer_constraints.zig",
        "vodka/src/wayland/xkb.zig",
        "vodka/src/wayland/display_config.zig",
        "vodka/src/wayland/cursor.zig",
        "vodka/src/wayland/surface_pool.zig",
    };
    for (toolchain_test_srcs) |src| {
        const mod = b.createModule(.{
            .root_source_file = b.path(src),
            .target = host_target,
            .optimize = optimize,
            .link_libc = true,
        });
        if (std.mem.startsWith(u8, src, "vodka/src/server/")) {
            mod.addImport("server_core_h", server_core_h_mod);
        }
        if (std.mem.startsWith(u8, src, "vodka/src/wayland/")) {
            mod.addImport("xkb_core_h", xkb_core_h_mod);
            mod.addImport("wire_core_h", wire_core_h_mod);
            mod.addImport("display_config_core_h", display_config_core_h_mod);
        }
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
    }
}

fn needsDxbcCoreH(src: []const u8) bool {
    return std.mem.indexOf(u8, src, "dxbc_compiler") != null or
        std.mem.indexOf(u8, src, "d3dcompiler") != null or
        std.mem.endsWith(u8, src, "/d3d10.zig") or
        std.mem.endsWith(u8, src, "/d3d10_1.zig") or
        std.mem.endsWith(u8, src, "/d3d12.zig");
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

fn addVodkaLoader(
    b: *std.Build,
    name: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/loader/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .pic = true,
        .strip = (optimize != .debug),
    });
    mod.linkSystemLibrary("pthread", .{});
    const exe = b.addExecutable(.{
        .name = name,
        .root_module = mod,
    });
    exe.pie = true;
    exe.rdynamic = true;
    return exe;
}

fn addVodkaLoader64(
    b: *std.Build,
    name: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/loader/loader64.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .pic = true,
        .strip = (optimize != .debug),
    });
    mod.linkSystemLibrary("pthread", .{});
    const exe = b.addExecutable(.{
        .name = name,
        .root_module = mod,
    });
    exe.pie = true;
    exe.rdynamic = true;
    return exe;
}

fn addVodkaPreloader(
    b: *std.Build,
    name: []const u8,
    arch: std.Target.Cpu.Arch,
    x86_64_cpu_model: std.Target.Query.CpuModel,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    const freestanding_target = b.resolveTargetQuery(.{
        .cpu_arch = arch,
        .cpu_model = if (arch == .x86_64) x86_64_cpu_model else .determined_by_arch_os,
        .os_tag = .linux,
        .abi = .none,
    });
    const is_32bit_fixed = (arch == .x86 or arch == .arm);
    const mod = b.createModule(.{
        .root_source_file = b.path("vodka/src/preloader/main.zig"),
        .target = freestanding_target,
        .optimize = if (optimize == .debug) .small else optimize,
        .link_libc = false,
        .pic = !is_32bit_fixed,
        .stack_protector = false,
        .stack_check = false,
        .red_zone = false,
        .omit_frame_pointer = false,
        .strip = (optimize != .debug),
    });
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
    return exe;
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
        cmd.addArg("--pic");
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

fn resolveHRuntimeObj(b: *std.Build) []const u8 {
    if (b.graph.environ_map.get("H_HOME")) |h_home| {
        if (h_home.len > 0) return b.fmt("{s}/libhl_runtime_h.o", .{h_home});
    }
    if (b.graph.environ_map.get("HOME")) |home| {
        return b.fmt("{s}/.local/share/h/libhl_runtime_h.o", .{home});
    }
    return "/usr/local/share/h/libhl_runtime_h.o";
}

fn addHExecutable(
    b: *std.Build,
    name: []const u8,
    entry_src: []const u8,
    core_src: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    const h_rt_obj = resolveHRuntimeObj(b);
    const cmd = b.addSystemCommand(&.{ "hlc", "-c", "-O2" });
    if (target.result.cpu.arch == .x86_64) {
        cmd.addArgs(&.{ "--cpu", "x86-64-v2" });
    }
    cmd.addFileArg(b.path(entry_src));
    cmd.addFileInput(b.path(core_src));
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
    mod.linkSystemLibrary("dl", .{});

    return b.addExecutable(.{
        .name = name,
        .root_module = mod,
    });
}
