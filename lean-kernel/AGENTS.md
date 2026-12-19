# Working on `lean-kernel`

Read and follow [CONVENTIONS.md](CONVENTIONS.md) before making any changes to `jank2lean`, `raft`, or proof suites.

Quick commands:
- Single suite: `./tools/prove.sh <dep1.jank> ... <suite_run.jank>`
- Full parallel suite: `./tools/prove-all.sh --jobs 6`
- Multi-process Raft crash test: `./tools/raft-multiprocess-chaos.sh`
- Clojars JARs: `./packages/jank2lean/build-package.sh && ./packages/raft/build-package.sh`
