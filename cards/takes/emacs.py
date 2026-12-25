"""Drives your own Emacs (terminal mode, your init.el) in a pseudo-terminal like a person:
keystrokes at human pace, and records everything Emacs draws, with its times, as an asciicast
(v2) for rendering to video. pyte keeps a model of the screen so the script can wait for text."""
import fcntl, json, os, pty, random, re, select, shutil, struct, termios, threading, time

import pyte

# EMACS: which one. Else the one on the path, else the Mac's application.
EMACS = os.environ.get("EMACS") or shutil.which("emacs") or "/Applications/Emacs.app/Contents/MacOS/Emacs"


class Session:
    def __init__(self, cast_path, columns=160, rows=45, argv=None):
        self.columns, self.rows = columns, rows
        self.screen = pyte.Screen(columns, rows)
        self.stream = pyte.ByteStream(self.screen)
        self.events = []
        self.start = time.monotonic()
        self.lock = threading.Lock()
        pid, fd = pty.fork()
        if pid == 0:
            env = dict(os.environ, TERM="xterm-256color", COLORTERM="truecolor", LANG="en_US.UTF-8")
            os.execve(EMACS, [EMACS, "-nw"] + (argv or []), env)
        self.pid, self.fd = pid, fd
        fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, columns, 0, 0))
        self.cast_path = cast_path
        self.reader = threading.Thread(target=self._read, daemon=True)
        self.reader.start()

    def _read(self):
        while True:
            try:
                ready, _, _ = select.select([self.fd], [], [], 0.2)
                if not ready:
                    continue
                data = os.read(self.fd, 65536)
            except OSError:
                return
            if not data:
                return
            with self.lock:
                self.events.append([round(time.monotonic() - self.start, 4), data.decode("utf-8", "replace")])
                self.stream.feed(data)

    def text(self):
        with self.lock:
            return "\n".join(self.screen.display)

    def wait_for(self, pattern, timeout=60):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if re.search(pattern, self.text()):
                return True
            time.sleep(0.1)
        return False

    def send(self, data):
        os.write(self.fd, data.encode() if isinstance(data, str) else data)

    def key(self, data, pause=(0.25, 0.5)):
        self.send(data)
        time.sleep(random.uniform(*pause))

    def pause(self, seconds):
        time.sleep(seconds)

    def save(self):
        with self.lock:
            with open(self.cast_path, "w") as out:
                out.write(json.dumps({"version": 2, "width": self.columns, "height": self.rows,
                                      "env": {"TERM": "xterm-256color"}}) + "\n")
                for t, data in self.events:
                    out.write(json.dumps([t, "o", data]) + "\n")

    def quit(self):
        try:
            os.kill(self.pid, 9)
        except OSError:
            pass

