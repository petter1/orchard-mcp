import { describe, it, after } from "node:test";
import assert from "node:assert/strict";
import { fileURLToPath } from "node:url";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { InMemoryTransport } from "@modelcontextprotocol/sdk/inMemory.js";
import { createOrchardServer } from "../src/server.js";
import { IcloudBackend, explainCallError, icloudChildEnv, unwrapToolResult } from "../src/icloud/client.js";
import {
  decodeContactId,
  decodeEventId,
  decodeMessageId,
  encodeContactId,
  encodeEventId,
  encodeGroupId,
  decodeGroupId,
  encodeMessageId,
} from "../src/icloud/ids.js";
import { addDays, rangeBound, shiftTime } from "../src/icloud/time.js";
import { OPERATION_PROFILES } from "../src/safety.js";

type Handler = (args: Record<string, unknown>) => unknown;

/** Fake icloud-mcp: records every call and answers from per-tool handlers. */
function fakeBackend(handlers: Record<string, Handler>) {
  const calls: Array<{ tool: string; args: Record<string, unknown> }> = [];
  const call = async (tool: string, args: Record<string, unknown>) => {
    calls.push({ tool, args });
    const handler = handlers[tool];
    if (!handler) throw new Error(`unexpected icloud-mcp tool ${tool}`);
    return handler(args);
  };
  return { call, calls };
}

async function linuxClient(handlers: Record<string, Handler>) {
  const backend = fakeBackend(handlers);
  const server = createOrchardServer({ platform: "linux", icloudCaller: backend.call });
  const [clientTransport, serverTransport] = InMemoryTransport.createLinkedPair();
  await server.connect(serverTransport);
  const client = new Client({ name: "test", version: "0" });
  await client.connect(clientTransport);
  const tool = async (name: string, args: Record<string, unknown> = {}) => {
    const result = (await client.callTool({ name, arguments: args })) as {
      isError?: boolean;
      content: Array<{ text: string }>;
    };
    if (result.isError) throw new Error(result.content[0]?.text);
    return { data: JSON.parse(result.content[0].text), content: result.content };
  };
  return { client, tool, calls: backend.calls };
}

const CAL = "/123/calendars/home/";

describe("icloud ids", () => {
  it("round-trips event, contact, and message ids", () => {
    const event = { calendar: CAL, uid: "a#b/c" };
    assert.deepEqual(decodeEventId(encodeEventId(event)), event);
    const contact = { addressBook: "card/abc", uid: "u-1" };
    assert.deepEqual(decodeContactId(encodeContactId(contact)), contact);
    const message = { mailbox: "Archive/2026", uidValidity: 7, uid: 42 };
    assert.deepEqual(decodeMessageId(encodeMessageId(message)), message);
  });

  it("rejects foreign or damaged ids with a usable message", () => {
    assert.throws(() => decodeEventId("ABC-123"), /Invalid event id/);
    assert.throws(() => decodeMessageId(encodeEventId({ calendar: CAL, uid: "x" })), /Invalid message id/);
    assert.throws(() => decodeMessageId("icm1.!!!"), /Invalid message id/);
  });
});

describe("icloud time helpers", () => {
  it("reads a bare date as local midnight and shifts local stamps locally", () => {
    assert.equal(rangeBound("2026-11-18"), "2026-11-18T00:00:00");
    assert.equal(rangeBound("2026-11-18T09:00:00Z"), "2026-11-18T09:00:00Z");
    assert.equal(shiftTime("2026-11-18T09:30:00", 3_600_000), "2026-11-18T10:30:00");
    assert.equal(shiftTime("2026-11-18T09:30:00Z", 3_600_000), "2026-11-18T10:30:00.000Z");
    assert.equal(addDays("2026-12-31", 1), "2027-01-01");
  });
});

