import MD4Lean
import VersoBlog
import JcbSite.Static
import JcbSite.Shell

open Verso Genre Blog
open Verso.Output (Html)
open System (FilePath)

namespace JcbSite.Submodules

structure Frontmatter where
  title : Option String := none
  author : Option String := none
  date : Option Date := none
  tags : List String := []
  deriving Inhabited

structure SubmoduleRoute where
  path : List String
  modified : Option Date := none

private def trimStr (s : String) : String :=
  s.trimAscii.toString

private def dropStartStr (s : String) (n : Nat) : String :=
  (s.drop n).toString

private def dropEndStr (s : String) (n : Nat) : String :=
  (s.dropEnd n).toString

private def stripQuotes (raw : String) : String :=
  let s := trimStr raw
  if s.length ≥ 2 && ((s.startsWith "\"" && s.endsWith "\"") || (s.startsWith "'" && s.endsWith "'")) then
    trimStr (dropEndStr (dropStartStr s 1) 1)
  else s

private def parseIsoDate (s : String) : Option Date := do
  let parts := (trimStr s).splitOn "-"
  match parts with
  | [yStr, mStr, dStr] =>
    let y ← yStr.toNat?
    let m ← mStr.toNat?
    let d ← dStr.toNat?
    if 1 ≤ m && m ≤ 12 && 1 ≤ d && d ≤ 31 then
      some { year := Int.ofNat y, month := m, day := d }
    else none
  | _ => none

/-- Parse YAML frontmatter, handling values wrapped across multiple lines inside quotes. -/
def parseFrontmatter (raw : String) : Frontmatter × String := Id.run do
  let normalized := raw.replace "\r\n" "\n"
  unless normalized.startsWith "---\n" do
    return ({}, normalized)
  let lines := (dropStartStr normalized 4).splitOn "\n"
  let mut fields : List (String × String) := []
  let mut currentKey : Option String := none
  let mut currentVal : String := ""
  let mut inQuote : Bool := false
  let mut bodyStartIdx : Option Nat := none
  let mut idx := 0
  for line in lines do
    if bodyStartIdx.isNone then
      let trimmed := trimStr line
      if !inQuote && (trimmed == "---" || trimmed == "...") then
        if let some k := currentKey then
          fields := (k, stripQuotes currentVal) :: fields
        bodyStartIdx := some (idx + 1)
      else if inQuote then
        currentVal := currentVal ++ " " ++ trimmed
        let quoteCount := line.toList.filter (· == '"') |>.length
        if quoteCount % 2 == 1 then
          inQuote := false
      else
        match line.splitOn ":" with
        | [] => pure ()
        | [_] =>
          if currentKey.isSome then
            currentVal := currentVal ++ " " ++ trimmed
        | k :: rest =>
          let key := (trimStr k).toLower
          let val := trimStr (":".intercalate rest)
          if ["title", "author", "date", "tags"].contains key then
            if let some prevK := currentKey then
              fields := (prevK, stripQuotes currentVal) :: fields
            currentKey := some key
            currentVal := val
            let quoteCount := val.toList.filter (· == '"') |>.length
            inQuote := val.startsWith "\"" && (quoteCount % 2 == 1)
          else if currentKey.isSome then
            currentVal := currentVal ++ " " ++ trimmed
    idx := idx + 1

  match bodyStartIdx with
  | none => return ({}, normalized)
  | some start =>
    let body := "\n".intercalate (lines.drop start)
    let title := fields.lookup "title" |>.map Shell.normalizeWhitespace
    let author := fields.lookup "author"
    let date := fields.lookup "date" >>= parseIsoDate
    let tags := (fields.lookup "tags" |>.getD "").splitOn "," |>.map trimStr |>.filter (!·.isEmpty)
    return ({ title, author, date, tags }, body)

private def decodeEntity : String → String
  | "&amp;" => "&"
  | "&lt;" => "<"
  | "&gt;" => ">"
  | "&quot;" => "\""
  | "&#39;" | "&apos;" => "'"
  | "&nbsp;" => "\u00a0"
  | "&lambda;" => "λ"
  | other => other

private def attrTextToString (xs : Array MD4Lean.AttrText) : String :=
  String.join <| xs.toList.map fun
    | .normal s => s
    | .entity e => decodeEntity e
    | .nullchar => ""

