# jank2lean: prove jank code from its REPL

`(:require [jank2lean :as l])` in an ordinary jank process loads Lean 4 into it. The public
API is that one namespace. `prove!` receives the theorem form and the proof form, resolves the
jank vars mentioned by the theorem, builds a Lean model of their live dependency slice,
and has Lean's frontend elaborate and kernel-check the theorem in the same process.

Normal theorem code is jank data: specs are ordinary `defn`s, and proofs are macros such
as `tactics`, `intro`, `induction`, `have`, `simp`, `rw`, and `omega`. No `clojure.core`
changes are made, and no theorem call takes a file path.

## The engineer's mental model

| Prover concept | What it is to an engineer | API |
|---|---|---|
| Theorem | A test that covers **all** inputs, not a few examples | `l/defthm` |
| Search before proof | Lean looks for a counterexample in the model of your code | `l/search!` |
| Unsolved goal | The failing assertion: what is left to show, in your own names | `l/goals` |
| Explanations & taxonomy | Structured `:reason` / `:hint` and jank-mapped diagnostics | `l/explain` |
| The model | What the prover thinks your function is (with its assumptions) | `l/model`, `l/lean` |
| Proof status | A test runner / CI table; only changed slices are re-checked | `l/status`, `l/stale` |
| Lemma | A helper function: prove it once, reuse it everywhere | `l/deflemma`, `:uses`, `l/deps`, `l/users` |

## Quickstart

You need [jank](https://jank-lang.org), Leiningen, [Babashka](https://babashka.org) (jank's Leiningen
plugin runs `bb`) and [elan](https://github.com/leanprover/elan) (Lean's installer; the Lean
version in `lean-toolchain` is fetched the first time). On Linux, also `bubblewrap` (the plugin
builds inside it) and `libclang` (`apt install bubblewrap libclang1`), and on Linux on ARM,
`export JANK_EXTRA_FLAGS=-mno-outline-atomics`. Then jack in from your editor (`cider-jack-in`
in Emacs, "Jack-in" with Leiningen in Calva), or:

```sh
lein repl
```

The first start takes about a minute longer: it builds a small library between jank and Lean,
and compiles jank2lean itself, which jank would otherwise do again in every process. Both are
kept in `~/.cache/jank2lean`, until jank2lean or jank changes. Lean itself starts in the
background, so the first proof may wait some seconds; after that a small one takes
milliseconds.

```clojure
(ns demo (:require [jank2lean :as l]))

(defn dbl [x] (* 2 x))
(l/defschema dbl [[x :nat]] :nat)

(l/defthm dbl-grows [[x :nat]] (>= (dbl x) x))

(l/explain dbl-grows)
;; status: :ok (no errors)
;; axioms: propext, Classical.choice, Quot.sound
```

Load files as you always do (`C-c C-k`, `require`): what they define is recorded for proofs.

## Writing a proof at the REPL

Write what you know, evaluate, read what is left, and go on. A case without steps, or a
`l/have` without a proof, is a goal left open:

```clojure
(defn sum-to [n] (if (zero? n) 0 (+ n (sum-to (dec n)))))
(l/defschema sum-to [[n :nat]] :nat)

(l/defthm gauss [[n :nat]]
  (= (* 2 (sum-to n)) (* n (+ n 1)))
  {:proof [(l/induction n :ih ih
             0       (l/simp [sum-to])
             (inc n) [])]})

(l/explain gauss)
;; error in demo/gauss (theorem)
;;   at src/demo.jank:14:12
;;   step: (l/induction n :ih ih 0 (l/simp [sum-to]) (inc n) [])
;;   message:
;;     unsolved goals
;;     case succ
;;     n : Nat
;;     ih : 2 * sum-to n = n * (n + 1)
;;     ⊢ 2 * sum-to (n + 1) = (n + 1) * (n + 1 + 1)
```

A proof by cases reads like `case` and `if`:

```clojure
(l/induction xs :generalizing [acc] :ih ih    ; ih: what is already known of the rest
  []         l/simp                           ; a pattern, then one step
  [x & more] [(l/simp)                        ; or a vector of steps
              (l/rw [(ih (+ acc x))])])

(l/cases flag                                 ; the same, with nothing known of the rest
  true  l/simp
  false l/omega)

(l/if [small (< n cap)]                       ; small: that it is, and in the second that it isn't
  (l/simp [small])
  (l/omega))

(l/when [none (= n 0)] (l/simp [none]))       ; one case out of the way
(l/omega)                                     ; from here on, n isn't 0
```

A number is `0` or `(inc n)`, a boolean `true` or `false`, and data of your own (`l/defdata`)
`:leaf` or `(:node l r)`. If it has several parts of its own type, `:ih` is a vector with a name for
each.

When a step turns the goal into `False`, Lean only shows `⊢ False`. `l/explain` says which
step did it, at which line, and what it was given: the claim as you wrote it, or Lean's goal
if it was something else by then, and the same with your functions filled in:

```clojure
(defn add-ten [x] (+ x 10))
(l/defschema add-ten [[x :nat]] :nat)

(l/defthm wrong [[x :nat]]
  (= (add-ten x) (+ x 11))
  {:proof [(l/simp [add-ten])]})

(l/explain wrong)
;; error in demo/wrong (theorem)
;;   at src/demo.jank:32:12
;;   step: (l/simp [add-ten])
;;   message:
;;     (l/simp [add-ten]) turned this into False:
;;       (= (add-ten x) (+ x 11))
;;     with add-ten filled in:
;;       x + 10 = x + 11
```

- `(l/explain t)` checks `t` as it and your code are now, and prints where each error is
  and the goal at that point.
- `(l/goals t)` gives the same goals as data: `[{:case :hyps :goal}]`.
- `(l/steps t)` gives what each step did, proved or not, as data: the step, and the goal before and
  after it.
- `(l/check! t)` gives the whole result map. `(l/check-ns!)` checks every theorem and search of a
  namespace and returns a row for each; `(remove l/expected? (l/check-ns!))` is what needs a look.
- `(l/search! …)` looks for a counterexample first, and `l/defsearch` keeps the search (below).

Several clients (you and an agent, say) can use one REPL: checks run one at a time.

### Seeing the proof as you work on it

[cards](../cards) is this repository's window for a jank program. `tools/cards.sh` starts the REPL of
the project you are in with that window, and the theorem that you last gave to `l/check!` or
`l/explain` is on a card that stays at the top ([viz/jank2lean/cards.jank](viz/jank2lean/cards.jank)):

```sh
cd raft && ../jank2lean/tools/cards.sh      # then connect your editor to the port in .nrepl-port
```

The card has a step of the proof in your code, the goal before it, and what the step changed in it,
in green. A proof that fails is at the step that failed, and the card stays there as you fix it. The
arrow keys, or a click on the code or on a mark of the bar, go to another step.
[viz/tutorial.jank](viz/tutorial.jank) goes through it, a form at a time.

### The result map

`check!` and `prove!` return:

```clojure
{:status :ok
 :diagnostics []          ; severity, message, and where in the .jank source
 :goals []                ; unsolved-goal diagnostics on failure
 :dependencies ["lean-kernel.medium/fact" "lean-kernel.medium/spec-fact"]
 :assumptions ["untyped numbers default to jank's 32-bit Int32 semantics; ..." ...]
 :model-source :analyzer-ir
 :namespace "JankCheck22"
 :theorem "JankCheck22.jank_proved"
 :cached false
 :elapsed-ms 121}
```

### Inspecting a failed proof

```clojure
(defn add32 [x] (+ x 1))
(jl/defschema add32 [[x :u32]] :u32)

(jl/defthm add32-grows [[x :u32]] (> (add32 x) x))

(jl/check! add32-grows)        ; => {:status :error, ...}: false at x = 2147483647
(jl/goals add32-grows)         ; where the proof is stuck, in jank names
;; => [{:hyps ["x : Int" "a : 0 ≤ x ∧ x ≤ 4294967295"], :goal "add32 x > x"}]
(jl/model add32)               ; the Lean that add32 becomes
;; => {:lean "def add32 (x : Int) : Int :=\n  (jank_add x 1)", :status :ok, ...}
```

### Lemmas and theorems

`deflemma` and `defthm` take an optional docstring, a signature, the conclusion, and
an options map. The signature is `defschema`'s, `[[name type] …]`. What must hold first goes in
`l/given`, a name and a claim for each, as in `let`, with the reason why the claim is needed: a text, or
the docstring of a `defprop`. All these names are in scope when the proof starts:

```clojure
(l/deflemma votes-in-ids
  "Each vote a candidate or leader of a cluster counts is one of the ids."
  [[ids [:vec :i32]] [nodes [:vec Node]] [x Node] [v :i32]]
  (l/given [inv (cluster-inv? ids nodes)
            x-in [(l/in? x nodes) "a node from elsewhere can have any votes"]
            campaigning (cs/campaigning? (:disk x))
            v-in [(l/in? v (:votes (:disk x))) "a vote that isn't counted can be from anywhere"]]
    (l/in? v ids))
  {:proof
   [(l/obtain [[mem-is-disk _ _ _] _ _ [_ _ counted]] := (And/right inv x x-in))
    …]})
```

It states `(l/forall [ids [:vec :i32] nodes [:vec Node] x Node v :i32] (l/implies …
(l/in? v ids)))`, and that statement can be written instead of a signature and a
conclusion; the proof then introduces the names itself. Any statement works there:
`l/exists`, an iff, a `defprop`. Binding forms inside a statement (`l/forall`,
`l/exists`, `l/obtain`, `let`) stay flat like `let` and `loop`; only signatures pair
names with types.

Options: `:proof` (or `:by`), a step or a vector of steps (default `l/auto`), and
`:uses [lemma …]`. Options are one map; `:proof [...]` written after the statement is
refused with the map form in the message. Other proofs call a lemma like a function,
`(votes-in-ids ids nodes x v inv x-in campaigning v-in)`.

### What a statement can say

A statement is Clojure, and means what it does when it runs. Beside calls of your own
functions, comparisons and arithmetic, these are translated there:

| Write | Notes |
| --- | --- |
| `if`, `when`, `cond`, `and`, `or`, `not`, `do` | |
| `let` and `fn`, also with `[a b]` and `{:keys [a b] :as all}` | not with `& more` |
| `(every? f xs)`, `(not-any? f xs)`, `(some f xs)` | `some` gives nil, not false: to compare it, write `(boolean (some f xs))` |
| `map`, `mapv`, `filter`, `filterv`, `remove`, `mapcat`, `reduce`, `(apply + xs)`, `(apply concat xss)` | with a function, a `fn` or a keyword |
| `(first xs)`, `(last xs)`, `(nth xs i nil)`, `(get m k)` | nil where nothing is found, compared with nil, with another lookup, or with a value that can be nil |
| `{:id id :note "a"}` | where a struct is expected, the struct; a field of type `[:maybe T]` takes a `T` or nil |
| `l/forall`, `l/exists`, `l/implies`, `l/given`, `l/in?` | not Clojure: what mathematics adds |

Another function of `clojure.core` is refused, with its name: write a function that uses it, and
call that. `test/statement_words.jank` has an example of each.

