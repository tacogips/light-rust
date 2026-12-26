import Coverage.Cases
import Coverage.Probes
import Coverage.Report
open Coverage

/-!
Compare what each fast-feedback probe detects against `cargo check`.

Copies the fixture crate into a disposable directory, applies each edit from
cases.json, and records the verdict of every probe. See README.md.
-/

structure Options where
  stableBin : System.FilePath := ""
  nightlyBin : Option System.FilePath := none
  rustAnalyzer : String := ""
  home : System.FilePath := "."
  only : Array String := #[]
  quietMs : Nat := 750
  waitMs : Nat := 8000
  keepWorkdir : Bool := false

def usage := "usage: coverage --stable-bin DIR --rust-analyzer PATH [--nightly-bin DIR] [--home DIR]
                [--only ID,ID] [--quiet-ms N] [--wait-ms N] [--keep-workdir]"

def parseOptions : List String → Options → Except String Options
  | [], options =>
    if options.stableBin.toString.isEmpty || options.rustAnalyzer.isEmpty then .error usage
    else .ok options
  | "--stable-bin" :: value :: rest, o => parseOptions rest { o with stableBin := value }
  | "--nightly-bin" :: value :: rest, o => parseOptions rest { o with nightlyBin := some value }
  | "--rust-analyzer" :: value :: rest, o => parseOptions rest { o with rustAnalyzer := value }
  | "--home" :: value :: rest, o => parseOptions rest { o with home := value }
  | "--only" :: value :: rest, o => parseOptions rest { o with only := (value.splitOn ",").toArray }
  | "--quiet-ms" :: value :: rest, o => parseOptions rest { o with quietMs := value.toNat! }
  | "--wait-ms" :: value :: rest, o => parseOptions rest { o with waitMs := value.toNat! }
  | "--keep-workdir" :: rest, o => parseOptions rest { o with keepWorkdir := true }
  | _, _ => .error usage

def say (line : String) : IO Unit := do
  IO.println line
  (← IO.getStdout).flush

/-- A small explicit environment so user-level wrappers and caches do not leak in. -/
def toolEnv (options : Options) (work : System.FilePath) : IO ToolEnv := do
  return #[
    ("PATH", s!"{options.stableBin}:/usr/bin:/bin"),
    ("HOME", (← IO.getEnv "HOME").getD ""),
    ("RUSTC_WRAPPER", ""),
    ("CARGO_TARGET_DIR", (work / "target").toString),
    ("CARGO_BUILD_BUILD_DIR", (work / "build").toString),
    ("CARGO_TERM_COLOR", "never"),
    ("CARGO_NET_OFFLINE", "true")]

def firstLine (cmd : String) (args : Array String) : IO String := do
  try
    let output ← IO.Process.output { cmd, args }
    return ((output.stdout ++ output.stderr).splitOn "\n").head!
  catch _ => return "unavailable"