private def normalizeAuthorText (s : String) : String :=
  s.replace "John Chandler Burnham" Shell.siteAuthor
   |>.replace "John C. Burnham" Shell.siteAuthor
   |>.replace "John Burnham" Shell.siteAuthor
   |>.replace "github.com/johnchandlerburnham" "github.com/jc-burnham"

private def knownTopRoutes : List String :=
  ["projects", "images", "static", "about", "posts", "feed.xml", "sitemap.xml"]

private def legacyLinkFixes : List (String × String) := [
  ("/posts/workthrough-lambda-calculus-rojas.html", "/projects/tilc/01/"),
  ("/08/McCarth91.hs", "/projects/hpfp/08/McCarthy91.hs"),
  ("/12/EitherLibhs", "/projects/hpfp/12/EitherLib.hs"),
  ("archlinux.org", "https://archlinux.org"),
  ("nixos.org", "https://nixos.org")
]

private def normalizeUrl (book : String) (rawUrl : String) : IO (Option String) := do
  let mut url := (trimStr rawUrl).replace "github.com/johnchandlerburnham" "github.com/jc-burnham"
  while url.endsWith "`" do
    url := dropEndStr url 1
  let (basePart, fragPart) := match url.splitOn "#" with
    | [] => ("", "")
    | [b] => (b, "")
    | b :: rest => (b, "#" ++ "#".intercalate rest)
  let baseUrl :=
    if let some fixed := legacyLinkFixes.lookup basePart then fixed
    else basePart
  url := baseUrl ++ fragPart
  if url.isEmpty || url.startsWith "#" || url.startsWith "http://" ||
      url.startsWith "https://" || url.startsWith "mailto:" then
    return some url
  if url.startsWith "www." || url == "haskellbook.com" then
    return some ("https://" ++ url)
  let mut u : String :=
    if baseUrl.startsWith "/notes/" then
      "/projects/" ++ dropStartStr baseUrl 7
    else baseUrl
  if u.startsWith "/" then
    let relPath := dropStartStr u 1
    let segs := relPath.splitOn "/"
    if let first :: _ := segs then
      if !first.isEmpty && !knownTopRoutes.contains first then
        let projectsRoot : FilePath := "projects"
        let candidate : FilePath := projectsRoot / book / relPath
        let candidateMd : FilePath := projectsRoot / book / (relPath ++ ".md")
        if (← candidate.pathExists) || (← candidateMd.pathExists) then
          u := s!"/projects/{book}{u}"
  if u.startsWith "/projects/" then
    if u.endsWith "/index.html" then
      u := dropEndStr u 10
    else
      let clean := dropStartStr (if u.endsWith "/" then dropEndStr u 1 else u) 1
      let asPath : FilePath := clean
      let asMd : FilePath := clean ++ ".md"
      let isHpfp00 := clean == "projects/hpfp/00"
      if !isHpfp00 && !(← asPath.pathExists) && !(← asMd.pathExists) then
        return none
      if !u.endsWith "/" && (isHpfp00 || (← asPath.isDir)) then
        u := u ++ "/"
  return some (u ++ fragPart)

mutual

private partial def renderInlines (book : String) (xs : Array MD4Lean.Text) : IO Html := do
  let list ← preprocessMath xs.toList
  return .seq (← list.toArray.mapM (renderInlineItem book))
where
  /-- Detect GitLab/GitHub `$` + `` `...` `` + `$` inline math spans in MD4C AST. -/
  preprocessMath : List MD4Lean.Text → IO (List (Sum Html MD4Lean.Text))
    | .normal pre :: .code parts :: .normal post :: rest =>
      if pre.endsWith "$" && post.startsWith "$" then do
        let before := dropEndStr pre 1
        let after := dropStartStr post 1
        let tex := String.join parts.toList
        let mathHtml := Html.tag "code" #[("class", "math inline")] (.text true tex)
        let tail ← preprocessMath (.normal after :: rest)
        let preItems := if before.isEmpty then [] else [Sum.inr (.normal before)]
        return preItems ++ [Sum.inl mathHtml] ++ tail
      else do
        let tail ← preprocessMath (.code parts :: .normal post :: rest)
        return Sum.inr (.normal pre) :: tail
    | x :: rest => do
      let tail ← preprocessMath rest
      return Sum.inr x :: tail
    | [] => return []

  renderInlineItem (b : String) : Sum Html MD4Lean.Text → IO Html
    | .inl html => return html
    | .inr t => renderInline b t

