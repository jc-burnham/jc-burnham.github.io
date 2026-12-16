import VersoBlog

open Verso.Output (Html)

namespace JcbSite.Static

def attr (name : String) (attrs : Array (String × String)) : Option String :=
  attrs.findSome? fun (key, value) => if key == name then some value else none

def classes (attrs : Array (String × String)) : List String :=
  (attr "class" attrs |>.getD "").splitToList (· == ' ')

partial def hasClass (name : String) : Html → Bool
  | .text .. => false
  | .tag _ attrs contents => (classes attrs).contains name || hasClass name contents
  | .seq contents => contents.any (hasClass name)

partial def textContent : Html → String
  | .text _ text => text
  | .tag _ _ contents => textContent contents
  | .seq contents => String.join (contents.toList.map textContent)

def route (path : List String) : String :=
  "/" ++ String.intercalate "/" path ++ if path.isEmpty then "" else "/"

private def headingSlug (text : String) : String :=
  let slug := String.ofList <| text.toLower.toList.filterMap fun c =>
    if c == ' ' then some '-'
    else if c.isAlphanum || c == '-' || c == '_' then some c
    else none
  if slug.isEmpty then "section" else slug

private partial def existingIds : Html → List String
  | .text .. => []
  | .tag _ attrs contents =>
    (attr "id" attrs).toList ++ (attr "name" attrs).toList ++ existingIds contents
  | .seq contents => contents.toList.flatMap existingIds

private partial def freshId (base : String) (used : List String) (n : Nat := 0) : String :=
  let candidate := if n == 0 then base else s!"{base}-{n}"
  if used.contains candidate then freshId base used (n + 1) else candidate

private partial def assignHeadings : Html → StateM (List String) Html
  | .text escape text => pure (.text escape text)
  | .seq contents => .seq <$> contents.mapM assignHeadings
  | .tag name attrs contents => do
    let attrs ← if ["h1", "h2", "h3", "h4", "h5", "h6"].contains name && (attr "id" attrs).isNone then do
        let id := freshId (headingSlug (textContent contents)) (← get)
        modify (id :: ·)
        pure (attrs.push ("id", id))
      else pure attrs
    return .tag name attrs (← assignHeadings contents)

private partial def labelFirstFootnote : Html → StateM Bool Html
  | .text escape text => pure (.text escape text)
  | .seq contents => .seq <$> contents.mapM labelFirstFootnote
  | .tag name attrs contents => do
    let attrs ← if name == "details" && (classes attrs).contains "footnote" && !(← get) then do
        set true
        pure (attrs.push ("id", "footnote-label"))
      else pure attrs
    return .tag name attrs (← labelFirstFootnote contents)

def withHeadingIds (html : Html) : Html :=
  let ids := existingIds html
  let html := (assignHeadings html).run ids |>.1
  if ids.contains "footnote-label" then html
  else (labelFirstFootnote html).run false |>.1

private partial def headings : Html → Array (String × String × String)
  | .text .. => #[]
  | .seq contents => contents.flatMap headings
  | .tag name attrs contents =>
    if ["h2", "h3"].contains name then
      match attr "id" attrs with
      | some id => #[(name, id, textContent contents)]
      | none => #[]
    else headings contents

open Verso.Output.Html in
def tableOfContents (path : List String) (content : Html) : Html := Id.run do
  let entries := headings content
  if entries.size < 4 then return Html.empty
  return {{
    <details class="table-of-contents">
      <summary id="table-of-contents">"Contents"</summary>
      <nav aria-label="Table of contents">
        <ol>
          {{entries.map fun (level, id, title) => {{
            <li class={{if level == "h3" then "toc-subsection" else "toc-section"}}>
              <a href={{route path ++ "#" ++ id}}>{{title}}</a>
            </li>
          }}}}
        </ol>
      </nav>
    </details>
  }}

private partial def flattenSeq : Html → Array Html
  | .seq xs => xs.flatMap flattenSeq
  | other => #[other]

/-- Wrap Verso `<details class="footnote">` bodies for Tufte right-margin sidenotes
with sequential numbering (`1`, `2`, …) and a jump-back button. -/
private def wrapFootnoteBody (children : Html) : StateM (List (String × Nat)) Html := do
  let nodes := flattenSeq children
  match nodes.findIdx? fun
    | .tag "summary" _ _ => true
    | _ => false with
  | none => return children
  | some idx =>
    let summary := nodes[idx]!
    let rawKey := textContent summary
    let seen ← get
    let n ← match seen.lookup rawKey with
      | some existing => pure existing
      | none =>
        let next := seen.length + 1
        set ((rawKey, next) :: seen)
        pure next
    let num := s!"{n}"
    let summary := match summary with
      | .tag "summary" sAttrs _ => Html.tag "summary" sAttrs (.text true num)
      | other => other
    let back := Html.tag "button" #[
      ("type", "button"),
      ("class", "footnote-back"),
      ("aria-label", s!"Back to sidenote {num}"),
      ("title", s!"Back to sidenote {num}")
    ] (.text true s!"{num}.")
    let rest := nodes.extract 0 idx ++ nodes.extract (idx + 1) nodes.size
    let body := Html.tag "span" #[("class", "footnote-body")] (.seq (#[back] ++ rest))
    return .seq #[summary, body]

private partial def accessibleM : Html → StateM (List (String × Nat)) Html
  | .text escape text => return .text escape text
  | .seq contents => .seq <$> contents.mapM accessibleM
  | .tag name attrs contents => do
    if name == "details" && (classes attrs).contains "footnote" then
      let wrapped ← wrapFootnoteBody contents
      let children ← accessibleM wrapped
      return .tag name attrs children
    let children ← accessibleM contents
    if name == "p" && hasClass "footnote" contents then
      return .tag "div" (attrs.push ("class", "paragraph")) children
    else if name == "pre" then
      return (Html.tag name attrs children).setAttribute "tabindex" "0"
        |>.setAttribute "role" "group" |>.setAttribute "aria-label" "Code or output"
    else if name == "table" then
      let caption : Option String := match contents with
        | .seq xs => xs.findSome? fun
          | Html.tag "caption" _ content => some (textContent content)
          | _ => none
        | _ => none
      return .tag "div" #[("class", "table-scroll"), ("tabindex", "0"),
        ("role", "group"), ("aria-label", caption.getD "Data table")]
        (.tag name attrs children)
    else return .tag name attrs children

def accessible (html : Html) : Html :=
  (accessibleM html).run [] |>.1

/-- Render build-time KaTeX math and highlight.js code blocks via Node. -/
def render (html : Html) : IO Html := do
  let output ← IO.Process.output {
    cmd := "node", args := #["scripts/render.cjs"]
  } (some (Lean.toJson (accessible html)).compress)
  unless output.exitCode == 0 do
    throw <| IO.userError s!"Static rendering failed:\n{output.stderr}"
  match Lean.Json.parse output.stdout >>= Lean.fromJson? with
  | .ok html => return html
  | .error err => throw <| IO.userError s!"Invalid static renderer output: {err}"

def writeAssets (destination : System.FilePath) : IO Unit := do
  let result ← IO.Process.output {
    cmd := "node", args := #["scripts/render.cjs", "--assets", destination.toString]
  }
  unless result.exitCode == 0 do
    throw <| IO.userError s!"Static asset generation failed:\n{result.stderr}"

end JcbSite.Static
