import Elle.Cases
import Elle.RwRegister

namespace FsdbElle

open Elle Elle.Cases

/-- A linearizable rw-register history: write 1, then read 1. -/
def linearHistory : History :=
  serial [{ p := 0, status := .ok, mops := [w 0 1] },
          { p := 0, status := .ok, mops := [rv 0 1] }]

/-- A stale read: write 1, then read the initial nil. -/
def staleHistory : History :=
  serial [{ p := 0, status := .ok, mops := [w 0 1] },
          { p := 0, status := .ok, mops := [{ f := .r, k := 0, v := .nil }] }]

def verdict (h : History) : String :=
  match RwRegister.check {} h with
  | .thrown e => s!"thrown: {e}"
  | .result r =>
    match r.valid with
    | .true_ => "valid"
    | .false_ => "invalid"
    | .unknown => "unknown"

#eval s!"linear: {verdict linearHistory}"
#eval s!"stale: {verdict staleHistory}"

end FsdbElle
