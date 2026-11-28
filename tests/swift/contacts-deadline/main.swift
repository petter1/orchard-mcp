// Checks ContactsWriteDeadline and ContactsAppVerdict (compiled together with ContactsWriteDeadline.swift).
import Foundation

var failures = 0
func check<T: Equatable>(_ got: T, _ want: T, _ label: String) {
    if got != want { print("FAIL \(label): got \(got), want \(want)"); failures += 1 }
}

typealias D = ContactsWriteDeadline
check(D.scriptTimeout(elapsed: 0), 40, "fresh call gets the full script time")
check(D.scriptTimeout(elapsed: 5), 40, "early call capped at maxScript")
check(D.scriptTimeout(elapsed: 39), 11, "late start only gets the time up to the hard end")
check(D.scriptTimeout(elapsed: 50), 0, "nothing left at the hard end")
check(D.scriptTimeout(elapsed: 70), 0, "never negative")
check(D.mayStart(elapsed: 0), true, "may start at once")
check(D.mayStart(elapsed: 40), true, "may start at the start budget")
check(D.mayStart(elapsed: 40.5), false, "no start after the start budget")
// Reason: the regression of 28.11.: a fallback starting at 39 s ran to 79 s.
for elapsed in stride(from: 0.0, through: 40.0, by: 0.5) where D.mayStart(elapsed: elapsed) {
    check(elapsed + D.scriptTimeout(elapsed: elapsed) <= 50, true, "script ends by the hard end at \(elapsed)")
}
check(D(started: Date().addingTimeInterval(-45)).mayStart, false, "deadline measured from the call's start")
check(D(started: Date().addingTimeInterval(-45)).scriptTimeout <= 5, true, "remaining time from the call's start")

typealias V = ContactsAppVerdict
check(V.of(.timedOut, stored: true, fallbackCode: "x"), .saved, "timed out but stored counts as saved")
check(V.of(.failed("boom"), stored: true, fallbackCode: "x"), .saved, "failed but stored counts as saved")
check(V.of(.ok, stored: true, fallbackCode: "x"), .saved, "ok and stored")
if case .failed(let code, _) = V.of(.timedOut, stored: false, fallbackCode: "x") {
    check(code, "contactsAppTimeout", "timed out and not stored")
} else { print("FAIL timed out and not stored: saved"); failures += 1 }
check(V.of(.failed("boom"), stored: false, fallbackCode: "CNErrorDomain 134092"), .failed(code: "CNErrorDomain 134092", error: "boom"), "failed keeps the existing code")
if case .failed(let code, _) = V.of(.ok, stored: false, fallbackCode: "x") { check(code, "x", "ok but differing") }
else { print("FAIL ok but differing: saved"); failures += 1 }

// Save loop (#26): every framework batch and single save checks the deadline.
// `clock` is the simulated elapsed time; each save step advances it.
func simulate(flushes: [[Int]], batchOK: Bool, batchCost: TimeInterval, singleCost: TimeInterval,
              start: TimeInterval = 0) -> (saved: [Int], skipped: [Int], batches: Int) {
    var clock = start, saved: [Int] = [], skipped: [Int] = [], batches = 0
    for items in flushes {
        D.runSaves(items, mayStart: { D.mayStart(elapsed: clock) }, batch: { items in
            batches += 1; clock += batchCost
            if batchOK { saved += items }
            return batchOK
        }, single: { item in clock += singleCost; saved.append(item) }, skip: { skipped.append($0) })
    }
    return (saved, skipped, batches)
}
let flushes = stride(from: 0, to: 318, by: 50).map { Array($0..<min($0 + 50, 318)) }
// Reason: the regression of 28.11.: 318 contacts, saves ran past 60 s.
let slow = simulate(flushes: flushes, batchOK: true, batchCost: 9, singleCost: 1)
check(slow.batches, 5, "no batch starts after the budget")
check(slow.saved, Array(0..<250), "batches within the budget are saved")
check(slow.skipped, Array(250..<318), "later flushes are all timeBudget")
let fallback = simulate(flushes: flushes, batchOK: false, batchCost: 1, singleCost: 1)
check(fallback.saved.count + fallback.skipped.count, 318, "every contact is saved or skipped")
check(fallback.skipped.first, 40, "single saves stop at the budget (batch 0–1 s, item k starts at 1+k s)")
check(fallback.batches, 1, "no batch after the budget")
let late = simulate(flushes: [Array(0..<50)], batchOK: true, batchCost: 1, singleCost: 1, start: 41)
check(late.batches, 0, "batch skipped when called after the budget")
check(late.skipped.count, 50, "all of a skipped batch is timeBudget")
let empty = simulate(flushes: [[]], batchOK: true, batchCost: 1, singleCost: 1, start: 41)
check(empty.skipped.count + empty.batches, 0, "empty flush does nothing")
check(D.mayStart(elapsed: 10, budget: 5), false, "lowered test budget stops earlier")
check(D.testStartBudget == nil, ProcessInfo.processInfo.environment["ORCHARD_TEST_CONTACTS_START_BUDGET"] == nil, "test override off by default")

print(failures == 0 ? "OK" : "FAILURES \(failures)")
exit(failures == 0 ? 0 : 1)
