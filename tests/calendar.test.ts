import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { eventFieldArgs, recurrenceArgs, recurrenceSchema } from "../src/tools/calendar.js";
import { assertIsoDateRangeWithinDays } from "../src/resourceGuards.js";

const calendarSwift = readFileSync(
  new URL("../swift/Sources/AppleBridge/Calendar.swift", import.meta.url),
  "utf8"
);

describe("calendar write args", () => {
  it("passes only given fields, keeping empty strings to clear values", () => {
    assert.deepEqual(eventFieldArgs({ title: "Probe", allDay: false, notes: "" }), [
      "--title", "Probe", "--all-day", "false", "--notes", "",
    ]);
    assert.deepEqual(eventFieldArgs({}), []);
  });
});

describe("calendar recurrence", () => {
  it("maps a series to bridge flags", () => {
    assert.deepEqual(recurrenceArgs({ frequency: "daily", count: 3 }), ["--repeat", "daily", "--repeat-count", "3"]);
    assert.deepEqual(recurrenceArgs({ frequency: "weekly", interval: 2, until: "2026-12-31" }), [
      "--repeat", "weekly", "--repeat-interval", "2", "--repeat-until", "2026-12-31",
    ]);
    assert.deepEqual(recurrenceArgs(undefined), []);
  });

  it("refuses count together with until", () => {
    assert.equal(recurrenceSchema.safeParse({ frequency: "daily", count: 3, until: "2026-12-31" }).success, false);
    assert.equal(recurrenceSchema.safeParse({ frequency: "hourly" }).success, false);
  });

  it("sets the rule on the new event in the bridge", () => {
    assert.match(calendarSwift, /event\.recurrenceRules = \[rule\]/);
    assert.match(calendarSwift, /EKRecurrenceEnd\(occurrenceCount: count\)/);
  });
});

describe("calendar ranges", () => {
  // Reason: live test 27.11. — start == end (one date) silently returned [].
  it("refuses an empty window and explains the exclusive end", () => {
    assert.throws(
      () => assertIsoDateRangeWithinDays("2026-11-28", "2026-11-28", 31, "calendar.list_events"),
      /end is exclusive/
    );
    assert.doesNotThrow(() => assertIsoDateRangeWithinDays("2026-11-28", "2026-11-29", 31, "calendar.list_events"));
    assert.match(calendarSwift, /guard end > start else/);
  });
});

describe("calendar write bridge contract", () => {
  it("refuses to change a recurring series implicitly", () => {
    assert.match(calendarSwift, /base\.hasRecurrenceRules && span == \.thisEvent/);
  });

  it("refuses read-only calendars before writing", () => {
    const writes = calendarSwift.match(/allowsContentModifications/g) ?? [];
    assert.ok(writes.length >= 3, "create, locate and list should check allowsContentModifications");
  });
});
