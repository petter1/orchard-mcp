import { describe, it, before, after } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { createOrchardServer } from "../src/server.js";

const repoRoot = fileURLToPath(new URL("../", import.meta.url));
const bridge = join(repoRoot, "swift/.build/release/apple-bridge");
const swiftSource = readFileSync(join(repoRoot, "swift/Sources/AppleBridge/Messages.swift"), "utf8");

function hasSwiftc(): boolean {
  try {
    execFileSync("swiftc", ["--version"], { stdio: "ignore" });
    return true;
  } catch {
    return false;
  }
}

describe("messages tools are read-only by construction", () => {
  it("opens chat.db read-only and never writes", () => {
    assert.match(swiftSource, /SQLITE_OPEN_READONLY/);
    assert.doesNotMatch(swiftSource, /SQLITE_OPEN_READWRITE|SQLITE_OPEN_CREATE/);
    assert.match(swiftSource, /PRAGMA query_only = ON/);
    assert.doesNotMatch(swiftSource, /\b(INSERT|UPDATE|DELETE|REPLACE|DROP|ALTER|ATTACH)\b/);
  });

  it("registers only reading tools", () => {
    const tools = Object.keys((createOrchardServer({ platform: "darwin" }) as any)._registeredTools)
      .filter((name) => name.startsWith("messages_"));
    assert.deepEqual(tools.sort(), ["messages_list_chats", "messages_read_chat", "messages_search"]);
  });

  it("validates limits and dates before the bridge runs", () => {
    const tools = (createOrchardServer({ platform: "darwin" }) as any)._registeredTools;
    assert.equal(tools.messages_read_chat.inputSchema.safeParse({ chatId: 1, limit: 201 }).success, false);
    assert.equal(tools.messages_read_chat.inputSchema.safeParse({ chatId: 1, before: "27.11.2026" }).success, false);
    assert.equal(tools.messages_read_chat.inputSchema.safeParse({ chatId: 1, before: "2026-11-27T18:00" }).success, true);
    assert.equal(tools.messages_search.inputSchema.safeParse({ query: "x" }).success, false);
  });
});

describe(
  "messages bridge against a synthetic chat.db",
  { skip: (!hasSwiftc() && "swiftc not available") || (!existsSync(bridge) && "apple-bridge not built") },
  () => {
    let dir = "";
    let db = "";
    const run = (...args: string[]) =>
      JSON.parse(
        execFileSync(bridge, args, {
          env: { ...process.env, APPLE_BRIDGE_MESSAGES_DB: db, TZ: "Europe/Zurich" },
          encoding: "utf8",
        })
      );

    before(() => {
      dir = mkdtempSync(join(tmpdir(), "orchard-messages-"));
      db = join(dir, "chat.db");
      const maker = join(dir, "make_fixture");
      execFileSync("swiftc", ["-o", maker, join(repoRoot, "tests/swift/messages/make_fixture.swift")], {
        stdio: "pipe",
      });
      execFileSync(maker, [db], { stdio: "pipe" });
    });

    after(() => rmSync(dir, { recursive: true, force: true }));

    it("lists chats newest first with unread counts", () => {
      const { data } = run("messages-chats");
      assert.deepEqual(data.chats.map((c: any) => [c.chatId, c.title, c.unread]), [
        [2, "Testgruppe", 2],
        [1, "+41790000001", 1],
      ]);
      assert.equal(data.chats[0].isGroup, true);
      const unread = run("messages-chats", "--unread-only").data.chats;
      assert.equal(unread.length, 2);
    });

    it("decodes attributedBody from NSArchiver and leaves out tapbacks", () => {
      const { data } = run("messages-read", "--chat", "1");
      assert.deepEqual(data.messages.map((m: any) => m.id), [1, 2, 3]);
      assert.equal(data.messages[1].text, "Ja, um 18 Uhr beim Bahnhof");
      assert.equal(data.messages[1].fromMe, true);
      assert.match(data.messages[2].text, /^Länger Text mit Emoji 🎉/);
      assert.equal(data.messages[0].date, "2026-11-20T13:00:00+01:00");
    });

    it("pages back with before and truncates long texts", () => {
      const page = run("messages-read", "--chat", "1", "--limit", "2", "--max-length", "50").data;
      assert.deepEqual(page.messages.map((m: any) => m.id), [2, 3]);
      assert.equal(page.hasMore, true);
      assert.equal(page.messages[1].truncated, true);
      const older = run("messages-read", "--chat", "1", "--before", page.nextBefore).data;
      assert.deepEqual(older.messages.map((m: any) => m.id), [1]);
    });

    it("lists attachments by name and type, never by path", () => {
      const { data } = run("messages-read", "--chat", "2");
      assert.deepEqual(data.messages[0].attachments, [{ name: "foto.jpg", mimeType: "image/jpeg" }]);
      assert.doesNotMatch(JSON.stringify(data), /Library\/Messages\/Attachments/);
    });

    it("searches case and accent insensitive across chats", () => {
      const { data } = run("messages-search", "--query", "zurich");
      assert.deepEqual(data.messages.map((m: any) => [m.id, m.chatId]), [[6, 2]]);
      assert.equal(run("messages-search", "--query", "bahnhof", "--chat", "2").data.count, 0);
    });

    it("leaves the database file untouched", () => {
      const hash = () => createHash("sha256").update(readFileSync(db)).digest("hex");
      const beforeHash = hash();
      run("messages-chats");
      run("messages-read", "--chat", "1");
      run("messages-search", "--query", "hoi");
      assert.equal(hash(), beforeHash);
    });
  }
);
