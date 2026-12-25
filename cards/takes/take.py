"""A take of a tutorial: Emacs with the tutorial's forms as a file of ready top-level forms
(left), the window that draws each evaluation (right). Each form is evaluated where the cursor
is (C-c C-f) and the next one reached with ]]: nothing typed, no comments on screen.
  take.py NAME        a name of TAKES, below
The video, and all that is made on the way, is written to TAKES_OUT (else out/, here)."""
import json, os, re, shutil, signal, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from emacs import Session
from forms import forms
import nrepl

JANKIFIER = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.abspath(os.path.expanduser(os.environ.get("TAKES_OUT") or os.path.join(HERE, "out")))


class Window:
    """The window, hidden and recording itself, with its nREPL."""

    def __init__(self, name, project, script, env=None, video_dir=None):
        # (A window in a sandbox can't write here: its video goes where it can, `video_dir`.)
        if video_dir: os.makedirs(video_dir, exist_ok=True)
        self.video = os.path.join(video_dir or OUT, name + "-window.mp4")
        self.log_path = os.path.join(OUT, name + "-window.log")
        port_file = os.path.join(project, ".nrepl-port")
        for path in (self.video, port_file):
            if os.path.exists(path): os.remove(path)
        self.log = open(self.log_path, "w")
        self.proc = subprocess.Popen(
            [os.path.join(project, script), "--hidden", "--announce", "--record", self.video], cwd=project,
            stdout=self.log, stderr=subprocess.STDOUT, start_new_session=True,
            env=dict(os.environ, GC_LARGE_ALLOC_WARN_INTERVAL="1000000", **(env or {})))
        deadline = time.monotonic() + 900
        while not ("[cards] capture" in self.said() and os.path.exists(port_file)):
            if self.proc.poll() is not None: raise SystemExit("the window ended:\n" + self.said()[-2000:])
            if time.monotonic() > deadline: raise SystemExit("the window did not start")
            time.sleep(1)
        self.port = nrepl.window_port(port_file)

    def said(self):
        return open(self.log_path, errors="replace").read()

    def eval(self, code, timeout=60):
        return nrepl.eval(self.port, code, "user", timeout)

    def capture_start(self):
        """The first recorded frame's wall-clock time, in seconds."""
        return int(re.search(r"\[cards\] capture (\d+)", self.said()).group(1)) / 1000

    def evaluations(self):
        """How many evaluations the window said it was told of, and how many of them threw."""
        lines = re.findall(r"\[cards\] evaluated \d+( error)?", self.said())
        return len(lines), sum(1 for error in lines if error)

    # The scripted mouse, at a place in the newest card's body.
    def point(self, dx, dy):
        self.eval(f"(let [b (cards.core/newest-box)] (cards.core/pointer! (+ (:x b) {dx}) (+ (:y b) {dy})))")

    def click(self, dx, dy):
        self.eval(f"(let [b (cards.core/newest-box)] (cards.core/click! (+ (:x b) {dx}) (+ (:y b) {dy})))")

    def pointer_off(self):
        self.eval("(cards.core/pointer-off!)")

    def conversation(self):
        """Where the harness's window drew the chosen conversation: {x, width, top, shown, tall,
        rows: [{name, y}], folds: [{entry, y, open}], bar: {y, play, start, next, x1, x2, pace}}."""
        value = self.eval("(harness.cards/layout)")["value"]
        return json.loads(json.loads(value)) if value else {}

    def stop(self):
        if self.proc.poll() is None:
            try: self.eval("(cards.core/stop!)", 10)
            except Exception: pass
            try: self.proc.wait(timeout=60)
            except subprocess.TimeoutExpired: pass
        try: os.killpg(self.proc.pid, signal.SIGTERM)  # lein, the bare jank it started, the window if still there
        except (ProcessLookupError, PermissionError): pass