describe("linux tool surface", () => {
  it("registers only Calendar, Mail, Contacts, and system tools", async () => {
    const { client } = await linuxClient({});
    const names = (await client.listTools()).tools.map((t) => t.name).sort();
    assert.deepEqual(names, [
      "calendar_create_event",
      "calendar_delete_event",
      "calendar_list_calendars",
      "calendar_list_events",
      "calendar_search",
      "calendar_today",
      "calendar_update_event",
      "contacts_add_to_group",
      "contacts_create_group",
      "contacts_delete_group",
      "contacts_list_contacts",
      "contacts_list_group_members",
      "contacts_list_groups",
      "contacts_normalize_phones",
      "contacts_read_contact",
      "contacts_remove_from_group",
      "contacts_rename_group",
      "contacts_search",
      "mail_create_mailbox",
      "mail_flagged",
      "mail_list_accounts",
      "mail_list_messages",
      "mail_mark_read",
      "mail_move",
      "mail_read_message",
      "mail_search",
      "mail_set_flag",
      "mail_unread_summary",
      "system_doctor",
    ]);
  });
});

describe("linux calendar mapping", () => {
  const events = {
    events: [
      { uid: "e1", calendar: CAL, title: "Standup", start: "2026-11-18T09:00:00+01:00", end: "2026-11-18T09:15:00+01:00", recurrence: "FREQ=DAILY", recurrenceId: "2026-11-18T09:00:00+01:00", notes: "long" },
      { uid: "e2", calendar: CAL, title: "Trip", start: "2026-11-18", end: "2026-11-21", allDay: true },
    ],
  };

  it("lists events with Orchard ids, inclusive all-day ends, and local day bounds", async () => {
    const { tool, calls } = await linuxClient({ search_events: () => events });
    const { data } = await tool("calendar_list_events", { start: "2026-11-18", end: "2026-11-19" });
    assert.deepEqual(calls[0].args, { start: "2026-11-18T00:00:00", end: "2026-11-19T00:00:00", limit: 400 });
    assert.deepEqual(decodeEventId(data[0].id), { calendar: CAL, uid: "e1" });
    assert.equal(data[0].isRecurring, true);
    assert.equal(data[0].occurrenceStart, "2026-11-18T09:00:00+01:00");
    assert.equal(data[1].isAllDay, true);
    assert.equal(data[1].end, "2026-11-20");
  });

  it("keeps the 31-day range guard", async () => {
    const { tool } = await linuxClient({ search_events: () => events });
    await assert.rejects(tool("calendar_list_events", { start: "2026-01-01", end: "2026-03-01" }), /31 days/);
  });

  it("compact detail drops notes and asks icloud-mcp for compact output", async () => {
    const { tool, calls } = await linuxClient({ search_events: () => events });
    const { data } = await tool("calendar_search", { query: "Standup", start: "2026-11-18", end: "2026-11-19", detail: "compact" });
    assert.equal(calls[0].args.compact, true);
    assert.equal(calls[0].args.query, "Standup");
    assert.equal(data[0].notes, undefined);
  });

  it("creates all-day events with an exclusive iCloud end and timed events with a 1 h default", async () => {
    const { tool, calls } = await linuxClient({ create_event: (a) => ({ uid: "new-1", title: a.title }) });
    const allDay = await tool("calendar_create_event", { calendarId: CAL, title: "Off", start: "2026-12-24", end: "2026-12-26", allDay: true });
    assert.deepEqual(calls[0].args, { calendar: CAL, title: "Off", all_day: true, start: "2026-12-24", end: "2026-12-27" });
    assert.deepEqual(decodeEventId(allDay.data.id), { calendar: CAL, uid: "new-1" });
    await tool("calendar_create_event", { calendarId: CAL, title: "Call", start: "2026-12-01T10:00" });
    assert.equal(calls[1].args.end, "2026-12-01T11:00:00");
  });

  it("creates series with an RFC 5545 RRULE, like recurrence on macOS", async () => {
    const { tool, calls } = await linuxClient({ create_event: (a) => ({ uid: "s-1", title: a.title }) });
    await tool("calendar_create_event", {
      calendarId: CAL, title: "Standup", start: "2026-12-01T09:00", recurrence: { frequency: "daily", count: 3 },
    });
    assert.equal(calls[0].args.rrule, "FREQ=DAILY;COUNT=3");
    await tool("calendar_create_event", {
      calendarId: CAL, title: "Sync", start: "2026-12-01T09:00", recurrence: { frequency: "weekly", interval: 2, until: "2026-12-31" },
    });
    // Reason: until is the last day, inclusive -> 23:59:59 local, sent in UTC.
    const lastSecond = new Date(2026, 11, 31, 23, 59, 59).toISOString().replace(/\.\d{3}/, "").replace(/[-:]/g, "");
    assert.match(lastSecond, /^\d{8}T\d{6}Z$/);
    assert.equal(calls[1].args.rrule, `FREQ=WEEKLY;INTERVAL=2;UNTIL=${lastSecond}`);
    await tool("calendar_create_event", {
      calendarId: CAL, title: "Pay day", start: "2026-12-25", allDay: true, recurrence: { frequency: "monthly", until: "2027-06-25" },
    });
    assert.equal(calls[2].args.rrule, "FREQ=MONTHLY;UNTIL=20270625");
    await tool("calendar_create_event", { calendarId: CAL, title: "Once", start: "2026-12-01T09:00" });
    assert.equal(calls[3].args.rrule, undefined);
  });

  it("validates recurrence before calling icloud-mcp", async () => {
    const { tool, calls } = await linuxClient({ create_event: (a) => ({ uid: "s-1", title: a.title }) });
    const base = { calendarId: CAL, title: "x", start: "2026-12-01T09:00" };
    await assert.rejects(tool("calendar_create_event", { ...base, recurrence: { frequency: "daily", count: 3, until: "2026-12-31" } }), /count or until/);
    await assert.rejects(tool("calendar_create_event", { ...base, recurrence: { frequency: "daily", interval: 0 } }));
    await assert.rejects(tool("calendar_create_event", { ...base, recurrence: { frequency: "hourly" } }));
    await assert.rejects(tool("calendar_create_event", { ...base, recurrence: { frequency: "daily", until: "someday" } }), /Invalid recurrence.until/);
    assert.equal(calls.length, 0);
  });

  it("refuses an empty window and explains the exclusive end", async () => {
    const { tool, calls } = await linuxClient({ search_events: () => events });
    await assert.rejects(tool("calendar_list_events", { start: "2026-11-28", end: "2026-11-28" }), /end is exclusive/);
    await assert.rejects(tool("calendar_search", { query: "x", start: "2026-11-28", end: "2026-11-28" }), /end is exclusive/);
    assert.equal(calls.length, 0);
  });

  it("refuses an ambiguous change to a recurring event", async () => {
    const { tool, calls } = await linuxClient({
      get_event: () => ({ uid: "e1", start: "2026-11-18T09:00:00+01:00", end: "2026-11-18T09:15:00+01:00", recurrence: "FREQ=DAILY", etag: '"1"' }),
    });
    const eventId = encodeEventId({ calendar: CAL, uid: "e1" });
    await assert.rejects(tool("calendar_delete_event", { eventId }), /recurring event/);
    await assert.rejects(
      tool("calendar_update_event", { eventId, occurrenceStart: "2026-11-18T09:00:00+01:00", span: "futureEvents", title: "x" }),
      /not supported by iCloud/
    );
    assert.ok(calls.every((c) => c.tool === "get_event"));
  });

  it("moves an occurrence and keeps its duration", async () => {
    const { tool, calls } = await linuxClient({
      get_event: () => ({ uid: "e1", start: "2026-11-18T09:00:00+01:00", end: "2026-11-18T09:15:00+01:00", recurrence: "FREQ=DAILY", etag: '"1"' }),
      update_event: (a) => a,
    });
    const eventId = encodeEventId({ calendar: CAL, uid: "e1" });
    await tool("calendar_update_event", { eventId, occurrenceStart: "2026-11-19T09:00:00+01:00", start: "2026-11-19T10:00:00" });
    assert.deepEqual(calls[1].args, {
      calendar: CAL,
      uid: "e1",
      scope: "occurrence",
      recurrence_id: "2026-11-19T09:00:00+01:00",
      etag: '"1"',
      start: "2026-11-19T10:00:00",
      end: "2026-11-19T10:15:00",
    });
  });

  it("deletes a whole series only with span futureEvents", async () => {
    const { tool, calls } = await linuxClient({
      get_event: () => ({ uid: "e1", start: "2026-11-18", end: "2026-11-19", allDay: true, isRecurring: true }),
      delete_event: (a) => ({ deleted: true, ...a }),
    });
    await tool("calendar_delete_event", { eventId: encodeEventId({ calendar: CAL, uid: "e1" }), span: "futureEvents" });
    assert.deepEqual(calls[1].args, { calendar: CAL, uid: "e1", scope: "series" });
  });
});

