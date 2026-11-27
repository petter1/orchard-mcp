import Foundation

// Reason: No native Mail framework exists for reading messages. AppleScript via
// osascript is the only supported approach that doesn't require Full Disk Access.
// Same pattern as Doctor.swift checkMailAccess().

enum MailBridge {

    // MARK: - Public API

    /// List all mail accounts with their mailboxes and unread counts.
    static func listAccounts() {
        let script = """
        tell application "Mail"
            set resultList to {}
            set mailboxLimit to 50
            repeat with acct in every account
                set acctName to name of acct
                try
                    set acctEmail to my joinList(email addresses of acct, ",")
                on error
                    set acctEmail to ""
                end try
                set mboxList to {}
                set mailboxCount to 0
                try
                    set childBoxes to every mailbox of acct
                    set mailboxCount to count of childBoxes
                    set maxItems to mailboxLimit
                    if mailboxCount < maxItems then set maxItems to mailboxCount
                    repeat with i from 1 to maxItems
                        set mbox to item i of childBoxes
                        set end of mboxList to name of mbox
                    end repeat
                end try
                set wasTruncated to mailboxCount > mailboxLimit
                set end of resultList to acctName & "|||" & acctEmail & "|||" & (my joinList(mboxList, "^^^")) & "|||" & (wasTruncated as string) & "|||" & (mailboxCount as string)
            end repeat
            return my joinList(resultList, "###")
        end tell

        on joinList(theList, delim)
            set oldDelim to AppleScript's text item delimiters
            set AppleScript's text item delimiters to delim
            set theResult to theList as string
            set AppleScript's text item delimiters to oldDelim
            return theResult
        end joinList
        """

        guard let raw = runAppleScript(script) else { return }
        let accounts = parseAccountList(raw)
        JSONOutput.success(accounts)
    }

    /// Unread summary: count per account + recent unread subjects/senders.
    static func unreadSummary(limit: Int) {
        let script = """
        tell application "Mail"
            set resultList to {}
            repeat with acct in every account
                set acctName to name of acct
                set msgs to {}
                set msgCount to 0
                -- Try inbox keyword first; fall back to All Mail only for accounts
                -- where inbox keyword fails (e.g. Proton Bridge).
                try
                    set msgs to (every message of inbox of acct whose read status is false)
                    set msgCount to count of msgs
                    set sourceMailbox to "INBOX"
                on error
                    try
                        set msgs to (every message of mailbox "All Mail" of acct whose read status is false)
                        set msgCount to count of msgs
                        set sourceMailbox to "All Mail"
                    end try
                end try
                set maxItems to \(limit)
                if msgCount < maxItems then set maxItems to msgCount
                set msgList to {}
                repeat with i from 1 to maxItems
                    try
                        set msg to item i of msgs
                        set msgSubject to subject of msg
                        set msgSender to sender of msg
                        set msgDate to date received of msg as «class isot» as string
                        set msgFlagged to flagged status of msg
                        set msgId to message id of msg
                        set end of msgList to msgId & "|||" & msgSubject & "|||" & msgSender & "|||" & msgDate & "|||" & (msgFlagged as string) & "|||" & ((count of mail attachments of msg) as string) & "|||" & acctName & "|||" & sourceMailbox
                    end try
                end repeat
                set end of resultList to acctName & ":::" & (msgCount as string) & ":::" & (my joinList(msgList, "^^^"))
            end repeat
            return my joinList(resultList, "###")
        end tell

        on joinList(theList, delim)
            set oldDelim to AppleScript's text item delimiters
            set AppleScript's text item delimiters to delim
            set theResult to theList as string
            set AppleScript's text item delimiters to oldDelim
            return theResult
        end joinList
        """

        guard let raw = runAppleScript(script) else { return }
        let accounts = parseUnreadSummary(raw, limit: limit)
        JSONOutput.success(accounts)
    }

