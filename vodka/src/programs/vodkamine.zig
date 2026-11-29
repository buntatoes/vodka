// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka native Windows PE64 vodkamine.exe — From-scratch Minesweeper Game Engine.
// Mind the razor blades in the cap — and the mines under the tiles.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const MAX_CELLS = 30 * 16;

const Cell = struct {
    has_mine: bool = false,
    revealed: bool = false,
    flagged: bool = false,
    neighbors: u8 = 0,
};

const Board = struct {
    width: usize,
    height: usize,
    mine_count: usize,
    revealed_count: usize = 0,
    cells: [MAX_CELLS]Cell = @splat(.{}),

    fn idx(self: *const Board, x: usize, y: usize) usize {
        return y * self.width + x;
    }

    fn placeMines(self: *Board, seed_in: u64, safe_x: usize, safe_y: usize) void {
        var state: u64 = if (seed_in == 0) 0x9E3779B97F4A7C15 else seed_in;
        const total = self.width * self.height;
        const max_mines = @min(self.mine_count, if (total > 1) total - 1 else 0);
        var placed: usize = 0;

        while (placed < max_mines) {
            state = state *% 6364136223846793005 +% 1442695040888963407;
            const pos: usize = @intCast((state >> 16) % total);
            const px = pos % self.width;
            const py = pos / self.width;
            if (px == safe_x and py == safe_y) continue;
            if (self.cells[pos].has_mine) continue;
            self.cells[pos].has_mine = true;
            placed += 1;
        }
        self.mine_count = placed;
        self.computeNeighbors();
    }

    fn computeNeighbors(self: *Board) void {
        var y: usize = 0;
        while (y < self.height) : (y += 1) {
            var x: usize = 0;
            while (x < self.width) : (x += 1) {
                var count: u8 = 0;
                var dy: i32 = -1;
                while (dy <= 1) : (dy += 1) {
                    var dx: i32 = -1;
                    while (dx <= 1) : (dx += 1) {
                        if (dx == 0 and dy == 0) continue;
                        const nx_i: i32 = @as(i32, @intCast(x)) + dx;
                        const ny_i: i32 = @as(i32, @intCast(y)) + dy;
                        if (nx_i < 0 or ny_i < 0) continue;
                        const nx: usize = @intCast(nx_i);
                        const ny: usize = @intCast(ny_i);
                        if (nx >= self.width or ny >= self.height) continue;
                        if (self.cells[self.idx(nx, ny)].has_mine) count += 1;
                    }
                }
                self.cells[self.idx(x, y)].neighbors = count;
            }
        }
    }

    fn revealFlood(self: *Board, start_x: usize, start_y: usize) bool {
        var queue: [MAX_CELLS]u16 = undefined;
        var head: usize = 0;
        var tail: usize = 0;

        const start_i = self.idx(start_x, start_y);
        if (self.cells[start_i].has_mine) {
            self.cells[start_i].revealed = true;
            return false;
        }
        if (self.cells[start_i].revealed) return true;

        self.cells[start_i].revealed = true;
        self.revealed_count += 1;
        queue[tail] = @intCast(start_i);
        tail += 1;

        while (head < tail) {
            const cur: usize = queue[head];
            head += 1;
            if (self.cells[cur].neighbors != 0) continue;

            const cx = cur % self.width;
            const cy = cur / self.width;
            var dy: i32 = -1;
            while (dy <= 1) : (dy += 1) {
                var dx: i32 = -1;
                while (dx <= 1) : (dx += 1) {
                    if (dx == 0 and dy == 0) continue;
                    const nx_i: i32 = @as(i32, @intCast(cx)) + dx;
                    const ny_i: i32 = @as(i32, @intCast(cy)) + dy;
                    if (nx_i < 0 or ny_i < 0) continue;
                    const nx: usize = @intCast(nx_i);
                    const ny: usize = @intCast(ny_i);
                    if (nx >= self.width or ny >= self.height) continue;
                    const ni = self.idx(nx, ny);
                    if (!self.cells[ni].revealed and !self.cells[ni].has_mine) {
                        self.cells[ni].revealed = true;
                        self.revealed_count += 1;
                        if (tail < MAX_CELLS) {
                            queue[tail] = @intCast(ni);
                            tail += 1;
                        }
                    }
                }
            }
        }
        return true;
    }

    fn renderAscii(self: *const Board, reveal_all: bool) void {
        rt.print("   +");
        var col: usize = 0;
        while (col < self.width) : (col += 1) rt.print("--");
        rt.println("+");

        var y: usize = 0;
        while (y < self.height) : (y += 1) {
            var row_hdr: [8]u8 = undefined;
            const hdr = std.fmt.bufPrint(&row_hdr, "{d:2} |", .{y}) catch "   |";
            rt.print(hdr);
            var x: usize = 0;
            while (x < self.width) : (x += 1) {
                const c = self.cells[self.idx(x, y)];
                var sym: [2]u8 = .{ ' ', ' ' };
                if (reveal_all or c.revealed) {
                    if (c.has_mine) {
                        sym[0] = '*';
                    } else if (c.neighbors > 0) {
                        sym[0] = '0' + c.neighbors;
                    } else {
                        sym[0] = ' ';
                    }
                } else if (c.flagged) {
                    sym[0] = 'F';
                } else {
                    sym[0] = '.';
                }
                rt.print(&sym);
            }
            rt.println("|");
        }

        rt.print("   +");
        col = 0;
        while (col < self.width) : (col += 1) rt.print("--");
        rt.println("+");
    }
};

