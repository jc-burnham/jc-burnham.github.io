import VersoBlog
import JcbSite.Shell
import JcbSite.Submodules

open Verso Genre Blog

namespace JcbSite.Discovery

private def xmlEscape (str : String) : String :=
  str.toList.foldl (fun out char => out ++ match char with
    | '&' => "&amp;"
    | '<' => "&lt;"
    | '>' => "&gt;"
    | '"' => "&quot;"
    | '\'' => "&apos;"
    | char => char.toString) ""

private def routeUrl : List String → String
  | [] => Shell.siteOrigin ++ "/"
  | path => Shell.siteOrigin ++ "/" ++ "/".intercalate path ++ "/"

structure Route where
  path : List String
  modified : Option Date := none

private def published (config : Config) (post : BlogPost) : Bool :=
  post.contents.metadata.map (fun md => !md.draft || config.showDrafts) |>.getD true

private def postRoute (config : Config) (basePath : List String)
    (post : BlogPost) : Route :=
  match post.contents.metadata with
  | none =>
    let date : Date := { year := 1900, month := 1, day := 1 }
    { path := basePath ++ [config.postName date post.contents.titleString] }
  | some md =>
    { path := basePath ++ [config.postName md.date post.contents.titleString],
      modified := some md.date }

private partial def dirRoutes (config : Config) (basePath : List String) : Dir → List Route
  | .static _ _ => []
  | .page name _ _ children =>
    let here := basePath ++ [name]
    { path := here } :: children.toList.flatMap (dirRoutes config here)
  | .blog name _ _ posts =>
    let here := basePath ++ [name]
    let visible := posts.toList.filter (published config)
    let postRoutes := visible.map (postRoute config here)
    let categoryRoutes := visible.flatMap (fun post =>
      post.contents.metadata
        |>.map (fun md => md.categories.map (fun category => here ++ [category.slug]))
        |>.getD [])
      |>.eraseDups
      |>.map fun path => { path := path }
    { path := here } :: categoryRoutes ++ postRoutes

private def siteRoutes (config : Config) : Site → List Route
  | .page _ _ children =>
    { path := [] } :: children.toList.flatMap (dirRoutes config [])
  | .blog _ _ posts =>
    let visible := posts.toList.filter (published config)
    { path := [] } :: visible.map (postRoute config [])

private def entryFromPost? (config : Config) (basePath : List String)
    (post : BlogPost) : Option Shell.EntrySummary := do
  let md ← post.contents.metadata
  if md.draft && !config.showDrafts then none
  else
    let slug := config.postName md.date post.contents.titleString
    let fullPath := basePath ++ [slug]
    some {
      title := post.contents.titleString
      url := "/" ++ "/".intercalate fullPath ++ "/"
      date := md.date
      authors := if md.authors.isEmpty then [Shell.siteAuthor] else md.authors
    }

private partial def dirEntries (config : Config) (basePath : List String) :
    Dir → List Shell.EntrySummary
  | .static _ _ => []
  | .page name _ _ children =>
    let here := basePath ++ [name]
    children.toList.flatMap (dirEntries config here)
  | .blog name _ _ posts =>
    let here := basePath ++ [name]
    posts.toList.filterMap (entryFromPost? config here)

def collectVersoPosts (config : Config) : Site → Array Shell.EntrySummary
  | .page _ _ children => (children.toList.flatMap (dirEntries config [])).toArray
  | .blog _ _ posts => (posts.toList.filterMap (entryFromPost? config [])).toArray

private def sitemapEntry (route : Route) : String :=
  let modified := route.modified
    |>.map (fun date => s!"\n    <lastmod>{date.toIso8601String}</lastmod>")
    |>.getD ""
  s!"  <url>\n    <loc>{xmlEscape (routeUrl route.path)}</loc>{modified}\n  </url>\n"

private def sitemap (routes : List Route) : String :=
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
  "<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">\n" ++
  String.join (routes.map sitemapEntry) ++
  "</urlset>\n"

private def atomTimestamp (date : Date) : String :=
  date.toIso8601String ++ "T00:00:00Z"

private def atomEntry (entry : Shell.EntrySummary) : String :=
  let url := Shell.siteOrigin ++ entry.url
  let authors :=
    (if entry.authors.isEmpty then [Shell.siteAuthor] else entry.authors)
      |>.map (fun author => s!"    <author><name>{xmlEscape author}</name></author>\n")
      |> String.join
  s!"  <entry>\n" ++
    s!"    <title>{xmlEscape entry.title}</title>\n" ++
    s!"    <link href=\"{xmlEscape url}\"/>\n" ++
    s!"    <id>{xmlEscape url}</id>\n" ++
    s!"    <updated>{atomTimestamp entry.date}</updated>\n" ++
    authors ++
    "  </entry>\n"

private def atomFeed (entries : Array Shell.EntrySummary) : String :=
  let updated := entries[0]?
    |>.map (fun entry => atomTimestamp entry.date)
    |>.getD "1970-01-01T00:00:00Z"
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
    "<feed xmlns=\"http://www.w3.org/2005/Atom\">\n" ++
    s!"  <title>{xmlEscape Shell.siteAuthor}</title>\n" ++
    s!"  <link href=\"{Shell.siteOrigin}/\"/>\n" ++
    s!"  <link href=\"{Shell.siteOrigin}/feed.xml\" rel=\"self\"/>\n" ++
    s!"  <id>{Shell.siteOrigin}/</id>\n" ++
    s!"  <updated>{updated}</updated>\n" ++
    String.join (entries.toList.map atomEntry) ++
    "</feed>\n"

private def htmlRedirect (target : String) (label : String) : String :=
  "<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n" ++
  "  <meta charset=\"utf-8\"/>\n" ++
  s!"  <meta http-equiv=\"refresh\" content=\"0; url={target}\"/>\n" ++
  s!"  <link rel=\"canonical\" href=\"{Shell.siteOrigin}{target}\"/>\n" ++
  s!"  <title>{label} — {Shell.siteAuthor}</title>\n" ++
  "</head>\n<body>\n" ++
  s!"  <p>Redirecting to <a href=\"{target}\">{target}</a>…</p>\n" ++
  "</body>\n</html>\n"

def writeFiles
    (config : Config)
    (site : Site)
    (submoduleRoutes : Array Submodules.SubmoduleRoute)
    (allEntries : Array Shell.EntrySummary) : IO Unit := do
  let versoRoutes := siteRoutes config site
  let extraRoutes := submoduleRoutes.toList.map fun r => { path := r.path, modified := r.modified }
  IO.FS.writeFile (config.destination / "sitemap.xml") (sitemap (versoRoutes ++ extraRoutes))
  IO.FS.writeFile (config.destination / "feed.xml") (atomFeed allEntries)
  -- Legacy `.html` route compatibility from the old Hakyll site
  IO.FS.writeFile (config.destination / "about.html") (htmlRedirect "/about/" "About")
  IO.FS.writeFile (config.destination / "projects.html") (htmlRedirect "/" "Posts")
  IO.FS.createDirAll (config.destination / "projects")
  IO.FS.writeFile (config.destination / "projects" / "index.html") (htmlRedirect "/" "Posts")

end JcbSite.Discovery