    /// Search messages by subject, sender, body, or all fields across accounts.
    static func search(query: String, account: String?, mailbox: String?, limit: Int, searchIn: String, offset: Int?) {
        // Refuse the catastrophic combination: body-content search across every
        // mailbox of every account. AppleScript's `content contains` predicate
        // forces Mail to load message bodies; iterating that across all
        // mailboxes can lock Mail.app on Apple Event processing for many
        // minutes (it cannot service quit / UI events while the script runs).
        // See: orphaned osascript incident (PID 85905, ~11min before kill).
        let searchesContent = (searchIn == "body" || searchIn == "all")
        let allAccounts = (account == nil || account == "all")
        let allMailboxes = (mailbox == "all")
        if searchesContent && allAccounts && allMailboxes {
            JSONOutput.error(
                "Refusing body/all-fields search across every mailbox of every account — this can lock Mail.app for minutes. " +
                "Narrow the scope: pass --account <name>, or pass --mailbox <name>, or pass --search-in subject (or --search-in sender)."
            )
            return
        }

        let searchQuery = escapeForAppleScript(query)
        let effectiveOffset = offset ?? 0
        let whereClause: String
        switch searchIn {
        case "subject":
            whereClause = "whose subject contains searchQuery"
        case "sender":
            whereClause = "whose sender contains searchQuery"
        case "body":
            whereClause = "whose content contains searchQuery"
        default:
            whereClause = "whose subject contains searchQuery or sender contains searchQuery or content contains searchQuery"
        }

        let isAllMailboxes = mailbox == "all"
        let isAllAccounts = account == "all"

        let script: String
        if isAllMailboxes {
            // Case 3 & 4: iterate mailboxes
            let accountLoop: String
            if let acct = account, !isAllAccounts {
                // Case 3: specific account, all mailboxes
                accountLoop = "set acctList to every account whose name is \"\(escapeForAppleScript(acct))\""
            } else {
                // Case 4: all accounts, all mailboxes
                accountLoop = "set acctList to every account"
            }
            script = """
            tell application "Mail"
                set resultList to {}
                set searchQuery to "\(searchQuery)"
                \(accountLoop)
                set totalCount to 0
                set skipped to 0
                set collected to 0
                set startTime to current date
                set unsearched to {}
                repeat with acct in acctList
                    repeat with mbox in every mailbox of acct
                        if ((current date) - startTime) > \(searchScanBudgetSeconds) then
                            set end of unsearched to (name of acct) & "|||" & (name of mbox)
                        else
                        try
                            set mboxMsgs to (every message of mbox \(whereClause))
                            set mboxCount to count of mboxMsgs
                            set totalCount to totalCount + mboxCount
                            repeat with j from 1 to mboxCount
                                if skipped < \(effectiveOffset) then
                                    set skipped to skipped + 1
                                else if collected < \(limit) then
                                    set msg to item j of mboxMsgs
                                    set msgId to message id of msg
                                    set msgSubject to subject of msg
                                    set msgSender to sender of msg
                                    set msgDate to date received of msg as «class isot» as string
                                    set msgRead to read status of msg
                                    set msgFlagged to flagged status of msg
                                    set msgMbox to name of mbox
                                    set end of resultList to msgId & "|||" & msgSubject & "|||" & msgSender & "|||" & msgDate & "|||" & (msgRead as string) & "|||" & (msgFlagged as string) & "|||" & ((count of mail attachments of msg) as string) & "|||" & (name of acct) & "|||" & msgMbox
                                    set collected to collected + 1
                                end if
                            end repeat
                        end try
                        end if
                    end repeat
                end repeat
                return my joinList(resultList, "^^^") & "###TOTAL:::" & (totalCount as string) & "###UNSEARCHED:::" & my joinList(unsearched, "^^^")
            end tell

            on joinList(theList, delim)
                set oldDelim to AppleScript's text item delimiters
                set AppleScript's text item delimiters to delim
                set theResult to theList as string
                set AppleScript's text item delimiters to oldDelim
                return theResult
            end joinList
            """
        } else {
            // Cases 1, 2, 5: single mailbox search (existing logic with whereClause)
            // When account is "all", leave accountFilter empty to search unified mailbox
            let accountFilter: String
            if let acct = account, acct != "all" {
                accountFilter = "of account \"\(escapeForAppleScript(acct))\""
            } else {
                accountFilter = ""
            }
            let mailboxTarget: String
            if let mbox = mailbox {
                mailboxTarget = "mailbox \"\(escapeForAppleScript(mbox))\""
            } else {
                mailboxTarget = "inbox"
            }

            // Known locator parts are passed through; empty parts are read
            // per message (unified inbox, or inbox keyword whose real name
            // differs per account, e.g. "INBOX" vs "Inbox").
            let accountLocator = (account == nil || account == "all") ? "" : account!
            let mailboxLocator = mailbox ?? ""

            let fallbackBlock: String
            if account != nil && account != "all" && mailbox == nil {
                fallbackBlock = """
                    on error
                        try
                            set msgs to (every message of mailbox "All Mail" \(accountFilter) \(whereClause))
                        end try
                """
            } else {
                fallbackBlock = ""
            }

            script = """
            tell application "Mail"
                set resultList to {}
                set searchQuery to "\(searchQuery)"
                set msgs to {}
                try
                    set msgs to (every message of \(mailboxTarget) \(accountFilter) \(whereClause))
                \(fallbackBlock)
                end try
                set msgCount to count of msgs
                set startIdx to \(effectiveOffset) + 1
                set endIdx to startIdx + \(limit) - 1
                if endIdx > msgCount then set endIdx to msgCount
                repeat with i from startIdx to endIdx
                    set msg to item i of msgs
                    set msgId to message id of msg
                    set msgSubject to subject of msg
                    set msgSender to sender of msg
                    set msgDate to date received of msg as «class isot» as string
                    set msgRead to read status of msg
                    set msgFlagged to flagged status of msg
                    set msgAccount to "\(escapeForAppleScript(accountLocator))"
                    set msgMbox to "\(escapeForAppleScript(mailboxLocator))"
                    -- Reason: the unified inbox has no fixed account or mailbox
                    -- name; read them from the message so the returned locator
                    -- works with mail.read_message and friends.
                    if msgAccount is "" or msgMbox is "" then
                        try
                            set msgMboxRef to mailbox of msg
                            if msgMbox is "" then set msgMbox to name of msgMboxRef
                            if msgAccount is "" then set msgAccount to name of account of msgMboxRef
                        end try
                    end if
                    set end of resultList to msgId & "|||" & msgSubject & "|||" & msgSender & "|||" & msgDate & "|||" & (msgRead as string) & "|||" & (msgFlagged as string) & "|||" & ((count of mail attachments of msg) as string) & "|||" & msgAccount & "|||" & msgMbox
                end repeat
                return my joinList(resultList, "^^^") & "###TOTAL:::" & (msgCount as string)
            end tell

            on joinList(theList, delim)
                set oldDelim to AppleScript's text item delimiters
                set AppleScript's text item delimiters to delim
                set theResult to theList as string
                set AppleScript's text item delimiters to oldDelim
                return theResult
            end joinList
            """
        }

        guard let raw = runAppleScript(script, timeoutHint: searchTimeoutHint) else { return }

        // Split off metadata: ...###TOTAL:::n[###UNSEARCHED:::acct|||mbox^^^...]
        let unsearchedParts = raw.components(separatedBy: "###UNSEARCHED:::")
        let totalParts = unsearchedParts[0].components(separatedBy: "###TOTAL:::")
        let messagesRaw = totalParts[0]
        let total = totalParts.count > 1 ? Int(totalParts[1].trimmingCharacters(in: .whitespaces)) ?? 0 : 0
        let unsearched = unsearchedParts.count > 1 ? parseMailboxRefs(unsearchedParts[1]) : []

        let messages = parseMessageList(messagesRaw)

        if !unsearched.isEmpty {
            // Time budget ran out between mailboxes: return what was found
            // instead of letting the caller's timeout discard everything.
            let shown = Array(unsearched.prefix(50))
            let envelope: [String: Any] = [
                "messages": messages,
                "total": total,
                "offset": effectiveOffset,
                "limit": limit,
                "hasMore": true,
                "partial": true,
                "unsearchedMailboxCount": unsearched.count,
                "unsearchedMailboxes": shown,
                "hint": "Search stopped after \(searchScanBudgetSeconds)s; total counts only searched mailboxes. " +
                    "Search the listed mailboxes one by one (account + mailbox), use searchIn subject, " +
                    "or list a mailbox with mail.list_messages and a since/before date window."
            ]
            JSONOutput.success(envelope)
        } else if let offset = offset {
            // offset was explicitly provided — return pagination envelope
            let envelope: [String: Any] = [
                "messages": messages,
                "total": total,
                "offset": offset,
                "limit": limit,
                "hasMore": offset + limit < total
            ]
            JSONOutput.success(envelope)
        } else {
            // offset not provided — backwards-compatible flat array
            JSONOutput.success(messages)
        }
    }

