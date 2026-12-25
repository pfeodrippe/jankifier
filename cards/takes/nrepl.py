"""A small nREPL client (bencode over a socket): eval(port, code, ns) -> {"value", "out", "err", "ex"}."""
import socket


def benc(value):
    if isinstance(value, dict): return b"d" + b"".join(benc(k) + benc(v) for k, v in sorted(value.items())) + b"e"
    if isinstance(value, int): return b"i%de" % value
    data = value.encode() if isinstance(value, str) else value
    return b"%d:" % len(data) + data


def bdec(data, at=0):
    c = data[at:at + 1]
    if c == b"i":
        end = data.index(b"e", at); return int(data[at + 1:end]), end + 1
    if c == b"l" or c == b"d":
        items, at = [], at + 1
        while data[at:at + 1] != b"e":
            item, at = bdec(data, at); items.append(item)
        if c == b"l": return items, at + 1
        return dict(zip(items[0::2], items[1::2])), at + 1
    colon = data.index(b":", at); n = int(data[at:colon])
    if colon + 1 + n > len(data): raise ValueError("short")
    return data[colon + 1:colon + 1 + n].decode("utf-8", "replace"), colon + 1 + n


def eval(port, code, ns="user", timeout=600):
    answer = {"value": None, "out": "", "err": "", "ex": None}
    with socket.create_connection(("127.0.0.1", port), timeout=timeout) as s:
        s.sendall(benc({"op": "eval", "code": code, "id": "1", "ns": ns}))
        buffer = b""
        while True:
            chunk = s.recv(65536)
            if not chunk: return answer
            buffer += chunk
            while buffer:
                try: message, used = bdec(buffer)
                except (ValueError, IndexError): break
                buffer = buffer[used:]
                if "value" in message: answer["value"] = message["value"]
                if "out" in message: answer["out"] += message["out"]
                if "err" in message: answer["err"] += message["err"]
                if "ex" in message: answer["ex"] = message["ex"]
                if "done" in (message.get("status") or []): return answer


def window_port(port_file, timeout=900):
    """The port of the window's own REPL, from its port file. `lein run` first starts a bare
    `jank` (the plugin checking the executable), which serves a REPL of its own and writes the
    port file too; the window's server writes it again when it starts. So: the port whose REPL
    answers for cards.core. (Asked with a call the window makes no card of: a card of the
    script's own would be the first thing in a take.)"""
    import os, time
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            port = int(open(port_file).read().strip())
            if (eval(port, "(cards.core/evaluations)", "user", 10)["value"] or "").isdigit(): return port
        except (OSError, ValueError):
            pass
        time.sleep(1)
    raise SystemExit("the window's REPL did not start")
