// MD Preview — native shell.
// M1: single-window WKWebView around the bundled editor, documents injected
//     in memory via window.mde.load, localStorage persistent.
// M2: native file IO — Cmd+S walks editor save() -> messageHandlers.mde ->
//     NSAlert overwrite confirm -> write to the opened file's real path;
//     Cmd+O shows a native open panel. A menu bar exists so Cmd+O/Cmd+S are
//     intercepted before the web layer (other shortcuts reach the page).
// M4: the editor reports doc/dirty state; closing or quitting with unsaved
//     edits shows a native Save/Cancel/Don't Save panel; File > New (Cmd+N)
//     starts an untitled doc; reopen events update the running window.
// MDPREVIEW_SELFTEST=<path>: headless smoke test — inject the file, save it
//     back through the full editor->native loop, exit 0/1. No dialogs shown.
import AppKit
import WebKit
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKScriptMessageHandler, NSWindowDelegate {
    private var window: NSWindow!
    private var webView: WKWebView!
    private var pending: [(name: String, md: String)] = []
    private var ready = false
    private var openURL: URL?
    private var dirty = false
    private var currentName = "untitled.md"
    private let selftestPath = ProcessInfo.processInfo.environment["MDPREVIEW_SELFTEST"]

    func applicationDidFinishLaunching(_ notification: Notification) {
        makeMenu()

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.userContentController.add(self, name: "mde")
        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.autoresizingMask = [.width, .height]

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 740),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        // Code-created windows are released on close by default; the app keeps
        // running and reuses this one, so that would leave a dangling pointer.
        window.isReleasedWhenClosed = false
        window.contentView = webView
        window.title = currentName
        window.minSize = NSSize(width: 640, height: 420)
        window.setFrameAutosaveName("MDPreviewMainWindow")
        window.delegate = self
        window.makeKeyAndOrderFront(nil)

        if let url = Bundle.main.url(forResource: "mde", withExtension: "html", subdirectory: "editor") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            NSLog("mdpreview: bundled editor/mde.html not found")
        }
        NSApp.activate(ignoringOtherApps: true)

        if let path = selftestPath {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.runSelfTest(path: path) }
        }
    }

    // MARK: menu

    private func makeMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit MD Preview",
                        action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "New", action: #selector(newDocument), keyEquivalent: "n")
        fileMenu.addItem(withTitle: "Open…", action: #selector(showOpenPanel), keyEquivalent: "o")
        fileMenu.addItem(NSMenuItem.separator())
        fileMenu.addItem(withTitle: "Save", action: #selector(saveFromMenu), keyEquivalent: "s")
        fileItem.submenu = fileMenu
        main.addItem(fileItem)

        // Edit menu: its key equivalents (Cmd+C/V/X/A/Z) must exist in the
        // responder chain or WKWebView text views never see them. The nil
        // target lets the first responder (WKContentView) handle them.
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: Selector(("cut:")), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: Selector(("copy:")), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: Selector(("paste:")), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: Selector(("selectAll:")), keyEquivalent: "a")
        editItem.submenu = editMenu
        main.addItem(editItem)

        NSApp.mainMenu = main
    }

    @objc private func newDocument() {
        openURL = nil
        showWindow()
        webView.evaluateJavaScript("window.mde.new()", completionHandler: nil)
    }

    @objc private func saveFromMenu() {
        webView.evaluateJavaScript("window.mde.save()", completionHandler: nil)
    }

    @objc private func showOpenPanel() {
        showWindow()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.markdown, .plainText]
        panel.beginSheetModal(for: window) { resp in
            guard resp == .OK, let url = panel.url,
                  let md = try? String(contentsOf: url, encoding: .utf8) else { return }
            self.inject(name: url.lastPathComponent, md: md, url: url)
        }
    }

    // MARK: open events (Finder, `open -a`, repeat launches)

    func application(_ sender: NSApplication, open urls: [URL]) {
        for url in urls where ["md", "markdown", "txt"].contains(url.pathExtension.lowercased()) {
            if let md = try? String(contentsOf: url, encoding: .utf8) {
                inject(name: url.lastPathComponent, md: md, url: url)
            } else {
                NSLog("mdpreview: could not read \(url.lastPathComponent)")
            }
        }
        // The odoc event can arrive during finish-launching, before the window
        // exists (this crashed as an implicit-unwrap trap once already).
        showWindow()
        flushPending()
    }

    // Dock click after the window was closed.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showWindow() }
        return true
    }

    private func showWindow() {
        guard window != nil else { return }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func inject(name: String, md: String, url: URL?) {
        openURL = url
        pending.append((name, md))
        flushPending()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        NSLog("mdpreview: editor page loaded")
        webView.evaluateJavaScript("localStorage.getItem('md-block-editor:v1')") { result, _ in
            if let s = result as? String, let data = s.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let name = obj["name"] as? String {
                NSLog("mdpreview: autosave holds '\(name)' (\(s.count) bytes)")
            } else {
                NSLog("mdpreview: autosave empty")
            }
        }
        flushPending()
    }

    private func flushPending() {
        guard ready, !pending.isEmpty else { return }
        for doc in pending {
            NSLog("mdpreview: injecting '\(doc.name)'")
            webView.evaluateJavaScript("window.mde.load(\(Self.jsString(doc.name)), \(Self.jsString(doc.md)))", completionHandler: nil)
        }
        pending.removeAll()
    }

    // MARK: messages from the editor

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        switch body["kind"] as? String {
        case "save":
            nativeSave(name: body["name"] as? String ?? "untitled.md",
                       md: body["md"] as? String ?? "")
        case "open":
            showOpenPanel()
        case "doc":
            if let n = body["name"] as? String { currentName = n }
            dirty = body["dirty"] as? Bool ?? false
            syncTitle()
        case "dirty":
            dirty = body["dirty"] as? Bool ?? true
            syncTitle()
        default:
            break
        }
    }

    private func syncTitle() {
        window.title = dirty ? "\(currentName) — Edited" : currentName
    }

    private func nativeSave(name: String, md: String, confirm: Bool = true, thenClose: Bool = false) {
        let write: (URL) -> Void = { url in
            do {
                try md.data(using: .utf8)?.write(to: url)
                self.openURL = url
                self.currentName = url.lastPathComponent
                self.dirty = false
                self.syncTitle()
                NSLog("mdpreview: saved \(md.count) chars to \(url.path)")
                self.webView.evaluateJavaScript("window.mde.saved(true, \(Self.jsString(url.lastPathComponent)))", completionHandler: nil)
                if self.selftestPath != nil { exit(0) }
                if thenClose { self.window.close() }
            } catch {
                NSLog("mdpreview: save failed: \(error)")
                self.webView.evaluateJavaScript("window.mde.saved(false, '')", completionHandler: nil)
                if self.selftestPath != nil { exit(1) }
            }
        }

        if selftestPath != nil {                       // headless: no dialogs
            write(URL(fileURLWithPath: selftestPath!))
            return
        }
        if confirm, let url = openURL {
            let alert = NSAlert()
            alert.messageText = "Do you want to overwrite \(url.lastPathComponent)?"
            alert.informativeText = url.path
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Overwrite")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn {
                write(url)
            } else {
                webView.evaluateJavaScript("window.mde.saved(false, '')", completionHandler: nil)
            }
        } else if let url = openURL, !confirm {
            write(url)
        } else {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = name
            panel.allowedContentTypes = [.markdown]
            panel.beginSheetModal(for: window) { resp in
                if resp == .OK, let url = panel.url { write(url) }
                else { self.webView.evaluateJavaScript("window.mde.saved(false, '')", completionHandler: nil) }
            }
        }
    }

    // MARK: close / quit with unsaved edits

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard dirty, selftestPath == nil else { return true }
        return handleUnsaved()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard dirty, selftestPath == nil else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Do you want to save the changes to \(openURL?.lastPathComponent ?? currentName)?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don't Save")
        alert.buttons[0].keyEquivalent = "\r"
        alert.buttons[1].keyEquivalent = "\u{1b}"
        switch alert.runModal() {
        case .alertFirstButtonReturn:      // Save, then quit
            webView.evaluateJavaScript("window.mde.markdown()") { result, _ in
                let md = result as? String ?? ""
                if let url = self.openURL {
                    try? md.data(using: .utf8)?.write(to: url)
                    self.dirty = false
                    self.syncTitle()
                    sender.reply(toApplicationShouldTerminate: true)
                } else {
                    sender.reply(toApplicationShouldTerminate: false)
                }
            }
            return .terminateLater
        case .alertThirdButtonReturn:      // Don't Save
            return .terminateNow
        default:                           // Cancel
            return .terminateCancel
        }
    }

    private func handleUnsaved() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Do you want to save the changes to \(openURL?.lastPathComponent ?? currentName)?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don't Save")
        alert.buttons[0].keyEquivalent = "\r"
        alert.buttons[1].keyEquivalent = "\u{1b}"
        switch alert.runModal() {
        case .alertFirstButtonReturn:      // Save, then close
            webView.evaluateJavaScript("window.mde.markdown()") { result, _ in
                let md = result as? String ?? ""
                if self.openURL != nil {
                    self.nativeSave(name: self.currentName, md: md, confirm: false, thenClose: true)
                } else {
                    let panel = NSSavePanel()
                    panel.nameFieldStringValue = self.currentName
                    panel.allowedContentTypes = [.markdown]
                    panel.beginSheetModal(for: self.window) { resp in
                        guard resp == .OK, let url = panel.url else { return }
                        do {
                            try md.data(using: .utf8)?.write(to: url)
                            self.openURL = url
                            self.currentName = url.lastPathComponent
                            self.dirty = false
                            self.syncTitle()
                            self.webView.evaluateJavaScript("window.mde.saved(true, \(AppDelegate.jsString(url.lastPathComponent)))", completionHandler: nil)
                            self.window.close()
                        } catch {
                            NSLog("mdpreview: save failed: \(error)")
                        }
                    }
                }
            }
            return false
        case .alertThirdButtonReturn:      // Don't Save
            dirty = false
            return true
        default:                           // Cancel
            return false
        }
    }

    // MARK: selftest

    private func runSelfTest(path: String) {
        guard let md = try? String(contentsOfFile: path, encoding: .utf8) else {
            NSLog("mdpreview: selftest cannot read \(path)")
            exit(1)
        }
        let name = (path as NSString).lastPathComponent
        NSLog("mdpreview: selftest injecting '\(name)', then saving through the editor")
        webView.evaluateJavaScript("window.mde.load(\(Self.jsString(name)), \(Self.jsString(md)))", completionHandler: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.webView.evaluateJavaScript("window.mde.save()", completionHandler: nil)
        }
    }

    private static func jsString(_ s: String) -> String {
        guard let data = try? JSONEncoder().encode(s),
              let json = String(data: data, encoding: .utf8) else { return "''" }
        return json
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
