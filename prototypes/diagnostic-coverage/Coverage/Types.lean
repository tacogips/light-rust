import Lean
open Lean

namespace Coverage

/-- One find/replace edit applied to the fixture crate. -/
structure Case where
  id : String
  category : String
  file : String
  expectError : Bool
  original : String
  edited : String

/-- Result of a one-shot probe process. -/
structure ProbeOutcome where
  detected : Bool
  ms : Nat
  exitCode : Nat
  codes : Array String := #[]
  files : Array String := #[]
  deriving ToJson, Inhabited

structure FileErrors where
  file : String
  codes : Array String
  deriving ToJson, Inhabited

/-- What a resident session reported for one edit. -/
structure Observation where
  /-- Revision of the edited document after the edit. -/
  revision : Nat
  /-- Revision the server tied its answer for the edited file to. -/
  answeredRevision : Option Nat
  /-- Time until that answer arrived. -/
  evidenceMs : Option Nat
  /-- Time until the last answer for any file arrived. -/
  settleMs : Option Nat
  /-- Error codes per file once the session settled. -/
  errors : Array FileErrors
  /-- Error codes reported for the edited file itself. -/
  editedFileErrors : Array String
  /-- Revisions of the edited file the server published, in order (push only). -/
  publishedRevisions : Array Nat := #[]
  /-- Open files the server did not answer for (pull only). -/
  unanswered : Array String := #[]
  deriving ToJson, Inhabited

def Observation.detected (o : Observation) : Bool := !o.errors.isEmpty

/-- Explicit child environment as `NAME=value` pairs. -/
abbrev ToolEnv := Array (String × String)

/-- Command line that runs `cmd` with exactly `env`. `IO.Process.spawn` with
`inheritEnv := false` crashed every child on the tested macOS Lean build, so the
environment is cleared with `/usr/bin/env -i` instead. -/
def isolated (env : ToolEnv) (cmd : String) (args : Array String) : String × Array String :=
  ("/usr/bin/env", #["-i"] ++ env.map (fun (name, value) => s!"{name}={value}") ++ #[cmd] ++ args)

def elapsedMs (startNanos endNanos : Nat) : Nat := (endNanos - startNanos) / 1000000

def median (values : Array Nat) : Option Nat :=
  let sorted := values.qsort (· < ·)
  if sorted.isEmpty then none else some sorted[sorted.size / 2]!

def percentile95 (values : Array Nat) : Option Nat :=
  let sorted := values.qsort (· < ·)
  if sorted.isEmpty then none else some sorted[(sorted.size * 95 + 99) / 100 - 1]!

end Coverage
