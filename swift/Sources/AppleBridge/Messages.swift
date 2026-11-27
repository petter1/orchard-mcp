import Contacts
import Foundation
import SQLite3

/// Read-only access to the Messages history (`~/Library/Messages/chat.db`).
/// Never writes, never sends: the database is opened with SQLITE_OPEN_READONLY
/// and `query_only`. Needs Full Disk Access for AppleBridge.app only.
enum MessagesBridge {
    static let listMaxLimit = 100
    static let readMaxLimit = 200
    static let searchMaxLimit = 50
    /// Most messages one search decodes; older history is reported as partial.
    static let searchScanCap = 20_000
    static let previewLength = 120

    static var databasePath: String {
        // Reason: tests point the bridge at a synthetic database.
        if let override = ProcessInfo.processInfo.environment["APPLE_BRIDGE_MESSAGES_DB"], !override.isEmpty {
            return override
        }
        return FileManager.default.homeDirectoryForCurrentUser.path + "/Library/Messages/chat.db"
    }

    // MARK: - Database

    final class Database {
        private var handle: OpaquePointer?
        private var columnCache: [String: Set<String>] = [:]

        init(path: String) throws {
            guard FileManager.default.fileExists(atPath: path) else {
                throw BridgeError("Messages database not found at \(path). Open Messages on this Mac once so it creates its history.")
            }
            let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
            if sqlite3_open_v2(path, &handle, flags, nil) != SQLITE_OK {
                sqlite3_close(handle)
                handle = nil
                throw BridgeError(MessagesBridge.accessMessage())
            }
            sqlite3_busy_timeout(handle, 5000)
            sqlite3_exec(handle, "PRAGMA query_only = ON", nil, nil, nil)
            // Opening succeeds lazily; the first read shows whether TCC allows it.
            do {
                _ = try query("SELECT 1 FROM sqlite_master LIMIT 1")
            } catch {
                throw BridgeError(MessagesBridge.accessMessage())
            }
        }

        deinit { sqlite3_close(handle) }

        func columns(_ table: String) -> Set<String> {
            if let cached = columnCache[table] { return cached }
            let rows = (try? query("SELECT name FROM pragma_table_info(?)", [table])) ?? []
            let names = Set(rows.compactMap { $0[0] as? String })
            columnCache[table] = names
            return names
        }

        func has(_ table: String, _ column: String) -> Bool { columns(table).contains(column) }

