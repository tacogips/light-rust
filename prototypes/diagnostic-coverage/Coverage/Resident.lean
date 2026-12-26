import Coverage.Lsp
import Coverage.Types
open Lean

/-!
A resident rust-analyzer session for one workspace with every source file open.

Edits are sent as in-memory overlays (`didChange`). Nothing is written to disk and
flycheck (`cargo check` on save) is disabled, so every finding is native.
-/
namespace Coverage

/-- How diagnostics reach the client. rust-analyzer stops pushing once the client
advertises pull support, so the two are separate sessions. -/
inductive Delivery where
  | push
  | pull
  deriving BEq

structure SessionConfig where
  label : String
  rustAnalyzer : String
  root : System.FilePath
  env : ToolEnv
  delivery : Delivery
  experimental : Bool
  /-- Silence that ends the observation window in push mode. -/
  quietMs : Nat
  /-- How long to wait for an answer tied to the edited revision. -/
  waitMs : Nat

structure PublishEvent where
  atNanos : Nat
  uri : String
  version : Option Nat
  errors : Array String

structure Startup where
  ready : Bool
  coldStartMs : Nat
  pullAdvertised : Bool
  baselineErrors : Array FileErrors
  deriving ToJson, Inhabited

structure Session where
  config : SessionConfig
  client : Client
  rootUri : String
  files : Array String
  versions : IO.Ref (List (String × Nat))
  events : IO.Ref (Array PublishEvent)
  consumed : IO.Ref Nat
  quiescent : IO.Ref Bool

private def errorCodes (diagnostics : Json) : Array String :=
  match diagnostics.getArr? with
  | .error _ => #[]
  | .ok items =>
    let codes := items.filterMap fun diagnostic =>
      match diagnostic.getObjVal? "severity" >>= Json.getNat? with
      | .ok 1 => some <| match diagnostic.getObjVal? "code" with
        | .ok (.str code) => code
        | .ok other => other.compress
        | .error _ => "?"
      | _ => none
    codes.qsort (· < ·)

namespace Session

def uriOf (s : Session) (file : String) : String := s.rootUri ++ "/" ++ file

/-- Fold newly received notifications into the session state. -/
def sync (s : Session) : IO Unit := do
  s.client.pump
  let notices ← s.client.notices.get
  let trace := (← IO.getEnv "COVERAGE_TRACE").isSome
  for notice in notices.extract (← s.consumed.get) notices.size do
    if trace then IO.eprintln s!"[{s.config.label}] {notice.method} {(notice.params.compress.take 160)}"
    if notice.method == "textDocument/publishDiagnostics" then
      s.events.modify (·.push {
        atNanos := notice.atNanos
        uri := (notice.params.getObjValAs? String "uri").toOption.getD ""
        version := (notice.params.getObjVal? "version" >>= Json.getNat?).toOption
        errors := errorCodes (notice.params.getObjValD "diagnostics") })
    else if notice.method == "experimental/serverStatus" then
      let quiescent := (notice.params.getObjValAs? Bool "quiescent").toOption.getD false
      let health := (notice.params.getObjValAs? String "health").toOption.getD ""
      s.quiescent.set (quiescent && health == "ok")
  s.consumed.set notices.size

def waitFor (s : Session) (done : IO Bool) (timeoutMs : Nat) : IO Bool :=
  s.client.waitUntil (do s.sync; done) timeoutMs

/-- Wait until no diagnostics have been published for `quietMs`. -/
partial def waitQuiet (s : Session) (quietMs : Nat) (maxMs : Nat := 15000) : IO Unit := do
  let deadline := (← IO.monoMsNow) + maxMs
  let rec loop : IO Unit := do
    let before := (← s.events.get).size
    let grew ← s.waitFor (return (← s.events.get).size > before) quietMs
    if grew && (← IO.monoMsNow) < deadline then loop
  loop

/-- Latest pushed errors per file. -/
def pushedErrors (s : Session) : IO (Array FileErrors) := do
  let events ← s.events.get
  return s.files.filterMap fun file =>
    match events.findRev? (·.uri == s.uriOf file) with
    | some event => if event.errors.isEmpty then none else some { file, codes := event.errors }
    | none => none

