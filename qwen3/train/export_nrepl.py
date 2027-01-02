#!/usr/bin/env python3
"""Export all @check namespaces from a project's tools/manifest.txt via a running jank2lean nREPL,
one namespace per RPC so huge suites never time out."""
import argparse
import os
import subprocess
import sys


def export_ns(port: int, ns_name: str, out_dir: str, timeout: int = 90):
    code = f"""
(require '[jank2lean :as l])
(require '[jank2lean.runtime :as rt])
(require '[clojure.string :as string])
(let [ns-sym '{ns_name}
      cnt (atom 0)
      skip (atom 0)]
  (try
    (require ns-sym)
    (let [the-ns (find-ns ns-sym)
          interns (when the-ns (ns-publics the-ns))]
      (doseq [[sym v] interns]
        (let [m (meta v)
              val @v
              is-thm (or (:jank2lean/theorem-fn m)
                         (:jank2lean/theorem m)
                         (and (map? val) (or (:statement val) (:proof val))))]
          (when is-thm
            (try
              (let [info (if (map? val) val (l/theorem! val))
                    expect (:expect info)]
                (when (and (not (#{{:error :missed :counterexample}} expect))
                           (not (:mutant info)))
                  (let [lean-src (rt/lean-of val)]
                    (when (and (string? lean-src) (string/includes? lean-src "theorem jank_proved"))
                      (let [safe-name (string/replace (str ns-sym "__" sym) #"[^A-Za-z0-9_.-]" "_")
                            out-path (str "{out_dir}/" safe-name ".lean")]
                        (spit out-path lean-src)
                        (swap! cnt inc))))))
              (catch cpp/jank.runtime.object_ref _ (swap! skip inc))
              (catch cpp/jank.error_ref _ (swap! skip inc)))))))
    (println "EXPORTED" ns-sym @cnt "skipped" @skip)
    (catch cpp/jank.runtime.object_ref _ (println "SKIP_NS" ns-sym))
    (catch cpp/jank.error_ref _ (println "SKIP_NS_ERR" ns-sym))))
"""
    try:
        r = subprocess.run(
            ["python3", "/Users/pfeodrippe/dev/jankifier/jank2lean/tools/nrepl-eval.py", "--port", str(port)],
            input=code,
            capture_output=True,
            text=True,
            timeout=timeout,
        )
        line = [l for l in r.stdout.splitlines() if l.startswith(("EXPORTED", "SKIP_NS"))]
        return line[-1] if line else (r.stdout.strip().splitlines()[-1] if r.stdout.strip() else f"RC={r.returncode}")
    except subprocess.TimeoutExpired:
        return f"TIMEOUT {ns_name}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, required=True)
    ap.add_argument("--manifest", required=True)
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--skip-existing", action="store_true")
    ap.add_argument("--timeout", type=int, default=60)
    args = ap.parse_args()

    os.makedirs(args.out_dir, exist_ok=True)
    existing_nss = set()
    if args.skip_existing:
        for fn in os.listdir(args.out_dir):
            if "__" in fn:
                existing_nss.add(fn.split("__", 1)[0])

    nss = []
    seen = set()
    for line in open(args.manifest):
        s = line.strip()
        if s.startswith("@check "):
            ns = s.split()[1]
            if ns not in seen:
                seen.add(ns)
                nss.append(ns)

    print(f"Exporting {len(nss)} @check namespaces from {args.manifest} -> {args.out_dir} (port {args.port})", flush=True)
    for i, ns in enumerate(nss, 1):
        if ns in existing_nss:
            continue
        res = export_ns(args.port, ns, args.out_dir, timeout=args.timeout)
        print(f"  [{i:2d}/{len(nss)}] {res}", flush=True)


if __name__ == "__main__":
    main()
