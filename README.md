# MD Preview

A keyboard-driven Markdown **block editor**: a document renders as blocks you
can navigate, reorder, merge, and edit in place. Ships two ways:

- **Native Mac app** (`mac/`) — a WKWebView shell around the bundled editor.
  Own window, dock icon, `⌘N`/`⌘O`/`⌘S`, and `⌘S` writes the real file you
  opened (with an overwrite confirm). This is the primary product.
- **Legacy browser path** (`app/`) — an AppleScript droplet that opens any
  `.md` in a browser tab via `editor/mde.html` + a payload handoff. Kept as a
  fallback; superseded by the native app.

## Install (Mac)

```bash
build/build.sh                                # builds both apps into build/
cp -R 'build/MD Preview Mac.app' /Applications/   # or wherever you like
```

Requires Xcode Command Line Tools (`xcode-select --install`). Apps built
locally are not quarantined — no Gatekeeper warnings.

## Share it

The repo is public (https://github.com/soobrosa/mdpreview), so technical
users can clone and build — locally-built apps get no Gatekeeper warnings.

For everyone else, `build/package.sh` produces **`build/MD Preview.zip`**
(app + install notes). The app is ad-hoc signed, so people who *download*
the zip must run one command after unzipping:

```bash
xattr -dr com.apple.quarantine ~/Applications/MD\ Preview.app
```

Proper signing (Developer ID + notarization, no warnings for anyone) needs an
Apple Developer Program membership ($99/yr) — `package.sh` picks it up
automatically once a certificate exists. Full details in
[`docs/SHARING.md`](docs/SHARING.md).

## The editor

`editor/mde.html` is a single self-contained file (marked.js inlined, works
offline in any browser). Rendered document as blocks; keys shown in the app
via `Tab`:

- Move: arrows or `k`/`j`, `⌘↑/⌘↓` or `g`/`G` first/last, `Alt↑/↓` move block
- Panes: **+** on the right opens another `.md` in a side-by-side column
  (max 3); `←/→` or `h`/`l` switch panes, `⇧H`/`⇧L`, `⌥⇧←/→` or `⌘⇧←/→`
  move a block between documents (drag works too), `×` closes a pane
- Edit: `Enter` (raw Markdown), `Ctrl+Enter` keep / `Esc` discard
- Change: `Del`/`d` delete, `x` cut, `o`/`O` new block, `y` duplicate, `m` merge,
  `u`/`⌘Z` undo, `⇧⌘Z` redo, `⌘C` copy block as Markdown, `⌘V` paste Markdown
  as blocks

Documents autosave to localStorage; open/drop a `.md` to load it. Saving
writes back over the file you opened (native app) or saves a same-named copy
(browser).

## Repo layout

```
editor/mde.html         # the editor (single file, no network deps at runtime)
mac/main.swift          # native WKWebView shell (M1–M4 complete)
mac/Info.plist          # bundle config: .md handler, icon
app/                    # legacy droplet source + helper + build inputs
build/build.sh          # builds droplet app and native app from source
build/package.sh        # zips the native app for sharing (signs when possible)
docs/mac-app-plan.md    # design notes + milestone log for the native app
docs/SHARING.md         # distribution details (signing, quarantine, source)
```

## Verification

Headless smoke test of the native save path (no dialogs):

```bash
MDPREVIEW_SELFTEST=/tmp/test.md 'build/MD Preview Mac.app/Contents/MacOS/MD Preview'
```

Injects the file and saves it back through the full editor → native loop,
then exits 0/1.
