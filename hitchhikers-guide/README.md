# The Hitchhiker's Guide to Logical Verification (2025 Desktop Edition) — in Idiomatic Jank

Standalone runnable tutorial project translating all **14 chapters** of [*The Hitchhiker's Guide to Logical Verification* (2025 Desktop Edition)](https://github.com/lean-forward/logical_verification_2025/blob/main/hitchhikers_guide_2025_desktop.pdf) into idiomatic Clojure/jank proofs checked directly by the Lean 4 kernel via `jank2lean`.

Every chapter:
- Runs live in jank **and** translates into Lean 4 with **zero hand-written `.lean` files**, **zero `sorry`**, and **standard Lean axioms only** (`propext`, `Classical.choice`, `Quot.sound`).
- Uses the single canonical `jank2lean` DSL: strictly typed inputs `[[x T] ...]`, lexical preconditions `(l/given [h1 (pred1 x) _ (pred2 x)] concl {:proof [...]})`, `l/defdata` / `l/match`, `l/defrecord`, `l/defprotocol`, and `l/induction` / `l/cases`.
- Cites exact chapter, section, and page numbers from the **2025 Desktop Edition**.

---

## Quickstart

You need [jank](https://jank-lang.org), Leiningen, [Babashka](https://babashka.org) and
[elan](https://github.com/leanprover/elan) ([on Linux, two more](../jank2lean/README.md#quickstart)).
Jack in from your editor (`cider-jack-in`, or "Jack-in" with Leiningen in Calva), or run
`lein repl` in this folder. Then load a chapter and look at its theorems:

```clojure
(require '[hitchhikers.ch02-programs-and-theorems :as ch02] '[jank2lean :as l])
(l/check-ns! 'hitchhikers.ch02-programs-and-theorems)
(l/print-audit)
```

[Writing a proof at the REPL](../jank2lean/README.md#writing-a-proof-at-the-repl) shows how to
go on from a goal that is left.

All 14 chapters, in parallel:

```sh
../jank2lean/tools/prove-all.sh --jobs 4
```

---

## Chapter & Page Cross-Reference (2025 Desktop Edition)

| Part | Chapter | Desktop Ed. Pages | Jank Module | Key Topics & Verified Theorems |
|---|---|---|---|---|
| **I. Basics** | **1. Types and Terms** | pp. 3–9 | [ch01_types_and_terms.jank](src/hitchhikers/ch01_types_and_terms.jank) | Types, currying, lambdas, lexical shadowing, combinators (`id-nat`, `const-nat`, `comp3`, `flip-nat`, `apply-twice`) |
| **I. Basics** | **2. Programs and Theorems** | pp. 11–21 | [ch02_programs_and_theorems.jank](src/hitchhikers/ch02_programs_and_theorems.jank) | Inductive `MyNat`, `AExp`, `NatList`; structural recursion (`my-add`, `my-mul`, `my-power`, `my-iter`, `my-reverse`, `eval-aexp`); commutativity, associativity, `reverse` involution |
| **I. Basics** | **3. Backward Proofs** | pp. 23–35 | [ch03_backward_proofs.jank](src/hitchhikers/ch03_backward_proofs.jank) | Tactic mode (`l/exact`, `l/apply`, `l/rfl`, `l/rw`, `l/simp`, `l/if`, `l/induction`), connectives/quantifiers, Gauss sum `2 * sum(n) = n * (n + 1)` |
| **I. Basics** | **4. Forward Proofs** | pp. 37–54 | [ch04_forward_proofs.jank](src/hitchhikers/ch04_forward_proofs.jank) | Forward `l/have` chains, `Forall.one_point` & `beast-666`, `Exists.one_point`, calculational `(a+b)^2`, PAT / Curry–Howard, De Morgan |
| **II. Functional–Logic** | **5. Functional Programming** | pp. 57–76 | [ch05_functional_programming.jank](src/hitchhikers/ch05_functional_programming.jank) | No-junk/no-confusion (`succ ≠ self`), `fact ≥ 1`, `RGB` `l/defrecord` shuffle, `l/defprotocol` `Weightable`, `bcount ≤ len`, `BTree` mirror involution & size |
| **II. Functional–Logic** | **6. Inductive Predicates** | pp. 77–95 | [ch06_inductive_predicates.jank](src/hitchhikers/ch06_inductive_predicates.jank) | `Even` (`even-rec?`, `even-exist? ↔ k % 2 = 0`, closure under `+`/`*`), Tennis `Score` transition system (`¬ s ↝ 0–0`, absorbing game states, reachability to deuce) |
| **II. Functional–Logic** | **7. Effectful Programming** | pp. 97–111 | [ch07_effectful_programming.jank](src/hitchhikers/ch07_effectful_programming.jank) | `sum257` & all 3 Monad Laws proved for `OptNat` (Option), `ExcNat` (Exceptions), and `StPair` (Mutable State) |
| **II. Functional–Logic** | **8. Metaprogramming** | pp. 111–125 | [ch08_metaprogramming.jank](src/hitchhikers/ch08_metaprogramming.jank) | Tactic combinators (`l/first-of`), Lisp `defmacro` theorem synthesis (`def-arith-law`), reflected `MetaExpr` AST & verified simplifier (`ch08-reflect-simp-sound`) |
| **III. Program Semantics** | **9. Operational Semantics** | pp. 129–137 | [ch09_operational_semantics.jank](src/hitchhikers/ch09_operational_semantics.jank) | `WHILE` AST (`Stmt`), big-step & small-step semantics, inversion laws, loop unrolling, big-step ↔ small-step agreement on `SWAP` |
| **III. Program Semantics** | **10. Hoare Logic** | pp. 139–149 | [ch10_hoare_logic.jank](src/hitchhikers/ch10_hoare_logic.jank) | Semantic `{P} S {Q}`, soundness of ALL 6 Hoare rules (`Skip`, `Assign`, `Seq`, `If`, `Conseq`, `While`), partial & total correctness of `ADD` loop |
| **III. Program Semantics** | **11. Denotational Semantics** | pp. 151–158 | [ch11_denotational_semantics.jank](src/hitchhikers/ch11_denotational_semantics.jank) | Relational algebra (`Id`, `◯`, `⇃`, `∪`), composition laws, Knaster–Tarski Least Fixpoint Theorem (`f (lfp f) ≡ lfp f`), monotonicity of `while` transformer |
| **IV. Mathematics** | **12. Logical Foundations** | pp. 161–174 | [ch12_logical_foundations.jank](src/hitchhikers/ch12_logical_foundations.jank) | Propositional extensionality (`propext`), double-negation elimination, Peirce's Law, quotient construction of `ℤ = (ℕ × ℕ) / ≈` (`IntPair`) + congruence of `add`/`neg`/`mul` |
| **IV. Mathematics** | **13. Basic Mathematical Structures** | pp. 177–187 | [ch13_mathematical_structures.jank](src/hitchhikers/ch13_mathematical_structures.jank) | `Int2` (ℤ/2ℤ) Abelian Group, Commutative Ring & Field axioms; multiset multiplicity invariance (`xs ++ ys` ≡ `ys ++ xs`); linear order on `ℕ` |
| **IV. Mathematics** | **14. Rational and Real Numbers** | pp. 189–198 | [ch14_rational_and_real_numbers.jank](src/hitchhikers/ch14_rational_and_real_numbers.jank) | Quotient construction of `ℚ` (`Fraction`), equivalence + compatibility + ring laws; Cauchy sequences (`cauchy-seq?`, `cauchy-equiv?`) for `ℝ` |

---

## Lean 4 ↔ Idiomatic Jank Rosetta Stone

| Lean 4 (*Hitchhiker's Guide*) | Idiomatic Jank (`jank2lean`) |
|---|---|
| `inductive T where \| c (x : A)` | `(l/defdata T [:c [x A]])` |
| `match e with \| .c x => body` | `(l/match e [:c [x] body])` |
| `structure S where f : A` | `(l/defrecord S [[f A]])` or `(l/defstruct-model S [[:f A]])` |
| `class C α where op : α → R` | `(l/defprotocol C (op [[self T]] R))` + `(l/extend-protocol C T ...)` |
| `theorem t (x : A) (h : P x) : Q x := by ...` | `(l/defthm t [[x A]] (l/given [h (P x)] (Q x) {:proof [...]}))` |
| `induction x with \| zero => ... \| succ k ih => ...` | `(l/induction x :ih ih 0 ... (inc k) ...)` |
| `have h : P := by ...` | `(l/have h P :by [...])` |
| `rw [← h]` | `(l/rw [(<- h)])` |
| `#print axioms t` | `(l/check! t)` / `(l/audit)` |
