import Lean

open Lean Elab Command Frontend Meta

/-!
`TraceTactics.lean`: Clean atomic tactic-state tracer for jank2lean Lean 4.38 files.
Emits JSONL records of `(goal, tactic, goals_before, goals_after, file, pos)` for every
step inside `theorem jank_proved` and `theorem jank_lemma_*` (skipping `@[simp]` `_ite` boilerplate).
Multi-line structured tactics (`induction ... with`, `cases ... with`, multi-line `have h : T := by`)
are normalized into executable 1-line atomic Lean 4 tactics (`induction ...`, `cases ...`, `have h : T`)
so a tree-search REPL can apply them directly on the active goal!
-/

private def ppSingleGoal (ctx : ContextInfo) (mctx : MetavarContext) (g : MVarId) : IO String := do
  let coreCtx : Core.Context := {
    fileName := "<trace>",
    fileMap := FileMap.ofString "",
    currNamespace := ctx.currNamespace,
    openDecls := ctx.openDecls
  }
  let coreState : Core.State := { env := ctx.env }
  let metaCtx : Meta.Context := {}
  let metaState : Meta.State := { mctx := mctx }
  let ((res, _), _) ← ((do
    try
      let fmt ← Meta.ppGoal g
      return toString fmt
    catch _ =>
      return ""
  ).run metaCtx metaState).toIO coreCtx coreState
  return res

private def jsonEscape (s : String) : String :=
  let rec go (cs : List Char) (acc : String) : String :=
    match cs with
    | [] => acc
    | '"' :: rest => go rest (acc ++ "\\\"")
    | '\\' :: rest => go rest (acc ++ "\\\\")
    | '\n' :: rest => go rest (acc ++ "\\n")
    | '\r' :: rest => go rest (acc ++ "\\r")
    | '\t' :: rest => go rest (acc ++ "\\t")
    | c :: rest =>
      if c.toNat < 32 then go rest acc
      else go rest (acc.push c)
  go s.toList ""

private def hasSubstr (s sub : String) : Bool :=
  (s.splitOn sub).length > 1

private def isContainerKind (k : String) : Bool :=
  k == "Lean.Parser.Tactic.tacticSeq" ||
  k == "Lean.Parser.Tactic.tacticSeq1Indented" ||
  k == "Lean.Parser.Term.byTactic" ||
  k == "Lean.Parser.Tactic.cdot" ||
  k == "Lean.Parser.Tactic.tacticSeqBracketed" ||
  k == "Lean.Parser.Tactic.case" ||
  k == "Lean.Parser.Tactic.case'" ||
  k == "Lean.Parser.Tactic.inductionAlt" ||
  k == "Lean.Parser.Tactic.inductionAlts" ||
  k == "Lean.Parser.Tactic.inductionAltLHS" ||
  k == "Lean.Parser.Tactic.casesTarget" ||
  k == "Lean.Parser.Tactic.paren" ||
  k == "Lean.Parser.Tactic.seq1" ||
  k == "null" ||
  k == "atom"

private def isSubTokenKind (k : String) : Bool :=
  k == "ident" ||
  k == "binderIdent" ||
  k == "Lean.Parser.Tactic.rwRule" ||
  k == "Lean.Parser.Tactic.rwRuleSeq" ||
  k == "Lean.Parser.Tactic.simpLemma" ||
  k == "Lean.Parser.Tactic.simpErase" ||
  k == "Lean.Parser.Tactic.simpStar" ||
  k == "Lean.Parser.Tactic.location" ||
  k == "Lean.Parser.Tactic.locationHyp" ||
  k == "Lean.Parser.Tactic.locationWildcard" ||
  k == "Lean.Parser.Tactic.rcasesPat" ||
  k == "Lean.Parser.Tactic.rcasesPatLo" ||
  k == "Lean.Parser.Tactic.rcasesPatMed" ||
  k == "Lean.Parser.Tactic.caseArg" ||
  k == "Lean.Parser.Term.hole" ||
  k == "Lean.Parser.Term.app" ||
  k == "Lean.Parser.Term.paren"

private def sliceBytes (s : String) (startByte endByte : Nat) : String :=
  let b := s.toUTF8
  if startByte < endByte && endByte <= b.size then
    String.fromUTF8! (b.extract startByte endByte)
  else ""

private partial def collectTactics (src : String) (ctx? : Option ContextInfo)
    (t : InfoTree) (acc : IO.Ref (Array (Nat × Nat × String × ContextInfo × TacticInfo))) : IO Unit := do
  match t with
  | .context p t' => collectTactics src (p.mergeIntoOuter? ctx?) t' acc
  | .node info children =>
    let mut descend := true
    match info, ctx? with
    | .ofTacticInfo ti, some ctx =>
      if let some pos := ti.stx.getPos? true then
        if let some endPos := ti.stx.getTailPos? true then
          if endPos > pos && !ti.goalsBefore.isEmpty then
            let kindStr := toString ti.stx.getKind
            if !isContainerKind kindStr && !isSubTokenKind kindStr then
              let raw := (sliceBytes src pos.byteIdx endPos.byteIdx).trimAscii.toString
              if raw != "by" && raw != "·" && !raw.startsWith "·" && !raw.startsWith "|" then
                acc.modify (·.push (pos.byteIdx, endPos.byteIdx, kindStr, ctx, ti))
                -- If this is a single-line atomic tactic (not a multi-line induction/cases/have block),
                -- do NOT descend into its syntax sub-nodes (ident, rwRule, simpLemma, etc.)!
                if !hasSubstr raw "\n" && !hasSubstr raw ":= by" then
                  descend := false
    | _, _ => pure ()
    if descend then
      for c in children do
        collectTactics src ctx? c acc
  | .hole _ => pure ()