describe("linux mail mapping", () => {
  const msg = (uid: number, flags: string[] = []) => ({
    mailbox: "INBOX",
    uid,
    uidValidity: 9,
    subject: `S${uid}`,
    from: [{ name: "Ann", address: "ann@example.invalid" }],
    flags,
    internalDate: "2026-11-20T08:00:00Z",
    modSeq: 100 + uid,
  });

  it("maps searchIn and pages with the UID cursor for offsets", async () => {
    const pages = [
      { messages: [msg(50), msg(49)], nextBeforeUid: 49, uidValidity: 9 },
      { messages: [msg(48), msg(47)], nextBeforeUid: 47, uidValidity: 9 },
    ];
    const { tool, calls } = await linuxClient({ search_messages: () => pages.shift() });
    const { data } = await tool("mail_search", { query: "Ann", searchIn: "sender", limit: 2, offset: 2 });
    assert.equal(calls[0].args.from, "Ann");
    assert.equal(calls[0].args.mailbox, "INBOX");
    assert.deepEqual(calls[1].args, { mailbox: "INBOX", from: "Ann", limit: 2, before_uid: 49, uid_validity: 9 });
    assert.deepEqual(data.messages.map((m: { subject: string }) => m.subject), ["S48", "S47"]);
    assert.equal(data.messages[0].sender, "Ann <ann@example.invalid>");
    assert.deepEqual(decodeMessageId(data.messages[0].id), { mailbox: "INBOX", uidValidity: 9, uid: 48 });
    assert.equal(data.hasMore, true);
  });

  it("refuses other accounts and all-mailbox searches", async () => {
    const { tool } = await linuxClient({});
    await assert.rejects(tool("mail_search", { query: "x", account: "Work" }), /only account is "iCloud"/);
    await assert.rejects(tool("mail_search", { query: "x", mailbox: "all" }), /not supported on Linux/);
  });

  it("moves a batch and returns the new ids", async () => {
    const { tool, calls } = await linuxClient({
      move_messages: () => ({ moved: [{ uid: 5, destinationUid: 900, destinationUidValidity: 3 }], complete: true }),
    });
    const id = encodeMessageId({ mailbox: "INBOX", uidValidity: 9, uid: 5 });
    const { data } = await tool("mail_move", { messageIds: [id], account: "iCloud", mailbox: "INBOX", targetMailbox: "Archive" });
    assert.deepEqual(calls[0].args, { mailbox: "INBOX", uid_validity: 9, uids: [5], destination: "Archive" });
    assert.deepEqual(decodeMessageId(data.moved[0].newId), { mailbox: "Archive", uidValidity: 3, uid: 900 });
  });

  it("refuses ids from another mailbox in one batch", async () => {
    const { tool } = await linuxClient({});
    const id = encodeMessageId({ mailbox: "Archive", uidValidity: 9, uid: 5 });
    await assert.rejects(
      tool("mail_move", { messageIds: [id], account: "iCloud", mailbox: "INBOX", targetMailbox: "Old" }),
      /not in "INBOX"/
    );
  });

  it("marks read with the MODSEQ it just read and skips messages already in that state", async () => {
    const state: Record<number, string[]> = { 1: [], 2: ["seen"] };
    const { tool, calls } = await linuxClient({
      get_message: (a) => msg(a.uid as number, state[a.uid as number]),
      set_message_flags: () => ({ ok: true }),
    });
    const ids = [1, 2].map((uid) => encodeMessageId({ mailbox: "INBOX", uidValidity: 9, uid }));
    const { data } = await tool("mail_mark_read", { messageIds: ids, account: "iCloud", mailbox: "INBOX", read: true });
    const writes = calls.filter((c) => c.tool === "set_message_flags");
    assert.equal(writes.length, 1);
    assert.deepEqual(writes[0].args, { mailbox: "INBOX", uid_validity: 9, uid: 1, operation: "add", flags: ["seen"], expected_modseq: 101 });
    assert.deepEqual(data.updated, ids);
  });

  it("converts list_messages dates to IMAP days", async () => {
    const { tool, calls } = await linuxClient({ search_messages: () => ({ messages: [] }) });
    await tool("mail_list_messages", { account: "iCloud", mailbox: "Archive", since: "2026-11-01", before: "2026-11-20T15:00:00" });
    assert.deepEqual(calls[0].args, { mailbox: "Archive", since: "2026-11-01", before: "2026-11-20", limit: 20 });
  });
});