    /// List messages of one mailbox, newest first as Mail.app orders them,
    /// with paging and an optional received-date window.
    static func listMessages(account: String, mailbox: String, since: Date?, before: Date?, limit: Int, offset: Int) {
        // Reason: express the bounds relative to "current date" so AppleScript
        // needs no locale-dependent date literal and the time zone stays right.
        var conditions: [String] = []
        if let since = since {
            conditions.append("date received ≥ (nowDate + (\(Int(since.timeIntervalSinceNow.rounded(.down)))))")
        }
        if let before = before {
            conditions.append("date received < (nowDate + (\(Int(before.timeIntervalSinceNow.rounded(.down)))))")
        }
        let whereClause = conditions.isEmpty ? "" : "whose " + conditions.joined(separator: " and ")

        let script = """
        tell application "Mail"
            set nowDate to current date
            try
                set srcBox to mailbox "\(escapeForAppleScript(mailbox))" of account "\(escapeForAppleScript(account))"
                get name of srcBox
            on error
                return "ERROR_SOURCE_NOT_FOUND"
            end try
            set msgs to (every message of srcBox \(whereClause))
            set msgCount to count of msgs
            set resultList to {}
            set startIdx to \(offset) + 1
            set endIdx to startIdx + \(limit) - 1
            if endIdx > msgCount then set endIdx to msgCount
            repeat with i from startIdx to endIdx
                set msg to item i of msgs
                set msgDate to date received of msg as «class isot» as string
                set end of resultList to (message id of msg) & "|||" & (subject of msg) & "|||" & (sender of msg) & "|||" & msgDate & "|||" & ((read status of msg) as string) & "|||" & ((flagged status of msg) as string) & "|||" & ((count of mail attachments of msg) as string) & "|||" & "\(escapeForAppleScript(account))" & "|||" & "\(escapeForAppleScript(mailbox))"
            end repeat
            return my joinList(resultList, "^^^") & "###TOTAL:::" & (msgCount as string)
        end tell

        on joinList(theList, delim)
            set oldDelim to AppleScript's text item delimiters
            set AppleScript's text item delimiters to delim
            set theResult to theList as string
            set AppleScript's text item delimiters to oldDelim
            return theResult
        end joinList
        """

        guard let raw = runAppleScript(script) else { return }
        if raw == "ERROR_SOURCE_NOT_FOUND" {
            JSONOutput.error("Mailbox \"\(mailbox)\" not found in account \"\(account)\".")
            return
        }
        let totalParts = raw.components(separatedBy: "###TOTAL:::")
        let total = totalParts.count > 1 ? Int(totalParts[1].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0 : 0
        JSONOutput.success([
            "account": account,
            "mailbox": mailbox,
            "messages": parseMessageList(totalParts[0]),
            "total": total,
            "offset": offset,
            "limit": limit,
            "hasMore": offset + limit < total
        ] as [String: Any])
    }

    /// Get full message content by message ID.
    static func readMessage(messageId: String, maxBodyLength: Int, account: String?, mailbox: String?) {
        let escapedId = escapeForAppleScript(messageId)
        let lookupBlock: String
        if let acct = account, let mbox = mailbox {
            lookupBlock = """
            set targetMsg to missing value
            try
                set targetMsg to first message of mailbox "\(escapeForAppleScript(mbox))" of account "\(escapeForAppleScript(acct))" whose message id is "\(escapedId)"
            end try
            """
        } else if let acct = account {
            lookupBlock = """
            set targetMsg to missing value
            try
                set targetMsg to first message of inbox of account "\(escapeForAppleScript(acct))" whose message id is "\(escapedId)"
            end try
            """
        } else if let mbox = mailbox {
            lookupBlock = """
            set targetMsg to missing value
            try
                set targetMsg to first message of mailbox "\(escapeForAppleScript(mbox))" whose message id is "\(escapedId)"
            end try
            """
        } else {
            lookupBlock = """
            set targetMsg to missing value
            try
                set targetMsg to first message of inbox whose message id is "\(escapedId)"
            end try
            """
        }

        let script = """
        tell application "Mail"
            \(lookupBlock)
            if targetMsg is missing value then
                return "ERROR_NOT_FOUND"
            end if
            set msgSubject to subject of targetMsg
            set msgSender to sender of targetMsg
            set msgDate to date received of targetMsg as «class isot» as string
            set msgRead to read status of targetMsg
            set msgFlagged to flagged status of targetMsg
            set msgContent to content of targetMsg
            set msgTo to address of every to recipient of targetMsg
            set msgCc to address of every cc recipient of targetMsg
            set attachList to {}
            repeat with att in every mail attachment of targetMsg
                set attName to name of att
                try
                    set attMime to MIME type of att
                on error
                    set attMime to "application/octet-stream"
                end try
                set end of attachList to attName & ":::" & attMime
            end repeat
            return msgSubject & "|||" & msgSender & "|||" & msgDate & "|||" & (msgRead as string) & "|||" & (msgFlagged as string) & "|||" & msgContent & "|||" & (msgTo as string) & "|||" & (msgCc as string) & "|||" & (my joinList(attachList, "^^^"))
        end tell

        on joinList(theList, delim)
            set oldDelim to AppleScript's text item delimiters
            set AppleScript's text item delimiters to delim
            set theResult to theList as string
            set AppleScript's text item delimiters to oldDelim
            return theResult
        end joinList
        """

        guard let raw = runAppleScript(script) else { return }
        if raw == "ERROR_NOT_FOUND" {
            JSONOutput.error("Message not found in the requested mailbox. Use mail.search and pass the returned account/mailbox locator.")
            return
        }
        let parts = raw.components(separatedBy: "|||")
        guard parts.count >= 6 else {
            JSONOutput.error("Unexpected response format from Mail.app")
            return
        }

        var body = parts[5]
        if maxBodyLength > 0 && body.count > maxBodyLength {
            body = String(body.prefix(maxBodyLength)) + "\n\n[truncated — \(body.count) chars total]"
        }

        var message: [String: Any] = [
            "id": messageId,
            "subject": parts[0],
            "sender": parts[1],
            "date": parts[2],
            "read": parts[3] == "true",
            "flagged": parts[4] == "true",
            "body": body
        ]
        if let account = account { message["account"] = account }
        if let mailbox = mailbox { message["mailbox"] = mailbox }
        if parts.count > 6 { message["to"] = parts[6] }
        if parts.count > 7 { message["cc"] = parts[7] }

        if parts.count > 8 && !parts[8].isEmpty {
            let attachStrings = parts[8].components(separatedBy: "^^^")
            let attachments: [[String: Any]] = attachStrings.enumerated().compactMap { (idx, attStr) in
                let fields = attStr.components(separatedBy: ":::")
                guard fields.count >= 2 else { return nil }
                return [
                    "index": idx,
                    "name": fields[0],
                    "mimeType": fields[1]
                ]
            }
            message["attachments"] = attachments
            message["attachmentCount"] = attachments.count
            message["hasAttachments"] = !attachments.isEmpty
        } else {
            message["attachments"] = [] as [[String: Any]]
            message["attachmentCount"] = 0
            message["hasAttachments"] = false
        }

        JSONOutput.success(message)
    }

    /// List flagged messages across all accounts.
    static func flagged(limit: Int, offset: Int?) {
        let effectiveOffset = offset ?? 0

        // Two script variants: without pagination (early-exit for performance)
        // and with pagination (must count all flagged messages for total).
        let script: String
        if offset != nil {
            // Pagination: iterate everything to compute totalCount
            script = """
            tell application "Mail"
                set resultList to {}
                set totalCount to 0
                set skipped to 0
                set collected to 0
                repeat with acct in every account
                    try
                        repeat with mbox in every mailbox of acct
                            set flaggedMsgs to (every message of mbox whose flagged status is true)
                            set totalCount to totalCount + (count of flaggedMsgs)
                            repeat with msg in flaggedMsgs
                                if skipped < \(effectiveOffset) then
                                    set skipped to skipped + 1
                                else if collected < \(limit) then
                                    set msgId to message id of msg
                                    set msgSubject to subject of msg
                                    set msgSender to sender of msg
                                    set msgDate to date received of msg as «class isot» as string
                                    set end of resultList to msgId & "|||" & msgSubject & "|||" & msgSender & "|||" & msgDate & "|||" & (name of acct) & "|||" & ((count of mail attachments of msg) as string) & "|||" & (name of mbox)
                                    set collected to collected + 1
                                end if
                            end repeat
                        end repeat
                    end try
                end repeat
                return my joinList(resultList, "^^^") & "###TOTAL:::" & (totalCount as string)
            end tell

            on joinList(theList, delim)
                set oldDelim to AppleScript's text item delimiters
                set AppleScript's text item delimiters to delim
                set theResult to theList as string
                set AppleScript's text item delimiters to oldDelim
                return theResult
            end joinList
            """
        } else {
            // No pagination: early-exit once limit is reached
            script = """
            tell application "Mail"
                set resultList to {}
                repeat with acct in every account
                    try
                        repeat with mbox in every mailbox of acct
                            set flaggedMsgs to (every message of mbox whose flagged status is true)
                            repeat with msg in flaggedMsgs
                                set msgId to message id of msg
                                set msgSubject to subject of msg
                                set msgSender to sender of msg
                                set msgDate to date received of msg as «class isot» as string
                                set end of resultList to msgId & "|||" & msgSubject & "|||" & msgSender & "|||" & msgDate & "|||" & (name of acct) & "|||" & ((count of mail attachments of msg) as string) & "|||" & (name of mbox)
                                if (count of resultList) >= \(limit) then exit repeat
                            end repeat
                            if (count of resultList) >= \(limit) then exit repeat
                        end repeat
                    end try
                    if (count of resultList) >= \(limit) then exit repeat
                end repeat
                return my joinList(resultList, "^^^")
            end tell

            on joinList(theList, delim)
                set oldDelim to AppleScript's text item delimiters
                set AppleScript's text item delimiters to delim
                set theResult to theList as string
                set AppleScript's text item delimiters to oldDelim
                return theResult
            end joinList
            """
        }

        guard let raw = runAppleScript(script) else { return }
        let totalParts = raw.components(separatedBy: "###TOTAL:::")
        let messagesRaw = totalParts[0]
        let total = totalParts.count > 1 ? Int(totalParts[1].trimmingCharacters(in: .whitespaces)) ?? 0 : 0
        let messages = parseFlaggedList(messagesRaw)

        if let offset = offset {
            let envelope: [String: Any] = [
                "messages": messages,
                "total": total,
                "offset": offset,
                "limit": limit,
                "hasMore": offset + limit < total
            ]
            JSONOutput.success(envelope)
        } else {
            JSONOutput.success(messages)
        }
    }

    /// Most files a draft may carry, and their combined size. Mail providers
    /// reject larger messages anyway; failing early keeps Mail.app responsive.
    static let draftAttachmentMaxCount = 10
    static let draftAttachmentMaxBytes: Int64 = 25 * 1024 * 1024

    /// Resolve draft attachment paths: each must be a regular file under the
    /// home directory, and together they must stay within the size limit.
    /// Returns the resolved paths, or nil after printing an error.
    static func resolveDraftAttachments(_ paths: [String]) -> [String]? {
        guard paths.count <= draftAttachmentMaxCount else {
            JSONOutput.error("Too many attachments (\(paths.count)). At most \(draftAttachmentMaxCount) files per draft.")
            return nil
        }
        let fm = FileManager.default
        var resolved: [String] = []
        var totalBytes: Int64 = 0
        for path in paths {
            guard let file = FilesBridge.validatePath(path, mustExist: true) else {
                JSONOutput.error("Attachment is outside the home directory or does not exist: \(path)")
                return nil
            }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: file, isDirectory: &isDir), !isDir.boolValue,
                  fm.isReadableFile(atPath: file) else {
                JSONOutput.error("Attachment is not a readable file: \(path)")
                return nil
            }
            let size = ((try? fm.attributesOfItem(atPath: file))?[.size] as? NSNumber)?.int64Value ?? 0
            totalBytes += size
            resolved.append(file)
        }
        guard totalBytes <= draftAttachmentMaxBytes else {
            JSONOutput.error("Attachments are too large together (\(totalBytes / 1024 / 1024) MB). At most \(draftAttachmentMaxBytes / 1024 / 1024) MB per draft.")
            return nil
        }
        return resolved
    }

