import VersoBlog

open Verso Doc Genre Blog
open Lean

/-!
Named code fences for non-Lean languages. Each registered name lets Verso pages
and posts write ```haskell / ```rust / … fences; the block renders as
`<pre><code class="language-X">…</code></pre>` and is highlighted at build time.
-/

private def hljsBlock (lang : String) : Verso.Doc.Elab.CodeBlockExpanderOf NoArgs :=
  fun ⟨⟩ str =>
    ``(Block.other
        (Blog.BlockExt.blob
          (Verso.Output.Html.tag "pre" #[]
            (Verso.Output.Html.tag "code" #[("class", $(quote s!"language-{lang}"))]
              (Verso.Output.Html.text true $(quote str.getString)))))
        #[])

@[code_block] def haskell : Verso.Doc.Elab.CodeBlockExpanderOf NoArgs := hljsBlock "haskell"
@[code_block] def ocaml : Verso.Doc.Elab.CodeBlockExpanderOf NoArgs := hljsBlock "ocaml"
@[code_block] def rust : Verso.Doc.Elab.CodeBlockExpanderOf NoArgs := hljsBlock "rust"
@[code_block] def nix : Verso.Doc.Elab.CodeBlockExpanderOf NoArgs := hljsBlock "nix"
@[code_block] def toml : Verso.Doc.Elab.CodeBlockExpanderOf NoArgs := hljsBlock "toml"
@[code_block] def bash : Verso.Doc.Elab.CodeBlockExpanderOf NoArgs := hljsBlock "bash"
@[code_block] def sh : Verso.Doc.Elab.CodeBlockExpanderOf NoArgs := hljsBlock "bash"
@[code_block] def vim : Verso.Doc.Elab.CodeBlockExpanderOf NoArgs := hljsBlock "vim"
@[code_block] def c : Verso.Doc.Elab.CodeBlockExpanderOf NoArgs := hljsBlock "c"
@[code_block] def python : Verso.Doc.Elab.CodeBlockExpanderOf NoArgs := hljsBlock "python"
@[code_block] def json : Verso.Doc.Elab.CodeBlockExpanderOf NoArgs := hljsBlock "json"
@[code_block] def yaml : Verso.Doc.Elab.CodeBlockExpanderOf NoArgs := hljsBlock "yaml"

/-- Allow Markdown links inside `#` section headings so Verso extracts plain link
text for `titleString`, TOC entries, and anchor slugs without error. -/
@[inline_to_string Lean.Doc.Syntax.link]
def linkInlineToString : Verso.Doc.Elab.InlineToString
  | env, .node _ `Lean.Doc.Syntax.link #[_, txt, _, _] =>
    some <| Verso.Doc.Elab.inlineToString env txt
  | _, _ => none