private partial def renderInline (book : String) : MD4Lean.Text → IO Html
  | .normal s => return .text true (normalizeAuthorText s)
  | .nullchar => return Html.empty
  | .br _ => return .tag "br" #[] Html.empty
  | .softbr _ => return .text true "\n"
  | .entity e => return .text true (decodeEntity e)
  | .em xs => return .tag "em" #[] (← renderInlines book xs)
  | .strong xs => return .tag "strong" #[] (← renderInlines book xs)
  | .u xs => return .tag "u" #[] (← renderInlines book xs)
  | .del xs => return .tag "del" #[] (← renderInlines book xs)
  | .code parts => return .tag "code" #[] (.text true (normalizeAuthorText (String.join parts.toList)))
  | .latexMath parts =>
    return .tag "code" #[("class", "math inline")] (.text true (String.join parts.toList))
  | .latexMathDisplay parts =>
    return .tag "code" #[("class", "math display")] (.text true (String.join parts.toList))
  | .wikiLink target xs => do
    let inner ← renderInlines book xs
    match ← normalizeUrl book (attrTextToString target) with
    | some href => return .tag "a" #[("href", href)] inner
    | none => return inner
  | .a href title _ xs => do
    let inner ← renderInlines book xs
    match ← normalizeUrl book (attrTextToString href) with
    | none => return inner
    | some resolved =>
      let t := attrTextToString title
      let attrs := if t.isEmpty then #[("href", resolved)] else #[("href", resolved), ("title", t)]
      return .tag "a" attrs inner
  | .img src title alt => do
    let resolved := (← normalizeUrl book (attrTextToString src)).getD (attrTextToString src)
    let altText := Static.textContent (← renderInlines book alt)
    let t := attrTextToString title
    let mut attrs := #[("src", resolved), ("alt", altText)]
    if !t.isEmpty then attrs := attrs.push ("title", t)
    return .tag "img" attrs Html.empty

end

mutual

private partial def renderListItem (book : String) (item : MD4Lean.Li MD4Lean.Block) : IO Html := do
  let inner ← item.contents.mapM (renderBlock book)
  if item.isTask then
    let checked := item.taskChar == some 'x' || item.taskChar == some 'X'
    let boxAttrs :=
      if checked then #[("type", "checkbox"), ("checked", "checked"), ("disabled", "disabled")]
      else #[("type", "checkbox"), ("disabled", "disabled")]
    let box := Html.tag "input" boxAttrs Html.empty
    return .tag "li" #[("class", "task-list-item")] (.seq (#[box, .text true " "] ++ inner))
  else
    return .tag "li" #[] (.seq inner)

private partial def renderBlock (book : String) : MD4Lean.Block → IO Html
  | .p xs => return .tag "p" #[] (← renderInlines book xs)
  | .hr => return .tag "hr" #[] Html.empty
  | .header level xs => do
    let tag := match level with
      | 1 => "h1" | 2 => "h2" | 3 => "h3" | 4 => "h4" | 5 => "h5" | _ => "h6"
    return .tag tag #[] (← renderInlines book xs)
  | .ul _ _ items => do
    let lis ← items.mapM (renderListItem book)
    return .tag "ul" #[] (.seq lis)
  | .ol _ start _ items => do
    let lis ← items.mapM (renderListItem book)
    let attrs := if start == 1 then #[] else #[("start", toString start)]
    return .tag "ol" attrs (.seq lis)
  | .blockquote blocks => do
    let inner ← blocks.mapM (renderBlock book)
    return .tag "blockquote" #[] (.seq inner)
  | .code _ lang _ lines => do
    let langName := (trimStr (attrTextToString lang)).toLower
    let codeText := normalizeAuthorText (String.join lines.toList)
    if langName == "math" then
      return .tag "code" #[("class", "math display")] (.text true codeText)
    let codeAttrs :=
      if langName.isEmpty || langName == "`" then #[]
      else #[("class", s!"language-{langName}")]
    return .tag "pre" #[] (.tag "code" codeAttrs (.text true codeText))
  | .html lines =>
    return .text false (String.join lines.toList)
  | .table head body => do
    let ths ← head.mapM fun cell => do
      return Html.tag "th" #[] (← renderInlines book cell)
    let thead := Html.tag "thead" #[] (.tag "tr" #[] (.seq ths))
    let trs ← body.mapM fun row => do
      let tds ← row.mapM fun cell => do
        return Html.tag "td" #[] (← renderInlines book cell)
      return Html.tag "tr" #[] (.seq tds)
    let tbody := Html.tag "tbody" #[] (.seq trs)
    return .tag "table" #[] (.seq #[thead, tbody])

