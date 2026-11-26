import AppKit
import Foundation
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
    /// Export one message as .eml (raw source) or .pdf (rendered body with a
    /// header block). Writes into `outputDir` under the home directory and
    /// never overwrites an existing file.
    @MainActor
    static func exportMessage(messageId: String, account: String, mailbox: String, format: String, outputDir: String) {
        guard format == "eml" || format == "pdf" else {
            JSONOutput.error("Unsupported format: \(format). Use eml or pdf.")
            return
        }
        guard let dir = FilesBridge.validatePath(outputDir, mustExist: false) else {
            JSONOutput.error("Output path is outside home directory: \(outputDir)")
            return
        }
        do {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        } catch {
            JSONOutput.error("Failed to create output directory: \(error.localizedDescription)")
            return
        }

        let marker = "###ORCHARD-FIELD###"
        let script = """
        tell application "Mail"
            set targetMsg to missing value
            try
                set targetMsg to first message of mailbox "\(escapeForAppleScript(mailbox))" of account "\(escapeForAppleScript(account))" whose message id is "\(escapeForAppleScript(messageId))"
            end try
            if targetMsg is missing value then return "ERROR:::Message not found in requested account/mailbox"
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
        guard let raw = runAppleScript(script) else { return }
        if raw.hasPrefix("ERROR:::") {
            JSONOutput.error(String(raw.dropFirst("ERROR:::".count)))
            return
        }
        let fields = raw.components(separatedBy: marker)
        guard fields.count >= 5 else {
            JSONOutput.error("Mail returned no message source.")
            return
        }
        let subject = fields[0], sender = fields[1], to = fields[2], date = fields[3]
        let source = fields[4...].joined(separator: marker)

        let url = uniqueFileURL(in: dir, baseName: exportFileBaseName(subject: subject, date: date), ext: format)
        var result: [String: Any] = [
            "format": format,
            "subject": subject,
            "messageId": messageId
        ]

        if format == "eml" {
            do {
                try Data(source.utf8).write(to: url, options: .withoutOverwriting)
            } catch {
                JSONOutput.error("Failed to write file: \(error.localizedDescription)")
                return
            }
        } else {
            let message = MimePart(source: Data(source.utf8))
            let body = message.renderableHTML()
            let header = """
            <div style="font:12px -apple-system,Helvetica,sans-serif;border-bottom:1px solid #999;padding-bottom:8px;margin-bottom:12px">
            <div><b>\(MimePart.escapeHTML(subject))</b></div>
            <div>From: \(MimePart.escapeHTML(sender))</div>
            <div>To: \(MimePart.escapeHTML(to))</div>
            <div>Date: \(MimePart.escapeHTML(date))</div>
            </div>
            """
            if let error = MailPDFRenderer.render(html: insertAfterBodyTag(body, header), to: url) {
                JSONOutput.error(error)
                return
            }
            result["remoteContentBlocked"] = true
        }

        result["path"] = url.path
        result["bytes"] = ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
        JSONOutput.success(result)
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