One thing differs from jank: a count or a `:nat` can't go below 0 in a statement, so
`(- (count xs) 1)` is 0 for an empty `xs`, where jank gives -1. Write `(- (l/int (count xs)) 1)`
for jank's number. In your code, `-` is always jank's.

Where a number can get past 2^31, mind `+` and `*`: jank wraps when both numbers fit in 32 bits
and the result doesn't, so `(+ 2147483647 1)` is -2147483648. With `:i64` the model does the same.
With `:nat` it goes on counting, and the result of a check says so under `:assumptions`. `inc`,
`+'` and `*'` don't wrap there: use them for what counts up for ever.

`test/same_as_jank.jank` does some 280 small calls, in code and in statements, and has Lean prove
that the model gives the value that jank gives.

### Search before proving

`search!` asks Lean for a counterexample before you write a proof. Lean evaluates
the translated statement on every combination of the candidate values and
returns the first combination where it is false:

```clojure
(jl/search! (jl/forall [x :u32] (> (add32 x) x)) {'x [0 1 2147483647]})
;; => {:status :counterexample, :index 2, :checked 3, :values {x 2147483647}}

(jl/search! (jl/forall [st RaftState msg Message]
              (jl/eq (durable-from? st (send-first-events st msg)) true))
            {'st [state-a state-b] 'msg [vote-1 vote-2 vote-3]})
;; => {:status :counterexample, :values {st {...} msg {...}}, :checked 6}
```

The candidates are ordinary jank values, and the evaluation runs in Lean, on the
same model a proof would use. A statement may be a call to your own macro (e.g.
`(log-safety f)` that builds a `forall`); `prove!` and `search!` expand it first. So search finds only what the translation contains.
`:none-found` means none within the domain; it is not a proof.

`l/defsearch` gives a search a name and says what it must find, so that it stays with the
proofs and is run with them:

```clojure
(l/defsearch replying-first-loses-a-vote
  "Replying first, a new node votes in term 2 and the vote leaves before it is on disk."
  [[st RaftState] [msg Message]]
  (= (durable-from? st (send-first-events st msg)) true)
  {:in {st some-states msg some-messages}
   :expect :counterexample
   :witness {st (first some-states) msg (first some-messages)}})
```

`:expect` is `:none-found` unless it says otherwise. `:witness`, `:index` and `:checked` pin down
which counterexample it is, and how many combinations there are.

### What must fail

A theorem about broken code shows that the real one isn't true by accident. It says so itself:

```clojure
(l/defthm replying-first-is-not-durable
  [[st RaftState] [msg Message]]
  (= (durable-from? st (send-first-events st msg)) true)
  {:expect :error
   :proof [(l/simp send-first-events durable-from?)]})
```

`:expect :error` is a proof that was tried and whose goal doesn't follow (`:reason` is
`:unsolved-goals` or `:proof-failed`). A statement that Lean can't read, a wrong type or a timeout
says nothing about the claim, and isn't accepted. To expect one of those, name it: `:expect :timeout`.
Statements must be decidable: compare numbers, booleans, keywords or lists of
them, not whole structures.

### Put a known mistake into the real code

A theorem about a broken copy of a function says nothing of what you check on the real one.
`l/defmutant` changes a form of the real function and checks the theorems that must notice:

```clojure
(l/defmutant a-read-counts-the-answers-to-older-checks
  "Answers sent before the read began counted for it."
  rpc/add-read-ack
  {(= (:seq w) (:seq msg)) true}
  {:noticed-by [raft-rpc-read-ack-counts-for-its-own-check]})

(l/check! a-read-counts-the-answers-to-older-checks)
;; {:status :caught
;;  :checks [{:name … :status :error :reason :proof-failed}]}
```

- The map says which form becomes which. Write each as it is in the source of the function, where it
  must be exactly once. When the code changes and it no longer fits, the check says so.
- The code is changed as data, and only for the proofs, while the check runs. Neither the file nor the
  function that your program calls changes.
- `:noticed-by` is checked without the mistake first. Then every one of them must notice: a search finds
  the wrong case (it's in `:checks`), or a goal of a proof no longer follows. For a proof, that can also
  mean that a step doesn't fit the changed code, so a search says more.
- `:expect :missed` is for a mistake that nothing notices yet. When something does, the check fails until
  you remove it.

## Where the theorems are

Theorems live with the code they are about, or in files of their own. Three to start from:

- `test/lean_kernel/simple.jank`: `add1-correct`
- `test/lean_kernel/medium.jank`: `fact-correct`; its specification, `spec-fact`, is an ordinary
  jank function
- `test/lean_kernel/complex.jank`: `gcd-correct`, with a lemma

A theorem is data until you check it:

```clojure
(l/check! fact-correct)            ; the result, a map
(l/explain fact-correct)           ; the same for you to read
(l/check-ns! 'lean-kernel.medium)  ; every theorem of a namespace
```

The [Hitchhiker's Guide](../hitchhikers-guide) goes through it all from the start, and
[raft](../raft) and [db](../db) are proofs about real programs.

## Proof forms

The proof macros are real macros in `jank2lean`, with docstrings. They evaluate to jank
data consumed by the model builder. The ones that proofs use most:

| Step | What it does |
| --- | --- |
| `l/auto` | tries the usual steps; the default when there is no `:proof` |
| `(l/simp [f fact])`, `:at [h]`, `:only […]` | simplify the goal, or what `h` says, with these definitions and facts |
| `l/omega` | whole numbers: sums, multiples, `<`, `=` |
| `(l/grind [f])` | search for a proof with these definitions and facts |
| `l/rfl`, `l/decide`, `l/decide-kernel` | both sides are the same; run it and see, also through loops |
| `(l/have name claim :by [step …])`, `(l/have name := term)` | a fact for the steps after it |
| `(l/obtain [a b] := term)`, `(l/rcases h [a b])` | the parts of a fact, or its cases `[[a b] [c d]]` |
| `(l/cases x pattern steps …)`, `(l/cases-on (f x))` | go on by the cases of a value |
| `(l/induction x :ih ih pattern steps …)` | a proof for each case of `x`, with `ih` for the smaller ones |
| `(l/if [h test] [yes …] [no …])`, `(l/when [h test] […])` | go on by whether something holds |
| `l/split`, `l/split-ifs`, `(l/split-at h step)` | a goal for each branch of an `if`, in the goal or in `h` |
| `(l/rw [fact …])`, `(l/rw-all fact …)` | replace the left side of an equality by the right one |
| `(l/unfold f)`, `(l/unfold-at h f)`, `(l/dsimp)` | put a definition in, or a `let`'s values |
| `(l/exact term)`, `(l/refine [h ?_])` | the fact that is the goal, whole or with goals left |
| `l/constructor`, `l/or-left`, `l/or-right`, `(l/exists-witness type x)` | prove both sides, one of them, or give the example |
| `l/contradiction`, `l/exfalso` | what is known can't be |
| `(l/first-of a b)`, `(l/try-step a)`, `(l/all-goals a)` | the first step that works, a step if it works, a step for every goal |
| `(l/intro x)`, `(l/rename h)`, `(l/clear h)`, `(l/subst h)`, `(l/specialize (h x))` | names of what is known, and what to forget |

Each has a docstring: `(doc l/induction)`, or `C-c C-d C-d` in CIDER. An example, from
`test/lean_kernel/medium.jank`:

```clojure
(l/defthm fact-correct
  "fact computes what spec-fact says."
  [[n :nat]]
  (= (fact n) (spec-fact n))
  {:proof [(l/induction n fact
             (:case1 n small) [(l/have either (or (= n 0) (= n 1)) :by [l/omega])
                               (l/rcases either [is-0 is-1])
                               [(l/simp [is-0 fact spec-fact])]
                               [(l/simp [is-1 fact spec-fact])]]
             (:case2 n more ih) [(l/have not-0 (not (= n 0)) :by l/omega)
                                 (l/have not-1 (not (= n 1)) :by l/omega)
                                 (l/rw [fact spec-fact])
                                 (l/simp [more not-0 not-1 ih Nat/mul-comm])])]})
```

### Facts about jank's own functions

`l/simp` knows what `get`, `count`, `conj` and the others do. These facts are for you to name:

| Fact | What it says |
| --- | --- |
| `l/get-after-assoc`, `l/get-after-dissoc` | what `(get (assoc m k v) j)` finds, and `(get (dissoc m k) j)` |
| `l/assoc-again` | `(assoc (assoc m k a) k b)` is `(assoc m k b)` |
| `l/count-after-assoc`, `l/count-after-dissoc` | how many values of a map pass a test after `(assoc m k v)` and `(dissoc m k)` |
| `l/get-by-lookup` | `(get m k d)` is what `(get m k)` finds, or `d` where it finds nothing |
| `l/last-index-after` | where the last `c` of `(str a b)` is, when `b` has one |
| `l/range-goes-up` | each number of `(range a b)` is less than those behind it |
| `l/doseq-keeps`, `l/doseq-each`, `l/doseq-fold` | what holds before a `doseq` and is kept by each step holds after it; the same when a step may throw; the `doseq` as a `reduce` |
| `l/mapv-keeps` | the same for `(mapv f xs)` where `f` changes something or throws |
| `l/loop-keeps` | the same for a `loop`: what each step keeps, what holds at its end, and a number that goes down |
| `(l/returned h)`, `(l/threw h)` | of a call with effects: what it gave, or threw, and the world after it |
| `(l/gave h)`, `(l/failed h)` | of a call without effects that may throw: what it gave, or threw |

What your code can't say itself, because C++ or someone else does it, is assumed in the open:
`(l/defunknown name "doc" [[x T]] R)` is a function of which only its types are known, so a theorem
with it holds whatever it does, and `(l/defcpp-model "c_name" model)` says which jank function
stands for a C++ call; the result map lists those under `:assumptions`.

## Names in proofs

Every name in a statement or a proof is either a binder the proof introduces or a
var: you can `doc` it, evaluate it, and jump to where it is defined. A name that is
neither is refused when the proof is translated: `unresolved name x: not a hypothesis,
a jank var, or a Lean fact declared with jank2lean/deflean`.

- **Lean library names** are vars made by `deflean`, grouped in `lean.*` namespaces
  (`src/lean/`: `lean.list`, `lean.nat`, `lean.order` for whatever can be compared, …):
  `lean.list` holds `mem-append` for Lean's `List.mem_append`, so a proof
  that requires `[lean.list :as List]` writes `List/mem-append`. Loading a `deflean`
  asks Lean for the name, so a misspelt one fails at load
  (`deflean: Lean has no List.mem_apend: Unknown constant`), and so does one Lean
  deprecates, with Lean's replacement (`if_pos` → `ite_eq_left`). The var's doc and
  value are Lean's statement:

  ```clojure
  (doc List/mem-append)
  ;; List.mem_append : ∀ {α : Type u_1} {a : α} {s t : List α}, a ∈ s ++ t ↔ a ∈ s ∨ a ∈ t
  ```

  A name from another Lean library names its modules,
  `(deflean double "double" :imports ["LeanLibDemo"])`; a simp procedure says so,
  `(deflean reduce-ite "reduceIte" :simproc true)`.
  The name says what the fact is to somebody who doesn't know Lean, and what Lean calls
  it can be its `:alias`; both are vars, and mean the same in a proof:

  ```clojure
  (deflean first-is-in "List.mem_cons_self" :alias mem-cons-self)
  (doc List/mem-cons-self)
  ;; Another name for first-is-in. ∀ {α : Type u_1} {a : α} {l : List α}, a ∈ a :: l
  ```

  A name with a `'`, a `?` in the middle or a number on its own is refused as hard to
  read (`List/range'-1-concat`), except as an `:alias`. `test/lean_names.jank` checks that
  a fact has one name in `lean.*`, besides its alias.
- **Lean's field notation** is the function it stands for: `h.left` is
  `(And/left h)`, `h.mp x` is `(Iff/forward h x)`, `h.symm` is `(Eq/symm h)`, from
  `lean.and`, `lean.iff`, `lean.eq`. `(.left h)` is refused.
- **Lean's core** (`rfl`, `absurd`, `ite-eq-left`, `trivial`, and the types `Nat`, `Int32`,
  `Bool`, `Prop`) is `lean.core`, referred: `[lean.core :refer [rfl Nat]]`.
- **Model types** are vars too. `defstruct-model` and `defcpp-struct` define a var of
  the type's name, whose doc lists its fields; a file using another namespace's type
  refers it, `[raft.proof.model :refer [RaftState Message]]`. A type symbol that names
  no type var is an error where it is written (`Unknown type Mesage in …`).
- **jank functions** name their own Lean models in rules: `(l/unfold assoc get)`
  unfolds `jank_assoc` and `jank_get`, the prelude definitions of jank's `assoc` and
  `get`.
- **Proof syntax** is jank2lean vars as well: `by`, `<-` and `?_` are referred,
  `[jank2lean :as l :refer [by <-]]`, or written `l/by`. `_` stays Lean's placeholder.
  `(l/unfold-eq raft.cluster/run-fuel c)` is the equation Lean generates for a
  recursive function, at the given arguments.

`test/names_run.jank` checks each refusal and the reason it gives.

## Caching and isolated Lean environments

Checks are content-addressed. Re-running the same theorem with the same model, proof,
imports, and context returns the previous result with `:cached true` and no Lean work.
Changing a definition changes the generated model, so the cache key changes automatically.

Every check elaborates on the same base environment: Lean core (plus the check's
imports) and the jank prelude, which the host elaborates once per session and shares
(`JankPrelude`, opened by each check). Checks never see each other's declarations, so a
result does not depend on which checks ran before it, and simp sets do not grow over a
run. To reuse a proved fact, name it as a lemma (MASTER_PLAN B1), not by an earlier
check's generated `JankCheckN` name. Results still include `:namespace` and `:theorem`
for inspection.

The first check in a process pays the initial import cost (seconds for `Init.Omega`).
After that, small proofs typically take single-digit to low-hundreds of milliseconds;
cache hits report `:elapsed-ms 0`. Every result carries its own `:elapsed-ms`.

Two things keep a process fast. jank2lean's own functions are compiled once, ahead of time
(`compile-modules.sh`); `(require 'jank2lean.runtime :reload)` still loads the source, and with
`JANK2LEAN_FROM_SOURCE=1` in the environment so does every start, which is what you want while
you change jank2lean. And once jank2lean is loaded, what jank compiles keeps the lines of its
source, for stack traces, and no other debug information (`jank2lean_keep_only_lines` in
`kernel.cpp`): with all of it each form takes longer to compile than the one before.

## Watch mode

```clojure
(jl/watch!)
```

After this, changing a captured definition re-runs every registered theorem whose
dependency slice intersects the changed var. Results are stored in
`(jl/statuses)`.

For example, redefining `gcd` with a base case of `200` produces a status entry:

```clojure
{:status :error
 :goals [{:severity "error"
          :message "unsolved goals\ncase case1\n... ⊢ 200 = a" ...}]}
```

Restoring the correct `gcd` re-runs the proof and returns to `:ok`.

Use `(jl/check-affected! keys)` to re-run affected theorems explicitly and
`(jl/unwatch!)` to turn automatic checking off.

## Several checks

`jl/check-many!` checks a vector of jobs, each `[imports context theorem proof ctx]`, one
after the other:

```clojure
(jl/check-many!
  [[[] "" theorem1 proof1 "my.ns"]
   [[] "" theorem2 proof2 "my.ns"]])
```

To use more cores, use more processes: `tools/prove-all.sh --jobs 6`.

## Real workload: fsdb

`fsdb` is a filesystem-backed append-only store used as the first real program,
not a library namesake.

- `test/lean_kernel/real/fsdb/log.jank` — pure log encoding/lookup. Appends use
  jank's auto-promoting `+'`/`*'`, so the log does not wrap at 32 bits; the Lean
  model maps them to `Nat` arithmetic.
- `test/lean_kernel/real/fsdb/store.jank` — effect boundary. Each line is
  `<log>,<checksum>`; recovery takes the last checksum-valid line and ignores a
  torn tail.
- `test/lean_kernel/real/fsdb/main.jank` — CLI (`put`, `get`, `recover`).

Proved from analyzer IR:

```text
runtime-fsdb-append: {:status :ok, :diagnostics []}
runtime-fsdb-other: {:status :ok, :diagnostics []}
runtime-fsdb-latest: {:status :ok, :diagnostics []}
runtime-fsdb-value: {:status :ok, :diagnostics []}
runtime-fsdb-missing: :ok
```

Store behavior:

```text
runtime-fsdb-store-recover: true
runtime-fsdb-store-newest: true
runtime-fsdb-store-other: true
runtime-fsdb-store-missing: true
runtime-fsdb-store-compact-log: true
runtime-fsdb-store-compact-get: true
runtime-fsdb-store-compact-drops-other: true
```

`determinismo-model/FsdbDisk.lean` models the same checksummed record and
recovery with determinismo's `Determinismo.Disk`; `lake build` proves
`recover_empty`, `recover_singleton`, and `crash_before_sync_empty`, and evaluates:

```text
some { log := 42, checksum := 42 }   -- after a successful sync
none                                 -- power loss before the sync
```

`determinismo-model/FsdbNode.lean` adds the `NodeM` handlers (`Node.append`,
`Node.sync`, `Node.readFile`, `Node.reply`, `Node.halt`) and runs
`Search.exhaust` with power losses, torn writes, and failed syncs:

```text
correct, failed syncs:     complete: 4919 timelines, none broke
ackBeforeSync:             found after 224 timelines: not linearizable
correct, no failed syncs:  complete: 629 timelines, none broke
```

`PLAN.md` tracks the rest: full snapshot/index replay, multi-node forwarding,
and shrunken tapes replayed against the jank store.

`test/elle_run.jank` emits an Elle rw-register history from the fsdb log;
`elle-model/FsdbElle.lean` checks the same shape with the Elle Lean replica:

```text
linear: valid
stale: invalid
```

## Semantics assumptions

Every result includes an `:assumptions` vector, currently:

- untyped numbers default to jank's 32-bit `Int32` semantics (exact for
  `+ - *`; `inc`/`dec`/`quot`/shifts at the overflow edge are flagged `int: …`);
  detached `defschema` width annotations (`:u32`, `:i64`, ...) use jank's own
  integer rules with an input range, and `:nat` opts into the mathematical model
  for induction proofs;
