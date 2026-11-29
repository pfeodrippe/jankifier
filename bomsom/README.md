# bomsom

Sound from jank. SuperCollider's server (`libscsynth`, from
[supercollider-sys](../supercollider-sys)) runs inside the jank process on the audio device,
and the REPL drives it with the server's own commands
([Server Command Reference](https://doc.sccode.org/Reference/Server-Command-Reference.html)).
There's no abstraction over them yet.

It's jank, except for `include/bomsom/server.hpp`: the two functions the server calls on its own
threads (one for each reply, one for each printout) and the queues and the wait for `/synced`
they share with jank. They're C++ because the server takes C function pointers and because no
jank code should run on its threads (jank's GC doesn't know them). Starting the server, OSC's
encoding and decoding, sending (`World_SendPacket`, called from jank with a `std::vector<char>`
it fills) and SynthDefs are in `bomsom.core`.

## The folders

| | |
|---|---|
| `.` | the library, `io.github.pfeodrippe/bomsom` (`bomsom.core`) |
| `viz/` | its cards for the cards window, `io.github.pfeodrippe/bomsom-viz` (`bomsom.cards`): the server's counts and CPU, levels, a scope, a spectrum and the synths with a slider for each main control, drawn every frame |
| `example/` | a project that uses them as a dependency, as one's own would: `./run.sh` opens the window, which serves the REPL; connect to it (`cider-connect-clj`, not jack-in: a jacked-in REPL has no window) and evaluate `src/bomsom_example/tutorial.jank` a form at a time |

## Setup

The libraries are on Clojars (`io.github.pfeodrippe/bomsom`, `bomsom-viz`, `cards`,
`supercollider-sys`), published by `.github/workflows/clojars.yml`, so the example needs nothing
installed:

```sh
cd example && ./run.sh                    # the window and its REPL; connect an editor
```

`run.sh` starts the example with its `:local` profile: this repository's bomsom, bomsom-viz, cards
and jankifier sources instead of the published jars (their native parts, SuperCollider and ImGui,
still come from Clojars), so a change to them is there at the next start without publishing it.
`BOMSOM_PUBLISHED=1 ./run.sh` uses only what's published, as someone else's project would. A
change to supercollider-sys needs `lein install` there first (its submodules first: see its
README).

`lein run` here starts the server, plays an A for a second at amp 0.1 and stops (`lein run 0`
is silent).

`lein run` starts the server, loads the SynthDef `bomsom-sine`, plays it, prints the server's
replies and stops. The first run builds SuperCollider (about 15 s).

## From the REPL

Jack in from a file in `bomsom/` (CIDER's jack-in, or `lein repl :headless`), then:

```clojure
(require '[bomsom.core :as b])

(b/start!)                       ; the default audio device: 2 outputs, no inputs
(b/load-sine!)                   ; the SynthDef bomsom-sine (controls freq and amp), and waits

(b/send! "/s_new" "bomsom-sine" 1000 0 0 "freq" 330 "amp" 0.1)   ; node 1000, at the head of group 0
(b/send! "/n_set" 1000 "freq" 440)
(b/send! "/n_free" 1000)

(b/send! "/status") (b/sync!) (b/replies!)
;; [["/status.reply" 1 4 1 1 1 0.068 0.358 44100.0 44099.97] ["/synced" 3]]

(b/stop!)
```

`send!` sends any command: integers go as OSC int32, other numbers as float32, strings and
keywords as strings, `(b/blob bytes)` as a blob. `sync!` waits until the server has done
everything sent before; loading a SynthDef or reading a sound file takes a moment, and a synth
started before that fails with "SynthDef not found". `replies!` returns the server's replies
since the last call, each as `[address & args]`, and `log!` what it printed (its printouts also
go to the process's stdout, in CIDER the `*nrepl-server*` buffer).

### What's playing

```clojure
(b/controls 1000)          ; {:freq 330.0, :amp 0.1}: a synth's controls now, nil once it ended
(b/synths)                 ; [{:id 1000 :synthdef "bomsom-sine" :controls {...}} ...]
```

Both ask the server for its node tree (`/g_queryTree` with the controls) and wait for it; the
reply doesn't go to `replies!`. For a few controls, `/s_get` answers with an `/n_set`:
`(b/send! "/s_get" 1000 "freq")`, then `(b/sync!)` and `(b/replies!)`.

### SynthDefs as data

`b/sine` is the SynthDef `bomsom-sine` as jank data, which `b/synthdef-bytes` writes in
SuperCollider's file format (version 2) and `b/load-synthdef!` sends with `/d_recv`:

```clojure
{:name "bomsom-sine"
 :constants [0.0]
 :controls [["freq" 440.0] ["amp" 0.1]]
 :ugens [{:name "Control" :rate :control :inputs [] :outputs [:control :control]}
         {:name "SinOsc" :rate :audio :inputs [[0 0] [:const 0]] :outputs [:audio]}
         {:name "BinaryOpUGen" :rate :audio :special 2 :inputs [[1 0] [0 1]] :outputs [:audio]}
         {:name "Out" :rate :audio :inputs [[:const 0] [2 0] [2 0]] :outputs []}]}
```

An input is `[ugen-index output-index]` or `[:const constant-index]`; a UGen's outputs are their
rates (`:scalar`, `:control`, `:audio`, `:demand`); `:special` is the UGen's special index (for
BinaryOpUGen, the operator: 2 is `*`). A control with several values has a vector,
`["pans" [-1.0 1.0]]`, and a SynthDef with variants has `:variants`, `[[name values] ...]`.

`(b/decode-synthdefs bytes)` reads a SynthDef file's bytes back into this data, so that
`synthdef-bytes` gives the same bytes again: a SynthDef written by sclang (below) becomes data
like any of bomsom's.

Reloading `bomsom.core` keeps the running server. Its C++ (`include/bomsom/server.hpp`) is
compiled once per process: a change to it needs a new REPL.

### Sonic Pi's synths

Compiled SynthDefs load with `/d_load`. Sonic Pi's (121 of them in
`~/dev/vybe/sonic-pi/etc/synthdefs/compiled`) take MIDI notes:

```clojure
(b/send! "/d_load" "/Users/pfeodrippe/dev/vybe/sonic-pi/etc/synthdefs/compiled/sonic-pi-beep.scsyndef")
(b/sync!)
(b/send! "/s_new" "sonic-pi-beep" -1 0 0 "note" 60 "release" 2)
```

`sonic-pi-beep` was tried; a SynthDef that uses UGens outside SuperCollider's own (sc3-plugins)
fails to load, and `(b/log!)` says which.

### sclang

`bomsom.sclang` starts sclang, SuperCollider's language, as a process of its own whose default
server (`s`) is this program's. It's the sclang supercollider-sys builds, on its class library,
so it's the same version as the server and its plugins:

```clojure
(require '[bomsom.sclang :as sc])
(sc/start!)                                    ; :started once it sees the server
(sc/eval! "1 + 2")                             ; => "3", what it posts printed
(sc/eval! "x = { SinOsc.ar(440, 0, 0.1) }.play")
(sc/eval! "x.free")
(sc/eval! "p = Pbind(\\degree, Pseq([0, 2, 4, 7], inf), \\dur, 0.25).play")
(sc/eval! "p.stop")
(sc/synthdef "SynthDef(\\pad, { |freq = 220, amp = 0.1| Out.ar(0, Saw.ar(freq) * amp) })")
;; => {:name "pad" :constants [...] :controls [["freq" 220.0] ["amp" 0.1]] :ugens [...]}
(b/load-synthdef! *1)
(sc/stop!)
```

- `eval!` throws when sclang posts an error (a syntax error, say), with what it posted.
- `synthdef` gives the SynthDef as bomsom's data, after sclang's own building rules (pseudo-UGens
  expanded, its optimizations). It can be loaded, changed or shown on a card like any other.
- `(sc/log)` has everything sclang has posted, routines' later posts too.
- The UGens `bomsom.ugen` defines are classes in it (see below), written in its folder;
  `(sc/recompile!)` compiles its class library again by hand.
- `start!` opens the server's UDP port when it has none (`(b/open-udp!)`, 57110 or the next
  free one), and sclang logs in as client 1 of 32: its node ids are far from small ones picked
  by hand (1000). It also makes sclang's groups (the default group, 1), as sclang does for a
  server it booted.
- sclang keeps what a person's sclang keeps in their folder (the startup file, extensions,
  quarks) in `~/.local/share/bomsom/sclang` (`:home` for another): an installed SuperCollider's
  are left out. Quarks installed there stay in its config file, which `start!` writes again
  each time; `:include-paths` adds class folders (sc3-plugins' classes).
- When the program ends, its input closes and sclang ends too.

### Synths as data

`bomsom.synth` compiles a synth written as data into a SynthDef, and plays it with a function
that returns an atom of its controls:

```clojure
(require '[bomsom.synth :as s])
(s/defsynth wobble {:freq 82.4 :rate 3 :amp 0.3}
  [:out 0 [:* :amp [:rlpf [:saw [:channels :freq [:* :freq 1.01]]]
                          [:+ 900 [:* 600 [:sin-osc.kr :rate]]]
                          0.3]]])

(def w (wobble))            ; a synth playing, and an atom of its controls
(swap! w assoc :rate 8)     ; what changed is set on the synth (/n_set)
@w                          ; {:freq 82.4 :rate 8 :amp 0.3}
(s/free! w)
```

The graph is data, nothing that builds it:

- A number is a constant; a keyword one of the synth's controls, or a name `:let` gave.
- `[:ugen args...]` is a UGen, named as sclang's class in kebab case (`:sin-osc`, `:lf-saw`,
  `:pan2`, `:record-buf`), at audio rate when it has it (`:sin-osc.kr` at control rate, `.ir`,
  `.dr`). Its arguments are sclang's, in order, the last one a map of them by name
  (`{:done-action 2}`), `mul` and `add` included.