private def change (s : Session) (file text : String) : IO (Nat × Nat) := do
  let version := ((← s.versions.get).lookup file).getD 1 + 1
  s.versions.modify fun known => (file, version) :: known.filter (·.1 != file)
  let sentAt ← s.client.notify "textDocument/didChange" (Json.mkObj [
    ("textDocument", Json.mkObj [("uri", s.uriOf file), ("version", toJson version)]),
    ("contentChanges", Json.arr #[Json.mkObj [("text", text)]])])
  return (version, sentAt)

private def observePush (s : Session) (file : String) (version sentAt firstEvent : Nat) :
    IO Observation := do
  let uri := s.uriOf file
  let window : IO (Array PublishEvent) := do
    let events ← s.events.get
    return events.extract firstEvent events.size
  let tagged : IO (Option PublishEvent) := do
    return (← window).find? fun event => event.uri == uri && event.version == some version
  discard <| s.waitFor (return (← tagged).isSome) s.config.waitMs
  s.waitQuiet s.config.quietMs
  let window ← window
  let forFile := window.filter (·.uri == uri)
  return {
    revision := version
    answeredRevision := forFile.back?.bind (·.version)
    evidenceMs := (← tagged).map fun event => elapsedMs sentAt event.atNanos
    settleMs := window.back?.map fun event => elapsedMs sentAt event.atNanos
    errors := ← s.pushedErrors
    editedFileErrors := (forFile.back?.map (·.errors)).getD #[]
    publishedRevisions := forFile.filterMap (·.version) }

/-- Ask for every open file. The requests follow the edit on the same connection, so each
answer describes a state that includes it. -/
private def observePull (s : Session) (file : String) (version sentAt : Nat) :
    IO Observation := do
  let pending ← s.files.mapM fun open_ => do
    let id ← s.client.send "textDocument/diagnostic"
      (Json.mkObj [("textDocument", Json.mkObj [("uri", s.uriOf open_)])])
    pure (open_, id)
  let mut observation : Observation := {
    revision := version, answeredRevision := none, evidenceMs := none, settleMs := none
    errors := #[], editedFileErrors := #[] }
  for (open_, id) in pending do
    match ← s.client.await id s.config.waitMs with
    | some { atNanos, result := some result } =>
      let codes := errorCodes (result.getObjValD "items")
      let ms := elapsedMs sentAt atNanos
      if !codes.isEmpty then
        observation := { observation with errors := observation.errors.push { file := open_, codes } }
      observation := { observation with settleMs := some (max ms (observation.settleMs.getD 0)) }
      if open_ == file then
        observation := { observation with
          answeredRevision := some version, evidenceMs := some ms, editedFileErrors := codes }
    | _ => observation := { observation with unanswered := observation.unanswered.push open_ }
  return observation

/-- Send the edits back to back, then observe what is reported for the last one. -/
def edits (s : Session) (file : String) (texts : Array String) : IO Observation := do
  s.sync
  let firstEvent := (← s.events.get).size
  let mut last := (0, 0)
  for text in texts do
    last ← s.change file text
  match s.config.delivery with
  | .push => s.observePush file last.1 last.2 firstEvent
  | .pull => s.observePull file last.1 last.2

def edit (s : Session) (file text : String) : IO Observation := s.edits file #[text]

def start (config : SessionConfig) : IO (Session × Startup) := do
  let root ← IO.FS.realPath config.root
  let rootUri := "file://" ++ root.toString
  let startedMs ← IO.monoMsNow
  let client ← Client.spawn config.rustAnalyzer root config.env
  let pullCapability := if config.delivery == .pull then
    [("diagnostic", Json.mkObj [("dynamicRegistration", false)])] else []
  let handshake ← client.send "initialize" (Json.mkObj [
    ("processId", Json.null),
    ("rootUri", rootUri),
    ("capabilities", Json.mkObj [
      ("textDocument", Json.mkObj
        (("publishDiagnostics", Json.mkObj [("versionSupport", true)]) :: pullCapability)),
      ("window", Json.mkObj [("workDoneProgress", true)]),
      ("experimental", Json.mkObj [("serverStatusNotification", true)])]),
    ("initializationOptions", Json.mkObj [
      ("checkOnSave", false),
      ("diagnostics", Json.mkObj [("experimental", Json.mkObj [("enable", config.experimental)])])])])
  let some { result := some initialized, .. } ← client.await handshake 300000
    | throw (IO.userError "rust-analyzer did not answer initialize")
  discard <| client.notify "initialized" (Json.mkObj [])
  let sources := (← (root / "src").walkDir).filter (·.extension == some "rs")
  let files := (sources.map fun path =>
    match path.toString.splitOn (root.toString ++ "/") with
    | [_, relative] => relative
    | _ => path.toString).qsort (· < ·)
  let session : Session := {
    config, client, rootUri, files
    versions := ← IO.mkRef (files.toList.map (·, 1))
    events := ← IO.mkRef #[], consumed := ← IO.mkRef 0, quiescent := ← IO.mkRef false }
  let ready ← session.waitFor session.quiescent.get 300000
  for file in files do
    discard <| client.notify "textDocument/didOpen" (Json.mkObj [("textDocument", Json.mkObj [
      ("uri", session.uriOf file), ("languageId", "rust"), ("version", toJson 1),
      ("text", ← IO.FS.readFile (root / file))])])
  let baselineErrors ← match config.delivery with
    | .push => do session.waitQuiet (max config.quietMs 1000); session.pushedErrors
    | .pull => do pure (← session.observePull files[0]! 1 (← IO.monoNanosNow)).errors
  let capabilities := initialized.getObjValD "capabilities"
  return (session, {
    ready, baselineErrors
    coldStartMs := (← IO.monoMsNow) - startedMs
    pullAdvertised := (capabilities.getObjVal? "diagnosticProvider").toOption.isSome })

def close (s : Session) : IO Unit := s.client.kill

end Session
end Coverage
