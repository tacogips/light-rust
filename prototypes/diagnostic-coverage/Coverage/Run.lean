import Coverage.Types
import Coverage.Resident
import Coverage.Verdict
open Lean

/-! The record of one harness run and its JSON form. -/
namespace Coverage

structure CaseRun where
  case : Case
  probes : Array (String × ProbeOutcome)

structure EditRun where
  caseId : String
  edit : Observation
  revert : Observation

structure Burst where
  name : String
  expectErrors : Bool
  observation : Observation

structure ResidentRun where
  label : String
  startup : Startup
  edits : Array EditRun
  bursts : Array Burst

structure Run where
  environment : Array (String × String)
  cases : Array CaseRun
  residents : Array ResidentRun

def CaseRun.outcome? (run : CaseRun) (probe : String) : Option ProbeOutcome :=
  (run.probes.find? (·.1 == probe)).map (·.2)

/-- The contract verdict for the edited file of one observation. -/
def Observation.verdict (o : Observation) : Verdict :=
  Coverage.verdict {
    requested := o.revision, answered := o.answeredRevision, errorCount := o.editedFileErrors.size }

def Run.toJson (run : Run) : Json :=
  Json.mkObj [
    ("environment", Json.mkObj (run.environment.toList.map fun (key, value) => (key, Json.str value))),
    ("cases", Json.arr <| run.cases.map fun caseRun => Json.mkObj [
      ("id", caseRun.case.id), ("category", caseRun.case.category), ("file", caseRun.case.file),
      ("expect", if caseRun.case.expectError then "error" else "ok"),
      ("probes", Json.mkObj (caseRun.probes.toList.map fun (name, outcome) => (name, Lean.toJson outcome)))]),
    ("resident", Json.mkObj <| run.residents.toList.map fun resident => (resident.label, Json.mkObj [
      ("startup", Lean.toJson resident.startup),
      ("edits", Json.mkObj <| resident.edits.toList.map fun editRun => (editRun.caseId, Json.mkObj [
        ("verdict", editRun.edit.verdict.label),
        ("edit", Lean.toJson editRun.edit), ("revert", Lean.toJson editRun.revert)])),
      ("bursts", Json.mkObj <| resident.bursts.toList.map fun burst => (burst.name, Json.mkObj [
        ("expect_errors", burst.expectErrors),
        ("observation", Lean.toJson burst.observation)]))]))]

end Coverage
