// Checks ContactsAppDeadline and ContactsAppVerdict (compiled together with ContactsAppDeadline.swift).
import Foundation

var failures = 0
func check<T: Equatable>(_ got: T, _ want: T, _ label: String) {
    if got != want { print("FAIL \(label): got \(got), want \(want)"); failures += 1 }
}

typealias D = ContactsAppDeadline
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

print(failures == 0 ? "OK" : "FAILURES \(failures)")
exit(failures == 0 ? 0 : 1)