var game_board: Board = .{ .width = 9, .height = 9, .mine_count = 10 };

fn printUsage() void {
    rt.println("Vodka Minesweeper (vodkamine)");
    rt.println("Usage: vodkamine.exe [--demo] [--beginner|--intermediate|--expert] [--seed <n>]");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var demo_mode = false;
    var seed: u64 = 20260401;
    var width: usize = 9;
    var height: usize = 9;
    var mines: usize = 10;

    while (args.next()) |arg| {
        if (rt.eqlIgnoreCase(arg, "-h") or rt.eqlIgnoreCase(arg, "--help") or rt.eqlIgnoreCase(arg, "/?")) {
            printUsage();
            rt.ExitProcess(0);
        } else if (rt.eqlIgnoreCase(arg, "--demo")) {
            demo_mode = true;
        } else if (rt.eqlIgnoreCase(arg, "--beginner")) {
            width = 9;
            height = 9;
            mines = 10;
        } else if (rt.eqlIgnoreCase(arg, "--intermediate")) {
            width = 16;
            height = 16;
            mines = 40;
        } else if (rt.eqlIgnoreCase(arg, "--expert")) {
            width = 30;
            height = 16;
            mines = 99;
        } else if (rt.eqlIgnoreCase(arg, "--seed")) {
            if (args.next()) |s| {
                if (rt.parseU64(s)) |v| seed = v;
            }
        }
    }

    game_board = .{ .width = width, .height = height, .mine_count = mines };
    const safe_x = width / 2;
    const safe_y = height / 2;
    game_board.placeMines(seed, safe_x, safe_y);
    _ = game_board.revealFlood(safe_x, safe_y);

    rt.print("Vodka Minesweeper ");
    rt.printU64(width);
    rt.print("x");
    rt.printU64(height);
    rt.print(" (mines=");
    rt.printU64(game_board.mine_count);
    rt.print(" seed=");
    rt.printU64(seed);
    rt.println(")");

    if (demo_mode) {
        rt.print("Flood-fill reveal from (");
        rt.printU64(safe_x);
        rt.print(",");
        rt.printU64(safe_y);
        rt.print("): revealed ");
        rt.printU64(game_board.revealed_count);
        rt.print("/");
        rt.printU64(width * height - game_board.mine_count);
        rt.println(" safe cells");
        rt.println("Current Board (. = hidden, 1-8 = adjacent mines):");
        game_board.renderAscii(false);
        rt.println("Full Revealed Board (* = mine):");
        game_board.renderAscii(true);
    } else {
        rt.println("Minesweeper engine initialized (use --demo to display ASCII board).");
    }

    _ = rt.presentGuiWindow("Vodka Minesweeper", 480, 520);
    rt.ExitProcess(0);
}
