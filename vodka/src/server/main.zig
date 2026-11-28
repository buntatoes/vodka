// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// vodkaserver — Native Zig NT kernel daemon.
// Implements standard daemon CLI (-d, -f, -h, -k, -p, -v, -w), prefix & server
// directory validation, fcntl lock-file ownership & signaling, daemonization with
// parent/child sync pipe, AF_UNIX master socket, epoll event loop, /dev/ntsync probe,
// NT object/handle/registry engines, and 64-byte binary RPC framing.

const std = @import("std");
pub const ntstatus = @import("ntstatus.zig");
pub const object = @import("object.zig");
pub const handle = @import("handle.zig");
pub const event_loop = @import("event_loop.zig");
pub const sync = @import("sync.zig");
pub const registry = @import("registry.zig");
pub const wire = @import("wire.zig");
pub const dispatch = @import("dispatch.zig");
pub const process = @import("process.zig");
pub const atom = @import("atom.zig");
pub const pipe_mod = @import("pipe.zig");
pub const iocp = @import("iocp.zig");
pub const mapping = @import("mapping.zig");
pub const job = @import("job.zig");
pub const token = @import("token.zig");
pub const winstation = @import("winstation.zig");
pub const file_lock = @import("file_lock.zig");
pub const mailslot = @import("mailslot.zig");

const VERSION_STRING = "vodka-0.1";

const O_RDONLY: c_int = 0;
const O_WRONLY: c_int = 1;
const O_RDWR: c_int = 2;
const O_CREAT: c_int = 0o100;
const O_TRUNC: c_int = 0o1000;
const O_NONBLOCK: c_int = 0o4000;
const O_CLOEXEC: c_int = 0o2000000;

const EEXIST: c_int = 17;
const ENOENT: c_int = 2;
const EAGAIN: c_int = 11;
const EACCES: c_int = 13;
const ENOLCK: c_int = 37;
const EADDRINUSE: c_int = 98;
const EINTR: c_int = 4;

const AF_UNIX: c_int = 1;
const SOCK_STREAM: c_int = 1;
const SOCK_NONBLOCK: c_int = 0o4000;
const SOCK_CLOEXEC: c_int = 0o2000000;

const F_GETLK: c_int = 5;
const F_SETLK: c_int = 6;
const F_SETLKW: c_int = 7;
const F_WRLCK: i16 = 1;
const SEEK_SET: i16 = 0;

const S_IFMT: u32 = 0o170000;
const S_IFDIR: u32 = 0o040000;
const S_IFREG: u32 = 0o100000;

const RLIMIT_NOFILE: c_int = 7;

const SIGHUP: c_int = 1;
const SIGINT: c_int = 2;
const SIGQUIT: c_int = 3;
const SIGKILL: c_int = 9;
const SIGPIPE: c_int = 13;
const SIGTERM: c_int = 15;
const SIGCONT: c_int = 18;

const Flock = extern struct {
    l_type: i16,
    l_whence: i16,
    l_start: i64,
    l_len: i64,
    l_pid: c_int,
};

const RLimit = extern struct {
    rlim_cur: u64,
    rlim_max: u64,
};

const SockAddrUn = extern struct {
    sun_family: u16,
    sun_path: [108]u8,
};

const StatxTimestamp = extern struct {
    tv_sec: i64,
    tv_nsec: u32,
    __reserved: i32,
};

const Statx = extern struct {
    stx_mask: u32,
    stx_blksize: u32,
    stx_attributes: u64,
    stx_nlink: u32,
    stx_uid: u32,
    stx_gid: u32,
    stx_mode: u16,
    __spare0: [1]u16,
    stx_ino: u64,
    stx_size: u64,
    stx_blocks: u64,
    stx_attributes_mask: u64,
    stx_atime: StatxTimestamp,
    stx_btime: StatxTimestamp,
    stx_ctime: StatxTimestamp,
    stx_mtime: StatxTimestamp,
    stx_rdev_major: u32,
    stx_rdev_minor: u32,
    stx_dev_major: u32,
    stx_dev_minor: u32,
    stx_mnt_id: u64,
    stx_dio_mem_align: u32,
    stx_dio_offset_align: u32,
    __spare3: [12]u64,
};