end

private def mdFlags : UInt32 :=
  MD4Lean.MD_DIALECT_GITHUB ||| MD4Lean.MD_FLAG_PERMISSIVEATXHEADERS

private def extractFirstHeading (doc : MD4Lean.Document) : Option String × Array MD4Lean.Block :=
  match doc.blocks.toList with
  | .header 1 xs :: rest =>
    let txt := trimStr <| String.join <| xs.toList.map fun
      | .normal s => s
      | .code parts => String.join parts.toList
      | _ => ""
    if txt.isEmpty then (none, doc.blocks)
    else (some txt, rest.toArray)
  | _ => (none, doc.blocks)

/-- Historical `projects/hpfp/00/index.md` content, preserved so `/projects/hpfp/00/`
continues to resolve cleanly without dirtying the `projects/hpfp` git submodule. -/
private def hpfpIndexMarkdown : String :=
"---
title: \"Notes: Haskell Programming from First Principles by Chris Allen & Julie Moronuki\"
author: J.C. Burnham
date: 2017-11-01
tags: hpfp, notes, haskell
---

![](/images/hpfp-cover.png)

# Contents

- [Chapter 01: All You Need is Lambda](/projects/hpfp/01/)
- [Chapter 02: Hello, Haskell!](/projects/hpfp/02/)
- [Chapter 03: Strings](/projects/hpfp/03/)
- [Chapter 04: Basic Datatypes](/projects/hpfp/04/)
- [Chapter 05: Types](/projects/hpfp/05/)
- [Chapter 06: Typeclasses](/projects/hpfp/06/)
- [Chapter 07: More functional patterns](/projects/hpfp/07/)
- [Chapter 08: Recursion](/projects/hpfp/08/)
- [Chapter 09: Lists](/projects/hpfp/09/)
- [Chapter 10: Folding lists](/projects/hpfp/10/)
- [Chapter 11: Algebraic datatypes](/projects/hpfp/11/)
- [Chapter 12: Signaling adversity](/projects/hpfp/12/)
- [Chapter 13: Building Projects](/projects/hpfp/13/)
- [Chapter 14: Testing](/projects/hpfp/14/)
- [Chapter 15: Monoid, Semigroup](/projects/hpfp/15/)
- [Chapter 16: Functor](/projects/hpfp/16/)
- [Chapter 17: Applicative](/projects/hpfp/17/)
- [Chapter 18: Monad](/projects/hpfp/18/)
- [Chapter 19: Applying Structure](/projects/hpfp/19/)
- [Chapter 20: Foldable](/projects/hpfp/20/)
- [Chapter 21: Traversable](/projects/hpfp/21/)
- [Chapter 22: Reader](/projects/hpfp/22/)
- [Chapter 23: State](/projects/hpfp/23/)
- [Chapter 24: Parser Combinators](/projects/hpfp/24/)
- [Chapter 25: Composing types](/projects/hpfp/25/)
- [Chapter 26: Monad transformers](/projects/hpfp/26/)
- [Chapter 27: Nonstrictness](/projects/hpfp/27/)
- [Chapter 28: Basic libraries](/projects/hpfp/28/)
- [Chapter 29: IO](/projects/hpfp/29/)
- [Chapter 30: When things go wrong](/projects/hpfp/30/)
- [Chapter 31: Final project](/projects/hpfp/31/)

# Preliminary Remarks

This page contains my notes and exercise solutions for the text
\"Haskell Programming From First Principles\" by Chris Allen and Julie Moronuki.

