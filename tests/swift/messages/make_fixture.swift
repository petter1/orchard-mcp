// Builds a synthetic Messages database for tests/messages.test.ts.
// Synthetic data only: no real chats, names, or numbers.
// Usage: make_fixture <path/to/chat.db>
import Foundation
import SQLite3

let path = CommandLine.arguments[1]
try? FileManager.default.removeItem(atPath: path)
var db: OpaquePointer?
guard sqlite3_open(path, &db) == SQLITE_OK else { fatalError("open") }

func exec(_ sql: String) {
    var err: UnsafeMutablePointer<CChar>?
    if sqlite3_exec(db, sql, nil, nil, &err) != SQLITE_OK { fatalError(String(cString: err!)) }
}

exec("""
CREATE TABLE handle (ROWID INTEGER PRIMARY KEY, id TEXT NOT NULL, service TEXT);
CREATE TABLE chat (ROWID INTEGER PRIMARY KEY, guid TEXT NOT NULL, chat_identifier TEXT, service_name TEXT, display_name TEXT);
CREATE TABLE chat_message_join (chat_id INTEGER, message_id INTEGER, message_date INTEGER DEFAULT 0);
CREATE TABLE chat_handle_join (chat_id INTEGER, handle_id INTEGER);
CREATE TABLE message (ROWID INTEGER PRIMARY KEY, guid TEXT NOT NULL, text TEXT, attributedBody BLOB, handle_id INTEGER,
  date INTEGER DEFAULT 0, is_from_me INTEGER DEFAULT 0, is_read INTEGER DEFAULT 0, cache_has_attachments INTEGER DEFAULT 0,
  item_type INTEGER DEFAULT 0, associated_message_type INTEGER DEFAULT 0);
CREATE TABLE attachment (ROWID INTEGER PRIMARY KEY, guid TEXT, filename TEXT, transfer_name TEXT, mime_type TEXT);
CREATE TABLE message_attachment_join (message_id INTEGER, attachment_id INTEGER);
INSERT INTO handle VALUES (1, '+41790000001', 'iMessage'), (2, 'alex@example.invalid', 'iMessage');
INSERT INTO chat VALUES (1, 'iMessage;-;+41790000001', '+41790000001', 'iMessage', ''),
                        (2, 'iMessage;+;chat42', 'chat42', 'iMessage', 'Testgruppe');
INSERT INTO chat_handle_join VALUES (1, 1), (2, 1), (2, 2);
INSERT INTO attachment VALUES (1, 'a1', '~/Library/Messages/Attachments/secret/path.jpg', 'foto.jpg', 'image/jpeg');
""")

// Nanoseconds since 2001-01-01 for 2026-11-2xT12:00:00Z.
func ns(_ day: Int, _ hour: Int = 12) -> Int64 {
    var c = DateComponents(); c.year = 2026; c.month = 11; c.day = day; c.hour = hour
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    return Int64(cal.date(from: c)!.timeIntervalSinceReferenceDate * 1_000_000_000)
}

func archived(_ text: String, mutable: Bool = false) -> Data {
    let value: NSAttributedString = mutable ? NSMutableAttributedString(string: text) : NSAttributedString(string: text)
    return NSArchiver.archivedData(withRootObject: value)
}

var stmt: OpaquePointer?
let insert = "INSERT INTO message (ROWID, guid, text, attributedBody, handle_id, date, is_from_me, is_read, cache_has_attachments, associated_message_type) VALUES (?,?,?,?,?,?,?,?,?,?)"
sqlite3_prepare_v2(db, insert, -1, &stmt, nil)
let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
func add(_ id: Int64, chat: Int64, text: String?, body: Data?, handle: Int64, date: Int64, fromMe: Bool, read: Bool = true, attach: Bool = false, assoc: Int64 = 0) {
    sqlite3_reset(stmt)
    sqlite3_bind_int64(stmt, 1, id)
    sqlite3_bind_text(stmt, 2, "g\(id)", -1, transient)
    if let t = text { sqlite3_bind_text(stmt, 3, t, -1, transient) } else { sqlite3_bind_null(stmt, 3) }
    if let b = body { _ = b.withUnsafeBytes { sqlite3_bind_blob(stmt, 4, $0.baseAddress, Int32(b.count), transient) } } else { sqlite3_bind_null(stmt, 4) }
    sqlite3_bind_int64(stmt, 5, handle)
    sqlite3_bind_int64(stmt, 6, date)
    sqlite3_bind_int64(stmt, 7, fromMe ? 1 : 0)
    sqlite3_bind_int64(stmt, 8, read ? 1 : 0)
    sqlite3_bind_int64(stmt, 9, attach ? 1 : 0)
    sqlite3_bind_int64(stmt, 10, assoc)
    guard sqlite3_step(stmt) == SQLITE_DONE else { fatalError("insert \(id)") }
    exec("INSERT INTO chat_message_join (chat_id, message_id) VALUES (\(chat), \(id))")
}

add(1, chat: 1, text: "Hoi, chunsch hüt?", body: nil, handle: 1, date: ns(20), fromMe: false)
add(2, chat: 1, text: nil, body: archived("Ja, um 18 Uhr beim Bahnhof"), handle: 0, date: ns(20, 13), fromMe: true)
add(3, chat: 1, text: nil, body: archived(String(repeating: "Länger Text mit Emoji 🎉 ", count: 30), mutable: true), handle: 1, date: ns(21), fromMe: false, read: false)
add(4, chat: 1, text: "Liked “Ja, um 18 Uhr”", body: nil, handle: 1, date: ns(21, 13), fromMe: false, assoc: 2000)
add(5, chat: 2, text: "\u{FFFC}", body: nil, handle: 2, date: ns(22), fromMe: false, read: false, attach: true)
add(6, chat: 2, text: nil, body: archived("Gruppen-Info: Treffpunkt Café Zürich"), handle: 1, date: ns(23), fromMe: false, read: false)
exec("INSERT INTO message_attachment_join VALUES (5, 1)")
sqlite3_finalize(stmt)
sqlite3_close(db)
print("ok")