const AT_FDCWD: c_int = -100;
const AT_SYMLINK_NOFOLLOW: c_int = 0x100;
const AT_EMPTY_PATH: c_int = 0x1000;
const STATX_BASIC_STATS: u32 = 0x07ff;

const SigHandler = *const fn (c_int) callconv(.c) void;

extern "c" fn __errno_location() *c_int;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern "c" fn getuid() u32;
extern "c" fn getpid() c_int;
extern "c" fn chdir(path: [*:0]const u8) c_int;
extern "c" fn mkdir(path: [*:0]const u8, mode: u32) c_int;
extern "c" fn chmod(path: [*:0]const u8, mode: u32) c_int;
extern "c" fn unlink(path: [*:0]const u8) c_int;
extern "c" fn open(path: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn dup(oldfd: c_int) c_int;
extern "c" fn dup2(oldfd: c_int, newfd: c_int) c_int;
extern "c" fn pipe(fds: *[2]c_int) c_int;
extern "c" fn fork() c_int;
extern "c" fn setsid() c_int;
extern "c" fn waitpid(pid: c_int, status: *c_int, options: c_int) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn fcntl(fd: c_int, cmd: c_int, ...) c_int;
extern "c" fn kill(pid: c_int, sig: c_int) c_int;
extern "c" fn usleep(usec: u32) c_int;
extern "c" fn socket(domain: c_int, sock_type: c_int, protocol: c_int) c_int;
extern "c" fn bind(sockfd: c_int, addr: *const SockAddrUn, addrlen: u32) c_int;
extern "c" fn connect(sockfd: c_int, addr: *const SockAddrUn, addrlen: u32) c_int;
extern "c" fn listen(sockfd: c_int, backlog: c_int) c_int;
extern "c" fn accept4(sockfd: c_int, addr: ?*anyopaque, addrlen: ?*u32, flags: c_int) c_int;
extern "c" fn getrlimit(resource: c_int, rlim: *RLimit) c_int;
extern "c" fn setrlimit(resource: c_int, rlim: *const RLimit) c_int;
extern "c" fn signal(signum: c_int, handler: usize) usize;
extern "c" fn _exit(status: c_int) noreturn;
extern "c" fn statx(dirfd: c_int, pathname: [*:0]const u8, flags: c_int, mask: u32, buf: *Statx) c_int;

const SIG_IGN: usize = 1;

var g_shutdown_requested = std.atomic.Value(bool).init(false);

fn handleTerminationSignal(_: c_int) callconv(.c) void {
    g_shutdown_requested.store(true, .release);
}

pub const CliAction = enum {
    run,
    help,
    version,
    wait_lock,
    kill_owner,
    ping,
};

pub const ServerConfig = struct {
    action: CliAction = .run,
    debug_level: i32 = 0,
    foreground: bool = false,
    kill_signal: c_int = -1,
    persistent_timeout_ticks: i64 = 3 * ntstatus.TICKS_PER_SEC,
};

fn parseOptionalInt(s: ?[]const u8) ?i32 {
    const slice = s orelse return null;
    if (slice.len == 0) return null;
    return std.fmt.parseInt(i32, slice, 10) catch null;
}

pub fn parseCli(args: []const []const u8) !ServerConfig {
    var cfg = ServerConfig{};
    for (args) |arg| {
        if (std.mem.eql(u8, arg, "--")) break;
        if (arg.len < 2 or arg[0] != '-') continue;

        if (std.mem.startsWith(u8, arg, "--")) {
            const eq = std.mem.indexOfScalar(u8, arg, '=');
            const name = if (eq) |idx| arg[2..idx] else arg[2..];
            const val = if (eq) |idx| arg[idx + 1 ..] else null;

            if (std.mem.eql(u8, name, "debug")) {
                if (parseOptionalInt(val)) |n| cfg.debug_level = n else cfg.debug_level += 1;
            } else if (std.mem.eql(u8, name, "foreground")) {
                cfg.foreground = true;
            } else if (std.mem.eql(u8, name, "help")) {
                cfg.action = .help;
                return cfg;
            } else if (std.mem.eql(u8, name, "kill")) {
                cfg.action = .kill_owner;
                if (parseOptionalInt(val)) |sig| cfg.kill_signal = sig;
                return cfg;
            } else if (std.mem.eql(u8, name, "persistent")) {
                if (parseOptionalInt(val)) |secs| {
                    cfg.persistent_timeout_ticks = @as(i64, secs) * ntstatus.TICKS_PER_SEC;
                } else {
                    cfg.persistent_timeout_ticks = ntstatus.TIMEOUT_INFINITE;
                }
            } else if (std.mem.eql(u8, name, "version")) {
                cfg.action = .version;
                return cfg;
            } else if (std.mem.eql(u8, name, "wait")) {
                cfg.action = .wait_lock;
                return cfg;
            } else if (std.mem.eql(u8, name, "ping")) {
                cfg.action = .ping;
                return cfg;
            } else {
                return error.UnknownOption;
            }
            continue;
        }

        // Short options
        var j: usize = 1;
        while (j < arg.len) : (j += 1) {
            switch (arg[j]) {
                'd' => {
                    const rest = if (j + 1 < arg.len) arg[j + 1 ..] else null;
                    if (parseOptionalInt(rest)) |n| {
                        cfg.debug_level = n;
                        break;
                    } else {
                        cfg.debug_level += 1;
                    }
                },
                'f' => cfg.foreground = true,
                'h' => {
                    cfg.action = .help;
                    return cfg;
                },
                'k' => {
                    cfg.action = .kill_owner;
                    const rest = if (j + 1 < arg.len) arg[j + 1 ..] else null;
                    if (parseOptionalInt(rest)) |sig| cfg.kill_signal = sig;
                    return cfg;
                },
                'p' => {
                    const rest = if (j + 1 < arg.len) arg[j + 1 ..] else null;
                    if (parseOptionalInt(rest)) |secs| {
                        cfg.persistent_timeout_ticks = @as(i64, secs) * ntstatus.TICKS_PER_SEC;
                        break;
                    } else {
                        cfg.persistent_timeout_ticks = ntstatus.TIMEOUT_INFINITE;
                    }
                },
                'v' => {
                    cfg.action = .version;
                    return cfg;
                },
                'w' => {
                    cfg.action = .wait_lock;
                    return cfg;
                },
                else => return error.UnknownOption,
            }
        }
    }
    return cfg;
}

fn writeFd(fd: c_int, s: []const u8) void {
    _ = write(fd, s.ptr, s.len);
}

fn makeDev(major: u32, minor: u32) u64 {
    return (@as(u64, major & 0xfffff000) << 32) |
        (@as(u64, major & 0x00000fff) << 8) |
        (@as(u64, minor & 0xffffff00) << 12) |
        @as(u64, minor & 0x000000ff);
}

fn ensurePrivateDir(path_z: [*:0]const u8, st_out: *Statx) !void {
    if (statx(AT_FDCWD, path_z, AT_SYMLINK_NOFOLLOW, STATX_BASIC_STATS, st_out) != 0) {
        if (__errno_location().* != ENOENT) return error.StatFailed;
        if (mkdir(path_z, 0o700) != 0 and __errno_location().* != EEXIST) return error.MkdirFailed;
        if (statx(AT_FDCWD, path_z, AT_SYMLINK_NOFOLLOW, STATX_BASIC_STATS, st_out) != 0) return error.StatFailed;
    }
    if ((st_out.stx_mode & S_IFMT) != S_IFDIR) return error.NotADirectory;
    if (st_out.stx_uid != getuid()) return error.NotOwnedByUser;
    if ((st_out.stx_mode & 0o077) != 0) return error.InsecurePermissions;
}

fn resolvePrefixDir(allocator: std.mem.Allocator) ![:0]u8 {
    if (getenv("VODKAPREFIX")) |pfx_c| {
        var slice: []const u8 = std.mem.span(pfx_c);
        while (slice.len > 1 and slice[slice.len - 1] == '/') slice = slice[0 .. slice.len - 1];
        if (slice.len == 0 or slice[0] != '/') return error.InvalidPrefix;
        return try allocator.dupeSentinel(u8, slice, 0);
    }
    const home_c = getenv("HOME") orelse return error.NoHomeDir;
    var home: []const u8 = std.mem.span(home_c);
    while (home.len > 1 and home[home.len - 1] == '/') home = home[0 .. home.len - 1];
    if (home.len == 0 or home[0] != '/') return error.InvalidHomeDir;
    return try std.fmt.allocPrintSentinel(allocator, "{s}/.vodka", .{home}, 0);
}

const ServerPaths = struct {
    server_dir: [:0]u8,
    config_dir_fd: c_int,
    server_dir_fd: c_int,

    fn deinit(self: *ServerPaths, allocator: std.mem.Allocator) void {
        if (self.config_dir_fd >= 0) _ = close(self.config_dir_fd);
        if (self.server_dir_fd >= 0) _ = close(self.server_dir_fd);
        allocator.free(self.server_dir);
    }
};

fn enterServerDir(allocator: std.mem.Allocator, force: bool) !?ServerPaths {
    const config_dir = try resolvePrefixDir(allocator);
    defer allocator.free(config_dir);

    if (chdir(config_dir.ptr) != 0) {
        if (__errno_location().* == ENOENT and !force) return null;
        return error.PrefixChdirFailed;
    }

    const cfg_fd = open(".", O_RDONLY | O_CLOEXEC);
    if (cfg_fd < 0) return error.OpenPrefixFailed;
    errdefer _ = close(cfg_fd);

    var cfg_st: Statx = std.mem.zeroes(Statx);
    if (statx(cfg_fd, "", AT_EMPTY_PATH, STATX_BASIC_STATS, &cfg_st) != 0) return error.StatFailed;
    if (cfg_st.stx_uid != getuid()) return error.NotOwnedByUser;

    const base_dir = try std.fmt.allocPrintSentinel(allocator, "/tmp/.vodka-{d}", .{getuid()}, 0);
    defer allocator.free(base_dir);
    var base_st: Statx = std.mem.zeroes(Statx);
    try ensurePrivateDir(base_dir.ptr, &base_st);

    const dev_id = makeDev(cfg_st.stx_dev_major, cfg_st.stx_dev_minor);
    const server_dir = try std.fmt.allocPrintSentinel(
        allocator,
        "{s}/server-{x}-{x}",
        .{ base_dir, dev_id, cfg_st.stx_ino },
        0,
    );
    errdefer allocator.free(server_dir);

    var srv_st: Statx = std.mem.zeroes(Statx);
    try ensurePrivateDir(server_dir.ptr, &srv_st);

    if (chdir(server_dir.ptr) != 0) return error.ServerChdirFailed;
    const srv_fd = open(".", O_RDONLY | O_CLOEXEC);
    if (srv_fd < 0) return error.OpenServerDirFailed;

    return .{
        .server_dir = server_dir,
        .config_dir_fd = cfg_fd,
        .server_dir_fd = srv_fd,
    };
}

fn openLockFile() !c_int {
    var st: Statx = std.mem.zeroes(Statx);
    if (statx(AT_FDCWD, "lock", AT_SYMLINK_NOFOLLOW, STATX_BASIC_STATS, &st) == 0) {
        if ((st.stx_mode & S_IFMT) != S_IFREG) return error.LockNotRegularFile;
    } else if (__errno_location().* != ENOENT) {
        return error.StatFailed;
    }
    const fd = open("lock", O_CREAT | O_TRUNC | O_WRONLY | O_CLOEXEC, @as(u32, 0o600));
    if (fd < 0) return error.LockOpenFailed;
    return fd;
}

fn waitForLock(allocator: std.mem.Allocator) !void {
    var paths = (try enterServerDir(allocator, false)) orelse return;
    defer paths.deinit(allocator);

    const fd = try openLockFile();
    defer _ = close(fd);

    var fl = Flock{
        .l_type = F_WRLCK,
        .l_whence = SEEK_SET,
        .l_start = 0,
        .l_len = 1,
        .l_pid = 0,
    };
    _ = fcntl(fd, F_SETLKW, &fl);
}

fn killLockOwner(allocator: std.mem.Allocator, sig: c_int) !bool {
    var paths = (try enterServerDir(allocator, false)) orelse return false;
    defer paths.deinit(allocator);

    const fd = try openLockFile();
    defer _ = close(fd);

    var owner_pid: c_int = 0;
    var killed = false;
    var i: u32 = 1;
    while (i <= 20) : (i += 1) {
        var fl = Flock{
            .l_type = F_WRLCK,
            .l_whence = SEEK_SET,
            .l_start = 0,
            .l_len = 1,
            .l_pid = 0,
        };
        if (fcntl(fd, F_GETLK, &fl) != 0) return killed;
        if (fl.l_type != F_WRLCK) return killed;

        if (owner_pid == 0) {
            if (fl.l_pid <= 0) return false;
            owner_pid = fl.l_pid;
            if (sig == -1) {
                if (kill(owner_pid, SIGINT) != 0) return false;
                _ = kill(owner_pid, SIGCONT);
                killed = true;
            } else {
                return kill(owner_pid, sig) == 0;
            }
        } else if (fl.l_pid != owner_pid) {
            return killed;
        }
        _ = usleep(50_000 * i);
    }
    if (owner_pid > 0) _ = kill(owner_pid, SIGKILL);
    return killed;
}

const MasterBinding = struct {
    lock_fd: c_int,
    sock_fd: c_int,

    fn deinit(self: *MasterBinding) void {
        if (self.sock_fd >= 0) {
            _ = close(self.sock_fd);
            self.sock_fd = -1;
        }
        _ = unlink("socket");
        if (self.lock_fd >= 0) {
            _ = close(self.lock_fd);
            self.lock_fd = -1;
        }
    }
};

fn acquireLockAndBind() !MasterBinding {
    const lock_fd = try openLockFile();
    errdefer _ = close(lock_fd);

    var fl = Flock{
        .l_type = F_WRLCK,
        .l_whence = SEEK_SET,
        .l_start = 0,
        .l_len = 1,
        .l_pid = 0,
    };
    var kept_lock_fd = lock_fd;
    if (fcntl(lock_fd, F_SETLK, &fl) == 0) {
        _ = unlink("socket");
    } else {
        const err = __errno_location().*;
        if (err == EAGAIN or err == EACCES) {
            return error.AlreadyRunning;
        }
        if (err != ENOLCK) return error.LockFailed;
        _ = close(lock_fd);
        kept_lock_fd = -1;
    }

    const sock_fd = socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (sock_fd < 0) return error.SocketFailed;
    errdefer _ = close(sock_fd);

    var addr = SockAddrUn{
        .sun_family = AF_UNIX,
        .sun_path = @splat(0),
    };
    const sock_name = "socket";
    @memcpy(addr.sun_path[0..sock_name.len], sock_name);
    const addr_len: u32 = @intCast(@offsetOf(SockAddrUn, "sun_path") + sock_name.len + 1);

    if (bind(sock_fd, &addr, addr_len) != 0) {
        if (__errno_location().* == EADDRINUSE or __errno_location().* == EEXIST) {
            return error.AlreadyRunning;
        }
        return error.BindFailed;
    }
    _ = chmod("socket", 0o600);
    if (listen(sock_fd, 64) != 0) return error.ListenFailed;

    return .{
        .lock_fd = kept_lock_fd,
        .sock_fd = sock_fd,
    };
}

fn raiseNofileLimit() void {
    var rl: RLimit = .{ .rlim_cur = 0, .rlim_max = 0 };
    if (getrlimit(RLIMIT_NOFILE, &rl) == 0) {
        rl.rlim_cur = rl.rlim_max;
        _ = setrlimit(RLIMIT_NOFILE, &rl);
    }
}

fn runDaemon(allocator: std.mem.Allocator, cfg: ServerConfig) !u8 {
    _ = signal(SIGPIPE, SIG_IGN);
    const sig_ptr = @intFromPtr(&handleTerminationSignal);
    _ = signal(SIGHUP, sig_ptr);
    _ = signal(SIGINT, sig_ptr);
    _ = signal(SIGQUIT, sig_ptr);
    _ = signal(SIGTERM, sig_ptr);
    raiseNofileLimit();

    var paths = (try enterServerDir(allocator, true)) orelse return 1;
    defer paths.deinit(allocator);

    var binding: MasterBinding = undefined;

    if (!cfg.foreground) {
        var sync_pipe: [2]c_int = .{ -1, -1 };
        if (pipe(&sync_pipe) != 0) return 1;

        const pid = fork();
        if (pid < 0) return 1;
        if (pid > 0) {
            _ = close(sync_pipe[1]);
            var byte: [1]u8 = undefined;
            if (read(sync_pipe[0], &byte, 1) == 1) {
                _ = close(sync_pipe[0]);
                return 0;
            }
            _ = close(sync_pipe[0]);
            var status: c_int = 0;
            _ = waitpid(pid, &status, 0);
            if ((status & 0x7f) == 0) return @intCast((status >> 8) & 0xff);
            return 1;
        }

        // Daemon child
        _ = setsid();
        _ = close(sync_pipe[0]);

        binding = acquireLockAndBind() catch |err| {
            _ = close(sync_pipe[1]);
            if (err == error.AlreadyRunning) _exit(2);
            _exit(1);
        };

        const devnull = open("/dev/null", O_RDWR);
        if (devnull >= 0) {
            _ = dup2(devnull, 0);
            _ = dup2(devnull, 1);
            if (devnull > 2) _ = close(devnull);
        }

        const ok = [1]u8{0};
        _ = write(sync_pipe[1], &ok, 1);
        _ = close(sync_pipe[1]);
    } else {
        binding = acquireLockAndBind() catch |err| {
            if (err == error.AlreadyRunning) return 2;
            return err;
        };
    }
    defer binding.deinit();

    var ntsync_dev = sync.NtsyncDevice.tryOpen();
    defer ntsync_dev.deinit();

    var kernel = try dispatch.ServerKernel.init(allocator);
    defer kernel.deinit();

    var loop = try event_loop.EventLoop.init(allocator);
    defer loop.deinit();

    const MASTER_TAG: u64 = 1;
    const CLIENT_TAG_BASE: u64 = 0x10000;
    try loop.addFd(binding.sock_fd, event_loop.EPOLLIN, MASTER_TAG);

    if (cfg.debug_level > 0) {
        const msg = try std.fmt.allocPrint(
            allocator,
            "vodkaserver: started (pid={d}, ntsync={s})\n",
            .{ getpid(), if (ntsync_dev.isAvailable()) "enabled" else "unavailable" },
        );
        defer allocator.free(msg);
        writeFd(2, msg);
    }

    const IdleState = struct {
        loop_ptr: *event_loop.EventLoop,
        fn onTimeout(ctx: ?*anyopaque) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.loop_ptr.running = false;
        }
    };
    var idle_state = IdleState{ .loop_ptr = &loop };
    var idle_timer: ?event_loop.TimerId = null;

    if (cfg.persistent_timeout_ticks != ntstatus.TIMEOUT_INFINITE) {
        const deadline = ntstatus.monotonicTicks() +| cfg.persistent_timeout_ticks;
        idle_timer = try loop.addTimer(deadline, IdleState.onTimeout, &idle_state);
    }

    var client_fds: std.ArrayList(c_int) = .empty;
    defer {
        for (client_fds.items) |cfd| _ = close(cfd);
        client_fds.deinit(allocator);
    }
    var req_vararg_buf: std.ArrayList(u8) = .empty;
    defer req_vararg_buf.deinit(allocator);
    var rep_vararg_buf: std.ArrayList(u8) = .empty;
    defer rep_vararg_buf.deinit(allocator);

    var events: [32]event_loop.EpollEvent = undefined;
    while (loop.running and !g_shutdown_requested.load(.acquire)) {
        const n = loop.pollOnce(&events) catch |err| {
            if (err == error.EpollWaitFailed and __errno_location().* == EINTR) continue;
            return err;
        };
        for (events[0..n]) |ev| {
            if (ev.data == MASTER_TAG) {
                while (true) {
                    const client_fd = accept4(binding.sock_fd, null, null, SOCK_NONBLOCK | SOCK_CLOEXEC);
                    if (client_fd < 0) break;
                    try client_fds.append(allocator, client_fd);
                    try loop.addFd(client_fd, event_loop.EPOLLIN, CLIENT_TAG_BASE + @as(u64, @intCast(client_fd)));
                    if (idle_timer) |tid| {
                        _ = loop.cancelTimer(tid);
                        if (cfg.persistent_timeout_ticks != ntstatus.TIMEOUT_INFINITE) {
                            idle_timer = try loop.addTimer(
                                ntstatus.monotonicTicks() +| cfg.persistent_timeout_ticks,
                                IdleState.onTimeout,
                                &idle_state,
                            );
                        }
                    }
                }
            } else if (ev.data >= CLIENT_TAG_BASE) {
                const cfd: c_int = @intCast(ev.data - CLIENT_TAG_BASE);
                var req_pkt = wire.GenericRequest{ .raw = @splat(0) };
                const got = read(cfd, &req_pkt.raw, wire.MAX_REQUEST_SIZE);
                if (got != wire.MAX_REQUEST_SIZE) {
                    loop.delFd(cfd);
                    _ = close(cfd);
                    for (client_fds.items, 0..) |item, idx| {
                        if (item == cfd) {
                            _ = client_fds.swapRemove(idx);
                            break;
                        }
                    }
                    continue;
                }

                req_vararg_buf.clearRetainingCapacity();
                const var_len = req_pkt.header.request_size;
                if (var_len > 0 and var_len <= 64 * 1024) {
                    try req_vararg_buf.resize(allocator, var_len);
                    var rpos: usize = 0;
                    while (rpos < var_len) {
                        const rn = read(cfd, req_vararg_buf.items[rpos..].ptr, var_len - rpos);
                        if (rn <= 0) break;
                        rpos += @intCast(rn);
                    }
                }

                const rep_pkt = kernel.dispatch(&req_pkt, req_vararg_buf.items, &rep_vararg_buf);
                _ = write(cfd, &rep_pkt.raw, wire.MAX_REQUEST_SIZE);
                if (rep_vararg_buf.items.len > 0) {
                    _ = write(cfd, rep_vararg_buf.items.ptr, rep_vararg_buf.items.len);
                }
            }
        }
    }

    return 0;
}

