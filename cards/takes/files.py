"""A look at the take's file views alone: Emacs on the forms (no REPL), each view opened and
closed, the screen printed at each.
  files.py NAME"""
import os, re, shutil, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from emacs import Session
import take

name = sys.argv[1]
config = take.TAKES[name]
os.makedirs(take.OUT, exist_ok=True)
os.chdir(take.OUT)
demo = os.path.join("demo", name + "-files", "tutorial.jank")
os.makedirs(os.path.dirname(demo), exist_ok=True)
open(demo, "w").write("\n\n".join(take.forms(config["tutorial"])) + "\n")
for path, original in config.get("copies", {}).items():
    copy = os.path.join(os.path.dirname(demo), path)
    os.makedirs(os.path.dirname(copy), exist_ok=True)
    shutil.copy(original, copy)
setup = "\n".join(l for l in open(os.path.join(HERE, "setup.el")).read().split("\n") if "cider-connect-clj" not in l)
open("setup-files.el", "w").write(setup)
s = Session("files.cast", columns=92, rows=50, argv=["--no-desktop", "--load", "setup-files.el", demo])
try:
    s.wait_for("tutorial.jank", 40); s.pause(6)
    s.key("\x18" "1"); s.pause(1.0)
    s.send("\x1b<"); s.pause(0.8)
    for starts, given in config["forms"]:
        if not given.get("before"): continue
        # The views one by one, the screen after each is placed.
        for cell in given["before"].__closure__:
            if isinstance(cell.cell_contents, tuple): views = cell.cell_contents
        for path, place, seconds, further, more in views:
            open(os.path.join(os.path.dirname(demo), path + ".place"), "w").write(place)
            s.send(":e " + path + "\r"); s.pause(0.5)
            s.send("\x18" "1"); s.pause(1.5)
            print("=" * 30, path, "at", place); print("\n".join(l.rstrip() for l in s.text().split("\n")[:14])); print("...\n" + "\n".join(l.rstrip() for l in s.text().split("\n")[-4:]))
            if further:
                s.send("\x15" + str(further) + "\x16"); s.pause(1.0)
                print("-" * 20, "after", further, "lines"); print("\n".join(l.rstrip() for l in s.text().split("\n")[:10]))
            s.send("\x18k\r"); s.pause(1.0)
            print("-" * 20, "back:", [l.rstrip()[:70] for l in s.text().split("\n") if re.search(r"F1\s", l)])
finally:
    s.quit()