- a map gives its entries in the order they were added. jank does so up to 8 entries,
  and goes by hash beyond, so what depends on that order is shown for small maps only;
- uncaught exceptions are rejected unless `:uncaught` is allowed; with
  `:uncaught`, escaping exceptions remain `Except JankError` results, and
  stateful ones `Except (JankError × JankState)`. `prove-except!` makes this
  result-preserving mode explicit. In code that touches the world, a throw stops
  every caller that doesn't catch it. A statement about a call claims that the
  call returns; `(l/returns? w (f args…))` says so by itself, and nothing can be
  proved of the `l/result` of a call that throws;
- a model counts a loop's steps. A loop's decreasing parameter gives the
  count, or `with-measure`, `with-fuel` (`defrecursion-fuel` for recursion), or
  64 when nothing does. A loop that wants more steps has a result the model
  doesn't know: an opaque Lean constant, `jank_unfinished` or `jank_unknown`, of
  which only what holds of any value can be proved. An explicit
  `with-measure` expression must be affine in the loop locals, have a
  non-negative initial value, and strictly decrease on every `recur` in the
  integer model. `with-measure-proof` accepts a non-affine measure when its
  registered jank proof discharges the generated per-path decrease obligations
  for every supported `recur`, including `if` and `case` branches. `with-fuel`
  accepts non-monotone loops under an explicit finite iteration bound;
- a condition is false for `nil` and `false` only, as in jank: `0`, `""` and `[]`
  are true. A lookup that may find nothing (`first`, `get`, `(:k m)`, `peek`…) is a
  Lean `Option` where its result is tested. A collection by itself as a condition is
  refused, because its type doesn't say whether it can be `nil`: test `(seq xs)`, or
  give it the type `[:maybe …]`. Elsewhere a lookup that finds nothing is `nil` in
  the types that have one (`[:maybe …]`, `:any`), and in the others a value that
  nothing is known of: that it is `0` can't be proved. The same in statements:
  `(= (get prices "tea") nil)`, `(some? (first xs))` and
  `(= (get prices "tea") (l/some-val 3))` say what jank would say;
- effects are rejected unless explicitly allowed at a boundary with
  `prove-with-effects!` (print, filesystem, `try`/`throw`, local and top-level
  atom state, and allocation boundaries are modeled); each `cpp_raw`
  occurrence requires a registered `defcpp-raw` model;
- atoms are state, never effects to allow. A top-level `(def a (atom x))` is a
  field of the threaded `JankState`. An atom held in a value (a map field, an
  argument, a return value) is a `JankRef T`: an address into the heap
  `heap_T : List T` in `JankState`. Its type comes from a schema
  (`[:atom T]`) or from where it is passed. A let-bound local atom that is only
  ever deref'd, swapped or reset stays a plain value. `doseq` with a stateful body is a
  left fold that threads the state element by element, and so is `reduce` whose
  reducer touches state (a fn literal or a stateful defn): the accumulator travels
  paired with the state. `mapv` with a stateful function is the same fold,
  collecting the results (jank's `mapv` is eager and in order; a lazy `map` with
  effects is rejected, since when it runs is not fixed);
- a map literal in a struct position (a schema'd return, a struct field, a reducer's
  accumulator, a `map`/`mapv` result, a `let` local later passed as a struct
  argument) is built from the analyzer IR, so its values may call stateful
  functions, deref atoms or `reduce`; `remove`, `take` and `drop` are list
  operations, and `map`/`mapv` results are typed by the mapped function's return;
- `try` bodies, catch bodies, and `finally` are modeled with `Except`, so
  non-tail throws and throws raised while handling/finalizing an exception
  unwind to an enclosing `try`. Thrown values carry explicit `JankError.str`
  and `JankError.num` tags. Multiple catch clauses are tried in order;
  `:default`/`object_ref` catch any tag, `persistent_string` catches strings,
  and `integer` catches integers. At the outermost level, throws are rejected
  unless `:uncaught` is explicitly allowed; with `:uncaught`, an escaping
  exception remains an `.error ...` result, exposed through the exception
  helpers;
