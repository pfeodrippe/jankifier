import Lean
import Determinismo.Disk

namespace Fsdb

/-- A record on disk: the encoded log value and its checksum. -/
structure Record where
  log : Nat
  checksum : Nat
  deriving Repr, BEq, DecidableEq

def checksumMod : Nat := 1000003

def isValid (r : Record) : Bool := r.checksum = r.log % checksumMod

/-- The last readable, checksum-valid record: what `fsdb` recovery returns. -/
def recover (f : Determinismo.File Record) : Option Record :=
  (List.range f.cache.length).reverse.findSome? (fun i =>
    match f.readAt i with
    | some r => if isValid r then some r else none
    | none => none)

/-- Append one WAL record. -/
def append (f : Determinismo.File Record) (r : Record) : Determinismo.File Record :=
  f.write (.append [r])

example : recover (append {} ⟨42, 42 % checksumMod⟩) = some ⟨42, 42 % checksumMod⟩ := by
  decide

example :
    recover ((append {} ⟨42, 42 % checksumMod⟩).syncOk) = some ⟨42, 42 % checksumMod⟩ := by
  decide

theorem recover_empty : recover ({} : Determinismo.File Record) = none := by
  simp [recover]

theorem recover_singleton (r : Record) (h : isValid r = true) :
    recover ({ disk := [r], cache := [r], pending := [], corrupt := [] } :
             Determinismo.File Record) = some r := by
  simp [recover, Determinismo.File.readAt, h]

-- After a successful sync the record is recovered.
#eval recover (Determinismo.File.syncOk (append {} ⟨42, 42 % checksumMod⟩))

-- A power loss before the sync loses the pending append.
#eval recover (Determinismo.File.crash (append {} ⟨42, 42 % checksumMod⟩) 0 0)

theorem crash_before_sync_empty :
    recover (Determinismo.File.crash (append {} ⟨42, 42 % checksumMod⟩) 0 0) = none := by
  decide

end Fsdb