def files(*views):
    """Before a form: other files in Emacs, one after the other, then the forms again. A view
    is (path under the take's demo directory, the text of the place it starts at, seconds,
    lines scrolled on for a second look or 0, seconds of that look). The file is opened with
    :e and placed by setup.el (its .place file); all of it is sent at once."""
    def before(s, demo):
        folder = os.path.dirname(demo)
        for index, (path, place, seconds, further, more) in enumerate(views):
            open(os.path.join(folder, path + ".place"), "w").write(place)
            s.send(":e " + path + "\r"); s.pause(0.5)
            # The file alone, the whole height (once: with one window Emacs says so).
            if index == 0: s.send("\x18" "1")
            s.pause(seconds)
            if further:
                s.send("\x15" + str(further) + "\x16"); s.pause(more)  # C-u <lines> C-v
            s.send("\x18k\r"); s.pause(1.0)
        modes = [l for l in s.text().split("\n") if re.search(r"^-.{2,6}:[-*%]{2,3}-?\s+F1\s", l)]
        if not modes or os.path.basename(demo) not in modes[0]:
            raise SystemExit("the take stopped: Emacs is not back on the forms:\n" + s.text())
    return before


def hover(*places, seconds=1.3):
    """After a form: the mouse over places of the newest card, then gone."""
    def after(window, pause):
        for dx, dy in places:
            window.point(dx, dy); pause(seconds)
        window.pointer_off()
    return after


def looks(*steps):
    """After a form, in the harness's window: the conversation looked at with the mouse. A step is
    ("open", n, seconds): the nth folded entry in view opened (counted from the end when
    negative); ("close", n, seconds); ("back", turns, seconds): the wheel turned back (up);
    ("on", turns, seconds): the wheel turned on (down); on the timeline, ("seek", share,
    seconds): a click at that share of its line, and ("play"|"start"|"next"|"pace", seconds):
    that button pressed; ("wait", seconds)."""
    def after(window, pause):
        for step in steps:
            where = window.conversation()
            if not where: break
            x, middle = where["x"] + 120, where["top"] + where["shown"] / 2
            if step[0] in ("open", "close"):
                folds = [f for f in where.get("folds", []) if f["open"] == (step[0] == "close")]
                if not folds: continue
                fold = folds[step[1]] if -len(folds) <= step[1] < len(folds) else folds[-1]
                window.eval(f"(cards.core/pointer! {x} {fold['y']})"); pause(0.7)
                window.eval(f"(cards.core/click! {x} {fold['y']})"); pause(step[2])
            elif step[0] in ("back", "on"):
                window.eval(f"(cards.core/pointer! {x + 300} {middle})"); pause(0.4)
                for _ in range(abs(step[1])):
                    window.eval(f"(cards.core/wheel! {3 if step[0] == 'back' else -3})"); pause(0.35)
                pause(step[2])
            elif step[0] in ("seek", "play", "start", "next", "pace"):
                bar = where.get("bar")
                if not bar: continue
                at = bar["x1"] + step[1] * (bar["x2"] - bar["x1"]) if step[0] == "seek" else bar[step[0]]
                window.eval(f"(cards.core/pointer! {at} {bar['y']})"); pause(0.5)
                window.eval(f"(cards.core/click! {at} {bar['y']})"); pause(step[-1])
            else:
                pause(step[1])
        window.pointer_off()
    return after


def presses(*places, seconds=1.2):
    """After a form: the mouse pressed at places of the newest card, one after the other."""
    def after(window, pause):
        for dx, dy in places:
            window.click(dx, dy); pause(seconds)
        window.pointer_off()
    return after


def clicks(dx, dy, times, seconds=0.9):
    def after(window, pause):
        window.point(dx, dy); pause(0.8)
        for _ in range(times):
            window.click(dx, dy); pause(seconds)
        window.pointer_off()
    return after


def marks(*steps, first=3.0, seconds=2.2):
    """After a form, on the proof's card (jank2lean.cards): `first` seconds of the step it opened
    at, then these steps, gone to with their marks in the bar, each looked at for `seconds`."""
    def after(window, pause):
        pause(first)
        for step in steps:
            where = window.eval(f"(jank2lean.cards/mark {step})")["value"] or ""
            x, y = (float(re.search(r":%s ([-\d.]+)" % k, where).group(1)) for k in ("x", "y"))
            window.eval(f"(cards.core/pointer! {x} {y})"); pause(0.5)
            window.eval(f"(cards.core/click! {x} {y})"); pause(seconds)
        window.pointer_off()
    return after


