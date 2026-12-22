// MD Preview — native shell.
// M1: single-window WKWebView around the bundled editor, documents injected
//     in memory via window.mde.load, localStorage persistent.
// M2: native file IO — Cmd+S walks editor save() -> messageHandlers.mde ->
//     NSAlert overwrite confirm -> write to the opened file's real path;
//     Cmd+O shows a native open panel. A menu bar exists so Cmd+O/Cmd+S are
//     intercepted before the web layer (other shortcuts reach the page).
// MDPREVIEW_SELFTEST=<path>: headless smoke test — inject the file, save it
//     back through the full editor->native loop, exit 0/1. No dialogs shown.
import AppKit
import WebKit
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    private var window: NSWindow!
    private var webView: WKWebView!
    private var pending: [(name: String, md: String)] = []
    private var ready = false
    private var openURL: URL?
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
        window.contentView = webView
        window.title = "MD Preview"
        window.minSize = NSSize(width: 640, height: 420)
        window.setFrameAutosaveName("MDPreviewMainWindow")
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
        fileMenu.addItem(withTitle: "Open…", action: #selector(showOpenPanel), keyEquivalent: "o")
        fileMenu.addItem(withTitle: "Save", action: #selector(saveFromMenu), keyEquivalent: "s")
        fileItem.submenu = fileMenu
        main.addItem(fileItem)

        NSApp.mainMenu = main
    }

    @objc private func saveFromMenu() {
        webView.evaluateJavaScript("window.mde.save()", completionHandler: nil)
    }

    @objc private func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.markdown, .plainText]
        panel.beginSheetModal(for: window) { resp in
            guard resp == .OK, let url = panel.url,
                  let md = try? String(contentsOf: url, encoding: .utf8) else { return }
            self.openURL = url
            self.pending.append((url.lastPathComponent, md))
            self.flushPending()
        }
    }

    // MARK: open events

    func application(_ sender: NSApplication, open urls: [URL]) {
        for url in urls where ["md", "markdown", "txt"].contains(url.pathExtension.lowercased()) {
            if let md = try? String(contentsOf: url, encoding: .utf8) {
                openURL = url
                pending.append((url.lastPathComponent, md))
            } else {
                NSLog("mdpreview: could not read \(url.lastPathComponent)")
            }
        }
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
        default:
            break
        }
    }

    private func nativeSave(name: String, md: String) {
        let write: (URL) -> Void = { url in
            do {
                try md.data(using: .utf8)?.write(to: url)
                self.openURL = url
                NSLog("mdpreview: saved \(md.count) chars to \(url.path)")
                self.webView.evaluateJavaScript("window.mde.saved(true, \(AppDelegate.jsString(url.lastPathComponent)))", completionHandler: nil)
                if self.selftestPath != nil { exit(0) }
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
        if let url = openURL {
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
