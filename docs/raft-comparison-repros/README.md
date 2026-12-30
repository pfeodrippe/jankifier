# Upstream Raft Audit Reproducers

Standalone reproducer test files corresponding to Section 4 of [../raft-comparison.md](../raft-comparison.md).
Each file was executed against the exact upstream commit listed below.
The findings worth reporting are in [../raft-comparison-real-bugs.md](../raft-comparison-real-bugs.md).

| Project | Audited Commit | Reproducer File(s) | How to Run |
| --- | --- | --- | --- |
| **`etcd-io/etcd`** | `f85a0b355cd1fc7a80dd6bc58e0ecde7e41262c1` | [etcd/etcd_wal_audit_tmp_trunc_test.go](etcd/etcd_wal_audit_tmp_trunc_test.go) | Copy to `server/storage/wal/audit_tmp_trunc_test.go`, then `cd server && go test -v -run TestAudit ./storage/wal/...` |
| **`etcd-io/etcd`** | the same, and `ebc79446e22b1771bc940bc5833cb7f5ecf01383` has the same line | [etcd/etcd_wal_tmp_leftover_test.go](etcd/etcd_wal_tmp_leftover_test.go) (which leftovers do harm) | Copy to `server/storage/wal/`, then `cd server && go test -v -run TestAuditTmpLeftover ./storage/wal/` |
| **`etcd-io/raft`** | `2acdff9d79e3242acdf7ed1e9a556e1f7f5024e8` | [etcd/etcd_raft_audit_repro_test.go](etcd/etcd_raft_audit_repro_test.go) | Copy to `audit_repro_test.go` in repo root, then `go test -v -run TestAudit .` |
| **`hashicorp/raft-wal`** | `8f01f259f80b98ba50efdd802798ed220ff7870e` | [hashicorp/raft_wal_audit_repro_test.go](hashicorp/raft_wal_audit_repro_test.go), [segment](hashicorp/raft_wal_segment_audit_repro_test.go), [fs](hashicorp/raft_wal_fs_audit_repro_test.go), [verifier](hashicorp/raft_wal_verifier_audit_repro_test.go) | Copy to `wal_audit_repro_test.go`, `segment/audit_repro_test.go`, `fs/audit_repro_test.go`, `verifier/audit_repro_test.go`, then `go test -v -run TestAudit ./...` |
| **`hashicorp/raft-wal`** | the same | [determinismo/](determinismo/README.md): the real library under real power losses, replayed exactly on a Mac | [determinismo/README.md](determinismo/README.md) |
| **`hashicorp/raft`** | `dd4346dbb127604c840301273c1441db09728bad` | [hashicorp/raft_audit_repro_test.go](hashicorp/raft_audit_repro_test.go) | Copy to `audit_repro_test.go` in repo root, then `go test -v -run TestAudit .` |
| **`tikv/raft-rs`** | `b7a2521ac2fb5a68fab382eb62145f29ae1f4163` | [raft-rs/audit_reproducers.rs](raft-rs/audit_reproducers.rs) | Copy to `tests/audit_reproducers.rs`, then `cargo test --test audit_reproducers -- --nocapture` (and `--release` for Bug 9) |
| **`databendlabs/openraft`** | `d6fef4968a6a1be1109643f4c64d179659f3e149` | [openraft/audit_reproducers.rs](openraft/audit_reproducers.rs) | Append each labeled block to the indicated test file in `openraft`, then run `cargo test -p tests --test client_api repro_` / `--features rt-sim` / `--manifest-path examples/log-fjall/Cargo.toml --release` |
| **`baidu/braft`** | `ab0017f0b98d429138d83a04d3ed351197d671a9` | [braft/verify_bugs.cpp](braft/verify_bugs.cpp) | Standalone C++17 harness: `c++ -std=c++17 -O1 -fstack-protector-strong verify_bugs.cpp -o verify_bugs && ./verify_bugs` |
