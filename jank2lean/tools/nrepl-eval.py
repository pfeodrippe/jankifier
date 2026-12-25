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


def send_op(sock, req):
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
                if "status" in m and "done" in m["status"]:
                    return msgs
            except (ValueError, IndexError):
                break
    return msgs


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=None)
    ap.add_argument("--ns", default=None)
    ap.add_argument("--file", default=None, help="Load & eval a .jank file on the live nREPL")
    ap.add_argument("--timeout", type=float, default=180.0)
    ap.add_argument("--wait", type=float, default=30.0, help="Seconds to wait for server port")
    ap.add_argument("code", nargs="?", default=None)
    args = ap.parse_args()

    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    port = args.port
    if port is None:
        with open(os.path.join(root, ".nrepl-port")) as f:
            port = int(f.read().strip())

    code = args.code
    if args.file:
        with open(args.file) as f:
            code = f.read()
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
    msgs = send_op(s, req)
    s.close()

    had_err = False
    for m in msgs:
        if "out" in m:
            sys.stdout.write(m["out"])
        if "err" in m:
            sys.stderr.write(m["err"])
            had_err = True
        if "value" in m:
            print(m["value"])
        if "status" in m and "eval-error" in m["status"]:
            had_err = True
    sys.exit(1 if had_err else 0)


if __name__ == "__main__":
    main()
