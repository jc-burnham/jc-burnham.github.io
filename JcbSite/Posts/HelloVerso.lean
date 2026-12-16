import VersoBlog

open Verso Genre Blog

#doc (Post) "Hello, Verso" =>

%%%
authors := ["J.C. Burnham"]
date := {year := 2026, month := 12, day := 16}
draft := true
%%%

Draft template demonstrating Verso blog posts with elaborated Lean 4 code blocks
and Tufte right-margin sidenotes.[^sidenote]

[^sidenote]: Footnotes written with `[^label]` float in the right margin on wide viewports and expand inline on narrow screens.

```leanInit demo
```

```lean demo
def greet (name : String) : String :=
  s!"Hello from Lean 4, {name}."

#check greet
```