- definitions and dependency edges now come from jank analyzer IR
  (`:model-source :analyzer-ir`) when the slice is supported; unsupported slices fall back
  to the source translator and report `:model-source :source`.

The IR serializer preserves source forms, local bindings, qualified var references, and
C++ operator identity (`cpp/jank.runtime.add`, `lte`, `is_zero`, etc.). This is the
default model path for the examples.

### Types: detached jankifier schemas

C++ structs declared with `cpp/raw` are read with clang: their fields and their
methods. A method is read if all of its body is `return`, `if`, `?:`, variables that
get a value once, and arithmetic, bits, shifts by a known number and comparisons, on
numbers and bools. Types, constants and conversions are the ones clang gives, so
`a + 100 > 200` with a `uint8_t a` doesn't wrap at 256, and `(uint8_t)(a + b)` does. A
method with anything else (a loop, an assignment, a call, a `switch`) has no model, and
a theorem that uses it is refused with the reason:

    the C++ method looped isn't read, because of a loop

At the call jank converts numbers without an error: 300 for a `uint8_t` is 44. The
model does the same. `test/cpp_methods.jank` runs the compiled methods, and Lean proves
that the model gives the same values. What C++ leaves undefined isn't noticed: an
`int32_t` sum that is too large wraps in the model, and a division by 0 gives 0.

The schema names the actual C++ pointer type, e.g.:

```clojure
(jl/defschema raw-x [[p [:* cpp/raw_cstruct_run.Pair]]] :f64)
```

and the matching function takes `^(:* cpp/raw_cstruct_run.Pair)`. The Lean
model name is derived from the qualified C++ type; no bare `Pair` symbol is
invented. `defcpp-struct` remains available as an explicit alias mapping.

Dynamic vars use `defdynamic` to register their default and native `binding`
for scoped reads. A dynamic environment is threaded through function
definitions and calls, including nested calls; this models sequential dynamic
scope, not thread-local/async propagation.

C++ destructor and `throw` presence are extracted with clang. Jank
`try`/`catch`/`finally` cleanup cases are kernel-checked, including pointer
ownership cleanup on normal and exceptional paths. Automatic destructor
execution is not modeled yet.

Pointer fields are modeled with `JankPtr (α)`, carrying an address, value, and
ownership flag. `ptr-new`/`ptr-delete` exercise the ownership model; aliasing
tests preserve the address/value. This is a closed value/ownership model, not
a heap semantics: mutation, pointer arithmetic, and double-free prevention are
not modeled.

Simple C++ template instantiations declared through a `using` alias are
extracted with clang. Type parameters are substituted with the concrete
instantiation arguments, so a field-only `Box<T>` and its method lower to a
Lean structure and method.

Inheritance and virtual dispatch are modeled as a closed Lean variant type.
Clang extracts base classes, virtual methods, derived fields, and overriding
method bodies; virtual calls on the base type lower to a `match` over the
variants.

C++ aggregates declared with `defcstruct` are mirrored automatically: the
first `defschema` that references the struct reads its `:jankifier/struct`
metadata and registers the Lean structure, fields, and method bodies.
`defstruct-model` remains available as an explicit fallback for types that do
not carry that metadata.

Type information is jankifier's, not Lean's. The same keywords `defcstruct` and
`defcfn` take (`:i8`..`:i64`, `:u8`..`:u64`, `:f32`, `:f64`, `:bool`, `:char`,
`:isize`, `:usize`) select the model type. `jank2lean.schema` maps them to Lean:
`:i32` to `Int32`, every other width to `Int` with jank's integer rules and the
width's range as a precondition on inputs.

The schema is defined separately, referring to the var:

```clojure
(defn add32 [x] (+ x 1))
(jl/defschema add32 [[x :u32]] :u32)
```

The definition stays unannotated; the schema produces:

```lean
def add32 (x : Int) : Int := (jank_add x 1)
```

and a theorem binder `[x :u32]` becomes `∀ x : Int, (0 ≤ x ∧ x ≤ 4294967295) → …`.

A schema is not enforced by jank at runtime, and jank does not wrap at the
schema's width. A jank integer is 64-bit. `+`, `-` and `*` wrap at 32 bits when
both operands fit in an `Int32` and at 64 bits otherwise. `inc`, `dec` and
`quot` never wrap at 32 bits, and `+'`, `-'` and `*'` never wrap at all: use them
where a sum of small numbers can get large. The prelude's `jank_add`, `jank_sub`, `jank_mul`,
`jank_neg`, `jank_quot`, `jank_rem`, `jank_mod` and the bit operations model
exactly this (T6, measured on the runtime). `test/int_conformance_run.jank` runs
48 cases on live jank and has the kernel prove the model gives the same value.
So proofs describe the real function:

- `(add32 4294967295)` is `4294967296`, not `0`;
- `(add32 2147483647)` is `-2147483648`. Both operands fit in `Int32`, so jank
  wraps: a real bug for code that treats `:u32` as unsigned, and
  `(forall [x :u32] (> (add32 x) x))` is rightly not provable.

If jank's integer rules change, only those prelude functions change, and the
conformance test names the rows that moved. A raw Lean width type written in a
statement (`[x UInt32]`) still wraps at its width; results using one carry a
`width: …` assumption.

Output:

```text
runtime-int32: :ok
runtime-int32-wrap: :ok   ; add32 4294967295 = 4294967296, as in live jank
runtime-int32-i32-wrap: :ok
runtime-int64-i64-wrap: :ok
```

Functions without a schema use `Int32`, jank's 32-bit integer semantics.
`fact`, `gcd`, fsdb, and the other induction-heavy examples opt into the
mathematical `Nat` model with a detached schema:

```clojure
(defn fact [n] ...)
(defschema fact [[n :nat]] :nat)
```

Schemas use jankifier's canonical nested parameter form, e.g.
`(defschema fact [[n :nat]] :nat)`; flat `[n :nat]` parameter lists are
rejected. A schema pins the machine type where that matters.

Effects are classified from the analyzer IR. By default an effectful slice is
rejected with `:status :error` and a structured `:effects` entry. A print-only
boundary can be modeled explicitly:

```clojure
(prove-with-effects! [:println]
  (forall [x Nat] (eq (print-add x) (+ x 1)))
  (tactics (intro x) (rfl)))
```

Allowed effects are translated as unit and reported in `:effects`; the theorem
is about the pure return value. Other effects are still rejected.

### Exception results

`prove-except!` preserves escaping top-level exceptions as `Except` error
results. It is the explicit alias for `:uncaught` result-preserving mode:

```clojure
(prove-except! [:try :throw]
  (forall [x Nat]
    (eq (exception-is-error (top-error x)) (zero? x)))
  (tactics (intro x) (then (l/if [h (eq x 0)]) (simp top-error h))))
```

Functions with escaping throws return `Except JankError value`. The
`exception-value`, `exception-is-error`, `exception-is-ok`,
`exception-is-string`, `exception-string`, and `exception-int` helpers inspect
the result inside theorem statements. Stateful functions return
`Except (JankError × JankState) (value × JankState)`; use the corresponding
`state-exception-is-error`, `state-exception-is-ok`, `state-exception-value`,
`state-exception-is-string`, `state-exception-string`, and
`state-exception-int` helpers.

### Finite fuel

For loops with no automatic measure, `with-fuel` supplies an explicit finite
bound:

```clojure
(with-fuel 5
  (loop [i 0]
    (if (< i 3) (recur (mod (+ i 1) 5)) i)))
```

The loop is modeled for at most `fuel` iterations. If it wants more, its result
is unknown and nothing can be proved of it, so too little fuel can make a true
claim unprovable, never a false one provable. Loops with no automatic measure and
no explicit `with-measure`/`with-measure-proof` or `with-fuel` get 64 steps.

### Partial semantics

Normal proving gives unannotated loops an explicit partial semantics; `prove-partial!` makes the whole slice partial:

```clojure
(prove-partial! []
  (forall [x Nat]
    (eq (exception-value (terminating x) 0) (if (zero? x) 0 9)))
  (tactics (intro x) (rfl)))
```

Pure functions containing unannotated loops (and every function under
`prove-partial!`) are modeled as `Except` results. An unannotated loop gets 64
steps. One that ends within them returns `.ok value`; of one that doesn't, nothing
is known, not even that it fails: it may well return at its 65th step. So a
statement that needs more steps can't be proved until the loop is given them.

### Modeling `cpp_raw`

`cpp_raw` requires a registered pure jank model. `defcpp-raw` registers one:

```clojure
(defcpp-raw "43" 43)
```

Without a registered model, a `cpp_raw` occurrence is rejected with
`cpp_raw requires a defcpp-raw model`. The model-to-raw correspondence is an
explicit user assumption.

## Using Lean libraries

A project names the Lean libraries that its proofs use in `lean/lakefile.toml`, as every
Lean project does, with a `lean/lean-toolchain` that says the same Lean as jank2lean's:

```toml
name = "db-proofs"

[[require]]
name = "determinismo"
git = "https://github.com/determinismo-dst/determinismo.git"
rev = "5a46bf24f6a59e511fdb7021d0be81ca3ef6d49b"
subDir = "sdk/lean"
```

`deflean` then gives a name to what the library has: a fact, a type (`:type true`), or a
function with the types of its arguments and of its answer (`:takes`, `:gives`):

```clojure
(l/deflean Files "Determinismo.FileSystem Char" :imports ["Determinismo.Disk"] :type true)
(l/deflean synced "Determinismo.FileSystem.sync" :imports ["Determinismo.Disk"]
  :takes [[files Files] [name :string]] :gives Files)
```

The first load downloads and builds the library (`lean-libraries.sh`); later ones only
look whether it is there. Statements, proofs and the models of C++ calls use these names
like any others; when the program runs they do nothing. `db/proofs/db/proof/disk.jank`
takes its whole disk with power losses from such a library, and
`test/library_types.jank` has small examples.

`prove-with-imports!` takes the modules as an argument, for a single statement:

```clojure
(jl/prove-with-imports!
  ["LeanLibDemo"]
  ""
  (jl/forall [n Nat] (jl/eq (double n) (+ n n)))
  (jl/tactics
    (jl/intro n)
    (jl/exact (double_eq n))))
;; => {:status :ok, ...}
```

Modules that aren't from the project's `lakefile.toml` are found through `LEAN_PATH`.

