import Std.Http
import Std.Async.Signal

/-!
Local-only preview server. Uses Lean's standard library, with portable source
metadata polling rather than an external watcher. No reload code is written to
the generated site: the small browser hook is added to HTTP responses only.
-/

open System Std.Http Std.Async

namespace JcbDev

def usage := "Usage: nix run .#dev -- [--port PORT] [--drafts]\nRun from the site repository root. Default: http://127.0.0.1:8000"

def log (text : String) : IO Unit := do
  let stdout ← IO.getStdout
  stdout.putStrLn text
  stdout.flush

structure Preview where
  directory : Option FilePath := none
  epoch : Nat
  generation : Nat := 0

def Preview.version (preview : Preview) : String :=
  s!"{preview.epoch}:{preview.generation}"

def reloadHook (version : String) : String :=
  "<script data-jcb-dev>setInterval(async()=>{try{" ++
  "const r=await fetch('/__jcb_dev/version',{cache:'no-store'});" ++
  "if(r.ok&&await r.text()!=='" ++ version ++ "')location.reload()" ++
  "}catch{}},750)</script>"

def mimeType (file : FilePath) : String :=
  match file.extension.getD "" |>.toLower with
  | "html" => "text/html; charset=utf-8"
  | "css" => "text/css; charset=utf-8"
  | "js" | "mjs" => "text/javascript; charset=utf-8"
  | "wasm" => "application/wasm"
  | "json" | "map" => "application/json"
  | "xml" => "application/xml"
  | "svg" => "image/svg+xml"
  | "png" => "image/png"
  | "jpg" | "jpeg" => "image/jpeg"
  | "gif" => "image/gif"
  | "webp" => "image/webp"
  | "avif" => "image/avif"
  | "ico" => "image/x-icon"
  | "woff" => "font/woff"
  | "woff2" => "font/woff2"
  | "ttf" => "font/ttf"
  | "pdf" => "application/pdf"
  | "txt" | "hs" | "rs" | "ml" | "mli" | "lean" => "text/plain; charset=utf-8"
  | _ => "application/octet-stream"

structure Reply where
  status : Status := .ok
  mime : String := "text/plain; charset=utf-8"
  body : ByteArray := .empty
  location : Option String := none

def message (status : Status) (text : String) : Reply :=
  { status, body := text.toUTF8 }

def readPreview (preview : Preview) (request : Request.Head) : IO Reply := do
  if request.method != .get && request.method != .head then
    return message .methodNotAllowed "Only GET and HEAD are supported."
  let route := request.uri.path
  if toString route == "/__jcb_dev/version" then
    return message .ok preview.version

  let mut relative : FilePath := "."
  for encoded in route.segments do
    let some segment := encoded.decode | return message .badRequest "Invalid path."
    if segment.startsWith "." || segment.contains '/' ||
        segment.contains '\\' || segment.contains '\x00' then
      return message .forbidden "Forbidden."
    if !segment.isEmpty then relative := relative / segment

  let some root := preview.directory | return {
    status := .serviceUnavailable
    mime := "text/html; charset=utf-8"
    body := ("<!doctype html><html><head><title>jcburnham.com preview</title></head>" ++
      "<body><p>Waiting for a successful build. See the terminal for details.</p>" ++
      reloadHook preview.version ++ "</body></html>").toUTF8
  }
  try
    let mut file := root / relative
    if ← file.isDir then
      if !(toString route).endsWith "/" then
        let query := toString request.uri.query
        let location := toString route ++ "/" ++ query
        return { status := .permanentRedirect, location := some location }
      file := file / "index.html"
    file ← IO.FS.realPath file
    if !(root.components.isPrefixOf file.components) then
      return message .forbidden "Forbidden."
    if (← file.metadata).type != .file then
      return message .notFound "Not found."
    let mut body ← IO.FS.readBinFile file
    if file.extension == some "html" then
      let html := String.fromUTF8! body
      body := (html.replace "</body>" (reloadHook preview.version ++ "</body>")).toUTF8
    return { mime := mimeType file, body }
  catch error =>
    if error matches .noFileOrDirectory .. then
      return message .notFound "Not found."
    else
      IO.eprintln s!"[jcburnham.com] Could not serve {relative}: {error}"
      return message .internalServerError "Could not read this file."

structure PreviewHandler where
  preview : Std.Mutex Preview

instance : Server.Handler PreviewHandler where
  ResponseBody := Body.Full
  onRequest handler request := do
    let reply ← (show IO Reply from handler.preview.atomically do
      readPreview (← get) request.line)
    let now := Std.Time.DateTime.ofTimestamp (← Std.Time.Timestamp.now) .UTC
    let mut response := Response.new |>.status reply.status
      |>.header! "Content-Type" reply.mime
      |>.header! "Cache-Control" "no-store"
      |>.header! "X-Content-Type-Options" "nosniff"
      |>.header! "Date" (now.toRFC822String.replace "+0000" "GMT")
    if let some location := reply.location then
      response := response.header! "Location" location
    if reply.status == .methodNotAllowed then
      response := response.header! "Allow" "GET, HEAD"
    response.fromBytes reply.body
  onFailure _ error := IO.eprintln s!"[jcburnham.com] HTTP: {error}"

abbrev Snapshot := Array (String × IO.FS.SystemTime × UInt64)

partial def scan (file : FilePath) (leanOnly := false) : IO Snapshot := do
  try
    let metadata ← file.symlinkMetadata
    if metadata.type == .dir then
      let mut result := #[]
      for entry in ← file.readDir do
        if !entry.fileName.startsWith "." then
          result := result ++ (← scan entry.path leanOnly)
      return result
    if metadata.type == .file && (!leanOnly || file.extension == some "lean") then
      return #[(file.toString, metadata.modified, metadata.byteSize)]
    return #[]
  catch error =>
    if error matches .noFileOrDirectory .. then return #[] else throw error

