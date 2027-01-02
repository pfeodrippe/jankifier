## Lean

- [x] are we able to generate not only .cljn files, but in-process cljn real programs ?
- [x] test myself
- [ ] continue to more complex real jank programs
  - [x] raft
  - [x] small DB
  - [x] use determinismo lean sdk
  - [ ] check things myself
    - [x] create separate jank project with tutorial equivalent of all the examples at https://github.com/lean-forward/logical_verification_2025/blob/main/hitchhikers_guide_2025_desktop.pdf (referring the pages and such)
    - [x] run with determinismo
    - [x] specular for clojure
      - [x] run
      - [x] for non-deterministic stuff, we may use determinismo to repro it with fidelity ?
    - [x] specular
      - [x] elle
      - [x] flecs
      - [x] https://github.com/tonsky/datascript
      - [x] https://github.com/weavejester/hiccup
      - [x] https://github.com/clj-commons/aleph
    - [x] finish current optimizations
      - [x] current refactor
      - [x] simulation
      - [x] specular run
      - [x] determinismo run (6h)
        - [x] raft
        - [x] db
      - [x] determinismo workload to target the critical bugs, unless not needed
        - [x] `etcd-io/raft` & `etcd-io/etcd`
        - [x] `hashicorp/raft` & `hashicorp/raft-wal`
      - [x] have we learnt something about raft that other implementations should also take into account and they usually don't ? let's check real used projects with raft implementations to compare to see if they had the same issue (or if they don't respect some theorem we implemented for our own and if there is a good reason for that)
    - [x] what about proved performance ?
      - [x] do we need lower level modelling (e.g. assembly) ?
    - [x] higher level models with proved refinements
      - [x] consistency model
      - [x] if we add a bug to the code, will then the refinement break and we can trust it and we can even have mutation testing for it?
    - [ ] check it myself
      - [-] <<<<<< IMPORTANT >>>>>>: etcd issue
      - [ ] simple ones
        - [x] setup a project
        - [ ] proving real code with lean2jank using harness viz + proof viz
          - [-] can we have a mechanical translator to zig ?
          - [ ] check code formatting
          - [ ] when `(l/dev-mode! true)` (with an optional `opts`), it can build the proofs in the proofs folder (or whatever path the user pass in opts) while you work on it from the REPL and a model (integrated using what we have already) will create the proofs for it as needed (trying to guess the types and such from the code being written by the user)
          - [ ] it can show you step by step, including a copy button (?) (also option to modify the file directly (?))
          - [ ] it can derive the types as you code (inside proofs)
          - [ ] we can have a local model (very small one) trained on gemini and deepseek proof processes ?
      - [ ] can we have the app fully translated to assembly then so we can have perf guarantees ?
      - [ ] raft
      - [ ] db
      - [ ] video
        - use viz
        - [ ] show simple ones
          - [ ] add3, whatever with nested for numbers
          - [ ] cpp one (also show overflowing catching)
          - [ ] functional programming example (map, reduce, whatever example)
          - [ ] using atom
            - [ ] simple
            - [ ] maybe bank transfer using spit/slurp
          - [ ] faults
            - [ ] some code that looks fine but that when has some network tricky fault, will just not work and the proof would catch it naturally
            - [ ] file system
            - [ ] other
            - [ ] combination
        - [ ] db
      - [ ] article
        - [ ] open issue(s)
        - [ ] theorem-guided bugs hunting
        - [ ] we implemented a raft one in cljn with an in-process lean (as a dyn lib), building jank2lean
    - [ ] we ask for it to be proved, but how to guarantee that we are verifying with the right theorems ? how the user can write itself non-negotiable theorems (to be proved or disproved) that are writable in a manner that really shows that what's being tested is what's being tested, e.g. something like "the system under these and that conditions, assuming whatever, respects snapshot isolated consistency for YYYY", and are not only vacuous or misleading ? in the same vein, how can we mechanically enforce that refinements are really proved and the human are not being vacuous/misleading?
      - kind of PDD (Proof-driven design) ?
      - [ ] proved refinement
        - [ ] we write a high level theorem
        - [ ] machine proofs it and write proved refinements until the code and all the chain proved
      - [ ] args documentation for lemmas (e.g. when I see run-dyn-cluster-inv in nrepl, I see it as a var, no args at all), just like we have for defn
      - [x] check some other syntax for l/induction and similar that (that are similar to a case/cond)
      - [ ] learn schemas from unit tests or whatever other sources (malli-like schemas)
      - [ ] from top -> bottom
        - well, not possible I guess as this would be basically magic... or some kind of programming, but in a higher level, not sure, will have to think more about it
        - how can we prove invariants on it without code modification ? e.g. prove immutability for maps or snapshot isolation for atom ?
        - [ ] start from the client perspective (but more of a graybox than a blackbox)
        - [ ] maybe an agent that can just write desired theorems about the system (?)
    - [ ] check the raft ones
    - [ ] software engineering lib (maybe there is something like that already ?)
    - [ ] should we have determinismo, but being able to run here locally in mac ?
  - [ ] we already have theorems and mutations, so can we create a proof system that would be much faster for what we have here or better to use lean?
- [ ] improve errors
- [ ] ability to see generated theorem/model
- [ ] watch mode
  - [ ] show goals in the REPL (structured data etc)
- [ ] prover
  - [ ] theorems writer
    - [ ] writer
    - [ ] reviewer
  - [ ] proofs writer
  - [ ] code writer
- [ ] datomic-like db (?)
- [ ] proofs for cljn
  - [ ] ->ir
  - [ ] ->llvm
  - [ ] clang repl (?) (too many bugs though here?)
- [ ] clojure-proof-suite (like clojure-test-suite, but for proofs)

## Game

- [ ] supercollider
- [ ] wasm (vulkan or webgl ?)

## Jank issues

https://github.com/pfeodrippe/jankifier/blob/main/specs/repros.md

- [ ] speculer for cljn
- [ ] LU34: array-map with more than 8 pairs keeps only the first 8 keys
  - [ ] compile jank locally
  - [ ] repro
  - [ ] fix

- [ ] cljn in cljn

## General

- [x] macros
- [x] play mario
- [x] clj-kondo
- [x] supercollider
  - [x] sys
  - [x] cpp play
  - [x] viz
  - [x] autocompletion and stuff
    - [x] autocompletion
    - [x] pretty print
    - [x] goto
  - [x] jank api (overtone-like? guess lower-level)
    - [x] builtin stuff, where is it coming from ?
    - [x] viz
    - [x] ugens (plugins)
    - [x] defsynth
    - [x] effects
- [x] test with * instead of cpp/*
  - [x] check source code
- [ ] macro to convert number to float/int
- [ ] run tests from the repl
- [ ] wasm

## Jank improvements

- [ ] plain defmethod currently fails outside clojure.core, it calls the private defmethod*
  - this happens only when there isn't a associated file path
- [ ] nrepl (at least from the cider PoV)
  - [ ] startup hook so people can add their own plugins/middleware
  - [ ] no autocompletion
  - [ ] no test run
- [ ] outside the REPL (e.g. running tests), printing an exception or calling Throwable->map on one segfaults
- [ ] ex-message on a non-exception throws in jank, Clojure returns nil
- [ ] jank in jank
- [ ] lean clang-repl
- [ ] jank loading the jvm (as it's in cpp)
  - [ ] analyze which java imports a lib use so that then it can be gathered from graalvm (?)
