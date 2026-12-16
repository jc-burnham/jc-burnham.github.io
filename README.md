# jcburnham.com

Personal website of J.C. Burnham, built with
[Verso](https://github.com/leanprover/verso) in [Lean 4](https://lean-lang.org/)
and packaged hermetically with Nix.

Styled in a neutral greyscale Tufte layout (with floating right-margin sidenotes
and light/dark mode) set in [Paper Mono](https://paper.design/mono).

## Layout

- `Main.lean` — site route tree, static mounts, and generator entry point
- `Dev.lean` — local watch/rebuild/live-reload server using Lean's standard library
- `JcbSite/Shell.lean` — shared HTML document shell, navigation, and metadata
- `JcbSite/Theme.lean` — Verso theme, post/page templates, and build pipeline
- `JcbSite/Submodules.lean` — build-time `MD4Lean` renderer for textbook-note git submodules under `projects/`
- `JcbSite/Static.lean` — accessible HTML transforms, Tufte sidenotes, and build-time KaTeX/highlight.js bridge
- `JcbSite/Discovery.lean` — generated `sitemap.xml`, Atom `feed.xml`, and legacy `.html` redirects
- `JcbSite/*.lean` — pages (`FrontPage.lean`, `About.lean`, `Posts.lean`)
- `JcbSite/Posts/*.lean` — native Verso blog posts (elaborated Lean 4 code blocks, KaTeX math, Tufte sidenotes)
- `static_files/` — greyscale Tufte CSS, Paper Mono variable webfont, favicon, and theme/sidenote script
- `site_root/` — files mounted at the site root (`CNAME`, `robots.txt`)
- `projects/` — textbook-note git submodules rendered into the site theme during the build

## Building & Previewing

### Hermetic Nix build

```sh
nix build .#site
```

Produces the complete static site in `./result/` (`nix build` is an alias for
`nix build .#site`). Verso and `MD4Lean` dependencies are precompiled in a
separate `.#versoDeps` derivation so content and style edits rebuild quickly.

### Live-reload local preview

```sh
nix run .#dev
```

Serves a live-reloading preview at <http://127.0.0.1:8000> (pass `-- --port 8001`
for a custom port or `-- --drafts` to include draft posts). On first run, the
wrapper automatically seeds `.lake/packages` from the flake's precompiled
`versoDeps` store path so no network fetch is needed.

### Interactive Lean shell

```sh
nix develop
lake build
lake exe generate-site --output _site
miniserve _site --index index.html --interfaces 127.0.0.1 --port 8000
```

## Writing a Post

1. Create `JcbSite/Posts/MyPost.lean`:

   ```lean
   import VersoBlog
   open Verso Genre Blog

   #doc (Post) "My Post Title" =>

   %%%
   authors := ["J.C. Burnham"]
   date := {year := 2026, month := 12, day := 16}
   %%%

   Prose in Verso markup with _emphasis_, `*bold*`, inline math `` $`e^{i\pi} + 1 = 0` ``,
   and Tufte right-margin sidenotes.[^1]

   [^1]: Sidenotes float in the right margin on wide viewports and expand inline on mobile.

   ```leanInit example
   ```

   ```lean example
   #check Nat.add_comm
   ```
   ```

2. Import `JcbSite.Posts.MyPost` in `JcbSite.lean` and list it under `"posts"`
   in `Main.lean`.

## Domain & Redirect Configuration (`jcburnham.com`)

`site_root/CNAME` sets the GitHub Pages custom domain to `jcburnham.com`, and
`.github/workflows/deploy.yml` deploys `nix build .#site` to GitHub Pages on push
to `main`.

1. **DNS for `jcburnham.com`** (pointing to GitHub Pages):
   - Apex `A` records (`@`):
     - `185.199.108.153`
     - `185.199.109.153`
     - `185.199.110.153`
     - `185.199.111.153`
   - Apex `AAAA` records (`@`):
     - `2606:50c0:8000::153`
     - `2606:50c0:8001::153`
     - `2606:50c0:8002::153`
     - `2606:50c0:8003::153`
   - `CNAME` record for `www`: `jc-burnham.github.io.` (with **DNS only** / grey cloud enabled across all `jcburnham.com` records)
   - In GitHub repository **Settings → Pages**, set Custom domain to
     `jcburnham.com` and enable **Enforce HTTPS**.

2. **Redirecting `johnchandlerburnham.com` → `jcburnham.com` (Cloudflare)**:
   - Keep `johnchandlerburnham.com` (`@` and `www`) proxied (orange-cloud) in
     Cloudflare DNS (e.g., `AAAA` `@` → `100::` proxied, `CNAME` `www` → `@`
     proxied).
   - In Cloudflare **Rules → Redirect Rules**, create a Single Redirect rule:
     - **When incoming requests match**: Hostname is in
       `{"johnchandlerburnham.com", "www.johnchandlerburnham.com"}`
     - **Then**: Dynamic `301` redirect to
       `concat("https://jcburnham.com", http.request.uri.path)` with
       **Preserve query string** enabled.

3. **Optional Bluesky handle migration (`@jcburnham.com`)**:
   - The site links to Bluesky via your permanent AT Protocol DID
     (`did:plc:fyiijsnw67kqzpoxzljic3fg`), so it works both before and after
     changing handles.
   - To switch your handle to `@jcburnham.com`, add a DNS `TXT` record at
     `_atproto.jcburnham.com` with value `did=did:plc:fyiijsnw67kqzpoxzljic3fg`
     and verify it in Bluesky **Settings → Account → Handle**.
