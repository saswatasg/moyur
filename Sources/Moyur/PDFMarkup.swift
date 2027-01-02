import AppKit
import PDFKit
import WebKit

// Mark Up PDF… (Moyur 1.4, as Chrome 145 has it): the PDF on screen in a
// window of its own, to highlight, underline or strike out what is selected
// and leave notes on its pages, then save a copy — or open it in Preview
// for a signature. The PDF never leaves this Mac: it is the copy the tab
// already has, or fetched again with the tab's own cookies.

@MainActor
enum PDFMarkup {
    private static var windows: [NSWindowController] = []

    /// File › Mark Up PDF…: for the tab in front, when it shows a PDF.
    static func open(_ tab: Tab, in browser: Browser) {
        UsageReports.note("pdfMarkup")
        guard tab.showsPDF else { browser.announce("Mark Up works on a PDF"); return }
        Task {
            guard let data = await data(of: tab), let document = PDFDocument(data: data) else {
                browser.announce("Couldn't read this PDF")
                return
            }
            let name = suggestedName(for: tab)
            show(document, name: name)
        }
    }

    /// The PDF's bytes: WebKit's own copy when it hands it over, else the
    /// address again, with the tab's cookies, or the file itself.
    static func data(of tab: Tab) async -> Data? {
        let web = tab.web
        if web.responds(to: NSSelectorFromString("_dataForDisplayedPDF")),
           let data = web.value(forKey: "_dataForDisplayedPDF") as? Data, isPDF(data) {
            return data
        }
        guard let url = tab.address else { return nil }
        if url.isFileURL { return (try? Data(contentsOf: url)).flatMap { isPDF($0) ? $0 : nil } }
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        let cookies = await web.configuration.websiteDataStore.httpCookieStore.allCookies()
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        let fitting = cookies.filter { cookie in
            guard let host = url.host?.lowercased() else { return false }
            let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return host == domain || host.hasSuffix("." + domain)
        }
        for (field, value) in HTTPCookie.requestHeaderFields(with: fitting) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        guard let (data, _) = try? await ProxyNetwork.session.data(for: request), isPDF(data) else { return nil }
        return data
    }

    nonisolated static func isPDF(_ data: Data) -> Bool {
        data.count > 5 && data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil
    }

    static func suggestedName(for tab: Tab) -> String {
        let last = tab.address?.lastPathComponent ?? ""
        if last.lowercased().hasSuffix(".pdf") { return String(last.dropLast(4)) + " (marked up)" }
        let title = tab.title.trimmingCharacters(in: .whitespaces)
        return (title.isEmpty ? "Document" : title) + " (marked up)"
    }

    /// ⌘S with a Mark Up window in front: its own copy, not the page behind.
    static func saveFront() -> Bool {
        guard let controller = NSApp.keyWindow?.windowController as? MarkupController else { return false }
        controller.save()
        return true
    }

    private static func show(_ document: PDFDocument, name: String) {
        let controller = MarkupController(document: document, name: name)
        windows.append(controller)
        controller.onClose = { [weak controller] in windows.removeAll { $0 === controller } }
        if let window = controller.window { Browsers.keepOnFullScreen(window) }
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }
}

/// The window: the PDF, and a row of tools above it.
@MainActor
private final class MarkupController: NSWindowController, NSWindowDelegate {
    private let view = PDFView()
    private let name: String
    var onClose: (() -> Void)?

    init(document: PDFDocument, name: String) {
        self.name = name
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 980),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "Mark Up — \(name)"
        window.isReleasedWhenClosed = false
        window.identifier = NSWindow.aside
        window.minSize = NSSize(width: 520, height: 420)
        super.init(window: window)
        window.delegate = self
        view.document = document
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.translatesAutoresizingMaskIntoConstraints = false

