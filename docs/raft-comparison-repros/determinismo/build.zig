// SPDX-License-Identifier: MIT
//! `zig build`: the raft-wal test program, for the guest (Linux) and, on macOS, its host sibling
//! (`raft-wal-test.macos`, which determinismo pairs with it).
const std = @import("std");

pub fn build(b: *std.Build) void {
    const optimize = b.standardOptimizeOption(.{ .preferred_optimize_mode = .ReleaseSafe });
    const macos = b.graph.host.result.os.tag == .macos;
    // Test programs run inside the guest: ARM64 Linux on macOS HVF, x86-64 Linux on Linux KVM.
    const guest = b.standardTargetOptions(.{ .default_target = .{
        .cpu_arch = if (macos) .aarch64 else .x86_64,
        .os_tag = .linux,
        .abi = .musl,
    } });
    add(b, "raft-wal-test", guest, optimize);
    if (macos) add(b, "raft-wal-test.macos", b.graph.host, optimize);
}

fn add(b: *std.Build, name: []const u8, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) void {
    const determinismo = b.dependency("determinismo", .{ .target = target, .release = optimize != .debug });
    const program = b.addExecutable(.{
        .name = name,
        .root_module = b.createModule(.{
            .root_source_file = b.path("raft-wal/raft_wal_test.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "determinismo", .module = determinismo.module("determinismo") }},
        }),
    });
    b.installArtifact(program);
}
