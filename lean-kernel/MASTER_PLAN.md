# Plan: proofs about jank programs that are sound, fast, and general

Written 2026-12-14, after reviewing `HANDOVER.md`, `SUPPORT.md`, `PLAN.md`, the Raft
code (`src/raft/*.jank`), the election proofs (`src/raft/proof/*.jank`), the translator
(`src/jank2lean/runtime.jank`, `src/jank2lean.jank`) and the Lean host (`JankHost.lean`),
and after running the full manifest and several probes. Every finding below was
reproduced or read directly in the code, and each one cites where.

There are three goals, in this order:

1. **Correct.** A proof marked `:ok` means what it says about the jank program that
   actually runs. Today that is not guaranteed (see §2.1 and §2.2).
2. **Fast.** The edit → check loop takes seconds, not minutes, and the final Raft
   theorem is feasible to check at all. Today it is not (see §2.6).
3. **General.** Any jank program the analyzer accepts has a meaning in Lean, so a
   proof about it can be attempted. Today coverage grows one construct at a time
   (see Track D).

Raft election safety stays the flagship workload, but it is re-sequenced. The
handover's next steps (more log-faithful lemmas, one handler at a time) are
mathematically on track, but they would hit an infrastructure wall at the final
composition step. They also prove safety for a network that only ever delivers the
oldest message.

---

## 0. Progress log (newest first)

- **2026-12-14, branch `lean-kernel/sound-fast-general`:**
  - A1 done: `JankHost.lean` audits every check. The theorem must exist, kernel
    checking must not be disabled, and the axioms must be ⊆ {propext, Classical.choice,
    Quot.sound}. Results carry `:axioms`. `sorry`, user axioms, `skipKernelTC` and
    `native_decide` are now `:error` (`src/soundness_run.jank`). All 443 existing results
    are unchanged under the audit.
  - A4 done: `tools/prove-all.sh` runs the manifest and `tools/check_results.py` checks
    every labelled result against `tools/expected-status.txt` (`ok`/`error`/`xfail`),
    failing on mismatch, a missing check, a new check or an incomplete run.
  - O1 fixed: the 7 hidden failures. The cause was expected-type leaks into argument
    positions: a map literal took the enclosing `Int32`/map type in `get` and `assoc`
    (`runtime.jank` `map-form->lean`, `get`, `assoc`). The loop-bound type was
    inferred with the source-form inferencer on an IR node, which typed the literal
    `2` as `List (String × String)` (`ir-loop`).
  - `tools/JankTry.lean` and `tools/prove.sh` are in the repo.
  - The results check also covers the **printed values of runtime tests** (131 lines:
    Raft smoke/chaos/TCP/TLS/client/linearizability, fsdb, Elle). Before this, a run that printed
    two leaders, or no leader, would still pass. Values are exact (`label = value`) or
    a regex (`label ~ re`) for check-counter-dependent output.
  - T1 closed: `nil?`/`some?` (source `nil?`/`some?`, IR `is_nil`/`is_some`) are now a
    translation error instead of `= 0`/`≠ 0`. Raft entries no longer rely on nil:
    `raft.core/entry` always carries `:client-id -1 :request-id -1`,
    `client-entry?` replaces `(some? (:client-id e))`, and
    `append-client-command` refuses negative ids. This was a live model/runtime
    divergence: the soak test submits client id 0, which jank applies (`(some? 0)` is
    true) while the old model did not.
  - T2 closed: `=`/`not=` on flat maps (scalar keys and values) translate to an
    order-insensitive `jank_map_eqv`. Equality on any other value that contains a map
    (nested maps, structs with map fields) is a `soundness:` translation error.
    `ir-type` now resolves keyword field access on structs, so the check sees it.
    `into` on maps folds `jank_assoc` (`jank_map_into`), so the later key wins as in jank.
    It was list append before: `(into {1 10} {1 20})` read 10 in the model and 20 in jank.
  - T4 closed: integer literals outside Int32 are emitted as `JankBigLit.ofNat n`, which
    has instances only for `Nat`, `Int`, `Int64` and `UInt64`. In an untyped (Int32)
    context they fail to elaborate instead of wrapping; under `:nat` and similar schemas they work.
  - `soundness:` rejection reasons never fall back to the source translator, which
    would otherwise translate the same construct unsoundly.
  - T3 reported: every place the model reads nil (or an out-of-range access) as a type
    default records a `nil-default: …` entry in that result's `:assumptions`. Sites:
    nil literals, `first`/`last` of an empty collection, `nth` out of range (jank
    throws), `get` or keyword lookup of a missing key, and a struct literal without a field.
    `(reset! jank2lean.runtime/strict-nil? true)` turns them into `soundness:` errors.
    The real fix is `Option`/nil in the model (D1).
  - T2b closed: *theorem-level* map equality is structural only in positive position.
    List-equal maps are jank-equal, but not the reverse. In a negative position (under
    `not`/`l/not`, an `implies` hypothesis, an `iff`, an `if` condition, or `neq`), flat
    maps use `jank_map_eqv` and nested ones are rejected. The rule applies only to the
    statement being proved. Statements inside a proof (`l/have`, inlined lemmas) are
    Lean facts, checked by Lean, and are exempt.
    jank's own `=`/`not=` follows the same rule where it is a claim: under the
    connectives of the statement (`and`, `or`, `not`, `if` branches, a `let` body,
    `l/implies`, `l/forall`, `l/exists`, `l/iff`). As a call's argument, a lambda's
    body, a `let`-bound value or an operand of another equality it is a value, and
    equality on a map-containing value is rejected there (`claim-env`).
    `raft-proof-jank-get-id` was restated in its positive form, with the
    `r`-quantified form as an internal `have`.
  - Rejections raised while translating a *proof* used to become a silent `0` in the
    proof text, which surfaced as a confusing `OfNat (Sort) 0` Lean error. They are now
    reported as `unsupported in proof: …`.
  - B0 measured (`tools/timing.py` → `target/file-times.csv`, `target/check-times.csv`;
    `JankProve` prints `[jank-time]` per file and the runtime prints `[check-time]` per fresh check):
    - Totals: 333 s, of which 204 s is in 450 fresh checks. The other ~130 s is jank
      loading/compiling files and running runtime tests.
    - `raft/proof/proofs.jank` is 107 s (82 s in 180 checks).
    - Median check 342 ms. 322 checks have tiny theorems but about 19 KB of generated
      source; together they take 134 s.
    - The cause was that every check emitted *every struct registered in the session*,
      with derived instances and one simp lemma per field. A check's cost grew with how
      many test files had loaded before it.
    - Fix: `needed-structs` emits only the structs a check names (in its defs, theorem,
      proof and context), closed over the structs they name. Result: 335 s → 267 s, check
      time 204 s → 132 s, all results unchanged.
  - Checks are isolated, and the prelude is shared:
    - The host used to commit every successful check's environment as the base for the next
      check. By the end of a run, Lean carried ~420 copies of the prelude, structs and their
      `@[simp]` lemmas. `simp` slowed down, and a proof could pass only because of what an
      earlier check declared.
    - Now every check elaborates on the same base: imports plus `JankPrelude`. The host
      elaborates `JankPrelude` once per session (the `-- jank-shared` request block,
      `JankHost.splitShared`) and each check opens it.
    - Result: 267 s → 224 s total, check time 132 s → 91 s. A trivial check went from
      about 340 ms to 3–4 ms.
    - The one test that used an earlier check's generated name (`runtime-cumulative`) became
      `runtime-checks-isolated` (expected `:error`). Reuse comes back deliberately through
      B1's named lemmas.
    - B1 stage 2 is unaffected: content-addressed defs and lemmas go into the *shared*
      env, keyed by hash, never through run order.
  - B1 stage 1 done: named lemmas.
    - API: `(l/deflemma name stmt proof)` registers a lemma; `(l/use-lemma h name)` in a
      proof brings it into scope; `(l/prove-lemma! name)` checks one on its own.
    - Each check emits the transitive closure of the lemmas it uses, once each and in
      dependency order, as `theorem jank_lemma_<ns>_<name>` before `jank_proved`.
      Proofs refer to them by name. Cost is linear in the number of distinct lemmas,
      where `have-theorem` re-proves at every use.
    - Each lemma's statement and proof are resolved in the namespace that defined it
      (`model-order-ir-pairs`).
    - Unknown lemmas and cycles are reported as errors. Results list `:lemmas`.
    - Tests: `src/lemma_run.jank`.
    - Stage 2 (lemmas and model defs content-addressed in the shared env, proved once per
      session) comes when Raft composition needs it. Today Raft checks total 46 s with a
      159 ms median, so the immediate value is composition, not speed.
  - **T6: machine-width integers. Phase 2 done; width schemas now match live jank
    exactly.** History below.
    - jank wraps integer arithmetic at 32 bits when both operands fit in `Int32` and at
      64 bits otherwise. A schema is not enforced at runtime.
    - So `(add32 4294967295)` with `[[x :u32]] :u32` is `4294967296` in jank, while the
      model proves `0`.
    - `:i64` diverges at `2147483647 + 1`: jank gives `-2147483648`, the model `2147483648`.
    - `:u8`/`:u16`/`:u32`/`:u64`/`:i8`/`:i16`/`:i64` all diverge on overflow. Only `:i32`
      and the untyped default match.
    - Mitigation in place: every result whose model uses one of those widths carries a
      `width: …` assumption. README and SUPPORT are corrected.
    - Fix options:
      - (a) Model the live semantics: a `jank_add` that wraps at 32 bits when both
        operands fit in `Int32`, else at 64 bits. Width schemas then become input
        preconditions, and a function whose result leaves its declared range is reported.
      - (b) Keep width schemas as "C++-compiled semantics", labeled. Proofs about dynamic
        code under them do not hold.
      - (c) Fix jank upstream to Clojure semantics (64-bit longs; overflow throws or
        promotes), then model that.
    - **Decided (2026-12-14, by the user): (a), model live jank.** Nothing is filed
      upstream (user decision, 2026-12-14); the findings stay in `UPSTREAM.md` as local
      notes.
    - Measured rules (runtime probe table, 2026-12-14):
      - A value is `small_integer` iff it fits in `Int32`. This is decided by value,
        not by how it was computed: results are normalized.
      - Binary `+`, `-`, `*` and unary `-` wrap at 32 bits when both operands are small,
        else at 64 bits (`i32max*2 = -2`, `65536*65536 = 0`, `i64max+1 = i64min`). With
        several arguments they fold left, wrapping at each step.
      - `inc`, `dec` and `quot` do **not** wrap at 32 bits; they promote:
        `(inc 2147483647) = 2147483648`, `(dec i32min) = -2147483649`,
        `(quot i32min -1) = 2147483648`.
      - `quot`/`rem` truncate and `mod` floors, as in Clojure: `quot -7 2 = -3`,
        `rem = -1`, `mod = 1`, `(mod 7 -2) = -1`.
      - Bit operations are 64-bit: `(bit-not 0) = -1`, `(bit-shift-left 1 31) =
        2147483648`, `(bit-shift-left 1 64) = 1` (the count is taken mod 64).
      - `(inc i64max)` throws. `(- i64min)` prints `9223372036854775808`, out of the
        `Int64` range.
    - Consequence: even the default Int32 model diverges on overflow for `inc`/`dec`/
      `quot` (`+ 1` is fine). Phase 1 (done): every result using them at Int32 carries
      an `int: …` assumption, and `strict-int?` rejects them.
    - **Phase 2 done (2026-12-14):**
      - Prelude:
        - `jank_add`, `jank_sub`, `jank_mul` and `jank_neg` are over `Int`, with
          `Prop` conditions so `split`/`omega` can reason about them.
        - `jank_quot`, `jank_rem` and `jank_mod` are `Int.tdiv`, `tmod` and `fmod`.
        - `jank_band`, `jank_bor`, `jank_bxor`, `jank_bnot`, `jank_shl`, `jank_shr`
          and `jank_ushr` go through `Int64`/`UInt64`.
        - `jank_fmod` is a polymorphic floor-mod with a `Nat` simp lemma.
      - Width schemas other than `:i32` map to `Int`. A binder `[x :u32]` becomes
        `∀ x : Int, (0 ≤ x ∧ x ≤ 4294967295) → …`, or `∧` under ∃. Arithmetic on `Int`
        operands uses the jank functions in both translators. `ir-type` and
        `infer-type` keep `Int` through arithmetic chains.
      - `src/int_conformance_run.jank`: 41 rows run on live jank, and the kernel proves
        the model returns the same value. All 41 match.
      - Bugs found and fixed on the way:
        - Int32 `mod` used Lean's truncating `%`, so `(mod -7 2)` was -1 in the model
          and 1 in jank. Now `jank_fmod`.
        - Negative big literals were emitted via jank's `(- e)`, which is wrong at
          i64min. They now use the digits.
      - Tests now state runtime truths: `(add-u32 4294967295) = 4294967296`,
        `(add-u32 2147483647) = -2147483648` (a real sign-flip hazard for unsigned
        code), `(add-u8 255) = 256`, `(bit-not 0) = -1` under `:u32`.
        `api-add32-grows` stays unprovable, for the right reason.
      - `l/auto` adds `simp only [jank fns]; split <;> omega` when jank integer
        functions appear.
      - `inc`/`dec` on `Int` note that jank throws past i64, as `int: …`. Raw Lean width
        types in statements still get a `width: …` note.
      - Open:
        - The default untyped/`:i32` model stays `Int32` with the `int: …` notes. Moving
          it to the exact model is a later decision.
        - The return range as a checked obligation (step 2 below) is not done yet.
        - Not filed upstream, by the user's decision; `UPSTREAM.md` keeps the notes. Root cause:
          `small_integer::data` is `i32`, and boxed `add` adds in the operands' own C++
          types. Both wraps are signed-overflow UB, so a compiler change could alter
          them; the conformance test would catch that.
    - Phase 2 implementation plan (as written before the work):
      1. Prelude: jank integers as `Int` values with `jank_add`/`jank_sub`/`jank_mul`/
         `jank_neg` (32-bit wrap if both operands fit, else 64-bit) and `jank_inc`/
         `jank_dec`/`jank_quot` (64-bit), exactly as measured. The probe table becomes a
         conformance test comparing runtime and model on every row.
      2. Width schemas (`:u8`…`:u64`, `:i8`, `:i16`, `:i64`) translate to this model plus a
         range precondition on inputs. A `defschema` return width becomes a proof
         obligation (`result in range`) that is checked, not assumed.
      3. Then decide whether the default (untyped / `:i32`) model also moves to it, or
         keeps `Int32` with the Phase 1 notes. Moving it is faithful, but every
         arithmetic proof then needs the "operands fit" lemmas.
      4. Lemmas: `jank_add` equals plain `+` when the operands and result fit, so most proofs
         are unchanged after `simp [jank_add_of_fits]`.
      5. Update `int32_run`/`int_width_run`: the wrap tests become runtime-faithful
         statements, e.g. `(add32 4294967295) = 4294967296`.
  - Track F step 1 done (`src/api_run.jank`):
    - `(l/defthm name doc? stmt :by … :uses […])` defines a theorem as data; it is also a
      lemma, so others can `:uses` it.
    - `(l/check! t)` runs a theorem and records the result; results carry `:name` and
      `:lemmas`.
    - `(l/status)` returns the table of every defthm/deflemma with status (`:unchecked` if
      never run), ms and lemmas.
    - `l/auto` is the default `:by`: `intros`, then `rfl | decide | omega | simp_all
      [slice defs] | simp_all …; omega | grind [slice defs]`.
    - Schema types (`[x :u32]`) and plain `=`/`>` already worked in statements; the tests
      now cover them.
    - Next: `l/goals` with jank names, reporting which `auto` step closed a goal, and a
      useful failure message when `auto` fails. Today it shows only grind's last error.
  - **Decision (user, 2026-12-14): no search outside Lean.** I built a jank-side search
    (`l/search!`, `l/search-trace!` and a Raft simulation harness) and the user rejected
    it. Property-based testing is not this project, and searching beside the model
    misses the point. **The point is the translation.** jank code is translated into
    Lean, and search and proof both happen in Lean on that model. Anything Lean cannot
    see is a gap in the translation, to be closed by translating more of the code.
    The jank-side search was removed in the next commit; §3a is rewritten accordingly.
  - Kept from that work:
    - `(l/goals t)` parses Lean's goal display into `{:case :hyps :goal}`, renamed to
      jank names (`s_add32` → `s-add32`, ✝ dropped). Tests: `src/inspect_run.jank`.
    - `(l/model f)` returns the Lean defs of `f`'s slice, or the diagnostics if the
      model fails.
    - `l/auto` now ends with `fail "l/auto: no step closed this goal …"`, so the error
      shows the goal as stated instead of grind's internals.
    - **Bug found in `l/auto`:** `simp only …; repeat' split; all_goals omega` parsed as
      `repeat' (split; all_goals omega)`. That alternative never worked, and it
      "succeeded" leaving the goal open. It is now parenthesized.
    - **Raft fixes** (real bugs, now visible to no proof yet; see below):
      - **R1, double vote:** `server.jank` persists every state change before any
        send (`start-election!`, every `handle!` branch, `submit!`,
        `submit-client!`). A crash between the send and the fsync used to forget a
        granted vote, so two leaders could be elected in one term.
      - **R8:** only a granted vote resets the election deadline.
      - **Lost committed entry:** `core/append-entries-state` truncated the follower's
        log after `prev-log-index` on every AppendEntries, so a stale heartbeat erased
        committed entries. It now deletes only on a term conflict (Raft §5.3). The
        reply's `match-index` and the commit bound stop at `last-new-index`, the last
        entry the message verified. New schema: `raft.core/last-new-index`.
    - **Translator gap found:** a function without a schema (the new
      `last-new-index`) produced unparsable Lean instead of a clear "no schema" error.
      To fix in the translator.
    - **jank loop typing** (recorded in `UPSTREAM.md`, not filed): a `loop` local
      initialized with an integer literal stays an integer, so recurring with a double
      truncates. `(loop [i 0 acc 0] … (recur (inc i) (+ acc 0.5)))` returns `0`. The
      Lean model would compute `2.0`, so this is a translation-soundness item (T7):
      model it, or reject such loops.
  - **Next (the actual work): make the translation contain what the bugs needed.**
    - None of the three Raft bugs is visible to Lean today. The cluster model has no
      disk, no crashes, and no server layer, and stale messages are only partly modeled.
    - So translate `raft.server`: atoms as state (already supported for global atoms),
      `send!` as appending to a modeled network, `persist!` as a modeled disk write,
      and a crash as resetting volatile state to the disk.
    - Then, in Lean: search the model of the **old** code (bounded `decide` over
      executions, or Plausible) and find R1 there; prove election and log safety for
      the fixed code.
  - Remaining time (224 s): 91 s of Lean checks; most of the rest is jank compiling the
    translator and test namespaces (e.g. `raft_smoke_run.jank`, a 52-line test, takes
    12 s, almost all of it compiling the Raft namespaces it requires). Next levers:
    cache jank's compiled modules, and run manifest shards in parallel.
  - T5 closed: keywords have their own Lean type, `JankKw` (`structure JankKw where
    name : String`, with `toString` giving `":a"` as `(str :a)` does in jank).
    `:keyword` and the shorthand map schemas (`:map`, `:map-map`, …) use JankKw keys. In
    code, `=` between a keyword and a string translates to `False`, as in jank. In a
    theorem it is a clear error. Two tests only passed because of the old conflation:
    `runtime-collection-destructure-keys` (stated with `"a"` keys for `{:keys [a]}`) and
    the Raft `leader_append.jank` proof (`(= (:type event) "request-vote")`,
    `(:role …) "follower"`). Both now use keywords.
  - Still to document (A5): struct field types are a *refinement* of the runtime values.
    The Raft model types `:command` as `:nat`, but runtime commands are keywords and maps.
    That is sound only for properties of code that treats the field opaquely (Raft does).
    The deep semantics (D1) removes this assumption.

---

## 1. Where things actually stand (verified 2026-12-14)

| Check | Result |
|---|---|
| `JankProve.lean` full run | exit 0, **322 s**, `ok=372 err=35`, `raft ok=180 err=0` (matches the handover) |
| The 35 errors | 14 Raft mutants (expected) + 14 intended negative tests (expected) + **7 positive tests that fail** (not expected, see O1) |
| CTest `-R jank` | passes, but it is one 4-second test of the jank backend. **It runs none of the proofs**, so it says nothing about the Raft work |
| Working tree | about 1,800 uncommitted lines across `election.jank`, `core.jank`, `SUPPORT.md` and `runtime.jank`, part staged and part unstaged (`MM`) |
| Probe runner | `/tmp/JankTry.lean` lives only in `/tmp` and will vanish on reboot |
| `sorry` / `native_decide` / `axiom` in existing proofs | none found (good) |

---

## 2. Findings: what is wrong, by severity

### 2.1 The checker accepts proofs that are not proofs (critical)

Reproduced with `/private/tmp/claude-501/s/235464513159/scratchpad/probe/soundness_probe.jank`:

| ID | Probe | Result |
|---|---|---|
| S1 | `(l/prove! False "sorry")` | `{:status :ok}` with only a *warning* "declaration uses `sorry`" |
| S2 | `(l/prove-with! "axiom jank_bad : False" False "jank_bad.elim")` | `{:status :ok}`, no diagnostics |

Cause: `JankHost.lean:95` treats a check as failed only when a diagnostic has
severity `error`. Nothing inspects the axioms the theorem depends on. It is worse
than one bad check: the host keeps a **session environment** (`sessionEnvCache`,
`JankHost.lean:96-99`) that *accumulates every successful check's declarations*. An
axiom added once stays visible to every later check in that worker.

### 2.2 The translation proves false things about real jank (critical)

These were reproduced with `/private/tmp/claude-501/s/235464513159/scratchpad/probe/map_probe.jank`
and `soundness_probe.jank`. In each case jank at runtime and the kernel-checked model disagree:

| ID | jank at runtime | What the model proves (`:ok`) | Cause |
|---|---|---|---|
| T1 | `(nil? 0)` → `false` | `(nil? 0) = true` | `runtime.jank:881-882` translates `nil?` to `x = 0` and `some?` to `x ≠ 0` |
| T2 | `(= {1 10, 2 20} {2 20, 1 10})` → `true` (maps built in different orders) | `= false` | maps are modelled as ordered association lists (`runtime.jank:5584-5596`) and `=` compares the lists structurally |
| T3 | `(first [])` → `nil` | `(first []) = 0` | nil is replaced by the type's default (also how destructuring treats empty positions: see the SUPPORT.md row) |
| T4 | `(+ 2147483647 1)` → `-2147483648` (`small_integer`), but `(+ 4294967296 1)` → `4294967297` | everything untyped is `Int32`, so `4294967296` is `0` | jank's `integer` holds `i64` (`jank/.../obj/number.hpp:72`), but `small_integer` overflow wraps at 32 bits. That looks like a **jank runtime bug**. The model matches the small case and is wrong for the large one |

