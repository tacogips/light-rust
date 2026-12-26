import Coverage.Types
open Lean Lean.JsonRpc

/-! Minimal LSP client over stdio: requests, notifications and timestamped inbound messages. -/
namespace Coverage

structure Inbound where
  atNanos : Nat
  message : JsonRpc.Message

structure Notice where
  atNanos : Nat
  method : String
  params : Json

structure Reply where
  atNanos : Nat
  /-- `none` when the server answered with an error. -/
  result : Option Json

structure Client where
  toServer : IO.FS.Stream
  inbox : IO.Ref (Array Inbound)
  closed : IO.Ref Bool
  nextId : IO.Ref Nat
  notices : IO.Ref (Array Notice)
  replies : IO.Ref (Array (Nat × Reply))
  kill : IO Unit

private partial def readLoop (fromServer : IO.FS.Stream) (inbox : IO.Ref (Array Inbound))
    (closed : IO.Ref Bool) : IO Unit := do
  let ok ← try
      let message ← fromServer.readLspMessage
      let now ← IO.monoNanosNow
      inbox.modify (·.push { atNanos := now, message })
      pure true
    catch _ => pure false
  if ok then readLoop fromServer inbox closed else closed.set true

def Client.spawn (cmd : String) (cwd : System.FilePath)
    (env : ToolEnv) : IO Client := do
  let (cmd, args) := isolated env cmd #[]
  let child ← IO.Process.spawn {
    cmd, args, cwd := some cwd,
    stdin := .piped, stdout := .piped, stderr := .null }
  let inbox ← IO.mkRef #[]
  let closed ← IO.mkRef false
  let _ ← IO.asTask (prio := .dedicated)
    (readLoop (IO.FS.Stream.ofHandle child.stdout) inbox closed)
  return {
    toServer := IO.FS.Stream.ofHandle child.stdin, inbox, closed
    nextId := ← IO.mkRef 1, notices := ← IO.mkRef #[], replies := ← IO.mkRef #[]
    kill := do child.kill; discard child.wait }

private def structured (params : Json) : Option Json.Structured :=
  match params with
  | .obj fields => some (.obj fields)
  | .arr items => some (.arr items)
  | _ => none

private def replyToServer (method : String) (params? : Option Json.Structured) : Json :=
  match method, params? with
  | "workspace/configuration", some (Json.Structured.obj fields) =>
    match (Json.obj fields).getObjVal? "items" >>= Json.getArr? with
    | .ok items => Json.arr (items.map fun _ => Json.null)
    | .error _ => Json.null
  | _, _ => Json.null

/-- Drain everything the reader thread has received so far. -/
def Client.pump (c : Client) : IO Unit := do
  let batch ← c.inbox.modifyGet fun pending => (pending, #[])
  for inbound in batch do
    match inbound.message with
    | .request id method params? =>
      c.toServer.writeLspMessage (.response id (replyToServer method params?))
    | .notification method params? =>
      let params := match params? with
        | some (Json.Structured.obj fields) => Json.obj fields
        | some (Json.Structured.arr items) => Json.arr items
        | none => Json.null
      c.notices.modify (·.push { atNanos := inbound.atNanos, method, params })
    | .response (.num id) result =>
      c.replies.modify (·.push (id.mantissa.toNat, { atNanos := inbound.atNanos, result := some result }))
    | .responseError (.num id) .. =>
      c.replies.modify (·.push (id.mantissa.toNat, { atNanos := inbound.atNanos, result := none }))
    | _ => pure ()

/-- Pump until `done` holds. Returns false on timeout. -/
partial def Client.waitUntil (c : Client) (done : IO Bool) (timeoutMs : Nat) : IO Bool := do
  let deadline := (← IO.monoMsNow) + timeoutMs
  let rec loop : IO Bool := do
    c.pump
    if ← done then return true
    if ← c.closed.get then throw (IO.userError "language server closed the connection")
    if (← IO.monoMsNow) ≥ deadline then return false
    IO.sleep 2
    loop
  loop

def Client.notify (c : Client) (method : String) (params : Json) : IO Nat := do
  c.toServer.writeLspMessage (.notification method (structured params))
  IO.monoNanosNow

def Client.send (c : Client) (method : String) (params : Json) : IO Nat := do
  let id ← c.nextId.modifyGet fun n => (n, n + 1)
  c.toServer.writeLspMessage (.request (.num id) method (structured params))
  return id

def Client.await (c : Client) (id : Nat) (timeoutMs : Nat) : IO (Option Reply) := do
  let find : IO (Option Reply) := do
    return (← c.replies.get).findSome? fun (replyId, reply) =>
      if replyId = id then some reply else none
  discard <| c.waitUntil (return (← find).isSome) timeoutMs
  find

end Coverage
