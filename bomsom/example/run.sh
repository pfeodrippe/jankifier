#!/usr/bin/env bash
# The example's REPL with its window: `./run.sh`, then connect an editor (CIDER's connect, to
# the port in .nrepl-port) and evaluate tutorial.jank. `./run.sh --hidden --record <video.mp4>`
# draws without showing the window. The first start compiles Dear ImGui's packages and
# SuperCollider: as C++17, by the Command Line Tools, and outside jank-build's sandbox
# (ImGui's build asks Homebrew where GLFW is).
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}
export CXXFLAGS=${CXXFLAGS:--std=c++17}
rm -f .nrepl-port
# With the :local profile: the repository's own bomsom, cards and jankifier sources, not the
# published ones (BOMSOM_PUBLISHED=1 for those).
profile=(with-profile +local)
if [ -n "${BOMSOM_PUBLISHED:-}" ]; then profile=(); fi
# jank's JIT crashes now and then while it loads the modules (in clang's REPL, about one start in
# ten): a start that died of a signal before the window said its modules were loaded
# (CARDS_LOADED_FILE) starts again, three times at most. Closing the window, or a crash later,
# ends here.
export CARDS_LOADED_FILE
CARDS_LOADED_FILE=$(mktemp -t bomsom-example-loaded)
trap 'rm -f "$CARDS_LOADED_FILE"' EXIT
for attempt in 1 2 3; do
  rm -f "$CARDS_LOADED_FILE"
  status=0
  lein ${profile[@]+"${profile[@]}"} run --disable-sandbox -- "$@" || status=$?
  if [ $status -lt 128 ] || [ -e "$CARDS_LOADED_FILE" ]; then exit $status; fi
  echo "run.sh: the window died ($status) while loading its modules: starting it again" >&2
done
exit $status