def describeEnvironment (options : Options) (phase : String) : IO (Array (String × String)) := do
  let load ← firstLine "/usr/sbin/sysctl" #["-n", "vm.loadavg"]
  if phase == "end" then return #[("Load average at end", load)]
  let nightly ← match options.nightlyBin with
    | some bin => firstLine (bin / "rustc").toString #["--version"]
    | none => pure "not used"
  return #[
    ("Recorded", ← firstLine "/bin/date" #["+%Y-%m-%dT%H:%M:%S%z"]),
    ("Host", ← firstLine "/usr/bin/uname" #["-srm"]),
    ("Toolchain", ← firstLine (options.stableBin / "rustc").toString #["--version"]),
    ("Cargo", ← firstLine (options.stableBin / "cargo").toString #["--version"]),
    ("Nightly", nightly),
    ("rust-analyzer", ← firstLine options.rustAnalyzer #["--version"]),
    ("Push quiet window", s!"{options.quietMs} ms"),
    ("Wait for an answer", s!"{options.waitMs} ms"),
    ("Load average at start", load)]

def runBatch (tools : Tools) (cases : Array Case) : IO (Array CaseRun) := do
  let available := probes tools
  for (name, probe) in available do
    if (← probe tools "src/lib.rs").detected then
      throw (IO.userError s!"the unmodified fixture is not clean for {name}")
  cases.mapM fun case => do
    IO.FS.writeFile (tools.crate / case.file) case.edited
    let outcomes ← try
        available.mapM fun (name, probe) => do pure (name, ← probe tools case.file)
      finally
        IO.FS.writeFile (tools.crate / case.file) case.original
    let marks := outcomes.toList.map fun (name, outcome) =>
      s!"{name}={if outcome.detected then "E" else "."}"
    say s!"batch {case.id}: {" ".intercalate marks}"
    return { case, probes := outcomes }

def burstFile := "src/report.rs"

/-- Rapid successive edits: the last revision sent must be the one reported. -/
def runBursts (session : Session) (cases : Array Case) : IO (Array Burst) := do
  let text (id : String) : Option String :=
    (cases.find? fun case => case.id == id && case.file == burstFile).map (·.edited)
  let some brokenA := text "wrong-argument-type" | return #[]
  let some brokenB := text "missing-method" | return #[]
  let some valid := text "control-macro-args" | return #[]
  let some original := (cases.find? (·.file == burstFile)).map (·.original) | return #[]
  -- Both bursts end on a state every semantic session can judge, so a wrong final state
  -- means a stale answer and not a coverage gap.
  let endsBroken ← session.edits burstFile #[valid, brokenB, valid, brokenA]
  let endsClean ← session.edits burstFile #[brokenA, valid, brokenB, original]
  return #[{ name := "ends-broken", expectErrors := true, observation := endsBroken },
           { name := "ends-clean", expectErrors := false, observation := endsClean }]

def runResident (config : SessionConfig) (cases : Array Case) : IO ResidentRun := do
  let (session, startup) ← Session.start config
  try
    say s!"resident {config.label}: ready after {startup.coldStartMs} ms"
    let edits ← cases.mapM fun case => do
      let edit ← session.edit case.file case.edited
      let revert ← session.edit case.file case.original
      say s!"resident {config.label} {case.id}: verdict={edit.verdict.label} detected={edit.detected} answer={edit.evidenceMs} ms"
      pure { caseId := case.id, edit, revert : EditRun }
    return { label := config.label, startup, edits, bursts := ← runBursts session cases }
  finally
    session.close

def run (options : Options) : IO Unit := do
  let home ← IO.FS.realPath options.home
  let cases ← loadCases home options.only
  let work ← IO.FS.realPath (← IO.FS.createTempDir)
  let env ← toolEnv options work
  try
    let mut environment ← describeEnvironment options "start"
    copyTree (home / "fixture") (work / "batch")
    let tools : Tools := {
      stableBin := options.stableBin, nightlyBin := options.nightlyBin
      rustAnalyzer := options.rustAnalyzer, env, crate := work / "batch", scratch := work }
    let caseRuns ← runBatch tools cases
    let mut residents := #[]
    for (label, delivery, experimental) in
        [("push", Delivery.push, false), ("pull", .pull, false), ("pull, experimental", .pull, true)] do
      let root := work / s!"resident-{residents.size}"
      copyTree (home / "fixture") root
      residents := residents.push (← runResident {
        label, delivery, experimental, root, env, rustAnalyzer := options.rustAnalyzer
        quietMs := options.quietMs, waitMs := options.waitMs } cases)
    environment := environment ++ (← describeEnvironment options "end")
    let record : Run := { environment, cases := caseRuns, residents }
    IO.FS.createDirAll (home / "results")
    IO.FS.writeFile (home / "results" / "latest.json") (record.toJson.pretty ++ "\n")
    IO.FS.writeFile (home / "results" / "latest.md") (render record)
    say s!"wrote {home / "results" / "latest.md"}"
  finally
    if options.keepWorkdir then say s!"workdir kept at {work}" else IO.FS.removeDirAll work

def main (args : List String) : IO UInt32 := do
  match parseOptions args {} with
  | .error message => IO.eprintln message; return 2
  | .ok options => run options; return 0
