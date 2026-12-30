// SPDX-License-Identifier: MIT
//! hashicorp/raft-wal at 8f01f25 under power losses, one node: node/main.go puts the real library
//! on a disk of its own (ext4) and stores batches of entries that describe themselves (batch,
//! place, CRC), so an entry the log returns that nobody wrote whole says so.
//!
//! Scenario `double_crash` walks raft-comparison-real-bugs.md 2. recoverTail rewinds past a torn
//! batch without erasing it, and trusts a commit frame without its CRC when entry frames follow it:
//!   1. A long batch B; the power goes at its fsync with a first part of its pages on the disk.
//!      The WAL opens without B, B's frames still in the file past the log's end (`stale`).
//!   2. A shorter batch C over them, as long as B's first k entries less one 8-byte frame, so
//!      that B's next frame follows C's commit frame; the power goes at its fsync, some of its
//!      pages on the disk: the commit frame's, and not one before it.
//!   3. The WAL opens: C's commit frame fails its CRC, and is trusted for B's frame after it.
//! Which pages reach the disk is the platform's draw (partial persistence): the walk repeats each
//! step until it lands. Only the sizes are aimed.
//!
//! Scenario `blind`: batches of any size, power losses drawn as in any hunt; it finds that file's 1
//! (a sealed tail refuses every write after a restart). Profile `rotating`: 64 KiB segments.
//!
//! Profile `fixed`: the control, the same library always checking that CRC
//! (patches/verify-crc.patch). `double_crash` must pass there.
//!
//!   determinismo explore ... --program zig-out/bin/raft-wal-test --scenario double_crash
const std = @import("std");
const sdk = @import("determinismo");

const Nodes = struct { wal: sdk.Node };
const System = sdk.System(Nodes);
const port = 8400;
const entries_max = 16;
const rounds_max = 400;
const restart_attempts_max = 200;

/// Power losses only: whatever else a node can meet is left out, the disk is the subject.
const power_only: sdk.schema.Faults = .{
    .pause = false,
    .isolate = false,
    .partition = false,
    .restart = false,
    .crash = true,
    .partial_persistence = true,
    .sync_stall = false,
    .outage = false,
    .disk_lost_writes = false,
    .degrade = false,
    .runner_links = false,
    .throttle = false,
    .process_pause = false,
    .interleave = false,
};

pub fn main(init: std.process.Init) !void {
    return System.main(init, .{ .describe = describe, .scenarios = .{ .double_crash = double_crash, .blind = blind } });
}

fn describe(d: *System.Describe) !void {
    inline for (.{ "default", "fixed", "rotating" }) |name| {
        const fixed = comptime std.mem.eql(u8, name, "fixed");
        const rotating = comptime std.mem.eql(u8, name, "rotating");
        const profile = try d.profile(name);
        profile.node(.wal, .{
            .build = .{
                .context = "raft-wal",
                .dockerfile = "Dockerfile",
                .args = if (fixed) &.{"PATCH=verify-crc.patch"} else &.{},
            },
            .command = &.{if (rotating) "-segment-size=65536" else "-segment-size=262144"},
            .ready = .{ .tcp = port },
            // Go with more Ps than the one vCPU spins in its scheduler, which the macOS port
            // cannot preempt: its watchdog ended those timelines as hung.
            .cpus = &.{1},
            .faults = power_only,
        });
    }
}

fn double_crash(s: *System.Scenario) void {
    s.setup("serves", serves);
    s.singleton_driver("walk", walk);
}

fn blind(s: *System.Scenario) void {
    s.setup("serves", serves);
    s.serial_driver("store", store);
    s.eventually("writable", writable);
}

const Reply = struct {
    ok: bool = false,
    err: []const u8 = "",
    sealed: bool = false,
    first: u64 = 0,
    last: u64 = 0,
    corrupt: ?[]const u64 = null,
    partial: ?[]const u64 = null,
    batches: ?[]const u64 = null,
    stale: ?[]const u32 = null,
    room: i64 = 0,
};

const Asked = struct {
    line: [64 * 1024]u8 = undefined,
    parsed: [256 * 1024]u8 = undefined,

    fn ask(asked: *Asked, context: *System.Context, request: []const u8) !Reply {
        const line = try sdk.tcp.request_line_with(context.nodes.wal.address_now(), port, request, &asked.line, .{ .timeout_ms = 5000 });
        var fixed: std.heap.FixedBufferAllocator = .init(&asked.parsed);
        return std.json.parseFromSliceLeaky(Reply, fixed.allocator(), line, .{ .ignore_unknown_fields = true });
    }

    fn append(asked: *Asked, context: *System.Context, batch: u64, lens: []const u32) !Reply {
        var buffer: [1024]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&buffer);
        try std.json.Stringify.value(.{ .op = "append", .batch = batch, .lens = lens }, .{}, &writer);
        try writer.writeByte('\n');
        return asked.ask(context, writer.buffered());
    }

    fn check(asked: *Asked, context: *System.Context) !Reply {
        return asked.ask(context, "{\"op\":\"check\"}\n");
    }
};

