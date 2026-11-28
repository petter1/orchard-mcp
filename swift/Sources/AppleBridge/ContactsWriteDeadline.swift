import Foundation

/// One time budget per contacts write call, for every save step: framework
/// batch saves, single saves and Contacts-app fallbacks. Reason: the bridge
/// kills apple-bridge after 60 s (src/safety.ts, contactsWrite) and the whole
/// answer is lost, although some contacts may already be saved. A save step
/// starts only within `startBudget`; each osascript call gets only the time
/// left up to `hardEnd`, so the answer is written before the bridge timeout.
/// Worst case: a framework batch of 50 starting at 40 s, or a script ending
/// at 50 s, then the answer; one framework save takes well under a second
/// (test contact 28.11.: batch, single save and Contacts app in 1.3 s).
struct ContactsWriteDeadline {
    static let startBudget: TimeInterval = 40
    static let hardEnd: TimeInterval = 50
    static let maxScript: TimeInterval = 40

    /// TEST ONLY, off unless set: `ORCHARD_TEST_CONTACTS_START_BUDGET`
    /// (seconds) lowers the start budget to simulate a large call with the
    /// test contact. It can only lower the budget, never raise it.
    static let testStartBudget: TimeInterval? = {
        guard let raw = ProcessInfo.processInfo.environment["ORCHARD_TEST_CONTACTS_START_BUDGET"],
              let value = TimeInterval(raw), value >= 0 else { return nil }
        return min(value, startBudget)
    }()

    let started: Date

    init(started: Date = Date()) { self.started = started }

    var elapsed: TimeInterval { Date().timeIntervalSince(started) }
    var mayStart: Bool { Self.mayStart(elapsed: elapsed, budget: Self.testStartBudget ?? Self.startBudget) }
    var scriptTimeout: TimeInterval { Self.scriptTimeout(elapsed: elapsed) }

    static func mayStart(elapsed: TimeInterval, budget: TimeInterval = startBudget) -> Bool {
        elapsed <= budget && scriptTimeout(elapsed: elapsed) > 0
    }

    /// Seconds an osascript call may run when it starts `elapsed` seconds
    /// into the call: what is left up to `hardEnd`, at most `maxScript`.
    static func scriptTimeout(elapsed: TimeInterval) -> TimeInterval {
        max(0, min(maxScript, hardEnd - max(0, elapsed)))
    }

    /// The save loop for one flush of updated contacts: one batch, then one
    /// by one when the batch fails. Every step starts only if `mayStart()`
    /// allows it; items not started go to `skip` (reported as `timeBudget`).
    /// `batch` returns true when all items were saved; `single` saves one
    /// item, including its Contacts-app fallback.
    static func runSaves<Item>(_ items: [Item], mayStart: () -> Bool,
                               batch: ([Item]) -> Bool, single: (Item) -> Void, skip: (Item) -> Void) {
        guard !items.isEmpty else { return }
        guard mayStart() else { return items.forEach(skip) }
        if batch(items) { return }
        for item in items {
            if mayStart() { single(item) } else { skip(item) }
        }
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
