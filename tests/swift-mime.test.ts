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

// Reason: mail.export_message (#15) renders HTML receipts from the raw source;
// the MIME reader must pick the HTML part, decode it, and inline cid images.
describe("Swift MIME reader for mail export", { skip: !hasSwiftc() && "swiftc not available" }, () => {
  it("decodes multipart, quoted-printable, base64, and cid parts", () => {
    const dir = mkdtempSync(join(tmpdir(), "orchard-mime-"));
    try {
      const bin = join(dir, "mime_check");
      execFileSync(
        "swiftc",
        ["-o", bin, join(repoRoot, "swift/Sources/AppleBridge/MimeMessage.swift"), join(repoRoot, "tests/swift/mime/main.swift")],
        { stdio: "pipe" }
      );
      const out = execFileSync(bin, { encoding: "utf8" });
      assert.doesNotMatch(out, /FAIL/);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });
});

// Reason: contacts.normalize_phones rewrites stored numbers and Messages
// matches handles to contacts; both depend on these phone rules.
describe("Swift phone number rules", { skip: !hasSwiftc() && "swiftc not available" }, () => {
  it("normalizes national numbers and matches all formats", () => {
    const dir = mkdtempSync(join(tmpdir(), "orchard-phones-"));
    try {
      const bin = join(dir, "phones_check");
      execFileSync(
        "swiftc",
        ["-o", bin, join(repoRoot, "swift/Sources/AppleBridge/PhoneNumbers.swift"), join(repoRoot, "tests/swift/phones/main.swift")],
        { stdio: "pipe" }
      );
      const out = execFileSync(bin, { encoding: "utf8" });
      assert.doesNotMatch(out, /FAIL/, out);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });
});