// Test commands are processes of one thread: their buffers can be the program's.
var shared: Asked = .{};

fn serves(context: *System.Context) !void {
    _ = try sdk.retry(restart_attempts_max, 100, Asked.check, .{ &shared, context });
}

/// What the log holds, judged: everything it returns was written whole.
fn judge(state: *const Reply) bool {
    const none: []const u64 = &.{};
    const corrupt = state.corrupt orelse none;
    const partial = state.partial orelse none;
    sdk.always(state.ok, "the WAL opens after a power loss", .{ .err = state.err });
    sdk.always(corrupt.len == 0, "every entry the WAL returns was written whole", .{ .corrupt = corrupt, .last = state.last });
    sdk.always(partial.len == 0, "a batch is in the log whole or not at all", .{ .partial = partial, .last = state.last });
    return state.ok and corrupt.len == 0 and partial.len == 0;
}

fn batch_id() u64 {
    return 1 + sdk.random_below(1 << 48);
}

/// Appends with the power going at the append's fsync, part of its pages on the disk.
fn append_into_power_loss(context: *System.Context, batch: u64, lens: []const u32) void {
    sdk.fault(.{ .kind = "durable_crash", .node = "wal", .duration_ms = 600, .one_in = 1, .partial = true, .partial_commit = true });
    sdk.sleep_ms(100); // The injector arms it.
    _ = shared.append(context, batch, lens) catch {};
    sdk.sleep_ms(600);
}

fn walk(context: *System.Context) !void {
    for (0..rounds_max) |round| {
        const state = sdk.retry(restart_attempts_max, 100, Asked.check, .{ &shared, context }) catch return;
        if (!judge(&state)) {
            sdk.event("double_crash", .{ .stage = "accepted a torn batch", .round = round, .last = state.last, .corrupt = state.corrupt, .partial = state.partial });
            return;
        }
        const none: []const u32 = &.{};
        const stale = state.stale orelse none;
        var lens: [entries_max]u32 = undefined;
        if (stale.len >= 3) {
            sdk.sometimes(true, "a torn batch's frames outlive the recovery", .{});
            // C: B's first k entries, the last one 8 bytes shorter (a commit frame's size).
            const k = 2 + sdk.random_below_named("walk.k", @min(stale.len - 2, entries_max - 2));
            @memcpy(lens[0..k], stale[0..k]);
            lens[k - 1] = (lens[k - 1] + 7) / 8 * 8 - 8;
            sdk.event("double_crash", .{ .stage = "C over B's frames", .round = round, .last = state.last, .stale = stale.len, .k = k });
            append_into_power_loss(context, batch_id(), lens[0..k]);
        } else {
            if (state.room < 128 * 1024) return; // The segment's end: another subject (`blind`).
            const count = 8 + sdk.random_below_named("walk.count", 5);
            for (lens[0..count]) |*len| len.* = @intCast(8 * (512 + sdk.random_below_named("walk.len", 768)));
            sdk.event("double_crash", .{ .stage = "B", .round = round, .last = state.last, .room = state.room });
            append_into_power_loss(context, batch_id(), lens[0..count]);
        }
    }
}

/// A few batches of any size, under whatever power losses the timeline draws.
fn store(context: *System.Context) !void {
    for (0..10) |_| {
        var lens: [entries_max]u32 = undefined;
        const count = 1 + sdk.random_below_named("store.count", 8);
        for (lens[0..count]) |*len| len.* = @intCast(8 * (8 + sdk.random_below_named("store.len", 256)));
        const said = shared.append(context, batch_id(), lens[0..count]) catch return sdk.unavailable_pause();
        if (said.sealed) {
            sdk.event("sealed", .{ .err = said.err, .last = said.last });
            return sdk.unavailable_pause();
        }
        sdk.sleep_ms(20 + sdk.random_below_named("store.pause_ms", 200));
    }
    const state = shared.check(context) catch return sdk.unavailable_pause();
    _ = judge(&state);
}

fn write_one(context: *System.Context) !void {
    const said = try shared.append(context, batch_id(), &.{64});
    if (!said.ok) return error.Refused;
}

/// Faults are over: the log takes a write again.
fn writable(context: *System.Context) !void {
    const taken = if (sdk.retry(100, 200, write_one, .{context})) |_| true else |_| false;
    const said = shared.append(context, batch_id(), &.{64}) catch Reply{ .err = "unavailable" };
    sdk.always(taken, "the WAL takes writes once power losses stop", .{ .err = said.err, .sealed = said.sealed });
    const state = try sdk.retry(restart_attempts_max, 100, Asked.check, .{ &shared, context });
    _ = judge(&state);
}
