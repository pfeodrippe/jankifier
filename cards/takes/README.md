# Takes: videos of the tutorials

A video that goes through a tutorial: Emacs on the left with the tutorial's
forms, the window that draws each evaluation on the right.

```sh
cd cards/takes
python3 -m venv venv && venv/bin/pip install -r requirements.txt
npm install --no-save playwright-core

venv/bin/python check.py cards out/pictures      # every form evaluated, no Emacs: do this first
venv/bin/python take.py cards                    # the take; about 5 minutes
```

`TAKES` in `take.py` has the takes there are:

| Name | What it goes through | Needs |
|---|---|---|
| `cards` | `cards/tutorial.jank` | |
| `proofs` | `jank2lean/viz/tutorial.jank`: a proof on a card, a step at a time | |
| `inkling` | `inkling/tutorial.jank` | the model file |
| `harness` | `harness/tutorial.jank` | the model file |
| `demo` | five sessions of an agent (`harness/demo.jank`) | the model file, the harness's sandbox |
| `bomsom` | bomsom's window, with its sound | BlackHole, SuperCollider |

`jankifier-<name>-tutorial.mp4`, and all that is made on the way, goes to
`out/`, or to `TAKES_OUT`. It also needs node, ffmpeg, Chrome, the network
(the terminal player is loaded from a CDN), and Emacs with CIDER and evil: the
take uses your own Emacs and its init file, in a terminal. `EMACS` says which one.

## What a take does

1. `forms.py` turns the tutorial into `demo/<name>/tutorial.jank`: its top-level
   forms and those inside each `(comment ...)`, in order, without comments or
   the namespace's docstring.
2. The window is started hidden, recording itself (`--hidden --record
   --announce`). Its first frame's time is in its log as `[cards] capture <ms>`.
3. Emacs (`emacs.py`) opens the forms, with `setup.el` loaded: CIDER connected
   to the window's REPL, results laid out in a window of 13 lines at the bottom.
4. Each form is evaluated where the cursor is (C-c C-f), and the next one is
   reached with `]]`. The script knows a form has ended from the window's log
   (`[cards] evaluated <n>`), and stops the take when one throws.
5. `render.js` makes the Emacs half from the terminal's recording, and
   `compose.py` puts the halves side by side, aligned by their wall-clock
   starts. A wait of more than 3 seconds is shown in 2.

`bomsom` has sound: its window's server plays into BlackHole (nothing on the
speakers) and records what it plays to a WAV, which `compose.py` lays on the
same timeline, silent in a sped-up wait.

## What is on screen

- Forms that are ready: nothing is typed, there are no comments, captions or
  titles. Anything sent to Emacs that is not the tutorial's own code is sent
  at once.
- `]]` moves between top-level forms, so every form starts with `(`, `[` or
  `{` in the first column (a bare string or number is not reached).
- Lines of at most 86 columns: `forms.py` prints the ones that are wider.
- Another file is shown where the tutorial points at one (`files(...)` in
  `take.py`): it is opened with `:e`, placed at a text of it by `setup.el`
  (the `.place` file beside it), and closed with C-x k. The files are copied
  beside the forms: a `..` in an `:e` path sets off the minibuffer's
  completion. `files.py NAME` tries these views alone.
- The mouse in the window is scripted, at a place in the newest card
  (`hover`, `clicks`, `presses`), on a proof's steps (`marks`), a synth's
  slider (`slides`) or an agent's conversation (`looks`).

Per form, a take can say how long it is looked at, what is shown before it,
what the mouse does after it, that its wait is shown as it was (`live`) or in
how many seconds (`shown`): the `forms` list of each take in `take.py`.

## What to know

- `lein run` first starts a bare `jank` (the plugin checking the executable):
  it serves a REPL of its own and writes `.nrepl-port`. The window's REPL
  writes the file again seconds later. `nrepl.window_port` waits for the port
  whose REPL has `cards.core` loaded.
- Stopping lein does not stop the processes it started: the scripts start the
  window in a process group and end the whole group.
- An Emacs that is already open holds the desktop file: the take's is started
  with `--no-desktop`, or it stops at a question.
- jank's stdout is buffered: nothing is read from it. What the scripts wait
  for is written to stderr, flushed.
- A new process for each take: jank's evaluations keep their memory.
- An evaluation of the script's own is a card in the video unless the window
  takes it for tooling (`tooling?` in `cards/src/cards/main.jank`): the
  script only calls what is listed there (`cards.core/evaluations`,
  `newest-box`, `pointer!`, `click!`, `stop!`).
- One window per project directory at a time: each writes `.nrepl-port` there,
  over the one of a REPL already open in that project.