        /// Run a read query. Values come back as Int64, Double, String, Data or nil.
        func query(_ sql: String, _ binds: [Any?] = []) throws -> [[Any?]] {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
                throw BridgeError("Messages query failed: \(String(cString: sqlite3_errmsg(handle)))")
            }
            defer { sqlite3_finalize(statement) }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            for (i, value) in binds.enumerated() {
                let index = Int32(i + 1)
                switch value {
                case let v as Int: sqlite3_bind_int64(statement, index, Int64(v))
                case let v as Int64: sqlite3_bind_int64(statement, index, v)
                case let v as String: sqlite3_bind_text(statement, index, v, -1, transient)
                default: sqlite3_bind_null(statement, index)
                }
            }
            var rows: [[Any?]] = []
            while true {
                let step = sqlite3_step(statement)
                if step == SQLITE_DONE { break }
                guard step == SQLITE_ROW else {
                    throw BridgeError("Messages query failed: \(String(cString: sqlite3_errmsg(handle)))")
                }
                var row: [Any?] = []
                for c in 0..<sqlite3_column_count(statement) {
                    switch sqlite3_column_type(statement, c) {
                    case SQLITE_INTEGER: row.append(sqlite3_column_int64(statement, c))
                    case SQLITE_FLOAT: row.append(sqlite3_column_double(statement, c))
                    case SQLITE_TEXT: row.append(String(cString: sqlite3_column_text(statement, c)))
                    case SQLITE_BLOB:
                        let count = Int(sqlite3_column_bytes(statement, c))
                        if count > 0, let ptr = sqlite3_column_blob(statement, c) {
                            row.append(Data(bytes: ptr, count: count))
                        } else {
                            row.append(Data())
                        }
                    default: row.append(nil)
                    }
                }
                rows.append(row)
            }
            return rows
        }
    }

    struct BridgeError: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    static func accessMessage() -> String {
        let bundle = Bundle.main.bundlePath.hasSuffix(".app") ? Bundle.main.bundlePath : "AppleBridge.app"
        return "Cannot read the Messages database: access denied. Grant Full Disk Access to \(bundle) only " +
            "(System Settings > Privacy & Security > Full Disk Access > +), then try again. Orchard reads Messages read-only and never sends."
    }

    private static func open() -> Database? {
        do {
            let db = try Database(path: databasePath)
            let required: [String: [String]] = [
                "message": ["ROWID", "guid", "handle_id", "date", "is_from_me"],
                "chat": ["ROWID", "guid"],
                "handle": ["ROWID", "id"],
                "chat_message_join": ["chat_id", "message_id"],
                "chat_handle_join": ["chat_id", "handle_id"],
            ]
            for (table, cols) in required where !Set(cols).isSubset(of: db.columns(table)) {
                JSONOutput.error("Unsupported Messages database schema: table \(table) lacks \(cols.joined(separator: ", ")).")
                return nil
            }
            return db
        } catch let error as BridgeError {
            JSONOutput.error(error.message)
            return nil
        } catch {
            JSONOutput.error("Cannot open the Messages database: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Dates

    /// Messages stores seconds (old) or nanoseconds (current) since 2001-01-01.
    static func date(fromApple value: Int64) -> Date? {
        guard value > 0 else { return nil }
        let seconds = value > 1_000_000_000_000 ? Double(value) / 1_000_000_000 : Double(value)
        return Date(timeIntervalSinceReferenceDate: seconds)
    }

    static func appleNanoseconds(_ date: Date) -> Int64 {
        Int64(date.timeIntervalSinceReferenceDate * 1_000_000_000)
    }

    /// SQL expression for message.date in nanoseconds, whatever the unit.
    private static let dateNs = "(CASE WHEN m.date > 1000000000000 THEN m.date ELSE m.date * 1000000000 END)"

    /// Filter that keeps real messages: no tapbacks or group events.
    private static func visibleFilter(_ db: Database) -> String {
        var parts: [String] = []
        if db.has("message", "associated_message_type") { parts.append("COALESCE(m.associated_message_type, 0) = 0") }
        if db.has("message", "item_type") { parts.append("COALESCE(m.item_type, 0) = 0") }
        return parts.isEmpty ? "1" : parts.joined(separator: " AND ")
    }

    // MARK: - Names

    /// Resolves phone numbers and addresses to contact names when Contacts
    /// access is already granted. Never asks for access. Builds one lookup
    /// table per run, because CNContact phone predicates only match numbers
    /// written exactly as stored (+41 79 … vs 079 …).
    final class Names {
        private var phones: [String: String] = [:]
        private var emails: [String: String] = [:]
        private var ambiguous = Set<String>()

        init() {
            guard CNContactStore.authorizationStatus(for: .contacts) == .authorized else { return }
            let keys: [CNKeyDescriptor] = [
                CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
                CNContactPhoneNumbersKey as CNKeyDescriptor,
                CNContactEmailAddressesKey as CNKeyDescriptor,
            ]
            let request = CNContactFetchRequest(keysToFetch: keys)
            request.unifyResults = true
            try? CNContactStore().enumerateContacts(with: request) { contact, _ in
                guard let name = CNContactFormatter.string(from: contact, style: .fullName), !name.isEmpty else { return }
                for phone in contact.phoneNumbers {
                    self.add(Names.phoneKey(phone.value.stringValue), name, to: &self.phones)
                }
                for email in contact.emailAddresses {
                    self.add((email.value as String).lowercased(), name, to: &self.emails)
                }
            }
        }

        /// Two different names for one key means no name rather than a guess.
        private func add(_ key: String?, _ name: String, to table: inout [String: String]) {
            guard let key = key, !key.isEmpty, !ambiguous.contains(key) else { return }
            if let existing = table[key], existing != name {
                table[key] = nil
                ambiguous.insert(key)
            } else {
                table[key] = name
            }
        }

        /// Last nine digits, so national (079 …) and international (+41 79 …)
        /// forms meet. Shorter numbers (short codes) must match in full.
        static func phoneKey(_ value: String) -> String? {
            let digits = value.filter(\.isNumber)
            guard digits.count >= 3 else { return nil }
            return digits.count > 9 ? String(digits.suffix(9)) : digits
        }

        func name(for handle: String) -> String? {
            guard !handle.isEmpty else { return nil }
            if handle.contains("@") { return emails[handle.lowercased()] }
            return Names.phoneKey(handle).flatMap { phones[$0] }
        }
    }

    // MARK: - Chats

    private static func participants(_ db: Database, chatId: Int64, names: Names) -> [[String: Any]] {
        let rows = (try? db.query(
            "SELECT h.id FROM chat_handle_join chj JOIN handle h ON h.ROWID = chj.handle_id WHERE chj.chat_id = ? ORDER BY h.id",
            [chatId])) ?? []
        return rows.compactMap { row in
            guard let id = row[0] as? String else { return nil }
            var entry: [String: Any] = ["handle": id]
            if let name = names.name(for: id) { entry["name"] = name }
            return entry
        }
    }

    private static func chatTitle(displayName: String, identifier: String, participants: [[String: Any]]) -> String {
        if !displayName.isEmpty { return displayName }
        let named = participants.map { ($0["name"] as? String) ?? ($0["handle"] as? String) ?? "" }.filter { !$0.isEmpty }
        return named.isEmpty ? identifier : named.joined(separator: ", ")
    }

    static func listChats(limit: Int, offset: Int, unreadOnly: Bool) {
        guard limit >= 1, limit <= listMaxLimit, offset >= 0 else {
            JSONOutput.error("limit must be 1–\(listMaxLimit) and offset ≥ 0.")
            return
        }
        guard let db = open() else { return }
        let names = Names()
        let visible = visibleFilter(db)
        let unreadExpr = db.has("message", "is_read")
            ? "SUM(CASE WHEN m.is_from_me = 0 AND COALESCE(m.is_read, 1) = 0 AND \(visible) THEN 1 ELSE 0 END)"
            : "0"
        let displayExpr = db.has("chat", "display_name") ? "COALESCE(c.display_name, '')" : "''"
        let identExpr = db.has("chat", "chat_identifier") ? "COALESCE(c.chat_identifier, '')" : "c.guid"
        let serviceExpr = db.has("chat", "service_name") ? "COALESCE(c.service_name, '')" : "''"
        let sql = """
        SELECT c.ROWID, \(identExpr), \(displayExpr), \(serviceExpr), MAX(\(dateNs)) AS last, \(unreadExpr) AS unread
        FROM chat c
        JOIN chat_message_join cmj ON cmj.chat_id = c.ROWID
        JOIN message m ON m.ROWID = cmj.message_id
        GROUP BY c.ROWID
        \(unreadOnly ? "HAVING unread > 0" : "")
        ORDER BY last DESC
        LIMIT ? OFFSET ?
        """
        do {
            let rows = try db.query(sql, [limit + 1, offset])
            var chats: [[String: Any]] = []
            for row in rows.prefix(limit) {
                let chatId = row[0] as? Int64 ?? 0
                let people = participants(db, chatId: chatId, names: names)
                var chat: [String: Any] = [
                    "chatId": chatId,
                    "title": chatTitle(displayName: row[2] as? String ?? "", identifier: row[1] as? String ?? "", participants: people),
                    "participants": people,
                    "isGroup": people.count > 1,
                    "service": row[3] as? String ?? "",
                    "unread": Int(row[5] as? Int64 ?? 0)
                ]
                if let last = row[4] as? Int64, let date = date(fromApple: last) { chat["lastMessageDate"] = iso8601(date) }
                if let preview = lastPreview(db, chatId: chatId, visible: visible) { chat["lastMessage"] = preview }
                chats.append(chat)
            }
            JSONOutput.success([
                "chats": chats,
                "offset": offset,
                "limit": limit,
                "hasMore": rows.count > limit
            ] as [String: Any])
        } catch let error as BridgeError {
            JSONOutput.error(error.message)
        } catch {
            JSONOutput.error(error.localizedDescription)
        }
    }

    private static func lastPreview(_ db: Database, chatId: Int64, visible: String) -> [String: Any]? {
        let body = db.has("message", "attributedBody") ? "m.attributedBody" : "NULL"
        guard let row = (try? db.query("""
            SELECT m.text, \(body), m.is_from_me FROM chat_message_join cmj JOIN message m ON m.ROWID = cmj.message_id
            WHERE cmj.chat_id = ? AND \(visible) ORDER BY m.date DESC LIMIT 1
            """, [chatId]))?.first else { return nil }
        let text = MessageText.text(column: row[0] as? String, attributedBody: row[1] as? Data) ?? "[attachment]"
        return ["text": truncate(text, previewLength), "fromMe": (row[2] as? Int64 ?? 0) != 0]
    }

    // MARK: - Messages

    private static func messageColumns(_ db: Database) -> String {
        let body = db.has("message", "attributedBody") ? "m.attributedBody" : "NULL"
        let attach = db.has("message", "cache_has_attachments") ? "COALESCE(m.cache_has_attachments, 0)" : "0"
        let read = db.has("message", "is_read") ? "COALESCE(m.is_read, 1)" : "1"
        return "m.ROWID, \(dateNs), m.is_from_me, COALESCE(h.id, ''), m.text, \(body), \(attach), \(read)"
    }

    private static func attachments(_ db: Database, messageId: Int64) -> [[String: Any]] {
        guard db.has("attachment", "ROWID"), db.has("message_attachment_join", "message_id") else { return [] }
        let name = db.has("attachment", "transfer_name") ? "COALESCE(a.transfer_name, '')" : "''"
        let mime = db.has("attachment", "mime_type") ? "COALESCE(a.mime_type, '')" : "''"
        let rows = (try? db.query(
            "SELECT \(name), \(mime) FROM message_attachment_join maj JOIN attachment a ON a.ROWID = maj.attachment_id WHERE maj.message_id = ?",
            [messageId])) ?? []
        // Names and types only: file paths stay private to the Mac.
        return rows.map { ["name": $0[0] as? String ?? "", "mimeType": $0[1] as? String ?? ""] }
    }

    private static func message(_ db: Database, _ row: [Any?], names: Names, maxLength: Int) -> [String: Any] {
        let id = row[0] as? Int64 ?? 0
        let fromMe = (row[2] as? Int64 ?? 0) != 0
        let handle = row[3] as? String ?? ""
        var out: [String: Any] = ["id": id, "fromMe": fromMe]
        if let ns = row[1] as? Int64, let date = date(fromApple: ns) { out["date"] = iso8601(date) }
        if !fromMe {
            out["sender"] = handle
            if let name = names.name(for: handle) { out["senderName"] = name }
            out["read"] = (row[7] as? Int64 ?? 1) != 0
        }
        if let text = MessageText.text(column: row[4] as? String, attributedBody: row[5] as? Data) {
            out["text"] = truncate(text, maxLength)
            if text.count > maxLength { out["truncated"] = true }
        }
        if (row[6] as? Int64 ?? 0) != 0 {
            let files = attachments(db, messageId: id)
            if !files.isEmpty { out["attachments"] = files }
        }
        if out["text"] == nil && out["attachments"] == nil { out["text"] = "[unsupported message]" }
        return out
    }

    static func readChat(chatId: Int64, limit: Int, before: String?, since: String?, maxLength: Int) {
        guard limit >= 1, limit <= readMaxLimit, maxLength >= 50, maxLength <= 10_000 else {
            JSONOutput.error("limit must be 1–\(readMaxLimit) and maxLength 50–10000.")
            return
        }
        let beforeDate: Date?, sinceDate: Date?
        do {
            beforeDate = try before.map(DateParsing.parseISO)
            sinceDate = try since.map(DateParsing.parseISO)
        } catch {
            JSONOutput.error("Invalid date: \(error.localizedDescription). Use ISO 8601, e.g. 2026-11-27 or 2026-11-27T18:00:00.")
            return
        }
        guard let db = open() else { return }
        let names = Names()
        do {
            let chatRows = try db.query(
                "SELECT \(db.has("chat", "chat_identifier") ? "COALESCE(chat_identifier, '')" : "guid"), \(db.has("chat", "display_name") ? "COALESCE(display_name, '')" : "''") FROM chat WHERE ROWID = ?",
                [chatId])
            guard let chatRow = chatRows.first else {
                JSONOutput.error("Chat \(chatId) not found. Use messages.list_chats for chat IDs.")
                return
            }
            var conditions = ["cmj.chat_id = ?", visibleFilter(db)]
            var binds: [Any?] = [chatId]
            if let b = beforeDate { conditions.append("\(dateNs) < ?"); binds.append(appleNanoseconds(b)) }
            if let s = sinceDate { conditions.append("\(dateNs) >= ?"); binds.append(appleNanoseconds(s)) }
            binds.append(limit + 1)
            let rows = try db.query("""
                SELECT \(messageColumns(db))
                FROM chat_message_join cmj
                JOIN message m ON m.ROWID = cmj.message_id
                LEFT JOIN handle h ON h.ROWID = m.handle_id
                WHERE \(conditions.joined(separator: " AND "))
                ORDER BY m.date DESC
                LIMIT ?
                """, binds)
            let page = Array(rows.prefix(limit))
            let messages = page.reversed().map { message(db, $0, names: names, maxLength: maxLength) }
            let people = participants(db, chatId: chatId, names: names)
            var result: [String: Any] = [
                "chatId": chatId,
                "title": chatTitle(displayName: chatRow[1] as? String ?? "", identifier: chatRow[0] as? String ?? "", participants: people),
                "participants": people,
                "messages": messages,
                "hasMore": rows.count > limit
            ]
            if rows.count > limit, let oldest = messages.first?["date"] {
                result["nextBefore"] = oldest
            }
            JSONOutput.success(result)
        } catch let error as BridgeError {
            JSONOutput.error(error.message)
        } catch {
            JSONOutput.error(error.localizedDescription)
        }
    }

    static func search(query: String, chatId: Int64?, since: String?, before: String?, limit: Int) {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard needle.count >= 2 else {
            JSONOutput.error("Search text must have at least 2 characters.")
            return
        }
        guard limit >= 1, limit <= searchMaxLimit else {
            JSONOutput.error("limit must be 1–\(searchMaxLimit).")
            return
        }
        let beforeDate: Date?, sinceDate: Date?
        do {
            beforeDate = try before.map(DateParsing.parseISO)
            sinceDate = try since.map(DateParsing.parseISO)
        } catch {
            JSONOutput.error("Invalid date: \(error.localizedDescription). Use ISO 8601, e.g. 2026-11-27.")
            return
        }
        guard let db = open() else { return }
        let names = Names()
        var conditions = [visibleFilter(db)]
        var binds: [Any?] = []
        if let c = chatId { conditions.append("cmj.chat_id = ?"); binds.append(c) }
        if let b = beforeDate { conditions.append("\(dateNs) < ?"); binds.append(appleNanoseconds(b)) }
        if let s = sinceDate { conditions.append("\(dateNs) >= ?"); binds.append(appleNanoseconds(s)) }
        binds.append(searchScanCap + 1)
        do {
            // Reason: most current rows keep their text only in attributedBody,
            // so SQL LIKE misses them; decode a bounded window newest first.
            let rows = try db.query("""
                SELECT \(messageColumns(db)), cmj.chat_id
                FROM chat_message_join cmj
                JOIN message m ON m.ROWID = cmj.message_id
                LEFT JOIN handle h ON h.ROWID = m.handle_id
                WHERE \(conditions.joined(separator: " AND "))
                ORDER BY m.date DESC
                LIMIT ?
                """, binds)
            let scanned = rows.prefix(searchScanCap)
            var hits: [[String: Any]] = []
            var oldestScanned: String?
            for row in scanned {
                if let ns = row[1] as? Int64, let d = date(fromApple: ns) { oldestScanned = iso8601(d) }
                guard let text = MessageText.text(column: row[4] as? String, attributedBody: row[5] as? Data),
                      let range = text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) else { continue }
                var hit = message(db, row, names: names, maxLength: 10_000)
                hit["text"] = snippet(text, around: range)
                hit.removeValue(forKey: "truncated")
                hit["chatId"] = row[8] as? Int64 ?? 0
                hits.append(hit)
                if hits.count >= limit { break }
            }
            var result: [String: Any] = ["query": needle, "messages": hits, "count": hits.count]
            if hits.count < limit && rows.count > searchScanCap {
                result["partial"] = true
                result["searchedBack"] = oldestScanned ?? ""
                result["hint"] = "Only the newest \(searchScanCap) messages were searched. Narrow with chatId or since/before to search older history."
            }
            JSONOutput.success(result)
        } catch let error as BridgeError {
            JSONOutput.error(error.message)
        } catch {
            JSONOutput.error(error.localizedDescription)
        }
    }

    // MARK: - Text helpers

    static func truncate(_ text: String, _ max: Int) -> String {
        text.count > max ? String(text.prefix(max)) + "…" : text
    }

    static func snippet(_ text: String, around range: Range<String.Index>, context: Int = 80) -> String {
        let start = text.index(range.lowerBound, offsetBy: -context, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: context, limitedBy: text.endIndex) ?? text.endIndex
        return (start > text.startIndex ? "…" : "") + text[start..<end] + (end < text.endIndex ? "…" : "")
    }
}
