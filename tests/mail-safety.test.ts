import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  appendMailLocatorArgs,
  MAIL_BATCH_MAX_IDS,
  MAIL_DRAFT_MAX_ATTACHMENTS,
  normalizeMailboxPath,
  requireMailLocator,
} from "../src/mailSafety.js";
import { createOrchardServer } from "../src/server.js";
import { OPERATION_PROFILES } from "../src/safety.js";
import { buildMailExportCall, MAIL_EXPORT_MAX_IDS } from "../src/tools/mail.js";

const repoRoot = new URL("../", import.meta.url);

function readRepoFile(path: string): string {
  return readFileSync(new URL(path, repoRoot), "utf8");
}

function swiftFunctionBody(name: string): string {
  const source = readRepoFile("swift/Sources/AppleBridge/Mail.swift");
  const start = source.indexOf(`static func ${name}`);
  assert.notEqual(start, -1, `${name} should exist`);
  const next = source.indexOf("\n    ///", start + 1);
  return source.slice(start, next === -1 ? source.length : next);
}

describe("mail locator safety", () => {
  it("requires account and mailbox before saving an attachment", () => {
    assert.throws(
      () => requireMailLocator("mail.save_attachment", {}),
      /requires account and mailbox/
    );
    assert.throws(
      () => requireMailLocator("mail.save_attachment", { account: "Proton" }),
      /requires account and mailbox/
    );
    assert.doesNotThrow(() =>
      requireMailLocator("mail.save_attachment", {
        account: "Proton",
        mailbox: "INBOX",
      })
    );
  });

  it("passes account and mailbox locators through to the Swift bridge", () => {
    const args = ["mail-save-attachment", "--id", "abc", "--index", "0"];
    appendMailLocatorArgs(args, { account: "Proton", mailbox: "INBOX" });
    assert.deepEqual(args, [
      "mail-save-attachment",
      "--id",
      "abc",
      "--index",
      "0",
      "--account",
      "Proton",
      "--mailbox",
      "INBOX",
    ]);
  });

  it("does not let message lookup fall back to every mailbox of every account", () => {
    assert.doesNotMatch(swiftFunctionBody("readMessage"), /repeat with acct in every account/);
    assert.doesNotMatch(swiftFunctionBody("saveAttachment"), /repeat with acct in every account/);
  });

  it("keeps account listing bounded and metadata-only", () => {
    const body = swiftFunctionBody("listAccounts");

    assert.match(body, /set mailboxLimit to 50/);
    assert.doesNotMatch(body, /on listMailboxes/);
    assert.doesNotMatch(body, /unread count of mbox/);
  });
});

describe("mail.create_mailbox path validation", () => {
  it("accepts plain and nested names and trims whitespace", () => {
    assert.equal(normalizeMailboxPath("  Receipts "), "Receipts");
    assert.equal(normalizeMailboxPath("Projects/2026"), "Projects/2026");
  });

  it("rejects empty names and empty path segments", () => {
    for (const bad of ["", "   ", "/Projects", "Projects/", "Projects//2026", "Projects/ /2026"]) {
      assert.throws(() => normalizeMailboxPath(bad), /must not be empty/, JSON.stringify(bad));
    }
  });

  it("rejects control characters and overlong names", () => {
    assert.throws(() => normalizeMailboxPath("a\nb"), /control characters/);
    assert.throws(() => normalizeMailboxPath("x".repeat(201)), /at most 200/);
  });
});

describe("mail.move bridge contract", () => {
  it("keeps the batch bounded", () => {
    assert.equal(MAIL_BATCH_MAX_IDS, 25);
  });

  it("looks messages up only in the given source mailbox and checks both mailboxes first", () => {
    const body = swiftFunctionBody("moveMessages");
    assert.match(body, /whose message id is theId/);
    assert.doesNotMatch(body, /every mailbox/);
    assert.ok(body.indexOf("ERROR_TARGET_NOT_FOUND") < body.indexOf("move targetMsg"));
    assert.ok(body.indexOf("ERROR_SOURCE_NOT_FOUND") < body.indexOf("move targetMsg"));
  });
});

describe("mail status bridge contract", () => {
  it("keeps the batch bounded", () => {
    assert.equal(MAIL_BATCH_MAX_IDS, 25);
  });

  it("looks messages up only in the given mailbox", () => {
    const body = swiftFunctionBody("setStatus");
    assert.match(body, /whose message id is theId/);
    assert.doesNotMatch(body, /every mailbox/);
    assert.match(body, /ERROR_SOURCE_NOT_FOUND/);
  });
});

describe("mail.search locator", () => {
  it("reads account and mailbox from the message instead of hard-coding INBOX", () => {
    const body = swiftFunctionBody("search");
    assert.doesNotMatch(body, /mailbox \?\? "INBOX"/);
    assert.match(body, /name of account of msgMboxRef/);
  });
});