fn pingRunningServer(allocator: std.mem.Allocator) !u8 {
    var paths = (try enterServerDir(allocator, false)) orelse return 1;
    defer paths.deinit(allocator);

    const fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return 1;
    defer _ = close(fd);

    var addr = SockAddrUn{
        .sun_family = AF_UNIX,
        .sun_path = @splat(0),
    };
    const sock_name = "socket";
    @memcpy(addr.sun_path[0..sock_name.len], sock_name);
    const addr_len: u32 = @intCast(@offsetOf(SockAddrUn, "sun_path") + sock_name.len + 1);
    if (connect(fd, &addr, addr_len) != 0) return 1;

    // 1. Send binary RPC ping
    var req = wire.GenericRequest{ .raw = @splat(0) };
    req.header.req = @intFromEnum(dispatch.RpcOpcode.ping);
    if (write(fd, &req.raw, wire.MAX_REQUEST_SIZE) != wire.MAX_REQUEST_SIZE) return 1;

    var rep = wire.GenericReply{ .raw = @splat(0) };
    if (read(fd, &rep.raw, wire.MAX_REQUEST_SIZE) != wire.MAX_REQUEST_SIZE) return 1;
    if (rep.header.@"error" != ntstatus.STATUS_SUCCESS) return 1;

    const magic = std.mem.readInt(u32, rep.raw[8..12], .little);
    const served = std.mem.readInt(u64, rep.raw[16..24], .little);
    if (magic != 0x564F444B) return 1;

    // 2. Round-trip a live Registry set + get over the same Unix socket
    const set_payload = "Machine\\Software\\Vodka\x00Status\x00LiveRpcOk";
    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(dispatch.RpcOpcode.reg_set_value);
    req.header.request_size = set_payload.len;
    _ = write(fd, &req.raw, wire.MAX_REQUEST_SIZE);
    _ = write(fd, set_payload.ptr, set_payload.len);
    if (read(fd, &rep.raw, wire.MAX_REQUEST_SIZE) != wire.MAX_REQUEST_SIZE) return 1;
    if (rep.header.@"error" != ntstatus.STATUS_SUCCESS) return 1;

    const get_payload = "Machine\\Software\\Vodka\x00Status";
    req = .{ .raw = @splat(0) };
    req.header.req = @intFromEnum(dispatch.RpcOpcode.reg_get_value);
    req.header.request_size = get_payload.len;
    req.header.reply_size = 64;
    _ = write(fd, &req.raw, wire.MAX_REQUEST_SIZE);
    _ = write(fd, get_payload.ptr, get_payload.len);
    if (read(fd, &rep.raw, wire.MAX_REQUEST_SIZE) != wire.MAX_REQUEST_SIZE) return 1;
    if (rep.header.@"error" != ntstatus.STATUS_SUCCESS or rep.header.reply_size == 0) return 1;

    var val_buf: [64]u8 = @splat(0);
    const vn = read(fd, &val_buf, rep.header.reply_size);
    if (vn <= 0) return 1;

    const out = try std.fmt.allocPrint(
        allocator,
        "vodkaserver: RPC_PING_OK (magic=VODK, served={d}, reg={s})\n",
        .{ served, val_buf[0..@intCast(vn)] },
    );
    defer allocator.free(out);
    writeFd(1, out);
    return 0;
}

