import VersoBlog
import JcbSite.Discovery
import JcbSite.Shell
import JcbSite.Static
import JcbSite.Submodules

open Verso Genre Blog
open Verso.Output (Html)

namespace JcbSite

open Verso.Output.Html Template in
/-- Inject Verso's Lean hover assets only on pages containing elaborated Lean code. -/
private def versoLeanHead (content : Html) : TemplateM Html := do
  let mut out := Html.empty
  if Static.hasClass "lean" content then
    out := out ++ {{<style>{{Verso.Output.Html.«verso-vars.css»}}</style>}}
    for style in (← read).builtInStyles do
      out := out ++ {{<style>{{.text false style}}</style>}}
    for script in (← read).builtInScripts do
      if script != Verso.Genre.Blog.Traverse.renderMathJs then
        out := out ++ {{<script>{{.text false script}}</script>}}
    for js in (← read).jsFiles do
      out := out ++ {{<script src=s!"/-verso-data/{js}"></script>}}
    for css in (← read).cssFiles do
      out := out ++ {{<link rel="stylesheet" href=s!"/-verso-data/{css}"/>}}
    out := out ++ {{<script src="/-verso-data/marked.js"></script>}}
  for style in (← get).headerCss do
    out := out ++ {{<style>{{.text false style}}</style>}}
  for script in (← get).headerJs do
    out := out ++ {{<script>{{.text false script}}</script>}}
  return out

open Verso.Output.Html Template in
private def jcbPostTemplate : Template := do
  let content := Static.withHeadingIds (← param (α := Html) "content")
  let contents := Static.tableOfContents (← currentPath).toList content
  let catAddr ← do
    if let some p := (← param? "path") then
      pure <| fun slug => p ++ "/" ++ slug
    else pure <| fun slug => slug
  pure {{
    <article class="post">
      <h1>{{← param "title"}}</h1>
      {{ match (← param? "metadata") with
         | none => Html.empty
         | some md =>
           let md : Post.PartMetadata := md
           let date := md.date.toIso8601String
           let authors := if md.authors.isEmpty then [Shell.siteAuthor] else md.authors
           {{
            <div class="metadata">
              <div class="authors">
                {{authors.map ({{<span class="author">{{Html.text true ·}}</span>}}) |>.toArray}}
              </div>
              <div class="date">
                <time datetime={{date}}>{{date}}</time>
              </div>
              {{if md.categories.isEmpty then Html.empty
                else {{
                  <ul class="categories">
                    {{md.categories.toArray.map (fun cat => {{<li><a href=s!"{catAddr cat.slug}">{{cat.name}}</a></li>}})}}
                  </ul>
                }}
              }}
            </div>
           }}
       }}
      {{contents}}
      <div class="article-body">
        {{content}}
      </div>
    </article>
  }}

open Verso.Output.Html Template in
private def jcbPageTemplate : Template := do
  let content := Static.withHeadingIds (← param (α := Html) "content")
  pure {{
    <article>
      <h1>{{← param "title"}}</h1>
      <div class="article-body">
        {{content}}
      </div>
    </article>
  }}

open Verso.Output.Html Template Theme in
def mkTheme (allEntries : Array Shell.EntrySummary) : Theme := { Theme.default with
  primaryTemplate := do
    let path := (← currentPath).toList
    let title ← param (α := String) "title"
    let content := Static.withHeadingIds (← param (α := Html) "content")
    let postMetadata ← param? (α := Post.PartMetadata) "metadata"
    let extraHead ← versoLeanHead content
    let maybePosts ← param? (α := Html) "posts"
    let listing :=
      if path.isEmpty || path == ["posts"] then
        Shell.renderPostList allEntries
      else
        match maybePosts with
        | none => Html.empty
        | some html => {{ <section class="post-list" aria-label="Posts">{{html}}</section> }}
    let fullBody := content ++ listing
    let pubDate := postMetadata.map (·.date)
    let authors := postMetadata.map (·.authors) |>.getD []
    return Shell.pageShell path title fullBody extraHead pubDate authors
  pageTemplate := jcbPageTemplate
  postTemplate := jcbPostTemplate
}

def jcbPostName (_date : Date) (title : String) : String :=
  slugifyTitle title

def config : Config := {
  destination := "_site"
  postName := jcbPostName
}

open Verso.Genre.Blog.Generate Template in
def generate (s : Site) (options : List String)
    (components : Components := by exact %registered_components) : IO UInt32 :=
  withLogger fun logger => do
    let cfg ← opts config options
    let (traversed, xref) ← s.traverse cfg components |>.run logger
    let versoPosts := Discovery.collectVersoPosts cfg traversed
    let submodulePosts ← Submodules.indexPostSummaries
    let allEntries := (versoPosts ++ submodulePosts).qsort (fun a b => Shell.newerDate a.date b.date)
    let theme := mkTheme allEntries
    let initGenCtx : Generate.Context := {
      theme, site := traversed,
      ctxt := { path := .root, config := cfg, components },
      xref := xref,
      dir := cfg.destination,
      config := cfg,
      header := Html.doctype,
      linkTargets := {},
      components := components,
      rewriteHtml := some (fun _ html => Static.render html)
    }
    let (((), st), _) ← traversed.generate theme initGenCtx .empty {} |>.run logger
    IO.FS.writeFile (cfg.destination.join "-verso-docs.json") (toString st.dedup.docJson)
    for (name, content, srcMap?) in xref.jsFiles do
      FS.ensureDir (cfg.destination.join "-verso-data")
      IO.FS.writeFile (cfg.destination.join "-verso-data" |>.join name) content
      if let some (name, content) := srcMap? then
        IO.FS.writeFile (cfg.destination.join "-verso-data" |>.join name) content
    for (name, content, _) in theme.jsFiles do
      FS.ensureDir (cfg.destination.join "-verso-data")
      IO.FS.writeFile (cfg.destination.join "-verso-data" |>.join name) content
    for (name, content) in theme.cssFiles ++ xref.cssFiles do
      FS.ensureDir (cfg.destination.join "-verso-data")
      IO.FS.writeFile (cfg.destination.join "-verso-data" |>.join name) content
    let submoduleRoutes ← Submodules.generateAll cfg.destination
    Discovery.writeFiles cfg traversed submoduleRoutes allEntries
    Static.writeAssets cfg.destination
where
  opts (cfg : Config) : List String → IO Config
    | ("--output" :: dir :: more) => opts { cfg with destination := dir } more
    | ("--drafts" :: more) => opts { cfg with showDrafts := true } more
    | (other :: _) => throw <| IO.userError s!"Unknown option {other}"
    | [] => pure cfg

end JcbSite
