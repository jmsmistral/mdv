import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct MarkdownPDFExportRequest: Equatable {
    let id: Int
    let documentPath: String
}

enum MarkdownPDFExportError: LocalizedError {
    case pageChanged
    case rendererFailed(String)
    case invalidPageSize

    var errorDescription: String? {
        switch self {
        case .pageChanged:
            return "The active page changed before the PDF was ready. Please export it again."
        case .rendererFailed(let message):
            return message
        case .invalidPageSize:
            return "The rendered page did not report a valid PDF size."
        }
    }
}

struct MarkdownWebView: NSViewRepresentable {
    let markdown: String
    let blocks: [String]
    let theme: MDVTheme
    let fontScale: Double
    let documentPath: String?
    let documentDirectory: String?
    let wikiRoot: String?
    let loadRemoteImages: Bool
    let findQuery: String
    let currentMatchIndex: Int
    let findScrollNonce: Int
    let scrollTarget: Int?
    let fragmentTarget: String?
    let focusRequest: Int
    let pdfExportRequest: MarkdownPDFExportRequest?
    let onTopBlockChanged: (Int) -> Void
    let onTopLevelSectionNavigation: (Int) -> Void
    let onMatchesChanged: ([Int]) -> Void
    let onLinkClicked: (URL) -> Void
    let onImageClicked: (URL, String) -> Void
    let onPDFExportFinished: (Int, Result<Data, Error>) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "mdv")
        configuration.userContentController = controller
        configuration.setURLSchemeHandler(
            MDVFileSchemeHandler(),
            forURLScheme: MDVFileSchemeHandler.scheme
        )

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsMagnification = false

        if let url = Bundle.main.url(
            forResource: "renderer",
            withExtension: "html",
            subdirectory: "WebAssets"
        ) {
            webView.loadFileURL(
                url,
                allowingReadAccessTo: url.deletingLastPathComponent().deletingLastPathComponent()
            )
        }
        context.coordinator.attach(to: webView)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.webView = webView
        context.coordinator.renderIfNeeded()
        context.coordinator.applyThemeIfNeeded()
        context.coordinator.applyFindIfNeeded()
        context.coordinator.scrollIfNeeded()
        context.coordinator.focusIfNeeded()
        context.coordinator.exportPDFIfNeeded()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: MarkdownWebView
        weak var webView: WKWebView?
        private var loaded = false
        private var pendingRender = false
        private var lastRenderKey = ""
        private var lastThemeKey = ""
        private var lastFindKey = ""
        private var lastScrollTarget: Int?
        private var lastFragmentTarget: String?
        private var lastFocusRequest: Int?
        private var appliedInitialFocus = false
        private var keyboardMonitor: Any?
        private var renderReady = false
        private var renderFailure: MarkdownPDFExportError?
        private var lastPDFExportRequestID: Int?
        private var pendingPDFExportRequest: MarkdownPDFExportRequest?
        private var activePDFExportRequest: MarkdownPDFExportRequest?

        init(_ parent: MarkdownWebView) {
            self.parent = parent
        }

        deinit {
            if let keyboardMonitor {
                NSEvent.removeMonitor(keyboardMonitor)
            }
        }

        func attach(to webView: WKWebView) {
            self.webView = webView
            guard keyboardMonitor == nil else { return }
            keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isArticleFocused(for: event) else { return event }
                if let direction = self.topLevelSectionDirection(for: event) {
                    self.parent.onTopLevelSectionNavigation(direction)
                    return nil
                }
                return self.arrowEvent(for: event) ?? event
            }
        }

        private func isArticleFocused(for event: NSEvent) -> Bool {
            guard let webView,
                  event.window === webView.window,
                  let firstResponder = webView.window?.firstResponder
            else { return false }
            if firstResponder === webView { return true }
            guard let responderView = firstResponder as? NSView else { return false }
            return responderView.isDescendant(of: webView)
        }

        private func arrowEvent(for event: NSEvent) -> NSEvent? {
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let disallowedModifiers: NSEvent.ModifierFlags = [.command, .control, .option, .shift, .function]
            guard modifiers.intersection(disallowedModifiers).isEmpty else { return nil }

            let key = event.charactersIgnoringModifiers?.lowercased()
            let arrowCharacters: String
            let arrowKeyCode: UInt16
            switch key {
            case "j":
                arrowCharacters = "\u{F701}"
                arrowKeyCode = 125
            case "k":
                arrowCharacters = "\u{F700}"
                arrowKeyCode = 126
            default:
                return nil
            }

            return NSEvent.keyEvent(
                with: event.type,
                location: event.locationInWindow,
                modifierFlags: event.modifierFlags,
                timestamp: event.timestamp,
                windowNumber: event.windowNumber,
                context: nil,
                characters: arrowCharacters,
                charactersIgnoringModifiers: arrowCharacters,
                isARepeat: event.isARepeat,
                keyCode: arrowKeyCode
            )
        }

        private func topLevelSectionDirection(for event: NSEvent) -> Int? {
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let disallowedModifiers: NSEvent.ModifierFlags = [.command, .control, .option, .function]
            guard modifiers.contains(.shift),
                  modifiers.intersection(disallowedModifiers).isEmpty
            else { return nil }

            // On macOS, `charactersIgnoringModifiers` still reports "{" and
            // "}" for the shifted bracket keys. Match their hardware key
            // codes first, then keep character fallbacks for remapped layouts.
            switch event.keyCode {
            case 33: return -1 // [ / {
            case 30: return 1  // ] / }
            default:
                switch event.charactersIgnoringModifiers {
                case "[", "{": return -1
                case "]", "}": return 1
                default: return nil
                }
            }
        }

        func focusIfNeeded() {
            let request = parent.focusRequest
            guard request != lastFocusRequest, let webView else { return }
            lastFocusRequest = request
            focus(webView)
        }

        private func focusInitiallyIfNeeded(_ webView: WKWebView) {
            guard !appliedInitialFocus else { return }
            appliedInitialFocus = true
            focus(webView)
        }

        private func focus(_ webView: WKWebView) {
            DispatchQueue.main.async { [weak webView] in
                guard let webView else { return }
                webView.window?.makeFirstResponder(webView)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            loaded = true
            renderIfNeeded(force: true)
            focusInitiallyIfNeeded(webView)
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "mdv",
                  let envelope = message.body as? [String: Any],
                  let name = envelope["name"] as? String
            else { return }
            let body = envelope["body"] as? [String: Any] ?? [:]

            switch name {
            case "loaded":
                loaded = true
                renderIfNeeded(force: true)
                if let webView {
                    focusInitiallyIfNeeded(webView)
                }
            case "ready":
                renderReady = true
                renderFailure = nil
                performPendingPDFExportIfReady()
            case "topBlock":
                if let index = body["index"] as? Int {
                    parent.onTopBlockChanged(index)
                }
            case "matches":
                if let blocks = body["blocks"] as? [Int] {
                    parent.onMatchesChanged(blocks)
                }
            case "link":
                if let href = body["href"] as? String, let url = URL(string: href) {
                    parent.onLinkClicked(url)
                }
            case "image":
                if let src = body["src"] as? String, let url = URL(string: src) {
                    parent.onImageClicked(url, body["alt"] as? String ?? "")
                }
            case "copyText":
                if let text = body["text"] as? String {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(text, forType: .string)
                }
            case "renderError":
                let message = body["message"] as? String ?? "unknown renderer error"
                let source = body["source"] as? String ?? ""
                let line = body["line"] as? Int ?? 0
                if source.isEmpty {
                    NSLog("mdv web renderer error: %@", message)
                } else {
                    NSLog("mdv web renderer error: %@ (%@:%d)", message, source, line)
                }
                let exportError = MarkdownPDFExportError.rendererFailed(
                    "The page could not finish rendering for PDF export: \(message)"
                )
                renderFailure = exportError
                failPendingPDFExport(with: exportError)
            default:
                break
            }
        }

        func renderIfNeeded(force: Bool = false) {
            guard loaded, let webView else {
                pendingRender = true
                return
            }

            let renderKey = parent.renderKey
            guard force || pendingRender || renderKey != lastRenderKey else { return }
            pendingRender = false
            lastRenderKey = renderKey
            lastThemeKey = parent.themeKey
            lastFindKey = ""
            renderReady = false
            renderFailure = nil

            guard let data = try? JSONEncoder().encode(parent.payload),
                  let json = String(data: data, encoding: .utf8)
            else { return }
            MDVFileSchemeHandler.setAllowedRoots([
                parent.wikiRoot,
                parent.documentDirectory
            ].compactMap { $0 })
            webView.evaluateJavaScript("""
            (() => {
              if (!window.mdvRenderer) {
                return {ok: false, error: "window.mdvRenderer is not available"};
              }
              window.mdvRenderer.render(\(json));
              return {ok: true};
            })();
            """) { result, error in
                self.logJavaScriptResult(result, error: error, context: "render")
            }
        }

        func applyThemeIfNeeded() {
            guard loaded, let webView else { return }
            let key = parent.themeKey
            guard key != lastThemeKey else { return }
            lastThemeKey = key

            guard let data = try? JSONEncoder().encode(parent.webTheme),
                  let json = String(data: data, encoding: .utf8)
            else { return }
            webView.evaluateJavaScript("""
            (() => {
              if (!window.mdvRenderer) {
                return {ok: false, error: "window.mdvRenderer is not available"};
              }
              window.mdvRenderer.updateTheme(\(json));
              return {ok: true};
            })();
            """) { result, error in
                self.logJavaScriptResult(result, error: error, context: "updateTheme")
            }
        }

        func applyFindIfNeeded() {
            guard loaded, let webView else { return }
            let key = "\(parent.findQuery)\u{1f}\(parent.currentMatchIndex)\u{1f}\(parent.findScrollNonce)"
            guard key != lastFindKey else { return }
            lastFindKey = key
            guard let data = try? JSONEncoder().encode([
                "query": parent.findQuery,
                "index": String(parent.currentMatchIndex)
            ]),
                  let json = String(data: data, encoding: .utf8)
            else { return }
            webView.evaluateJavaScript("""
            (() => {
              const payload = \(json);
              if (window.mdvRenderer) {
                window.mdvRenderer.applyFind(payload.query, Number(payload.index || 0), true);
                return {ok: true};
              }
              return {ok: false, error: "window.mdvRenderer is not available"};
            })();
            """) { result, error in
                self.logJavaScriptResult(result, error: error, context: "find")
            }
        }

        func scrollIfNeeded() {
            guard loaded, let webView else { return }
            if parent.scrollTarget == nil {
                // The SwiftUI side uses a short-lived trigger. Clearing the
                // coordinator cache with it allows the same heading/bookmark
                // to be requested again after the user has scrolled away.
                lastScrollTarget = nil
            }
            if let target = parent.scrollTarget, target != lastScrollTarget {
                lastScrollTarget = target
                webView.evaluateJavaScript("""
                (() => {
                  if (!window.mdvRenderer) {
                    return {ok: false, error: "window.mdvRenderer is not available"};
                  }
                  window.mdvRenderer.scrollToBlock(\(target));
                  return {ok: true};
                })();
                """) { result, error in
                    self.logJavaScriptResult(result, error: error, context: "scrollToBlock")
                }
            }
            if let fragment = parent.fragmentTarget, fragment != lastFragmentTarget {
                lastFragmentTarget = fragment
                guard let data = try? JSONEncoder().encode(fragment),
                      let json = String(data: data, encoding: .utf8)
                else { return }
                webView.evaluateJavaScript("""
                (() => {
                  if (!window.mdvRenderer) {
                    return {ok: false, error: "window.mdvRenderer is not available"};
                  }
                  window.mdvRenderer.scrollToFragment(\(json));
                  return {ok: true};
                })();
                """) { result, error in
                    self.logJavaScriptResult(result, error: error, context: "scrollToFragment")
                }
            }
        }

        func exportPDFIfNeeded() {
            if let active = activePDFExportRequest,
               active.documentPath != parent.documentPath {
                completePDFExport(active, result: .failure(MarkdownPDFExportError.pageChanged))
            }
            if let pending = pendingPDFExportRequest,
               pending.documentPath != parent.documentPath {
                pendingPDFExportRequest = nil
                notifyPDFExportFinished(
                    pending,
                    result: .failure(MarkdownPDFExportError.pageChanged)
                )
            }

            guard let request = parent.pdfExportRequest,
                  request.id != lastPDFExportRequestID else { return }
            lastPDFExportRequestID = request.id

            guard activePDFExportRequest == nil,
                  pendingPDFExportRequest == nil else {
                notifyPDFExportFinished(
                    request,
                    result: .failure(
                        MarkdownPDFExportError.rendererFailed(
                            "Another PDF export is already in progress."
                        )
                    )
                )
                return
            }

            pendingPDFExportRequest = request
            if let renderFailure, !renderReady {
                pendingPDFExportRequest = nil
                notifyPDFExportFinished(request, result: .failure(renderFailure))
                return
            }
            performPendingPDFExportIfReady()
        }

        private func performPendingPDFExportIfReady() {
            guard renderReady,
                  activePDFExportRequest == nil,
                  let request = pendingPDFExportRequest,
                  let webView else { return }

            guard request.documentPath == parent.documentPath else {
                pendingPDFExportRequest = nil
                notifyPDFExportFinished(
                    request,
                    result: .failure(MarkdownPDFExportError.pageChanged)
                )
                return
            }

            pendingPDFExportRequest = nil
            activePDFExportRequest = request
            webView.callAsyncJavaScript(
                """
                if (!window.mdvRenderer?.preparePDFExport) {
                  return {ok: false, error: "PDF export is not available in the renderer"};
                }
                return await window.mdvRenderer.preparePDFExport();
                """,
                arguments: [:],
                in: nil,
                in: .page
            ) { [weak self, weak webView] result in
                guard let self,
                      let webView,
                      self.activePDFExportRequest?.id == request.id else { return }
                let value: Any
                switch result {
                case .success(let resolvedValue):
                    value = resolvedValue
                case .failure(let error):
                    self.completePDFExport(
                        request,
                        result: .failure(
                            MarkdownPDFExportError.rendererFailed(error.localizedDescription)
                        )
                    )
                    return
                }
                guard request.documentPath == self.parent.documentPath else {
                    self.completePDFExport(
                        request,
                        result: .failure(MarkdownPDFExportError.pageChanged)
                    )
                    return
                }
                guard let dictionary = value as? [String: Any],
                      dictionary["ok"] as? Bool == true else {
                    let message = (value as? [String: Any])?["error"] as? String
                        ?? "The rendered page could not be prepared for PDF export."
                    self.completePDFExport(
                        request,
                        result: .failure(MarkdownPDFExportError.rendererFailed(message))
                    )
                    return
                }
                guard let width = (dictionary["width"] as? NSNumber)?.doubleValue,
                      let height = (dictionary["height"] as? NSNumber)?.doubleValue,
                      width.isFinite,
                      height.isFinite,
                      width > 0,
                      height > 0 else {
                    self.completePDFExport(
                        request,
                        result: .failure(MarkdownPDFExportError.invalidPageSize)
                    )
                    return
                }

                let configuration = WKPDFConfiguration()
                configuration.rect = CGRect(x: 0, y: 0, width: width, height: height)
                configuration.allowTransparentBackground = false
                webView.createPDF(configuration: configuration) { [weak self] result in
                    self?.completePDFExport(request, result: result)
                }
            }
        }

        private func failPendingPDFExport(with error: Error) {
            if let active = activePDFExportRequest {
                completePDFExport(active, result: .failure(error))
            } else if let pending = pendingPDFExportRequest {
                pendingPDFExportRequest = nil
                notifyPDFExportFinished(pending, result: .failure(error))
            }
        }

        private func completePDFExport(
            _ request: MarkdownPDFExportRequest,
            result: Result<Data, Error>
        ) {
            guard activePDFExportRequest?.id == request.id else { return }
            activePDFExportRequest = nil
            webView?.evaluateJavaScript("window.mdvRenderer?.finishPDFExport?.();")

            if request.documentPath != parent.documentPath {
                notifyPDFExportFinished(
                    request,
                    result: .failure(MarkdownPDFExportError.pageChanged)
                )
            } else {
                notifyPDFExportFinished(request, result: result)
            }
        }

        private func notifyPDFExportFinished(
            _ request: MarkdownPDFExportRequest,
            result: Result<Data, Error>
        ) {
            let completion = parent.onPDFExportFinished
            DispatchQueue.main.async {
                completion(request.id, result)
            }
        }

        private func logJavaScriptResult(_ result: Any?, error: Error?, context: String) {
            if let error {
                NSLog("mdv web renderer %@ JavaScript error: %@", context, error.localizedDescription)
                return
            }
            guard let dictionary = result as? [String: Any],
                  dictionary["ok"] as? Bool == false
            else { return }
            let message = dictionary["error"] as? String ?? "unknown renderer error"
            NSLog("mdv web renderer %@ failed: %@", context, message)
        }
    }
}

