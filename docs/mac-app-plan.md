# Plan: MD Preview as a real Mac app

Status: **M1–M5 shipped** — the native app is the primary MD Preview
(`~/Applications/MD Preview.app`); the droplet sources stay in `app/` as the
legacy browser path. See "Shipped" below for what each milestone delivered.

## Shipped

- **M1** — `mac/main.swift`: WKWebView window, bundled editor, in-memory
  injection via `window.mde.load`, persistent localStorage, window frame
  autosaved.
- **M2** — `⌘S` walks editor `save()` → `webkit.messageHandlers.mde` →
  native overwrite alert → write to the opened file's real path; `⌘O` native
  open panel. Headless smoke test: `MDPREVIEW_SELFTEST=<file>` runs the full
  editor→native save loop with no dialogs.
- **M3** — `mac/Assets/AppIcon.icns`, bundle registration, installed as
  `~/Applications/MD Preview.app`. Amendment (Dec 26): the doc-type claim is
  `LSHandlerRank = Default` for `net.daringfireball.markdown` (was
  Alternate) — the retired droplet had been squatting on the `.md`
  association, making double-clicks go nowhere; it was unregistered with
  `lsregister -u` and MD Preview is now the default `.md` handler.
- **M4** — reopen in place (odoc events before the window exists are queued;
  that race was a real EXC_BREAKPOINT crash), untitled documents via
  `⌘N`, native Save/Cancel/Don't-Save panel on close and quit, window title
  with `— Edited` state.
- **M5 — panes** (editor-side, Dec 23–25): up to three side-by-side
  documents. The **+** floats in the gutter right of the content, centered
  in the viewport; it opens files into new panes (also accepts drops). One
  pane is focused and owns the single-document editing state — switching
  panes swaps that state in place, so the classic engine is untouched.
  Switch panes with `←/→` or `h`/`l`; move the selected block into the
  prev/next pane with `⇧H`/`⇧L`, `⌥⇧←/→`, `⌘⇧←/→`, or drag & drop; `×`
  closes a pane (dirty-confirm). All panes persist via localStorage (v2
  format; old single-doc saves migrate). The native bridge keeps working on
  the focused pane: `mde.load`/⌘O/open events replace the focused
  document, so the shell stays single-file — multi-file opens filling
  panes is future work.

Status: proposal for the remaining work; see M4 at the bottom. The current
setup (AppleScript droplet + bash helper + Safari tab) works;
this plan replaces the Safari tab with a proper app window and removes the Desktop
dependency. See the repo layout in the README.

## What's wrong with the current setup

1. **The editor must live on the Desktop.** The helper writes `.mdp-payload.js` next to
   `~/Desktop/mde.html` because `file://` pages can only load subresources from their own
   directory. The app should carry the editor inside its bundle instead.
2. **It's a browser tab, not an app.** No dock icon of its own, no app window, shares
   Safari's cookie/localStorage profile, Cmd+S/O can collide with browser shortcuts.
3. **Saving is a hack.** The editor uses the downloads API (or clipboard fallback) to
   "Save copy". A real app writes the file directly with a save panel.
4. **The payload handoff is a file rewrite race.** Opening two files quickly rewrites the
   same static `.js` file; the second `open` may win. A real app passes the document in
   memory.

## Target architecture

A single-window AppKit app, no Xcode project needed: one Swift file compiled with
`swiftc`, wrapping the existing `editor/mde.html` in a `WKWebView`.

```
mac/
  main.swift          # NSApplication bootstrap + AppDelegate + WebView setup
build/
  build.sh            # builds both: the legacy droplet and the Mac app
```

### Key decisions

- **Editor stays `mde.html`.** The same file keeps working in a browser. The app adds a
  small JS API to it (see below) and falls back to the payload path when absent, so the
  browser version is unaffected.
- **Document injection in memory.** The app calls
  `webView.evaluateJavaScript("window.mde.load(name, md)")` after the page loads. No
  `.mdp-payload.js`, no Desktop, no race.
- **Persisted storage.** Use the default `WKWebsiteDataStore` so the editor's existing
  localStorage autosave (`md-block-editor:v1`) keeps working across launches.

### Small changes to mde.html (backward compatible)

Add a tiny bridge near the end of the script:

```js
window.mde = {
  load: (name, md) => { load(md, name, true); },
  markdown: () => joined(),
  onSave: null,            // app sets this; editor calls it instead of downloading
};
```

`save()` checks `window.mde.onSave` first: if present, call it with `(name, joined())`
and let the app show the NSSavePanel; otherwise keep the current download/clipboard
behavior. Nothing else in the editor changes.

### Native side (main.swift)

- `NSApplication` + `NSWindow` (min ~700×500, remember frame in NSUserDefaults).
- `WKWebView` loads `Bundle.main.url(forResource: "mde", withExtension: "html")` from
  `Resources/`.
- `WKScriptMessageHandler` on channel `"mde"`: messages `save(name, md)` → NSSavePanel
  and write to disk; `open` → NSOpenPanel for `.md` files, then inject via `mde.load`.
- Menu: standard File menu with Open… (Cmd+O), Save… (Cmd+S) — routed to the same
  handlers, so the web layer never sees the browser-colliding shortcuts.
- Drag & drop: keep the editor's existing HTML drop handling; it already works.
- App icon: simple `.icns` (markdown glyph on paper), dock presence for free.

### Bundle / registration

- Bundle id: reuse `com.soobrosa.mdpreview`. Name: **MD Preview**.
- Same `CFBundleDocumentTypes` (`.md`, `net.daringfireball.markdown`), so Finder
  "Open With" works. Optionally set `LSHandlerRank: Alternate` so it doesn't steal
  `.md` from whatever the user currently opens them with.
- Build: `swiftc mac/main.swift -o MDPreview.app/Contents/MacOS/MDPreview` with an
  `Info.plist` and `editor/mde.html` copied into `Resources/`.

## Milestones

1. **M1 — window:** Swift app opens a WKWebView with the bundled `mde.html`; inject
   `disk-cleanup.md` via `mde.load`; localStorage autosave persists across relaunch.
2. **M2 — file IO:** Cmd+S opens a save panel and writes the file; Cmd+O opens a picker;
   both also reachable from the File menu. Remove downloads/clipboard path when app API
   present.
3. **M3 — app identity:** icon, dock name, Finder open-with registration, window-frame
   persistence. Then delete the Desktop dependency: helper and `.mdp-payload.js` stay
   only for the legacy browser path (or get retired).
4. **M4 — polish:** open the *same* file on repeat launches updates in place
   (no new window), `hashchange`-style "open another .md reuses the tab" equivalent,
   untitled-document handling, confirm-on-close when dirty (native panel instead of the
   in-page 5-second arm).
5. **M5 — panes:** side-by-side documents (max 3) with a **+** gutter column,
   cross-pane block moves (`⇧H`/`⇧L`, `⌥⇧←/→`, `⌘⇧←/→`, drag), per-pane
   dirty dots, and multi-document localStorage persistence.

## Risks / notes

- WKWebView + `file://`: load the editor via `loadFileURL(_:allowingReadAccessTo:)`
  scoped to the bundle Resources dir; no subresource needs exist (marked.js is inline).
- `light-dark()` CSS and `color-mix` need macOS 12+ (Info.plist already declares 12.0);
  Safari 15.4+ engine in WKWebView — verify on the installed OS at M1.
- AppleScript droplet stays in the repo as the zero-dependency fallback; the Mac app
  supersedes it at M3.