describe("linux contacts mapping", () => {
  it("adds Orchard ids to search results and reads by id", async () => {
    const { tool, calls } = await linuxClient({
      search_contacts: () => ({ contacts: [{ addressBook: "card", uid: "c1", displayName: "Ann" }] }),
      get_contact: (a) => ({ addressBook: a.address_book, uid: a.uid, displayName: "Ann" }),
    });
    const { data } = await tool("contacts_search", { query: "Ann" });
    await tool("contacts_read_contact", { id: data[0].id });
    assert.deepEqual(calls[1].args, { address_book: "card", uid: "c1" });
  });

  it("lists contacts in the macOS summary shape and pages with nextOffset", async () => {
    const { tool, calls } = await linuxClient({
      list_contacts: () => ({
        total: 3,
        offset: 1,
        count: 1,
        hasMore: true,
        nextOffset: 2,
        contacts: [
          {
            addressBook: "book-test",
            uid: "u-1",
            etag: "e1",
            displayName: "Test Person",
            organization: "Example Org",
            emails: [{ type: "WORK", value: "test@example.invalid" }],
            phones: [
              { type: "CELL", value: "+41 00 000 00 01" },
              { value: "+41 00 000 00 02" },
              { type: "x-custom", value: "+41 00 000 00 03" },
            ],
          },
        ],
      }),
    });
    const { data, content } = await tool("contacts_list_contacts", { limit: 2, offset: 1 });
    assert.deepEqual(calls[0], { tool: "list_contacts", args: { limit: 2, offset: 1 } });
    assert.deepEqual(data, {
      contacts: [
        {
          id: encodeContactId({ addressBook: "book-test", uid: "u-1" }),
          name: "Test Person",
          organization: "Example Org",
          emails: ["test@example.invalid"],
          phones: ["+41 00 000 00 01", "+41 00 000 00 02", "+41 00 000 00 03"],
          phoneLabels: ["mobile", "", "x-custom"],
        },
      ],
      total: 3,
      limit: 2,
      offset: 1,
      hasMore: true,
      nextOffset: 2,
    });
    assert.equal(content.length, 1);
  });

  it("uses the macOS defaults and warns when the scan limit is reached", async () => {
    const { tool, calls } = await linuxClient({
      list_contacts: () => ({ total: 2000, offset: 0, count: 0, hasMore: false, scanLimitReached: true, contacts: [] }),
    });
    const { data, content } = await tool("contacts_list_contacts");
    assert.deepEqual(calls[0].args, { limit: 100, offset: 0 });
    assert.equal(data.scanLimitReached, true);
    assert.equal(data.limit, 100);
    assert.match(content[1].text, /scan stopped at 2000/);
  });

  it("rejects an offset beyond the Linux scan limit before calling icloud-mcp", async () => {
    const { tool, calls } = await linuxClient({});
    await assert.rejects(tool("contacts_list_contacts", { offset: 2001 }), /scan limit of 2000/);
    assert.equal(calls.length, 0);
  });
});