- `[jank-sine args...]` is a UGen `bomsom.ugen/defugen` defined: the defugen's value, a map naming
  it, so the graph is still data (an alias works, `[other/jank-sine ...]`). Its arguments are its
  `:inputs`; `(assoc jank-sine :rate :control)` for another rate. In a graph that's never
  evaluated (read from a file), `::jank-sine`.
- `[:op a b]` is an operator (`:+ :- :* :fdiv :div :mod :pow :min :max :< :> ...`, `:fdiv` being
  `/`), `[:op a]` a unary one (`:neg :abs :sqrt :midicps :dbamp :tanh :softclip ...`).
- `[a b ...]`, not starting with a keyword, or `[:channels a b ...]` are channels. A UGen or an
  operator given channels is one for each (SuperCollider's multichannel expansion), a UGen with
  several outputs (`:pan2`) gives channels, and `Out` writes all it's given.
- `[:let [:name graph ...] body]` names signals: a signal used twice is one UGen (written twice
  it's two, and noise differs). `[:do graph ...]` is several.

The UGens' arguments, which inputs they become on the server, and their outputs are what sclang
builds: `bomsom/dev/write_specs.jank` builds each UGen class in sclang with an argument of its own
in each place and reads back the inputs the server would get (`bomsom/dev/ugen_specs.scd`), which
finds what isn't written anywhere as data: `mul` and `add` aren't inputs, `numChannels` is
`PlayBuf`'s outputs, `RecordBuf`'s signal is its last input, `Pan2`'s must be at audio rate (a
number becomes `DC.ar`, as in sclang). It writes `src/bomsom/ugen_specs.jank`; run it again when
SuperCollider changes.

Where a synth goes, its second argument: `(wobble {:freq 110} {:in g})` at the head of a group
(`:at :tail` its end), `{:after node}`, `{:before node}`, `{:replace node}`; the root group's
head without.

```clojure
(def g (s/group))                         ; a group, an atom as a synth's
(wobble {:freq 82.4} {:in g})
(wobble {:freq 123.5} {:in g})

(s/defeffect echo {:delay 0.3 :decay 3}   ; :in is the 2 channels of the bus it processes
  [:+ :in [:comb-n :in 1 :delay :decay]])
(def e (s/fx! g echo))                    ; at the group's end (after a synth: right after it)
(swap! e assoc :delay 0.12)
(s/free! g)                               ; the group, its synths and its effect

(def bus (s/audio-bus 2))                 ; buses after the hardware's, for routing
```

An effect is a synth whose output replaces the bus it reads (`ReplaceOut` on its `:bus`, 0 by
default); `fx!` gives it the bus of what it follows (its `:out`). `s/pause!`, `s/resume!` and
`s/free!` take any node: a synth's or a group's atom, or a number.

In the window, evaluating a `defsynth` draws its graph (its UGens in columns, each right of
those it reads, an edge from an output to an input, each box framed in its rate's colour), a
synth's atom draws its controls over its graph, and a UGen (a `defugen`'s value, or
`(s/ugen :rlpf)` for sclang's) draws its inputs, their defaults and its outputs.

A synth's atom has what this program set. The card's sliders change it (and so the synth). The
server doesn't say when another client changes a control, and a synth that ends by itself (a done
action) leaves its atom as it was. Evaluating a `defsynth` again changes the SynthDef the synths
started afterwards play.

### UGens from the REPL

`bomsom.ugen` defines a UGen in jank from the REPL, and the server in this process has it from
then on as it has SinOsc: a SynthDef names it like any other.

```clojure
(require '[bomsom.ugen :as u])
(u/defugen jank-sine
  {:state [[:phase {:default 0.0} :f64]]
   :inputs [[:freq 440.0]]
   :next (fn [u n]
           (let [step (cpp// (cpp/* 6.283185307179586 (.in0 u 0)) (.sampleRate u))]
             (u/each-sample [i n]
               (u/out! u 0 i (cpp/std.sin (.-phase u)))
               (cpp/= (.-phase u) (cpp/+ (.-phase u) step)))))})
;; => #'user/jank-sine, {:bomsom/ugen "jank-sine~1a2b3c4d" :definition 1}

(s/defsynth sine {:freq 330} [:out 0 [:* 0.2 [jank-sine :freq]]])
(def a (sine))
```

A definition's name is its var's. The server has one table of names for everything (UGens,
SynthDefs, commands, buffer generators), so each gets a name of its namespace's own there,
the var's name and a hash (`jank-sine~1a2b3c4d`, `bomsom.ugen/derived-name`): the same name in
two namespaces is two UGens, and in one, evaluated again, a redefinition.

The unit is a struct deriving from `SCUnit`, SuperCollider's C++ plugin class
(`SC_PlugIn.hpp`):

- **`:state`** is its members, in one of two ways:
  - Fields as jankifier's `defcstruct` writes them, `[[:phase {:default 0.0} :f64] ...]`,
    members of the unit: `(.-phase u)`.
  - A struct `defcstruct` defined, by name, the unit's member `state`. Its fields are reached
    through a pointer to it, `(let [st (cpp/& (.-state u))] (.-phase st))`, and its defaults
    apply. The struct can be defined again with other fields, then the UGen with it.
- **`:init`**, `(fn [u] ...)`, is what the unit does as it's made, when a synth starts
  (optional). Then it computes one sample, as SuperCollider's own UGens do.
- **`:next`**, `(fn [u n] ...)`, is what it computes for each block. `u` is a pointer to the unit
  (`(.in0 u 0)`, `(.out u 0)`, `(.sampleRate u)`, `(.-phase u)`, `(cpp/= (.-phase u) x)`), and `n`
  the block's samples, a native int (1 at control rate). An input at audio rate is `n` samples
  (`(.in u i)`); one at control rate or fixed is a single value (`(.in0 u i)`).
- **`:free`**, `(fn [u] ...)`, is what it does as it ends, when its synth is freed (optional):
  giving back its real-time memory.
- **`:commands`**, `{"level" (fn [u args] ...)}`, are what a unit does for a `/u_cmd`, on the
  audio thread like `:next`. `args` is the message's `sc_msg_iter`: `(.getf args)`,
  `(.geti args)`, `(.gets args)`. `(u/command! node jank-sine "level" 0.5)` sends one (`node`
  a synth's node or its atom from `bomsom.synth`); sclang's `s.sendMsg(\u_cmd, node, index,
  \level, 0.5)` too.

Each `(fn ...)` there is the shape of a method of the unit's C++ type, not a function value:
`defugen` takes its parameters and body apart and compiles them for that type, so `u` is a
native pointer and `n` a native int, nothing boxed, and the body sees vars and the namespace's
aliases, not the locals around the `defugen`. A var holding a function can't take their place:
calling a jank function with the unit would box it, allocating on the audio thread.

The plugin API's functions are macros in `bomsom.ugen`, called with the unit, compiled to the C++
call with nothing boxed:

| Macro | What it is |
|---|---|
| `rt-alloc`, `rt-floats`, `rt-doubles`, `rt-free` | The server's real-time memory (RTAlloc, RTFree), zeroed, for delay lines and tables: allocated in `:init`, kept in a field (`[:delay [:* "float"]]`), given back in `:free` |
| `buffer` | A buffer from its number, a server's or the synth's own (GET_BUF): a `SndBuf*`, `(.-data b)`, `(.-frames b)`, `(.-channels b)` |
| `done!`, `set-done!` | A done action on its synth (2 frees it), and the unit marked done (what `Done.kr` reads) |
| `send-trigger!` | A `/tr` to the clients that sent `/notify 1`, as SendTrig sends |
| `random`, `random2` | Numbers in [0, 1) and [-1, 1) from the synth's generator (the one RandSeed sets) |
| `clear-outputs!` | Its outputs zeroed for `n` samples |

The rest of the interface table is the global `ft` (`cpp/ft`), as a plugin's.

`(u/each-sample [i n] ...)` is the loop over a block's samples, `i` a native int, and
`(u/out! u 0 i x)` sets an output's sample, both compiled to the same code as written by hand.

#### Work on the server's non-real-time thread

A plugin does slow work (reading files, large allocations, computing tables) in an asynchronous
command, whose stages alternate between the server's non-real-time thread and the audio thread.
`bomsom.ugen` has two, which take real functions: an `fn`, a closure, `#'a-var`, called with
jank data.

```clojure
;; read on the non-real-time thread, put in place on the audio thread.
(u/defcmd load-table
  {:nrt (fn [args] (read-table (first args)))       ; args as jank data: ["table.wav"]
   :rt #'swap-in-table!                              ; on the audio thread: allocates nothing
   :done (fn [table] (forget-old-table!))})          ; non-real-time again
(u/cmd! load-table "table.wav")
;; the server then replies ["/done" (:command load-table)]

;; the buffer as data ({:frames :channels :sample-rate :samples}), its new samples returned
;; (with :channels when they change), then swapped in.
(u/defbufgen ramp
  (fn [buffer [frames scale]]
    {:channels 1
     :samples (for [i (range frames)] (* scale (/ (double i) frames)))}))
(u/gen! 10 ramp 2048 1.0)
```

They run on a thread of jank's, which the collector knows: the server's
non-real-time thread hands it the work and waits, as it waits for a disk, so the server's other
asynchronous commands (`/b_alloc`, `/d_recv`) stay in order with them, and the code can allocate.
It mustn't wait for the server itself (`b/sync!`): the server waits for it. Both can be defined
again, like `defugen`. sclang's `Buffer.gen` and `s.sendMsg(\cmd, ...)` reach them too.

Everything is jank: what has to be C++ goes in a `cpp/raw` function of one's own, called from
`:init` or `:next`. The rest of what to know:

- Both run on the server's audio thread, called through their vars with nothing boxed (the unit
  and `n` come from C++). Kept to native values (interop, `cpp/` operators), jank compiles them to
  code that allocates nothing: 10000 blocks of the sine above allocated 0 bytes in jank's heap, and
  the tests check that jank's heap doesn't grow while synths of it play. One
  that allocates (a string, a collection) works but can glitch the sound when the collector runs,
  and `defugen` says how many bytes a start and a block allocated. They don't lock either.
- `defugen` makes a unit of its own and computes a block (inputs 0), twice, on the REPL's thread
  before the server does: jank compiles a function the first time it's called, which takes
  milliseconds and allocates, so that isn't on the audio thread, and the second time measures. A
  definition that throws there isn't installed. A throw on the server makes the exception in
  jank's heap, which is the audio thread allocating: when the collector runs it can abort the
  program ("Collecting from unknown thread"). The block is made silent and counted by
  `(u/failures)`, as a last resort.
- A bug in them (reading out of bounds through a pointer) takes the whole program down, window
  and sound included.
- Evaluating a definition again changes what synths started afterwards run, its commands
  included, and what the running
  ones run from their next block, when its state is laid out as theirs: the same fields and types,
  whatever their defaults (a `defcstruct` as `:state`, the same one, not defined again). Their
  state is kept, and their `:init` isn't run again: a sine changed while it plays keeps its phase.
  Those of another layout keep the code they started with. The name is registered with the
  server once, as a plugin's `load()` would do (through the World's interface table,
  `world->ft`), with a constructor that calls the newest definition's. A name the server has
  already (`SinOsc`) is refused.