describe("mail.list_messages bridge contract", () => {
  it("stays inside one mailbox and caps the page size", () => {
    const body = swiftFunctionBody("listMessages");
    assert.match(body, /every message of srcBox/);
    assert.doesNotMatch(body, /every mailbox|every account/);
    const cmd = readRepoFile("swift/Sources/AppleBridge/AppleBridge.swift");
    assert.match(cmd, /limit: max\(1, min\(limit, 200\)\)/);
  });
});

describe("mail.create_draft attachments and save-only", () => {
  const tool = (createOrchardServer({ platform: "darwin" }) as any)._registeredTools
    .mail_create_draft;
  const base = { to: "a@example.invalid", subject: "s", body: "b" };

  it("accepts attachment paths and openWindow", () => {
    const parsed = tool.inputSchema.safeParse({
      ...base,
      attachments: ["~/Documents/receipt.pdf"],
      openWindow: false,
    });
    assert.equal(parsed.success, true);
  });

  it(`rejects more than ${MAIL_DRAFT_MAX_ATTACHMENTS} attachments and empty paths`, () => {
    const tooMany = Array.from({ length: MAIL_DRAFT_MAX_ATTACHMENTS + 1 }, (_, i) => `~/f${i}`);
    assert.equal(tool.inputSchema.safeParse({ ...base, attachments: tooMany }).success, false);
    assert.equal(tool.inputSchema.safeParse({ ...base, attachments: [""] }).success, false);
  });

  it("keeps the attachment limit in sync with the Swift bridge", () => {
    const source = readRepoFile("swift/Sources/AppleBridge/Mail.swift");
    assert.match(
      source,
      new RegExp(`static let draftAttachmentMaxCount = ${MAIL_DRAFT_MAX_ATTACHMENTS}\\b`)
    );
  });

  it("validates attachments as existing files under home and never sends", () => {
    const resolve = swiftFunctionBody("resolveDraftAttachments");
    assert.match(resolve, /FilesBridge\.validatePath\(path, mustExist: true\)/);
    assert.match(resolve, /isDir\.boolValue/);
    assert.match(resolve, /draftAttachmentMaxBytes/);

    const draft = swiftFunctionBody("createDraft");
    assert.match(draft, /resolveDraftAttachments\(attachments\)/);
    assert.match(draft, /save newMsg/);
    assert.doesNotMatch(draft, /\bsend\b/);
  });
});

describe("mail.search partial results (#16)", () => {
  it("stops starting new mailboxes before the TypeScript budget runs out", async () => {
    const body = swiftFunctionBody("search");
    assert.match(body, /\(current date\) - startTime\) > \\\(searchScanBudgetSeconds\)/);
    assert.match(body, /"partial": true/);
    assert.match(body, /"unsearchedMailboxes"/);
    const source = readRepoFile("swift/Sources/AppleBridge/Mail.swift");
    const budget = Number(/static let searchScanBudgetSeconds = (\d+)/.exec(source)?.[1]);
    const { OPERATION_PROFILES } = await import("../src/safety.js");
    assert.ok(budget * 1000 <= OPERATION_PROFILES.mailScan.timeoutMs / 2);
  });

  it("adds a way forward to search timeouts only", async () => {
    const { withMailSearchTimeoutHint, MAIL_SEARCH_TIMEOUT_HINT } = await import(
      "../src/tools/mail.js"
    );
    await assert.rejects(
      withMailSearchTimeoutHint(async () => {
        throw new Error("apple-bridge timed out after 30000ms");
      }),
      (err: Error) => err.message.endsWith(MAIL_SEARCH_TIMEOUT_HINT)
    );
    await assert.rejects(
      withMailSearchTimeoutHint(async () => {
        throw new Error("Mail is not running");
      }),
      { message: "Mail is not running" }
    );
  });
});

describe("mail.export_message safety (#15)", () => {
  const source = readRepoFile("swift/Sources/AppleBridge/MailExport.swift");

  it("renders with JavaScript off and remote loads blocked, or not at all", () => {
    assert.match(source, /allowsContentJavaScript = false/);
    assert.match(source, /"url-filter":"\.\*"\},"action":\{"type":"block"\}/);
    assert.match(source, /refusing to render without it/);
    assert.match(source, /websiteDataStore = \.nonPersistent\(\)/);
  });

  it("writes only under home and never overwrites", () => {
    assert.match(source, /FilesBridge\.validatePath\(outputDir, mustExist: false\)/);
    assert.match(source, /\.withoutOverwriting/);
    assert.match(source, /uniqueFileURL/);
  });

  it("requires account and mailbox in the tool schema", () => {
    const tool = (createOrchardServer({ platform: "darwin" }) as any)._registeredTools
      .mail_export_message;
    assert.equal(tool.inputSchema.safeParse({ messageId: "x" }).success, false);
    assert.equal(
      tool.inputSchema.safeParse({ messageId: "x", account: "iCloud", mailbox: "INBOX", format: "eml" })
        .success,
      true
    );
    assert.equal(
      tool.inputSchema.safeParse({ messageId: "x", account: "iCloud", mailbox: "INBOX", format: "html" })
        .success,
      false
    );
  });
});