fn printUsage(fd: c_int, prog: []const u8) void {
    writeFd(fd, "Usage: ");
    writeFd(fd, prog);
    writeFd(fd, " [options]\n\nOptions:\n");
    writeFd(fd, "   -d[n], --debug[=n]       set debug level to n or +1 if n not specified\n");
    writeFd(fd, "   -f,    --foreground      remain in the foreground for debugging\n");
    writeFd(fd, "   -h,    --help            display this help message\n");
    writeFd(fd, "   -k[n], --kill[=n]        kill the current vodkaserver, optionally with signal n\n");
    writeFd(fd, "   -p[n], --persistent[=n]  make server persistent, optionally for n seconds\n");
    writeFd(fd, "   -v,    --version         display version information and exit\n");
    writeFd(fd, "   -w,    --wait            wait until the current vodkaserver terminates\n\n");
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const raw_args = init.minimal.args.vector;
    const prog = if (raw_args.len > 0) std.mem.span(raw_args[0]) else "vodkaserver";

    var slices: std.ArrayList([]const u8) = .empty;
    defer slices.deinit(allocator);
    if (raw_args.len > 1) {
        for (raw_args[1..]) |a| try slices.append(allocator, std.mem.span(a));
    }

    const cfg = parseCli(slices.items) catch {
        printUsage(2, prog);
        return 1;
    };

    switch (cfg.action) {
        .help => {
            printUsage(1, prog);
            return 0;
        },
        .version => {
            writeFd(2, VERSION_STRING ++ "\n");
            return 0;
        },
        .wait_lock => {
            waitForLock(allocator) catch return 1;
            return 0;
        },
        .kill_owner => {
            const ok = killLockOwner(allocator, cfg.kill_signal) catch return 1;
            return if (ok) 0 else 1;
        },
        .ping => {
            return pingRunningServer(allocator) catch 1;
        },
        .run => {
            return runDaemon(allocator, cfg) catch 1;
        },
    }
}

