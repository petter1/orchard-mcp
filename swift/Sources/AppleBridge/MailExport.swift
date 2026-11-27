import AppKit
import Foundation
import PDFKit
import WebKit

/// Renders untrusted mail HTML to a paginated PDF. JavaScript is off and
/// every load except data: and about: is blocked, so tracking pixels and
/// remote content never reach the network.
@MainActor
enum MailPDFRenderer {
    static let blockRemoteRules = """
    [{"trigger":{"url-filter":".*"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"^data:"},"action":{"type":"ignore-previous-rules"}},
     {"trigger":{"url-filter":"^about:"},"action":{"type":"ignore-previous-rules"}}]
    """

    private final class LoadWaiter: NSObject, WKNavigationDelegate {
        var finished = false
        var error: Error?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finished = true }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            self.error = error; finished = true
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            self.error = error; finished = true
        }
    }

    private static func spin(timeout: TimeInterval, until done: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while !done() && Date() < end {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        return done()
    }

    /// Write `html` as an A4 PDF to `url`. Returns an error message or nil.
    static func render(html: String, to url: URL, timeout: TimeInterval = 20) -> String? {
        _ = NSApplication.shared

        var rules: WKContentRuleList?
        var rulesDone = false
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "orchard-mail-export-block-remote",
            encodedContentRuleList: blockRemoteRules
        ) { list, _ in
            rules = list
            rulesDone = true
        }
        // Reason: without the block list remote images would load; refuse
        // rather than render with network access.
        guard spin(timeout: timeout, until: { rulesDone }), let blockList = rules else {
            return "Could not set up the remote-content block list; refusing to render without it."
        }

        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.userContentController.add(blockList)
        config.websiteDataStore = .nonPersistent()

        let a4 = NSRect(x: 0, y: 0, width: 595, height: 842)
        let webView = WKWebView(frame: a4, configuration: config)
        let waiter = LoadWaiter()
        webView.navigationDelegate = waiter
        webView.loadHTMLString(html, baseURL: nil)
        guard spin(timeout: timeout, until: { waiter.finished }) else {
            return "Rendering the message timed out after \(Int(timeout))s."
        }
        if let error = waiter.error {
            return "Rendering the message failed: \(error.localizedDescription)"
        }

        let info = NSPrintInfo()
        info.paperSize = NSSize(width: a4.width, height: a4.height)
        info.topMargin = 36
        info.bottomMargin = 36
        info.leftMargin = 36
        info.rightMargin = 36
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url

        let operation = webView.printOperation(with: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        let window = NSWindow(contentRect: a4, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = webView
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        let printed = spin(timeout: timeout) { FileManager.default.fileExists(atPath: url.path) }
        // Let the print job finish writing before the process exits.
        _ = spin(timeout: 0.5) { false }
        return printed ? nil : "Writing the PDF timed out after \(Int(timeout))s."
    }
}

extension MailBridge {
    struct ExportedMessage {
        let subject: String
        let sender: String
        let to: String
        let date: String
        let source: String
    }

    enum ExportFetch {
        case found(ExportedMessage)
        case notFound
        /// AppleScript failed; the error envelope is already written.
        case failed
        case error(String)
    }

    /// Read headers and raw source of one message in the given mailbox.
    static func fetchForExport(messageId: String, account: String, mailbox: String) -> ExportFetch {
        let marker = "###ORCHARD-FIELD###"
        let script = """
        tell application "Mail"
            set targetMsg to missing value
            try
                set targetMsg to first message of mailbox "\(escapeForAppleScript(mailbox))" of account "\(escapeForAppleScript(account))" whose message id is "\(escapeForAppleScript(messageId))"
            end try
            if targetMsg is missing value then return "NOTFOUND:::"
            set toList to ""
            try
                repeat with r in to recipients of targetMsg
                    if toList is not "" then set toList to toList & ", "
                    set toList to toList & (address of r)
                end repeat
            end try
            set d to date received of targetMsg as «class isot» as string
            return (subject of targetMsg) & "\(marker)" & (sender of targetMsg) & "\(marker)" & toList & "\(marker)" & d & "\(marker)" & (source of targetMsg)
        end tell
        """
        guard let raw = runAppleScript(script) else { return .failed }
        if raw.hasPrefix("NOTFOUND:::") { return .notFound }
        let fields = raw.components(separatedBy: marker)
        guard fields.count >= 5 else { return .error("Mail returned no message source.") }
        return .found(ExportedMessage(
            subject: fields[0], sender: fields[1], to: fields[2], date: fields[3],
            source: fields[4...].joined(separator: marker)
        ))
    }

    /// Body HTML of `message` with the header block after the body tag.
    static func exportHTML(_ message: ExportedMessage) -> String {
        let body = MimePart(source: Data(message.source.utf8)).renderableHTML()
        let header = """
        <div style="font:12px -apple-system,Helvetica,sans-serif;border-bottom:1px solid #999;padding-bottom:8px;margin-bottom:12px">
        <div><b>\(MimePart.escapeHTML(message.subject))</b></div>
        <div>From: \(MimePart.escapeHTML(message.sender))</div>
        <div>To: \(MimePart.escapeHTML(message.to))</div>
        <div>Date: \(MimePart.escapeHTML(message.date))</div>
        </div>
        """
        return insertAfterBodyTag(body, header)
    }

    static func prepareExportDir(_ outputDir: String) -> String? {
        guard let dir = FilesBridge.validatePath(outputDir, mustExist: false) else {
            JSONOutput.error("Output path is outside home directory: \(outputDir)")
            return nil
        }
        do {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        } catch {
            JSONOutput.error("Failed to create output directory: \(error.localizedDescription)")
            return nil
        }
        return dir
    }

    static func fileSize(_ url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
    }

    /// Export one message as .eml (raw source) or .pdf (rendered body with a
    /// header block). Writes into `outputDir` under the home directory and
    /// never overwrites an existing file.
    @MainActor
    static func exportMessage(messageId: String, account: String, mailbox: String, format: String, outputDir: String) {
        guard format == "eml" || format == "pdf" else {
            JSONOutput.error("Unsupported format: \(format). Use eml or pdf.")
            return
        }
        guard let dir = prepareExportDir(outputDir) else { return }

        let message: ExportedMessage
        switch fetchForExport(messageId: messageId, account: account, mailbox: mailbox) {
        case .found(let m): message = m
        case .notFound:
            JSONOutput.error("Message not found in requested account/mailbox")
            return
        case .failed: return
        case .error(let msg):
            JSONOutput.error(msg)
            return
        }

        let url = uniqueFileURL(in: dir, baseName: exportFileBaseName(subject: message.subject, date: message.date), ext: format)
        var result: [String: Any] = [
            "format": format,
            "subject": message.subject,
            "messageId": messageId
        ]

        if format == "eml" {
            do {
                try Data(message.source.utf8).write(to: url, options: .withoutOverwriting)
            } catch {
                JSONOutput.error("Failed to write file: \(error.localizedDescription)")
                return
            }
        } else {
            if let error = MailPDFRenderer.render(html: exportHTML(message), to: url) {
                JSONOutput.error(error)
                return
            }
            result["remoteContentBlocked"] = true
        }

        result["path"] = url.path
        result["bytes"] = fileSize(url)
        JSONOutput.success(result)
    }

    /// Export several messages into one PDF, each starting on a new page in
    /// the given order. Every message is rendered on its own (so one mail's
    /// styles cannot leak into the next) and the pages are merged with PDFKit.
    /// Missing messages are reported in `notFound`; fails only if none exists.
    @MainActor
    static func exportCombinedPDF(messageIds: [String], account: String, mailbox: String, outputDir: String) {
        guard let dir = prepareExportDir(outputDir) else { return }

        var found: [(id: String, message: ExportedMessage)] = []
        var notFound: [String] = []
        for id in messageIds {
            switch fetchForExport(messageId: id, account: account, mailbox: mailbox) {
            case .found(let m): found.append((id, m))
            case .notFound: notFound.append(id)
            case .failed: return
            case .error(let msg):
                JSONOutput.error("\(msg) (\(id))")
                return
            }
        }
        guard let first = found.first else {
            JSONOutput.error("None of the \(messageIds.count) messages was found in the requested account/mailbox.")
            return
        }

        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("orchard-mail-export-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tempDir) }
        do {
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        } catch {
            JSONOutput.error("Failed to create a temporary directory: \(error.localizedDescription)")
            return
        }

        let combined = PDFDocument()
        for (index, item) in found.enumerated() {
            let part = tempDir.appendingPathComponent("\(index).pdf")
            if let error = MailPDFRenderer.render(html: exportHTML(item.message), to: part) {
                JSONOutput.error("\(error) (\(item.id))")
                return
            }
            guard let doc = PDFDocument(url: part) else {
                JSONOutput.error("Could not read the rendered PDF of \(item.id).")
                return
            }
            for page in 0..<doc.pageCount {
                if let p = doc.page(at: page) { combined.insert(p, at: combined.pageCount) }
            }
        }

        let baseName = exportFileBaseName(subject: "Mail export \(found.count) messages", date: first.message.date)
        let url = uniqueFileURL(in: dir, baseName: baseName, ext: "pdf")
        guard let data = combined.dataRepresentation() else {
            JSONOutput.error("Could not build the combined PDF.")
            return
        }
        do {
            try data.write(to: url, options: .withoutOverwriting)
        } catch {
            JSONOutput.error("Failed to write file: \(error.localizedDescription)")
            return
        }

        JSONOutput.success([
            "format": "pdf",
            "messageIds": found.map { $0.id },
            "notFound": notFound,
            "pages": combined.pageCount,
            "remoteContentBlocked": true,
            "path": url.path,
            "bytes": fileSize(url)
        ])
    }

    /// "2026-11-27 Subject" with characters unsafe in file names replaced.
    static func exportFileBaseName(subject: String, date: String) -> String {
        let day = String(date.prefix(10))
        let unsafe = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters).union(.newlines)
        var name = subject.components(separatedBy: unsafe).joined(separator: "-")
            .trimmingCharacters(in: .whitespaces)
        if name.isEmpty { name = "message" }
        if name.count > 80 { name = String(name.prefix(80)).trimmingCharacters(in: .whitespaces) }
        if name.hasPrefix(".") { name = "_" + name.dropFirst() }
        return day.isEmpty ? name : "\(day) \(name)"
    }

    static func uniqueFileURL(in dir: String, baseName: String, ext: String) -> URL {
        let fm = FileManager.default
        var candidate = URL(fileURLWithPath: dir).appendingPathComponent("\(baseName).\(ext)")
        var n = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = URL(fileURLWithPath: dir).appendingPathComponent("\(baseName) (\(n)).\(ext)")
            n += 1
        }
        return candidate
    }

    static func insertAfterBodyTag(_ html: String, _ fragment: String) -> String {
        if let range = html.range(of: "<body[^>]*>", options: [.regularExpression, .caseInsensitive]) {
            return html.replacingCharacters(in: range, with: html[range] + fragment)
        }
        return fragment + html
    }
}
