import Lean
import JankHost
open Lean Elab Command

@[extern "l_jankEvalFile"]
opaque jankEvalFile (path : String) : IO String

@[extern "l_jankSetEnv"]
opaque jankSetEnv (env : @& Lean.Kernel.Environment) : IO Unit

@[extern "l_jankSetHostEnv"]
opaque jankSetHostEnv (env : @& Environment) : IO Unit

elab "#jank_set_host_env" : command => do
  liftIO <| jankSetHostEnv (← getEnv)

#jank_set_host_env

/-- Evaluate one jank file and record how long it took (B0: measure first). -/
def timedEval (path : String) : IO String := do
  let t0 ← IO.monoMsNow
  let r ← jankEvalFile path
  let t1 ← IO.monoMsNow
  IO.println s!"[jank-time] {path} {t1 - t0}"
  pure r

def readManifest (path : System.FilePath) : IO (Array String) := do
  let content ← IO.FS.readFile path
  let mut out : Array String := #[]
  for raw in content.splitOn "\n" do
    let line := raw.trimAscii.toString
    if !line.isEmpty && !line.startsWith "#" then
      out := out.push line
  return out

def main : IO Unit := do
  let env ← Lean.importModules #[{ module := `Init }, { module := `Init, isMeta := true }] {} 0
  jankSetEnv env.toKernelEnv
  let _ ← timedEval "src/jank2lean/runtime.jank"
  let _ ← timedEval "src/jank2lean/host.jank"
  let _ ← timedEval "src/jank2lean.jank"
  let files ← readManifest "tools/manifest.txt"
  let mut result := "nil"
  for f in files do
    result ← timedEval f
  let (hits, misses) ← diskCacheStats
  IO.println s!"[disk-cache] hits={hits} misses={misses}"
  IO.println s!"jank result: {result}"