Brief review: I love this book. I love Haskell. I worry this book has been so
good at teaching me Haskell that I'm going to love other languages less by
comparison. The book's philosophy of \"Let's break complicated topics down into
simple pieces, and then play with the pieces until they become obvious\" is so
effective that I'm going to just reflexively hold every other CS book to the
same standard from now on. I suspect this is going to leave me very disappointed,
since most other programming books aren't anywhere near this fun.

Okay, maybe that's a little hyperbolic. I don't want to give the impression
that HPFP is a text without flaws. I'll probably talk about those flaws at some
point, but before I do I want to make it perfectly clear that this book is
spectacular and any criticism is made with the greatest possible love
and affection.

I deeply admire what Julie Moronuki and Chris Allen have accomplished here, and
I encourage anyone interested in programming to buy a copy at
[haskellbook.com](https://haskellbook.com).

A little house-keeping first: My notes and exercise solutions are not designed
to make much sense without reference to the text itself. My intended reader is
someone who has already bought HPFP and wants to check their own work
against someone else's. Please buy the book; supporting great authors now means
more great books for everyone in the future.
"

private structure MarkdownSource where
  book : String
  relSegments : List String
  isIndex : Bool
  content : String

private def shouldSkipProjectPath (rel : List String) : Bool :=
  match rel with
  | "tecp" :: "tools" :: _ => true
  | ["hpfp", "30", "wrong", "asyncEx"] => true
  | ["hpfp", "28", "benchmark", "vectorMemory.html"] => true
  | _ => false

private partial def walkProjectDir (base : FilePath) (rel : List String) :
    IO (Array (List String × Bool)) := do
  let mut acc := #[]
  if !(← base.pathExists) then return acc
  let entries ← base.readDir
  let sorted := entries.qsort (fun a b => a.fileName < b.fileName)
  for entry in sorted do
    let childRel := rel ++ [entry.fileName]
    if !entry.fileName.startsWith "." && !shouldSkipProjectPath childRel then
      let md ← entry.path.symlinkMetadata
      if md.type == .dir then
        acc := acc ++ (← walkProjectDir entry.path childRel)
      else if md.type == .file then
        acc := acc.push (childRel, entry.path.extension == some "md")
  return acc

private def collectSources : IO (Array MarkdownSource × Array (List String)) := do
  let root : FilePath := "projects"
  if !(← root.pathExists) then return (#[], #[])
  let allFiles ← walkProjectDir root []
  let mut mdSources : Array MarkdownSource := #[]
  let mut rawAssets : Array (List String) := #[]
  for (segs, isMd) in allFiles do
    match segs with
    | [] => pure ()
    | book :: rest =>
      if isMd then
        let filePath := segs.foldl (· / ·) root
        let content ← IO.FS.readFile filePath
        let isIndex := rest.getLast? == some "index.md"
        let routeRest :=
          if isIndex then rest.dropLast
          else match rest.getLast? with
            | some last => rest.dropLast ++ [if last.endsWith ".md" then dropEndStr last 3 else last]
            | none => rest
        mdSources := mdSources.push {
          book
          relSegments := "projects" :: book :: routeRest
          isIndex
          content
        }
      else
        rawAssets := rawAssets.push ("projects" :: segs)
  let hpfpDir : FilePath := root / "hpfp"
  let hpfp00 : FilePath := root / "hpfp" / "00" / "index.md"
  if (← hpfpDir.pathExists) && !(← hpfp00.pathExists) then
    let hasHpfpChapters ← (root / "hpfp" / "01" / "index.md").pathExists
    if hasHpfpChapters then
      mdSources := mdSources.push {
        book := "hpfp"
        relSegments := ["projects", "hpfp", "00"]
        isIndex := true
        content := hpfpIndexMarkdown
      }
  return (mdSources, rawAssets)

/-- Collect the 9 textbook-notes index posts (`projects/<book>/00`) for `/` and Atom feed. -/
def indexPostSummaries : IO (Array Shell.EntrySummary) := do
  let (mdSources, _) ← collectSources
  let mut posts : Array Shell.EntrySummary := #[]
  for src in mdSources do
    if src.isIndex && src.relSegments == ["projects", src.book, "00"] then
      let (fm, _) := parseFrontmatter src.content
      let title := fm.title.getD s!"Notes: {src.book}"
      let date := fm.date.getD { year := 2017, month := 1, day := 1 }
      let url := "/" ++ "/".intercalate src.relSegments ++ "/"
      posts := posts.push {
        title
        url
        date
        authors := [Shell.siteAuthor]
      }
  return posts.qsort (fun a b => Shell.newerDate a.date b.date)

open Verso.Output.Html in
private def renderMarkdownPage (src : MarkdownSource) : IO (Html × Option Date) := do
  let (fm, bodyMd) := parseFrontmatter src.content
  let some doc := MD4Lean.parse bodyMd mdFlags
    | throw <| IO.userError s!"MD4Lean failed to parse {src.relSegments}"
  let (extractedTitle, remainingBlocks) :=
    if fm.title.isSome then (none, doc.blocks) else extractFirstHeading doc
  let fallbackTitle := src.relSegments.getLast?.getD src.book
  let title := fm.title.orElse (fun _ => extractedTitle) |>.getD fallbackTitle
  let rawBlocks ← remainingBlocks.mapM (renderBlock src.book)
  let bodyHtml := Static.withHeadingIds (.seq rawBlocks)
  let isBookRoot := src.relSegments == ["projects", src.book, "00"]
  let breadcrumb :=
    if isBookRoot then
      {{<div class="breadcrumb"><a href="/">"← Posts"</a></div>}}
    else
      {{<div class="breadcrumb"><a href="/">"Posts"</a>" / "<a href={{s!"/projects/{src.book}/00/"}}>{{src.book}}</a></div>}}
  let metadataHtml :=
    match fm.date with
    | none => Html.empty
    | some d =>
      let iso := d.toIso8601String
      {{
        <div class="metadata">
          <span class="authors">{{Shell.siteAuthor}}</span>
          <time class="date" datetime={{iso}}>{{iso}}</time>
        </div>
      }}
  let article := {{
    <article class="post">
      {{breadcrumb}}
      <h1>{{title}}</h1>
      {{metadataHtml}}
      <div class="article-body">
        {{bodyHtml}}
      </div>
    </article>
  }}
  let fullPage := Shell.pageShell src.relSegments title article Html.empty fm.date [Shell.siteAuthor]
  return (fullPage, fm.date)

/-- Render all submodule Markdown pages and copy static exercise files into `destination`. -/
def generateAll (destination : FilePath) : IO (Array SubmoduleRoute) := do
  let (mdSources, rawAssets) ← collectSources
  let mut routes : Array SubmoduleRoute := #[]

  -- Copy non-Markdown source files (e.g. .hs, .rs, .ml) directly
  for segs in rawAssets do
    let srcFile := segs.foldl (· / ·) ("." : FilePath)
    let dstFile := segs.foldl (· / ·) destination
    if let some parent := dstFile.parent then
      IO.FS.createDirAll parent
    let bytes ← IO.FS.readBinFile srcFile
    IO.FS.writeBinFile dstFile bytes

  -- Render Markdown pages through MD4Lean + Static.render (KaTeX + highlight.js)
  for src in mdSources do
    let (pageHtml, modDate) ← renderMarkdownPage src
    let rendered ← Static.render pageHtml
    let serialized := Html.doctype ++ "\n" ++ rendered.asString
    let dirOut := src.relSegments.foldl (· / ·) destination
    IO.FS.createDirAll dirOut
    IO.FS.writeFile (dirOut / "index.html") serialized
    -- For non-index Markdown files (like `13/exercises.md`), also emit `13/exercises.html`;
    -- for `README.md` inside a directory without `index.md`, also emit `<dir>/index.html`.
    if !src.isIndex then
      let lastSeg := src.relSegments.getLast?.getD "page"
      let parentDir := src.relSegments.dropLast.foldl (· / ·) destination
      IO.FS.createDirAll parentDir
      IO.FS.writeFile (parentDir / (lastSeg ++ ".html")) serialized
      if lastSeg == "README" && !(← (parentDir / "index.html").pathExists) then
        IO.FS.writeFile (parentDir / "index.html") serialized
    routes := routes.push { path := src.relSegments, modified := modDate }

  return routes

end JcbSite.Submodules
