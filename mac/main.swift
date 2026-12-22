// MD Preview — native shell (M1): a single-window WKWebView around the bundled
// editor. Documents are injected in memory via window.mde.load; localStorage
// autosave persists through the default WKWebsiteDataStore.
import AppKit
import WebKit

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate {
    private var window: NSWindow!
    private var webView: WKWebView!
    private var pending: [(name: String, md: String)] = []
    private var ready = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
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
    }

    // Files passed at launch (Finder open, `open -a MD Preview x.md`) and
    // open-events while running both land here.
    func application(_ sender: NSApplication, open urls: [URL]) {
        for url in urls where ["md", "markdown", "txt"].contains(url.pathExtension.lowercased()) {
            if let md = try? String(contentsOf: url, encoding: .utf8) {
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
        // M1 diagnostics: confirm the autosave store survived the relaunch.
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
            webView.evaluateJavaScript("window.mde.load(\(jsString(doc.name)), \(jsString(doc.md)))", completionHandler: nil)
        }
        pending.removeAll()
    }

    private func jsString(_ s: String) -> String {
        guard let data = try? JSONEncoder().encode(s),
              let json = String(data: data, encoding: .utf8) else { return "''" }
        return json
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