    /// Create a draft email in Mail.app and save it to the Drafts mailbox.
    /// With openWindow the compose window stays open for review; without it the
    /// draft is saved and closed. Returns the draft's RFC Message-ID when Mail
    /// lists it in the Drafts mailbox within a few seconds.
    static func createDraft(to: [String], cc: [String]?, bcc: [String]?, subject: String, body: String, account: String?, attachments: [String] = [], openWindow: Bool = true) {
        guard let files = resolveDraftAttachments(attachments) else { return }

        var recipientLines = ""
        for addr in to {
            recipientLines += "        make new to recipient with properties {address:\"\(escapeForAppleScript(addr))\"}\n"
        }
        if let ccAddrs = cc {
            for addr in ccAddrs {
                recipientLines += "        make new cc recipient with properties {address:\"\(escapeForAppleScript(addr))\"}\n"
            }
        }
        if let bccAddrs = bcc {
            for addr in bccAddrs {
                recipientLines += "        make new bcc recipient with properties {address:\"\(escapeForAppleScript(addr))\"}\n"
            }
        }

        var fileLines = ""
        var attachmentLines = ""
        for (i, file) in files.enumerated() {
            fileLines += "set draftFile\(i) to POSIX file \"\(escapeForAppleScript(file))\"\n"
            attachmentLines += "            make new attachment with properties {file name:draftFile\(i)} at after last paragraph\n"
        }
        let attachmentBlock = files.isEmpty ? "" : """
                tell content
        \(attachmentLines)        end tell
                end tell
                delay 1
                tell newMsg

        """

        let senderLine: String
        if let acct = account {
            senderLine = "    set sender of newMsg to \"\(escapeForAppleScript(acct))\""
        } else {
            senderLine = ""
        }

        // Mail keeps scripted outgoing messages (hidden) until it quits; close
        // and delete do not drop them. The saved draft is unaffected (checked
        // live 27.11.2026), so closing is only a courtesy for hidden drafts.
        let closeLine = openWindow ? "" : "    close newMsg saving no"
        let escapedSubject = escapeForAppleScript(subject)

        // Mail sets the draft's date on save; only drafts saved from now on
        // with the same subject count as ours when looking up the Message-ID.
        let script = """
        \(fileLines)set startDate to (current date) - 2
        tell application "Mail"
            set newMsg to make new outgoing message with properties {subject:"\(escapedSubject)", content:"\(escapeForAppleScript(body))", visible:\(openWindow ? "true" : "false")}
            tell newMsg
        \(recipientLines)\(attachmentBlock)    end tell
        \(senderLine)
            save newMsg
            set draftId to ""
            set draftBox to ""
            set draftAccount to ""
            repeat 6 times
                try
                    set found to (every message of drafts mailbox whose subject is "\(escapedSubject)" and date received ≥ startDate)
                    if (count of found) > 0 then
                        set m to last item of found
                        set draftId to message id of m
                        try
                            set draftBox to name of mailbox of m
                            set draftAccount to name of account of mailbox of m
                        end try
                        exit repeat
                    end if
                end try
                delay 0.5
            end repeat
        \(closeLine)
            return draftId & ":::" & draftAccount & ":::" & draftBox
        end tell
        """

        guard let raw = runAppleScript(script) else { return }
        let fields = raw.components(separatedBy: ":::")

        var result: [String: Any] = [
            "subject": subject,
            "to": to,
            "saved": true,
            "windowOpen": openWindow,
            "attachments": files.map { ($0 as NSString).lastPathComponent }
        ]
        if let cc = cc { result["cc"] = cc }
        if let bcc = bcc { result["bcc"] = bcc }
        if let account = account { result["account"] = account }
        if let id = fields.first, !id.isEmpty {
            result["messageId"] = id
            if fields.count > 2, !fields[1].isEmpty, !fields[2].isEmpty {
                result["draftAccount"] = fields[1]
                result["draftMailbox"] = fields[2]
            }
        } else {
            result["messageId"] = NSNull()
            result["note"] = "Draft saved, but Mail did not list it in the Drafts mailbox yet. Find it later with mail.search in the Drafts mailbox."
        }
        JSONOutput.success(result)
    }

