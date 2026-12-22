# MD Preview

Turns [`editor/mde.html`](editor/mde.html) — a single-file, keyboard-driven Markdown
block editor — into a Mac "app": drop or open any `.md` file and it appears rendered as
blocks you can navigate, reorder, merge, and edit.

## Current setup (works today)

**MD Preview.app** is an AppleScript droplet in `~/Applications`. Open/drop a `.md` file
on it and it:

1. Runs `app/mdpreview-helper`, which rewrites `~/Desktop/.mdp-payload.js` with the
   document (JSON in `window.__MDPREVIEW__`, `<` escaped so a literal `</script>` in the
   doc can't break the page).
2. Opens `file:///Users/soobrosa/Desktop/mde.html` in the default browser, which reads
   the payload and shows the document.

Constraints: the editor and payload must stay on the Desktop (`file://` pages only load
subresources from their own directory), and the editor appears as a browser tab.

## Repo layout

```
app/main.applescript    # droplet source (decompiled from the built app)
app/mdpreview-helper    # bash helper: md file -> payload -> open editor
app/Info.plist          # document-type registration used by the build
editor/mde.html         # the editor (marked.js inlined, no network deps at runtime)
build/build.sh          # rebuilds MD Preview.app from the sources above
docs/mac-app-plan.md    # plan for replacing the browser tab with a real Mac app
```

## Build

```bash
build/build.sh                               # -> build/MD Preview.app
cp -R 'build/MD Preview.app' ~/Applications/ # install
```

Test: `open -a MD Preview some-file.md`, or run the helper directly:
`'~/Applications/MD Preview.app/Contents/Resources/mdpreview-helper' notes.md`.

## Next: real Mac app

A WKWebView wrapper that bundles the editor, injects documents in memory, and writes
files with a native save panel — see [`docs/mac-app-plan.md`](docs/mac-app-plan.md).
