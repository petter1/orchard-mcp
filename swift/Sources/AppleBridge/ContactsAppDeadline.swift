import Foundation

/// One time budget per contacts write call for the Contacts-app fallback.
/// Reason: the bridge kills apple-bridge after 60 s (src/safety.ts,
/// contactsWrite) and the whole answer is lost, although the Contacts app may
/// already have saved some contacts. Fallbacks start only within
/// `startBudget`, and each osascript call gets only the time left up to
/// `hardEnd`, so the answer is written before the bridge timeout.
struct ContactsAppDeadline {
    static let startBudget: TimeInterval = 40
    static let hardEnd: TimeInterval = 50
    static let maxScript: TimeInterval = 40

    let started: Date

    init(started: Date = Date()) { self.started = started }

    var elapsed: TimeInterval { Date().timeIntervalSince(started) }
    var mayStart: Bool { Self.mayStart(elapsed: elapsed) }
    var scriptTimeout: TimeInterval { Self.scriptTimeout(elapsed: elapsed) }

    static func mayStart(elapsed: TimeInterval) -> Bool {
        elapsed <= startBudget && scriptTimeout(elapsed: elapsed) > 0
    }

    /// Seconds an osascript call may run when it starts `elapsed` seconds
    /// into the call: what is left up to `hardEnd`, at most `maxScript`.
    static func scriptTimeout(elapsed: TimeInterval) -> TimeInterval {
        max(0, min(maxScript, hardEnd - max(0, elapsed)))
    }
}

/// How a Contacts-app script ended.
enum ContactsAppRun: Equatable {
    case ok
    case timedOut
    case failed(String)
}

/// What the caller reports for a contact after a Contacts-app fallback.
enum ContactsAppVerdict: Equatable {
    case saved
    case failed(code: String, error: String)

    /// The stored state decides: a script that timed out or failed may still
    /// have been applied by the Contacts app, so `stored` (read back through
    /// the framework) wins over how the script ended.
    static func of(_ run: ContactsAppRun, stored: Bool, fallbackCode: String) -> ContactsAppVerdict {
        if stored { return .saved }
        switch run {
        case .timedOut:
            return .failed(code: "contactsAppTimeout",
                           error: "The Contacts app did not finish in time; the change was not stored when checked. Run a preview before calling again for this contact.")
        case .failed(let message):
            return .failed(code: fallbackCode, error: message.isEmpty ? "Contacts app could not save the contact." : message)
        case .ok:
            return .failed(code: fallbackCode, error: "Contacts app saved, but the stored values differ.")
        }
    }
}
