import Lean
import Determinismo

/-!
# fsdb's node, in determinismo

A one-node register on a checksummed write-ahead log, matching
`lean-kernel.real.fsdb`: a write appends a record and syncs before replying
(the `correct` variant). `ackBeforeSync` replies before the sync, so a power
loss can lose an acknowledged write.

`Search.exhaust` runs every timeline of a small world with power losses,
failed syncs, and torn writes.
-/

namespace FsdbNode

open Determinismo

def checksumMod : Nat := 1000003

structure Record where
  seq : Nat
  value : Nat
  checksum : Nat
  deriving BEq, Repr, DecidableEq

def Record.valid (r : Record) : Bool := r.checksum = r.value % checksumMod

inductive Variant where
  | ackBeforeSync
  | correct
  deriving BEq, Repr

inductive Op where
  | write (value : Nat)
  | read
  deriving BEq, Repr, DecidableEq

inductive Res where
  | done
  | value (v : Nat)
  deriving BEq, Repr

inductive Msg where
  | nop
  deriving BEq, Repr

structure State where
  value : Nat := 0
  seq : Nat := 0

abbrev sys : Sys :=
  { State := State, Msg := Msg, Rec := Record, Op := Op, Res := Res }

/-- The newest checksum-valid record wins. -/
def recover (wal : List Record) : State :=
  let newest := wal.foldl (fun (b : Option Record) r =>
    if !r.valid then b
    else match b with
      | some b => if r.seq > b.seq then some r else some b
      | none => some r) none
  { value := newest.map (·.value) |>.getD 0,
    seq := newest.map (·.seq) |>.getD 0 }

def record (seq value : Nat) : Record :=
  { seq, value, checksum := value % checksumMod }

def serve (variant : Variant) (st : State) (request : Nat) : Op → NodeM sys State
  | .read => do
    Node.reply (s := sys) request (.value st.value)
    pure st
  | .write v => do
    let r := record (st.seq + 1) v
    Node.append (s := sys) "wal" [r]
    let st' : State := { value := v, seq := r.seq }
    match variant with
    | .ackBeforeSync =>
      Node.reply (s := sys) request .done
      pure st'
    | .correct =>
      if ← Node.sync (s := sys) "wal" then
        Node.reply (s := sys) request .done
        pure st'
      else
        Node.halt (s := sys) "the log's sync failed"
        pure st'

def behavior (variant : Variant) : Behavior sys where
  start := do
    let wal ← Node.readFile (s := sys) "wal"
    if variant == .correct && !wal.isEmpty then
      -- A failed sync's records may be in the cache and not on disk: write
      -- them again and sync before serving.
      Node.append (s := sys) "wal" wal
      unless ← Node.sync (s := sys) "wal" do
        Node.halt (s := sys) "the log's sync failed at start"
    pure (recover wal)
  receive st _ := pure st
  tick st := pure st
  request st id op := serve variant st id op
  operation := do
    if (← decide (σ := Cluster sys) "client.kind" 2) == 0 then pure .read
    else pure (.write ((← decide (σ := Cluster sys) "client.value" 3) + 1))

def apply (v : Nat) : Op → Nat × Res
  | .write w => (w, .done)
  | .read => (v, .value v)

def properties : Properties sys where
  final c :=
    if linearizable (S := Nat) (Op := Op) (Res := Res) 0 apply c.history.toList then none
    else some s!"not linearizable: {String.intercalate "; " (historyLines (Op := Op) (Res := Res) c.history)}"

def run (variant : Variant) (config : Config) (source : Source) : Ended :=
  let r := runCluster (behavior variant) properties config source
  { taken := r.taken, violation := r.violation }

/-- Power losses, torn writes, and failed syncs. -/
def small (syncErrors : Bool) : Config :=
  { nodes := 1, steps := 5, recovery := 3, clientOps := 2,
    faults := { syncErrors, skew := false, partition := false, drop := false,
                duplicate := false, kill := false, swarm := false,
                crash := true, torn := true, crashPoints := false, evict := false } }

def describe : Exhausted → String
  | .found c => s!"found after {c.runs} timelines: {c.detail}"
  | .complete n => s!"complete: {n} timelines, none broke"
  | .stopped n => s!"stopped at {n} timelines"

end FsdbNode

open Determinismo FsdbNode

-- Correct: every timeline with power losses, torn writes, and failed syncs.
#eval describe (exhaust (run .correct (small true)) 200000)

-- Acknowledging before the sync: a power loss loses an acknowledged write.
#eval describe (exhaust (run .ackBeforeSync (small true)) 200000)

-- Correct without failed syncs, with power losses and torn writes.
#eval describe (exhaust (run .correct (small false)) 200000)