    /// Move messages (by RFC Message-ID) from one mailbox to another.
    /// The Message-ID survives the move, so callers keep using the same id
    /// together with the returned target locator.
    static func moveMessages(messageIds: [String], account: String, mailbox: String, targetAccount: String, targetMailbox: String) {
        let idList = messageIds.map { "\"\(escapeForAppleScript($0))\"" }.joined(separator: ", ")
        let script = """
        tell application "Mail"
            try
                set srcBox to mailbox "\(escapeForAppleScript(mailbox))" of account "\(escapeForAppleScript(account))"
                get name of srcBox
            on error
                return "ERROR_SOURCE_NOT_FOUND"
            end try
            try
                set dstBox to mailbox "\(escapeForAppleScript(targetMailbox))" of account "\(escapeForAppleScript(targetAccount))"
                get name of dstBox
            on error
                return "ERROR_TARGET_NOT_FOUND"
            end try
            set resultList to {}
            repeat with idRef in {\(idList)}
                set theId to contents of idRef
                set targetMsg to missing value
                try
                    set targetMsg to first message of srcBox whose message id is theId
                end try
                if targetMsg is missing value then
                    set end of resultList to "notfound:::" & theId
                else
                    try
                        move targetMsg to dstBox
                        set end of resultList to "moved:::" & theId
                    on error errMsg
                        set end of resultList to "failed:::" & theId & ":::" & errMsg
                    end try
                end if
            end repeat
            return my joinList(resultList, "^^^")
        end tell

        on joinList(theList, delim)
            set oldDelim to AppleScript's text item delimiters
            set AppleScript's text item delimiters to delim
            set theResult to theList as string
            set AppleScript's text item delimiters to oldDelim
            return theResult
        end joinList
        """

        guard let raw = runAppleScript(script) else { return }
        if raw == "ERROR_SOURCE_NOT_FOUND" {
            JSONOutput.error("Source mailbox \"\(mailbox)\" not found in account \"\(account)\".")
            return
        }
        if raw == "ERROR_TARGET_NOT_FOUND" {
            JSONOutput.error("Target mailbox \"\(targetMailbox)\" not found in account \"\(targetAccount)\". Create it first with mail.create_mailbox.")
            return
        }

        var moved: [[String: Any]] = []
        var notFound: [String] = []
        var failed: [[String: Any]] = []
        for entry in raw.components(separatedBy: "^^^") where !entry.isEmpty {
            let fields = entry.components(separatedBy: ":::")
            guard fields.count >= 2 else { continue }
            switch fields[0] {
            case "moved":
                moved.append(["id": fields[1], "account": targetAccount, "mailbox": targetMailbox])
            case "notfound":
                notFound.append(fields[1])
            default:
                failed.append(["id": fields[1], "error": fields.count > 2 ? fields[2...].joined(separator: ":::") : "unknown error"])
            }
        }

        JSONOutput.success([
            "source": ["account": account, "mailbox": mailbox],
            "target": ["account": targetAccount, "mailbox": targetMailbox],
            "moved": moved,
            "notFound": notFound,
            "failed": failed
        ] as [String: Any])
    }

