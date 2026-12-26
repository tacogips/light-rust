import Coverage.Types
open Lean

/-! One-shot probes: each starts a fresh process against the files on disk. -/
namespace Coverage

def edition := "2024"
def crateName := "lr_fixture"
def groundTruth := "cargo_check_all_targets"

structure Tools where
  stableBin : System.FilePath
  nightlyBin : Option System.FilePath
  rustAnalyzer : String
  env : ToolEnv
  crate : System.FilePath
  scratch : System.FilePath

abbrev Probe := Tools → String → IO ProbeOutcome

private def launch (t : Tools) (cmd : System.FilePath) (args : Array String)
    (input? : Option String := none) : IO (IO.Process.Output × Nat) := do
  let started ← IO.monoMsNow
  let (cmd, args) := isolated t.env cmd.toString args
  let output ← IO.Process.output { cmd, args, cwd := some t.crate } input?
  return (output, (← IO.monoMsNow) - started)

private def byExit (run : IO.Process.Output × Nat) : ProbeOutcome :=
  { detected := run.1.exitCode != 0, ms := run.2, exitCode := run.1.exitCode.toNat }

private def dedup (values : Array String) : Array String :=
  (values.foldl (fun seen value => if seen.contains value then seen else seen.push value) #[]).qsort (· < ·)

def rustfmtStdin : Probe := fun t file => do
  let source ← IO.FS.readFile (t.crate / file)
  return byExit (← launch t (t.stableBin / "rustfmt") #["--edition", edition, "--emit", "stdout"] source)

def parseFile (toolchain : System.FilePath) : Probe := fun t file => do
  return byExit (← launch t (toolchain / "rustc") #[s!"--edition={edition}", "-Zparse-crate-root-only", file])

/-- Compile the library root directly with a reduced emission list. -/
def rustcLib (toolchain : System.FilePath) (extra : Array String) : Probe := fun t _ => do
  let outDir := t.scratch / "rustc-out"
  IO.FS.createDirAll outDir
  return byExit (← launch t (toolchain / "rustc") (#[s!"--edition={edition}", "--crate-type=lib",
    s!"--crate-name={crateName}", "--out-dir", outDir.toString] ++ extra ++ #["src/lib.rs"]))

def cargoCheck (selection : Array String) : Probe := fun t _ => do
  let run ← launch t (t.stableBin / "cargo")
    (#["check", "--quiet", "--message-format=json"] ++ selection)
  let mut codes := #[]
  let mut files := #[]
  for line in run.1.stdout.splitOn "\n" do
    let .ok record := Json.parse line | continue
    let message := record.getObjValD "message"
    if (record.getObjValAs? String "reason").toOption != some "compiler-message" then continue
    if (message.getObjValAs? String "level").toOption != some "error" then continue
    match message.getObjValD "code" |>.getObjValAs? String "code" with
    | .ok code => codes := codes.push code
    | .error _ =>
      let text := (message.getObjValAs? String "message").toOption.getD ""
      if !text.startsWith "aborting due to" then codes := codes.push "syntax"
    for span in (message.getObjValD "spans").getArr?.toOption.getD #[] do
      if (span.getObjValAs? Bool "is_primary").toOption == some true then
        files := files.push ((span.getObjValAs? String "file_name").toOption.getD "?")
  return { byExit run with codes := dedup codes, files := dedup files }

/-- `rust-analyzer diagnostics`: load the project once and print native findings. -/
def raBatch : Probe := fun t _ => do
  let run ← launch t t.rustAnalyzer #["diagnostics", "."]
  let root := (← IO.FS.realPath t.crate).toString ++ "/"
  let mut codes := #[]
  let mut files := #[]
  for segment in ((run.1.stdout ++ run.1.stderr).replace "\r" "\n").splitOn "\n" do
    match segment.splitOn ": Error " with
    | [location, finding] =>
      files := files.push (((location.splitOn "file ").getLast?.getD "?").replace root "")
      codes := codes.push (((finding.splitOn "(\"").getD 1 "?").splitOn "\"").head!
    | _ => pure ()
  return { detected := !codes.isEmpty, ms := run.2, exitCode := run.1.exitCode.toNat
           codes := dedup codes, files := dedup files }

/-- Probes in report order. The ground truth runs last. -/
def probes (t : Tools) : Array (String × Probe) :=
  let nightly (name : String) (probe : System.FilePath → Probe) :=
    match t.nightlyBin with
    | some bin => #[(name, probe bin)]
    | none => #[]
  #[("rustfmt_stdin", rustfmtStdin)]
    ++ nightly "nightly_parse_file" parseFile
    ++ #[("rustc_dep_info", rustcLib t.stableBin #["--emit=dep-info"])]
    ++ nightly "nightly_no_analysis" (rustcLib · #["-Zno-analysis", "--emit=metadata"])
    ++ #[("cargo_check_lib", cargoCheck #["--lib"]),
         ("ra_batch", raBatch),
         (groundTruth, cargoCheck #["--all-targets"])]

end Coverage
