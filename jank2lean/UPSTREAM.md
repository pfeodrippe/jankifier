# Notes on jank behavior

Findings about jank itself, made while modeling it in Lean. These are local
notes only. By the owner's decision (2026-12-14), nothing here is filed to jank:
jank2lean models jank as it is.

## 1. Integer overflow: 32-bit wrap for small ints, undefined behavior in C++

**Status:** local note, not to be filed. Found 2026-12-14 (MASTER_PLAN §0, T6). jank at
`ceec33719`.

### Summary

`(+ 2147483647 1)` is `-2147483648`, but `(+ 2147483648 1)` is `2147483649` and
`(inc 2147483647)` is `2147483648`. Integer arithmetic wraps at 32 bits when both
operands happen to fit in an `i32`, and at 64 bits otherwise. Clojure's `+`
throws on long overflow, so in Clojure this program does not silently produce a
negative number.

Both wraps are C++ signed overflow, which is undefined behavior. The results
below are what the current clang build happens to do. Another compiler,
optimization level or inlining decision may give a different answer.

### Reproduction

```clojure
(def i32max 2147483647)
(+ i32max 1)                ; => -2147483648   (32-bit wrap)
(* i32max 2)                ; => -2
(* 65536 65536)             ; => 0
(+ i32max i32max)           ; => -2
(inc i32max)                ; => 2147483648    (no wrap: inc differs from (+ x 1))
(dec -2147483648)           ; => -2147483649
(quot -2147483648 -1)       ; => 2147483648
(+ 2147483648 1)            ; => 2147483649    (operand is not small: 64-bit)
(+ 9223372036854775807 1)   ; => -9223372036854775808  (64-bit wrap)
(* 4294967296 4294967296)   ; => 0
(inc 9223372036854775807)   ; throws
(- -9223372036854775808)    ; => 9223372036854775808 (prints out of i64 range)
(bit-shift-left 1 64)       ; => 1             (count taken mod 64)
```

So the same mathematical operation gives different results depending on the
runtime representation of its operands:

- `(+ x 1)` and `(inc x)` disagree at `x = 2147483647`.
- A counter that is a `small_integer` wraps to negative at 2^31. The same counter,
  if it ever held a larger value, keeps growing.

### Cause

`obj::small_integer::data` is `i32` (`include/cpp/jank/runtime/obj/number.hpp`).
The boxed `add` (`include/cpp/jank/runtime/core/math.hpp`, `make_box(typed_l->data
+ typed_r->data)`) adds the operands in their own C++ types:

- `i32 + i32` is a 32-bit `int` addition that overflows (UB), and `make_box` then
  re-boxes the wrapped value.
- `i64 + i32` is computed in 64 bits, so it does not wrap at 2^31. `i64 + i64` can
  still overflow (UB).

`sub` and `mul` have the same shape. `inc` adds `1ll` (`unchecked_inc`, `math.cpp`), so it
widens to 64 bits first, which is why it disagrees with `(+ x 1)`. `promoting_add` uses `__builtin_add_overflow` and is
correct; the default `+` path does not.

### What a fix would look like (for reference only)

Make the boxed integer operations compute in `i64` regardless of
representation, and check for overflow (`__builtin_*_overflow`). Then either
throw, as Clojure's `+` does, or promote. The representation (`small_integer`
vs `integer`) would then be invisible to programs, as it presumably is meant to
be.

### Evidence

`lean-kernel/src/int_conformance_run.jank` runs 41 such cases on the live
runtime. The Lean model in jank2lean's prelude (`jank_add`, `jank_sub`,
`jank_mul`, ...) reproduces all 41, so the behavior is pinned exactly. If jank
changes it, the conformance test names the rows that moved.

## 2. A loop local keeps the type of its initial value

**Status:** local note, not to be filed. Found 2026-12-14.

```clojure
(loop [i 0 acc 0]
  (if (= i 4) acc (recur (inc i) (+ acc 0.5))))   ; => 0, Clojure gives 2.0
(loop [i 0 acc 0.0]
  (if (= i 4) acc (recur (inc i) (+ acc 0.5))))   ; => 2.0
```