describe("linux contact groups and phones", () => {
  const BOOK = "book-test";
  const G = { addressBook: BOOK, uid: "g-1" };
  const gid = encodeGroupId(G);
  const cid = (uid: string, addressBook = BOOK) => encodeContactId({ addressBook, uid });
  const oneBook = () => ({ addressBooks: [{ identifier: BOOK, name: "Card" }] });

  it("uses the same input schemas as macOS", async () => {
    const schemas = async (platform: "darwin" | "linux") => {
      const server = createOrchardServer(platform === "linux" ? { platform, icloudCaller: async () => null } : { platform });
      const [a, b] = InMemoryTransport.createLinkedPair();
      await server.connect(b);
      const client = new Client({ name: "test", version: "0" });
      await client.connect(a);
      const tools = (await client.listTools()).tools;
      return new Map(tools.map((t) => [t.name, t.inputSchema]));
    };
    const mac = await schemas("darwin");
    const linux = await schemas("linux");
    for (const name of [
      "contacts_list_groups",
      "contacts_list_group_members",
      "contacts_create_group",
      "contacts_rename_group",
      "contacts_delete_group",
      "contacts_add_to_group",
      "contacts_remove_from_group",
      "contacts_normalize_phones",
    ]) {
      assert.deepEqual(linux.get(name), mac.get(name), name);
    }
  });

  it("round-trips group ids and keeps them apart from contact ids", () => {
    assert.deepEqual(decodeGroupId(gid), G);
    assert.throws(() => decodeGroupId(cid("g-1")), /Invalid group id/);
    assert.throws(() => decodeContactId(gid), /Invalid contact id/);
  });

  it("lists groups and members in the macOS shape", async () => {
    const { tool, calls } = await linuxClient({
      list_groups: () => ({ count: 1, groups: [{ ...G, etag: "e", name: "Leads", memberCount: 2 }], scanLimitReached: true }),
      list_group_members: () => ({
        group: { ...G, name: "Leads", memberCount: 2 },
        total: 2,
        offset: 0,
        count: 1,
        hasMore: true,
        nextOffset: 1,
        unresolvedMembers: 1,
        members: [{ addressBook: BOOK, uid: "c-1", displayName: "Test Person", phones: [{ type: "CELL", value: "+41 00 000 00 01" }] }],
      }),
    });
    const groups = await tool("contacts_list_groups");
    assert.deepEqual(groups.data, [{ id: gid, name: "Leads", memberCount: 2 }]);
    assert.match(groups.content[1].text, /scan stopped/);
    const { data } = await tool("contacts_list_group_members", { id: gid, limit: 1 });
    assert.deepEqual(calls[1].args, { address_book: BOOK, uid: "g-1", limit: 1, offset: 0 });
    assert.deepEqual(data, {
      contacts: [{ id: cid("c-1"), name: "Test Person", organization: "", emails: [], phones: ["+41 00 000 00 01"], phoneLabels: ["mobile"] }],
      total: 2,
      limit: 1,
      offset: 0,
      hasMore: true,
      group: { id: gid, name: "Leads" },
      nextOffset: 1,
      unresolvedMembers: 1,
    });
  });

  it("creates, renames, and deletes groups with Orchard ids", async () => {
    const { tool, calls } = await linuxClient({
      list_address_books: oneBook,
      create_group: (a) => ({ addressBook: a.address_book, uid: "g-1", etag: "e", name: a.name, memberCount: 0 }),
      rename_group: (a) => ({ addressBook: BOOK, uid: a.uid, name: a.name, previousName: "Leads" }),
      delete_group: () => ({ deleted: true, addressBook: BOOK, uid: "g-1", name: "Customers", formerMemberUids: ["c-1"] }),
    });
    assert.deepEqual((await tool("contacts_create_group", { name: "Leads" })).data, { id: gid, name: "Leads", memberCount: 0 });
    assert.deepEqual(calls[1], { tool: "create_group", args: { address_book: BOOK, name: "Leads" } });
    assert.deepEqual((await tool("contacts_rename_group", { id: gid, name: "Customers" })).data, {
      id: gid,
      name: "Customers",
      previousName: "Leads",
    });
    const deleted = await tool("contacts_delete_group", { id: gid, force: true });
    assert.deepEqual(calls[3].args, { address_book: BOOK, uid: "g-1", force: true });
    assert.deepEqual(deleted.data, { deleted: true, id: gid, name: "Customers", formerMemberIds: [cid("c-1")] });
  });

  it("refuses create_group when the address book is ambiguous", async () => {
    const { tool, calls } = await linuxClient({
      list_address_books: () => ({ addressBooks: [{ identifier: "a" }, { identifier: "b" }] }),
    });
    await assert.rejects(tool("contacts_create_group", { name: "Leads" }), /2 address books/);
    assert.equal(calls.length, 1);
  });

  it("adds and removes members by uid and maps the answer back to contact ids", async () => {
    const { tool, calls } = await linuxClient({
      add_to_group: () => ({ group: { ...G, name: "Leads" }, added: ["c-1"], alreadyMembers: ["c-2"], notFound: ["c-3"] }),
      remove_from_group: () => ({ group: { ...G, name: "Leads" }, removed: ["c-1"], notFound: [] }),
    });
    const ids = [cid("c-1"), cid("c-2"), cid("c-3"), cid("c-1")];
    const added = await tool("contacts_add_to_group", { id: gid, contactIds: ids });
    assert.deepEqual(calls[0].args, { address_book: BOOK, uid: "g-1", contact_uids: ["c-1", "c-2", "c-3"] });
    assert.deepEqual(added.data, {
      group: { id: gid, name: "Leads" },
      added: [cid("c-1")],
      alreadyMembers: [cid("c-2")],
      notFound: [cid("c-3")],
    });
    const removed = await tool("contacts_remove_from_group", { id: gid, contactIds: [cid("c-1")] });
    assert.deepEqual(removed.data, { group: { id: gid, name: "Leads" }, removed: [cid("c-1")], notMembers: [], notFound: [] });
  });

  it("refuses contacts from another address book before calling icloud-mcp", async () => {
    const { tool, calls } = await linuxClient({});
    await assert.rejects(tool("contacts_add_to_group", { id: gid, contactIds: [cid("c-1", "other")] }), /same iCloud address book/);
    assert.equal(calls.length, 0);
  });

  it("previews normalize_phones in the macOS shape", async () => {
    const { tool, calls } = await linuxClient({
      list_address_books: oneBook,
      normalize_phones: () => ({
        applied: false,
        countryCode: "+41",
        contactsScanned: 3,
        contactsChanged: 1,
        planned: [{ addressBook: BOOK, uid: "c-1", name: "Test Person", changes: [{ from: "000 000 00 01", to: "+41 00 000 00 01" }] }],
        truncated: false,
      }),
    });
    const { data } = await tool("contacts_normalize_phones", {});
    assert.deepEqual(calls[1], { tool: "normalize_phones", args: { address_book: BOOK } });
    assert.deepEqual(data, {
      applied: false,
      countryCode: "+41",
      contactsScanned: 3,
      contactsChanged: 1,
      planned: [{ contactId: cid("c-1"), name: "Test Person", changes: [{ from: "000 000 00 01", to: "+41 00 000 00 01" }] }],
      truncated: false,
    });
  });

  it("scopes normalize_phones to a group or to contacts (contacts win)", async () => {
    const { tool, calls } = await linuxClient({
      normalize_phones: () => ({ applied: false, countryCode: "+49", contactsScanned: 0, contactsChanged: 0, planned: [], truncated: false }),
    });
    await tool("contacts_normalize_phones", { groupId: gid, countryCode: "+49" });
    assert.deepEqual(calls[0].args, { address_book: BOOK, group_uid: "g-1", country_code: "+49" });
    await tool("contacts_normalize_phones", { groupId: gid, contactIds: [cid("c-1")] });
    assert.deepEqual(calls[1].args, { address_book: BOOK, contact_uids: ["c-1"] });
  });

  it("passes rate_limited saves on as failed with the ids to retry, without waiting", async () => {
    const { tool, calls } = await linuxClient({
      normalize_phones: () => ({
        applied: true,
        countryCode: "+41",
        contactsScanned: 5,
        contactsChanged: 5,
        planned: ["c-1", "c-2", "c-3", "c-4", "c-5"].map((uid) => ({ addressBook: BOOK, uid, name: "", changes: [] })),
        truncated: false,
        saved: 3,
        savedUids: ["c-1", "c-2", "c-3"],
        failed: [
          { uid: "c-4", code: "rate_limited", error: "Contacts write rate limit exceeded" },
          { uid: "c-5", code: "concurrent_modification", error: "changed meanwhile" },
        ],
      }),
    });
    const ids = ["c-1", "c-2", "c-3", "c-4", "c-5"].map((u) => cid(u));
    const { data } = await tool("contacts_normalize_phones", { contactIds: ids, apply: true });
    assert.equal(calls.length, 1);
    assert.deepEqual(calls[0].args, { address_book: BOOK, contact_uids: ["c-1", "c-2", "c-3", "c-4", "c-5"], apply: true });
    assert.equal(data.saved, 3);
    assert.deepEqual(data.savedIds, ids.slice(0, 3));
    assert.deepEqual(data.failed, [
      { contactId: ids[3], error: "Contacts write rate limit exceeded", code: "rate_limited" },
      { contactId: ids[4], error: "changed meanwhile", code: "concurrent_modification" },
    ]);
    assert.deepEqual(data.retryContactIds, [ids[3]]);
    assert.match(data.hint, /1 contacts were not saved \(rate_limited\).*call again.*contactIds/i);
  });

  it("explains a missing write tool (read-only icloud-mcp)", async () => {
    const { tool } = await linuxClient({
      rename_group: () => {
        throw explainCallError("rename_group", new Error("MCP error -32602: Tool rename_group not found"));
      },
    });
    await assert.rejects(tool("contacts_rename_group", { id: gid, name: "X" }), /does not offer rename_group.*contacts\.write/);
  });
});

