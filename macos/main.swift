// HandMap for macOS: a native window around the web editor (web/editor.html).
// The page talks to this app through `window.webkit.messageHandlers.handmap`
// for save panels, vector PDF export, opening documents and the clipboard.
import Cocoa
import UniformTypeIdentifiers
import WebKit

/// WebKit only draws fonts that ship with macOS. Handwriting faces such as 手札體 are optional
/// downloads, so the page asks the app for them: we copy the installed face's tables into a
/// standalone OpenType file in memory and hand it to the page as a FontFace. Nothing is bundled.
enum LocalFont {
    private static var cache: [String: Data] = [:]
    private static let lock = NSLock()

    static func data(family: String) -> Data? {
        lock.lock(); defer { lock.unlock() }
        if let d = cache[family] { return d }
        let desc = CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: family] as CFDictionary)
        let font = CTFontCreateWithFontDescriptor(desc, 40, nil)
        guard (CTFontCopyFamilyName(font) as String) == family,
              let tagsRef = CTFontCopyAvailableTables(font, CTFontTableOptions(rawValue: 0)) else { return nil }
        // The array holds raw CTFontTableTag values, not CFNumbers.
        let tags: [UInt32] = (0..<CFArrayGetCount(tagsRef)).map {
            UInt32(truncatingIfNeeded: UInt(bitPattern: CFArrayGetValueAtIndex(tagsRef, $0)))
        }
        var tables: [(UInt32, Data)] = []
        for tag in tags.sorted() {
            if let t = CTFontCopyTable(font, tag, CTFontTableOptions(rawValue: 0)) { tables.append((tag, t as Data)) }
        }
        guard !tables.isEmpty else { return nil }
        let cff = tables.contains { $0.0 == 0x43464620 } // 'CFF '
        var out = Data()
        func u32(_ v: UInt32) { var b = v.bigEndian; out.append(Data(bytes: &b, count: 4)) }
        func u16(_ v: UInt16) { var b = v.bigEndian; out.append(Data(bytes: &b, count: 2)) }
        let n = UInt16(tables.count)
        var pow2: UInt16 = 1, log2: UInt16 = 0
        while pow2 * 2 <= n { pow2 *= 2; log2 += 1 }
        u32(cff ? 0x4F54544F : 0x00010000)
        u16(n); u16(pow2 * 16); u16(log2); u16(n * 16 - pow2 * 16)
        var offset = UInt32(12 + 16 * tables.count)
        var body = Data()
        for (tag, data) in tables {
            var sum: UInt32 = 0
            let padded = data + Data(repeating: 0, count: (4 - data.count % 4) % 4)
            padded.withUnsafeBytes { raw in
                for i in stride(from: 0, to: padded.count, by: 4) {
                    let b0: UInt32 = UInt32(raw[i]) << 24
                    let b1: UInt32 = UInt32(raw[i + 1]) << 16
                    let b2: UInt32 = UInt32(raw[i + 2]) << 8
                    let b3: UInt32 = UInt32(raw[i + 3])
                    sum = sum &+ (b0 | b1 | b2 | b3)
                }
            }
            u32(tag); u32(sum); u32(offset); u32(UInt32(data.count))
            body.append(padded)
            offset += UInt32(padded.count)
        }
        out.append(body)
        cache[family] = out
        return out
    }

    static func cssFace(family: String) -> String {
        guard let d = data(family: family) else { return "" }
        return "@font-face{font-family:\"\(family)\";src:url(data:font/otf;base64,\(d.base64EncodedString()))}"
    }
}

final class PDFJob: NSObject, WKNavigationDelegate {
    private let window: NSWindow
    private let view: WKWebView
    private let size: CGSize
    private let done: (Result<Data, Error>) -> Void