A `loop` local initialized with an integer literal stays an integer, so recurring
with a double truncates it. The same happens inside a `defn` and with `let`-bound
inputs. For jank2lean this is a translation-soundness item (T7 in MASTER_PLAN): the
Lean model of such a loop computes `2.0`. It must either model the truncation or
reject loops whose recur type differs from the initial type.

---

## 3. `promoting_sub` (`-'`) overflows `i64` instead of using its `native_big_integer`

**Where:** `src/cpp/jank/runtime/core/math.cpp:123-127`

```cpp
if(__builtin_sub_overflow(l_val, typed_r->data, &res))
{
  native_big_integer const l{ l_val };
  return make_box<obj::big_integer>(l_val - typed_r->data); // BUG: l_val instead of l!
}
```

`l` is constructed and ignored; `l_val - typed_r->data` performs overflowing signed `i64` subtraction (C++ UB), turning `(-' -9223372036854775808 1)` into `+9223372036854775807N` instead of `-9223372036854775809N`.

**Proposed fix (proved in `test/jank_lang_safety.jank`):** `return make_box<obj::big_integer>(l - typed_r->data);`.

## 4. `quot` and `is_equiv` (`==`) narrow `i64` through `f64` (`to_real`)

**Where:** `src/cpp/jank/runtime/core/math.cpp:321-346` (`quot`) and `469-490` (`is_equiv`)

Both convert integer operands via `to_real` (`f64`, 53-bit significand). Above $2^{53}$:
- `(quot 9007199254740993 1)` rounds to `9007199254740992`, breaking `(quot x y) * y + (rem x y) = x`.
- `(== 9007199254740992 9007199254740993)` returns `true`, breaking exact integer equivalence.

**Proposed fix (proved in `test/jank_lang_safety.jank`):** exact integer fast-path in `i64` (with `INT64_MIN / -1` guard for `quot`).

## 5. Unchecked NaN-boxing of `f64` allows untagged values, type confusion, and wild pointer forgery

**Where:** `include/cpp/jank/runtime/oref.hpp:94-208`, `include/cpp/jank/runtime/core/make_box.hpp:82-85`

`tag(f64)` bit-casts any `f64` directly without canonicalizing NaNs:
- `0xFFF8_0000_0000_0000` (x86 `0.0 / 0.0` negative quiet NaN) satisfies `!(bits < max_real)` and matches *none* of `is_tagged_small_real`, `is_tagged_small_int`, `is_tagged_pointer`.
- `0xFFF9_0000_xxxx_xxxx` satisfies `is_tagged_small_int` (float → `i32` type confusion).
- `0xFFFA_xxxx_xxxx_xxxx` satisfies `is_tagged_pointer` (forges an arbitrary wild heap pointer).

**Proposed fix (proved in `test/jank_lang_safety.jank`):** canonicalize NaNs in `tag(f64)` to positive quiet NaN `0x7FF8_0000_0000_0000ull`.

## 6. Hash/equality contract broken between `small_integer`/`integer` and `big_integer`

**Where:** `src/cpp/jank/runtime/obj/big_integer.cpp:116-175`, `src/cpp/jank/runtime/obj/number.cpp:134-226`

`(= 1 1N)` is `true`, but `small_integer`/`integer` hash with `hash::integer(i64)` while `big_integer::to_hash` hashes Boost multiprecision limbs with `hash_combine(sign, limbs)`. Consequently `(hash 1) != (hash 1N)`, breaking hash-map lookups and allowing duplicate `1`/`1N` entries in hash-sets.

**Proposed fix (proved in `test/jank_lang_safety.jank`):** in `big_integer::to_hash`, delegate values in `[INT64_MIN, INT64_MAX]` to `hash::integer(static_cast<i64>(data))`.

## 7. Unmasked bitwise shift counts cause C++ undefined behavior

**Where:** `src/cpp/jank/runtime/core/math.cpp:530-584`

