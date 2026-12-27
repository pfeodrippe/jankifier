# PROVED_PERFORMANCE.md — Proved Performance Bounds & Lower-Level Modelling (`raft` & `db`)

A technical evaluation of formally proving worst-case and amortized resource/performance bounds over production `.jank` code via `jank2lean`, grounded directly in the working verification layers already implemented in `jankifier`.

---

## 1. Two Distinct Questions

When people ask for **"proved performance"**, they usually conflate two completely different kinds of guarantees:

1. **Algorithmic, I/O, space, and protocol complexity bounds** — how many disk `fsync`s, WAL writes, network RTTs, SST block reads, Bloom probes, or wire bytes an operation can trigger in the worst case.
2. **Microarchitectural & compiler-level execution bounds** — exact CPU cycle counts (WCET), instruction selection, cache-line / TLB behavior, constant-time branchless execution, and allocator/GC pause latency.

In a distributed consensus database (`raft` + `db`), **90%+ of tail latency and operational failure modes** (write amplification, OOM from unbounded logs/frames, zip bombs, redirect storms, read stalls, cold-SST scan amplification) live in **Category 1** — which requires **zero assembly modelling** and can be proved directly over the exact production `.jank` functions.

---

## 2. What Is Already Proved at the High-Level `.jank` Layer (No Assembly Needed)

Every theorem below is machine-checked in Lean 4 (standard axioms only, verified with `l/defmutant` non-vacuity checks) directly against real production `raft` and `db` code:

| Resource Dimension | Production Code | Proved Bound (Lean 4 Theorem) | Why It Matters Operationally |
| --- | --- | --- | --- |
| **Zero-WAL Reads & PreVotes** | `raft.protocol/handle-pre-vote`, `confirm-read-index` | `raft.proof.perf-bounds/read-index-and-prevote-zero-writes` | Proves 0 log appends, 0 term bumps, and 0 WAL writes for PreVote and linearizable ReadIndex. |
| **Exact Zero-Allocation Byte Sizing** | `raft.bin/value-size`, `value-bytes` | `raft.proof.sizes/the-size-of-a-value` | Proves `value-size` computes the exact encoded byte length without materializing wire buffers. |
| **Bounded RPC Frame Budget** | `raft.cluster/entries-for`, `raft.server/send-entries!` | `raft.proof.limited-sends/a-message-stays-small`, `the-entries-of-a-message-fit-a-frame` | Guarantees every `AppendEntries` RPC stays bounded by the configured byte budget `room` (+ at most 1 oversized entry so progress never stalls). |
| **Bounded Retained WAL/Log Memory** | `raft.cluster/end-of-the-rest`, `db.node/shorten-log!` | `raft.proof.log-size/what-stays-of-a-log-is-small` | Guarantees retained Raft log bytes never exceed configured budget `room` after compaction. |
| **LZ4 Anti-Expansion & Anti-Zip-Bomb** | `raft.lz4/should-compress?`, `valid-uncompressed-len?` | `raft.proof.perf-bounds/lz4-envelope-space-bound`, `raft.proof.lz4-safety/*` | Proves worst-case framed size is `<= raw-len + 9` bytes (strictly `<` on compression hit) and rejects claimed expansions `> 64 MiB`. |
| **Bounded Client Redirect RTTs** | `raft.rpc/next-redirect-hop`, `db.client/next-address`, `request-timeout-ms`, `retry-backoff-ms` | `raft.proof.perf-bounds/rpc-redirect-hops-strictly-bounded`, `db.proof.client/*` | Proves client redirect chains terminate in `<= max-hops` RTTs, wait timeouts stay in `[1, min(6000, remaining)]` ms, and retry backoff stays in `[1, 250]` ms. |
| **Bounded Post-GST Backfill RTTs** | `raft.core/handle-append-entries-reply`, `handle-pre-vote-reply`, `handle-vote-reply` | `raft.proof.partial-synchrony-liveness/gst-leader-backfill-strictly-decreases-gap` | Proves each rejection strictly decreases `next-index - match-index - 1`, guaranteeing finite backfill termination once GST holds. |
| **O(1) Bloom Probes & O(n) Space** | `db.bloom/bit-pos`, `put`, `from-rows`, `may-contain?` | `db.proof.bloom/bloom-bit-pos-in-bounds`, `bloom-put-bounded-space`, `bloom-from-rows-bounded-space` | Proves every hash probe stays in `[0, max(1, m))`, each `put` inserts `<= 3` entries, and `from-rows` allocates `<= 3 * |rows|` entries with 0 false negatives. |
| **Bounded Scan / Watch Pages** | `db.ranges/shape-scan-page`, `db.watch/changes-since` | `db.proof.ergonomics/scan-page-bounded-and-ordered`, `watch-changes-strict-order-and-limit` | Proves server-side pagination never returns more than `limit` rows per RPC and advances cursors monotonically. |

### Key Advantage of High-Level Resource Proofs
- **Zero drift:** Because `jank2lean` translates the actual production `.jank` functions via `l/defschema`, any accidental regression (forgetting to increment `hops`, allowing LZ4 expansion, dropping a compaction guard, adding an extra WAL write on read) breaks the Lean proof immediately.
- **High leverage-to-effort ratio:** Each resource bound above took 20–80 lines of `.jank` proof code and compiles in 2–4 seconds.
- **Natural next high-level targets (still zero assembly needed):**
  - **LSM write amplification bound:** Prove amortized compaction work `O(L · size_ratio)` across SST levels if multi-level leveled compaction is added.
  - **Cost-monad / fuel-instrumented step counting:** Instrument hot loops (e.g., binary search over SST block index `db.file`, MVCC range scans `db.ranges`) with a ghost step counter (`Tick a`) to prove exact `O(log B)` block-index search and `O(K + log B)` range-scan steps.