    init(svg: String, size: CGSize, fontFamily: String = "", done: @escaping (Result<Data, Error>) -> Void) {
        self.size = size
        self.done = done
        view = WKWebView(frame: CGRect(origin: .zero, size: size))
        // An off-screen window gives the page a real layout pass before printing.
        window = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: size.width, height: size.height),
                          styleMask: .borderless, backing: .buffered, defer: false)
        super.init()
        window.contentView = view
        window.orderBack(nil)
        view.navigationDelegate = self
        let html = """
        <!doctype html><html><head><meta charset="utf-8">
        <style>\(fontFamily.isEmpty ? "" : LocalFont.cssFace(family: fontFamily))html,body{margin:0;padding:0;background:#fff}svg{display:block}</style></head>
        <body>\(svg)</body></html>
        """
        view.loadHTMLString(html, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Give system fonts a moment to settle before capturing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            let config = WKPDFConfiguration()
            config.rect = CGRect(origin: .zero, size: self.size)
            self.view.createPDF(configuration: config) { result in
                self.done(result)
                self.window.orderOut(nil)
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { done(.failure(error)) }
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandlerWithReply, WKUIDelegate, WKNavigationDelegate {
    var window: NSWindow!
    var web: WKWebView!
    var pdfJobs: [PDFJob] = []
    var pendingOpen: URL?
    var pageLoaded = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        let config = WKWebViewConfiguration()
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "handmap")
        web = WKWebView(frame: .zero, configuration: config)
        web.uiDelegate = self
        web.navigationDelegate = self
        if #available(macOS 13.3, *) { web.isInspectable = true }

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "HandMap"
        window.minSize = NSSize(width: 760, height: 520)
        window.contentView = web
        window.center()
        window.setFrameAutosaveName("HandMapMain")
        window.makeKeyAndOrderFront(nil)

        guard let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "web") else {
            fatalError("web/index.html is missing from the app bundle")
        }
        web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        let url = URL(fileURLWithPath: filename)
        if pageLoaded { openDocument(url) } else { pendingOpen = url }
        return true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView == web else { return }
        pageLoaded = true
        if let url = pendingOpen { pendingOpen = nil; openDocument(url) }
        if let out = ProcessInfo.processInfo.environment["HANDMAP_SELFTEST_PDF"] { selfTest(pdf: URL(fileURLWithPath: out)) }
    }

    /// `HANDMAP_SELFTEST_PDF=/tmp/x.pdf HandMap.app/Contents/MacOS/HandMap` renders the example map to a PDF and quits.
    private func selfTest(pdf out: URL) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
            self.web.evaluateJavaScript("JSON.stringify({svg: toSVG(current, true), w: current.W, h: current.H, font: FONT})") { value, error in
                guard let json = value as? String, let data = json.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let svg = obj["svg"] as? String, let w = obj["w"] as? Double, let h = obj["h"] as? Double else {
                    FileHandle.standardError.write("selftest: page not ready \(String(describing: error))\n".data(using: .utf8)!)
                    exit(1)
                }
                var job: PDFJob?
                job = PDFJob(svg: svg, size: CGSize(width: w, height: h), fontFamily: obj["font"] as? String ?? "") { result in
                    switch result {
                    case .success(let pdf): try? pdf.write(to: out); print("selftest: wrote \(out.path) \(pdf.count) bytes"); exit(0)
                    case .failure(let e): FileHandle.standardError.write("selftest: \(e)\n".data(using: .utf8)!); exit(1)
                    }
                }
                self.pdfJobs.append(job!)
            }
        }
    }

    // MARK: page -> app

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let body = message.body as? [String: Any], let cmd = body["cmd"] as? String else {
            replyHandler(nil, "bad message"); return
        }
        switch cmd {
        case "save":
            let name = body["filename"] as? String ?? "untitled"
            let data: Data
            if let b64 = body["base64"] as? String, let d = Data(base64Encoded: b64) { data = d }
            else { data = Data((body["text"] as? String ?? "").utf8) }
            if let path = body["path"] as? String, !path.isEmpty {
                write(data, to: URL(fileURLWithPath: path), reply: replyHandler)
                return
            }
            askWhereToSave(name) { url in
                guard let url else { replyHandler(nil, nil); return }
                self.write(data, to: url, reply: replyHandler)
            }

        case "pdf":
            guard let svg = body["svg"] as? String,
                  let w = body["width"] as? Double, let h = body["height"] as? Double else {
                replyHandler(nil, "bad pdf request"); return
            }
            let name = body["filename"] as? String ?? "mindmap.pdf"
            askWhereToSave(name) { url in
                guard let url else { replyHandler(nil, nil); return }
                var job: PDFJob?
                job = PDFJob(svg: svg, size: CGSize(width: w, height: h), fontFamily: body["font"] as? String ?? "") { result in
                    switch result {
                    case .success(let data): self.write(data, to: url, reply: replyHandler)
                    case .failure(let error): replyHandler(nil, error.localizedDescription)
                    }
                    self.pdfJobs.removeAll { $0 === job }
                }
                self.pdfJobs.append(job!)
            }

        case "open":
            let panel = NSOpenPanel()
            panel.allowedContentTypes = documentTypes()
            panel.allowsMultipleSelection = false
            panel.beginSheetModal(for: window) { response in
                guard response == .OK, let url = panel.url else { replyHandler(nil, nil); return }
                do {
                    let text = try String(contentsOf: url, encoding: .utf8)
                    NSDocumentController.shared.noteNewRecentDocumentURL(url)
                    replyHandler(["text": text, "path": url.path], nil)
                } catch { replyHandler(nil, error.localizedDescription) }
            }

        case "font":
            let family = body["family"] as? String ?? ""
            DispatchQueue.global(qos: .userInitiated).async {
                let b64 = LocalFont.data(family: family)?.base64EncodedString()
                DispatchQueue.main.async { replyHandler(b64, nil) }
            }

        case "copy":
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(body["text"] as? String ?? "", forType: .string)
            replyHandler(true, nil)

        case "title":
            let title = body["title"] as? String ?? "HandMap"
            window.title = title
            window.isDocumentEdited = body["dirty"] as? Bool ?? false
            if let path = body["path"] as? String, !path.isEmpty { window.representedURL = URL(fileURLWithPath: path) }
            else { window.representedURL = nil }
            replyHandler(true, nil)

        default:
            replyHandler(nil, "unknown command \(cmd)")
        }
    }

    private func write(_ data: Data, to url: URL, reply: (Any?, String?) -> Void) {
        do {
            try data.write(to: url, options: .atomic)
            if url.pathExtension == "handmap" { NSDocumentController.shared.noteNewRecentDocumentURL(url) }
            reply(url.path, nil)
        } catch { reply(nil, error.localizedDescription) }
    }

    private func askWhereToSave(_ name: String, done: @escaping (URL?) -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        let ext = (name as NSString).pathExtension
        if !ext.isEmpty, let type = UTType(filenameExtension: ext) { panel.allowedContentTypes = [type] }
        panel.beginSheetModal(for: window) { response in done(response == .OK ? panel.url : nil) }
    }

    private func documentTypes() -> [UTType] {
        [UTType(filenameExtension: "handmap"), UTType.json].compactMap { $0 }
    }

    private func openDocument(_ url: URL) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        callPage("handmap.loadDocument", [text, url.path])
    }

    private func callPage(_ function: String, _ args: [Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: args),
              let json = String(data: data, encoding: .utf8) else { return }
        web.evaluateJavaScript("\(function)(...\(json))")
    }

    // `<input type=file>` (pick image, open document) needs a native panel.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { response in completionHandler(response == .OK ? panel.urls : nil) }
    }

    // MARK: menu

    @objc func menuNew() { callPage("handmap.run", ["new"]) }
    @objc func menuOpen() { callPage("handmap.run", ["open"]) }
    @objc func menuSave() { callPage("handmap.run", ["save"]) }
    @objc func menuSaveAs() { callPage("handmap.run", ["saveAs"]) }
    @objc func menuPNG() { callPage("handmap.run", ["png"]) }
    @objc func menuPDF() { callPage("handmap.run", ["pdf"]) }
    @objc func menuSVG() { callPage("handmap.run", ["svg"]) }
    @objc func menuExcalidraw() { callPage("handmap.run", ["excalidraw"]) }
    @objc func menuCopyExcalidraw() { callPage("handmap.run", ["copyExcalidraw"]) }
    // Paste: a clipboard image goes to the page (the web view only pastes into text fields); anything else pastes normally.
    @objc func menuPaste(_ sender: Any?) {
        let pb = NSPasteboard.general
        guard let png = clipboardImagePNG(pb) else { NSApp.sendAction(#selector(NSText.paste(_:)), to: web, from: sender); return }
        let args: [String: Any] = ["data": "data:image/png;base64," + png.base64EncodedString(),
                                   "hasText": pb.string(forType: .string) != nil]
        web.callAsyncJavaScript("return await handmap.pasteImage(data, hasText)", arguments: args, in: nil, in: .page) { result in
            if case .success(let handled) = result, (handled as? Bool) == true { return }
            NSApp.sendAction(#selector(NSText.paste(_:)), to: self.web, from: sender)
        }
    }

    private func clipboardImagePNG(_ pb: NSPasteboard) -> Data? {
        var image: NSImage?
        // an image file copied in Finder: use the file, not its icon
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], let url = urls.first {
            image = NSImage(contentsOf: url)
            if image == nil { return nil }
        } else if pb.canReadObject(forClasses: [NSImage.self], options: nil) {
            image = NSImage(pasteboard: pb)
        }
        guard let tiff = image?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    @objc func zoomIn() { web.pageZoom = min(web.pageZoom + 0.1, 2) }
    @objc func zoomOut() { web.pageZoom = max(web.pageZoom - 0.1, 0.6) }
    @objc func zoomReset() { web.pageZoom = 1 }

    private func item(_ title: String, _ action: Selector?, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
        it.keyEquivalentModifierMask = mods
        return it
    }

    private func buildMenu() {
        let main = NSMenu()

        let app = NSMenu()
        app.addItem(item("About HandMap", #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        app.addItem(.separator())
        app.addItem(item("Hide HandMap", #selector(NSApplication.hide(_:)), "h"))
        app.addItem(item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        app.addItem(item("Show All", #selector(NSApplication.unhideAllApplications(_:))))
        app.addItem(.separator())
        app.addItem(item("Quit HandMap", #selector(NSApplication.terminate(_:)), "q"))

        let file = NSMenu(title: "File")
        file.addItem(item("New", #selector(menuNew), "n"))
        file.addItem(item("Open…", #selector(menuOpen), "o"))
        file.addItem(.separator())
        file.addItem(item("Save", #selector(menuSave), "s"))
        file.addItem(item("Save As…", #selector(menuSaveAs), "s", [.command, .shift]))
        file.addItem(.separator())
        file.addItem(item("Export PNG…", #selector(menuPNG), "e"))
        file.addItem(item("Export PDF…", #selector(menuPDF), "e", [.command, .shift]))
        file.addItem(item("Export SVG…", #selector(menuSVG)))
        file.addItem(item("Export Excalidraw…", #selector(menuExcalidraw)))
        file.addItem(item("Copy for Excalidraw", #selector(menuCopyExcalidraw), "c", [.command, .shift]))
        file.addItem(.separator())
        file.addItem(item("Close Window", #selector(NSWindow.performClose(_:)), "w"))

        let edit = NSMenu(title: "Edit")
        edit.addItem(item("Undo", Selector(("undo:")), "z"))
        edit.addItem(item("Redo", Selector(("redo:")), "z", [.command, .shift]))
        edit.addItem(.separator())
        edit.addItem(item("Cut", #selector(NSText.cut(_:)), "x"))
        edit.addItem(item("Copy", #selector(NSText.copy(_:)), "c"))
        let paste = item("Paste", #selector(menuPaste(_:)), "v")
        paste.target = self
        edit.addItem(paste)
        edit.addItem(item("Select All", #selector(NSText.selectAll(_:)), "a"))

        let view = NSMenu(title: "View")
        view.addItem(item("Bigger Interface", #selector(zoomIn), "+"))
        view.addItem(item("Smaller Interface", #selector(zoomOut), "-"))
        view.addItem(item("Actual Size", #selector(zoomReset), "0"))
        view.addItem(.separator())
        view.addItem(item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]))

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"))
        windowMenu.addItem(item("Zoom", #selector(NSWindow.performZoom(_:))))

        for (title, menu) in [("HandMap", app), ("File", file), ("Edit", edit), ("View", view), ("Window", windowMenu)] {
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            top.submenu = menu
            main.addItem(top)
        }
        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