    /// Create a mailbox (folder) in an account. Nested paths use "/".
    /// Idempotent: an existing mailbox is reported with created=false.
    static func createMailbox(account: String, name: String) {
        let script = """
        tell application "Mail"
            try
                set acct to account "\(escapeForAppleScript(account))"
                get name of acct
            on error
                return "ERROR_ACCOUNT_NOT_FOUND"
            end try
            try
                get name of mailbox "\(escapeForAppleScript(name))" of acct
                return "EXISTS"
            end try
            -- Reason: sending "make" to the account object fails with -10000
            -- in current Mail.app; only the "at acct" form works.
            make new mailbox with properties {name:"\(escapeForAppleScript(name))"} at acct
            return "CREATED"
        end tell
        """

        guard let raw = runAppleScript(script) else { return }
        switch raw {
        case "ERROR_ACCOUNT_NOT_FOUND":
            JSONOutput.error("Account \"\(account)\" not found. Use mail.list_accounts for valid names.")
        case "EXISTS", "CREATED":
            JSONOutput.success(["account": account, "mailbox": name, "created": raw == "CREATED"] as [String: Any])
        default:
            JSONOutput.error("Unexpected response from Mail.app while creating mailbox")
        }
    }

    /// Set read and/or flagged status on messages (by RFC Message-ID) in one mailbox.
    static func setStatus(messageIds: [String], account: String, mailbox: String, read: Bool?, flagged: Bool?) {
        let idList = messageIds.map { "\"\(escapeForAppleScript($0))\"" }.joined(separator: ", ")
        var updates = ""
        if let read = read { updates += "                        set read status of targetMsg to \(read)\n" }
        if let flagged = flagged { updates += "                        set flagged status of targetMsg to \(flagged)\n" }
        let script = """
        tell application "Mail"
            try
                set srcBox to mailbox "\(escapeForAppleScript(mailbox))" of account "\(escapeForAppleScript(account))"
                get name of srcBox
            on error
                return "ERROR_SOURCE_NOT_FOUND"
            end try
            set resultList to {}
            repeat with idRef in {\(idList)}
                set theId to contents of idRef
                set targetMsg to missing value
                try
                    set targetMsg to first message of srcBox whose message id is theId
                end try
                if targetMsg is missing value then
                    set end of resultList to "notfound:::" & theId
                else
                    try
        \(updates)                set end of resultList to "updated:::" & theId
                    on error errMsg
                        set end of resultList to "failed:::" & theId & ":::" & errMsg
                    end try
                end if
            end repeat
            return my joinList(resultList, "^^^")
        end tell

        on joinList(theList, delim)
            set oldDelim to AppleScript's text item delimiters
            set AppleScript's text item delimiters to delim
            set theResult to theList as string
            set AppleScript's text item delimiters to oldDelim
            return theResult
        end joinList
        """

        guard let raw = runAppleScript(script) else { return }
        if raw == "ERROR_SOURCE_NOT_FOUND" {
            JSONOutput.error("Mailbox \"\(mailbox)\" not found in account \"\(account)\".")
            return
        }

        var updated: [String] = []
        var notFound: [String] = []
        var failed: [[String: Any]] = []
        for entry in raw.components(separatedBy: "^^^") where !entry.isEmpty {
            let fields = entry.components(separatedBy: ":::")
            guard fields.count >= 2 else { continue }
            switch fields[0] {
            case "updated": updated.append(fields[1])
            case "notfound": notFound.append(fields[1])
            default:
                failed.append(["id": fields[1], "error": fields.count > 2 ? fields[2...].joined(separator: ":::") : "unknown error"])
            }
        }

        var applied: [String: Any] = [:]
        if let read = read { applied["read"] = read }
        if let flagged = flagged { applied["flagged"] = flagged }
        JSONOutput.success([
            "account": account,
            "mailbox": mailbox,
            "applied": applied,
            "updated": updated,
            "notFound": notFound,
            "failed": failed
        ] as [String: Any])
    }

