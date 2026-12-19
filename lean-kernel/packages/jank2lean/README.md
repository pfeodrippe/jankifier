# jank2lean

In-process Lean 4 formal verification, counterexample search (`l/search!`), reusable jank-model proof stdlib (`jank2lean.stdlib`), and composable fault/Elle environments (`jank2lean.env`) for jank.

## Coordinates (Clojars)

```clojure
;; deps.edn (dev / verify alias only — zero runtime overhead in production)
{:aliases
 {:verify {:extra-deps {io.github.jankifier/jank2lean {:mvn/version "0.1.0"}}}}}
```

## Quickstart: Verify Your Own jank Service in 5 Minutes

1. Write normal idiomatic jank (e.g., a stateful ledger or KV handler).
2. Add `defstruct-model` + `defschema` in a separate `*_proof.jank` namespace.
3. Plug your invariants into `jank2lean.env` (`ideal`, `lossy-network`, `crash-stop`, `adversarial`, + Elle) and `jank2lean.stdlib`:

```clojure
(ns my-service.proof
  (:require [jank2lean :as l]
            [jank2lean.stdlib :as std]
            [jank2lean.env :as env]))

(defn apply-deposit [accounts acct amt]
  (assoc accounts acct (+ (get accounts acct 0) amt)))
(l/defschema my-service.proof/apply-deposit
  [[accounts [:map :nat :nat]] [acct :nat] [amt :nat]] [:map :nat :nat])

(l/defclaim deposit-increases-balance []
  (l/forall [m [:map :nat :nat] a :nat amt :nat other :nat]
    (and (= (get (apply-deposit m a amt) a 0) (+ (get m a 0) amt))
         (l/=> (not= other a)
               (= (get (apply-deposit m a amt) other 0) (get m other 0))))))

(l/defthm deposit-safe
  "Depositing increases the target account and leaves every other account untouched."
  (deposit-increases-balance)
  {:proof
   [(l/intro m a amt other)
    (l/unfold apply-deposit)
    (l/refine [(std/nat-map-get-assoc-same m a (+ (get m a 0) amt) 0) ?_])
    (l/intro hneq)
    (l/exact (std/nat-map-get-assoc-other m a (+ (get m a 0) amt) other 0 hneq))]})

(println "deposit-safe:" (:status (l/check! deposit-safe)))
```

4. Bind any Lean 4 `Init`, `Std`, or `Mathlib` theorem directly without duplicating it:

```clojure
(l/deflean card-le "Finset.card_le_card" :imports ["Mathlib.Data.Finset.Card"])
```

## Building the Clojars Artifact

```bash
./build-package.sh
# Produces target/jank2lean-0.1.0.jar with embedded pom.xml
```