def snapshot : IO Snapshot := do
  let mut result := #[]
  for entry in ← ("." : FilePath).readDir do
    if entry.path.extension == some "lean" && entry.fileName != "Dev.lean" then
      result := result ++ (← scan entry.path)
  result := result ++ (← scan "JcbSite" true)
  for file in #["static_files", "site_root", "scripts/render.cjs", "scripts/vendor",
      "lakefile.toml", "lake-manifest.json"] do
    result := result ++ (← scan file)
  return result.qsort (fun a b => a.1 < b.1)

abbrev BuildChild := IO.Process.Child { stdin := .null }

def stopBuild (child : BuildChild) : Async Unit := do
  log s!"[jcburnham.com] Stopping build process group {child.pid}…"
  discard <| IO.Process.output {
    cmd := "kill", args := #["-TERM", "--", s!"-{child.pid}"] }
  let mut reaped := false
  for _ in [:30] do
    if !reaped then reaped := (← child.tryWait).isSome
    let group ← IO.Process.output {
      cmd := "kill", args := #["-0", "--", s!"-{child.pid}"] }
    if group.exitCode != 0 then
      if !reaped then discard child.wait
      return
    sleep 100
  log "[jcburnham.com] Build did not stop after SIGTERM; sending SIGKILL."
  discard <| IO.Process.output {
    cmd := "kill", args := #["-KILL", "--", s!"-{child.pid}"] }
  if !reaped then discard child.wait

def watch (preview : Std.Mutex Preview) (temporary : FilePath) (port : UInt16)
    (showDrafts : Bool) (interrupted terminated : AsyncTask Int) : Async Unit := do
  let running ← IO.mkRef (none : Option (BuildChild × FilePath))
  let mut observed ← snapshot
  let mut dirty := true
  let mut buildNumber := 0
  try
    while !(← IO.hasFinished interrupted) && !(← IO.hasFinished terminated) do
      let current ← snapshot
      let settled := current == observed
      if !settled then
        observed := current
        dirty := true

      if let some (child, candidate) ← running.get then
        if let some code ← child.tryWait then
          running.set none
          if code == 0 then
            let previous ← (show IO (Option FilePath) from preview.atomically do
              let old ← get
              set { old with directory := some candidate, generation := old.generation + 1 }
              return old.directory)
            if let some previous := previous then IO.FS.removeDirAll previous
            log s!"[jcburnham.com] Ready: http://127.0.0.1:{port} (watching for changes)"
          else
            IO.FS.removeDirAll candidate
            IO.eprintln "[jcburnham.com] Build failed; keeping the last good preview. Watching for fixes…"

      if (← running.get).isNone && dirty && settled then
        dirty := false
        buildNumber := buildNumber + 1
        let candidate := temporary / s!"build-{buildNumber}"
        IO.FS.createDir candidate
        log "[jcburnham.com] Building…"
        let mut genArgs := #["exe", "generate-site", "--output", candidate.toString]
        if showDrafts then genArgs := genArgs.push "--drafts"
        let child ← IO.Process.spawn {
          cmd := "lake", args := genArgs
          stdin := .null, setsid := true }
        running.set (some (child, candidate))
      sleep 250
  finally
    if let some (child, _) ← running.get then stopBuild child

def run (port : UInt16) (showDrafts : Bool) : Async Unit := do
  let interrupt ← Signal.Waiter.mk .sigint false
  let terminate ← Signal.Waiter.mk .sigterm false
  let interrupted ← interrupt.wait
  let terminated ← terminate.wait
  try
    let temporary ← IO.FS.createTempDir
    try
      let temporary ← IO.FS.realPath temporary
      let preview ← Std.Mutex.new { epoch := (← IO.monoNanosNow) : Preview }
      let server ← try
        Server.serve (.v4 ⟨.ofParts 127 0 0 1, port⟩) (PreviewHandler.mk preview)
          { generateDate := false }
      catch error =>
        throw <| IO.userError s!"Cannot listen on 127.0.0.1:{port}; the port may already be in use.\n{error}\nUse --port PORT to choose another port."
      try
        watch preview temporary port showDrafts interrupted terminated
      finally
        server.shutdownAndWait
    finally
      IO.FS.removeDirAll temporary
  finally
    interrupt.stop
    terminate.stop

def parseArgs : List String → Option (Nat × Bool) := go 8000 false
where
  go (port : Nat) (showDrafts : Bool) : List String → Option (Nat × Bool)
    | [] => some (port, showDrafts)
    | "--drafts" :: rest => go port true rest
    | "--port" :: value :: rest =>
      match value.toNat? with
      | some p => go p showDrafts rest
      | none => none
    | _ => none

end JcbDev

def main (args : List String) : IO UInt32 := do
  if args == ["--help"] || args == ["-h"] then
    IO.println JcbDev.usage
    return 0
  let some (port, showDrafts) := (JcbDev.parseArgs args).filter (fun (p, _) => 0 < p && p ≤ 65535) | do
    IO.eprintln JcbDev.usage
    return 1
  for file in #["Main.lean", "lakefile.toml", "JcbSite"] do
    if !(← (file : FilePath).pathExists) then
      IO.eprintln "Run this command from the jcburnham.com repository root."
      return 1
  try
    Async.block (JcbDev.run port.toUInt16 showDrafts)
    return 0
  catch error =>
    IO.eprintln s!"[jcburnham.com] {error}"
    return 1