    /// Save a specific attachment from a message to disk.
    static func saveAttachment(messageId: String, index: Int, outputDir: String, account: String?, mailbox: String?) {
        guard index >= 0 else {
            JSONOutput.error("Attachment index must be non-negative. Got \(index).")
            return
        }
        guard let acct = account, let mbox = mailbox else {
            JSONOutput.error("mail-save-attachment requires --account and --mailbox from a recent mail-search/mail-unread/mail-flagged result. Refusing to scan every mailbox by message id.")
            return
        }
        let escapedId = escapeForAppleScript(messageId)
        let escapedAccount = escapeForAppleScript(acct)
        let escapedMailbox = escapeForAppleScript(mbox)
        guard let resolvedDir = FilesBridge.validatePath(outputDir, mustExist: false) else {
            JSONOutput.error("Output path is outside home directory: \(outputDir)")
            return
        }

        // Create output directory if needed
        let fm = FileManager.default
        if !fm.fileExists(atPath: resolvedDir) {
            do {
                try fm.createDirectory(atPath: resolvedDir, withIntermediateDirectories: true)
            } catch {
                JSONOutput.error("Failed to create output directory: \(error.localizedDescription)")
                return
            }
        }

        let escapedDir = escapeForAppleScript(resolvedDir)
        // AppleScript index is 1-based
        let asIndex = index + 1

        let script = """
        tell application "Mail"
            set targetMsg to missing value
            try
                set targetMsg to first message of mailbox "\(escapedMailbox)" of account "\(escapedAccount)" whose message id is "\(escapedId)"
            end try
            if targetMsg is missing value then
                return "ERROR:::Message not found in requested account/mailbox"
            end if
            set attList to every mail attachment of targetMsg
            if (count of attList) < \(asIndex) then
                return "ERROR:::Attachment index out of range. Message has " & ((count of attList) as string) & " attachments."
            end if
            set att to item \(asIndex) of attList
            set attName to name of att
            try
                set attMime to MIME type of att
            on error
                set attMime to "application/octet-stream"
            end try
            set fullPath to "\(escapedDir)/" & attName
            save att in (POSIX file fullPath)
            return attName & ":::" & attMime & ":::" & fullPath
        end tell
        """

        guard let raw = runAppleScript(script) else { return }

        if raw.hasPrefix("ERROR:::") {
            let errorMsg = String(raw.dropFirst("ERROR:::".count))
            JSONOutput.error(errorMsg)
            return
        }

        let fields = raw.components(separatedBy: ":::")
        guard fields.count >= 3 else {
            JSONOutput.error("Unexpected response format from Mail.app")
            return
        }

        let result: [String: Any] = [
            "name": fields[0],
            "mimeType": fields[1],
            "path": fields[2]
        ]
        JSONOutput.success(result)
    }

    // MARK: - AppleScript Execution

    /// Mail.app's per-account/per-mailbox fallback can iterate large folders;
    /// 90s is long enough for legitimate searches on big accounts but short
    /// enough that node's default 30s timeout (which fires first) plus our
    /// signal handler still reap osascript before it wedges Mail.app for
    /// other concurrent apple-bridge instances.
    private static let mailAppleScriptTimeout: TimeInterval = 90

    /// Seconds a mailbox='all' search may spend before it stops starting new
    /// mailboxes and returns partial results. Stays well below the 30 s
    /// mail.scan budget of the TypeScript layer, which would discard everything.
    static let searchScanBudgetSeconds = 15

    private static let searchTimeoutHint =
        "Narrow the search (specific account and mailbox, or searchIn subject), " +
        "or list the mailbox with mail.list_messages and a since/before date window."

    static func runAppleScript(_ script: String, timeoutHint: String = "Narrow the search scope (specific --account or --mailbox) or use --search-in subject.") -> String? {
        return OsascriptRunner.run(
            script: script,
            timeout: mailAppleScriptTimeout,
            appName: "Mail",
            timeoutHint: timeoutHint
        )
    }