def slides(node, control, shares, seconds=1.4):
    """After a form, in bomsom's window: the mouse pressed along a synth's slider, at each share
    of its width (where the card drew it last: bomsom.cards/slider-at). `node` is the synth's, or
    code that gives it (a synth bomsom.synth started: its atom's metadata)."""
    def after(window, pause):
        nonlocal node
        if isinstance(node, str):
            node = int(window.eval(node)["value"])
        # The card shows a synth once the server's node tree is back (asked four times a second,
        # while the window's frames wait out the REPL's compiling): until then, nothing to press.
        deadline = time.monotonic() + 8
        while True:
            where = window.eval(f'(bomsom.cards/slider-at {node} "{control}")')["value"] or ""
            found = {k: re.search(r":%s ([-\d.]+)" % k, where) for k in ("x", "y", "width")}
            if all(found.values()): break
            if time.monotonic() > deadline: raise SystemExit(f"no slider for {node} {control}: {where!r}")
            pause(0.3)
        x, y, width = (float(found[k].group(1)) for k in ("x", "y", "width"))
        for share in shares:
            px, py = x + share * width, y + 10
            window.eval(f"(cards.core/pointer! {px} {py})"); pause(0.5)
            window.eval(f"(cards.core/click! {px} {py})"); pause(seconds)
        window.pointer_off()
    return after


# Forms that change something and show little: a short look.
QUICK = ("(def ", "(defn ", "(c/clear!", "(c/unhandle!", "(c/unpin!", "(c/handle!", "(c/defview!", "(ink/trace! ",
         "(ink/capture! ", "(ink/set-option! ", "(ink/ablate! ", "(doseq ", "(ink/ban-experts! ", "(ink/free! ",
         "(ink/close! ", "(ink/reset! ", "(require ", "(ns ", "(ink/copy! ")