private extension MarkdownWebView {
    var webTheme: MarkdownWebTheme {
        MarkdownWebTheme(theme: theme)
    }

    var payload: MarkdownWebPayload {
        MarkdownWebPayload(
            markdown: markdown,
            blocks: blocks,
            theme: webTheme,
            fontScale: fontScale,
            documentPath: documentPath ?? "",
            documentDir: documentDirectory ?? "",
            wikiRoot: wikiRoot ?? "",
            loadRemoteImages: loadRemoteImages,
            findQuery: findQuery,
            currentMatchIndex: currentMatchIndex,
            findScrollNonce: findScrollNonce
        )
    }

    var renderKey: String {
        let parts: [String] = [
            documentPath ?? "",
            String(markdown.hashValue),
            theme.id,
            theme.bodyFontFamily.cssFontStack,
            String(Double(theme.baseFontSize)),
            String(Double(theme.articleHorizontalPadding)),
            String(Double(theme.articleMaxWidth ?? -1)),
            String(fontScale),
            documentDirectory ?? "",
            wikiRoot ?? "",
            String(loadRemoteImages)
        ]
        return parts.joined(separator: "\u{1f}")
    }

    var themeKey: String {
        let parts: [String] = [
            theme.id,
            String(theme.isDark),
            theme.background.hexString,
            theme.secondaryBackground.hexString,
            theme.text.hexString,
            theme.secondaryText.hexString,
            theme.tertiaryText.hexString,
            theme.heading.hexString,
            theme.link.hexString,
            theme.strong.hexString,
            theme.border.hexString,
            theme.divider.hexString,
            theme.blockquoteBar.hexString,
            theme.accent.hexString,
            theme.bodyFontFamily.cssFontStack,
            String(Double(theme.baseFontSize)),
            String(fontScale),
        ]
        return parts.joined(separator: "\u{1f}")
    }
}

