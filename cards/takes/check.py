"""Every form of a take evaluated in its hidden window, without Emacs: what each gave, and a
picture of the window after each (PPM images). Before a take, to know the forms run.
  check.py NAME <pictures dir>
What each form gave is also written whole, a JSON object a line, to <pictures dir>/results.jsonl.
SETTLE: seconds between a form and its picture (0.9)."""
import json, os, signal, subprocess, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nrepl
from forms import forms as forms_of
from take import TAKES

name, pictures = sys.argv[1:3]
project, script = TAKES[name]["project"], TAKES[name]["script"]
os.makedirs(pictures, exist_ok=True)
forms = [f for f in forms_of(TAKES[name]["tutorial"]) if not f.startswith(tuple(TAKES[name].get("leave_out", ())))]
port_file = os.path.join(project, ".nrepl-port")
if os.path.exists(port_file): os.remove(port_file)
log_path = os.path.join(pictures, "window.log")
log = open(log_path, "w")
proc = subprocess.Popen([os.path.join(project, script), "--hidden", "--announce"], cwd=project, stdout=log,
                        stderr=subprocess.STDOUT, start_new_session=True,
                        env=dict(os.environ, GC_LARGE_ALLOC_WARN_INTERVAL="1000000"))
port = None
try:
    port = nrepl.window_port(port_file)
    ns, failed = "user", 0
    for i, form in enumerate(forms):
        began = time.monotonic()
        answer = nrepl.eval(port, form, ns)
        took = time.monotonic() - began
        if form.startswith("(ns "): ns = form.split()[1].rstrip(")")
        said = answer["ex"]  # (What it wrote to stderr is not a failure.)
        if said: failed += 1
        with open(os.path.join(pictures, "results.jsonl"), "a") as out:
            out.write(json.dumps({"index": i, "form": form, "seconds": round(took, 2), **answer}) + "\n")
        value = (answer["value"] or "")
        print(f"{i:3d} {took:6.1f}s {form.splitlines()[0][:58]:58s} {'ERROR ' + str(said)[:300] if said else '=> ' + value[:70]}", flush=True)
        time.sleep(float(os.environ.get("SETTLE", "0.9")))
        picture = os.path.join(pictures, f"{i:03d}.ppm")
        nrepl.eval(port, f'(cards.core/snapshot! "{picture}")', "user")
        time.sleep(0.15)
    print("failed:", failed)
finally:
    try:
        if port: nrepl.eval(port, "(cards.core/stop!)", "user", 10)
    except Exception: pass
    try: proc.wait(timeout=30)
    except subprocess.TimeoutExpired: pass
    try: os.killpg(proc.pid, signal.SIGTERM)  # lein, the bare jank it started, the window if still there
    except ProcessLookupError: pass