# Per take: where its window is, its tutorial, and what some forms get: (how the form starts,
# {read: seconds it is looked at, after: something done in the window, live: a wait not sped
# up, shown: seconds a long wait is shown in, nth: which of the forms starting so}).
TAKES = {
    "cards": {
        "project": JANKIFIER + "/cards", "script": "cards.sh", "tutorial": JANKIFIER + "/cards/tutorial.jank",
        "forms": [
            # A column 18 points, a row 18, under a line of 20.
            ('{:name "a matrix"', {"read": 1.0, "after": hover((351, 65), (531, 101), (135, 29))}),
            ("[:row {:widths [1 2]}", {"read": 5.0}),
            ("[:col\n [:text \"Painted", {"read": 4.0}),
            ("[:col\n [:text \"ImGui", {"read": 4.5}),
            ("[:draw 30", {"nth": 0, "read": 1.0, "after": clicks(84, 14, 4)}),
            # The slider is 300 points wide: pressed at three quarters, then at a third.
            ("[:draw 30", {"nth": 1, "read": 1.0, "after": presses((228, 10), (104, 10))}),
            ("(cpp/* (cpp/unbox", {"read": 3.5}),
            ("(c/pin! \"progress\"", {"read": 2.5}),
            ("(def worker", {"read": 7.5, "live": True}),
            ("(c/pin! \"cards so far\"", {"read": 2.5}),
            ('{:steps ["build" "convert" "open" "eval"] :at 4}', {"read": 4.0}),
        ],
    },
    # The proof being worked on, on its card (jank2lean/viz), in Raft's project.
    "proofs": {
        "project": JANKIFIER + "/raft", "script": "../jank2lean/tools/cards.sh",
        "tutorial": JANKIFIER + "/jank2lean/viz/tutorial.jank",
        "forms": [
            ("(l/defthm ten-more", {"nth": 0, "read": 3.0}),
            ("(l/check! ten-more", {"nth": 0, "read": 7.0}),
            ("(l/defthm ten-more", {"nth": 1, "read": 2.5}),
            ("(l/check! ten-more", {"nth": 1, "read": 4.0}),
            ("(l/defthm gauss", {"read": 3.5}),
            ("(l/check! gauss)", {"nth": 0, "read": 1.0, "after": marks(2, 3, 4, first=5.0, seconds=3.0)}),
            ("(l/check! gauss)", {"nth": 1, "read": 1.5, "after": marks(2, 3, 4, 5, 6, first=2.5, seconds=2.8)}),
            ("(require '[raft", {"read": 1.5}),
            ("(l/check! votes", {"read": 2.0, "after": marks(10, 45, 100, 150, 169, first=3.5, seconds=3.2)}),
        ],
    },
    "harness": {
        "project": JANKIFIER + "/harness", "script": "harness.sh", "tutorial": JANKIFIER + "/harness/tutorial.jank",
        "forms": [],
    },
    # Five sessions with the harness, the process inside its sandbox with the extras. A session's
    # wait is shown in `shown` seconds; after it the conversation is looked at with the mouse.
    "demo": {
        "project": JANKIFIER + "/harness", "script": "sandbox.sh", "tutorial": JANKIFIER + "/harness/demo.jank",
        "env": {"HARNESS_PROFILES": "extras"},
        "video_dir": "/tmp/jankifier-takes",
        "forms": [
            ("(ns ", {"read": 2.0}),
            ("(def m (ink/open", {"read": 2.0}),
            ("(defn session", {"read": 4.0}),
            ("(def question", {"read": 2.5}),
            ("(h/ask! question", {"read": 2.0}),
            ("(h/answer question)", {"read": 5.0, "shown": 22,
                                     "after": looks(("back", 10, 2.5), ("open", 0, 3.5), ("on", 4, 1.0), ("open", -1, 4.0), ("on", 12, 3.0))}),
            ("(def task", {"read": 2.5}),
            ("(h/ask! task", {"read": 2.0}),
            ("(h/answer task)", {"read": 4.0, "shown": 12, "after": looks(("back", 6, 2.0), ("open", -1, 4.0), ("on", 8, 2.5))}),
            ("(def jank-server", {"read": 2.5}),
            ("(h/ask! jank-server", {"read": 3.0}),
            ("(h/answer jank-server)", {"read": 5.0, "shown": 30,
                                        "after": looks(("back", 14, 2.5), ("on", 5, 1.0), ("open", 1, 5.0), ("on", 5, 1.0), ("open", -1, 4.5), ("on", 14, 3.5))}),
            ("(def python-server", {"read": 2.5}),
            ("(h/ask! python-server", {"read": 3.0}),
            ("(h/answer python-server)", {"read": 5.0, "shown": 30,
                                          "after": looks(("back", 14, 2.5), ("on", 4, 1.0), ("open", 1, 5.5), ("on", 6, 1.0), ("open", -1, 4.5), ("on", 14, 3.5))}),
            ("(def veil-model", {"read": 2.5}),
            ("(h/ask! veil-model", {"read": 4.0}),
            ("(h/answer veil-model)", {"read": 6.0, "shown": 60,
                                       "after": looks(("back", 20, 2.5), ("on", 5, 1.0), ("open", 1, 6.0), ("on", 8, 1.0), ("open", -1, 5.0), ("on", 20, 4.0))}),
            ("(ink/close! m)", {"read": 2.0}),
        ],
    },
    # bomsom: SuperCollider's server in the window's process, its card drawn every frame. The
    # audio goes to BlackHole (nothing on the speakers) and the server records it to a WAV,
    # which compose.py lays under the video.
    "bomsom": {
        "project": JANKIFIER + "/bomsom/example", "script": "run.sh",
        "tutorial": JANKIFIER + "/bomsom/example/src/bomsom_example/tutorial.jank",
        "env": {"BOMSOM_RECORD": OUT + "/bomsom-audio.wav", "BOMSOM_DEVICE": "BlackHole 16ch"},
        "audio": OUT + "/bomsom-audio.wav",
        # The tutorial's jack-in helper, for its reader's Emacs.
        "leave_out": ["'(cider-jack-in-clj"],
        "forms": [
            ("(b/start!)", {"read": 2.0}),
            ("(bc/monitor!)", {"read": 3.0}),
            ("(b/load-sine!)", {"read": 1.5}),
            ('(b/send! "/s_new" "bomsom-sine" 1000', {"read": 4.0}),
            ('(b/send! "/n_set" 1000 "freq" 330)', {"read": 3.5}),
            ('(b/send! "/s_new" "bomsom-sine" 1001', {"read": 3.5}),
            ('(b/send! "/n_set" 1001 "amp" 0.3)', {"read": 1.0, "after": slides(1000, "freq", [0.55, 0.75, 0.62, 0.45])}),
            ('(b/send! "/n_free" 1001)', {"read": 2.5}),
            ("(def sonic-pi", {"read": 1.0}),
            ("(doseq [synth", {"read": 1.5}),
            ("(b/sync!)", {"read": 1.0}),
            ('(b/send! "/n_free" 1000)', {"read": 1.5}),
            ("(doseq [note", {"read": 2.0, "live": True}),
            ('(b/send! "/s_new" "sonic-pi-tb303"', {"read": 2.0, "after": slides(2000, "cutoff", [0.5, 0.8, 0.95, 0.6, 0.35])}),
            ('(b/send! "/n_set" 2000 "note" 43)', {"read": 3.0}),
            ('(b/send! "/s_new" "sonic-pi-prophet"', {"read": 4.5}),
            ('(b/send! "/n_free" 2000 2001)', {"read": 2.5}),
            ("(b/replies!)", {"read": 3.5}),
            # Synths as data (bomsom.synth), played through their atoms, and UGens written in
            # jank (bomsom.ugen): defined again while one plays, its /u_cmd, the plugin API (a
            # plucked string), a /b_gen, a /cmd, and sclang playing them.
            ("(s/defsynth wobble", {"read": 3.5}),
            ("(def w (wobble))", {"read": 3.0}),
            ("(swap! w assoc :rate 8)", {"read": 3.0}),
            ("(swap! w assoc :freq 110", {"read": 3.5}),
            ("(s/defeffect echo", {"read": 3.0}),
            ("(def e (s/fx! w echo))", {"read": 3.5}),
            ("(swap! e assoc :delay 0.12)", {"read": 3.0}),
            ("(s/free! e)", {"read": 2.0}),
            ("(s/free! w)", {"read": 1.5}),
            ("(def g (s/group))", {"read": 1.0}),
            ("(doseq [freq [82.4", {"read": 3.5}),
            ("(s/fx! g echo)", {"read": 3.5}),
            ("(s/free! g)", {"read": 1.5}),
            ("(s/ugen :rlpf)", {"read": 3.5}),
            ("(u/defugen jank-sine", {"read": 3.5}),
            ("(s/defsynth sine", {"read": 2.0}),
            ("(def a (sine))", {"read": 2.5}),
            ("(swap! a assoc :freq 330)", {"read": 2.5}),
            ('(u/command! a jank-sine "bright" 0.8)', {"read": 3.0}),
            ('(u/command! a jank-sine "bright" 0.3)', {"read": 1.0, "after": slides("(:node (meta bomsom-example.tutorial/a))", "freq", [0.45, 0.6, 0.5])}),
            ("(s/free! a)", {"read": 1.5}),
            ("(u/defugen jank-pluck", {"read": 4.5}),
            ("(s/defsynth pluck", {"read": 2.0}),
            ("(doseq [freq", {"read": 3.0, "live": True}),
            ("(u/defbufgen harmonics", {"read": 3.5}),
            ("(u/defugen jank-table", {"read": 3.5}),
            ("(s/defsynth table", {"read": 2.0}),
            ('(b/send! "/b_alloc" 10', {"read": 1.0}),
            ('(u/gen! 10 harmonics 1.0 0.5', {"read": 1.0}),
            ("(def t (table))", {"read": 3.5}),
            ('(u/gen! 10 harmonics 1.0 0.0', {"read": 3.5}),
            ("(s/free! t)", {"read": 1.5}),
            ("(u/defcmd remember", {"read": 2.5}),
            ("(u/cmd! remember", {"read": 1.0}),
            ("(deref heard)", {"read": 2.5}),
            ("(sc/start!)", {"read": 2.0}),
            ('(sc/eval! "JankPluck', {"read": 2.5}),
            ('(sc/eval! "SynthDef', {"read": 1.5}),
            ('(sc/eval! "Pbind', {"read": 5.0}),
            ("(sc/stop!)", {"read": 1.5}),
            ("(b/stop!)", {"read": 2.0}),
        ],
    },
    "inkling": {
        "project": JANKIFIER + "/inkling/viz", "script": "viz.sh", "tutorial": JANKIFIER + "/inkling/tutorial.jank",
        # The sources shown, copied beside the forms (a `..` in an :e path sets off the
        # minibuffer's completion).
        "copies": {"native/cpu.cpp": JANKIFIER + "/inkling/native/cpu.cpp",
                   "native/kernels.metal": JANKIFIER + "/inkling/native/kernels.metal",
                   "viz/cards.jank": JANKIFIER + "/inkling/viz/src/inkling/cards.jank"},
        "forms": [
            ("(def m (ink/open", {"read": 3.5}),
            ("(select-keys (ink/config m)", {"read": 3.5}),
            ("(ink/plan m)", {"read": 6.0}),
            ("(keys (ink/layer m 6))", {"read": 3.2}),
            ("(ink/pieces m (ink/tokenize", {"read": 3.5}),
            ("(def s (ink/session m 4096))", {"read": 3.0}),
            ("(ink/top s 3)", {"read": 4.5}),
            ("(ink/detokenize m (ink/generate! s 12))", {"read": 4.0}),
            ("(ink/eval! chat", {"read": 3.5}),
            ("(def answer", {"read": 2.5}),
            ("(ink/pieces m answer)", {"read": 4.0}),
            ("(take 12 (map :name (ink/traces s)))", {"read": 3.5}),
            # Attention of visit 12: a column a token (48 points), a row a head (18).
            ('(ink/trace s "v12.attn.weights")', {"read": 1.0, "after": hover((168, 29), (120, 65), (24, 407))}),
            # The routing: 120 points of labels, then a column an expert (748 / 128), a row a visit (12.5).
            ("(ink/routing s)", {"read": 1.0, "after": hover((175, 176), (660, 176), (175, 26), seconds=1.6)}),
            # The two paths check-gpu compares, at the same step: choosing a token's experts.
            ("(let [r (ink/check-gpu s", {"read": 3.5, "before": files(
                ("native/cpu.cpp", "void experts(session &s", 9.0, 0, 0),
                ("native/kernels.metal", "// Routing, from the router's logits", 6.0, 40, 8.0))}),
            ('(ink/check-gpu s " It is")', {"read": 7.0}),
            ("(next-tokens s", {"read": 3.5}),
            # How a project's own kind of card is defined: the one that draws (ink/top s 6).
            ("(ink/top s 6)", {"read": 4.5, "before": files(("viz/cards.jank", "(c/defview! :inkling/top", 9.0, 0, 0))}),
            ('(c/show "the logits"', {"read": 4.0}),
            ("(ic/generate! s 30)", {"read": 3.5, "live": True}),
            ("(ic/watch! chat)", {"read": 3.0}),
            ("(ic/watch! s)", {"read": 2.5}),
            ("(c/as :table", {"read": 4.5}),
            ("[:row {:widths [1 2]}", {"read": 5.5}),
            ("(def likely", {"read": 2.5}),
            ("[:col\n [:text \"the 8 most", {"read": 4.5}),
            ('(ink/tensor m "model.llm.norm.weight")', {"read": 3.5}),
            ('(with-meta ["marked"', {"read": 3.5}),
            ('(c/pin! "next tokens"', {"read": 3.5}),
            ('(ink/eval! s " Rome")', {"read": 4.0}),
            ('(c/pin! "a story being written"', {"read": 2.5}),
            ("(def writer", {"read": 0.4, "live": True}),
            ("(deref writer)", {"read": 4.5, "live": True}),
        ],
    },
}