private struct MarkdownWebPayload: Encodable {
    let markdown: String
    let blocks: [String]
    let theme: MarkdownWebTheme
    let fontScale: Double
    let documentPath: String
    let documentDir: String
    let wikiRoot: String
    let loadRemoteImages: Bool
    let findQuery: String
    let currentMatchIndex: Int
    let findScrollNonce: Int
}

private struct MarkdownWebTheme: Encodable {
    let id: String
    let isDark: Bool
    let background: String
    let secondaryBackground: String
    let text: String
    let secondaryText: String
    let tertiaryText: String
    let heading: String
    let link: String
    let strong: String
    let border: String
    let divider: String
    let blockquoteBar: String
    let accent: String
    let baseFontSize: Double
    let articleHorizontalPadding: Double
    let articleMaxWidth: Double?
    let bodyFontFamily: String

    init(theme: MDVTheme) {
        id = theme.id
        isDark = theme.isDark
        background = theme.background.hexString
        secondaryBackground = theme.secondaryBackground.hexString
        text = theme.text.hexString
        secondaryText = theme.secondaryText.hexString
        tertiaryText = theme.tertiaryText.hexString
        heading = theme.heading.hexString
        link = theme.link.hexString
        strong = theme.strong.hexString
        border = theme.border.hexString
        divider = theme.divider.hexString
        blockquoteBar = theme.blockquoteBar.hexString
        accent = theme.accent.hexString
        baseFontSize = Double(theme.baseFontSize)
        articleHorizontalPadding = Double(theme.articleHorizontalPadding)
        articleMaxWidth = theme.articleMaxWidth.map(Double.init)
        bodyFontFamily = theme.bodyFontFamily.cssFontStack
    }
}