describe("icloud backend client", () => {
  const fixture = fileURLToPath(new URL("./fixtures/fake-icloud-mcp.mjs", import.meta.url));
  const env = icloudChildEnv({ ICLOUD_TEST_VALUE: "forwarded", ORCHARD_SECRET_PROBE: "must-not-leak", ICLOUD_MCP_DEFAULT_TZ: "Europe/Zurich" });
  const backend = new IcloudBackend(process.execPath, [fixture], env);
  after(() => backend.close());

  it("starts the child lazily and returns structured content", async () => {
    const data = await backend.call("list_calendars", {}, OPERATION_PROFILES.icloudCalendarRead);
    assert.deepEqual(data, { calendars: [{ path: "/1/calendars/home/", name: "Home" }], count: 1 });
  });

  it("forwards only ICLOUD_* variables", async () => {
    const data = await backend.call("env_probe", {}, OPERATION_PROFILES.icloudCalendarRead);
    assert.deepEqual(data, { icloudValue: "forwarded", tz: "Europe/Zurich", leaked: null });
  });

  it("turns tool errors into exceptions", async () => {
    await assert.rejects(
      backend.call("always_fails", {}, OPERATION_PROFILES.icloudCalendarRead),
      /icloud-mcp always_fails failed: permission_denied/
    );
  });

  it("explains a tool the permissions hide and keeps the connection", async () => {
    await assert.rejects(
      backend.call("create_event", {}, OPERATION_PROFILES.icloudCalendarWrite),
      /does not offer create_event.*ICLOUD_MCP_PERMISSIONS/
    );
    const data = await backend.call("list_calendars", {}, OPERATION_PROFILES.icloudCalendarRead);
    assert.equal((data as { count: number }).count, 1);
  });

  it("explains a missing ICLOUD_MCP_BIN", async () => {
    const missing = new IcloudBackend(undefined);
    await assert.rejects(missing.call("list_calendars", {}, OPERATION_PROFILES.icloudCalendarRead), /ICLOUD_MCP_BIN is not set/);
  });

  it("falls back to text when there is no structured content", () => {
    assert.deepEqual(unwrapToolResult("t", { content: [{ type: "text", text: '{"a":1}' }] }), { a: 1 });
  });
});