private def normalizeTactic (raw : String) : Option String := do
  let t := (raw.trimAscii).toString
  if t.isEmpty then none
  if t == "by" || t == "<;>" || t == "·" || t == "]" || t == ")" || t == "|" || t == "=>" || t == ";" then none
  if t.startsWith "·" || t.startsWith "|" || t.startsWith "sorry" then none
  -- Single-line tactics pass straight through (if reasonable length)
  if !hasSubstr t "\n" then
    if t.length <= 280 then some t else none
  else
    -- Multi-line structured tactics: extract the atomic 1-line header!
    let firstLine := ((t.splitOn "\n").headD "").trimAscii.toString
    if firstLine.startsWith "induction " then
      let parts := firstLine.splitOn " with"
      let hdr := (parts.headD firstLine).trimAscii.toString
      if !hdr.isEmpty then some hdr else none
    else if firstLine.startsWith "cases " then
      let parts := firstLine.splitOn " with"
      let hdr := (parts.headD firstLine).trimAscii.toString
      if !hdr.isEmpty then some hdr else none
    else if firstLine.startsWith "have " && hasSubstr firstLine ":= by" then
      -- `have h : T := by\n ...` -> atomic `have h : T` (pushes ⊢ T as subgoal #1!)
      let parts := firstLine.splitOn ":= by"
      let hdr := (parts.headD "").trimAscii.toString
      if hasSubstr hdr ":" && hdr.length <= 260 then some hdr else none
    else if firstLine.startsWith "obtain " && hasSubstr firstLine ":= by" then
      -- Keep short 2-line obtain or skip complex multi-line by-blocks
      if t.length <= 280 then some (String.intercalate " " ((t.splitOn "\n").map (fun l => (l.trimAscii).toString))) else none
    else
      -- Collapse short multi-line single tactics (e.g. `exact (foo \n bar)`) up to 240 chars
      let collapsed := String.intercalate " " ((t.splitOn "\n").map (fun l => (l.trimAscii).toString))
      if collapsed.length <= 240 && !hasSubstr collapsed " · " && !hasSubstr collapsed " | " then
        some collapsed
      else none

private def traceOneFile (baseEnv : Environment) (path : String) : IO Unit := do
  let rawSrc ← IO.FS.readFile path
  let src : String :=
    if rawSrc.startsWith "import JankPrelude\n" then
      (rawSrc.drop 19).toString
    else rawSrc
  -- Find byte offset where real lemmas/checks begin (skip struct `_ite` simp lemmas)
  let startOff : Nat :=
    let p1 := match (src.splitOn "theorem jank_lemma_").head? with
              | some pre => if pre.length < src.length then pre.toUTF8.size else src.toUTF8.size
              | none => src.toUTF8.size
    let p2 := match (src.splitOn "namespace JankCheck").head? with
              | some pre => if pre.length < src.length then pre.toUTF8.size else src.toUTF8.size
              | none => src.toUTF8.size
    Nat.min p1 p2
  let inputCtx := Parser.mkInputContext src path
  let cmdState : Command.State := {
    (Command.mkState baseEnv {} {}) with
    maxRecDepth := 10000,
    infoState := { enabled := true }
  }
  let s ← IO.processCommands inputCtx {} cmdState
  if s.commandState.messages.hasErrors then
    for m in s.commandState.messages.toList do
      if m.severity == .error then
        IO.eprintln s!"ERR {path}: {← m.toString}"
    return
  let trees := s.commandState.infoState.trees
  let ref ← IO.mkRef (#[] : Array (Nat × Nat × String × ContextInfo × TacticInfo))
  for t in trees do
    collectTactics src none t ref
  let items ← ref.get
  let mut seen : Std.HashSet (Nat × Nat) := {}
  for (sb, eb, _kind, ctx, ti) in items do
    if sb < startOff then continue
    if seen.contains (sb, eb) then continue
    seen := seen.insert (sb, eb)
    let rawTac := sliceBytes src sb eb
    let some tac := normalizeTactic rawTac | continue
    let some g0 := ti.goalsBefore.head? | continue
    let goalStr ← ppSingleGoal ctx ti.mctxBefore g0
    if goalStr.isEmpty then continue
    IO.println s!"\{\"file\":\"{jsonEscape path}\",\"pos\":{sb},\"goals_before\":{ti.goalsBefore.length},\"goals_after\":{ti.goalsAfter.length},\"goal\":\"{jsonEscape goalStr}\",\"tactic\":\"{jsonEscape tac}\"}"

unsafe def main (args : List String) : IO Unit := do
  enableInitializersExecution
  initSearchPath (← findSysroot)
  let baseEnv ← importModules #[{ module := `JankPrelude }] {} (trustLevel := 0) (loadExts := true)
  -- Support `--list <file_with_paths>` for batching hundreds of files in one Lean process!
  let paths ← match args with
    | ["--list", listFile] =>
      let txt ← IO.FS.readFile listFile
      pure ((txt.splitOn "\n").map (fun l => (l.trimAscii).toString) |>.filter (fun l => !l.isEmpty))
    | _ => pure args
  for p in paths do
    try
      traceOneFile baseEnv p
    catch e =>
      IO.eprintln s!"TRACE_ERR {p}: {e}"