describe("mail.export_message several messages into one PDF (#15)", () => {
  const base = { account: "Acct", mailbox: "INBOX" };
  const source = readRepoFile("swift/Sources/AppleBridge/MailExport.swift");
  const command = readRepoFile("swift/Sources/AppleBridge/AppleBridge.swift");

  it("keeps the single-message call unchanged", () => {
    const { args, profile } = buildMailExportCall({ ...base, messageId: "m1" });
    assert.deepEqual(args, ["mail-export", "--id", "m1", "--account", "Acct", "--mailbox", "INBOX", "--format", "pdf"]);
    assert.equal(profile, OPERATION_PROFILES.mailExport);
    assert.deepEqual(buildMailExportCall({ ...base, messageId: "m1", format: "eml", path: "~/x" }).args, [
      "mail-export", "--id", "m1", "--account", "Acct", "--mailbox", "INBOX", "--format", "eml", "--path", "~/x",
    ]);
  });

  it("passes several IDs in the given order with --combine", () => {
    const { args, profile } = buildMailExportCall({ ...base, messageIds: ["c", "a", "b"] });
    assert.deepEqual(args, [
      "mail-export", "--id", "c", "--id", "a", "--id", "b",
      "--account", "Acct", "--mailbox", "INBOX", "--format", "pdf", "--combine",
    ]);
    assert.equal(profile, OPERATION_PROFILES.mailExportBatch);
    assert.ok(OPERATION_PROFILES.mailExportBatch.timeoutMs > OPERATION_PROFILES.mailExport.timeoutMs);
  });

  it("refuses missing, mixed, duplicate, too many, or eml batches", () => {
    assert.throws(() => buildMailExportCall(base), /exactly one of messageId or messageIds/);
    assert.throws(() => buildMailExportCall({ ...base, messageId: "a", messageIds: ["b"] }), /exactly one/);
    assert.throws(() => buildMailExportCall({ ...base, messageIds: ["a", "a"] }), /duplicates/);
    const tooMany = Array.from({ length: MAIL_EXPORT_MAX_IDS + 1 }, (_, i) => `id${i}`);
    assert.throws(() => buildMailExportCall({ ...base, messageIds: tooMany }), /at most 20/);
    assert.throws(() => buildMailExportCall({ ...base, messageIds: ["a", "b"], format: "eml" }), /only be combined as pdf/);
  });

  it("limits messageIds to 20 in the tool schema", () => {
    const tool = (createOrchardServer({ platform: "darwin" }) as any)._registeredTools.mail_export_message;
    const ids = (n: number) => Array.from({ length: n }, (_, i) => `id${i}`);
    assert.equal(tool.inputSchema.safeParse({ ...base, messageIds: ids(20) }).success, true);
    assert.equal(tool.inputSchema.safeParse({ ...base, messageIds: ids(21) }).success, false);
    assert.equal(tool.inputSchema.safeParse({ ...base, messageIds: [] }).success, false);
  });

  it("renders each message with the blocking renderer, merges, and reports missing IDs", () => {
    assert.match(source, /static func exportCombinedPDF/);
    assert.match(source, /MailPDFRenderer\.render\(html: exportHTML\(item\.message\), to: part\)/);
    assert.match(source, /"notFound": notFound/);
    assert.match(source, /None of the .* messages was found/);
    assert.match(source, /defer \{ try\? fm\.removeItem\(at: tempDir\) \}/);
    assert.match(source, /data\.write\(to: url, options: \.withoutOverwriting\)/);
    assert.match(command, /--combine works only with --format pdf/);
    assert.match(command, /At most 20 --id values/);
  });
});

describe("mail.create_mailbox AppleScript (#2)", () => {
  // Reason: live test 28.11.: "tell acct to make new mailbox" fails in
  // Mail.app with "AppleEvent handler failed (-10000)"; "at acct" works.
  it("creates the mailbox with 'make new mailbox ... at acct'", () => {
    const body = swiftFunctionBody("createMailbox");
    assert.match(body, /make new mailbox with properties \{name:.*\} at acct/);
    assert.doesNotMatch(body, /tell acct to make new mailbox/);
  });
});
