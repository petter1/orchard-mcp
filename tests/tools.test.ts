import { describe, it, before } from "node:test";
import assert from "node:assert/strict";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { createOrchardServer } from "../src/server.js";

const FRONTEND_TOOL_NAME_PATTERN = /^[a-zA-Z0-9_-]{1,64}$/;

const EXPECTED_TOOLS = [
  // Calendar (7)
  "calendar_list_calendars",
  "calendar_list_events",
  "calendar_today",
  "calendar_search",
  "calendar_create_event",
  "calendar_update_event",
  "calendar_delete_event",
  // Mail (13)
  "mail_list_accounts",
  "mail_unread_summary",
  "mail_search",
  "mail_list_messages",
  "mail_read_message",
  "mail_create_draft",
  "mail_flagged",
  "mail_save_attachment",
  "mail_move",
  "mail_create_mailbox",
  "mail_set_flag",
  "mail_mark_read",
  "mail_export_message",
  // Reminders (9)
  "reminders_list_lists",
  "reminders_list_reminders",
  "reminders_today",
  "reminders_create_list",
  "reminders_create_reminder",
  "reminders_update_reminder",
  "reminders_complete_reminder",
  "reminders_delete_reminder",
  "reminders_delete_list",
  // Files (8)
  "files_list",
  "files_info",
  "files_search",
  "files_read",
  "files_move",
  "files_copy",
  "files_create_folder",
  "files_trash",
  // System (1)
  "system_doctor",
  // Numbers (10)
  "numbers_search",
  "numbers_read",
  "numbers_write",
  "numbers_create",
  "numbers_list_sheets",
  "numbers_add_sheet",
  "numbers_remove_sheet",
  "numbers_get_formulas",
  "numbers_export",
  "numbers_info",
  // Pages (9)
  "pages_search",
  "pages_read",
  "pages_write",
  "pages_create",
  "pages_find_replace",
  "pages_insert_table",
  "pages_list_sections",
  "pages_export",
  "pages_info",
  // Keynote (11)
  "keynote_search",
  "keynote_read",
  "keynote_create",
  "keynote_add_slide",
  "keynote_edit_slide",
  "keynote_remove_slide",
  "keynote_reorder_slides",
  "keynote_list_slides",
  "keynote_list_themes",
  "keynote_export",
  "keynote_info",
  // Notes (4)
  "notes_list_folders",
  "notes_list_notes",
  "notes_search",
  "notes_read_note",
  // Contacts (3)
  "contacts_list_groups",
  "contacts_search",
  "contacts_read_contact",
  "contacts_create_contact",
  "contacts_update_contact",
  "contacts_normalize_phones",
  "contacts_list_contacts",
  "contacts_set_phone_labels",
  "contacts_list_group_members",
  "contacts_create_group",
  "contacts_rename_group",
  "contacts_delete_group",
  "contacts_add_to_group",
  "contacts_remove_from_group",
  // Messages (3, read-only)
  "messages_list_chats",
  "messages_read_chat",
  "messages_search",
];

describe("tool registration", () => {
  let server: McpServer;

  before(() => {
    server = createOrchardServer({ platform: "darwin" });
  });

  it("registers exactly 89 tools", () => {
    const tools = (server as any)._registeredTools as Record<string, unknown>;
    const names = Object.keys(tools);
    assert.equal(names.length, 89, `Expected 89 tools, got ${names.length}: ${names.join(", ")}`);
  });

  it("uses Claude Desktop Chat-compatible tool names", () => {
    const tools = (server as any)._registeredTools as Record<string, unknown>;
    for (const name of Object.keys(tools)) {
      assert.match(name, FRONTEND_TOOL_NAME_PATTERN);
    }
  });

  for (const name of EXPECTED_TOOLS) {
    it(`registers "${name}"`, () => {
      const tools = (server as any)._registeredTools as Record<string, unknown>;
      assert.ok(name in tools, `Tool "${name}" not registered`);
    });
  }
});
