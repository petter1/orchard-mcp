import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { calendarSearchArgs } from "../src/tools/calendar.js";

const repoRoot = fileURLToPath(new URL("../", import.meta.url));
const bridgeSwift = readFileSync(
  new URL("../swift/Sources/AppleBridge/AppleBridge.swift", import.meta.url),
  "utf8"
);
const builtBridge = `${repoRoot}swift/.build/AppleBridge.app/Contents/MacOS/apple-bridge`;

// Reason: an RFC Message-ID like "-abc@notifications.google.com" was read as
// an option by ArgumentParser, so the whole mail_move batch failed (#43).
describe("bridge arguments starting with a dash (#43)", () => {
  it("parses every option value unconditionally", () => {
    const options = bridgeSwift.match(/@Option\([^\n]*/g) ?? [];
    assert.ok(options.length > 100);
    const loose = options.filter((o) => !/parsing: \.unconditional(SingleValue)?,/.test(o));
    assert.deepEqual(loose, []);
  });

  it("keeps the search query behind `--`", () => {
    assert.deepEqual(calendarSearchArgs("-x", "2026-12-01", "2026-12-02"), [
      "search", "--start", "2026-12-01", "--end", "2026-12-02", "--", "-x",
    ]);
    assert.equal((bridgeSwift.match(/@Argument\(/g) ?? []).length, 1);
  });

  it("strips only the trailing --output pair", () => {
    assert.match(bridgeSwift, /args\[args\.count - 2\] == "--output"/);
  });

  // Parse errors stop before any AppleEvent, so these calls touch no app data.
  it("accepts dash values in the built bridge", { skip: !existsSync(builtBridge) && "bridge not built" }, () => {
    const run = (args: string[]): string => {
      try {
        execFileSync(builtBridge, args, { stdio: "pipe" });
        return "";
      } catch (err) {
        return String((err as { stderr?: Buffer }).stderr ?? "");
      }
    };
    const move = run(["mail-move", "--id", "-abc@notifications.example", "--id", "--x@y", "--account", "-a", "--mailbox", "INBOX"]);
    assert.match(move, /Missing expected argument '--target-mailbox/);
    const search = run(["search", "--start", "2026-12-01", "--", "-query"]);
    assert.match(search, /Missing expected argument '--end/);
  });
});
