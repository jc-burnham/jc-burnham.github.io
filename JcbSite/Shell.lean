import VersoBlog
import JcbSite.Static

open Verso Genre Blog
open Verso.Output (Html)

namespace JcbSite.Shell

def siteOrigin := "https://jcburnham.com"
def siteAuthor := "J.C. Burnham"
def githubUrl := "https://github.com/jc-burnham"
def blueskyUrl := "https://bsky.app/profile/did:plc:fyiijsnw67kqzpoxzljic3fg"

structure EntrySummary where
  title : String
  url : String
  date : Date
  authors : List String := [siteAuthor]
  deriving Inhabited

def newerDate (a b : Date) : Bool :=
  a.year > b.year ||
    (a.year == b.year && a.month > b.month) ||
    (a.year == b.year && a.month == b.month && a.day > b.day)

partial def htmlText : Html → String
  | .text _ str => str
  | .tag "details" _ _ => ""
  | .tag _ _ contents => htmlText contents
  | .seq contents => String.join (contents.toList.map htmlText)

partial def firstParagraphText : Html → Option String
  | .text _ _ => none
  | .tag "p" _ contents => some (htmlText contents)
  | .tag _ _ contents => firstParagraphText contents
  | .seq contents => contents.findSome? firstParagraphText

def normalizeWhitespace (str : String) : String :=
  String.intercalate " " <| str.splitToList Char.isWhitespace |>.filter (!·.isEmpty)

def shorten (limit : Nat) (str : String) : String :=
  let str := normalizeWhitespace str
  if str.length ≤ limit then str
  else
    let excerpt := str.toList.take (limit - 1)
    let wholeWords := excerpt.reverse.dropWhile (· != ' ') |>.reverse
    let clipped := if wholeWords.isEmpty then excerpt else wholeWords.reverse.drop 1 |>.reverse
    String.ofList clipped ++ "…"

def canonicalUrl (path : List String) : String :=
  match path with
  | [] => siteOrigin ++ "/"
  | path => siteOrigin ++ "/" ++ "/".intercalate path ++ "/"

open Verso.Output.Html in
def renderPostList (entries : Array EntrySummary) : Html :=
  if entries.isEmpty then Html.empty
  else {{
    <ul class="post-list">
      {{entries.map fun entry =>
        let iso := entry.date.toIso8601String
        {{
          <li>
            <a class="title" href={{entry.url}}>{{entry.title}}</a>
            <time class="post-date" datetime={{iso}}>{{iso}}</time>
          </li>
        }}
      }}
    </ul>
  }}

open Verso.Output.Html in
def pageShell
    (path : List String)
    (title : String)
    (bodyContent : Html)
    (extraHead : Html := Html.empty)
    (publishedDate : Option Date := none)
    (authors : List String := []) : Html :=
  let isHome := path.isEmpty
  let isPostsSection := isHome || path.head? == some "posts" || path.head? == some "projects"
  let isAbout := path == ["about"]
  let pageTitle :=
    if isHome then siteAuthor
    else s!"{title} — {siteAuthor}"
  let description :=
    if isHome then
      s!"Personal website, notes, and writing of {siteAuthor}."
    else
      firstParagraphText bodyContent
        |>.map (shorten 180)
        |>.filter (fun (t : String) => !t.isEmpty)
        |>.getD s!"{title} — {siteAuthor}."
  let canonical := canonicalUrl path
  let pageType := if publishedDate.isSome then "article" else "website"
  let articleMeta :=
    match publishedDate with
    | none => Html.empty
    | some d =>
      let effectiveAuthors := if authors.isEmpty then [siteAuthor] else authors
      {{
        <meta property="article:published_time" content={{d.toIso8601String}}/>
        {{effectiveAuthors.toArray.map fun a =>
          {{<meta property="article:author" content={{a}}/>}}}}
      }}
  let katexLink :=
    if Static.hasClass "math" bodyContent then
      {{<link rel="stylesheet" href="/static/katex/katex.min.css"/>}}
    else Html.empty
  let contentClass :=
    if Static.hasClass "footnote" bodyContent || Static.hasClass "sidenote" bodyContent then
      "content has-sidenotes"
    else "content"
  {{
    <html lang="en">
      <head>
        <meta charset="utf-8"/>
        <meta name="viewport" content="width=device-width, initial-scale=1"/>
        <meta name="color-scheme" content="light dark"/>
        <title>{{pageTitle}}</title>
        <meta name="description" content={{description}}/>
        <link rel="canonical" href={{canonical}}/>
        <meta property="og:site_name" content={{siteAuthor}}/>
        <meta property="og:locale" content="en_US"/>
        <meta property="og:type" content={{pageType}}/>
        <meta property="og:title" content={{pageTitle}}/>
        <meta property="og:description" content={{description}}/>
        <meta property="og:url" content={{canonical}}/>
        {{articleMeta}}
        <meta name="twitter:card" content="summary"/>
        <meta name="twitter:title" content={{pageTitle}}/>
        <meta name="twitter:description" content={{description}}/>
        <link rel="alternate" type="application/atom+xml" title={{s!"{siteAuthor} — Feed"}} href="/feed.xml"/>
        <link rel="icon" type="image/png" sizes="64x64" href="/static/favicon.png"/>
        <link rel="icon" type="image/x-icon" href="/favicon.ico"/>
        <link rel="apple-touch-icon" sizes="180x180" href="/static/apple-touch-icon.png"/>
        <script>{{ .text false "(()=>{try{const t=localStorage.getItem('theme');if(t==='light'||t==='dark')document.documentElement.dataset.theme=t;}catch{}})();" }}</script>
        {{extraHead}}
        {{katexLink}}
        <link rel="stylesheet" href="/static/style.css"/>
      </head>
      <body>
        <a class="skip-link" href={{Static.route path ++ "#main-content"}}>"Skip to main content"</a>
        <header class="site-header">
          <nav class="nav" aria-label="Primary">
            <div class="nav-primary">
              <a class="site-brand" href="/">
                <img class="site-avatar" src="/static/avatar.png" width="24" height="24" alt=""/>
                <span>{{siteAuthor}}</span>
              </a>
              <a href="/" aria-current={{if isPostsSection then "page" else "false"}}>"posts"</a>
              <a href="/about/" aria-current={{if isAbout then "page" else "false"}}>"about"</a>
              <a href={{githubUrl}}>"github"</a>
              <a href={{blueskyUrl}}>"bluesky"</a>
            </div>
            <button id="theme-toggle" class="theme-toggle" type="button" aria-label="Color theme: auto" title="Color theme: auto" hidden>"auto"</button>
          </nav>
        </header>
        <main id="main-content" tabindex="-1">
          <div class={{contentClass}}>
            {{bodyContent}}
          </div>
        </main>
        <footer class="site-footer">
          <div class="footer-inner">
            <span class="footer-copy">{{s!"© 2026 {siteAuthor}"}}</span>
            <nav class="footer-links" aria-label="Footer">
              <a href="/feed.xml">"feed"</a>
              <a href={{githubUrl}}>"github"</a>
              <a href={{blueskyUrl}}>"bluesky"</a>
              <a href="https://verso.lean-lang.org/">"built with Verso"</a>
            </nav>
          </div>
        </footer>
        <script src="/static/theme.js" defer="defer"></script>
      </body>
    </html>
  }}

end JcbSite.Shell
