# Raft bugs under real power losses

[determinismo](https://github.com/determinismo-dst/determinismo) runs a whole machine
deterministically, on Linux (KVM) and on Apple Silicon Macs, and can cut its power in the middle of
an fsync. Here it runs the real `hashicorp/raft-wal` at `8f01f25`, on ext4, for bugs 1 and 2 of
[raft-comparison-real-bugs.md](../../raft-comparison-real-bugs.md).

| Profile | Scenario | What it shows | Timelines failing |
| --- | --- | --- | --- |
| `default` | `double_crash` | Bug 2: after two power losses the log returns entries nobody wrote whole | 4 of 60, 15 of 208, 1 of 62 |
| `fixed` | `double_crash` | The control, with [verify-crc.patch](raft-wal/patches/verify-crc.patch): none | 0 of 67, 0 of 61 |
| `rotating` | `blind` | Bug 1: the log refuses every write after a restart | 15 of 30, 12 of 27 |

Each figure is one exploration of about a minute on an M3 Max. Runs with the same seed share
timelines, so don't add the figures up. In the control, the walk still reached the state that breaks
the `default` profile (13 of the 61 timelines).

`double_crash` is a targeted walk: the workload picks batch sizes that make the second torn write
line up with the first one's leftovers. `blind` picks sizes at random, and never found bug 2 (0 of
136 timelines).

## Replay a recorded failure (Apple Silicon)

A bundle is one failing timeline with everything it read: guest kernel, initramfs, test program,
container image, the recorded decisions, and the `determinismo` that recorded it. It needs macOS 15
and `brew install duckdb`; no podman, no Zig, no build.

```sh
tar xf raft-wal-double-crash.tar.zst && cd raft-wal-double-crash
./artifacts/*-determinismo explore --run . --branch 34
```

It takes about a second and must end with these hashes:

| Bundle | Branch | `events_hash` | `guest_hash` |
| --- | --- | --- | --- |
| `raft-wal-double-crash.tar.zst` | 34 | `31f239b0aa3d8f85` | `14fd25a73bc0cea0` |
| `raft-wal-sealed-tail.tar.zst` | 0 | `01d9a8b86b60eff6` | `8b9e053d35999cbd` |

The same hashes mean the same recorded history: every event of the timeline, in order. That was
checked on one M3 Max, from an empty folder with an empty `HOME`. **No other Mac has been tried.**
The guest sees the chip's own ID registers, so another chip generation may take another path; the
hashes would show it. A bundle from a Mac does not replay on x86-64.

The bundles are 75 MB each and git ignores them: share them as files (a release asset, for example).

## Run it from source

You need `determinismo` with its ARM64 kernel and initramfs (its `docs/MACOS.md`), podman, and Zig
0.17. An unpacked bundle's `artifacts/` has a kernel and an initramfs too.

```sh
zig build
determinismo explore --data /tmp/raft-wal-runs \
  --kernel <Image> --initrd <base-arm64.cpio> --memory-mib 1024 \
  --program zig-out/bin/raft-wal-test --profile default --scenario double_crash \
  --seed 2 --jobs 3 --time-budget 40s --branches 5000 --timeline 120s
```

Make a bundle of a failing timeline (the number after `--branch` in the report):

```sh
determinismo bundle /tmp/raft-wal-runs/runs/1 34 raft-wal-double-crash
```

On a Mac, a bundle that replays with nothing but itself needs determinismo's
`macos-holds-and-bundles` branch: before it, the first replay needed `mkfs.erofs`.