private extension MDVFontFamily {
    var cssFontStack: String {
        switch self {
        case .system:
            return "-apple-system, BlinkMacSystemFont, \"SF Pro Text\", sans-serif"
        case .custom(let family):
            return "\"\(family.replacingOccurrences(of: "\"", with: "\\\""))\", -apple-system, BlinkMacSystemFont, \"SF Pro Text\", sans-serif"
        }
    }
}

private extension Color {
    var hexString: String {
        let color = NSColor(self).usingColorSpace(.sRGB) ?? .labelColor
        let red = Int(round(color.redComponent * 255))
        let green = Int(round(color.greenComponent * 255))
        let blue = Int(round(color.blueComponent * 255))
        return String(format: "#%02X%02X%02X", red, green, blue)
    }
}

final class MDVFileSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "mdv-file"
    private static let queue = DispatchQueue(label: "mdv.web-file-scheme")
    private static var allowedRoots: [String] = []

    static func setAllowedRoots(_ roots: [String]) {
        queue.sync {
            allowedRoots = roots
                .filter { !$0.isEmpty }
                .map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        }
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              url.scheme == Self.scheme
        else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }

        let path = url.path.removingPercentEncoding ?? url.path
        guard Self.isAllowed(path: path),
              FileManager.default.fileExists(atPath: path),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path))
        else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }

        let mimeType = UTType(filenameExtension: URL(fileURLWithPath: path).pathExtension)?
            .preferredMIMEType ?? "application/octet-stream"
        let response = URLResponse(
            url: url,
            mimeType: mimeType,
            expectedContentLength: data.count,
            textEncodingName: nil
        )
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private static func isAllowed(path: String) -> Bool {
        let candidate = URL(fileURLWithPath: path).standardizedFileURL.path
        return queue.sync {
            allowedRoots.contains { root in
                candidate == root || candidate.hasPrefix(root + "/")
            }
        }
    }
}
