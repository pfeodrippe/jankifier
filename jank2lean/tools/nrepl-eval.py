#!/usr/bin/env python3
"""Minimal CLI client to evaluate jank forms on a running `lein repl`."""
import argparse
import os
import socket
import sys
import time


def bencode(obj):
    if isinstance(obj, int):
        return f"i{obj}e".encode()
    if isinstance(obj, str):
        b = obj.encode()
        return f"{len(b)}:".encode() + b
    if isinstance(obj, dict):
        out = b"d"
        for k in sorted(obj):
            out += bencode(k) + bencode(obj[k])
        return out + b"e"
    raise TypeError(type(obj))


def bdecode_one(buf, i=0):
    c = buf[i:i + 1]
    if c == b"i":
        j = buf.index(b"e", i + 1)
        return int(buf[i + 1:j]), j + 1
    if c == b"l":
        i += 1
        res = []
        while buf[i:i + 1] != b"e":
            v, i = bdecode_one(buf, i)
            res.append(v)
        return res, i + 1
    if c == b"d":
        i += 1
        res = {}
        while buf[i:i + 1] != b"e":
            k, i = bdecode_one(buf, i)
            v, i = bdecode_one(buf, i)
            res[k] = v
        return res, i + 1
    j = buf.index(b":", i)
    n = int(buf[i:j])
    return buf[j + 1:j + 1 + n].decode("utf-8", "replace"), j + 1 + n


def send_op(sock, req, stream=False):
    sock.sendall(bencode(req))
    buf = b""
    msgs = []
    while True:
        chunk = sock.recv(65536)
        if not chunk:
            break
        buf += chunk
        while buf:
            try:
                m, idx = bdecode_one(buf, 0)
                buf = buf[idx:]
                msgs.append(m)
                if stream:
                    if "out" in m:
                        sys.stdout.write(m["out"])
                        sys.stdout.flush()
                    if "err" in m:
                        sys.stderr.write(m["err"])
                        sys.stderr.flush()
                if "status" in m and "done" in m["status"]:
                    return msgs
            except (ValueError, IndexError):
                break
    return msgs


def build_check_code(reloads, checks, tests, diag_limit=800):
    lines = ["(require '[jank2lean :as __l])"]
    seen_reload = set()
    for ns in reloads:
        if ns not in seen_reload:
            lines.append(f"(require '{ns} :reload)")
            seen_reload.add(ns)
    req_nss = []
    for target in checks:
        ns = target.split("/", 1)[0]
        if ns not in seen_reload and ns not in req_nss:
            lines.append(f"(require '{ns})")
            req_nss.append(ns)
    for ns in tests:
        if ns not in seen_reload and ns not in req_nss:
            lines.append(f"(require '{ns})")
            req_nss.append(ns)
    if checks:
        lines.append(
            "(let [__bad (atom 0)"
            " __show (fn [r]"
            " (let [ok? (if (or (contains? r :expect) (contains? r :expected)) (__l/expected? r) (or (= :ok (:status r)) (= :caught (:status r)) (= :none-found (:status r))))]"
            " (println (:name r) (:status r) (if ok? \"as expected\" (str \"expected \" (or (:expected r) (:expect r) :ok) \" reason \" (:reason r))))"
            " (when-not ok?"
            " (swap! __bad inc)"
            " (doseq [d (:diagnostics r)]"
            " (let [m (str (:message d))]"
            f" (println \"  LINE\" (:jank-line d) (:jank-step d))"
            f" (println \"  MSG\" (subs m 0 (min {diag_limit} (count m)))))))))"
            "]"
        )
        for target in checks:
            if "/" in target:
                lines.append(f"  (__show (__l/check! {target}))")
            else:
                lines.append(f"  (doseq [__r (__l/check-ns! '{target})] (__show __r))")
        lines.append("  (when (pos? (deref __bad)) (throw (ex-info (str (deref __bad) \" unexpected proof result(s)\") {:failed (deref __bad)}))))")
    if tests:
        lines.append("(require '[clojure.test :as __t])")
        for ns in tests:
            lines.append(
                f"(let [__s (binding [*ns* (the-ns '{ns})] (__t/run-tests '{ns}))]"
                f" (println \"[test]\" '{ns} (pr-str __s))"
                f" (when-not (and (pos? (or (:test __s) 0)) (__t/successful? __s))"
                f" (throw (ex-info (str \"test failed in {ns}\") __s))))"
            )
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=None)
    ap.add_argument("--ns", default=None)
    ap.add_argument("--file", default=None, help="Load & eval a .jank file on the live nREPL")
    ap.add_argument("--reload", nargs="+", default=[], help="Namespaces to `(require 'ns :reload)` first")
    ap.add_argument("--check", nargs="+", default=[], help="Theorems (`ns/thm`) or namespaces (`ns`) to check")
    ap.add_argument("--test", nargs="+", default=[], help="Namespaces to run with `clojure.test/run-tests`")
    ap.add_argument("--diag-limit", type=int, default=800, help="Max chars per diagnostic message")
    ap.add_argument("--timeout", type=float, default=180.0)
    ap.add_argument("--wait", type=float, default=30.0, help="Seconds to wait for server port")
    ap.add_argument("code", nargs="?", default=None)
    args = ap.parse_args()

    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    port = args.port
    if port is None:
        port_file = ".nrepl-port" if os.path.exists(".nrepl-port") else os.path.join(root, ".nrepl-port")
        with open(port_file) as f:
            port = int(f.read().strip())

    code = args.code
    if args.file:
        with open(args.file) as f:
            code = f.read()
    elif args.reload or args.check or args.test:
        extra = f"\n{code}" if code else ""
        code = build_check_code(args.reload, args.check, args.test, args.diag_limit) + extra
    if code is None:
        code = sys.stdin.read()

    deadline = time.time() + args.wait
    s = None
    while True:
        try:
            s = socket.create_connection(("127.0.0.1", port), timeout=10)
            break
        except OSError:
            if time.time() >= deadline:
                raise
            time.sleep(0.5)
    s.settimeout(args.timeout)
    clone_msgs = send_op(s, {"op": "clone", "id": "0"})
    sess = next(m["new-session"] for m in clone_msgs if "new-session" in m)
    # Without a file, as editors send one, jank refuses a syntax quote that has ~@.
    req = {"op": "eval", "code": code, "id": "1", "session": sess,
           "file": os.path.abspath(args.file) if args.file else "command-line"}
    if args.ns:
        req["ns"] = args.ns
    msgs = send_op(s, req, stream=True)
    s.close()

    had_err = False
    for m in msgs:
        if "err" in m:
            err_lines = [l for l in m["err"].splitlines()
                         if l.strip() and not l.startswith("GC Warning:") and not l.startswith("\tMay lead to memory leak")]
            if err_lines:
                had_err = True
        if "value" in m:
            print(m["value"])
        if "status" in m and "eval-error" in m["status"]:
            had_err = True
    sys.exit(1 if had_err else 0)


if __name__ == "__main__":
    main()
