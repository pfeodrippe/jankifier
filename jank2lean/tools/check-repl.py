#!/usr/bin/env python3
"""Start `lein repl` in a project's folder, as an editor does, and see that code and
proofs written there work: definitions, proofs, a changed file loaded again.
"""
import os
import signal
import subprocess
import sys
import threading
import time

EVAL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "nrepl-eval.py")
PORT_FILE = ".nrepl-port"
# A namespace on the module path of `lein repl`, for as long as this runs.
FILE = "test/check_repl_tmp.jank"
NS = "check-repl-tmp"
SOURCE = """(ns check-repl-tmp (:require [jank2lean :as l]))
(defn from-file [n] (+ n {k}))
(l/defschema from-file [[n :nat]] :nat)
(l/defthm from-file-adds [[n :nat]] (= (from-file n) (+ n {k})))
"""


def evaluate(port, code):
    out = subprocess.run([sys.executable, "-I", EVAL, "--port", port, "--timeout", "90", code],
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    lines = out.stdout.strip().splitlines()
    return lines[-1] if lines else ""


def write(k):
    os.makedirs(os.path.dirname(FILE), exist_ok=True)
    with open(FILE, "w") as f:
        f.write(SOURCE.format(k=k))


def main():
    if os.path.exists(PORT_FILE):
        sys.exit(f"{PORT_FILE} exists: is a REPL running here?")
    if os.path.exists(FILE):
        sys.exit(f"{FILE} exists")
    status = "(:status (l/check! {}))".format
    failed = 0
    write(1)
    repl = subprocess.Popen(["lein", "repl"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, start_new_session=True)
    try:
        started = time.time()
        while not os.path.exists(PORT_FILE):
            if repl.poll() is not None or time.time() - started > 300:
                sys.exit("lein repl didn't start:\n" + repl.communicate(timeout=5)[0].decode())
            time.sleep(0.2)
        with open(PORT_FILE) as f:
            port = f.read().strip()
        print(f"repl: ready after {time.time() - started:.0f} s")

        def step(name, expected, *forms):
            nonlocal failed
            got = [evaluate(port, form) for form in forms][-1]
            ok = got == expected
            failed += not ok
            print(f"{'ok  ' if ok else 'FAIL'} {name}" + ("" if ok else f": {got}, not {expected}"))

        step("a theorem about a new function", ":ok",
             "(require '[jank2lean :as l])",
             "(defn twice [n] (+ n n))",
             "(l/defschema twice [[n :nat]] :nat)",
             "(l/defthm twice-doubles [[n :nat]] (= (twice n) (* 2 n)) {:proof [(l/unfold twice) l/omega]})",
             status("twice-doubles"))
        step("a false theorem", ":error",
             "(l/defthm twice-is-same [[n :nat]] (= (twice n) n) {:proof [(l/unfold twice) l/omega]})",
             status("twice-is-same"))
        step("why it's false", "true",
             "(some? (re-find #\"omega could not prove the goal\" (l/format-diagnostics twice-is-same)))")
        step("a namespace's theorems as data", "[[:ok nil] [:error :ok]]",
             "(mapv (juxt :status :expect) (l/check-ns!))")
        # Each of these is false: whatever else runs, it must fail at its own goal.
        searching = threading.Thread(target=lambda: [
            evaluate(port, f"(l/search! (l/forall [n :nat] (= (twice n) (+ n {i}))) {{'n [0 1 2]}})")
            for i in range(1, 16)])
        searching.start()
        reasons = {evaluate(port, f"(:reason (l/prove! (l/forall [n :nat] (= (+ (twice n) {i}) n))"
                                  " (l/tactics (l/intro n) (l/unfold twice) (l/omega))))")
                   for i in range(1, 16)}
        searching.join()
        step("checks while another client searches", "[]" if reasons == {":proof-failed"} else str(reasons), "[]")
        step("everything in one do", ":ok",
             "(do (defn thrice [n] (+ n n n)) (l/defschema thrice [[n :nat]] :nat)"
             " (l/defthm thrice-is-3x [[n :nat]] (= (thrice n) (* 3 n)) {:proof [(l/unfold thrice) l/omega]})"
             " (:status (l/check! thrice-is-3x)))")
        step("a theorem in a file", ":ok",
             f"(require '{NS})", status(f"{NS}/from-file-adds"))
        time.sleep(1)
        write(2)
        step("the file changed and loaded again", ":ok",
             f"(require '{NS} :reload)", status(f"{NS}/from-file-adds"))
        step("its function as it is now", "5", f"({NS}/from-file 3)")
    finally:
        os.killpg(repl.pid, signal.SIGKILL)
        os.remove(FILE)
        if os.path.exists(PORT_FILE):
            os.remove(PORT_FILE)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
