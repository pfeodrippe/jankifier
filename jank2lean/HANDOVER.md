# Handover — Raft election-safety proofs

Date: 2026-12-14
Worktree: `/Users/pfeodrippe/dev/jankifier/lean-kernel`

## Goal

Make every item in `lean-kernel/SUPPORT.md` supported, proving properties of the
live Raft implementation (not a separate model). All changes are intentionally
uncommitted unless requested otherwise.

Current status: `SUPPORT.md` still has **24 Partial/Roadmap** entries, and
**Election safety is still Partial**. The remaining gap includes at-most-one-
leader-per-term over `run`, liveness, joint consensus, production hardening,
TCP/TLS jankifier migration, and non-Raft items.

## Last verified state

Full proof manifest (`JankProve.lean`) result:

```text
ok=372
err=35        # expected mutants/negative checks only
raft ok=180
raft err=0
```

Other checks:

```text
SUPPORT.md:        ok-statuses=372, 24 Partial/Roadmap
git diff --check:  clean
election.jank:     max line length 111, 0 lines > 120
```

**CTest:** `CTest -R 'jank'` completed with `ctest=0` (log:
`/tmp/final64_ctest.log`), confirming the current tree passes the runtime
suite. Re-run with:

```bash
cd /Users/pfeodrippe/dev/lean4
CTEST_PARALLEL_LEVEL="$(sysctl -n hw.logicalcpu)" \
  CTEST_OUTPUT_ON_FAILURE=1 \
  make -C build/release -j "$(sysctl -n hw.logicalcpu)" test ARGS="-R 'jank'"
```

## Changes landed this turn

### Live Raft fix

`src/raft/core.jank` — `vote-grant-condition?` now also rejects the `-1`
sentinel as a candidate id in addition to `0`:

```clojure
(not (= (:candidate-id msg) 0))
(not (= (:candidate-id msg) -1))
```

This prevents a grant for candidate `-1` from leaving `voted-for = -1`
(the "not voted" sentinel) and enabling a second same-term vote. Existing
`vote-grant-lock` and `request-vote-state-same-vote` proofs were adjusted for
the extra guard conjunct.

### Proofs added in `src/raft/proof/election.jank`

`log-faithful` was strengthened with a `candidate ≠ -1` conjunct (in addition
to `candidate ≠ 0`) so same-term transitions from an unvoted state are
preservable. New proved facts:

- `raft-proof-record-vote-log-faithful`
- `raft-proof-set-node-log-faithful`
- `raft-proof-request-vote-state-term-le`
- `raft-proof-request-vote-state-same-vote`
- `raft-proof-enqueue-all-log-faithful`
- `raft-proof-enqueue-log-faithful`
- `raft-proof-set-node-record-vote-commute`
- `raft-proof-start-election-log-faithful`
- `raft-proof-deliver-request-vote-log-faithful`

Also:

- `vote-for-conj` and `vote-grant-lock` proofs were refactored into reusable
  functions (`vote-for-conj-proof`, `vote-grant-lock-proof`).
- `raft-proof-record-vote-log-unicity` was updated for the stronger
  `log-faithful` predicate and remains green.
- `SUPPORT.md` was updated to `ok-statuses=372`, the vote-log evidence row, the
  election-safety note (sentinel candidate rejection), and the guard note.

### Files changed

- `src/raft/core.jank`
- `src/raft/proof/election.jank`
- `SUPPORT.md`
- `src/jank2lean/runtime.jank` (from earlier work, still uncommitted)
- untracked probe files: `src/cr_probe.jank`, `src/have_theorem_probe.jank`

## How to run

```bash
cd /Users/pfeodrippe/dev/jankifier/lean-kernel

LEAN_PATH="$PWD" \
  /Users/pfeodrippe/dev/lean4/build/release/stage1/bin/lean \
  --load-dynlib="$PWD/libjank_embed.dylib" \
  --run JankProve.lean
```

Fast core-only probe:

```bash
LEAN_PATH="$PWD" \
  /Users/pfeodrippe/dev/lean4/build/release/stage1/bin/lean \
  --load-dynlib="$PWD/libjank_embed.dylib" \
  --run /tmp/JankTry.lean \
  src/raft/cluster.jank src/raft/core.jank src/raft/proof/model.jank \
  /tmp/PROBE.jank
```

Probes that need existing election lemmas can `(:require [raft.proof.election])`;
loading it runs the whole election proof file and takes roughly 90 seconds.

## Useful proof notes / pitfalls

- `log-faithful` is defined as a `deftheorem` statement and is currently stated
  as:
  ```
  vote-for? log t v cand = true →
    cand ≠ 0 ∧ cand ≠ -1 ∧
    t ≤ current-term(node v) ∧
    (current-term(node v) = t → voted-for(node v) = cand)
  ```
- `set-node-log-faithful` is the generic transfer lemma. To use it for a core
  state update `s → s'`, prove:
  1. `current-term s ≤ current-term s'`
  2. `current-term s' = current-term s → voted-for s ≠ -1 →
     voted-for s' = voted-for s`
- `request-vote-state-term-le-stmt` and `request-vote-state-same-vote-stmt`
  are the already-proved transition facts for request-vote handling.
- For `start-election`, `record-vote` happens before `set-node`; they are
  reordered using `set-node-record-vote-commute` before applying
  `record-vote-log-faithful`.
- `l/simp` does not rewrite inside arbitrary function applications when an
  identity has not been unfolded in the hypothesis; use `l/simp-at h lemma`
  for hypotheses and `l/rw-all eq` / `l/rw eq` for explicit rewrites. Be careful
  with `l/subst`: it eliminated the RHS variable in `v = voter` cases, so
  proofs were adjusted to use the surviving variable.
- Existing reusable proofs available in the same namespace include:
  `node-set-same-proof`, `node-set-other-proof`, `request-vote-granted-current-proof`,
  `request-vote-granted-voted-for-proof`, `request-vote-id-proof`,
  `become-candidate-id-proof`, `vote-for-conj-proof`, `vote-grant-lock-proof`,
  `enqueue-log-proof`, `nodes-enqueue-all-eq-proof`.

## Next work

1. Confirm CTest `-R 'jank'`.
2. Add log-faithful transition facts and preservation for the remaining core
   handlers:
   - `append-entries-state` / `handle-append-entries`
   - `commit-clients`
   - `append-response-state` / `handle-append-response`
   - `vote-response-state` / `handle-vote-response`
   - `become-candidate`
3. Carry log-faithful (and log-unicity) through all remaining cluster handlers:
   - `deliver-vote-response`
   - `deliver-append`
   - `deliver-append-response`
   - `deliver-one` dispatch cases
   - `run-fuel` and `run`
4. Finish `vote-response-majority-key`.
5. Prove topology invariants (ASP, NP, VSP) and compose
   `at-most-one-leader-per-term` for `c` and `run c`.
6. Update `SUPPORT.md` statuses/counts after each verified batch.
