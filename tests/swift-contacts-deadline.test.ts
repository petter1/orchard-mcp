import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = fileURLToPath(new URL("../", import.meta.url));

function hasSwiftc(): boolean {
  try {
    execFileSync("swiftc", ["--version"], { stdio: "ignore" });
    return true;
  } catch {
    return false;
  }
}

// Reason: regression for #25. A Contacts-app fallback that started late ran
// past the 60 s bridge timeout and the whole answer was lost.
describe("Contacts-app fallback deadline", { skip: !hasSwiftc() && "swiftc not available" }, () => {
  it("ends every script by the hard end and reports stored contacts as saved", () => {
    const dir = mkdtempSync(join(tmpdir(), "orchard-contacts-deadline-"));
    try {
      const bin = join(dir, "deadline_check");
      execFileSync(
        "swiftc",
        [
          "-o",
          bin,
          join(repoRoot, "swift/Sources/AppleBridge/ContactsAppDeadline.swift"),
          join(repoRoot, "tests/swift/contacts-deadline/main.swift"),
        ],
        { stdio: "pipe" }
      );
      const out = execFileSync(bin, { encoding: "utf8" });
      assert.doesNotMatch(out, /FAIL/);
      assert.match(out, /OK/);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });
});