`bit_shift_left`, `bit_shift_right`, `bit_unsigned_shift_right`, `bit_set`, `bit_clear`, `bit_flip`, and `bit_test` shift by raw `r_data` without masking `& 63` (C++ UB for `r < 0` or `r >= 64`, and signed left-shift UB on `1ll << 63`).

**Proposed fix (proved in `test/jank_lang_safety.jank`):** mask `auto const s{ static_cast<u64>(r_data) & 63ull };` and use unsigned shifts for left/logical-right shifts.

## 8. Atom concurrency bugs: re-entrant watch deadlock, non-atomic `reset!`, spurious `compare-and-set!`

**Where:** `src/cpp/jank/runtime/obj/atom.cpp:43-63, 215-226`

1. `notify_watches` holds `a->watches.rlock()` while invoking user callbacks; a watch calling `remove-watch` or `add-watch` self-deadlocks on `wlock()`.
2. `atom::reset` executes `val.load()` followed by `val = o.raw()` instead of `val.exchange(o.raw())`, allowing watches to observe stale `old_val` transitions under concurrency.
3. `atom::compare_and_set` calls `val.compare_exchange_weak` outside a loop, permitting spurious CAS failure on LL/SC architectures (ARM64) even with zero contention.

**Proposed fix (proved in `test/jank_lang_safety.jank`):** copy the immutable `watches` persistent map pointer under `rlock` and release before invoking callbacks; use `val.exchange(o.raw())` in `reset`; use `val.compare_exchange_strong` in `compare_and_set`.

## 9. `ratio::create` bypasses `small_integer` boxing on integer reduction

**Where:** `src/cpp/jank/runtime/obj/ratio.cpp:96`

`make_box<integer>(big_integer::to_i64(data.numerator))` allocates a heap `obj::integer` even for values fitting in `i32`, violating `make_box(i64)`'s small-integer invariant (and interacting with Bug #1 so `(+ (/ 4294967294 2) 1)` disagrees with `(+ 2147483647 1)`).

**Proposed fix (proved in `test/jank_lang_safety.jank`):** `return make_box(big_integer::to_i64(data.numerator));`.

## 10. `clojure.core/defmethod` expands to private `clojure.core/defmethod*`, and `defprotocol`/`defrecord`/`reify` are not yet in `clojure.core`

**Status:** local note, not to be filed. Found 2026-12-20 (MASTER_PLAN §26).

### Summary

- Using `clojure.core/defmethod` from any user namespace fails during analysis with: `The var clojure.core/defmethod* is private and can only be accessed from namespace clojure.core`.
- `clojure.core/defprotocol`, `clojure.core/defrecord`, and `clojure.core/reify` are not yet defined in jank's `clojure.core`.
- `jank2lean` provides live-executable, Lean-verifiable `l/defdata`, `l/match`, `l/defrecord`, `l/defprotocol`, `l/extend-protocol`, `l/defmulti`, `l/defmethod`, and `l/reify` directly (`test/adt_run.jank`, `test/dispatch_run.jank`).

## 11. The process crashes on exit after an exception's stack trace was made

**Status:** local note, not to be filed. Found 2026-12-22 (public build of 2026-12-17).

After any exception whose stack trace was resolved, even a caught one, `llvm_shutdown` ends in a
null dereference: `object_tracker::remove_jit_debug_objects` → `cpptrace`'s
`jit_object_manager::remove_jit_object` → `dwarf_dealloc_die`. Buffered output is lost and the exit
code is 139. `jank2lean.main` flushes and calls `_Exit` instead (`src/jank2lean/main.jank`).

## 12. On macOS, a JIT binds OpenSSL's functions to LibreSSL or BoringSSL

**Status:** local note, not to be filed. Found 2026-12-22.

System frameworks bring `/usr/lib/libssl.48.dylib` and `libboringssl.dylib` into the process, and
the JIT looks a name up in the whole process before the libraries given with `-l`. So
`SSL_CTX_new` came from BoringSSL and `TLS_server_method` from LibreSSL, while the headers were
OpenSSL's, and the first call crashed. `raft.tls` takes each function from the library its headers
are of (`raft_openssl_function`).
