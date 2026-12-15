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