        let tools = NSStackView(views: [
            button("Highlight", "highlighter", #selector(highlight)),
            button("Underline", "underline", #selector(underline)),
            button("Strike Out", "strikethrough", #selector(strike)),
            button("Note", "note.text.badge.plus", #selector(note)),
            button("Remove", "eraser", #selector(removeLast)),
            NSView(),
            button("Open in Preview", "signature", #selector(preview)),
            button("Save a Copy…", "square.and.arrow.down", #selector(save)),
        ])
        tools.orientation = .horizontal
        tools.spacing = 6
        tools.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        tools.translatesAutoresizingMaskIntoConstraints = false

        let root = NSView()
        root.addSubview(tools)
        root.addSubview(view)
        NSLayoutConstraint.activate([
            tools.topAnchor.constraint(equalTo: root.topAnchor),
            tools.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            tools.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            view.topAnchor.constraint(equalTo: tools.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            view.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        window.contentView = root
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    func windowWillClose(_ notification: Notification) { onClose?() }

    private func button(_ title: String, _ symbol: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, image: NSImage(systemSymbolName: symbol, accessibilityDescription: title) ?? NSImage(),
                              target: self, action: action)
        button.imagePosition = .imageLeading
        button.bezelStyle = .rounded
        button.controlSize = .regular
        return button
    }

    /// Made here, newest last: what Remove takes away.
    private var made: [(PDFAnnotation, PDFPage)] = []

    private func mark(_ type: PDFAnnotationSubtype, colour: NSColor) {
        guard let selection = view.currentSelection, !(selection.string ?? "").isEmpty else {
            NSSound.beep()
            return
        }
        for line in selection.selectionsByLine() {
            for page in line.pages {
                let bounds = line.bounds(for: page)
                guard bounds.width > 0, bounds.height > 0 else { continue }
                let annotation = PDFAnnotation(bounds: bounds, forType: type, withProperties: nil)
                annotation.color = colour
                page.addAnnotation(annotation)
                made.append((annotation, page))
            }
        }
        view.clearSelection()
    }

    @objc private func highlight() { mark(.highlight, colour: NSColor.systemYellow.withAlphaComponent(0.5)) }
    @objc private func underline() { mark(.underline, colour: .systemBlue) }
    @objc private func strike() { mark(.strikeOut, colour: .systemRed) }

    /// A note in the page's margin where the page in sight begins, or by
    /// the selection when there is one.
    @objc private func note() {
        guard let page = view.currentSelection?.pages.first ?? view.currentPage else { return }
        let alert = NSAlert()
        alert.messageText = "Add a Note"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 60))
        field.placeholderString = "Your note"
        alert.accessoryView = field
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let box = page.bounds(for: .cropBox)
        let near = view.currentSelection?.bounds(for: page)
        let width: CGFloat = min(220, box.width - 24)
        let origin = near.map { CGPoint(x: min(max(box.minX + 12, $0.minX), box.maxX - width - 12),
                                        y: max(box.minY + 12, $0.minY - 70)) }
            ?? CGPoint(x: box.maxX - width - 12, y: box.maxY - 90)
        let annotation = PDFAnnotation(bounds: CGRect(origin: origin, size: CGSize(width: width, height: 60)),
                                       forType: .freeText, withProperties: nil)
        annotation.contents = text
        annotation.font = NSFont.systemFont(ofSize: 11)
        annotation.fontColor = .black
        annotation.color = NSColor.systemYellow.withAlphaComponent(0.85)
        page.addAnnotation(annotation)
        made.append((annotation, page))
    }

    @objc private func removeLast() {
        guard let (annotation, page) = made.popLast() else { NSSound.beep(); return }
        page.removeAnnotation(annotation)
    }

    @objc func save() {
        guard let window, let document = view.document else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = name + ".pdf"
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.beginSheetModal(for: window) { answer in
            guard answer == .OK, let url = panel.url else { return }
            if !document.write(to: url) { NSSound.beep() }
        }
    }

    /// The marked-up copy in Preview, whose Markup tools add a signature.
    @objc private func preview() {
        guard let document = view.document else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Moyur Markup", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(WebApps.fileName(name) + ".pdf")
        guard document.write(to: file) else { NSSound.beep(); return }
        let configuration = NSWorkspace.OpenConfiguration()
        if let preview = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview") {
            NSWorkspace.shared.open([file], withApplicationAt: preview, configuration: configuration)
        } else {
            NSWorkspace.shared.open(file)
        }
    }
}