`SUPPORT.md` says "Nothing is approximated silently". T1–T3 are exactly that kind of
silent approximation. **None of these touch the election-safety path** (it uses `-1`/`0`
sentinels, lookups and membership, not `nil?` or map equality). T1 does affect
`apply-committed-clients` (`core.jank:258`, `(some? (:client-id e))`), so any future
client-result theorem would be about the wrong function.

### 2.3 The test oracle hides failures (high)

O1. Pass or fail is decided by counting `:status` strings in the output ("err=35,
expected"). At least **7 of the 35 errors are positive tests of features that
SUPPORT.md marks Supported**, and they fail:
`runtime-collection-map-get`, `-map-count`, `-nested-get`, `-nested-inner`,
`-nested-assoc`, `-map-vec-get` (`src/collection_run.jank:110-216`) and
`runtime-loop-nested` (`src/loop_measure_run.jank:457`). I checked them with the committed
`runtime.jank` as well: they **were already failing before this session's changes**.
`JankProve` still exits 0 and prints `jank result: nil`.

### 2.4 The live Raft code

| ID | Severity | Where | Problem |
|---|---|---|---|
| R1 | **Safety bug: fixed 2026-12-14** (still invisible to the model; §0) | `server.jank:55-59,79` and `44-49` | `handle!` *sends* the vote reply and only then calls `persist!`. `start-election!` broadcasts before persisting its self-vote. A crash between the send and the fsync restarts the node with `voted-for` unset in that term, so it can grant a second vote and two leaders can be elected in one term. Raft requires persisting before responding. The cluster model has no crashes, so no proof can catch this |
| R2 | Spec deviation (liveness): **fixed 2026-12-14** | `core.jank:165-173` and `333-336` | `append-entries-state` and `append-response-state` raise `current-term` without resetting `voted-for`. A stale vote from an older term then blocks voting in the new term |
| R3 | Spec deviation (liveness): **fixed 2026-12-14** | `core.jank:345-358` | A vote response with a higher term is ignored instead of making the node step down |
| R4 | Hazard | `cluster.jank:7-8` | `node-at` falls back to `(new-state id [id])`, a **one-member cluster** whose quorum is 1. Any `set-node` at an unknown id creates a "phantom" node with its own peer set. The proofs need hypotheses or invariants to rule this out (see §6.2) |
| R5 | Design wart | `core.jank:111-112`, `cluster.jank`, `server.jank` | ids `0` and `-1` are sentinels. A node with id 0 can never be elected, and nothing rejects such ids at construction |
| R6 | Liveness: **fixed 2026-12-14** | `cluster.jank:110-119`, `server.jank:44-49` | A single-node cluster never elects itself, because majority is only checked when a vote response arrives |
| R7 | Dead and broken | `cluster.jank:201-202` | `leader` passes a map entry `[id state]` as a node id, so it always returns `nil`. It is unused, so delete it or rewrite it as `(first (leaders c))` |
| R8 | Liveness: **fixed 2026-12-14** | `server.jank:57-58` | The election deadline is reset even when the vote is *denied*, so a stale candidate can keep others from timing out |
| R9 | Hardening | `transport.jank:141` | Frames are parsed with `read-string`. TLS mitigates it, but use a data-only reader |
| R10 | Liveness: **fixed 2026-12-15** (found by `l/search!` on the cluster model, `catchup.jank`) | `core.jank` `append-response-state`, `server.jank` `handle!`, `cluster.jank` `deliver-append-response` | A leader's next index for a peer stayed where its election put it. A follower missing an earlier entry rejected every AppendEntries, and the leader never sent from further back, so it never caught up. Now a rejection in the leader's term backs off (past the follower's last index, at least one back, never below 1) and the leader sends again at once; a success sets next past the match |

### 2.5 The Raft model and proofs

| ID | Problem | Consequence |
|---|---|---|
| M1 | **The network is a single global FIFO queue**: `deliver-one` always delivers the head (`cluster.jank:168-185`). There is no reorder, drop, duplicate, crash or restart | Election safety proved here is much weaker than Raft's: reordering and duplication are where real bugs live. The invariants are network-agnostic, but every lemma written against `deliver-one`'s head makes a later generalization more expensive. **Generalize now** |
| M2 | **Some theorems hold only because the code enforces them**: `core/step` clamps the term with `max` (`core.jank:432-434`); `core/run` re-glues the old committed prefix and patches `voted-for` (`core.jank:449-460`). Neither function is called by the server or the cluster: grep shows only proofs and mutation tests use them | "Committed-prefix preservation: Supported", "Vote stability: Supported" and "term monotonicity proved" are true of a wrapper nobody runs, and say little about the protocol |
| M3 | **`have-theorem` pastes the whole lemma proof in again at every use** (`jank2lean.jank:255`). Proofs compose by nesting: `start-election-log-faithful` re-proves set-node-LF, record-vote-LF and enqueue-all-LF inline (`election.jank:8497-8499`) | Cost grows with the depth of the proof tree. The final at-most-one-leader theorem would re-elaborate most of the 9,143-line file inside one proof. **This blocks the final composition**, and it is why `require`-ing election proofs takes about 90 s |
| M4 | Invariant statements are spelled out in full again and again: log-faithful is written out about 15 times (`election.jank:1187-1580`) | The file is unreadable, edits drift between copies, and the terms are large |
| M5 | Each invariant has its own run-fuel induction that takes the others as hypotheses but does not return them (`election.jank:7673-8000`) | N inductions, and the composition is still missing. One bundled invariant needs one induction |
| M6 | `HANDOVER.md`'s "ASP, NP, VSP" are not defined anywhere in the repo | Interpreted in §6.2 as all-same-peers, nodup-peers and votes-subset-peers |
| M7 | Stale or unreadable SUPPORT.md rows: "cluster state is still a heterogeneous map" (but `ClusterState` is typed now); the "Raft vote log" row is about 1,900 characters of changelog | The matrix no longer tells the reader the truth at a glance |

### 2.6 Infrastructure speed

| ID | Problem |
|---|---|
| P1 | Every check re-translates its dependency slice and re-elaborates all of it (structures, defs, the well-founded `run-fuel` and its equation lemmas) inside a fresh `namespace JankCheckN` (`runtime.jank:5834-5850`). The session env then *keeps* every copy, so memory and lookup cost grow as the run goes on |
| P2 | The result cache is an in-memory atom (`runtime.jank:5370`), so every `JankProve` run re-checks all 407 theorems |
| P3 | `JankProve` runs sequentially, even though `check-many!` (`runtime.jank:5880`) already supports parallel workers |
| P4 | `require`-ing a proof namespace *runs* its proofs, because the checks are top-level `println` forms. A probe that needs one lemma statement pays about 90 s |

---

## 3. Principles from here on

1. **A green check must be a sound check.** Every `:ok` comes with an axiom report.
   The default policy allows only `propext`, `Classical.choice` and `Quot.sound`.
2. **When the model is unsure, reject; never approximate.** Each difference between the
   runtime and the model is a soundness bug with a regression test.
3. **Expected outcomes are data.** Every check declares `:expect :ok` or `:expect :error`.
   The runner fails (non-zero exit) on any mismatch.
4. **Test before proving.** Every invariant also exists as an executable jank
   predicate, and it is run on thousands of random executions before anyone writes a proof of it.
5. **Prove once, reuse by name.** No proof is elaborated more than once per session.
6. **Prove things about the code that runs.** Protocol theorems target the handlers and
   cluster actions that the server and simulator actually execute, not wrappers that
   enforce the property.

---

## 3a. The core workflow: state it once, search it, then prove it

The point of all this is **finding real, tricky bugs in real jank code**. A failed
proof is *not* by itself a bug. It means one of four things: (1) the property is
false, which is a real bug; (2) the property is true but the invariant is not
inductive, so a stronger one is needed (the most common case); (3) the statement is
wrong or missing a hypothesis; or (4) the model or tactic is at fault. Conversely, a
successful proof only excludes bugs the model can express (R1 passes every proof
because the model has no crashes). So every property goes through the same loop:

1. **State it once** as a `defthm`/`deflemma` over the live functions.
2. **Translate the code it is about.** jank2lean builds the Lean model from the real
   code. Search and proof only see what the model contains. So when a class of bug
   (I/O ordering, crashes, nil, overflow) is missing from the model, the fix is to
   translate more of the code faithfully, not to test beside it.
3. **Search in Lean, on the model (finds bugs).** Use Lean's own tools: `decide` or
   evaluation over bounded inputs and bounded executions of the model, and Plausible
   for random inputs. A counterexample in a faithful model is a real bug in the code.
4. **Search one step from any invariant state (finds missing invariants)**, also in
   Lean: a counterexample to inductiveness shows which fact the invariant is missing.
5. **Prove it.** The kernel proof covers every size and every execution length.
6. **Mutate it.** Mutants of the code must make the search find a counterexample *and*
   make the proof fail. That shows the property is not vacuous.

**Decided (user, 2026-12-14): no search outside Lean.** No property-based testing or
simulation harness in jank. Runtime behavior enters the project only through the
translation, and the conformance tests that check the translation (such as
`int_conformance_run.jank`).

---

## 4. Track A: soundness (do first; small)

### A1. Axiom audit in the host (closes S1 and S2)
- In `JankHost.lean` `jankElabHost`, after `Lean.Elab.process`, look up
  `<ns>.jank_proved` in `newEnv`. If it is missing, return `error`. Otherwise run
  `Lean.collectAxioms` and return the list as `:axioms` in the EDN response.
- Status is `error` if any diagnostic is an error, **or** a warning mentions `sorry`,
  **or** the axioms include something outside the allowed set (`sorryAx`, any user axiom,
  `Lean.ofReduceBool` from `native_decide`/`bv_decide`, …).
- Add an opt-in `:trust #{:native}` for `native_decide`/`bv_decide`, reported in
  the result and listed in SUPPORT.md as an assumption.
- Only commit `newEnv` to `sessionEnvCache` when the status is `ok` under the new rule.
- Regression tests (expect `:error`): the S1 and S2 probes, plus `(l/tactics (l/sorry))`
  if the DSL can express it.
- **Exit:** S1 and S2 return `:error`, and the full manifest is unchanged otherwise.

### A2. Close the translation holes (T1–T4)
- **nil.** Add a schema type `[:maybe T]` that becomes `Option T`. `nil?` and `some?`
  translate only on `Option`. On any other type they are a translation `:error`
  ("nil? on non-nilable value"). Struct fields that can be absent (`:client-id` on
  entries, message fields per message type) become `[:maybe …]`.
- **Empty access.** `first`, `nth`, `get` without a default, and destructuring of
  absent positions return `Option` in the model, or are rejected. Remove "empty
  positions use the type default instead of nil" from the supported surface.
- **Map and set equality.** Translate `=` on `[:map …]`/`[:set …]` to an extensional,
  decidable equality (`jank_map_eqv`: same key set, same value per key), with lemmas
  that `jank_assoc`, `jank_dissoc` and `jank_update` respect it. Until that lands, reject `=` on
  maps and sets. Iteration order over maps (`keys`, `seq`, `reduce` over a map) is
  *unspecified* in jank (array-map vs hash-map). Either reject order-dependent folds or
  translate them so that the proof must hold for every order (an order-oracle parameter).
- **Integers.** Model jank's semantics as they are, including the `small_integer`
  32-bit wrap (decided; done for width schemas, T6). Nothing is reported upstream. Then
  model untyped integers to match exactly. Until then, untyped
  arithmetic is accepted only where the result is provably in range (generate the side
  condition), or with an explicit schema.
- **Exit:** each of T1–T4 has a probe that now fails to prove the false statement, and
  the old probes live in `src/soundness_run.jank` with `:expect :error`.

### A3. Differential testing of the translation (finds the next T5 before a user does)
- For each `defschema`'d function in the corpus: generate random inputs from the
  schema types, run the jank function, evaluate the Lean model (the host already
  links `evalConst`, `kernel.cpp:64`), and compare after encoding. Run a few hundred cases
  per function.
- Report a mismatch as a soundness bug, minimized to a counterexample.
- **Exit:** runs in the manifest, and covers `raft.core`, `raft.cluster`, fsdb and the
  collection, loop and try corpora.

### A4. A real test oracle (fixes O1)
- `l/check!` / `l/expect-error!` record `{:name :expect :status :elapsed-ms :axioms}`.
  `JankProve` prints a summary and exits with status 1 when anything is unexpected
  (`IO.Process.exit`).
- Triage the 7 hidden failures: fix the map `get`/`count` and nested-map translation and
  the nested `with-measure-proof` loop, or downgrade their SUPPORT.md rows *today*.
- **Exit:** `JankProve` exits non-zero on any unexpected status, and there are 0 unexpected.

### A5. Document what is trusted
Add a short "Trusted base" section to SUPPORT.md listing the Lean kernel, the
translator (backed by A3's tests), the jank runtime, `defcpp-raw` models,
`defstruct-model` layouts, and the ghost `:vote-log`. Each proof result already carries `:assumptions`;
add `:axioms`.

---

## 5. Track B: speed

Measure first: make `:elapsed-ms` part of every printed result and write
`target/proof-times.csv`. Every later step reports before and after numbers from it.

### B1. Lemma library (fixes M3; a prerequisite for the final Raft theorem)
- `(l/deflemma name stmt proof)` registers a lemma, and `(l/lemma name)` refers to one inside
  proofs. A lemma is checked once as a named Lean `theorem`. Consumers reference it by
  name and never re-elaborate it.
- **Stage 1 (pure jank, no C++):** for each check, emit the transitive set of lemmas
  it uses as `theorem` declarations in the existing `context` slot. That slot already sits after the
  model defs and before `jank_proved` (`runtime.jank:5834-5838`). Cost becomes linear: each
  lemma is elaborated once per consuming check and never nested.
- **Stage 2 (session reuse):** the host env already persists across checks (§2.1).
  Emit model structures and defs under **content-addressed names** (Merkle hash of
  the def and its dependencies), and skip any declaration already present in the env.
  Emit lemmas under stable names (`JankLemma.<ns>.<name>_<hash>`). After that, a
  lemma is elaborated **once per session**, and a model def too. Lemmas compose
  across checks because the structures (`RaftState`, `ClusterState`) are the *same* Lean
  types and not per-check copies.
- **Stage 3 (across processes):** write the content-addressed model and lemma library
  out as a Lean module and compile it to `.olean` (`prove-with-imports!` already
  imports oleans), keyed by hash, so a fresh `JankProve` starts with everything
  unchanged already checked.
- Soundness is unchanged: every declaration is kernel-checked once in the environment
  where it is used, and A1's audit covers transitively used lemmas.

### B2. `l/defprop`: named predicates instead of pasted statements (fixes M4)
- `(l/defprop log-faithful [c] …)` emits `def LogFaithful (c : ClusterState) : Prop := …`
  through the same content-addressed path. Statements become
  `(l/implies (log-faithful c) (log-faithful (raft.cluster/enqueue c m)))`.
- Proofs unfold it deliberately (`simp only [LogFaithful]` / `intro`), which also
  gives smaller terms and faster elaboration.
- Cheaper interim option: let `deftheorem` parameters take *forms*, not only
  symbols. `theorem-symbol` throws today (`jank2lean.jank:221-228`). Watch binder capture:
  use binder names that cannot clash.

### B3. Side-effect-free proof namespaces plus a parallel runner (fixes P3 and P4)
- Split `election.jank` (9,143 lines) into `raft/proof/election/{props,node,lf,lu,ve,
  topology,bundle,safety}.jank`. These files contain only `defprop`/`deflemma`
  registrations and no checks run on `require`.
- `src/raft/proof/run.jank` (currently 2 lines) checks the registered lemmas through
  `check-many!` in dependency order, with as many workers as memory allows, and asserts the
  expected statuses.
- A probe can then `require` any statement instantly.

### B4. Persistent result cache (fixes P2)
Store a content-addressed result cache on disk. The key is the hash of the Lean toolchain commit,
`libjank_embed.dylib`, the imports and the generated source. Locally, `JankProve` then only re-checks what
changed. CI and pre-commit runs use `--no-cache` for a full, from-scratch check.

### B5. A dev loop measured in seconds
- Move `/tmp/JankTry.lean` to `tools/JankTry.lean` and add `./prove.sh <files…>`.
- A persistent session: use the existing nREPL (`JankNRepl.lean`) as the main way to
  re-check one lemma. With B1 stage 2, re-checking one lemma costs only that lemma.
- Proof style: `simp only [...]` with explicit lemma sets, no unbounded `simp` on
  large structures, an explicit `maxHeartbeats` per check, and no `decide` over long concrete
  traces (prove the general theorem and instantiate it).

**Exit for Track B:** full manifest under about 60 s warm (cached) and well under the
current 322 s cold. Re-checking one Raft lemma takes under 10 s, and the final safety
theorem checks in a single run without timeouts. Set exact targets after the first
measurement in B0.

---

## 6. Track C: Raft election safety, redesigned

**Direction (user, 2026-12-14).** The Raft code is a real library that real
applications can use: real transport, a durable log, crash recovery, a clean API.
The proofs are taken *from that code*, not from a model written beside it. The
hand-written network in `raft.cluster` let three real server bugs (R1, R8, the lost
committed entry) pass every proof, because the server, its I/O order and crashes were
never translated. So the target is the translated `raft.server` with its I/O
boundaries modeled (§6.4). The translator features this needs are generic (G1–G4 in
§6.4), so any jank codebase with atoms and I/O can use them.

### 6.1 Target theorems (precise)

Here `exec` is a new **live** cluster function (also used by tests) that folds a
vector of actions over a cluster:
`[:elect i] [:deliver k] [:drop k] [:dup k] [:crash i] [:recover i] [:restart i] [:client i cmd]`.

- **T-state.** `Inv ids c → role (node c i) = :leader → role (node c j) = :leader →
  current-term i = current-term j → i = j`.
- **T-reach.** `GoodIds ids → ∀ actions, Inv ids (exec (new-cluster ids) actions)`.
  Every finite execution is covered, without an inductive reachability relation,
  because the proof is a list induction over `actions`.
- **T-history** (Raft's real Election Safety, like `elections` in raft.tla). Define the ghost
  helpers `voters-for log t cand` and `elected? ids log t cand := majority? ids
  (voters-for log t cand)`. Prove:
  1. `Inv → leader i → elected? ids (:vote-log c) (term i) i`;
  2. `:vote-log (exec c (as ++ bs))` extends `:vote-log (exec c as)` (the log is append-only);
  3. `elected?` is monotone under log extension;
  4. `LU log → elected? … t i → elected? … t j → i = j`.
  Conclusion: a leader of term t at *any* point in an execution and a leader of
  term t at *any later* point are the same node.
- **Corollaries** for `run`, `elect!` and `replicate!`.
- **Ghost non-interference:** `nodes` and `messages` after any action do not depend on
  `:vote-log`. This makes it a legitimate history variable and not part of the
  protocol.
- `GoodIds ids := Nodup ids ∧ 0 ∉ ids ∧ -1 ∉ ids` (from R5).

### 6.2 One bundled invariant (fixes M5 and M6)

`Inv ids c` is the conjunction below. Each conjunct is a `defprop` **and** an executable jank
predicate (`raft.proof.inv/…?`) used in §6.5.

| Name | Statement | Status |
|---|---|---|
| NI | `∀ (k,s) ∈ nodes c, id s = k` | proved through run-fuel |
| KeysIn | `∀ (k,s) ∈ nodes c, k ∈ ids` (no phantom nodes, R4) | new |
| PeersEq ("ASP") | `∀ i ∈ ids, peers (node c i) = ids` | new |
| VotesIn ("VSP") | `∀ i ∈ ids, ∀ v ∈ votes (node c i), v ∈ ids` | new |
| MsgIn | `∀ m ∈ events ++ messages, from m ∈ ids ∧ to m ∈ ids` | new |
| ML | `∀ m ∈ events ++ messages, response-logged? log m` (restate today's fold form as membership; it is order-independent, which deliver-at, drop and dup need) | proved (fold form) |
| VE | candidate or leader `i`: `∀ v ∈ votes i, vote-for? log (term i) v i` | proved through run-fuel |
| LF | log-faithful (current statement) | partial |
| LU | log-unicity | `record-vote` only |
| LeaderOK | `role (node c i) = :leader → i ∈ ids ∧ majority? ids (votes (node c i))` | new (pieces exist: `leader-has-majority`, `become-leader-majority`) |

"NP" (nodup peers) is not an invariant: it is `Nodup ids` in `GoodIds`, because peers never change.

How T-state follows: LeaderOK gives majorities `Qi, Qj ⊆ ids` (VotesIn). The majority
intersection theorem (`votes.jank:224`, to be restated as a `deflemma`) gives `v ∈ Qi ∩ Qj`. VE
gives `vote-for? log T v i` and `vote-for? log T v j`. LU gives `i = j`. Prove it by contradiction
on `i ≠ j`, which makes the two sets disjoint, so no classical reasoning is needed beyond the decidable equality of `Int32`.

### 6.3 Change the code first, then prove (so proofs aren't redone)

In this order, each change with a runtime regression test and, where relevant, a
mutation pair:

1. **R1 (done 2026-12-14):** `server.jank` persists every state change before any send
   (`start-election!`, every `handle!` branch, `submit!`, `submit-client!`).
2. **R2 (done 2026-12-14):** reset `voted-for` to `-1` whenever a handler raises the term
   (`append-entries-state`, `append-response-state`). `append-response-state` also ignores
   a response from an older term (it could advance `match` from a stale success).
3. **R3 (done 2026-12-14):** a vote response with a higher term makes the node step down
   (term ← t, follower, `voted-for -1`). The check lives in `handle-vote-response`
   (`step-down`), so `vote-response-state` and its lemmas keep their shape.
4. **R5:** `new-cluster` and `new-server` reject ids `0` and `-1` (or `GoodIds` is only a
   documented precondition, if the user prefers no change).
5. **R6 (done 2026-12-14):** `core/start-election` becomes leader at once when its own vote
   is a majority; `server/start-election!` then sends heartbeats instead of vote requests.
6. **R7:** delete or rewrite `cluster/leader`. **R8 (done 2026-12-14):** only a granted vote
   resets the deadline (`reset-deadline!`).
7. **M2:** delete the repairs in `core/run` and `core/step` (the `restore-prefix`
   and `voted-for` patch, and the `max` clamp), or keep the functions but prove the repairs are no-ops and
   restate the SUPPORT.md rows as wrapper properties. Recommendation: delete them, and
   let the Log Matching / Leader Completeness track (Track E) earn those rows honestly.

Effect on the 180 existing Raft proofs: the term and vote handlers change shape. Re-run
and repair them in this phase. The VE and NI proofs mostly see `role` and `id`, so they
should be robust.

### 6.4 Translate the server, with its I/O modeled (fixes M1); do this before new lemmas

The model must contain what the known bugs need: the order of sends and disk writes,
crashes at any point, and stale or reordered messages. That means translating
`raft.server` itself. Four generic translator features, each with tests on small
programs before Raft uses it:

- **G1. Var models (`defmodel`). Done 2026-12-14** (`var_model_run`): `(l/defmodel v m)`;
  the latest registration wins; `(l/models)` lists them. Conformance tests per model are
  still to do.
- *G1 as first planned:* **Var models (`defmodel`).** `(l/defmodel raft.server/send! model-fn)` makes the
  translator use `model-fn`'s body wherever `send!` is called, like `with-redefs` but in
  the translation. It generalizes `defcpp-raw` (raw C++ only) to any var. A model is an
  assumption, so each one gets a conformance test against the live boundary, the way
  `int_conformance_run` checks the integer model. Common models ship with jank2lean:
  files (`spit`/`slurp`), printing, the clock.
- **G2. Effects as events. Done 2026-12-14** for global atoms (`var_model_run`): a model
  that appends to a global atom puts the event in `JankState`, and statements can talk
  about effect order. Server-level events wait on G3.
- *G2 as first planned:* **Effects as events.** A modeled effect appends an event (`[:send to msg]`,
  `[:persist id state]`) to the threaded state instead of being erased as unit (as
  `prove-with-effects!` does today). Statements can then talk about effect order:
  "no vote reply leaves before the vote is on disk".
- **G3. Done 2026-12-15** (`atom_ref_run`, `doseq_state_run`, `kw_case_run`): an atom held
  in a value is a `JankRef T` into `heap_T : List T` in `JankState`. Its type comes from
  `[:atom T]` schemas or from where it is passed. A non-escaping let-bound local
  atom stays a plain value. The same work added stateful `doseq` (a fold), keyword `case`
  (exact `if` chain), statement-position branches of different types, and typed
  arguments/initial values. `raft.server/handle!` now translates from its own code
  (`raft.proof.world`), and R1 is proved at the server for vote and AppendEntries replies
  (`server_proofs`).
- *G3 as first planned:* **Atoms reachable from arguments.** Global `def` atoms are threaded today.
  `raft.server` keeps its atoms in the server map (`(:state server)`), the usual
  component style in Clojure. The translator must thread atoms that are reached
  through a map argument.
- **G4. Crashes.** Atoms are memory; modeled durable state (the disk events) survives.
  A crash action resets a server's atoms to their constructor values and restores
  from its last persisted state. A crash can happen between any two effects.

Then `exec` (§6.1) folds actions over a world of translated servers:
`[:tick i] [:deliver k] [:drop k] [:dup k] [:crash i] [:client i cmd]`, where
`[:deliver k]` runs the real `handle!` on the k-th in-flight message. Out-of-range
indices are no-ops. `raft.cluster` stays only while existing proofs use it; the
election and log theorems are restated over `exec` on the server.

### 6.5 Search the model in Lean before proving

Before writing lemmas, Lean searches the model for counterexamples to `Inv` and to
the target theorems: evaluate them over every action vector up to a small bound
(`decide`, or compiled evaluation for speed), then Plausible for longer random
vectors. Nothing runs outside Lean.

Acceptance test for the model, with the old code as mutants:
- old `handle!` (send before persist): Lean finds two leaders in one term (R1);
- old `append-entries-state` (truncate after `prev-log-index`): Lean finds a
  committed entry being replaced;
- the fixed code: no counterexample within the bound.

If the model cannot exhibit these two bugs, it is still missing something, and no
proof over it should be trusted for this bug class.

**Status 2026-12-15.** `l/search!` evaluates a statement on candidate values in Lean
(an `#eval` over the translated model). Both mutants are found, at the level of one
handler call:
- send before persist (`server_proofs`): the vote reply leaves while the disk still
  holds the old term and vote. Reaching *two leaders in one term* from this also
  needs a crash and restart between send and persist, which is G4.
- truncating AppendEntries (`log_proofs`): a follower with four entries, three
  committed, keeps one after a stale heartbeat.
The fixed code has no counterexample on the same domains, and both properties are
proved for it: R1 for vote and AppendEntries replies (`server_proofs`), and follower
log safety (`raft-log-safety`). Log safety says that on a contiguous, non-negative log,
an AppendEntries whose entries follow `prev-log-index` and conflict with nothing removes no entry.
Its proof, with every list fact about `entry-at` and `merge-log`, is jank (`src/raft/proof/log_safety.jank`).

The node level of G4 is done (`crash.jank`): one server runs any sequence of
deliveries and election timeouts, and may crash after any prefix of a handler's
I/O, restarting from its disk. The search finds the send-first mutant voting twice
in one term (crash after the reply, before the persist). For the real code,
crash-safe voting is proved over every state, sequence and crash point
(`raft-crash-vote-safety`, `src/raft/proof/crash_safety.jank`): each persist extends the disk's
(term, vote), and each send carries only votes already on disk. The proof is
jank: what the broadcasts do to the world (`l/reset-in`), a lemma per handler
and per action, then the node invariant through any run (`l/reduce-preserves`).

Clients are in both models: a node also runs the real `submit!`, so logs grow, and
every proof above holds with client commands in the runs. The search on the cluster
then found R10 (a follower behind a new leader never caught up): the run in
`catchup.jank` reaches node 3 getting the entry only after the fix.

The cluster level is done for election (`servers.jank`): nodes running the real
server code, a network of every message ever sent (loss, duplication and
reordering), crashes anywhere. T-state holds for the real code
(`raft-servers-election-safety`, `servers_safety.jank`): two leaders of one term
are one node. The search finds two leaders in one term with the send-first
mutant. This replaces the plan's raft.cluster `exec` route for T-state: the proof
is about raft.server, which applications run, not the simulation. T-history
holds too (`raft-servers-election-safety-history`): a leader of a term after any
actions and one of that term after any more actions are one node. Each node only
moves forward: its disk extends, and every vote it sends later is no older than
its disk's term and, in that term, for its disk's candidate.

Then log safety on the same cluster (clients are in it), in this order. All six are
done, every proof jank lemmas over the real code:

1. **One sender of AppendEntries per term: done** (`raft-servers-one-sender-per-term`).
   Only a leader sends AppendEntries, and a leader voted for itself in its term, so
   an AppendEntries from c in term t counts as c's vote for c in t (`crash/vote-of`),
   and the node invariant says a candidate or leader voted for itself (`SelfVoted`).
   Every AppendEntries on the network is from a node a majority elected in its term
   (`ElectedIn`); two such majorities meet at a voter whose sent votes agree.
2. **Entries of term t come from the leader of t: done, in jank** (`raft-servers-unique-entries`,
   `raft.proof.entries-safety/cluster-unique-entries`). Two entries with the same term and index, in any log or
   message, are the same entry. Every entry anywhere has a maker: the node elected in
   its term, whose disk, while in that term, leads and holds the entry (`Made`). Two
   nodes elected in one term are one node (`elected_unique`): a candidate's own vote
   is on the network as the RequestVote a voter granted (`GrantEv`), or the cluster
   has one node. A leader keeps leading and keeps its log through its term, because
   nothing is sent to its own sender (`NoSelf`) and only it sends AppendEntries in
   its term. `SendOk` gained the clauses this needs (entries from the disk's log,
   granted votes answer a delivered RequestVote, no message to oneself), and
   `SelfVoted` says a candidate's term is past 0. Indices are `:i32` and a leader
   appends at `(inc last-index)`, so the theorem is for runs shorter than i32max
   actions (each action makes at most one entry).
3. **Log Matching: done, in jank** (`raft-servers-log-matching`,
   `raft.proof.logmatch-safety/cluster-log-matching`). Two nodes' logs that hold
   an entry with the same index and term hold the same entries up to it
   (`logs-match?`, over node memories). Every log is contiguous from index 0
   (`contig-from?`, positions read with `nth`), so `entry-at`, the leader's
   next-index filter and the follower's conflict cut are positions. A link is an
   index, its term and the term right before, in a log or an AppendEntries (its
   entries, plus its first entry and its prev entry: `log-link?`, `msg-link?`). A
   follower merges only after its prev check passes, so the merged log stays
   contiguous and its links are the old log's or the message's (`merge-links`,
   through the conflict cut); a leader's AppendEntries is a run of its log right
   after the prev entry (`append-msg-frag`, `append-msg-links`); a client command
   makes one fresh link, whose index and term are new (`es/fresh-old-of`). So an
   index and term fix the term before them everywhere (`match-inv?`), and two logs
   that agree at a position agree below it (`match-down`); with step 2 the entries
   are the same. The four Lean files these proofs started as are gone: every Raft
   proof is jank lemmas over the real code. `SendOk` gained a clause: a message carries no entries
   or is the disk's own `append_msg` for its receiver. Runs shorter than i32max
   actions, as in step 2. The send-first mutant breaks it (`l/search!`,
   `raft-servers-search-matching-send-first`).
4. **Leader Append-Only: done, in jank** (`raft-servers-leader-append-only`,
   `raft.proof.entries-safety/cluster-leader-append-only`). A node that leads
   one term after some actions and after more actions still holds every entry of its
   log from the first point. A leader merges nothing and keeps leading while its term
   stays (`leader_keeps_of`, lifted out of the step-2 proof), so it is past the term
   or still leads it holding the log (`KeepsFrom`, `run_from_keeps`). It does not hang
   on the persist order, so `l/search!` finds nothing with either order.
5. **State Machine Safety: done, in jank** (`raft-servers-state-machine-safety`,
   `raft.proof.commit-safety/cluster-state-machine-safety`): two nodes hold the same
   entries up to the smaller of their commit indices (`commits-agree?`). The send-first
   mutant breaks it (two leaders of term 1 commit different commands at index 1, both
   acked by the third node); `l/search!` finds that run. The proof goes through
   **Leader Completeness**, which is about history. The network already keeps acks
   and votes; past leaders' logs are a ghost in the invariant (`∃ G : Nat → List
   Entry`, term T's leader's log, live while it leads T, frozen after), so the code
   stays as it is. `commit-inv?` has thirteen clauses:
   - `ghost-ok?`, `ghost-led?`, `leaders-ghost?`: the ghost is well formed and led.
   - `chains?`: every log is a chain of ghosts.
   - `sent-ok?`: every AppendEntries is cut from G of its term.
   - `acks-ok?`: answers stay inside that log.
   - "Committed" is a majority of acks; "blocked" is a majority past T that never
     acked. The two exclude each other (`committed-not-blocked`).
   - `kept?`: an acker holds what it acked, or the position is blocked.
   - `complete?`: for T < U, G U holds each position of term T, or it is blocked.
   - `granted-ok?`: a granted vote passes what the voter acked to its candidate.
   - `asked-ok?`: a RequestVote carries its candidate's last entry.
   - `matches-ok?`: a leader's match map has only acked values.
   - `commits-ok?`: a log up to its commit index is a committed prefix of some G T.
   - `terms-ok?`: a message's term is at most its sender's.

   A cluster step leaves the nodes or moves one (`step-nodes-view`, `moving?`); the
   new ghost is `ghost-after` the moved node's state, an extension of the old one.
   The lemmas a move needs:
   - A blocked position stays blocked: a term with a ghost has one elected node,
     so the only new ack is the moved node's answer, in its new term (`mv-blocked`).
   - A leader's new commit index is its commit candidate, which a quorum of its
     match map reaches: itself and peers that acked, a majority (`quorum-committed`).
   - A follower's merge keeps what was committed (`commit-agrees-later`).
   - A new leader holds what was acked, by its voters: x itself, or a voter whose
     vote passed it on (`mv-new-leader-complete`).
   - A vote goes only to a candidate at least as up to date, whose log then holds
     what the voter held (`up-to-date-holds`).

   Runs shorter than i32max actions, as in step 2.
6. **Leader Completeness: done, in jank** (`raft-servers-leader-completeness`,
   `raft.proof.commit-safety/cluster-leader-completeness`): a leader holds every
   node's retained log up to its commit index, for each node of its term or an
   earlier one (`leaders-complete?`). It follows from the step-5 invariant: a
   commit index is a committed prefix of G u for some u at most the node's term,
   and `complete?` puts a committed position of G u in G of every later term,
   the leader's log (`leader-holds-commits`). The send-first mutant breaks it
   (each leader of term 1 lacks the other's committed command); `l/search!` finds
   that run. These are Raft's five safety properties, all proved for the real
   `raft.server`.
7. **Snapshot Safety and Raft §7 `InstallSnapshot`: done, in jank** (`raft-servers-snapshot-safety`,
   `raft.proof.commit-safety/cluster-snapshot-safety`): fixed repeated compaction
   in `raft.core/compact!` (previously dropped commands between compactions and
   could lose deduplication state), added `committed-commands-vec`, and implemented
   full Raft §7 `InstallSnapshot` (`handle-install-snapshot`, Step 6 keep-suffix vs.
   replace, and `cluster/replicate-msg` switching to `install-snapshot-msg` when a
   follower falls behind `snapshot-index`). Extended `commit-inv?` with a per-node
   full uncompacted log ghost `L : Int32 → List Entry` plus `snaps-ok?` and
   `snap-sent-ok?` (fifteen clauses total), and re-proved Election Safety, One
   Sender per Term, Unique Entries, Leader Append-Only, Log Matching, Leader
   Completeness, State Machine Safety, Snapshot Safety, Client Deduplication,
   Client-Result Agreement, and Bounded Liveness over the real `raft.server`
   across compaction, `InstallSnapshot`, and crashes.
8. **Dynamic Membership Safety and Bounded Liveness (Ongaro PhD §4.1 + 2015 erratum): done, in jank**
   (`src/raft/proof/membership.jank`, `membership_safety.jank`, `membership_liveness.jank`):
   single-server `add-peer!` / `remove-peer!` changes replicated as log config
   entries, with `active-config` rollback on conflict, `:snapshot-config`
   propagation through compaction and `InstallSnapshot`, active-peer filtering
   of votes/matches, and the 2015 current-term-commit guard (`can-change-config?`).
   Proving the dynamic invariant also caught and fixed two subtle real-code bugs
   (`core/advance-commit` allowing commits under an uncommitted configuration's
   quorum, and `core/compact!` overwriting `:snapshot-config` with `[]` when a
   log had no config entries yet). All six dynamic safety properties
   (`raft-dyn-election-safety`, `raft-dyn-one-sender`, `raft-dyn-log-matching`,
   `raft-dyn-leader-completeness`, `raft-dyn-state-machine-safety`,
   `raft-dyn-commands-safety`) and both bounded membership liveness properties
   (`raft-dyn-remove-peer-liveness` in `<= 3M + 6` actions, `raft-dyn-add-peer-liveness`
   in `<= 4N + 6` actions) are machine-checked over the real `raft.server` using
   only Lean's standard three axioms.

### 6.6 Proof steps (each is a `deflemma`; the numbers are dependency order)

1. **Node-level `Benign s s'` relation** (a `defprop` over `RaftState` only, so it is cheap to check):
   same `id` and `peers`; `term s ≤ term s'`; same term with an existing vote implies the same `voted-for`;
   `role s' = :leader` implies (`role s = :leader` ∧ same term ∧ same `votes`); and
   `votes s' ⊆ votes s`.
   Prove `Benign` for `request-vote-state` (term-le and same-vote are already done),
   `append-entries-state`, `commit-clients`, `append-response-state` (through
   `advance-commit`; the fields are projections of `assoc`, so `simp` should close them without touching the folds),
   `append-command` and the `restart` reset.
   Two special cases: `vote-response-state` may promote to leader *with*
   `majority? (peers s) (votes s')` and adds exactly `from` to the votes.
   `become-candidate` strictly raises the term and sets `votes [id]`.
2. **One generic lift:** `Inv`-parts of `c` + `Benign (node c k) s` + `k ∈ ids` give
   `Inv`-parts of `set-node c k s` (extends today's `set-node-log-faithful`).
3. **Vote-log frame lemmas:** `:vote-log` is unchanged by `deliver-append`,
   `deliver-append-response`, `deliver-vote-response`, `enqueue`, `enqueue-all` and
   `set-node`. That makes LU immediate for those handlers.
4. **LU for the two writers.** `deliver-request-vote` uses LF at `set-node c to s`
   (from step 2) plus `record-vote-log-unicity`. `start-election` does the same after
   `set-node-record-vote-commute`.
5. **MsgIn and ML for every enqueue:** a reply's `from` is `id target = to msg` (node-id
   lemma) and its `to` is `from msg`. Request-vote and append messages go to peers, which equal `ids`.
6. **Per action:** `Inv → Inv (deliver-msg …)`, then `start-election` (with `i ∈ ids`),
   `drop-at`, `dup-at`, `crash`, `recover`, `restart` and `client`.
7. **Base and induction:** `GoodIds ids → Inv ids (new-cluster ids)` (the reduce-assoc lookup
   lemma), then a single list induction over `exec` (T-reach), and the single run-fuel induction for
   `run`.
8. **T-state, then T-history, then the corollaries.**

### 6.7 Mutants for the final theorems

Each mutant must make some lemma in the chain fail, which shows the theorem is not vacuous:
- drop the `(or (= voted-for -1) (= voted-for cand))` guard;
- count raw votes instead of `distinct-votes` in `majority?`;
- `quorum = (quot n 2)` without `inc`;
- `vote-response-eligible?` without the term-equality check;
- `become-candidate` without incrementing the term;
- `deliver-request-vote` granting without `from = candidate-id`.

Equivalent mutants (for example removing R2's reset, which only makes voting stricter)
should be documented as "safety-neutral", not mistaken for a passing mutation test.

### 6.8 Done means
T-state, T-reach, T-history and the corollaries are `:ok`, with axioms ⊆ the allowed set.
All mutants are `:error`, the Lean search finds R1 and the lost committed entry on
their mutants (§6.5), and SUPPORT.md "Election safety" is Supported with its scope
stated: *the translated `raft.server` under `exec`'s actions (tick, deliver, drop,
dup, crash, client), with `send!`/`persist!` modeled by conformance-tested models
(G1); the real transport and fsync are the trusted boundary*.

---

## 7. Track D: proving every kind of jank program

Today every construct needs custom string codegen into a *typed shallow* model. That
gives good proof ergonomics for code with schemas, but it can never reach "every
program", and it is where T1–T4 came from. The fix is a two-level design:

**D1. A reference semantics for the whole analyzer IR (a deep embedding).**
- A Lean `JankValue` type: nil, bool, integer (per jank's real semantics, A2),
  big integer, ratio, double, char, string, keyword, symbol, list, vector,
  map and set (extensional equality), fn closure, var, atom ref, and opaque C++ handle.
- A fuel-indexed interpreter `eval : IR → Env → M (JankValue)` whose monad `M` carries
  a heap (atoms and volatiles), the dynamic environment, exceptions, an IO trace plus an
  input oracle, and oracles for time and randomness.
- Every analyzer-IR node gets a case, so **every program has a meaning**; "unsupported"
  shrinks to IR the analyzer itself cannot produce. Partiality is explicit through fuel.

**D2. Keep the typed shallow translation as the fast path, and justify it.**
- First, through A3's differential tests against D1 as well as against the runtime.
- Then make it **proof-producing** (in the style of CakeML's translator certificates): for
  each translated function, generate
  `∀ args, fuel ≥ bound → eval (ir f) (encode args) = pure (encode (f_shallow args))`
  and discharge it automatically with a `simp` set over the interpreter's equations. Start with the
  first-order fragment (`raft.core` and `raft.cluster` are ideal).
- A user proves things about the shallow model, and the certificate carries the result over to the real IR.

**D3. Coverage ladder.** Each rung is a SUPPORT.md row that becomes Supported in both
semantics:
1. nil and `Option`, maps and sets with extensional equality (A2);
2. first-class functions and closures; protocols and multimethods (dispatch tables in
   D1, a closed sum type in the shallow model); `defrecord`/`deftype` (maps with a type tag);
3. lazy sequences (fuel or finite-prefix semantics);
4. atoms, volatiles and dynamic vars in the heap monad (partly done shallowly);
5. **IO as traces**: properties are statements about the trace. The first real target is R1:
   "every granted vote reply the server sends is preceded by a persist of a state with
   `voted-for = candidate`", proved about `server.jank/handle!`;
6. time and randomness as oracles: properties are quantified over every oracle;
7. concurrency (futures, agents, refs/STM, threads) as an interleaving semantics with a
   scheduler oracle: properties hold for every schedule, and the Raft servers become
   threads;
8. C++: keep explicit `defcpp-raw` assumptions; add a heap and ownership model for pointers
   (needed for double-free and use-after-free).

**D4. Automation.** This Lean (4.38.0-pre) has `grind`, so expose `l/grind` and
`l/omega`. Treat `bv_decide`/`native_decide` as opt-in `:trust #{:native}` (A1). Better goal
display (SUPPORT.md tooling row) means unsolved goals with jank names mapped back.

---

## 7a. Track F: a Clojure-style, REPL-first API

The current API grew around `println` + `select-keys`. Redesign it as data and
inspectable values, in the Clojure way. The existing names can stay as thin aliases
during migration.

- **Theorems are values.** `(l/defthm name stmt proof)` defines a var holding
  `{:name :stmt :proof :status :axioms :assumptions :deps :goals :elapsed-ms}` and
  registers it without running it. `(l/check! #'name)` (or `(l/check! 'ns)` for a
  whole namespace) runs it, in parallel and cached. Results print as one line of
  summary (`#thm[raft-election-safety :ok 3.2s axioms=3 deps=41]`) and `tap>` as data.
- **See what's missing.**
  - `(l/goals #'t)`: the unsolved goals, with hypotheses and target *rendered back in
    jank names* (`raft_cluster_node c i` → `(raft.cluster/node c i)`), as data and pretty-printed.
  - `(l/steps #'t)`: the goal state before and after every tactic, taken from Lean's info trees
    (`TacticInfo` goalsBefore/goalsAfter). The host returns it as EDN.
  - `(l/explain #'t)`: goals, plus the result of a Lean-side search of the model (§3a),
    plus a hint (missing hypothesis, non-inductive invariant, or real counterexample).
- **Try things interactively.** `(l/at #'t 3)` returns the goal state after step 3;
  `(l/try #'t 3 '(l/simp raft.cluster/node))` runs one tactic there and shows the
  new goals without re-checking the whole proof (this needs a host session that keeps
  `Tactic.SavedState`). The CIDER/nREPL middleware shows goals inline, like Lean's InfoView.
- **Inspect the model.** `(l/model 'raft.core/step)` shows the Lean that a jank
  function becomes, with its assumptions. `(l/lean #'t)` shows the full generated
  source. `(l/diff-model f)` shows what changed in the model after an edit.
- **Navigate the proof graph.** `(l/deps #'t)` and `(l/users #'t)` list lemma
  dependencies; `(l/status 'raft.proof.election)` returns a table of every theorem
  with its status and time; `(l/stale)` lists theorems whose code slice changed
  since they last passed (the watch machinery already exists).
- **Search is first-class, in Lean.** `(l/search #'t)` asks Lean to search the model
  (§3a: bounded `decide`/evaluation, Plausible). A counterexample comes back as jank
  data in jank names.
- **One statement language for tests and proofs.** The statement DSL runs as a
  jank predicate (for search and runtime assertions) and as a Lean proposition.

### 7a.1 Statement and proof language

- **Schema types in binders.** `(l/forall [x :u32] …)` takes the same type vocabulary as
  `defschema`. Writing Lean names (`UInt32`, `"List Entry"`) in theorems goes away, and
  so does stating a type twice.
- **Plain jank in statements.** `=`, `not=`, `<`, `and`, `or`, `not` and `let` are
  accepted directly in statements (with the T2b polarity rules). `l/eq`/`l/neq` stay as aliases.
  `let` names an intermediate value once (`(let [s' (raft.core/step s e)] …)`), instead of
  repeating the call.
- **`l/implies` with several hypotheses.** `(l/implies h1 h2 h3 concl)` replaces nested
  `implies`.
- **A library of statement helpers** with their lemmas proved once: `l/prefix?`, `l/subset?`,
  `l/unique?`, `l/sorted?` and similar. These replace hand-written `exists` witnesses such as
  `(exists [suffix "List Entry"] (= log' (into log suffix)))`.
- **Lemma signatures (done).** `deflemma`/`defthm` take `defschema`'s signature,
  `[[x Node] [x-in (l/in? x nodes)]]` (a pair whose second element is a form is a named
  hypothesis), then the conclusion, then one options map `{:proof […] :uses […]}`. The
  signature's names are in scope when the proof starts, so the leading `l/intro` and the
  forall/implies nesting go. A whole statement still works in place of a signature and a
  conclusion. Binding forms inside statements (`l/forall`, `l/exists`, `l/obtain`) stay
  flat, like `let`. Keyword options after the statement are refused with the map form.
- **`:by l/auto` is the default.** It tries `rfl` → `decide` → `simp` with the slice's
  definitions → `omega` → `grind`, and reports which step closed the goal. You write
  tactics only where automation stops.
- **`:uses [lemma …]`** refers to proved lemmas by name (B1), replacing `have-theorem`
  inlining.
- **`(l/cases-on expr)`** splits on every value of a keyword-valued field, such as
  `(:type e)`, with named branches. The cases come from the `case`/`cond` in the code. This
  replaces nested `by-cases-with` pyramids.
- **Every name is a binder or a var (done).** A statement or proof names only what it
  binds or what a var declares; anything else is refused at translation ("unresolved
  name X"), so a typo or a stale Lean name never reaches Lean as a fresh variable.
  - Lean library names are `jank2lean/deflean` vars in `lean.*` namespaces (`lean.list`
    required `:as List` gives `List/mem-append`). Loading one asks Lean for it: a name
    Lean lacks, or deprecates, fails there, with Lean's replacement. `(doc List/mem-append)`
    is Lean's statement.
  - Field notation is a call on a var: `(And/left h)`, `(Iff/mp h x)`; `(.left h)` is refused.
  - Model types are vars (`defstruct-model` defines them; `lean.core` has `Nat`, `Int32`,
    `Bool`, `Prop`); an unknown binder type is refused with the namespace it was looked up in.
  - The proof syntax `by`, `<-`, `?_` and `l/unfold-eq` are documented `jank2lean` vars.
  - Checks: `src/names_run.jank` (each refusal and its reason).
  - Making names concrete found translator bugs that silently produced wrong-but-accepted
    names before: hypotheses introduced by `by-cases`, `all-goals`, `then`/`first-of`/
    `try-step` and by `fn` binders around `?_` holes were not tracked; typed `fn*` params
    did not see earlier params; a proof built by a function in one namespace was
    translated against another's names.
- **Failure output, in this order.** (1) A counterexample from search, if one is found
  (§3a). (2) Which branches were proved, e.g. `5/6 branches`. (3) The unsolved goals in jank names.

### 7a.2 Before and after

Simple case (today: `src/int32_run.jank`):

```clojure
;; before
(defn add32 [x] (+ x 1))
(jl/defschema add32 [[x :u32]] :u32)
(println "runtime-int32:"
  (:status (jl/prove!
             (jl/forall [x UInt32] (jl/eq (add32 x) (+ x 1)))
             (jl/tactics (jl/intro x) (jl/rfl)))))

;; after
(l/defthm add32-adds-one
  [[x :u32]]
  (= (add32 x) (+ x 1))
  {:by l/auto})
(l/check! #'add32-adds-one)
;=> #thm[add32-adds-one :ok 0.12s]

;; a false claim: search answers first, in jank terms
(l/defthm add32-grows [[x :u32]] (> (add32 x) x))
(l/check! #'add32-grows)
;=> #thm[add32-grows :failed 0.3s]
;   counterexample: x = 4294967295  →  (add32 x) = 0
;   unproved goal:  x : u32  ⊢  (> (+ x 1) x)
```

Complex case (today: `src/raft/proof/leader_append.jank`, a hand-nested pyramid of
about 60 lines, and `proofs.jank` around line 362):

```clojure
;; after
(l/defthm leader-append-only
  "A leader that stays leader in the same term only extends its log."
  [[s RaftState] [e RaftEvent]]
  (let [s' (raft.core/step s e)]
    (l/implies (= (:role s) :leader)
               (= (:role s') :leader)
               (= (:current-term s') (:current-term s))
      (l/prefix? (:log s) (:log s'))))
  {:uses [append-entries-steps-down]
   :by   [(l/cases-on (:type e))
          (l/unfold raft.core/step)
          l/auto]})

(l/search #'leader-append-only)   ; Lean searches the model
;=> no counterexample in executions of depth ≤ 8
(l/check! #'leader-append-only)
;=> #thm[leader-append-only :failed 4.1s — 5/6 branches proved]
(l/goals #'leader-append-only)
;=> [{:branch :client-append
;     :hyps   [(= (:role s) :leader) …]
;     :goal   (l/prefix? (:log s) (conj (:log s) (raft.core/entry …)))}]
(l/try #'leader-append-only :client-append '(l/simp l/prefix-conj))
;=> no goals ✓
```

### 7a.3 The engineer's mental model (put this in the README)

| Prover concept | What it is to an engineer | API |
|---|---|---|
| Theorem | A test that covers all inputs, not a few examples | `defthm` |
| Search before proof | Lean looks for a counterexample in the model of your code | `search` |
| Unsolved goal | The failing assertion: what is left to show, in your own names | `goals` |
| Tactic steps | A debugger for the proof: step, inspect, try a fix | `steps`, `at`, `try` |
| The model | What the prover thinks your function is (like viewing compiled output), with its assumptions | `model` |
| Proof status | A test runner or CI table; only changed slices are re-checked | `status`, `stale` |
| Lemma | A helper function: write it once, reuse it everywhere | `:uses` |

### 7a.4 One API for engineers and agents, with Lean's full power

The same functions serve a person at the REPL and an AI agent driving a session.
Nothing in the friendly layer removes power.

**For agents (and for scripts and CI):**
- **Everything is data.** Every call returns EDN with stable keys (JSON on request). The
  pretty `#thm[…]` line is only the printed form. Nobody parses text.
- **A failure taxonomy to branch on.** `:reason` is one of `:counterexample`,
  `:unsolved-goals`, `:unsupported` (with the construct), `:soundness` (which rule),
  `:type-error`, `:timeout`, `:bad-statement`. Each comes with `:hint` and, where
  possible, `:location` (jank file and line) for the code or statement at fault.
- **Cheap, bounded steps.** `l/try` (one tactic at one goal) and `l/goals` cost
  milliseconds once the host keeps tactic states. Every call takes `:timeout-ms`/
  `:heartbeats`, so an agent never hangs. Fast iteration matters even more for agents,
  which make many attempts.
- **The same surface over the wire.** The existing `jank2lean/nrepl.jank`, plus an MCP
  server exposing `check`, `goals`, `try`, `search`, `model` and `status` as tools.
  `tools/prove.sh` stays the batch entry point. One implementation behind all three.
- **Deterministic.** Results are content-addressed (B1/B4), and a counterexample is
  data that can be re-checked in Lean.

**Full power (no ceiling):**
- **Escape hatches stay first-class.** Raw Lean tactic strings, raw Lean
  definitions and lemmas, `prove-with-imports!` (Mathlib or any library), and
  `l/raw-tactic`. A user can always drop to plain Lean.
- **Nothing is magic.** `l/auto`, `cases-on`, `prefix?` and the rest are jank macros and
  functions that lower to ordinary Lean. `(l/lean #'t)` shows exactly what was checked.
  Users and agents can write their own tactics as jank macros, which is ordinary Clojure.
- **Soundness does not depend on the layer.** The A1 audit (axioms, `sorry`, kernel
  checking) runs on everything, escape hatches included. Power never weakens what
  `:ok` means.

Acceptance: the two "after" examples above run as written, as tests in the manifest,
with the expected-results oracle covering their printed summaries. They are the first
two entries of the README.

Order:
1. With B1 (lemma library): `defthm`, `check!`, `status`, `:uses`. Also the 7a.1
   statement items that are translator-only: schema types in binders, plain `=`/`let` in
   statements, multi-hypothesis `implies`, `:by l/auto`.
2. Next, because they are cheap and use data we already have: `goals`, `model`, and
   `cases-on`.
3. Then Lean-side `search` (§3a), the statement helper library (`prefix?` and similar),
   and counterexample-first failure output.
4. After the host keeps tactic states: `steps`, `at`, `try`.
5. CIDER overlays last.

Migrate Raft's `leader_append.jank` to the new form as the first real user.

---

## 8. Track E: the rest of SUPPORT.md

"Make every row Supported" needs a reachable definition. Introduce **Out of scope (by
design)** as a terminal status for rows that are correct to reject. Proposed triage:

| Row(s) | Target | Track |
|---|---|---|
| Runtime namespace manipulation; dynamic `eval`/`require`; `recur` through `try` (jank rejects it) | Out of scope (by design) | none |
| Exact semantics of `defcpp-raw`; arbitrary FFI | Assumption (by design), stated in the trusted base | A5 |
| Source fallback | Deprecate once D1 covers all IR | D1 |
| Protocols/multimethods; `defrecord`/`deftype`/`reify`; user datatypes | Supported | D3.2 |
| Unannotated loops; general recursion termination | Supported (fuel in D1; measures for the shallow model) | D1, D2 |
| Floating point | Supported for IEEE operations through Lean `Float` semantics, with stated assumptions | D3 |
| Heap identity / pointers / `cpp_new` / RAII | Supported in the heap model | D3.8 |
| Concurrency; network; time and randomness | Supported as traces and oracles | D3.5–7 |
| Arbitrary tactic scripts; SMT | Supported (`l/raw-tactic` with the audit; `grind`) | D4 |
| Election safety | Supported | C |
| Log matching → Leader completeness → State-machine safety | Supported and proved for the real `raft.server` cluster (`raft-servers-log-matching`, `raft-servers-leader-completeness`, `raft-servers-state-machine-safety`); same `Inv` method, adding log invariants (Log Matching, prefix-commit, leader completeness) | after C |
| Membership changes (single-server §4.1) | Supported and proved for the real `raft.server` cluster: 6 dynamic safety theorems (`membership_safety.jank`) and 2 bounded liveness theorems (`membership_liveness.jank`) | done |
| Liveness | Bounded liveness proved for all valid cluster sizes over the real `raft.server` — static election/commit/all-commit (`liveness.jank`) and dynamic add-peer/remove-peer (`membership_liveness.jank`); fairness over scheduler oracles remains roadmap | D3.7 |
| Production hardening | Nightly soak of the real library and Elle checks on its histories (runtime tests of the library, not a substitute for §6.5) | ongoing |
| Arbitrary real projects | Follows from D1 and D2 | D |

---

## 9. Order of work (milestones)

| Milestone | Contents | Exit |
|---|---|---|
| **M0** (first session) | Checkpoint commit (user's call); `tools/JankTry.lean`; A4 oracle; A1 axiom audit; timing CSV | Non-zero exit on unexpected status; the S1 and S2 probes are `:error`; baseline times recorded |
| **M1** | Fix or downgrade the 7 hidden failures; A2 policy rejections for T1–T3; A5 | 0 unexpected; T-probes are `:error` |
| **M2** | B1 stages 1–2 (lemma library, content-addressed model); B2 `defprop`; B3 split and parallel runner | Re-checking one lemma takes under 10 s; full run time measurably below 322 s |
| **M3** | §6.3 code fixes; §6.4 G1–G4 and the translated server; §6.5 Lean search | Lean finds R1 and the lost committed entry on their mutants, nothing on the fixed code; existing Raft proofs repaired |
| **M4** | §6.6 proofs; §6.7 mutants; SUPPORT.md and README updates (fix M7, restate M2 rows) | §6.8 met |
| **M5** | B1 stage 3 (oleans), B4 disk cache; A3 differential testing | Warm full run about 60 s; A3 in the manifest |
| **M6+** | Track D (D1 → D2 on `raft.core` → D3 ladder); Track E Raft rows | Rows move to Supported one at a time, each with tests and mutants |

Do not skip ahead: M2 is what makes M4 feasible, and M3 is what makes M4 worth proving.

---

## 10. Decisions needed from you

1. **Commit a checkpoint now?** About 1,800 lines of uncommitted proof work (staged and unstaged mixed).
2. **Change the live Raft code?** R1 is a genuine safety bug and I recommend fixing it now.
   R2, R3, R5–R8 and M2 are spec or liveness fixes. Recommendation: all of them, in M3.
3. ~~Report T4 (`small_integer` overflow wrapping at 32 bits) to jank upstream?~~
   Answered (2026-12-14): no. Nothing is filed to jank; model it as it is (T6).
4. **Accept "Out of scope (by design)" as a terminal status** for the rows in §8?
5. **Is the D1/D2 two-level architecture the direction you want** for "every kind of jank
   program"? It is the largest investment here and the only one that reaches that goal
   soundly.

---

## 11. Next Steps (post-dynamic-Raft)

With all static and dynamic Raft consensus safety and bounded liveness properties
proved over the real `raft.core` / `raft.cluster` / `raft.server` (528 checks,
`unexpected=0`, standard Lean axioms only), the remaining work splits into three
concrete tracks:

### 11.1 Production Raft hardening & infrastructure proofs — **Done**
1. **Checksummed incremental WAL & atomic snapshots — Done** (`src/raft/wal.jank`, `src/raft/durable.jank`, `src/raft/storage.jank`, `src/raft/proof/storage_safety.jank`):
   - IEEE CRC32 framing, incremental `wal/diff-records` WAL records, atomic `write` → `fsync` → `rename` → `fsync(dir)` snapshots, and WAL truncation on snapshot compaction.
   - Six machine-checked theorems (`wal-frame-roundtrip`, `wal-corrupt-rejected`, `wal-torn-tail-ignored`, `wal-append-crash-recovery`, `wal-vote-term-crash-safety`, `posix-disk-crash-safety`) + Lean-side `l/search!` corruption mutants + real `/tmp` disk-corruption runtime tests (`raft_durable_run.jank`).
2. **Hardened non-blocking transport & bounded wire codec — Done** (`src/raft/tcp.jank`, `src/raft/tls.jank`, `src/raft/transport.jank`, `src/raft/wire.jank`, `src/raft/proof/transport_safety.jank`):
   - Replaced `EAGAIN` busy-loops with `poll()` + bounded connect/send timeouts, enforced 4 MiB `MAX_FRAME_BYTES` caps on TCP/mTLS send and receive, added safe EDN parsing, recipient binding on accepted sockets, and dead-socket eviction with reconnect backoff.
   - Six machine-checked theorems (`wire-envelope-roundtrip`, `wire-oversized-rejected`, `wire-forged-token-rejected`, `wire-spoofed-sender-rejected`, `wire-spoofed-recipient-rejected`, `transport-auth-dispatch-safety`) + Lean-side `l/search!` forged-token and oversized-frame mutant checks.
3. **Production protocol features & full-stack fault soak — Done** (`src/raft/protocol.jank`, `src/raft/sm.jank`, `src/raft/server.jank`, `src/raft/proof/prod_features_safety.jank`, `src/raft_prod_soak.jank`):
   - Added `PreVote` (Ongaro PhD §9.6), `ReadIndex` (Ongaro PhD §6.4), chunked `InstallSnapshot` streaming (`:offset`/`:done`), and a deterministic KV state machine (`raft.sm`), all wired into `raft.server` without breaking any existing consensus proofs.
   - Six machine-checked theorems (`prevote-preserves-term-and-vote`, `prevote-liveness`, `read-index-requires-current-term-commit`, `chunked-snapshot-reassembly-safety`, `kv-sm-put-get-roundtrip`, `kv-sm-prefix-determinism`) + Lean-side `l/search!` mutant checks + real mTLS + WAL + crash-recovery + Elle soak (`raft_prod_soak.jank`).
   - Note: upgrading core log indices from `:i32` to `:i64` remains optional future work if clusters need $> 2^{31}-1$ actions per run.

### 11.2 Composable Environment & Fault Model Library — **Done**
Implemented in `src/jank2lean/env.jank` and verified end-to-end in `src/raft/proof/env_demo.jank`:
- **Presets & combinators:** `ideal`, `lossy-network`, `crash-stop`, `adversarial`, `with-drops`, `with-reordering`, `with-crashes`, `with-disk-faults`, `with-auth-faults`, `with-elle`, `compose`.
- **Subsumption & monotonicity:** `env-preset-hierarchy` and `env-trace-admissible-monotone` prove any safety property verified under `adversarial` automatically holds for every weaker or user-composed fault profile.
- **Built-in Elle rw-register linearizability oracle:** `elle-replay-sound`, `raft-kv-cross-node-linearizable`, and `raft-readindex-kv-linearizable` prove end-to-end Raft KV linearizability across crashes, snapshots, dynamic membership changes, and ReadIndex reads, paired with Lean-side `l/search!` stale-read falsification.

### 11.3 `jank2lean` Platform Polish, Speed & Language Coverage — **Done**
1. **Portable packaging & Clojars publication (`packages/jank2lean/`, `packages/raft/`) — Done:**
   - Parameterized `build-dylib.sh` (`JANK_DIR`, `LEAN_DIR`, `LEAN_SRC_DIR`, `LLVM_PREFIX`, `LLVM_CELLAR`, `HOMEBREW_PREFIX`, `SDKROOT`) with local defaults.
   - Standalone Clojars-ready packages with `deps.edn`, `project.edn`, `pom.xml`, `build-package.sh`, and quickstart docs:
     - `io.github.jankifier/jank2lean` (`jank2lean-0.1.0.jar`: `jank2lean`, `jank2lean.env`, `jank2lean.stdlib`, `lean.*` prelude + portable Lean host + quickstart template; binds `Init`/`Std`/`Mathlib` directly via `deflean :imports`).
     - `io.github.jankifier/raft` (`raft-0.1.0.jar` with zero runtime Lean dependency + optional `raft-proofs-0.1.0.jar`).
2. **Fast CI & caching — Done:**
   - Content-addressed on-disk check cache in `JankHost.lean` (`target/lean-cache/checks/`, exact byte-equality verified on `.key` + `.edn`, bypassed with `--no-cache`).
   - Parallel shard runner (`tools/prove-parallel.py`, invoked via `./tools/prove-all.sh --jobs N`) reading `JankProve.lean` as single source of truth and running 12 dependency-preserving shards concurrently across CPU cores. Verified 100% green (`checks=593 ok=534 error=59 values=248 known-failures=0 unexpected=0`, `wall_seconds=273.7`, `exit=0`, only Lean's standard axioms `[propext Classical.choice Quot.sound]`, zero `sorry`).
3. **Translator ergonomics, soundness & language coverage — Done:**
   - Upgraded `jank2lean` translator directly: `->` Clojure identifier sanitization (`_to_`), `matches` keyword escaping, `@[simp] theorem jank_big_lit_nat` (raw 64-bit `Nat` literals in `omega`), `l/grind` first-class tactic, and reusable `jank2lean.stdlib` map laws.
   - Closed **T7 (`UPSTREAM.md` #2)** loop-local float truncation soundness hole in `ir-loop` (`src/lang_coverage_run.jank` verifies `:error` rejection + polymorphic tagged record dispatch with `l/grind`).
   - Added **unbounded weak-fairness liveness proofs** (`src/raft/proof/fairness_liveness.jank`: `fairness-eventual-election`, `fairness-partition-heal-commit`, and non-vacuity/necessity proof `fairness-non-vacuous-and-necessary`).

### 11.4 Binary Codec & Provable Performance — **Done**
1. **Zero-EDN Binary Wire & WAL Codec — Done** (`src/raft/bin.jank`, `src/raft/codec.jank`, `src/raft/proof/codec_safety.jank`):
   - Replaced all `pr-str`/`read-string` on the wire (`transport.jank`) and WAL/snapshots (`durable.jank`) with deterministic big-endian binary TLV + IEEE CRC32 framing (`raft.bin`).
   - 10 machine-checked Lean 4 theorems + 2 `l/search!` mutant checks proving byte-level u32/u64/entry/RPC/WAL round-trips, exact byte-size formulas (VoteReq 38B, VoteResp 23B, AppendResp 31B, AppendReq $50 + 24|\text{entries}|$B, WAL vote 18B, commit 14B, entry 30B), malformed/truncated/bad-magic rejection, and single-pass $O(L)$ linear-time decode progress (`24` bytes/step).
2. **Algorithmic Hot-Path Upgrades & Equivalence Proofs — Done** (`src/raft/fast.jank`, `src/raft/tcp.jank`, `src/raft/transport.jank`, `src/raft/proof/perf_bounds.jank`):
   - Proved $O(1)$ indexed `fast/entry-at-fast` equivalent to $O(N)$ `core/entry-at` on contiguous logs (`entry-at-fast-equiv`).
   - Proved $O(N + M)$ `fast/merge-log-fast` equivalent to `core/merge-log` on non-overlapping appends (`merge-log-fast-equiv-single`).
   - Upgraded `tcp.jank` + `transport.jank` to single-syscall batched POSIX `poll()` with user-space buffer draining.
   - Proved zero-write bounds for `ReadIndex` and `PreVote` (`read-index-and-prevote-zero-writes`) and bounded RPC fanout $\le |\text{peers}| - 1$ (`broadcast-fanout-bound`).
3. **Native Microbenchmarks — Done** (`src/raft_bench.jank`):
   - Exercises live binary RPC encode/decode (`428` bytes/frame), $O(1)$ `entry-at-fast` on 500-entry logs, binary WAL appends/scans, and Prometheus metrics rendering.

### 11.5 Operational Raft Features & Multi-Process Chaos — **Done**
1. **64-bit Overflow-Free Index Helper & Operational Extensions — Done** (`src/raft/ops.jank`, `src/raft/server.jank`, `src/raft/proof/ops_safety.jank`):
   - `next-index-64` proved strictly increasing across `2^31 - 1 -> 2^31` and all signed 64-bit indices (`index64-no-32bit-wrap`).
   - Leadership transfer (`TimeoutNow`, Ongaro PhD §3.10) proved for vote safety (`timeout-now-vote-safety`) and 3-node transfer liveness (`timeout-now-liveness`), plus non-member mutant check.
   - Non-voting learner nodes proved for quorum invariance and caught-up §4.1 promotion (`learner-quorum-and-promotion-safety`).
   - Batched appends (`append-batch-safety`) and optimistic `AppendEntries` pipelining (`pipeline-preserves-safety-fields`).
2. **Production Ops Tooling & Real 3-OS-Process `SIGKILL` Chaos — Done** (`src/raft/metrics.jank`, `src/raft/cli.jank`, `src/raft_cli_main.jank`, `tools/raft-multiprocess-chaos.sh`):
   - Prometheus metrics (`render-prometheus`), JSON structured event logging, standalone OS-process node runner with Raft §8 leader no-op commit on election.
   - Live 3-OS-process chaos test (`./tools/raft-multiprocess-chaos.sh`) over real localhost binary TCP + cluster auth + binary CRC32 WAL: commits 3 KV writes, sends real `kill -9` (`SIGKILL`) to the leader, injects torn binary bytes into its WAL, restarts it, and verifies all 3 OS processes converge to identical committed logs and KV state (`PASS` in 42s; also caught and fixed two real OS-level bugs: nanosecond-vs-millisecond `default-clock`/`backoff` units and `poll()` vs user-space read-buffer starvation).

---

## 12. Real C++ Layer Verification, Transport/Storage Boundary & Full Server-Ext Proofs — **Done**

Auditing the C++ FFI boundary (`bin.jank`, `tcp.jank`, `durable.jank`, `tls.jank`) and remaining unproved server/transport code uncovered concrete gaps and real C++ bugs (writer handle leak on throw in `bin/encode-frame`, `FIN` dropping an already-buffered frame + pipelined-frame buffer overflow kill + partial-header `poll()` busy-spin in `raft_tcp_recv`/`raft_tcp_poll_ready`, `SSL_free` double-free & `SSL_CTX*` leaks in `tls.jank`, overflow-prone bounds checks & default-inserting reader lookups in `bin.jank`).

### 12.1 Upgrade `jank2lean`'s Libclang C++ AST Translator — **Done** (`kernel.cpp`, `src/jank2lean/runtime.jank`)
- Upgraded `lean_kernel::cpp_raw_structs()` from single-expression `token_expr` to a recursive libclang AST-to-sexp translator handling:
  - Recursive binary/unary operators (`+`, `-`, `*`, `/`, `%`, `<`, `<=`, `>`, `>=`, `==`, `!=`, `&&`, `||`, `!`, unary `-`), ternary `?:`, casts, parens, hex/integer/bool literals, and canonical fixed-width C++ integer types (`int32_t`, `uint32_t`, `int64_t`, `uint64_t`, `size_t`).
  - `if/else`, sequential early-return guard clauses (`if (c) return r; ...`), and local `const` variable declarations (`let`).
  - Resilient shadow parsing across `g_cpp_raw` blocks containing OS/OpenSSL/jank `#include` headers, plus recursive `Bool` leaf wrapping and `@[simp]` C++ struct method emission in `runtime.jank`.

### 12.2 Real C++ Struct Proofs + Bug Fixes + C++ Mutants — **Done** (`bin.jank`, `tcp.jank`, `durable.jank`, `tls.jank`, `src/raft/proof/cpp_safety.jank`)
- Extracted core C++ framing, bounds, durability, and mTLS state machines into real C++ `struct`s (`namespace raft_cpp`) compiled and called directly by `raft.bin`, `raft.tcp`, `raft.durable`, and `raft.tls` (zero model/code split), and proved all 6 theorems directly in Lean 4 from the real C++ source:
  1. **`raft_cpp::BinFrameGuard` & `raft_cpp::BinReaderBounds`** (`bin.jank`): `cpp-bin-header-reject-safety`, `cpp-bin-wal-scan-progress` (strict forward progress + zero 32-bit overflow + in-bounds), `cpp-bin-reader-bounds-safety` (overflow-safe `n <= size - pos`, sticky error, exact `ok_eof`), plus `raft_bw_abort` `catch` leak fix.
  2. **`raft_cpp::TcpFramer`** (`tcp.jank`): `cpp-tcp-framer-safety` (no Bug #12 starvation, no Bug #14 partial-header busy-spin, `FIN` delivers buffered complete frames before close, zero/oversized frames rejected).
  3. **`raft_cpp::AtomicWritePhase`** (`durable.jank`): `cpp-durable-atomic-write-safety` (requires all 4 steps `wrote_all ∧ fsynced_tmp ∧ renamed ∧ fsynced_dir`; pre-rename failures unlink `.tmp`).
  4. **`raft_cpp::TlsConnGuard`** (`tls.jank`): `cpp-tls-conn-guard-safety` (mandatory mTLS handshake + peer verification, no Bug #15 `SSL_free` double-free, buffered frame drain after `ZERO_RETURN`).
  5. **4 C++ Mutation Tests:** `cpp-mutant-bug12-fails`, `cpp-mutant-bug14-fin-fails`, `cpp-mutant-bug15-double-free-fails`, `cpp-mutant-bin-nomagic-fails` all verified `:error`.

### 12.3 Pure-Jank Transport, Full Multi-Entry `merge-log-fast`, and `raft.server/handle-ext!` Proofs — **Done**
- **Transport runtime & extended server crash-safety (`src/raft/proof/server_ext_safety.jank`):** proved `transport-backoff-bounded` (`[10, 500]` ms & monotone for all `fails >= 1`), `server-ext-prevote-crash-safety`, `server-ext-timeout-now-crash-safety`, `server-ext-snapshot-chunk-safety`, and `server-ext-promote-and-batch-safety`.
- **Full multi-entry `merge-log-fast` (`src/raft/proof/perf_bounds.jank`):** proved `merge-log-fast-equiv-multi` by full induction over arbitrary-length strictly-increasing `es : [:vec Entry]`.
- **Pure proof namespaces on load:** refactored all 28 `src/raft/proof/*.jank` library namespaces so loading them executes zero Lean checks or `println` calls (explicit `defn run-checks!` + `(comment (run-checks!))` + `*_run.jank` runners), cutting parallel suite wall time significantly.

---

## 13. Idiomatic Clojure-First Proof Ergonomics & Stronger Automation — **Done**

Auditing the proof suites exposed recurring accidental verbosity: redundant 0-arg `defclaim` wrappers separated from their `defthm` + manual `(l/intro ...)`, repeated 7-field `(= (:k s2) (:k s))` conjunctions, manual `by-cases` + `simp` where Lean's `simp; grind` closes automatically, and missing REPL-first helpers (`check-ns!`, `try-prove`).

### 13.1 Clojure-Native Proof DSL Upgrades — **Done** (`src/jank2lean.jank`, `src/jank2lean/runtime.jank`)
- **Single canonical syntax (zero fallbacks):** strict vector-pair signatures `[[s RaftState] [peer :i32] [h (pred s)]]` everywhere (`defschema`, `defthm`, `deflemma`, `defprop`, `defspec`, `defclaim`, `try-prove`) and a single optional trailing options map `{:proof [...] :by ... :uses [...]}` (composable Clojure data; omitted when default `l/auto` closes the goal). Flat `[x :nat]` signatures, `:given`/`:when`, and flattened `:proof`/`:by`/`:uses` keyword options are rejected (`lemma-keyword-options = :refused`, `lemma-flat-sig = :refused`).
- **Typed universal `defclaim`** accepting canonical vector-pair binders `[[x :nat] [y :nat]]` directly (or `[meta-params] [[x :nat] ...]` for parameterized/mutant claims), eliminating `l/forall` boilerplate.
- **Statement combinators** `l/same-fields` (`(l/same-fields s2 s [:current-term :voted-for ...])`) and `l/fields=` (`(l/fields= s {:role :leader :current-term t})`) expanded cleanly across all theorem/claim/search forms.
- **Stronger `l/auto` & `l/grind-with`:** upgraded `l/auto` with `(simp [unfold...]; grind)` and `(simp [unfold...]; omega)` so routine preservation/C++/guard theorems prove automatically with **zero tactic boilerplate**; added `(l/grind-with fn1 fn2 ...)` for targeted unfold hints.
- **REPL helpers:** `(l/check-ns!)` / `(l/check-ns! 'ns)` to check all `defthm`s in a namespace in declaration order from the REPL, and `(l/try-prove [[x :nat]] ...)` for instant unnamed one-liner verification.

### 13.2 Refactor Modern Proof Suites & Verify — **Done**
- Refactored `ops_safety.jank`, `cpp_safety.jank`, `server_ext_safety.jank`, `transport_safety.jank`, `codec_safety.jank`, `perf_bounds.jank`, `storage_safety.jank`, `prod_features_safety.jank`, `fairness_liveness.jank`, and `lang_coverage_run.jank` to the canonical vector-pair + options-map syntax — eliminating 400+ lines of proof boilerplate (all 10+ real C++ theorems/mutants and routine Raft preservation theorems now require **zero** manual proof tactics).

---

## 14. Real C++ Bitwise/CRC32/Codec Proofs, Live Bug Fixes (#16–#18), Aux Raft Modules & Track A3 Differential Conformance — **Done**

A full-codebase audit of every `.jank`, `.cpp`, and `.lean` file uncovered three live production bugs (#16–#18), an unproved C++ bitwise/codec/CRC32 layer, unproved auxiliary Raft namespaces, and Track A3 (automated differential conformance of the translator):

### 14.1 Live Production Bug Fixes & Portable C++ Host — **Done**
- **Bug #16 (`src/raft/cli.jank`, `src/raft/server.jank`):** `cli.jank` instantiated `server/new-server` without a persist callback and called `storage/persist-delta!` *after* `server/tick!` and `server/receive!` had already transmitted RPCs over TCP (live R1 crash-before-persist double-vote window), and `raft_write_text_atomic` renamed `.tmp` without `fsync`. Fixed by adding optional `:persist-fn` to `server/new-server`/`server/persist!`, wiring `cli.jank` to persist synchronously before every TCP send, and `fsync`ing status writes.
- **Bug #17 (`src/raft/tls.jank`):** `raft_tls_poll` did not wire `raft_cpp::TlsConnGuard` into `SSL_read`/`SSL_write`, did not check `SSL_get_verify_result(ssl) == X509_V_OK`, did not stop reading once a complete frame was buffered (pipelined-frame overflow kill), and short-circuited on `c.failed` before draining remaining buffered frames after `SSL_ERROR_ZERO_RETURN`. Fixed by wiring `TlsConnGuard` (including overflow-safe `can_queue_out`), checking `X509_V_OK`, stopping reads once a frame is complete, and draining buffered frames cleanly on `ZERO_RETURN`.
- **Bug #18 (`src/raft/ops.jank`, caught live by Track A3 differential conformance!):** `raft.ops/next-index-64` used `(+ idx 1)`, which on live jank hits UPSTREAM.md #1 (`small_integer + small_integer` 32-bit wrap) and returns `-2147483648` at `2147483647` instead of `2147483648`. Fixed to `(inc idx)` (which uses `unchecked_inc` / 64-bit widening) and confirmed bit-exact against Lean's `:nat` model in `diff_conformance_run.jank`.
- **`kernel.cpp`, `jank_embed.cpp` & `runtime.jank`:** removed duplicate use-after-move push in `kernel.cpp`, added C++ bitwise operators (`&`, `|`, `^`, `~`, `<<`, `>>`) + unsigned width handling + 64-bit C++ wrapping arithmetic (`:cpp? true`) + 16 zero-sorry bitwise prelude bridge lemmas (`jank_band_zero`, `jank_band_63`, `jank_band_255`, `jank_ushr_*`, `jank_shl_*`, `jank_bor_*`), and parameterized `jank_embed.cpp` include/module paths via build-time defines / environment variables.

### 14.2 Real C++ Bit-Level Codecs, Branchless IEEE CRC32 & Send Budget Proofs (`bin.jank`, `durable.jank`, `tcp.jank`, `tls.jank`, `cpp_safety.jank`) — **Done**
- Extracted compiled C++ structs called directly by live code: `raft_cpp::BigEndianCodec` (`pack_u16`, `u16_b0`, `u16_b1`, `pack_u32`, `u32_b0..b3`), `raft_cpp::Crc32BitStep` (`branchless_step`, `spec_step`), `raft_cpp::TlsConnGuard::can_queue_out`, and `raft_cpp::SendBudget`.
- Proved directly from the real C++ ASTs in Lean 4 (all 17/17 checks verified):
  - `cpp-big-endian-u16-roundtrip` and `cpp-big-endian-u32-roundtrip`
  - `cpp-crc32-branchless-equiv` (branchless C++ bit-trick `===` IEEE 802.3 CRC32 branch for all `uint32_t`)
  - `cpp-tls-out-queue-bounds-safety` and `cpp-tcp-send-budget-safety`
  - C++ mutation tests (`cpp-mutant-crc32-poly-fails`, `cpp-mutant-be-shift-fails`) verified `:error`.

### 14.3 Remaining Raft Modules & Track A3 Differential Translator Conformance — **Done**
- **Aux Raft proofs (`src/raft/proof/aux_safety.jank`):** proved `linearizable-seq-ok-write-read`, `linearizable-seq-ok-rejects-stale-read`, `metrics-role-code-bijection`, `storage-should-snapshot-strict`, `cli-noop-needed-raft-sec8`, plus mutation test `aux-mutant-stale-read-accepted-fails` (`:error`).
- **Track A3 Differential Translator Conformance (`src/raft/proof/diff_conformance_run.jank`):** executes 27 live jank checks across all 11 Raft namespaces (`core`, `codec`, `wal`, `ops`, `protocol`, `sm`, `fast`, `linearizable`, `metrics`, `storage`, `cli`) and proves in Lean 4 that every translated Lean model computes the exact identical value (`raft-diff-conformance-all-ok = true`).
- **Verification:** full `./tools/prove-all.sh --jobs 6` (`unexpected=0`, standard axioms only), live `./tools/raft-multiprocess-chaos.sh` (`SIGKILL` chaos on fixed `cli.jank`), and rebuilt Clojars packages (`packages/jank2lean`, `packages/raft`).

---

## 15. Formal Verification & Falsification of the `jank` Language & Runtime (J1–J10) — **Done**

Auditing the real `jank` compiler+runtime C++ source (`/Users/pfeodrippe/dev/jank/compiler+runtime/`) uncovered **8 brand-new real runtime bugs** (documented in `UPSTREAM.md` #3–#9) in addition to the 2 already in `UPSTREAM.md`. All 10 properties are formalized directly as compiled C++ structs (`namespace jank_rt_current` vs. `namespace jank_rt_fixed`, parsed via libclang AST) plus Lean 4 theorems in `src/jank_lang_safety.jank` and `src/jank_lang_safety_run.jank` (25/25 Lean checks + 4/4 live in-process jank bug reproductions verified):

- **J1. NaN-Box Tag Disjointness & Bijection (`oref.hpp:94-208`):** prove `small_integer` (`0xFFF9`), aligned 48-bit `pointer` (`0xFFFA`), and non-NaN `small_real` (`< 0xFFF8`) tags are pairwise disjoint and exact round-trips.
- **J2. Total NaN-Box Memory/Type Safety (`oref.hpp:194-197`, `make_box.hpp:82-85`):** disprove on current `tag(f64)` (`0xFFF8_...` untagged, `0xFFF9_...` float→i32 type confusion, `0xFFFA_...` arbitrary wild heap pointer forgery); prove proposed NaN-canonicalizing `tag(f64)` (`0x7FF8_0000_0000_0000`) makes all $2^{64}$ bit patterns safe.
- **J3. Representation-Independent Boxed Integer Math (`math.hpp:86,200`, `UPSTREAM.md #1`):** disprove `small_integer + small_integer == integer + small_integer` at `2147483647 + 1`; prove proposed `i64`-widening checked arithmetic restores representation independence and `(+ x 1) = (inc x)`.
- **J4. Overflow-Free Promoting Subtraction (`math.cpp:123-127`):** disprove current `promoting_sub` (passes `l_val - r` instead of `big_integer l - r`, overflowing `i64min - 1`); prove proposed `l - r` fix exact in $\mathbb{Z}$.
- **J5. Exact 64-bit `quot` & `==` (`math.cpp:321-346, 469-490`):** disprove current `f64`-narrowed `quot` and `is_equiv` (fail at $2^{53} + 1 = 9007199254740993$); prove proposed exact integer fast-path satisfies Euclidean identity `quot*y + rem = x` and exact `i64` equivalence.
- **J6. Hash/Equality Contract (`big_integer.cpp:116-175`, `number.cpp:134-226`):** disprove `(= x y) → (= (hash x) (hash y))` across `small_integer`/`integer`/`big_integer`; prove proposed `i64`-delegating `big_integer::to_hash` restores the hash/eq invariant across maps and sets.
- **J7. Defined Bitwise Shifts (`math.cpp:530-584`):** disprove unmasked C++ shift amounts (`r < 0` or `r ≥ 64` UB); prove proposed `r & 63` masking guarantees shift count in `[0, 63]` with zero UB.
- **J8. Atom Concurrency Guarantees (`atom.cpp:43-63, 215-226`):** disprove re-entrant watch deadlock (`watches.rlock()` held across callback), non-atomic `reset!` watch transition (`load` + store instead of `exchange`), and spurious `compare-and-set!` failure (`compare_exchange_weak` without loop); prove proposed snapshot-before-unlock + `exchange` + `compare_exchange_strong` fix.
- **J9. Ratio Canonical Sign & `nil` Total Order (`ratio.cpp:47-101`, `nil.cpp:39-47`, `equal.cpp:24-32`):** prove `ratio_data` sign normalization (`den > 0`) and `nil` minimum-element antisymmetry; disprove `ratio::create:96` small-int normalization bypass and prove `make_box(i64)` fix.
- **J10. Dynamic `loop`/`recur` Type Preservation (`UPSTREAM.md #2`):** disprove fixed-type loop local (`int` truncates `float` recur); prove boxed `object_ref` loop widening fix (and verify `jank2lean` T7 soundness guard rejects unsafe loops).

---

## 16. Closing Remaining Plan Tracks (A2, T6, A3, Track F, Pure-Jank D1/D2, D3 Models, A5/M7, Conventions) — **Done**

Completed every remaining open track from Sections 3–8 in idiomatic jank with zero new `.lean` files:

- **Track A2 (`[:maybe T]` → `Option T`) & T6 Step 2 (`src/maybe_option_run.jank`):**
  - Added exact `[:maybe T]` → `Option T` translation (`nil`/`some`/`nil?`/`some?`/`(or opt default)`) with zero `nil-default:` assumptions while keeping non-`Option` `nil?`/`some?` rejected (`:reason :soundness`).
  - Added T6 fit lemmas (`l/add-of-fits`, `l/sub-of-fits`, `l/mul-of-fits`) and `l/check-return-range!` return-width obligation checker; fixed R7 (`raft.cluster/leader`).
- **Track A3 Corpus Expansion (`src/diff_corpus_run.jank`):**
  - Added 15 live jank vs. Lean differential checks covering `raft.cluster` (plus live R7 `cluster/leader`), `fsdb.log`, collections (`reduce`/`filter`/`into`), loops, and `try`/`catch` alongside the 27 Raft namespace checks in `diff_conformance_run.jank`.
- **Track F Ergonomics, Inspection & Opt-In `:trust #{:native}` (`src/track_f_run.jank`):**
  - Added statement helpers (`l/prefix?`, `l/subset?`, `l/unique?`, `l/sorted?` + `@[simp]` lemmas), `l/cases-on`, audited `l/raw-tactic`, `l/lean`, `l/deps`, `l/users`, `l/stale`, structured `:reason`/`:hint` failure taxonomy, and explicit opt-in `{:trust #{:native}}` (default rejects `native_decide` with `:axiom-violation`; opt-in enables Lean 4.29 `trustEvalAsAxioms` and records trust in `:assumptions`).
- **Track D1 + D2 Pure-Jank Deep IR & Shallow-to-Deep Certificates (`src/jank2lean/ir.jank`, `src/deep_semantics_run.jank`):**
  - Implemented the fuel-indexed SSA IR interpreter (`IRVal`, `IRInstr`, `IRState`, `eval-step` using idiomatic `cond`+`case`, `eval-ir`) **100% in executable jank** (zero new `.lean` files, zero `l/raw-tactic`).
  - Proved D1 fuel monotonicity (`deep-ir-fuel-monotonicity`) and D2 CakeML-style shallow-to-deep certificates over real `raft.core/quorum`, `raft.core/member?`, and `raft.core/up-to-date?` plus live jank runtime conformance.
- **Track D3 Models (`src/d3_models_run.jank`):**
  - Proved D3.3 lazy finite-prefix reconstruction (`take`/`drop`), D3.6 universally quantified time/randomness oracle timeout bounds (plus improved `infer-type` for `[:fn A B]` calls in `runtime.jank`), and D3.7 concurrency interleaving scheduler oracle (atomic `swap!` safety across all schedules + non-atomic race counterexample witness).
- **Lean Decoupling, Docs & Conventions (`tools/manifest.txt`, `SUPPORT.md`, `README.md`, `CONVENTIONS.md`, `AGENTS.md`):**
  - Extracted the proof manifest into `tools/manifest.txt` shared by `JankProve.lean` and `tools/prove-parallel.py` so adding `.jank` suites never touches `.lean` files.
  - Updated `SUPPORT.md` (A5 Trusted Base, §8 `Out of scope (by design)`, M7 vote-log cleanup, up-to-date binary codec/WAL/D1–D3/Track F rows), added §7a.3 Engineer's Mental Model to `README.md`, and codified all project rules in `lean-kernel/CONVENTIONS.md` referenced by `AGENTS.md`.

---

## 17. Final Production Raft Full-Stack Audit, Whole-System Proofs & Runner Cleanup (Bugs #19–#25) — **Done**

A line-by-line audit of all 20 Raft source files (`src/raft/*.jank`, 4,184 lines including all embedded C++ `cpp/raw` blocks) uncovered **7 real production bugs and cross-module proof gaps (#19–#25)**. All 7 are fixed, modeled, proved with negative mutants, and verified end-to-end:

1. **Bug #19 (`src/raft/wire.jank`, `src/raft/wal.jank`):** `:timeout-now` was missing from `wire/valid-msg-type?`, causing `transport/auth-ok?` to silently drop every `transfer-leadership!` RPC; `wire-magic` / `wal-magic` also used `1380013895` (`0x52415747` "RAWG") instead of `1380009556` (`0x52414654` "RAFT", matching `bin.jank`). Fixed and proved via cross-module seam theorem `server-ext-all-rpc-constructors-valid` (every RPC constructor across `core`/`protocol`/`ops` passes `wire/valid-msg-type?`), `wire-magic`/`wal-magic` equality in `transport_safety.jank`, and live mTLS leadership transfer in `raft_prod_soak.jank`.
2. **Bug #20 (`src/raft/tcp.jank`, `src/raft/transport.jank`):** `raft_tcp_recv` closed dead FDs internally without notifying `transport.jank` (risking FD-reuse corruption and double-close), and failed accepted TLS sockets were never evicted. Fixed via clang-extracted `raft_cpp::TcpConnLifecycle` + `raft_tcp_failed(fd)` + clean eviction in `transport/poll!`/`send!`/`close-network!`, proved in `cpp-tcp-conn-lifecycle-no-double-close` + mutant `cpp-mutant-tcp-double-close-fails`.
3. **Bug #21 (`src/raft/tls.jank`):** `raft_tls_listen`, `raft_tls_accept`, and `raft_tls_connect` omitted `SO_NOSIGPIPE` (allowing a half-closed TLS peer to kill the process with `SIGPIPE` on macOS/BSD) and lacked `ctx_ <= 0` guards. Fixed via `raft_tls_enable_nosigpipe(fd)` + expanded `raft_cpp::TlsConnGuard` (`bool nosigpipe` required by `can_app_io()`), proved in `cpp-tls-conn-guard-safety` + mutant `cpp-mutant-bug21-nosigpipe-fails`.
4. **Bug #22 (`src/raft/server.jank` — Raft §5.2):** `handle!` unconditionally called `reset-deadline!` on stale-term `:append-entries`/`:install-snapshot`. Fixed via pure proved `should-reset-deadline?` and proved both directly on real `raft.server/handle!` in `system_safety.jank` (`raft-whole-system-handle-stale-term-timer` + mutant) and in `server_ext_safety.jank`.
5. **Bug #23 (`src/raft/server.jank`):** fixed learner replication (`replication-targets`, `broadcast-learners!`), completed snapshot-chunk replies (`snapshot-chunk-reply`), duplicate vote-response broadcasts (`became-leader?`, wired directly into `commit_safety.jank`/`liveness.jank`/`membership_safety.jank`), and `(alive? server)` guards. Proved in `server_ext_safety.jank`.
6. **Bug #24 (`src/raft/bin.jank`):** wired `BigEndianCodec::pack_u32` into frame/scan paths, added 64-bit `BigEndianCodec` halves, and enforced clang-extracted `raft_cpp::BinLimits` (`valid_kw_len <= 65535`, `valid_elem_count <= 65536`) in `write-val!`/`read-val!`, proved in `cpp-bin-limits-bounds-safety` + mutant `cpp-mutant-bin-limits-nocap-fails`.
7. **Bug #25 (`src/raft/cli.jank`, `src/raft/client.jank`):** added `SIGINT`/`SIGTERM` graceful shutdown, optional mTLS (`RAFT_TLS_CERT`/`KEY`/`CA`), and automatic snapshot compaction (`should-auto-compact?`, proved in `aux_safety.jank`), plus 35 live jank-vs-Lean differential checks in `diff_conformance_run.jank`.
8. **Whole-System End-to-End Proofs (`src/raft/proof/system_safety.jank` — 5/5 green, standard Lean axioms only):** composed `raft.wire/verify-envelope`, real `raft.server` + crash cuts (`s/cluster-step`), `raft.protocol` (PreVote & snapshot chunk buffering), `raft.ops` (batched appends & TimeoutNow transfer), `raft.wal/recover-from-disk`, and `raft.sm/state-kv` into one unified cluster machine (`sys-step`/`sys-run-cluster`), proving `raft-whole-system-election-safety`, `raft-whole-system-kv-state-machine-safety`, `raft-whole-system-handle-stale-term-timer`, and 2 negative non-vacuity mutants.
9. **Eliminated Boilerplate `*_run.jank` Shims & Codified REPL-Driven Workflow:** added `@run <ns>` and `@eval <form>` directives to `tools/JankTry.lean`, `JankProve.lean`, and `tools/prove-parallel.py`, deleted 7 four-line `*_run.jank` boilerplate files, improved `form-fn-value->lean` in `runtime.jank` for bound `[:fn A B]` parameters in `map`/`mapv`/`filter`/`reduce`, verified live nREPL hot-redef bug detection (`./nrepl.sh`), and codified REPL-driven development & model-expansion rules in `CONVENTIONS.md` and `AGENTS.md`.

**Final verification:** `./tools/prove-all.sh --jobs 6` (`exit=0`, `shards=17`, `checks=672`, `ok=592`, `error=80`, `values=269`, `known-failures=0`, `unexpected=0`), `./tools/raft-multiprocess-chaos.sh` (`PASS`), live nREPL hot-reload check (`:ok` → buggy redef `:error` → fixed `:ok`), and rebuilt Clojars packages (`packages/jank2lean`, `packages/raft`).

---

## 18. Deep Audit #2: Closing Remaining Prod Bugs (#26–#30) & Whole-System Gaps — **Done**

A second line-by-line audit across all 20 `src/raft/*.jank` files and proof suites uncovered 5 remaining real bugs and proof gaps — all fixed, proved with negative mutants, and verified end-to-end:

1. **Bug #26 (CRITICAL — `src/raft/wal.jank`, `src/raft/proof/storage_safety.jank`):** refactored `wal/apply-record` from a 6-deep `if` pyramid to idiomatic `case`, wired `(core/apply-committed-clients s1 (:commit-index state) (:index rec))` into `:commit` replay (preserving `:client-results` across WAL crash-recovery), added `:client-id`/`:request-id` diff tracking to `wal/diff-records`, and proved `raft-storage-commit-client-dedup` + mutant `raft-storage-mutant-commit-skips-clients-fails` (10/10 green).
2. **Bug #27 (CRITICAL — `src/raft/tls.jank`, `src/raft/transport.jank`):** guarded `free-ctx!` on `(should-free-ctx? ctx)` (`> ctx 0`, preventing `SSL_CTX_free(-1..-5)` segfaults), recorded reconnect backoff when `transport/poll!` evicts dead client FDs, and proved `cpp-tls-free-ctx-guard-safety` + mutant `cpp-mutant-bug27-free-ctx-fails`.
3. **Bug #28 (HIGH — `src/raft/server.jank`, `src/raft/cli.jank`, `src/raft/proof/aux_safety.jank`):** gated `promote-learner!`, `transfer-leadership!`, `add-learner!`, and `start-pre-election!` on `(alive? server)`, broadcast learner updates after `promote-learner!`, unified `cli.jank` status writes onto `durable/write-atomic-bytes!` (with `fsync` + parent-dir `fsync`), and added + proved `cli/valid-node-config?` in `aux_safety.jank` (8/8 green).
4. **Bug #29 (`src/jank2lean/runtime.jank`, `src/raft/proof/cpp_safety.jank`, `src/raft/proof/diff_conformance_run.jank`):** added 64-bit bitwise prelude bridge lemmas (`l/band-u32`, `l/ushr-32`, `l/shl-32`, `l/bor-32`), proved `cpp-big-endian-u64-roundtrip` + mutant `cpp-mutant-be64-shift-fails`, and expanded `diff_conformance_run.jank` to **44/44** live-vs-Lean differential checks (`raft-diff-conformance-all-ok = true`).
5. **Bug #30 (Whole-System Proof Gaps — `src/raft/proof/system_safety.jank` — 7/7 green):** upgraded `sys-step` `:wal-recover` to replay durable disk state with **arbitrary torn/corrupted tail frames (`bad :: junk`)**, proved **whole-system client deduplication across WAL crash-recovery** (`raft-whole-system-wal-client-dedup`), and proved **whole-system dynamic membership + wire authentication** (`raft-whole-system-dynamic-wire-safety`).

---

## 19. Move C++ Logic (`bin`, `durable`, `cli`, `tcp`, `tls`) into Hot-Reloadable, Proved Jank — **Done**

Auditing `cpp/raw` across `src/raft/*.jank` revealed **1,224 lines of non-hot-reloadable C++** (`bin.jank` 388L, `tcp.jank` 314L, `tls.jank` 334L, `durable.jank` 113L, `cli.jank` 74L), most of which was pure framing, bounds, lifecycle, and atomic-write orchestration logic. Migrated all logic into pure, hot-reloadable jank proved directly by `jank2lean` (cutting `cpp/raw` across `src/raft/*.jank` by **56.4%**: 1,224L → **534L** of thin POSIX/OpenSSL syscalls + the 10-line proved C++ IEEE 802.3 CRC32 inner loop):

1. **`durable.jank` (113L → 48L) + `cli.jank` (74L → 26L):** kept only thin POSIX file/signal/env syscalls in C++; moved `atomic-write-durable?`, `atomic-should-unlink?`, `parent-dir`, `write-all-fd!`, `append-raw-bytes!`, and unified `write-atomic-bytes!` into hot-reloadable jank (eliminating duplicated `raft_write_atomic` and `raft_write_text_atomic`).
2. **`bin.jank` (388L → 100L):** kept only byte-buffer/CRC32/file-read helpers in C++ (plus proved `raft_cpp::Crc32BitStep`); moved `valid-kw-len?`, `valid-elem-count?`, `validate-header`, `scan-next-offset`, `reader-can-read?`, `reader-next-pos`, `reader-ok-eof?`, big-endian `pack`/`unpack` (`u16`/`u32`/`u64`), TLV `encode-frame`/`decode-frame`, and `scan-wal-file!` into hot-reloadable jank.
3. **`tcp.jank` (314L → 169L) + `transport.jank`:** kept only thin POSIX socket/poll syscalls in C++; moved connection buffers, dead-FD table, `has-complete-frame?`, `poll-ready?`, `extract-action`, `valid-frame-len?`, `next-send-total`, `remaining-ms`, `should-close-now?`, `can-close-on-evict?`, `closed-after-evict?`, and framed send/recv loops into hot-reloadable jank.
4. **`tls.jank` (334L → 190L):** kept only thin OpenSSL syscalls + `SO_NOSIGPIPE` in C++; moved the connection table, `can-app-io?`, `should-free-ssl?`, `should-free-ctx?`, `can-drain-buffered?`, `can-queue-out?`, and framed flush/send/poll/close loops into hot-reloadable jank.
5. **Direct pure-jank proofs & REPL-driven workflow (`cpp_safety.jank`, `tools/nrepl-eval.py`, `JankNRepl.lean`, `CONVENTIONS.md`):** fixed `JankNRepl.lean`/`src/jank2lean/nrepl.jank` to honor `JANK_NREPL_PORT`, added `tools/nrepl-eval.py`, proved all 14 migrated pure-jank I/O/codec/TCP/TLS theorems + C++ `Crc32BitStep` + 11 negative mutants directly in `cpp_safety.jank` (**26/26 green**, iterated live in `./nrepl.sh`), and verified all runtime suites (`raft_durable_run`, `raft_tcp_smoke`, `raft_tls_smoke`, `raft_prod_soak`, `raft_bench`), full `./tools/prove-all.sh --jobs 6` (`exit=0`, `shards=17`, `checks=681`, `ok=598`, `error=83`, `values=269`, `known-failures=0`, `unexpected=0`), and `./tools/raft-multiprocess-chaos.sh` (`PASS` after `SIGKILL` + torn binary WAL).

---

## 20. Deep Audit #3: Closing Final Prod Edge Cases (#31–#36) & 100% Module Proof Coverage — **Done**

A third line-by-line audit of all 20 `src/raft/*.jank` files uncovered 6 final production edge cases and proof coverage gaps (all in pure hot-reloadable jank — zero `cpp/raw` changes), all fixed, proved, and verified (`./tools/prove-all.sh --jobs 6`: `exit=0`, `checks=689`, `ok=603`, `error=86`, `values=269`, `unexpected=0`; `./tools/raft-multiprocess-chaos.sh`: `PASS`):

1. **Bug #31 (`src/raft/bin.jank`):** enforced `valid-elem-count?` in `write-val!` (encode/decode symmetry), added proved `valid-depth?`, checked `:err` immediately in `read-val!` on truncated keyword/string reads (and rejected 0-length keywords), added `decode-frame-checked` so `scan-wal-file!` preserves legitimate `nil` frames, and guarded `encode-frame`'s `out` buffer with `try`/`catch` (`raft_buf_abort`).
2. **Bug #32 (`src/raft/transport.jank`):** added proved `valid-listener-fd?` & `valid-tls-handles?` and validated listener FDs and `SSL_CTX` handles at startup in `tcp-network`/`tls-network` (cleaning up partial handles and throwing on failure instead of running a broken network).
3. **Bug #33 (`src/raft/durable.jank`, `src/raft/storage.jank`):** added proved `valid-encoded-frame?` & `sync-ok?`, rejected empty/oversized frames in `append!`/`write-atomic!` instead of silently writing 0 bytes, and checked `sync-dir!` errors using `durable/parent-dir` (including relative `"."` paths) in `truncate!`, `append-state!`, and `persist-delta!`.
4. **Bug #34 (`src/raft/server.jank`):** wired live Prometheus telemetry counters (`:rpcs-sent`, `:rpcs-received`, `:wal-fsyncs`, `:elections-started`) into `send!`, `persist!`, `receive!`, and `start-pre-election!`.
5. **Bug #35 (`src/raft/cli.jank`):** added proved `valid-port?` (`1..65535`), validated all peer ports in `run-node!`, and wrapped the main loop in `try`/`finally` so `transport/close-network!` always cleans up sockets and `SSL_CTX`s.
6. **Bug #36 (`cpp_safety.jank`, `aux_safety.jank`, `diff_conformance_run.jank`, `runtime.jank`):** added native Analyzer-IR `concat` support to `jank2lean`, proved `raft.client` delegation (`state`, `committed`) plus all new guards with negative mutants and 51/51 live-vs-Lean differential conformance checks.

---

## 21. Whole-System Imperative Stack Proofs Down to OS Syscalls (`defcpp-model` + Lean Coverage Gate) — **Done**

Auditing every `defn`/`defn-` across all 20 `src/raft/*.jank` files showed imperative I/O/orchestration functions were outside Lean's sight (only extracted pure guard helpers were proved). Section 21 translated and proved the **real production imperative Raft stacks** directly from Analyzer IR down to thin POSIX/OpenSSL syscalls (`l/defcpp-model`), with **zero `l/defmodel` replacing jank code** and standard Lean axioms only (`[propext, Classical.choice, Quot.sound]`):

1. **`l/defcpp-model` & `jank2lean` Translator Upgrades (`src/jank2lean/runtime.jank`, `src/jank2lean.jank`):**
   - Added `l/defcpp-model` to model only thin `cpp/raft_*` POSIX/OpenSSL syscalls at the FFI boundary (recording every active model in `:assumptions` as `"cpp-model: ..."`).
   - Replaced exponential callback stateful loops with linear-time tail-recursive `Sum α β` `jank_state_loop` (reducible for concrete `decide`/`rfl` loops) + `jank_fuel_loop` (`irreducible` + `l/state-loop-succ` explicit 1-step unfolding for explicit/partial fuel I/O loops, dropping `tcp/send-all-bounded!` kernel time from a 32s timeout to 326ms).
   - Added general Analyzer-IR features without contorting production code: `ir-num-lit?`/`ir-nonlit-type` automatic numeric coercions, `Option Struct` `get`/`assoc`/flow-narrowing, 2-key `assoc-in`/`update-in`, `vals`/`keys`/`every?`, inline `(fn ...)` inside `swap!`, `true?`/`false?`/`map?`, and non-nil `(or x default)`.
2. **Real Lean-Kernel Proof-Coverage Tracker (`l/proved-vars`, `tools/prove-parallel.py`):**
   - Records every var key actually translated into a `:status :ok` Lean module across all shards and prints `[lean-coverage] raft_prod_fns=371/460 (80.7%) total_proved_raft_vars=375`.
3. **3 Real Production POSIX/mTLS Bugs Caught & Fixed by Whole-Stack Proofs:**
   - `src/raft/durable.jank`: fixed `append-raw-bytes!`, `write-atomic-bytes!`, and `truncate!` where a positive non-zero `fsync`/`rename` return code could escape as non-negative instead of a negative error (`(not= 0 fs)` → `(if (neg? fs) fs -5)`).
   - `src/raft/tls.jank`: hoisted `(let [hdr (make-len-prefix dlen)] ...)` outside the `swap!` retry closure in `send!` (preventing C++ byte-buffer allocation inside an atom `swap!` closure).
4. **16 Real Imperative Whole-Stack Proofs + Mutants (`src/raft/proof/imperative_stack_safety.jank` — 16/16 green):**
   - **Durable + Storage:** `raft-stack-real-write-atomic-bytes`, `raft-stack-real-append-raw-bytes`, `raft-stack-real-durable-truncate`, `raft-stack-real-durable-aux-storage` (zero FD leak, zero `.tmp` leak, strict `[:open :write :fsync :close :rename :sync-dir]`, exception-safe close).
   - **Binary Codec:** `raft-stack-real-bin-reader` (`rd-u8!/u16!/u32!/i64!/str!`, `read-u32-at`: zero OOB reads + sticky error), `raft-stack-real-bin-push-widths` (`push-u16!/u32!/i64!`).
   - **TCP + mTLS + Transport:** `raft-stack-real-tcp-send-empty`, `raft-stack-real-tcp-send-frame` (`send-all-bounded!`, `make-len-prefix`: zero buffer leaks across all adversarial `send()` outcomes), `raft-stack-real-tcp-poll-close`, `raft-stack-real-tls-free-ctx` (Bug #27), `raft-stack-real-tls-accept-close` (Bug #15 zero double-free on double-close, Bug #21 `SO_NOSIGPIPE`, Bug #27), `raft-stack-real-tls-handshake-gate` (Bug #17 zero app I/O before `hs-rc == 1`), `raft-stack-real-transport-auth-inbox`.
   - **Server Shell + Metrics + CLI:** `raft-stack-real-server-stopped-shell` (`server/stop!`, `alive?`, `leader?`, `membership`, `client-result`, `read-index`, `kv-state`, `add-learner!`, `metrics/inc-counter!`, `cli/env-str`).
   - **Non-Vacuity Mutants:** `raft-stack-mutant-fd-leak-fails` (`:error`), `raft-stack-mutant-tls-double-close-fails` (`:error`).
   - **Verification:** `./tools/prove-all.sh --jobs 6` (`exit=0`, `shards=18`, `checks=705`, `ok=617`, `error=88`, `values=269`, `known-failures=0`, `unexpected=0`, `[lean-coverage] raft_prod_fns=371/460 (80.7%)`).

---

## 22. Verified End-to-End Refinement Composition, Remaining Coverage Gate & Zero-`l/intro` `(l/given ...)` DSL — **Done**

Section 22 closes the verification loop with a unified end-to-end refinement proof connecting the real imperative POSIX/TCP/mTLS/WAL stack to distributed Raft safety & linearizable KV, a strict CI `[lean-coverage]` regression gate, and a Clojure-native zero-`l/intro` lexical precondition DSL:

1. **Clojure-Native Zero-`l/intro` Precondition DSL (`src/jank2lean.jank`, `src/jank2lean/runtime.jank`, `CONVENTIONS.md`):**
   - Added `(l/given [h1 (pred1 x) _ (pred2 x)] concl {:proof [...]})` — normal `let`-style lexical precondition bindings wrapping both conclusion and `:proof` (zero symbols coming from nowhere, `_` when unnamed, typed inputs strictly separated in `[[x T] ...]`, no sibling-key `:pre` magic).
   - Added `(l/simp* [lemmas...])` (`simp [*, ...]`), 1-arg `(l/by-cases pred)`, and nested `(l/given [h] [...])` proof blocks.
2. **General `jank2lean` Translator Upgrades (`src/jank2lean/runtime.jank`, `src/raft/transport.jank`):**
   - Empty-vector type inference from expected/return `List T` (`raft.wal/diff-records`), scoped `:fn-pred?` `Prop`→`Bool` `decide` wrapping for `some` predicates + automatic `DecidableEq` deriving on primitive-field `defstruct-model`s (`raft.linearizable/candidates`), `loop`/`if_`/`do_`/`let` struct return inference (`raft.tcp/recv!`), `Int32`→`Int` fold widening + struct default coercion in 3-arg `get` + truthy `Int32`/`Int`/`Nat`/`String` in `if_` (`raft.transport/record-backoff!`, `evict-client!`), and `if_` numeric-literal recognition in `ir-num-lit?`.
3. **End-to-End Verified Refinement Composition & Expanded Real Coverage (`src/raft/proof/refinement_safety.jank` — 11/11 green, zero `defmodel` on jank code, standard Lean axioms only):**
   - Proved 34 additional real production `raft.*` functions directly from Analyzer IR (`wal/diff-records`, `wal/term-record`/`truncate-record`/`snapshot-record`, `storage/snapshot-commands`, `bin/bin-magic`/`version`/`max-*`, `core/append-client-command`/`commit?`/`snapshot`/`add-peer`/`remove-peer`, `ops/can-transfer-leadership?`, `codec/decode-bin-entries-step`, `linearizable/apply-op`/`candidates`, `cluster/leaders`/`leader`/`elect!`/`replicate!`/`log-commands`, `client/submit!`/`leader-id`/`result`, `tcp/recv!`/`sleep!`, `transport/record-backoff!`/`evict-client!`/`backoff-delay-ms`, `metrics/new-metrics`, `server/default-clock`/`snapshot`/`committed-commands`).
   - Proved two top-level end-to-end refinement theorems (`raft-e2e-imperative-refinement-safety` and `raft-e2e-imperative-kv-linearizable-safety`) composing the unified imperative OS/network/WAL `RefWorld` (`fsync`, `persist-before-send`, wire auth, TCP/TLS framing, crash cuts) with distributed Raft safety (`ElectionSafety`, `StateMachineSafety`, KV linearizability), backed by 3 cross-layer non-vacuity mutants (`raft-ref-mutant-no-fsync-fails`, `raft-ref-mutant-send-first-fails`, `raft-ref-mutant-skip-auth-fails`).
4. **CI `[lean-coverage]` Regression Gate (`tools/prove-parallel.py`, `tools/manifest.txt`, `tools/expected-status.txt`):**
   - Added isolated `"raft-refinement"` shard and `--min-raft-coverage 85.0` CI gate in `tools/prove-parallel.py`.
   - **Verification:** `./tools/prove-all.sh --jobs 6` (`exit=0`, `shards=19`, `checks=716`, `ok=625`, `error=91`, `values=269`, `known-failures=0`, `unexpected=0`, `[lean-coverage] raft_prod_fns=405/460 (88.0%) total_proved_raft_vars=409 uncovered=55 min_gate=85.0% status=PASS`).

---

## 23. 100% Real Production Raft Coverage via General `jank2lean` Translator Upgrades — **Done**

Closed all 55 remaining uncovered `raft.*` production functions via general `jank2lean` translator upgrades (ZERO `l/defmodel` replacing jank code, ONLY thin OS/C++ `l/defcpp-model` stubs, standard Lean axioms only) and raised the CI `[lean-coverage]` gate to **`100.0%`**:

1. **General `jank2lean` Translator Upgrades (`src/jank2lean.jank`, `src/jank2lean/schema.jank`, `src/jank2lean/runtime.jank`):**
   - **Tagged Dynamic `JankVal` Sum-Type Mode (`:any` → `JankVal`):** added structural `JankVal` sum type + `ir-jankval-wrap` / `ir-jankval-unwrap` + `ToString JankVal` + `l/defrecursion-fuel` + `l/decide-kernel` (`decide +kernel`, zero extra axioms), enabling direct Analyzer-IR translation of recursive polymorphic EDN/TLV functions (`raft.bin/write-val!`, `read-val!`, `encode-frame`, `decode-frame`, `decode-frame-checked`, `scan-wal-file!`).
   - **First-Class Stateful & Throwing Closures (`[:sfn A... R]`, `[:sefn A... R]`), Pair Types (`[:pair A B]`) & Post-`JankState` Struct Splicing:** added `split-jankstate-structs` + `-- jank-post-structs` + `deriving Inhabited` on `JankState`, `ir-mutates-local?` escape detection, flat `let` threading for non-throwing stateful steps in `ir-state-except-*`, descending-arity multi-arity emission eliminating global `mutual` blowup, `ir-maybe-unit-pair`, and `nil?`/`some?` `Bool` typing in `ir-type` — unlocking real imperative factories and event loops (`tcp-network`, `tls-network`, `poll!`, `send!`, `close-network!`, `new-server`, `tick!`, `receive!`, `handle-ext!`, `run!`, `cli/run-node!`).
2. **Real-Code Whole-Stack Proofs for All 55 Remaining Production Raft Functions (4 new suites, 20 checks + 4 non-vacuity mutants):**
   - `src/raft/proof/full_coverage_safety.jank` (10/10 `:ok`, +35 fns): `cluster/vote-seen?`, `sm/apply-edn-sm`, `cli/parse-peers`, `transport/memory-send!`, `backoff-ready?`, `close-network!`, `metrics/prometheus`, `log-event!`, `linearizable/check`, all remaining `raft.bin` TLV/WAL-scan functions, and 100% of `raft.durable` & `raft.storage`.
   - `src/raft/proof/full_coverage_stack_safety.jank` (2/2 checks, +5 fns): all remaining `raft.transport` functions (`memory-network`, `tcp-network`, `tls-network`, `send!`, `poll!`) + rollback-on-bind-failure + negative FD-leak mutant.
   - `src/raft/proof/full_coverage_node_safety.jank` (2/2 checks, +14 fns): all 13 remaining `raft.server` functions + `raft.client/submit-client!` + Ongaro 2015 uncommitted-term learner-promotion mutant.
   - `src/raft/proof/full_coverage_cli_safety.jank` (6/6 checks, #460/460): whole-process proofs directly on real `raft.cli/run-node!` (TCP mode, mTLS mode, bad-ID rejection, bad-port rejection) + 2 negative mutants (`finally` FD leak, port check).
3. **CI `[lean-coverage]` 100.0% Gate (`tools/manifest.txt`, `tools/prove-parallel.py`, `tools/expected-status.txt`):**
   - Added 4 isolated parallel shards and raised `--min-raft-coverage` to **`100.0%`**.
   - **Verification:** `./tools/prove-all.sh --jobs 6` (`exit=0`, `shards=23`, `checks=736`, `ok=641`, `error=95`, `values=269`, `known-failures=0`, `unexpected=0`, `[lean-coverage] raft_prod_fns=460/460 (100.0%) total_proved_raft_vars=465 uncovered=0 min_gate=100.0% status=PASS`).

---

## 24. Human-Auditable Verification Report & REPL Audit API (`l/audit`, `AUDIT_REPORT.md`) — **Done**

Implemented a single proof-free audit layer (both interactively in the REPL and auto-generated on every CI run) so humans can inspect **what is actually proved**, **which real production functions are exercised**, **what assumptions/stubs/axioms are trusted**, and **what negative non-vacuity mutants exist** — with zero proof script noise:

1. **REPL Audit API (`src/jank2lean.jank`, `src/jank2lean/runtime.jank`):**
   - Extended `lemma-parts` → `lemma-def` → `register-lemma!` to capture proof-free spec metadata (`:doc`, `:inputs`, `:givens`, `:conclusion`), and added `"var-model: ..."` tracking alongside `"cpp-model: ..."` in `:assumptions`.
   - Exposed `(l/audit)`, `(l/audit-fn 'raft.server/handle!)`, `(l/audit-coverage "raft.")`, `(l/audit-tcb)`, `(l/print-audit)`, `(l/audit-markdown)`, and `(l/audit-export-json)`.
2. **Auto-Generated Human Audit Artifact (`lean-kernel/AUDIT_REPORT.md` via `tools/prove-parallel.py`):**
   - Each shard emits `[audit-json]` and `tools/prove-parallel.py` automatically synthesizes `lean-kernel/AUDIT_REPORT.md` (Executive TCB & Coverage Summary, 460-function Production Raft Coverage Matrix, Proof-Free Theorem Catalog grouped by namespace, and Negative Non-Vacuity Mutants Catalog: `191` proved `defthm`s, `44` negative mutants).
3. **Self-Tests (`src/audit_run.jank`):**
   - Registered in `tools/manifest.txt` and `tools/expected-status.txt`; verified `7/7` green in `./tools/prove-all.sh --jobs 6` (`exit=0`, `checks=738`, `ok=642`, `error=96`, `values=274`, `unexpected=0`, `460/460 = 100.0%`).

---

## 25. Full `(l/given ...)` Migration & Strict Inputs-Only Signatures — **Done**

Unified the entire codebase onto one clean, inputs-only, lexical `(l/given ...)` canonical DSL with zero legacy hypothesis-in-signature fallbacks:

1. **Migrated All Existing Proof Suites (`src/*.jank`, `src/raft/proof/*.jank` — 690+ forms across 27 files):**
   - Rewrote every `defthm`, `deflemma`, and `defclaim` that previously placed hypotheses `[h (pred x)]` inside `[[x T] ...]` (plus top-level `l/=>` + `l/intro` theorems in `imperative_stack_safety.jank`, `cpp_safety.jank`, `aux_safety.jank`, `lemma_run.jank`) onto strictly typed inputs `[[x T] ...]` + lexical `(l/given [h1 (pred1 x) _ (pred2 x)] concl {:proof [...]})` (and recursive nested `(l/forall [[y U] ...] ...)` for interleaved helper lemmas, preserving bit-for-bit Lean theorem signatures and 3,133 disk-cache hits).
2. **Enforced Strict Inputs-Only Signatures (`src/jank2lean.jank`, `src/lemma_run.jank`, `CONVENTIONS.md`):**
   - Tightened `validate-sig` to reject proposition/hypothesis pairs inside `[[x T] ...]` with a clear structured error pointing to `(l/given [...] ...)`.
   - Added negative test `lemma-hyp-in-sig = :refused` in `src/lemma_run.jank` + `tools/expected-status.txt`, and updated `CONVENTIONS.md` & `SUPPORT.md`.
   - **Verification:** `./tools/prove-all.sh --jobs 6` (`exit=0`, `shards=23`, `checks=738`, `ok=642`, `error=96`, `values=275`, `unexpected=0`, `460/460 = 100.0%`, `AUDIT_REPORT.md` regenerated cleanly).

---

## 26. General `jank2lean` Roadmap (`SUPPORT.md` Open Items) — Done

Closed all remaining planned language/type features in `SUPPORT.md` (all in pure jank + `jank2lean`, zero new `.lean` files, standard Lean axioms only):

1. **User-Defined Recursive Inductive Datatypes (`l/defdata` / `l/defadt` / `l/match`) — Done:**
   - Added live-executable + Lean `inductive`-generating `l/defdata` and `l/match` (`src/jank2lean.jank`, `src/jank2lean/schema.jank`, `src/jank2lean/runtime.jank`) with automatic `Inhabited`/`DecidableEq`/`Repr`, structural recursion, and `l/induction` over hyphenated & recursive constructors.
   - Verified in `src/adt_run.jank`: recursive `ArithExpr` constant-folding optimizer soundness (`adt-opt-arith-sound`) + negative bad-opt mutant (`adt-mutant-bad-opt-fails`), `NatTree` mirror involution & size/sum preservation, `NatList` append associativity & length, plus live execution conformance (`adt-live-exec = true`).
2. **D3.2 Protocols, Multimethods & Records (`l/defprotocol`, `l/extend-protocol`, `l/defmulti`, `l/defmethod`, `l/defrecord`, `l/reify`) — Done:**
   - Closed-dispatch protocol/multimethod/record translation (`src/dispatch_run.jank`): typed `Vec2` record laws, `Measurable` protocol on `Shape` + `l/reify` linear perimeter / quadratic area scaling laws + negative linear-area mutant, and closed-dispatch `eval-cmd` multimethod determinism, plus live execution conformance (`dispatch-live-exec = true`).
3. **IEEE 754 Floating-Point Proofs (`:f64`, `l/f64-nan?`, `l/f64-inf?`, `l/f64-finite?`, `l/f64-abs`) — Done:**
   - Native Lean `Float` arithmetic & predicates plus universal $2^{64}$ bit-level IEEE 754 binary64 proofs (`src/float_safety_run.jank`): trichotomy partition (`float-ieee-partition`), negation involution (`float-ieee-neg-involutive`), `abs` idempotence (`float-ieee-abs-idempotent`), NaN-safe finite clamping (`float-ieee-safe-clamp`), negative unchecked-NaN mutant (`float-mutant-unchecked-nan-fails`), and native `:f64` Lean `Float` + live jank `double` conformance (`float-f64-native-conformance`, `float-live-conformance = true`).

---

## 27. Lower-Level Verification: LLVM IR Translation Validation, Byte-Level Memory Proofs & Native Kernel ISA Equivalence — **Done**

Extended `jank2lean` verification below Analyzer IR down toward the LLVM IR, byte-level memory slice, and ARM64/x86-64 ISA layers (all models and proofs written in pure `.jank` → Lean 4, zero new `.lean` files, standard Lean axioms only; honest scope: LLVM IR and ARM64/x86-64 instruction lists are transcribed from real `clang++ -O2` output and checked against pure-jank executable models — there is no automated LLVM bitcode or Mach-O/ELF binary parser):

1. **LLVM IR Bitvector Translation Validation (`src/jank2lean/llvm_ir.jank`, `src/llvm_validation_run.jank` — 6 checks + live conformance):**
   - Pure-jank typed 32-bit bitvector SSA LLVM IR interpreter (`l/defdata LlvmVal` with `:lv-i32`, `:lv-i1`, `:lv-poison`; `l/defdata LlvmInstr` covering `const`/`add`/`add-nuw`/`sub`/`mul`/`udiv`/`urem`/`and`/`or`/`xor`/`shl`/`lshr`/`icmp`/`select`/`ret`) with explicit `nuw`/div-by-zero/shift-oversize poison propagation and 64-bit lifted exact addition (`u32-add-exact`).
   - Universal (`∀`) bit-exact translation-validation proofs matching Apple Clang 16 `-O2 -emit-llvm` output against REAL `raft.core/quorum` (`llvm-quorum-translation-valid`, proving zero `add nuw` poison across all `< 2^32` peer counts), REAL C++ `raft_cpp::Crc32BitStep::spec_step` (`llvm-crc32-step-translation-valid`), REAL `raft.bin/pack-u32` (`llvm-pack-u32-translation-valid`), and exact `add nuw` poison boundary (`llvm-add-nuw-poison-boundary`), plus 2 negative mutants (`llvm-mutant-bad-crc32-poly-fails`, `llvm-mutant-nuw-ignores-overflow-fails`) and live execution conformance (`llvm-live-conformance = true`).
2. **Byte-Level Memory & Unchecked-Indexing Proofs (`src/jank2lean/mem.jank`, `src/mem_safety_run.jank` — 7 checks + live conformance):**
   - Pure-jank byte-addressed memory slice model (`MemSlice`: `base`, `len`, `align`, `mutable?`, `alive?`, `bytes`; `l/defdata MemReadRes`, `MemWriteRes` distinguishing `:mr-ok`/`:mr-oob`/`:mr-uaf`/`:mw-ro`) plus `jank2lean/runtime.jank` upgrades (topo-splitting pre-ADT vs post-ADT structs and `"Nat"` `ir-type` inference on arithmetic).
   - Universal (`∀`) theorems connecting REAL `raft.bin/reader-can-read?`, `raft.bin/pack-u32`, and `raft.bin/u32-b0..b3`: static elimination of runtime bounds checks (`mem-reader-guard-implies-safe-unchecked-read`), post-`mem-free` UAF rejection (`mem-free-rejects-all-reads-and-writes`), read-only & OOB rejection (`mem-ro-and-oob-rejected`), valid subslice preservation (`mem-subslice-preserves-bytes`), big-endian `u32` write-read roundtrip & frame preservation (`mem-u32-be-write-read-roundtrip-and-frame`), plus 2 negative mutants (OOB write, UAF read) and live execution conformance (`mem-live-conformance = true`).
3. **ARM64 / x86-64 Native Kernel ISA Semantics (`src/jank2lean/isa.jank`, `src/isa_kernel_run.jank` — 5 checks + live conformance):**
   - Executable pure-jank 32-bit register-machine ISA interpreters for BOTH ARM64 (`A64State`/`A64Instr`) and x86-64 (`X64State`/`X64Instr`).
   - Universal (`∀`) machine-code equivalence proofs: ARM64 CRC32 bit-step ≡ REAL C++ `Crc32BitStep::spec_step` (`isa-arm64-crc32-matches-cpp-spec`), cross-ISA x86-64 ≡ ARM64 ≡ C++ equivalence (`isa-x64-crc32-matches-arm64-and-cpp`), x86-64 `pack-u32` ≡ REAL `raft.bin/pack-u32` (`isa-x64-pack-u32-matches-real-bin`), ARM64 `quorum` ≡ REAL `raft.core/quorum` (`isa-arm64-quorum-matches-real-core`), plus corrupted-polynomial negative mutant (`isa-mutant-arm64-bad-crc32-poly-fails`) and live execution conformance (`isa-live-conformance = true`).

---

## 28. The Hitchhiker's Guide to Logical Verification (2025) in Idiomatic Jank (`hitchhikers-guide/`) — **Done**

Created the standalone, runnable jank tutorial subproject at `/Users/pfeodrippe/dev/jankifier/hitchhikers-guide/` containing idiomatic `jank2lean` translations of **all 14 chapters** from *The Hitchhiker's Guide to Logical Verification (2025 Desktop Edition)* (`https://github.com/lean-forward/logical_verification_2025/blob/main/hitchhikers_guide_2025_desktop.pdf`), with exact chapter/section/page citations, standard Lean axioms only, zero `sorry`, and zero new `.lean` files:

1. **Indexed 2025 Desktop Edition TOC & Companion Lean Sources:**
   - Cross-referenced exact chapter numbers, section titles, and Desktop Edition page numbers (pp. 3–198) in `hitchhikers-guide/README.md` alongside a Lean 4 ↔ idiomatic jank Rosetta Stone.
2. **Standalone Project Layout & Full 14-Chapter Verification (`hitchhikers-guide/`):**
   - **Part I — Basics (`ch01`–`ch04`, pp. 3–54):** `ch01_types_and_terms.jank` (7 theorems), `ch02_programs_and_theorems.jank` (9 theorems), `ch03_backward_proofs.jank` (11 theorems, incl. Gauss sum), `ch04_forward_proofs.jank` (9 theorems, incl. `Forall.one_point`, `beast-666`, calculational `(a+b)^2`, PAT, De Morgan).
   - **Part II — Functional–Logic Programming (`ch05`–`ch08`, pp. 57–125):** `ch05_functional_programming.jank` (6 theorems: `RGB` `l/defrecord`, `Weightable` `l/defprotocol`, `bcount ≤ len`, `BTree` mirror), `ch06_inductive_predicates.jank` (7 theorems: `Even` parity/closure, Tennis `Score` transition system), `ch07_effectful_programming.jank` (4 theorems: `sum257` + all 3 monad laws for `Option`, `Exceptions`, and `State`), `ch08_metaprogramming.jank` (5 theorems: tactic combinators, Lisp `defmacro` theorem synthesis, reflected `MetaExpr` verified simplifier).
   - **Part III — Program Semantics (`ch09`–`ch11`, pp. 129–158):** `ch09_operational_semantics.jank` (5 theorems: `WHILE` big-step & small-step semantics + `SWAP` agreement; also uncovered and fixed `ir-peel-adt-field-lets` unwrapping `cpp_conversion` in `runtime.jank`), `ch10_hoare_logic.jank` (8 theorems + 1 lemma: soundness of all 6 Hoare rules + partial & total correctness of `ADD`), `ch11_denotational_semantics.jank` (6 theorems: relational algebra + Knaster–Tarski Least Fixpoint Theorem + `while` monotonicity).
   - **Part IV — Mathematics (`ch12`–`ch14`, pp. 161–198):** `ch12_logical_foundations.jank` (6 theorems: `propext`, DNE, Peirce's Law, quotient construction of `ℤ = (ℕ × ℕ) / ≈`), `ch13_mathematical_structures.jank` (4 theorems: `Int2` Abelian Group / Ring / Field, multiset multiplicity invariance, `ℕ` linear order), `ch14_rational_and_real_numbers.jank` (5 theorems + 1 lemma: exact quotient construction of `ℚ` + ring laws, Cauchy sequences for `ℝ`).
   - Total: **92 verified `defthm`s + 2 `deflemma`s** across all 14 chapters, verified standalone via `./hitchhikers-guide/run-all.sh` (4 parallel batches, standard Lean axioms only, zero `sorry`).

---

## 29. Jepsen, Antithesis & TLA+ Hardening: Production Bug Fixes (#37–#40) & Missing Consensus/Linearizability/Crash Properties — **Done**

Audited `src/raft/` and `src/raft/proof/` against real-world failure modes documented by **Jepsen** (etcd, Redpanda #3003, NATS 2.12, RethinkDB, Redis-Raft, ScyllaDB), **Antithesis** (`hashicorp/raft#746`, `etcd-io/raft#558`, rqlite liveness, etcd stale reads), and **TLA+ / Ongaro PhD** (Figure 8, §4.1 2015 reconfiguration erratum, §6.4 `ReadIndex`, §7 Figure 13 Rule 7 `InstallSnapshot` livelock, §9.6 `PreVote`, §3.10 `TimeoutNow`). Uncovered **4 real bugs in our production Raft code** and **13 missing general system/protocol properties**:

1. **Fix 4 Real Production Raft Bugs:**
   - **Bug #37 (`src/raft/core.jank/append-response-state`):** Out-of-order / duplicate / stale `AppendEntriesResponse` (or stale `InstallSnapshot` ack) overwrote `:match[from]` and `:next[from]` without monotonicity guard, allowing `:match` and `:next` to regress. Fix: only update `:match` when `match-index > old-match` and advance `:next` via `(max (next-index s from) (inc match-index))`.
   - **Bug #38 (`src/raft/protocol.jank/handle-pre-vote`, `pre-vote-grant-condition?`, `record-pre-vote`):** Active `:leader` could grant PreVotes to challengers; `record-pre-vote` accepted any delayed old-term `:pre-vote-response` with `term <= next-term` and did not check `(= (:role state) :follower)`. Fix: leaders never grant PreVotes; granted replies echo `(:term msg)`; `record-pre-vote` requires `(= (:role state) :follower)` and exact `(= (:term msg) (:next-term pv))`.
   - **Bug #39 (`src/raft/protocol.jank/apply-snapshot-chunk`, `install-reassembled`):** Continuation chunks did not check `(= (:last-included-term stream) (:last-included-term chunk))` (allowing cross-term chunk splicing), and `install-reassembled` dropped `:snapshot-client-results` (breaking client deduplication after chunked snapshot install). Fix: enforce `:last-included-term` equality on continuations and preserve `:snapshot-client-results` via `install-reassembled` / `snapshot-chunk`.
   - **Bug #40 (`src/raft/ops.jank/handle-timeout-now`):** Delayed `:timeout-now` could disrupt an active `:leader`, did not verify `(= (:to msg) (:id state))`, and when `msg.term > state.current-term` started an election at `state.current-term + 1 <= msg.term` (obsolete term). Fix: require `(= (:to msg) (:id state))` and `(= (:role state) :follower)`, and advance via `core/step-down` to `(:term msg)` before `core/start-election` so the transferee always campaigns at `(max current-term msg.term) + 1 > msg.term`.
2. **Prove 13 General Consensus / Linearizability / Crash-Recovery Theorems + 4 Real Negative Mutants (`src/raft/proof/consensus_safety.jank`, registered in `tools/manifest.txt`, `tools/prove-parallel.py`, `tools/expected-status.txt`):**
   - `raft-deposed-leader-readindex-exclusion` (quorum intersection rules out split-brain stale ReadIndex after a newer leader is elected),
   - `raft-cross-leader-monotonic-read-and-ryw` (cross-leader Read-Your-Writes + Monotonic Reads + Elle linearizability),
   - `raft-figure8-no-indirect-prior-term-commit` (Ongaro Figure 8: never commit prior-term entries directly),
   - `raft-no-uncommitted-sm-read` (uncommitted log entries never leak into `committed-commands-vec` or `sm/state-kv`),
   - `raft-append-response-monotonicity-and-ooo` (Bug #37: `:match`, `:next`, `:commit-index` never regress on out-of-order/stale responses),
   - `raft-append-entries-idempotent-and-no-truncation` (Raft §5.3: matching/reordered/duplicate `AppendEntries` never truncates matching suffixes or regresses `:commit-index`),
   - `raft-uncommitted-config-rollback-and-single-pending` (Ongaro 2015 §4.1: single pending config + automatic rollback of uncommitted config on conflicting `AppendEntries`),
   - `raft-removed-node-isolation` (non-member nodes cannot start elections/pre-votes/transfers and their votes/acks are ignored),
   - `raft-install-snapshot-monotonic-and-livelock-free` (Figure 13 Rule 7: monotonic commit/snapshot index, matching suffix retained, conflicting suffix discarded),
   - `raft-prevote-stale-response-and-active-leader-immunity` (Bug #38),
   - `raft-chunked-snapshot-client-dedup-and-term-guard` (Bug #39),
   - `raft-timeout-now-strict-term-and-leader-immunity` (Bug #40),
   - `raft-wal-crash-recovery-atomic-vote` (arbitrary torn WAL tail always recovers cleanly with exact atomic term+vote),
   - plus 4 real non-vacuity negative mutants (`raft-mutant-figure8-indirect-commit-fails`, `raft-mutant-ooo-match-regression-fails`, `raft-mutant-stale-prevote-response-fails`, `raft-mutant-nonatomic-vote-loss-fails`).

---

## 30. Automated Binary/LLVM Ingestion, Full Memory/Flags/ABI ISA Semantics, and Proof-Producing D2 Translation Certificates (TCB Reduction) — **Done**

Closed the remaining three structural gaps below the jank/C++ source level and inside `jank2lean`'s own TCB (all implemented in pure `.jank` → Lean 4, zero new `.lean` files, standard Lean axioms only, registered in shard `section30-lower-tcb`):

1. **Automatic LLVM `.ll` / Mach-O 64-bit (ARM64) / ELF 64-bit (x86-64) Binary Ingestion & Machine-Code Decoders (`src/jank2lean/bin_ingest.jank`, `src/binary_ingest_run.jank` — 8 checks + live conformance):**
   - Pure-jank Mach-O 64-bit (`0xFEEDFACF`, `CPU_TYPE_ARM64`, `LC_SEGMENT_64`) and ELF 64-bit (`0x7F E L F`, `EM_X86_64`, `SHT_PROGBITS`) header validators & `.text` section extractors.
   - Pure-jank ARM64 32-bit opcode bitfield decoder (`decode-a64-bytes-4` / `decode-a64-bytes`, non-recursive fold) and x86-64 variable-length ModRM/SIB decoder (`decode-x64-at` / `decode-x64-bytes`), plus pure-jank LLVM `.ll` SSA compiler (`compile-ll-ops`), verified by Lean's kernel (`l/decide-kernel`) on verbatim Apple Clang 16 `-O2` ARM64 Mach-O bytes, x86-64 ELF bytes, and `-S -emit-llvm` `.ll` IR.
   - Universal (`∀`) end-to-end binary-to-source theorems (`bin-macho64-arm64-quorum-valid`, `bin-elf64-x64-quorum-valid`, `bin-arm64-raw-crc32-matches-cpp`, `bin-x64-raw-crc32-matches-arm64-and-cpp`, `bin-arm64-raw-pack-u32-matches-real-bin`, `bin-ll-ingested-quorum-and-crc32-valid`) matching REAL `raft.core/quorum`, `raft.bin/pack-u32`, and C++ `raft_cpp::Crc32BitStep::spec_step`, plus 2 negative mutants (`bin-mutant-flipped-a64-bit-fails`, `bin-mutant-corrupt-macho-magic-fails`) and live conformance (`bin-ingest-live-conformance = true`).
2. **Full-ISA Memory Load/Store + Condition Flags (Sail ARMv8-A NZCV / Intel SDM RFLAGS) + Calling-Convention ABI (`src/jank2lean/isa_full.jank`, `src/isa_full_run.jank` — 8 checks + live conformance):**
   - Pure-jank ARM64 (`A64FullState`/`A64FullInstr`) and x86-64 (`X64FullState`/`X64FullInstr`) full-ISA models wired to `jank2lean.mem/MemSlice` (`LDRB`/`STRB`/`MOV [mem]`), Sail ARMv8-A `AddWithCarry` `NZCV` (including exact `SUBS`/`CMP` NOT-borrow `C = (a >= b)` polarity vs Intel SDM `SUB`/`CMP` borrow `CF = (a < b)` polarity), and AAPCS64 (`x19..x22` + 16-byte aligned `sp` via `STP`/`LDP`) / SysV AMD64 (`rbx`/`rbp`/`r12` + `rsp` via `PUSH`/`POP`) calling-convention frames.
   - 5 universal (`∀`) theorems (`isa-full-sail-arm64-vs-x64-flag-duality`, `isa-full-arm64-mem-load-u32-be-matches-real-bin-and-abi`, `isa-full-arm64-abi-crc32-matches-cpp-and-abi`, `isa-full-x64-abi-crc32-matches-cpp-and-abi`, `isa-full-mem-and-stack-fault-isolation`) + 3 negative mutants (inverted ARM64 carry polarity, clobbered callee-saved `x19`, read-only store) + live conformance (`isa-full-live-conformance = true`).
3. **Auto-Generating D2 Translation Certificates & Deep-IR Composed Proofs (`src/jank2lean/d2_cert.jank`, `src/d2_cert_run.jank` — 11 checks + live conformance):**
   - Pure-jank non-recursive SSA deep IR interpreter (`D2Val`, `D2Instr`, `d2-step`, `d2-eval`) + automatic live Analyzer-IR compiler (`compile-live-fn-ir-form` calling `jank2lean.runtime/source-of` + `jank2lean.runtime/ir-analyze`) + proof-producing `def-auto-d2-cert` macro.
   - Automatically synthesized & discharged 7 D2 translation certificates straight from REAL live Analyzer IR (`raft.core/quorum`, `raft.bin/pack-u32`, `raft.bin/u32-b0..b3`, `raft.bin/reader-can-read?`), composed them with Raft specs into 3 **deep-IR-level theorems** directly over `d2-eval` (`d2-composed-quorum-strict-majority`, `d2-composed-u32-pack-unpack-roundtrip`, `d2-composed-reader-bounds-safety` — shrinking `runtime.jank`'s shallow codegen out of the TCB for certified functions), plus 1 negative mutant (`d2-mutant-buggy-shallow-quorum-fails`) and live conformance (`d2-cert-live-conformance = true`).

- **Final verified suite (`./tools/prove-all.sh --jobs 6`):** `exit=0`, `shards=26`, `checks=817` (`ok=702`, `error=115`, `values=284`, `known-failures=0`, `unexpected=0`), `raft_prod_fns=460/460 (100.0%)`, `AUDIT_REPORT.md` (`proved_defthms=251`, `mutants=63`).

---

## 31. Production-Grade Raft: Disk-Backed Segmented Storage & Streaming Snapshots, Client RPC + Leader Redirect + Session GC, kqueue/epoll Reactor, TLS Cert Hot-Reload, HTTP `/metrics`/`/healthz` & Multi-Fault Chaos — **Done**

Closed every remaining production-deployment gap so the Raft implementation is a complete, disk-backed, operationally hardened, 100%-Lean-proved distributed system (zero new `.lean` files, zero `defmodel` replacing jank code, standard Lean axioms only, `[lean-coverage]` gate maintained at **`100.0%` (`541/541`, `0` uncovered)**):

1. **31.1 Power-Loss Durability (`F_FULLFSYNC`), Segmented Checksummed WAL & Disk-Streamed Snapshots (`src/raft/durable.jank`, `src/raft/disk_store.jank`, `src/raft/proof/prod_storage_safety.jank` — 8 checks, `31/31` + `4/4` fns):**
   - Upgraded `durable.jank` `raft_fsync_fd`/`raft_sync_dir` to use `#ifdef F_FULLFSYNC` (`fcntl(fd, F_FULLFSYNC)` with automatic `fsync` fallback), plus minimal POSIX syscalls `raft_mkdir_p`, `raft_file_size`, `raft_pread_slice` + 4 pure-jank wrappers (`mkdir-p!`, `file-size`, `pread-slice`, `unlink-file!`).
   - Implemented segmented WAL (`seg-<id>.wal` + atomic `wal.manifest` + per-segment `(id, base-index, last-index, byte-size)` index), automatic segment rotation at `max-segment-bytes`, safe GC of sealed segments strictly below `snapshot-index` (never deleting the active segment or any segment covering `>= snapshot-index`), and deterministic multi-segment recovery tolerant of arbitrary torn tails.
   - Implemented disk-streamed CRC32 chunked snapshots (`snap-<term>-<index>.part` → atomic `fsync` + `rename` → `.dat` + `sync-dir!`) with on-demand `pread` chunk streaming (`stream-snapshot-chunk!`, `write-snapshot-chunk!`, `finalize-snapshot-file!`, `save-snapshot-streamed!`).
   - **Lean 4 Proofs (`prod_storage_safety.jank`, shard `raft-prod-storage`):** 6 positive theorems (`raft-seg-wal-rotation-clamp`, `raft-seg-wal-gc-safety`, `raft-stream-snap-ordering-finalize`, `raft-real-seg-wal-write-gc`, `raft-real-seg-wal-open-recover`, `raft-real-disk-snap-imperative`) + 2 negative mutants (`raft-storage-mutant-gc-active-fails`, `raft-storage-mutant-fin-incomplete-fails`).

2. **31.2 Client-Facing Binary RPC Server, Automatic Leader Redirect, Proposal Backpressure & Bounded Session GC (`src/raft/rpc.jank`, `src/raft/proof/prod_rpc_safety.jank` — 8 checks, `26/26` fns):**
   - Implemented length-prefixed binary TLV client/admin RPC server & client (`:kv-put`, `:kv-get`, `:read-index`, `:add-peer`, `:remove-peer`, `:add-learner`, `:promote-learner`, `:transfer-leadership`, `:status`) returning structured `{:ok false :error :not-leader :leader-hint ... :term ...}` from non-leaders and `{:ok false :error :overloaded}` under backpressure, plus auto-redirecting client (`rpc-call-with-redirect!`) with bounded `max-hops`.
   - Implemented bounded TTL + capacity client session deduplication (`prune-client-sessions`, `record-client-session`, `lookup-client-session`), proposal backpressure (`can-accept-proposal?`), and per-peer inflight `AppendEntries` window (`can-send-inflight?`, `record-inflight`, `ack-inflight`).
   - **2 Real Bugs Caught During Proving (`raft.rpc`):** (a) `(core/last-index (deref (:state srv)))` passed `RaftState` instead of `(:log ...)`; (b) `(some? frame)` on `(tcp/recv! cfd)` treated empty `""` (non-blocking `EAGAIN`) as a complete frame and closed client sockets prematurely — caught directly by Lean proof schema (`raft.tcp/recv!` returns `:string`, not `[:maybe :string]`) and fixed to `(> (count frame) 0)`.
   - **Lean 4 Proofs (`prod_rpc_safety.jank`, shard `raft-prod-rpc`):** 5 positive theorems (`raft-rpc-session-gc-bound-ttl`, `raft-rpc-backpressure-inflight`, `raft-rpc-dispatch-redirect`, `raft-real-rpc-transport`, `raft-real-rpc-handler-poll`) + 3 negative mutants (`raft-rpc-mutant-nonleader-fails`, `raft-rpc-mutant-unbounded-sess-fails`, `raft-rpc-mutant-backpressure-fails`).

3. **31.3 OS `kqueue`/`epoll` Reactor, Zero-Downtime mTLS Cert Hot-Reload & HTTP `/metrics`/`/healthz`/`/readyz` (`src/raft/reactor.jank`, `src/raft/tls.jank`, `src/raft/http_obs.jank`, `src/raft/proof/prod_ops_net_safety.jank` — 7 checks, `10/10` + `8/8` + `2/2` fns):**
   - Minimal thin C++ `kqueue` (macOS/BSD) / `epoll` (Linux) syscalls wrapped in pure hot-reloadable jank FD-registration lifecycle (`create!`, `add-fd!`, `del-fd!`, `wait!`, `close!`) with duplicate-add/del rejection and single-close guarantee.
   - Zero-downtime mTLS certificate hot-reload (`tls/reload-plan`, `tls/reload-contexts!`): constructs & validates replacement server+client `SSL_CTX` handles BEFORE swapping active refs and frees old contexts only after validation succeeds; any invalid/missing PEM leaves live contexts untouched with zero handle leak.
   - Non-blocking HTTP/1.1 observability server (`http_obs.jank`) serving `GET /metrics` (Prometheus exposition), `GET /healthz` (200 alive / 503 stopped), `GET /readyz` (200 member & ready / 503 otherwise), and 404/405 responses.
   - **Lean 4 Proofs (`prod_ops_net_safety.jank`, shard `raft-prod-ops-net`):** 4 positive theorems (`raft-reactor-lifecycle-guards`, `raft-tls-atomic-hot-reload`, `raft-http-obs-routing`, `raft-real-ops-net-imperative`) + 3 negative mutants (`raft-ops-mutant-reactor-dblclose-fails`, `raft-ops-mutant-tls-free-live-fails`, `raft-ops-mutant-healthz-200-fails`).

4. **31.4 Live End-to-End Hardening & Multi-Fault OS Chaos Suite (`src/raft_prod_hardening_run.jank`, `tools/raft-prod-chaos.sh`):**
   - `src/raft_prod_hardening_run.jank` registered in CI (`raft-prod-hardening-seg-wal-and-snap = true`, `raft-prod-hardening-rpc-http-reactor = true`).
   - `tools/raft-prod-chaos.sh` verified live: Part A (`openssl` CA + `v1`/`v2`/bad PEM live mTLS hot-reload with real TLS handshakes across every transition) + Part B (3 separate OS Raft processes running segmented WAL `F_FULLFSYNC` + `kqueue` + live `curl` `/healthz`/`/readyz`/`/metrics` + 4th OS client RPC process with `NotLeader` redirect from follower & dedup + `SIGKILL` of leader + torn tail injected into active `seg-3.wal` + failover to new leader + post-failover redirect + restart recovery & 3-node KV convergence on `{1 333, 2 222}`).
   - **Final verified suite (`./tools/prove-all.sh --jobs 6`):** `exit=0`, `shards=29`, `checks=840` (`ok=717`, `error=123`, `values=286`, `known-failures=0`, `unexpected=0`), `[lean-coverage] raft_prod_fns=541/541 (100.0%) uncovered=0 status=PASS`, `AUDIT_REPORT.md` (`proved_defthms=266`, `mutants=71`), plus rebuilt Clojars JARs (`jank2lean-0.1.0.jar`, `raft-0.1.0.jar`, `raft-proofs-0.1.0.jar`).

---

## 32. Unified Production `raft.cli/run-node!` Full-Stack Wiring, Streaming Disk Snapshots, Live `SIGHUP` mTLS Hot-Reload & Expanded D2 TCB Certificates — **Done**

Unified every Section 31 production subsystem directly inside the single production entrypoint `raft.cli/run-node!`, expanded disk-streamed snapshot transfer & automatic D2 deep-IR TCB certificates across the full Raft stack, and proved 100.0% of all production Raft functions with zero new `.lean` files and standard Lean axioms only:

1. **32.1 Live `raft.transport/reload-tls!`, Leader-Hint Tracking & Disk-Streamed Snapshot Transfer (`src/raft/transport.jank`, `src/raft/disk_store.jank`, `src/raft/rpc.jank`):**
   - Added live mutable context indirection (`tls-live-ctxs`, `active-server-ctx`, `active-client-ctx`) + `(transport/reload-tls! net cert key ca)` backed by Lean-proved `tls/reload-plan`, atomically rotating `SSL_CTX` handles with zero downtime and zero leaks on `SIGHUP`, and freeing active handles cleanly in `close-network!`.
   - Added pure Lean-proved leader-hint tracking (`rpc/leader-hint-for-msg`, `rpc/record-leader-hint!`) + universal theorem `raft-rpc-leader-hint-freshness-safety` in `src/raft/proof/prod_rpc_safety.jank`.
   - Added disk-to-disk streaming snapshot transfer (`disk-store/apply-disk-snap-chunk!`, `disk-store/stream-disk-snapshot-to-dir!`) and module-state helpers (`select-manifest-state`, `append-seg-wal-step!`, `gc-seg-wal-step!`), proved in `src/raft/proof/prod_storage_safety.jank`.

2. **32.2 Unified Production `raft.cli/run-node!` Entrypoint (`src/raft/cli.jank`, `src/raft/proof/full_coverage_cli_safety.jank` — 8 checks):**
   - Added `SIGHUP` signal handler (`raft_reload_requested`, `raft_clear_reload_flag`) and line-buffered stdout (`std::setvbuf(stdout, nullptr, _IOLBF, 0)` + `std::ios::unitbuf`) in `raft_install_signal_handlers()` so structured JSON logs flush immediately when redirected to files/pipes.
   - Wired all production env knobs directly into `raft.cli/run-node!`: `RAFT_WAL_DIR` + `RAFT_MAX_SEG_BYTES` (segmented `F_FULLFSYNC` WAL, rotation, streaming snapshot compaction + safe sealed-segment GC; legacy `RAFT_WAL_PATH` fallback), `RAFT_CLIENT_PORT` (binary TLV client/admin RPC with live `:leader-hint`), `RAFT_HTTP_PORT` (HTTP/1.1 `/metrics`, `/healthz`, `/readyz`), `RAFT_ELECTION_TIMEOUT_MS`, OS `kqueue`/`epoll` reactor, live `SIGHUP` `transport/reload-tls!`, strict `valid-optional-port?` validation, and leak-free `finally` teardown.
   - Re-proved REAL `raft.cli/run-node!` end-to-end in `src/raft/proof/full_coverage_cli_safety.jank` across TCP mode, mTLS mode, full production mode (`fcc-real-cli-run-node-full-prod`), invalid ID/peer-port/client-port rejections, and 2 negative mutants (`8/8` verified).

3. **32.3 Expanded Automated D2 Deep-IR Translation Certificates Across the Full Raft Stack (`src/jank2lean/d2_cert.jank`, `src/raft/proof/d2_raft_certs.jank` — shard `raft-d2-certs`, 15 checks + live conformance):**
   - Upgraded `jank2lean.d2-cert/def-auto-d2-cert` with `>=` lowering and automatic cross-function live Analyzer-IR inlining (`compile-live-fn-ir-info`).
   - Synthesized & kernel-checked 12 live Analyzer-IR D2 translation certificates across `raft.disk-store`, `raft.rpc`, `raft.reactor`, `raft.tls`, `raft.durable`, `raft.tcp`, and `raft.cli`, plus 2 composed deep-IR safety theorems directly over `d2-eval` (`d2-composed-prod-net-tls-reactor-safety`, `d2-composed-prod-rpc-storage-cli-safety`) and 1 negative non-vacuity mutant (`d2-raft-mutant-buggy-port-fails`), shrinking `runtime.jank` out of the TCB across the full Raft stack.

4. **32.4 Production Deployment Guide & Live `raft.cli/run-node!` Multi-Process OS Chaos (`packages/raft/README.md`, `tools/raft-prod-chaos.sh`):**
   - Upgraded `tools/raft-prod-chaos.sh` Part B to spawn 3 real OS processes running **`src/raft_cli_main.jank` (`raft.cli/run-node!`) directly** with OpenSSL mTLS, live `kill -HUP` (`SIGHUP`) mTLS cert hot-reload (`v1` → `v2`), segmented `F_FULLFSYNC` WAL (`RAFT_WAL_DIR`), `kqueue` reactor, `curl` `/healthz`/`/readyz`/`/metrics`, 4th OS client RPC `NotLeader` redirect + dedup across `SIGKILL` + torn `seg-3.wal` tail, and 3-node KV convergence (`PASS`).
   - Published production guide in `packages/raft/README.md`, rebuilt all 3 Clojars JARs (`jank2lean-0.1.0.jar`, `raft-0.1.0.jar`, `raft-proofs-0.1.0.jar`), and passed full CI:
     - **`./tools/prove-all.sh --jobs 6`:** `exit=0`, `shards=30`, `checks=858` (`ok=734`, `error=124`, `values=287`, `known-failures=0`, `unexpected=0`), `[lean-coverage] raft_prod_fns=556/556 (100.0%) total_proved_raft_vars=563 uncovered=0 min_gate=100.0% status=PASS`, regenerated `AUDIT_REPORT.md` (`proved_defthms=283`, `mutants=72`).
     - **`./tools/raft-prod-chaos.sh` & `./tools/raft-multiprocess-chaos.sh`:** both `PASS`.

---

## Appendix A: commands

```bash
cd /Users/pfeodrippe/dev/jankifier/lean-kernel
LEAN=/Users/pfeodrippe/dev/lean4/build/release/stage1/bin/lean

# Full manifest (baseline 322 s, ok=372 err=35 of which 7 unexpected)
LEAN_PATH="$PWD" $LEAN --load-dynlib="$PWD/libjank_embed.dylib" --run JankProve.lean

# Probe runner (move into tools/ in M0)
LEAN_PATH="$PWD" $LEAN --load-dynlib="$PWD/libjank_embed.dylib" --run /tmp/JankTry.lean <files…> <probe.jank>

# jank backend CTest (does NOT run the proofs)
cd /Users/pfeodrippe/dev/lean4 && make -C build/release test ARGS="-R 'jank'"
```

## Appendix B: where things are

| What | Where |
|---|---|
| Host elaboration and status | `JankHost.lean:77-101` (status at 95-100) |
| Proof macros (`defclaim`, `defthm`, `have-theorem`) | `src/jank2lean.jank:697-780` |
| Check pipeline, generated source, cache | `src/jank2lean/runtime.jank:5680-5878` |
| Lean prelude (map model) | `src/jank2lean/runtime.jank:5560-5600` |
| `nil?`/`some?` translation | `src/jank2lean/runtime.jank:881-882` |
| Raft core / cluster / server | `src/raft/core.jank`, `src/raft/cluster.jank`, `src/raft/server.jank` |
| Model layouts and schemas | `src/raft/proof/model.jank` |
| Election invariant statements | `src/raft/proof/election.jank:1187-1580` |
| Run-fuel inductions | `src/raft/proof/election.jank:7646-8010` |
| Quorum and majority intersection | `src/raft/proof/quorum.jank`, `src/raft/proof/votes.jank:224-308` |
| Soundness probes from this review | `/private/tmp/claude-501/s/235464513159/scratchpad/probe/` (move into `src/soundness_run.jank` in M1) |