---

## 3. Where Lower-Level Modelling *Is* Needed (and What `jankifier` Already Built)

High-level `.jank` proofs trust everything below the jank Analyzer: the jank-to-C++ codegen (`runtime.jank`), Clang/LLVM optimization passes, the C++ runtime & Boehm GC (`libgc`), and the CPU ISA. `jankifier` **already implements working prototypes of all four lower verification layers** in pure `.jank` (zero hand-written `.lean` files):

| Layer | Repo Module | What It Proves Today | Remaining Gap / Honest TCB |
| --- | --- | --- | --- |
| **1. Live Analyzer IR (D2)** | `raft/proofs/raft/proof/d2_raft_certs.jank`, `jank2lean.d2-cert` | **Automatically generated** translation certificates (`def-auto-d2-cert`) from the LIVE jank compiler Analyzer IR for `raft.tcp`, `raft.tls`, `raft.rpc`, and `raft.cli` guards — shrinking `runtime.jank` out of the TCB. | Covers pure scalar/boolean production guards; does not yet cover full stateful/collection-heavy loops automatically. |
| **2. LLVM IR (-O2)** | `raft/proofs/llvm_validation_run.jank`, `jank2lean.llvm-ir` | Universal bit-exact translation validation of Apple Clang `-O2` LLVM IR (`quorum`, `pack-u32`, `Crc32BitStep`) including explicit `add nuw` overflow poison propagation + mutants. | LLVM IR sequences are manually transcribed from `clang++ -S -emit-llvm -O2`; no automated LLVM bitcode parser yet. |
| **3. Byte-Level Memory (`MemSlice`)** | `raft/proofs/raft/proof/mem.jank`, `raft/proofs/mem_safety_run.jank` | Universal OOB, UAF, read-only immutability, subslice preservation, and unchecked-indexing elimination proofs directly against `raft.bin/pack-u32`. | Models C++ raw byte slices, not general heap object graphs or Boehm GC root scanning. |
| **4. Full ISA (ARM64 + x86-64)** | `raft/proofs/raft/proof/isa_full.jank`, `raft/proofs/isa_full_run.jank` | Sail ARMv8-A `NZCV` + AAPCS64 ABI (`x19..x22`, 16-byte `sp` via `STP`/`LDP`) and Intel SDM x86-64 `RFLAGS` + SysV AMD64 ABI wired to `MemSlice` (`a64-load-u32-be-prog` bit-exact with `raft.bin/pack-u32`). | Covers core bit-level hot kernels, not a whole-program binary lifter (`objdump`/Mach-O lifter). |

### Concrete Decision Matrix: Do We Need Lower-Level Modelling?

| Goal | Need LLVM / ISA / Hardware Model? | Recommended Approach |
| --- | --- | --- |
| Prevent OOM, zip bombs, unbounded WAL/RPC growth, redirect storms, read write-amp, Bloom bloat | **No** | Prove directly at `.jank` level (`raft.proof.perf-bounds`, `log-size`, `limited-sends`, `db.proof.bloom`). |
| Prove `O(log N)` SST index search or `O(1)` point lookup disk I/O | **No** | Ghost cost/I/O counters on existing `.jank` / `defcprotocol` `Disk` models. |
| Close compiler translation bugs (`jank` IR → C++ → LLVM `-O2` poison/UB) | **Yes (targeted)** | Expand automated `d2-cert` + automated LLVM bitcode ingestion (`jank2lean.bin-ingest` / `llvm-ir`) for hot codecs & consensus guards. |
| Guarantee bounded GC pause / zero heap allocation on hot paths | **Yes (runtime/allocator model)** | Move hot-path buffers into stack/arena-allocated `defcstruct` C++ types (bypassing Boehm GC) and prove `MemSlice` lifetime/bounds; high-level `.jank` proofs cannot bound BDWGC stop-the-world pauses. |
| Hard real-time WCET (exact µs / CPU cycles) or constant-time crypto side-channel freedom | **Yes (ISA + microarchitecture)** | Requires instruction-level timing/branchless models (extending `isa_full.jank`) plus hardware pipeline/cache models — unnecessary for Raft/KV storage where NVMe `fsync` (~100–500 µs) and TCP RTTs (~50–200 µs) dominate by 3–4 orders of magnitude. |

---

## 4. Practical Recommendation for `jankifier`

1. **Keep proving architectural & resource complexity in `.jank`:** Every time a new performance feature lands (Bloom filters, LZ4 compression, LRU cache, pagination, compaction), pair its functional-correctness proof with a worst-case space/I/O/step bound in `perf_bounds.jank` / `bloom.jank` / `ergonomics.jank`.
2. **Don't chase whole-program assembly WCET for a storage engine:** On macOS/Linux over NVMe + TCP, OS scheduler jitter, kernel page-cache writeback, and `F_FULLFSYNC` latency dwarf instruction-level cycle counts. Empirical benchmarks + ASan/UBSan + DST/OS chaos soaks verify real latency far more effectively than modelling Apple M-series reorder buffers in Lean.
3. **Target lower-level verification surgically at the TCB & hot native kernels:** When lowering TCB further, prioritize:
   - Automating LLVM bitcode / Mach-O ingestion into `jank2lean.llvm-ir` and `isa_full` for critical bit-twiddling & framing codecs (`raft.bin`, `raft.lz4`, CRC-32), and
   - Expanding `defcstruct` arena/value types for zero-GC hot loops (eliminating stop-the-world GC spikes by construction rather than trying to prove bounds on Boehm GC).
