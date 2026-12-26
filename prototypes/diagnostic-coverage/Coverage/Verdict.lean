/-!
The response contract from `design-docs/specs/command.md`, as a checked rule.

A fast check may only report `clean` when the evidence is tied to the revision
the caller asked about. Silence, a timeout or an answer for another revision is
`incomplete`, never `clean`.
-/
namespace Coverage

inductive Verdict where
  | clean
  | errors
  | incomplete
  deriving DecidableEq, Repr

structure Evidence where
  /-- Revision of the edited document the caller asked about. -/
  requested : Nat
  /-- Revision the server tied its answer to, if it answered at all. -/
  answered : Option Nat
  /-- Error-severity findings in that answer. -/
  errorCount : Nat

def verdict (e : Evidence) : Verdict :=
  match e.answered with
  | none => .incomplete
  | some revision =>
    if revision = e.requested then
      if e.errorCount = 0 then .clean else .errors
    else .incomplete

/-- Exit codes proposed in the command design. -/
def Verdict.exitCode : Verdict → Nat
  | .clean => 0
  | .errors => 1
  | .incomplete => 3

def Verdict.label : Verdict → String
  | .clean => "clean"
  | .errors => "errors"
  | .incomplete => "incomplete"

/-- No answer can never be read as success. -/
theorem silence_is_incomplete (requested errorCount : Nat) :
    verdict { requested, answered := none, errorCount } = .incomplete := rfl

/-- A clean verdict implies an answer for exactly the requested revision with no errors. -/
theorem clean_needs_matching_evidence (e : Evidence) (h : verdict e = .clean) :
    e.answered = some e.requested ∧ e.errorCount = 0 := by
  unfold verdict at h
  split at h
  · contradiction
  · split at h
    · split at h
      · simp_all
      · contradiction
    · contradiction

/-- An answer for any other revision is incomplete, whatever it contains. -/
theorem stale_is_incomplete (e : Evidence) (revision : Nat)
    (answered : e.answered = some revision) (stale : revision ≠ e.requested) :
    verdict e = .incomplete := by
  simp [verdict, answered, stale]

/-- Exit code 0 is reserved for the clean verdict. -/
theorem exit_zero_iff_clean (v : Verdict) : v.exitCode = 0 ↔ v = .clean := by
  cases v <;> simp [Verdict.exitCode]

end Coverage