- **`:max-bytes`** is what the server gives each unit of the name, 2048 unless the name's first
  definition says otherwise. The server lays out a SynthDef's memory with a UGen's size when the
  SynthDef loads, and a name keeps its SynthDefs across redefinitions, so the size is given once:
  a later definition whose struct doesn't fit is refused, saying so, and needs another name (or
  the program started again).
- **`:inputs`** (`[[:freq 440.0] :level ...]`, a name and its default, or a name), **`:outputs`**
  (1) and **`:rates`** (`[:audio :control]`, or `:scalar`) are what sclang's class for it says.
  `bomsom.sclang` writes a class for each UGen defined, named after its var (`jank-sine`,
  `JankSine.ar(220)`) and writing the server's name for it in a SynthDef, so sclang's
  SynthDefs and patterns can use it too. Without `:inputs`, its class takes any inputs, in order.
  Defining one while sclang runs makes it compile its class library again: its own state
  (variables, a pattern playing) starts over, and the server's synths keep playing.

`bomsom/test` has the tests, on a running server, each UGen's sound recorded into a buffer, read
back (`/b_getn`) and measured, sclang's SynthDefs with them too:
`lein with-profile +ci run -m bomsom.test-main`. CI runs them on
Linux (JACK's dummy backend) and macOS (BlackHole), `.github/workflows/bomsom.yml`.

### Giving a program to others

A program made with bomsom runs on machines with neither jank nor SuperCollider once it's
compiled ahead of time and bundled with supercollider-sys's `bundle.bb`. The bundle carries
libscsynth, the plugins, sclang and its class library, and the libraries the program links. See
"Distributing a program" in [supercollider-sys's README](../supercollider-sys/README.md). It's
GPL-3.0-or-later, like SuperCollider. A program that serves a REPL (a cards window you connect an
editor to) needs jank's compiler to evaluate, so the program you give away has a `-main` that
plays without one.

### Other clients

`(b/start! {:udp-port 57110})`, or `(b/open-udp!)` on a running server, opens UDP port 57110, so
another sclang or SuperCollider's IDE can use the same server:
`s = Server.remote(\bomsom, NetAddr("127.0.0.1", 57110));` in the IDE.