def options(take, form, seen):
    """What a form gets: the take's own for it, else by what it is. `seen` counts the forms
    that started as each of the take's entries so far (for an entry's nth)."""
    chosen, counted = None, set()
    for starts, given in take["forms"]:
        if not form.startswith(starts): continue
        nth = seen.get(starts, 0)
        if chosen is None and given.get("nth", nth) == nth: chosen = given
        counted.add(starts)
    for starts in counted: seen[starts] = seen.get(starts, 0) + 1
    if chosen is not None: return dict({"read": 2.8}, **chosen)
    return {"read": 1.1 if form.startswith(QUICK) else 2.8}


def take(name):
    config = TAKES[name]
    os.makedirs(OUT, exist_ok=True)
    os.chdir(OUT)
    # (Forms the tutorial has for its reader's editor, not for the video: `leave_out`.)
    all_forms = [f for f in forms(config["tutorial"]) if not f.startswith(tuple(config.get("leave_out", ())))]
    demo = os.path.join("demo", name, "tutorial.jank")
    os.makedirs(os.path.dirname(demo), exist_ok=True)
    source = "\n\n".join(all_forms) + "\n"
    if ";" in source: raise SystemExit("a comment in the forms")
    open(demo, "w").write(source)
    for path, original in config.get("copies", {}).items():
        copy = os.path.join(os.path.dirname(demo), path)
        os.makedirs(os.path.dirname(copy), exist_ok=True)
        shutil.copy(original, copy)
    window = Window(name, config["project"], config["script"], config.get("env"), config.get("video_dir"))
    s = None
    try:
        open("setup-take.el", "w").write(open(os.path.join(HERE, "setup.el")).read().replace("%PORT%", str(window.port)))
        s = Session(f"take-{name}.cast", columns=92, rows=50, argv=["--no-desktop", "--load", "setup-take.el", demo])  # (the person's own Emacs holds the desktop file)
        emacs_start = time.time() - (time.monotonic() - s.start)
        now = lambda: round(time.monotonic() - s.start, 3)
        if not s.wait_for(re.escape(os.path.basename(demo)), 40): raise SystemExit("Emacs did not open the forms:\n" + s.text())
        s.pause(10)  # CIDER connects (setup.el, after 3 s).
        s.key("\x18" "1"); s.pause(1.0)
        s.send("\x1b<"); s.pause(0.8)  # The first form, wherever the buffer opened (sent at once).

        def cursor_line():
            with s.lock: return s.screen.display[s.screen.cursor.y]

        def wait_evaluated(count, timeout):
            deadline = time.monotonic() + timeout
            while time.monotonic() < deadline:
                told, errors = window.evaluations()
                if errors: raise SystemExit("a form threw:\n" + s.text())
                if "*cider-error*" in s.text(): raise SystemExit("Emacs shows an error:\n" + s.text())
                if told > count: return True
                time.sleep(0.05)
            return False

        quiet, seen = [], {}
        begin = now()
        for index, form in enumerate(all_forms):
            given = options(config, form, seen)
            if index > 0:
                s.key("]", (0.05, 0.1)); s.key("]", (0.35, 0.55))
            first = form.split("\n")[0][:40]
            if first not in cursor_line():
                raise SystemExit(f"the take stopped: the cursor is not on {first!r}:\n{s.text()}")
            if given.get("before"): given["before"](s, demo)
            count, _ = window.evaluations()
            s.key("\x03\x06", (0.3, 0.45))
            asked = now()
            if form.startswith("(ns "):  # Not told to the window: its result in Emacs.
                ok = s.wait_for(r"\*cider-result\*", 120)
            else:
                ok = wait_evaluated(count, 1800)
            answered = now()
            if not ok: raise SystemExit(f"the take stopped at {first!r}:\n{s.text()}")
            if answered - asked > 3 and not given.get("live"):
                quiet.append([asked + 1.0, answered - 0.3] + ([given["shown"]] if given.get("shown") else []))
            print(f"{now():8.1f} {answered - asked:6.1f}s {first}", flush=True)
            s.pause(0.3)
            if given.get("after"): given["after"](window, s.pause)
            s.pause(given["read"])
        end = now()
        s.pause(1.5)
        s.save(); s.quit(); s = None
        window.stop()
        json.dump({"emacs_start": emacs_start, "window_start": window.capture_start(), "quiet": quiet,
                   "from": begin, "to": end + 1.0}, open(f"take-{name}.json", "w"))
        subprocess.run(["node", os.path.join(HERE, "render.js"), f"take-{name}.cast", f"{name}-emacs"], check=True,
                       stdout=subprocess.DEVNULL)
        out = os.path.join(OUT, f"jankifier-{name}-tutorial.mp4")
        sound = []
        if config.get("audio"):
            # The sound the server recorded, from its wall-clock start: bomsom's record! writes it
            # (ms since 1970) beside the WAV (an evaluation's stderr goes to the REPL, not here).
            started = int(open(config["audio"] + ".start").read().strip()) / 1000
            sound = [config["audio"], str(started)]
        subprocess.run([sys.executable, os.path.join(HERE, "compose.py"), f"{name}-emacs.mp4", window.video,
                        f"take-{name}.json", out] + sound, check=True)
    finally:
        if s is not None:
            try: s.save(); s.quit()
            except Exception: pass
        window.stop()


if __name__ == "__main__":
    take(sys.argv[1])