test "parseCli handles all vodkaserver CLI flags" {
    {
        const cfg = try parseCli(&.{ "-f", "-d2", "-p10" });
        try std.testing.expectEqual(CliAction.run, cfg.action);
        try std.testing.expect(cfg.foreground);
        try std.testing.expectEqual(@as(i32, 2), cfg.debug_level);
        try std.testing.expectEqual(@as(i64, 10 * ntstatus.TICKS_PER_SEC), cfg.persistent_timeout_ticks);
    }
    {
        const cfg = try parseCli(&.{"--persistent"});
        try std.testing.expectEqual(ntstatus.TIMEOUT_INFINITE, cfg.persistent_timeout_ticks);
    }
    {
        const cfg = try parseCli(&.{"--kill=15"});
        try std.testing.expectEqual(CliAction.kill_owner, cfg.action);
        try std.testing.expectEqual(@as(c_int, 15), cfg.kill_signal);
    }
    {
        const cfg = try parseCli(&.{"-w"});
        try std.testing.expectEqual(CliAction.wait_lock, cfg.action);
    }
    try std.testing.expectError(error.UnknownOption, parseCli(&.{"--invalid-flag"}));
}

test "import all Wave 2 vodkaserver subsystem unit tests" {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(ntstatus);
    std.testing.refAllDecls(object);
    std.testing.refAllDecls(handle);
    std.testing.refAllDecls(event_loop);
    std.testing.refAllDecls(sync);
    std.testing.refAllDecls(registry);
    std.testing.refAllDecls(wire);
    std.testing.refAllDecls(dispatch);
    std.testing.refAllDecls(process);
    std.testing.refAllDecls(atom);
    std.testing.refAllDecls(pipe_mod);
    std.testing.refAllDecls(iocp);
    std.testing.refAllDecls(mapping);
    std.testing.refAllDecls(job);
    std.testing.refAllDecls(token);
    std.testing.refAllDecls(winstation);
    std.testing.refAllDecls(file_lock);
    std.testing.refAllDecls(mailslot);
}