The second argument is Lean text placed after the generated model (lemmas about the
translated functions, by their Lean names). When that text talks about jank functions
the statement never reaches, name them in a map: `{:lean text :uses [ns/f ns/g]}`. The
`:uses` vars join the model like the statement's own dependencies
(`../raft/proofs/raft/proof/servers.jank` does this for the crash model's vote predicates).

`prove-with!` remains as a low-level escape hatch for a raw Lean context string.
`proof` may also be a raw Lean string when explicitly needed, but the normal API is the
jank proof forms above.

## How it works

1. `jank2lean.host` builds (once, `build-bridge.sh`) and loads a library made of
   `kernel.cpp` and `JankHost.lean`. Lean starts with the first check, on its own thread.
2. Every top-level `def`/`defn` is recorded as source in a registry keyed by `ns/name`,
   before it is evaluated: `jank2lean.host` wraps `clojure.core/load` for files, and
   `jank2lean.nrepl` wraps the nREPL server's eval.
3. `prove!` quotes the theorem and evaluates the proof macros into jank data. At runtime
   `jank2lean.runtime/prove-runtime!`:
   - resolves the theorem’s free symbols and fetches their captured definitions;
   - walks dependencies and emits only that slice;
   - translates the definitions, theorem, and proof forms to Lean;
   - calls `jankElabHost`, which runs `Lean.Elab.runFrontend` and therefore the kernel.
4. The result is `ok` or an error string. Unsupported constructs are rejected instead of
   being silently modeled as something else.

## Files

- `project.clj` — the jank project definition; `lein repl` runs `jank2lean.repl`.
- `lean-toolchain` — the Lean version.
- `build-bridge.sh` — builds and caches the library between jank and Lean.
- `compile-modules.sh` — compiles jank2lean's own namespaces ahead of time and caches them.
- `compiler.sh` — what these two share: jank's compiler and its flags.
- `host.hpp` — what `jank2lean.bridge` runs: it loads the library, and has the two scripts run.
- `jank-build.bb` — the include folder for the jank compiler.
- `JankHost.lean` — Lean check host: imports, the shared prelude environment, the soundness audit, diagnostics.
- `src/jank2lean.jank` — public library: logic vars, `prove!`, proof macros, all
  documented.
- `src/jank2lean/bridge.jank` — loads Lean and jank2lean's C++ into the process.
- `src/jank2lean/host.jank` — records what files define, and builds a project's Lean libraries.
- `src/jank2lean/nrepl.jank` — records what an editor evaluates.
- `src/jank2lean/repl.jank` — what `lein repl` runs: jank's REPL and nREPL server, with proofs.
- `viz/jank2lean/cards.jank` — the proof you are working on, in the window of [cards](../cards); `tools/cards.sh` opens it.
- `src/jank2lean/main.jank` — what `lein prove` runs: files, `@check ns`, `@eval form`.
- `src/jank2lean/schema.jank` — jankifier type vocabulary mapped to Lean model types,
  plus the `defschema` registry.
- `src/jank2lean/runtime.jank` — dependency slicing, model generation, proof translation,
  elaboration bridge.
- `test/lean_kernel/simple.jank`, `medium.jank`, `complex.jank` — ordinary jank definitions,
  specs, and callable theorem functions.
- `test/lean_kernel/examples.jank` — requires the three examples.
- `test/runtime_run.jank` — scripted runtime proofs.
- `test/collision_run.jank` — same short name in two namespaces.
- `test/macro_run.jank` — a macro used by a definition in its own namespace.
- `test/unsupported_run.jank` — unsupported constructs are rejected.
- `test/analyzer_run.jank` — exposes jank’s analyzed IR as jank data.
- `test/int32_run.jank` — detached schemas and `:u32`/`:i32`/`:i64` overflow tests.
- `test/int_conformance_run.jank` — jank's integer rules, live runtime vs model.
- `test/numbers_as_in_jank.jank` — each number operation on every mix of number types, jank vs model.
- `test/lean_kernel/real/fsdb/log.jank` — pure fsdb log and its proofs.
- `test/lean_kernel/real/fsdb/store.jank` — checksummed file store boundary.
- `test/lean_kernel/real/fsdb/main.jank` — fsdb command-line entry point.
- `test/fsdb_run.jank`, `test/fsdb_store_run.jank` — fsdb proofs and store checks.
- `determinismo-model/FsdbDisk.lean` — determinismo `Determinismo.Disk` model of
  the same checksummed recovery.
- `determinismo-model/FsdbNode.lean` — `NodeM` WAL handlers and exhaustive
  fault searches (separate Lake project).
- `test/effect_run.jank` — effect classification rejects effectful slices.
- `test/effect_boundary_run.jank` — print-only effect boundary modeled with
  `prove-with-effects!`.
- `test/stateful_boundary_run.jank` — a real `spit` write modeled as the
  stateful boundary, then verified on disk.
- `test/read_boundary_run.jank` — a `slurp` read boundary, also verified on disk.
- `test/cpp_builtin_run.jank` — `cpp_builtin_operator_call` translation.
- `test/cpp_assign_run.jank` — local `cpp/=` assignment modeled as a threaded
  Lean `let`.
- `test/cpp_member_ir_run.jank` — `cpp_member_access`/`cpp_member_call` IR
  translation, plus structured limits for `cpp_new`/`throw_`.
- `test/cpp_struct_run.jank` — a real `defcstruct` with fields and a method;
  the Lean structure and method model are derived from `:jankifier/struct`
  metadata; member access and member call are both kernel-checked.
- `test/cpp_methods.jank` — methods of `cpp/raw` structs: compiled code and model
  give the same values, and what can't be read is refused with the reason.
- `test/cpp_numbers.jank` — `(cpp/int x)` and `(cpp/+ a b)` straight from jank, compared
  with what jank gives.
- `test/raw_cstruct_run.jank` — a `cpp/raw` struct whose fields and simple
  method are extracted with clang and kernel-checked through pointer type
  hints.
- `test/raw_virtual_run.jank` — a `cpp/raw` base/derived hierarchy with
  virtual `area`; both derived implementations are kernel-checked.
- `test/raw_template_run.jank` — a `Box<T>` template instantiated as
  `Box<double>` through a `using` alias; its field and method are
  kernel-checked.
- `test/raw_pointer_run.jank` — pointer fields plus the `JankPtr`
  address/value/alive ownership model and alias law.
- `test/raw_raii_run.jank` — clang-extracted destructor/throw metadata plus
  kernel-checked cleanup on normal and throwing paths.
- `test/throw_boundary_run.jank` — a `throw` branch modeled as unreachable
  under a `Nat` guard and checked with `prove-with-effects!`.
- `test/try_boundary_run.jank` — `try`/`catch` with the catch variable bound to the
  thrown value (`Except`-modeled), universally kernel-checked.
- `test/try_policy_run.jank` — non-tail and call-argument throws are modeled;
  multiple catch-all clauses and `persistent_string` typed catches are modeled;
  an unmatched `std.exception` catch does not cover a string throw. A
  proof-level check covers the non-tail shape.
- `test/catch_ir_run.jank` — analyzer IR exposes `catch_all`/`catch_type` for the
  catch policy.
- `test/try_finally_run.jank` — `try`/`catch`/`finally` with the catch value used
  (`Except`-modeled), kernel-checked.
- `test/try_unwind_run.jank` — universal `Except` unwinding for non-tail throws,
  a throwing catch caught by an outer `try`, and a throwing `finally` caught by
  an outer `try`.
- `test/try_catch_types_run.jank` — universal tests for disjoint
  `persistent_string`/`integer` catches, first-match ordering, skipped
  non-matching catches propagating to an outer `try`, `:default` fallback, and
  a mixed-payload catch-all preserving the tagged `JankError`. The
  `error-is-string`/`error-string`/`error-int` helpers dispatch on the tag and
  extract the payload.
- `test/try_control_run.jank` — universal tests for throws in `case`, ascending
  and descending counter loops, decreasing-measure loops (plain, under `try`,
  and stateful), throwing loop initializers, throwing loop bounds, and
  non-canonical `do` loop bodies with a tail `recur`.
- `test/loop_measure_run.jank` — explicit-measure loops whose counter does not
  decrease automatically: affine `with-measure` loops (plain, outer-parameter,
  `Except`, and stateful), proof-carrying `with-measure-proof` loops with a
  non-affine division measure (plain, `Except`, and stateful), multi-path
  proof-carrying loops with two conditional recur branches (plain, `Except`,
  and stateful), case-bodied proof-carrying loops (plain, `Except`, and
  stateful), a proof-carrying recur through a `let` alias, a nested loop whose
  inner `recur` is not attributed to the outer measure, an explicit finite-fuel
  loop with a non-monotone update, an unannotated loop using partial `Except`
  semantics, a nonterminating loop of which no value can be proved, a rejected non-decreasing affine measure,
  and rejected unproved non-affine/multi-path/case measures.
- `test/partial_loop_run.jank` — under `prove-partial!`, a terminating loop is
  `.ok value`.
- `test/soundness.jank` — false claims that hold only if running out of steps
  gives a value, or if a caller carries on after a callee threw; none may pass.
- `test/try_top_boundary_run.jank` — explicit top-level `:uncaught` boundary:
  throwing catch/finally remain `Except` errors when allowed, and are rejected
  otherwise.
- `test/exception_result_run.jank` — `prove-except!` keeps escaping exceptions
  as `Except` results: value/error/payload theorems for an unmatched throw and
  a throwing `finally`, plus value/error/payload theorems for a stateful
  function returning `Except (JankError × JankState)`.
- `test/cpp_struct_run.jank` — additionally checks a throw before a C++ member
  access and the member-access exception path.
- `test/cpp_alloc_run.jank` — `cpp_new`/`cpp_delete` value semantics
  (`new` is its value, `delete` is the default) with a kernel-checked theorem.
- `test/cpp_compound_run.jank` — end-to-end `cpp/+=` compound assignment.
- `test/atom_boundary_run.jank` — local atom creation, `swap!`, and `deref`
  modeled as a stateful boundary and kernel-checked.
- `test/reset_boundary_run.jank` — local atom `reset!` followed by `deref`,
  universally kernel-checked.
- `test/atom_ref_run.jank` — atoms held in maps and passed to functions (the
  component style): two maps holding separate atoms, one atom reached through two
  names, an escaping local atom updated by a callee, and a universal theorem
  over the heap.
- `test/doseq_state_run.jank` — `doseq` whose body updates a global atom (the
  order of the updates is proved) or a heap atom.
- `test/kw_case_run.jank` — `case` on keywords (jank dispatches by hash; each
  branch re-checks its literal, so the model is an exact `if` chain), pure and
  stateful.
- `../raft/proofs/raft/proof/world.jank` + `../raft/proofs/raft/proof/server_proofs.jank` —
  `raft.server/handle!` translated from its own code, with `send!`, `persist!`
  and `reset-deadline!` replaced by `defmodel`s that log I/O events in order.
  R1 is proved at the server: a vote reply (and an AppendEntries reply) leaves
  only with the vote state already persisted. The pre-R1 order (reply, then
  persist) fails the same statement, and `l/search!` finds a concrete vote
  that leaves before it is durable. `../raft/proofs/raft/proof/server_safety.jank` proves,
  in jank, that a leader's `broadcast-append!` only sends, each send carrying
  the state just persisted: statements about worlds (`[w :world]`,
  `(l/after w (f …))`, `(l/deref-in w atom)`, `(l/heap w T)`). An atom held in a
  value keeps what is put in it only where it exists: `(l/in-world? w atom)`.
- `../raft/proofs/raft/proof/log_proofs.jank` + `log_safety.jank` — follower log safety
  (Raft §5.3) for the real `raft.core/append-entries-state`: on a contiguous log,
  an AppendEntries that conflicts with nothing removes no entry. The whole proof
  is jank: `l/deflemma`s about `entry-at` and `merge-log` (a valid log's indices
  are a range, merging a valid batch only appends past the log's end), then the
  case split over the handler. `l/search!` finds the pre-fix truncating handler
  erasing committed entries.
- `../raft/proofs/raft/proof/crash.jank` + `crash_safety.jank` — one server that may crash
  after any prefix of a handler's I/O and restart from its last persisted state.
  The node is modeled in jank (memory, disk, every message sent) around the real
  `handle!` (including Raft §7 `InstallSnapshot`), `tick-at!` (leader heartbeats
  and election timeouts), `submit!`, `submit-client!` (deduplicated client
  commands) and `compact!` (log compaction).
  Crash-safe voting is proved for every starting state with a real id and every
  sequence of deliveries, timer ticks, client commands and crash points: the
  votes that leave the node name at most one candidate per term. `l/search!` finds the send-first mutant voting twice: it crashes after
  the reply leaves, before the vote is on disk, then grants another candidate.
  The proof is jank: the broadcasts' effect on the world as equations
  (`l/reset-in`), a lemma per handler and per action of the server, and the
  node invariant kept by every step, crash or not.
- `../raft/proofs/raft/proof/servers.jank` + `servers_safety.jank`, `entries_safety.jank`,
  `logmatch_safety.jank`, `commit_safety.jank`, `client_safety.jank` and `liveness.jank` (proofs in jank) — a cluster of those
  nodes. The network is every message ever sent, delivered to its addressee in
  any order, any number of times or never. Raft's Election Safety is proved for
  the real server code: for distinct, real ids and any deliveries, election
  timeouts, client commands and crashes, two leaders of one term are one node, at the same
  point of a run and across time (a leader after any actions and one after
  any more actions). The network agrees: every AppendEntries ever sent in a
  term came from one node (`cluster-one-sender`). And an entry is
  fixed by its term and index: two entries with the same term and index, in
  any node's log or any message, are the same entry
  (`cluster-unique-entries`, proved in jank in `entries_safety.jank`;
  runs shorter than i32max actions, since indices are `:i32`). Raft's Log
  Matching holds too: two nodes' logs that hold an entry with the same index
  and term hold the same entries up to it (`cluster-log-matching`, in
  `logmatch_safety.jank`). And Leader Append-Only: a node that leads one term
  at two points of a run still holds, at the later one, every entry it had at
  the first (`cluster-leader-append-only`, in `entries_safety.jank`).
  And State Machine Safety: every two nodes hold the same retained entries up to
  the smaller of their commit indexes (`cluster-state-machine-safety`, in
  `commit_safety.jank`). The invariant keeps a ghost `G` (each term's leader log)
  and a per-node full uncompacted log ghost `L`, as witnesses the code never
  sees. Through them the proof shows Leader Completeness: the majority that
  committed an entry and the voters of any later leader share a node, which
  passed the entry on with its vote. Leader Completeness is a theorem of its own
  too: a leader holds every node's retained log up to its commit index, for each
  node of its term or an earlier one (`cluster-leader-completeness`). And
  Snapshot Safety (`cluster-snapshot-safety`, in `commit_safety.jank`):
  across arbitrary compactions and Raft §7 `InstallSnapshot` RPCs (both Step 6
  suffix-keeping and log replacement), every node's `committed-commands-vec`
  (snapshot commands followed by uncompacted committed log commands) has length
  equal to its `commit-index` and agrees with every other node's up to the
  smaller of their commit indexes. With Election Safety, Leader Append-Only and
  Log Matching, these are Raft's five safety properties plus Snapshot Safety, all
  proved for the real server code across compaction and `InstallSnapshot`. In
  `client_safety.jank`, two more properties cover `submit-client!` across
  compaction and snapshots: at-most-once client deduplication (no node's log
  holds a `(client-id, request-id)` at two distinct indices,
  `cluster-client-dedup`) and client-result agreement (any two nodes'
  cached `:client-results` entries for the same `[client-id request-id]` agree
  on the command, `cluster-client-results-safety`). In `liveness.jank`, three bounded
  liveness theorems hold uniformly for every non-empty cluster size `N >= 1`
  (distinct ids excluding `-1` and `0`): a crash-free schedule of at most
  `N + 1` actions elects a leader (`cluster-election-liveness`), at most
  `2N + 2` actions commits any command at index 1 on the leader
  (`cluster-commit-liveness`, which caught and fixed a real 1-node bug
  where `append-command`/`append-client-entry` never called `advance-commit`),
  and at most `3N + 2` actions commits it on every node in the cluster
  (`cluster-all-commit-liveness`). The send-first mutant breaks the last
  two safety properties and client-result agreement, and `l/search!` finds the runs.
  `l/search!`
  finds two leaders in one term with the send-first mutant (three nodes: a
  vote leaves, its voter crashes before persisting it, then wins the same term
  itself).
- `../raft/proofs/raft/proof/membership.jank` + `membership_safety.jank` and
  `membership_liveness.jank` (proofs in jank) — dynamic cluster membership over
  the real `raft.server` (Ongaro PhD §4.1 single-server membership changes plus
  the 2015 current-term-commit erratum, with standby joining servers booting
  with empty `:peers`, config entries replicated in the log, conflict rollback
  via `active-config`, and `:snapshot-config` propagation across compaction and
  `InstallSnapshot`). Lean-side `l/search!` reproduces both classic split-brain
  bugs on pre-fix mutants (local un-replicated membership edits and omitting the
  current-term-commit guard in a 4-node cluster) and finds `:none-found` on the
  real code. Six dynamic safety theorems hold for arbitrary reconfigurations,
  compactions, `InstallSnapshot` RPCs, leadership transfers, and crashes, over
  `server/handle-ext!` and `server/transfer-leadership!` (`node_safety.jank`:
  `election-safety`, `one-sender-per-term`, `log-matching`, `leader-completeness`,
  `state-machine-safety`, `commands-safety`), and two bounded
  liveness theorems hold uniformly for every valid cluster size: removing a peer
  commits the shrunk configuration in at most `3M + 6` crash-free actions
  (`dyn-remove-peer-liveness`), and adding a standby server commits the
  grown configuration and catches the joining server up to `commit-index >= 2`
  in at most `4N + 6` crash-free actions (`dyn-add-peer-liveness`). All
  eight theorems rest only on Lean's standard three axioms (`propext`,
  `Classical.choice`, `Quot.sound`).
- `../raft/proofs/raft/proof/catchup.jank` — a follower that falls behind a new leader.
  `l/search!` found it never caught up: the leader's next index never backed
  off after a rejection (R10). After the fix the same search finds the run where
  it catches up.
- `../raft/src/raft/storage.jank` + `../raft/src/raft/durable.jank` + `../raft/src/raft/bin.jank` +
  `../raft/proofs/raft/proof/disk.jank` + `../raft/proofs/raft/proof/bytes.jank` — a node's
  file, and the proof that a node that starts has what it saved, after any sequence of
  starts, saves and crashes, also in the middle of a write.
- `../raft/src/raft/tcp.jank` + `../raft/src/raft/tls.jank` + `../raft/src/raft/transport.jank` +
  `../raft/src/raft/wire.jank` + `../raft/proofs/raft/proof/transport_safety.jank` — hardened
  non-blocking TCP/mTLS transport (`poll()` timeouts replacing `EAGAIN`
  busy-loops, 4 MiB `MAX_FRAME_BYTES` cap on send/recv, safe EDN parsing, dead
  socket eviction with reconnect backoff) and pure authenticated wire envelope.
  Six machine-checked theorems prove envelope round-trip, oversized frame
  rejection, forged-token rejection, sender/recipient spoofing rejection, and
  batch dispatch invariance (`transport-auth-dispatch-safety`).
- `../raft/src/raft/protocol.jank` + `../raft/src/raft/sm.jank` +
  `../raft/proofs/raft/proof/prod_features_safety.jank` — production Raft protocol
  extensions: PreVote (§9.6), ReadIndex (§6.4), chunked `InstallSnapshot`
  streaming, and a deterministic KV state machine. Six machine-checked theorems
  prove PreVote non-disruption & liveness, ReadIndex current-term-commit &
  quorum requirements, chunked snapshot reassembly equivalence, KV put/get
  round-trip & isolation, and KV prefix determinism.
- `../raft/proofs/raft/proof/env.jank` + `../raft/proofs/raft/proof/env_demo.jank` +
  `../raft/proofs/raft_prod_soak.jank` — composable Environment & Fault Model library
  (`ideal`, `lossy-network`, `crash-stop`, `adversarial`, `with-*`, `compose`,
  subsumption, and built-in Elle rw-register linearizability checker). Five
  machine-checked theorems prove the fault-profile lattice, monotone trace
  admissibility, Elle rw-register replay soundness, cross-node Raft KV
  linearizability, and ReadIndex KV linearizability, paired with an end-to-end
  mTLS + binary CRC32 WAL + PreVote + ReadIndex + crash-recovery + Elle soak test.
- `../raft/src/raft/bin.jank` — the binary TLV + IEEE CRC32 codec of both the
  TCP/mTLS transport and the files on disk.
- `../raft/src/raft/ops.jank` + `../raft/src/raft/metrics.jank` +
  `../raft/src/raft/cli.jank` + `../raft/proofs/raft/proof/ops_safety.jank` +
  `../raft/proofs/raft/proof/perf_bounds.jank` —
  batched POSIX `poll()`, `TimeoutNow` leadership transfer (§3.10), non-voting
  learners, batched appends & pipelining, 64-bit index helper,
  PreVote & ReadIndex write nothing, Prometheus metrics, native
  benchmarks (`../raft/proofs/raft_bench.jank`), and a live 3-OS-process `SIGKILL` +
  torn-WAL chaos runner (`tools/raft-multiprocess-chaos.sh`).
- `../raft/proofs/raft/proof/cpp_safety.jank` + `../raft/proofs/raft/proof/server_ext_safety.jank` —
  direct Lean 4 proofs over the real compiled C++ structs (`raft_cpp::BinFrameGuard`,
  `BinReaderBounds`, `TcpFramer`, `AtomicWritePhase`, `TlsConnGuard`) parsed via
  libclang AST from `bin.jank`, `tcp.jank`, `durable.jank`, and `tls.jank`
  (paired with 4 C++ mutation tests), plus `raft.transport/backoff-delay-ms`
  bounds, full multi-entry `merge-log-fast` equivalence, and `raft.server/handle-ext!`
  crash-safety proofs.
- `tools/prove-parallel.py` — proves a project's manifest in parallel processes.
- `test/global_atom_run.jank` — top-level `(def counter (atom 0))` state is
  threaded explicitly through `swap!`/`reset!`/`deref` and through stateful
  function calls; universal kernel-checked theorems cover direct, cross-call,
  indirect, theorem-level sharing, nested/recursive calls, stateful
  `try`/`catch`, stateful loops with throwing bodies, and throwing loop bounds.
- `test/cpp_raw_run.jank` — unmodeled `cpp_raw` is rejected; `defcpp-raw "43"
  43` registers a model and proves `raw-modeled = 43`.
- `test/collection_run.jank` — vector literals and expression constructors,
  `count`, `nth`, `conj`, `first`, `rest`, `empty?`, map literals with `get`,
  `count`, `assoc`, `dissoc`, `update`, nested map/vector values, and set
  literals with `contains?` and `count`, plus
  `map`/`filter`/`reduce`/`mapv`/`filterv`/`fold` with known functions and
  simple `fn` lambdas, are translated to Lean `List` operations and
  kernel-checked. `assoc-in` and `update-in` expand through the same nested
  `assoc`/`get`/`update` model. Non-recursive `letfn` forms and capturing
  closures are translated to local Lean functions. Collection laws can
  quantify over `List` binders, e.g. `[v "List Int32"]`. Arbitrary-depth
  collection schemas use vector syntax such as
  `[:map :keyword [:map :keyword :i32]]`.
- `test/bit_run.jank` — bitwise and shift C++ operators.
- `test/int_width_run.jank` — detached schemas for every signed/unsigned width
  (`i8`..`u64`), with wrapping tests.
- `test/ir_control_run.jank` — `case` and `loop`/`recur` translated from analyzer IR.
- `test/multi_run.jank` — multi-arity, cross-arity, and mutual recursion.
- `test/source_multi_run.jank` — multi-arity through the source fallback.
- `test/mutation_run.jank` — parameterized mutation checks built from jank theorem
  and proof data.
- `test/elle_run.jank` — Elle rw-register history emitted from fsdb.
- `elle-model/FsdbElle.lean` — Elle Lean checker for the linear and stale
  histories (separate Lake project).
- `PLAN.md` — the real-program roadmap (filesystem DB, determinismo SDK, Elle).
- `test/leanlib_run.jank` — external Lean import.
- `LeanLibDemo.lean` — the small external Lean library used by that test.
- `jank_kernel.hpp` / `kernel.cpp` — direct kernel bridge and definition registry.
- `proofs.jank` — low-level direct kernel-term smoke test.
- `reload.jank` — plain jank hot-reload demo.

## The REPL and editors

`lein repl` is the alias `run -m jank2lean.repl` in `project.clj`: jank's own REPL and nREPL
server, started after jank2lean is loaded. The port is in `.nrepl-port`. An editor's
jack-in runs the same command. To connect to a REPL that is already running, use
`cider-connect-clj` (Calva: "Connect to a running REPL") with that port.

Use `(require 'my.ns :reload)` or your editor's load command after editing a file. Evals
run on a thread with a 1 GiB stack, so large proof files load in the REPL.

Replace a var with a model in proofs (the live code is unchanged):

```clojure
(defn emit! [x] (println x))          ; the real effect
(def emitted (atom []))
(l/defschema emitted [] [:vec :nat])
(defn emit-model [x] (swap! emitted conj x))
(l/defmodel emit! emit-model)         ; proofs now see emits as events
(l/models)                            ; => {"user/emit!" "user/emit-model"}
```

## Build and run

```sh
# a standalone proof script, or the project's full manifest under tools/
lein prove test/repl_run.jank
(cd ../raft && lein prove --manifest tools/manifest.txt)
# for single-suite or single-theorem iteration, use `lein repl` with `(l/check! ns/thm)` / `(l/check-ns! 'ns)`

# everything in the project's tools/manifest.txt, compared with its tools/expected-status.txt
# (in ../raft and ../hitchhikers-guide: ../jank2lean/tools/prove-all.sh)
./tools/prove-all.sh --jobs 6

# a proof that imports a Lean library, found through LEAN_PATH
lean -o target/lean/LeanLibDemo.olean LeanLibDemo.lean
LEAN_PATH="$PWD/target/lean" lein prove test/leanlib_run.jank
```

The output is structured. Representative lines:

```text
runtime-unsupported: {:status :error, :diagnostics [{:severity error, :message "unsupported vector literal" ...}], ...}
runtime-analyzer: def
runtime-int32: :ok
runtime-int32-wrap: :ok
runtime-int32-i32-wrap: :ok
runtime-int64-i64-wrap: :ok
runtime-int32-model: namespace JankCheck10 ... def add32 (x : Int) : Int := (jank_add x 1) ...
runtime-effect: :error
runtime-effect-class: [[:effect println]]
runtime-ir-case: {:status :ok, :diagnostics []}
runtime-ir-loop: {:status :ok, :diagnostics []}
runtime-multi-1: {:status :ok, :diagnostics []}
runtime-multi-2: {:status :ok, :diagnostics []}
runtime-multi-cross: {:status :ok, :diagnostics []}
runtime-mutual-even: {:status :ok, :diagnostics []}
runtime-mutual-odd: {:status :ok, :diagnostics []}
runtime-mutation-append-ok: {:status :ok, :diagnostics []}
runtime-mutation-append-buggy: {:status :error, ...}
runtime-mutation-lookup-buggy: {:status :error, ...}
runtime-mutation-int32-ok: {:status :ok, :diagnostics []}
runtime-mutation-int32-buggy: {:status :error, ...}
runtime-effect-modeled: {:status :ok, :effects [{:kind :effect, :name println, ...}], ...}
runtime-effect-blocked: {:status :error, :effects [...], ...}
runtime-stateful-modeled: {:status :ok, :effects [{:kind :effect, :name spit, ...}], ...}
runtime-stateful-run: 7
runtime-stateful-file: 7
runtime-read-modeled: {:status :ok, :effects [{:kind :effect, :name slurp, ...}], ...}
runtime-read-run: 11
runtime-read-file: present
runtime-cpp-add: :ok
runtime-cpp-and: :ok
runtime-cpp-or: :ok
runtime-cpp-shl: :ok
runtime-cpp-shr: :ok
runtime-cpp-assign: {:status :ok, :diagnostics []}
runtime-cpp-member-access-ir: (v.x)
runtime-cpp-member-call-ir: (b.f x )
runtime-cpp-compound-assign-ir: [x (x + 2)]
runtime-cpp-compound-assign-body: (let x := (x + 2); x)
runtime-cpp-struct-access: {:status :ok, :diagnostics []}
runtime-cpp-struct-call: {:status :ok, :diagnostics []}
runtime-cpp-new-value: v
runtime-cpp-delete-value: 0
runtime-cpp-new-delete: {:status :ok,
                         :effects [{:kind :alloc, :name cpp_delete, ...}
                                   {:kind :alloc, :name cpp_new, ...}],
                         :diagnostics []}
runtime-cpp-raw-effect: [[:ffi cpp_raw]]
runtime-cpp-raw-requires-model-ok: true
runtime-cpp-raw-unmodeled: {:status :error,
                            :diagnostics [{:message "cpp_raw requires a defcpp-raw model"}]}
runtime-cpp-raw-unmodeled-ok: true
runtime-cpp-raw-modeled: {:status :ok, ...}
runtime-cpp-raw-modeled-ok: true
runtime-collection-vector: :ok
runtime-collection-count: :ok
runtime-collection-nth: :ok
runtime-collection-conj: :ok
runtime-collection-first: :ok
runtime-collection-rest: :ok
runtime-collection-construct: :ok
runtime-collection-map: :ok
runtime-collection-map-get: :ok
runtime-collection-map-count: :ok
runtime-collection-set: :ok
runtime-collection-set-has: :ok
runtime-collection-set-count: :ok
runtime-collection-empty: :ok
runtime-collection-assoc: :ok
runtime-collection-dissoc: :ok
runtime-collection-update: :ok
runtime-collection-nested-get: :ok
runtime-collection-nested-inner: :ok
runtime-collection-nested-assoc: :ok
runtime-collection-map-vec: :ok
runtime-collection-map-vec-get: :ok
runtime-collection-map-fn: :ok
runtime-collection-map-lambda: :ok
runtime-collection-filter: :ok
runtime-collection-reduce: :ok
runtime-collection-reduce-noinit: :ok
runtime-collection-mapv: :ok
runtime-collection-filterv: :ok
runtime-collection-fold: :ok
runtime-collection-map-law: :ok
runtime-collection-assoc-law: :ok
runtime-collection-deep-schema: :ok
runtime-collection-assoc-in: :ok
runtime-collection-assoc-in-law: :ok
runtime-collection-update-in: :ok
runtime-collection-list-induction-count: :ok
runtime-collection-list-induction-id: :ok
runtime-collection-letfn: :ok
runtime-collection-letfn-rec: :ok
runtime-collection-function-param: :ok
runtime-collection-destructure-let: :ok
runtime-collection-destructure-param: :ok
runtime-collection-destructure-rest-first: :ok
runtime-collection-destructure-rest-count: :ok
runtime-collection-destructure-keys: :ok
runtime-cpp-struct-access: :ok
runtime-cpp-struct-call: :ok
runtime-raw-cstruct-field: :ok
runtime-raw-cstruct-method: :ok
runtime-raw-virtual-circle: :ok
runtime-raw-virtual-square: :ok
runtime-raw-template-field: :ok
runtime-raw-template-method: :ok
runtime-raw-pointer-field: :ok
runtime-raw-pointer-new: :ok
runtime-raw-pointer-delete-alive: :ok
runtime-raw-pointer-delete-addr: :ok
runtime-raw-pointer-alias: :ok
runtime-raw-raii-field: :ok
runtime-raw-raii-normal: :ok
runtime-raw-raii-throw: :ok
runtime-dynamic-default: :ok
runtime-dynamic-call: :ok
runtime-dynamic-bound: :ok
raft-leaders-1: (1)
raft-committed-2: (:set-a :set-b)
raft-leaders-failover: (2)
raft-runtime-leaders: (3)
raft-runtime-failover-committed: ...
majority-5-duplicate: {:status :ok, :diagnostics []}
request-vote-term: {:status :ok, :diagnostics []}
append-command-term: {:status :ok, :diagnostics []}
append-entries-term: {:status :ok, :diagnostics []}
commit-index-next: {:status :ok, :diagnostics []}
advance-commit: {:status :ok, :diagnostics []}
step-term: {:status :ok, :diagnostics []}
run-term: {:status :ok, :diagnostics []}
cluster-new-node-1: {:status :ok, :diagnostics []}
cluster-new-node-2: {:status :ok, :diagnostics []}
cluster-set-node: {:status :ok, :diagnostics []}
raft-proof-cluster-send-count: {:status :ok, :diagnostics []}
raft-proof-cluster-send-nodes: {:status :ok, :diagnostics []}
cluster-deliver-vote: {:status :ok, :diagnostics []}
cluster-run-season: {:status :ok, :diagnostics []}
step-leader-append: {:status :ok, :diagnostics []}
two-majorities-share-a-member: {:status :ok, :diagnostics []}
NREPL-PROOF: {:status :ok, :diagnostics []}
majority-holds: {:status :ok, :diagnostics []}
majority-mutant-fails: {:status :error, ...}
merge-entry-holds: {:status :ok, :diagnostics []}
merge-entry-mutant-fails: {:status :error, ...}
raft-vote-duplicate-role: :candidate
raft-vote-third-role: :leader
runtime-cpp-new-effects: [[:alloc cpp_new]]
runtime-throw-modeled: {:status :ok, :effects [{:kind :effect, :name throw, ...}], ...}
runtime-try-universal: :ok
runtime-try-finally-universal: :ok
runtime-try-finally-zero: {:status :ok, :diagnostics []}
runtime-try-finally-ok: :ok
runtime-catch-ir-object: true
runtime-catch-ir-default: true
runtime-try-nontail: :ok
runtime-try-catch-throw: :ok
runtime-try-finally-throw: :ok
runtime-try-nontail-modeled: true
runtime-try-argument-throw-modeled: true
runtime-try-catch-throw-toplevel: throwing catch/finally requires an outer try
runtime-try-finally-toplevel-limit: try without catch cannot propagate throws
runtime-try-multiple-catch-modeled: true
runtime-try-typed-catch-modeled: true
runtime-try-unmatched-catch: uncaught throw type String
runtime-catch-types: :ok
runtime-catch-order: :ok
runtime-catch-skip: :ok
runtime-catch-default: :ok
runtime-catch-mixed: :ok
runtime-catch-payload: :ok
runtime-catch-unmatched-top: :ok
runtime-catch-unmatched-blocked: :error
runtime-try-case: :ok
runtime-try-loop: :ok
runtime-try-loop-init: :ok
runtime-try-loop-bound: :ok
runtime-try-loop-down: :ok
runtime-try-loop-fuel: :ok
runtime-try-loop-measure: :ok
runtime-try-loop-measure-two: :ok
runtime-try-loop-measure-throw: :ok
runtime-loop-user-measure: :ok
runtime-loop-user-measure-try: :ok
runtime-loop-user-measure-outer: :ok
runtime-loop-user-measure-state: :ok
runtime-loop-bad-measure: :error
runtime-loop-nonaffine-measure: :ok
runtime-loop-nonaffine-try: :ok
runtime-loop-nonaffine-state: :ok
runtime-loop-nonaffine-bad: :error
runtime-loop-multipath-nonaffine: :ok
runtime-loop-multipath-try: :ok
runtime-loop-multipath-state: :ok
runtime-loop-multipath-bad: :error
runtime-loop-case-multipath: :ok
runtime-loop-case-try: :ok
runtime-loop-case-state: :ok
runtime-loop-case-bad: :error
runtime-loop-let-alias: :ok
runtime-loop-nested: :ok
runtime-loop-explicit-fuel: :ok
runtime-loop-no-fuel: :ok
runtime-loop-plain-value-negative: :error
runtime-partial-value: :ok
runtime-except-result-value: :ok
runtime-except-result-error: :ok
runtime-except-result-payload: :ok
runtime-except-result-finally: :ok
runtime-state-except-result-value: :ok
runtime-state-except-result-payload: :ok
runtime-state-except-result-error: :ok
runtime-try-top-catch-throw: :ok
runtime-try-top-catch-throw-blocked: :error
runtime-try-top-finally-throw: :ok
runtime-try-member-access-modeled: true
runtime-cpp-member-throw: :ok
runtime-try-proof-nontail: {:status :ok, :diagnostics []}
runtime-cpp-compound-assign: :ok
runtime-atom-modeled: {:status :ok,
                       :effects [{:kind :effect, :name atom, ...}
                                 {:kind :effect, :name swap!, ...}
                                 {:kind :effect, :name deref, ...}],
                       :diagnostics []}
runtime-reset-modeled: {:status :ok,
                        :effects [{:kind :effect, :name atom, ...}
                                  {:kind :effect, :name reset!, ...}
                                  {:kind :effect, :name deref, ...}],
                        :diagnostics []}
runtime-global-atom-swap: {:status :ok, ...}
runtime-global-atom-reset: {:status :ok, ...}
runtime-global-atom-two-cells: {:status :ok, ...}
runtime-global-atom-shared: {:status :ok, ...}
runtime-global-atom-theorem-shared: {:status :ok, ...}
runtime-global-atom-indirect-shared: {:status :ok, ...}
runtime-global-atom-threaded: true
runtime-global-atom-cross-threaded: true
runtime-global-atom-nested: {:status :ok, ...}
runtime-global-atom-if-universal: {:status :ok, ...}
runtime-global-atom-nested-call: {:status :ok, ...}
runtime-global-atom-nested-universal: {:status :ok, ...}
runtime-global-atom-recursive: {:status :ok, ...}
runtime-global-atom-recursive-universal: {:status :ok, ...}
runtime-global-atom-stateful-try: {:status :ok, ...}
runtime-global-atom-loop-try: {:status :ok, ...}
runtime-global-atom-loop-recursive: {:status :ok, ...}
runtime-global-atom-loop-bound: {:status :ok, ...}
runtime-global-atom-loop-measure: {:status :ok, ...}
runtime-global-atom-top-catch-throw: {:status :ok, ...}
runtime-global-atom-theorem-fresh-negative: {:status :error, ...}
  ; intentional negative control: a fresh-state equality is false
runtime-bit-and: :ok
runtime-bit-or: :ok
runtime-bit-xor: :ok
runtime-bit-shl: :ok
runtime-bit-shr: :ok
runtime-bit-not32: :ok
runtime-i8-wrap: :ok
runtime-u8-wrap: :ok
runtime-i16-wrap: :ok
runtime-u16-wrap: :ok
runtime-i32-wrap: :ok
runtime-u32-wrap: :ok
runtime-i64-wrap: :ok
runtime-u64-wrap: :ok
runtime-source-multi-arities: {source-multi-run/sm {1 sm__1, 2 sm__2}}
runtime-elle-linear-history: [...]
runtime-elle-stale-history: [...]
runtime-arrow: {:status :ok, ..., :cached true, :elapsed-ms 0}
runtime-fact-correct: {:status :ok, :dependencies ["lean-kernel.medium/fact" "lean-kernel.medium/spec-fact"], :namespace "JankCheck22", ...}
runtime-cache: true
runtime-checks-isolated: :error
runtime-parallel: [:ok :ok]
runtime-fact-value: :ok
runtime-gcd-value: :ok
```

`runtime-unsupported`, `runtime-effect`, and `runtime-int32-model` are expected.
The first two verify rejection (unsupported vector, effectful slice);
`runtime-int32-model` is a deliberately failing check used to print the generated
`:u32` model source. All model-building checks in this run report
`:model-source :analyzer-ir` (24 results, 0 source fallbacks).
`runtime-checks-isolated` is expected to fail: a second check cannot use the first
check's generated theorem name, because every check elaborates on the same base
environment. `runtime-fact-value`
and `runtime-gcd-value` check that the Lean model computes the same concrete results as
jank for small values.

## Current scope

- Definitions and dependency edges are translated from jank analyzer IR when supported;
  otherwise the source translator is used and the result says `:model-source :source`.
  Macros are expanded in the definition’s namespace.
- The IR serializer covers functions, do/if/let, `case`, counter,
  decreasing-measure, explicit `with-measure`, and finite-fuel `with-fuel`
  `loop`/`recur`,
  calls, local/var references, literals, C++ calls/conversions, bitwise/shift
  operators, and named recursion.
  Other kinds are rejected or fall back.
- Jank names are mangled for Lean by replacing punctuation with `_`.
- Multi-arity functions get `<name>__<arity>` definitions; calls choose by argument
  count. Mutually recursive groups are emitted in a Lean `mutual` block.
- The source fallback now handles multi-arity definitions too; the analyzer-IR
  path additionally handles mutual recursion.
- Machine-width schemas are detached (`defschema`), never inline: `i8`..`u64`
  wrapping is tested in `test/int_width_run.jank`.
- Print, filesystem, `try`/`throw`, local atom, top-level atom, and allocation
  boundaries are modeled with `prove-with-effects!`; other effects are still
  rejected.
- A top-level `(def name (atom init))` is modeled as a `JankState` record.
  Stateful functions take the record explicitly and return `value × JankState`;
  calls thread the state through callees. Pure wrappers expose the original
  names for theorem statements, and theorem expressions thread multiple
  stateful calls in evaluation order. `swap!`, `reset!`, and `deref` are
  supported. Nested calls in arguments, `if`/`case` branches, `let` bindings,
  and recursive stateful calls all thread the state explicitly. Stateful
  `try`/`catch` combines the state record with the tagged `Except` translation;
  errors carry the current state, so catch/finally continue from mutations made
  before the throw. Stateful loops thread the state through their recursive
  loop function; a throwing loop body carries the same state into catch.
- `try`/`catch`/`finally` use an `Except` translation with explicit
  `JankError.str`/`JankError.num` tags. Non-tail throws, call-argument throws,
  throwing catch bodies, and throwing `finally` blocks unwind to an enclosing
  `try`. Multiple catches are tried in order; `:default`/`object_ref` match any
  tag, `persistent_string` matches strings, and `integer` matches integers.
  `case` branches, counter and measure loop bodies, and C++ member-access paths also
  unwind through the same `Except` translation. A catch-all over mixed payloads
  binds the tagged `JankError`; comparisons tag literals and use decidable
  equality on the tags; `error-is-string`, `error-string`, and `error-int`
  provide direct payload dispatch. Loop initializers are evaluated through `Except`, and
  loop bodies may contain non-canonical statement sequences as long as a tail
  `recur` remains. Ascending and descending counter loops are recognized
  directly; any other loop condition is accepted when a loop parameter is
  decremented by `recur`, which provides the structural termination measure and
  starts at that parameter's initial value. When no parameter decreases
  automatically, `with-measure` attaches an explicit Nat measure; the checker
  accepts affine measures whose integer difference is at most `-1` on every
  `recur`, seeds the iteration bound with the initial measure, and rejects
  non-decreasing measures. Non-affine measures use `with-measure-proof`, which
  takes a proof registered with `defmeasure`; the translator collects every
  `recur` path through `if`/`do`/`let` and `case` branches and emits one Lean
  decrease obligation per path, all of which the jank proof must discharge. A
  `recur` inside a construct without a generated path condition is rejected
  rather than skipped. The measure is an explicit
  modeling boundary: its initial value must be non-negative and bound the
  iteration count; past it, the loop's result is unknown. Loop bounds are evaluated before the loop
  starts through the applicable `Except` or state/`Except` pipeline; a throwing
  bound unwinds without starting the loop. An unmatched catch or an escaping
  top-level throw is rejected unless `:uncaught` is allowed; with `:uncaught`, it
  remains `.error ...`, and the `exception-*` helpers expose its tag and payload
  in the theorem statement. `prove-except!` is the explicit alias for this
  result-preserving mode. Loops without an automatic or explicit measure/proof
  or `with-fuel` get 64 steps, past which their result is unknown. Recur collection
  covers `do`, `if`, `let` aliases,
  `case`, and nested loops (whose `recur`s belong to the inner loop). Jank
  itself rejects `recur` through `try` and non-tail `recur` positions, so no
  other valid tail-recur shape remains.
- `cpp_raw` requires a registered `defcpp-raw` model; unmodeled occurrences are
  rejected rather than approximated.
- Recursive termination uses a `dec`/`mod`/`quot`/`- 1` decreasing-argument heuristic.
- Untyped arithmetic uses `Int32`; a detached jankifier schema selects another
  machine type or `:nat` for the mathematical model. Effects are classified;
  print-only boundaries can be modeled, others are rejected.
- A file is captured before evaluation, so it can define and prove in one pass. Redefining
  the same name several times *within one file* and proving between the definitions is not
  distinguished; the REPL capture path distinguishes each redefinition.
- The Lean host now retains a persistent session environment per `(imports, worker)`;
  declarations from successful checks can be reused by full name.
- Unsupported jank constructs return `{:status :error ...}` instead of being modeled.
