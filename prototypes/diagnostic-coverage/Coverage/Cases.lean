import Coverage.Types
open Lean

namespace Coverage

/-- Copy a directory of text files. -/
def copyTree (source target : System.FilePath) : IO Unit := do
  let prefix_ := source.toString ++ "/"
  for path in ← source.walkDir do
    if ← path.isDir then continue
    let [_, relative] := path.toString.splitOn prefix_ | continue
    let destination := target / relative
    if let some parent := destination.parent then IO.FS.createDirAll parent
    IO.FS.writeFile destination (← IO.FS.readFile path)

private def parseCase (fixture : System.FilePath) (json : Json) : IO Case := do
  let field (name : String) : IO String := IO.ofExcept (json.getObjValAs? String name)
  let id ← field "id"
  let file ← field "file"
  let find ← field "find"
  let original ← IO.FS.readFile (fixture / file)
  let pieces := original.splitOn find
  if pieces.length != 2 then
    throw (IO.userError s!"case {id}: `find` must occur exactly once in {file}")
  return {
    id, file, original
    category := ← field "category"
    expectError := (← field "expect") == "error"
    edited := (← field "replace").intercalate pieces }

/-- Load cases.json and pre-compute the edited text of every case. -/
def loadCases (home : System.FilePath) (only : Array String) : IO (Array Case) := do
  let manifest ← IO.ofExcept (Json.parse (← IO.FS.readFile (home / "cases.json")))
  let entries ← IO.ofExcept (manifest.getObjVal? "cases" >>= Json.getArr?)
  let cases ← entries.mapM (parseCase (home / "fixture"))
  return if only.isEmpty then cases else cases.filter (only.contains ·.id)

end Coverage