    static func escapeForAppleScript(_ str: String) -> String {
        return str
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r\n", with: "\" & (ASCII character 13) & (ASCII character 10) & \"")
            .replacingOccurrences(of: "\n", with: "\" & (ASCII character 10) & \"")
            .replacingOccurrences(of: "\r", with: "\" & (ASCII character 13) & \"")
            .replacingOccurrences(of: "\t", with: "\" & (ASCII character 9) & \"")
    }

    // MARK: - Parsers

    /// Parse "account|||mailbox^^^..." into locator dictionaries.
    private static func parseMailboxRefs(_ raw: String) -> [[String: String]] {
        return raw.components(separatedBy: "^^^").compactMap { item in
            let parts = item.components(separatedBy: "|||")
            guard parts.count == 2, !parts[0].isEmpty else { return nil }
            return ["account": parts[0], "mailbox": parts[1]]
        }
    }

    private static func parseAccountList(_ raw: String) -> [[String: Any]] {
        guard !raw.isEmpty else { return [] }

        let accountChunks = raw.components(separatedBy: "###")
        return accountChunks.compactMap { chunk -> [String: Any]? in
            let parts = chunk.components(separatedBy: "|||")
            guard parts.count >= 2 else { return nil }

            var account: [String: Any] = [
                "name": parts[0].trimmingCharacters(in: .whitespaces),
                "email": parts[1].trimmingCharacters(in: .whitespaces)
            ]

            if parts.count > 2 && !parts[2].isEmpty {
                let mboxStrings = parts[2].components(separatedBy: "^^^")
                let mailboxes: [[String: Any]] = mboxStrings.compactMap { mboxStr in
                    let name = mboxStr.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty else { return nil }
                    return [
                        "name": name,
                        "unreadCountAvailable": false
                    ]
                }
                account["mailboxes"] = mailboxes
            }
            if parts.count > 3 {
                account["mailboxesTruncated"] = parts[3].trimmingCharacters(in: .whitespacesAndNewlines) == "true"
            }
            if parts.count > 4 {
                account["mailboxCount"] = Int(parts[4].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            }

            return account
        }
    }

    private static func parseUnreadSummary(_ raw: String, limit: Int) -> [[String: Any]] {
        guard !raw.isEmpty else { return [] }

        let accountChunks = raw.components(separatedBy: "###")
        return accountChunks.compactMap { chunk -> [String: Any]? in
            let parts = chunk.components(separatedBy: ":::")
            guard parts.count >= 2 else { return nil }

            var account: [String: Any] = [
                "account": parts[0].trimmingCharacters(in: .whitespaces),
                "unreadCount": Int(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0
            ]

            if parts.count > 2 && !parts[2].isEmpty {
                let msgStrings = parts[2].components(separatedBy: "^^^")
                let messages: [[String: Any]] = msgStrings.compactMap { msgStr in
                    let fields = msgStr.components(separatedBy: "|||")
                    guard fields.count >= 4 else { return nil }
                    var msg: [String: Any] = [
                        "id": fields[0],
                        "subject": fields[1],
                        "sender": fields[2],
                        "date": fields[3]
                    ]
                    if fields.count > 4 {
                        msg["flagged"] = fields[4] == "true"
                    }
                    if fields.count > 5 {
                        let count = Int(fields[5].trimmingCharacters(in: .whitespaces)) ?? 0
                        msg["attachmentCount"] = count
                        msg["hasAttachments"] = count > 0
                    }
                    if fields.count > 6 && !fields[6].isEmpty {
                        msg["account"] = fields[6].trimmingCharacters(in: .whitespaces)
                    }
                    if fields.count > 7 && !fields[7].isEmpty {
                        msg["mailbox"] = fields[7].trimmingCharacters(in: .whitespaces)
                    }
                    return msg
                }
                account["recentUnread"] = messages
            }

            return account
        }
    }

    private static func parseMessageList(_ raw: String) -> [[String: Any]] {
        guard !raw.isEmpty else { return [] }

        let msgStrings = raw.components(separatedBy: "^^^")
        return msgStrings.compactMap { msgStr -> [String: Any]? in
            let fields = msgStr.components(separatedBy: "|||")
            guard fields.count >= 4 else { return nil }
            var msg: [String: Any] = [
                "id": fields[0],
                "subject": fields[1],
                "sender": fields[2],
                "date": fields[3]
            ]
            if fields.count > 4 { msg["read"] = fields[4] == "true" }
            if fields.count > 5 { msg["flagged"] = fields[5] == "true" }
            if fields.count > 6 {
                let count = Int(fields[6].trimmingCharacters(in: .whitespaces)) ?? 0
                msg["attachmentCount"] = count
                msg["hasAttachments"] = count > 0
            }
            if fields.count > 7 && !fields[7].isEmpty {
                msg["account"] = fields[7].trimmingCharacters(in: .whitespaces)
            }
            if fields.count > 8 && !fields[8].isEmpty {
                msg["mailbox"] = fields[8].trimmingCharacters(in: .whitespaces)
            }
            return msg
        }
    }

    private static func parseFlaggedList(_ raw: String) -> [[String: Any]] {
        guard !raw.isEmpty else { return [] }

        let msgStrings = raw.components(separatedBy: "^^^")
        return msgStrings.compactMap { msgStr -> [String: Any]? in
            let fields = msgStr.components(separatedBy: "|||")
            guard fields.count >= 4 else { return nil }
            var msg: [String: Any] = [
                "id": fields[0],
                "subject": fields[1],
                "sender": fields[2],
                "date": fields[3],
                "flagged": true
            ]
            if fields.count > 4 { msg["account"] = fields[4] }
            if fields.count > 5 {
                let count = Int(fields[5].trimmingCharacters(in: .whitespaces)) ?? 0
                msg["attachmentCount"] = count
                msg["hasAttachments"] = count > 0
            }
            if fields.count > 6 && !fields[6].isEmpty {
                msg["mailbox"] = fields[6].trimmingCharacters(in: .whitespaces)
            }
            return msg
        }
    }
}
