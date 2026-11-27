import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { z } from "zod";
import { OPERATION_PROFILES, safeBridgeData } from "../safety.js";

export function registerContactsTools(server: McpServer): void {
  server.tool(
    "contacts.list_groups",
    "List all contact groups with member counts. Requires Contacts access.",
    {},
    async () => {
      const data = await safeBridgeData(
        ["contacts-groups"],
        OPERATION_PROFILES.contactsRead
      );
      return {
        content: [{ type: "text", text: JSON.stringify(data, null, 2) }],
      };
    }
  );

  server.tool(
    "contacts.search",
    "Search contacts by name, email, or phone number. Phone queries (starting with + or a digit) match full numbers via the Contacts framework predicate and partial numbers via a digits-only substring scan — spaces, dashes, and parentheses are ignored in the comparison. Email queries should contain @. Returns summaries; use contacts.read_contact for full details.",
    {
      query: z.string().describe("Name, email, or phone query"),
      limit: z
        .number()
        .int()
        .min(1)
        .max(200)
        .optional()
        .describe("Max results (default: 20, max: 200)"),
    },
    async ({ query, limit }) => {
      const args = ["contacts-search", "--query", query];
      if (limit) args.push("--limit", String(limit));
      const data = await safeBridgeData(args, OPERATION_PROFILES.contactsRead);
      return {
        content: [{ type: "text", text: JSON.stringify(data, null, 2) }],
      };
    }
  );

  server.tool(
    "contacts.read_contact",
    "Read full details for a contact by ID (from contacts.search). Includes emails, phones, postal addresses, URLs, birthday, job info, and the groups it belongs to. Note: the 'notes' field on contacts requires a restricted Apple entitlement and is not returned.",
    {
      id: z.string().describe("Contact identifier"),
    },
    async ({ id }) => {
      const data = await safeBridgeData(
        ["contacts-read", "--id", id],
        OPERATION_PROFILES.contactsRead
      );
      return {
        content: [{ type: "text", text: JSON.stringify(data, null, 2) }],
      };
    }
  );

  const labeled = z.object({
    value: z.string().min(1),
    label: z
      .string()
      .optional()
      .describe("mobile, iPhone, main, home, work, other, … or a custom label"),
  });
  const fields = {
    givenName: z.string().optional(),
    middleName: z.string().optional(),
    familyName: z.string().optional(),
    nickname: z.string().optional(),
    organization: z.string().optional().describe("Company"),
    department: z.string().optional(),
    jobTitle: z.string().optional(),
    birthday: z
      .string()
      .regex(/^(\d{4}|-)-\d{2}-\d{2}$|^$/)
      .optional()
      .describe("YYYY-MM-DD, --MM-DD without year, or empty string to clear"),
    addPhones: z.array(labeled).max(20).optional(),
    addEmails: z.array(labeled).max(20).optional(),
    addUrls: z.array(labeled).max(20).optional(),
  };
  const text = (data: unknown) => ({
    content: [{ type: "text" as const, text: JSON.stringify(data, null, 2) }],
  });
  const changesArg = (changes: Record<string, unknown>) =>
    JSON.stringify(Object.fromEntries(Object.entries(changes).filter(([, v]) => v !== undefined)));

  server.tool(
    "contacts.create_contact",
    "Create a contact in the default Contacts account (usually iCloud). Needs a given name, family name, or organization. Optionally adds it to groups.",
    {
      ...fields,
      groupIds: z.array(z.string().min(1)).max(20).optional().describe("Group IDs from contacts.list_groups"),
    },
    async ({ groupIds, ...changes }) => {
      const args = ["contacts-create", "--changes", changesArg(changes)];
      for (const g of groupIds ?? []) args.push("--group", g);
      return text(await safeBridgeData(args, OPERATION_PROFILES.contactsWrite));
    }
  );

  server.tool(
    "contacts.update_contact",
    "Change fields of a contact. Only given fields change; an empty string clears a text field. Phones, emails and URLs are added or removed one by one (phones match regardless of format, e.g. 079 … and +41 79 …), never replaced wholesale. Returns the contact and the previous values of every changed field, so a change can be undone by hand. Notes cannot be edited (restricted Apple entitlement). A contact with a note is saved through the Contacts app instead (a few seconds, viaContactsApp: true) and read back to check every field.",
    {
      id: z.string().min(1).describe("Contact ID (from contacts.search)"),
      ...fields,
      removePhones: z.array(z.string().min(1)).max(20).optional().describe("Phone numbers to remove"),
      removeEmails: z.array(z.string().min(1)).max(20).optional().describe("Email addresses to remove"),
      removeUrls: z.array(z.string().min(1)).max(20).optional().describe("URLs to remove"),
    },
    async ({ id, ...changes }) => {
      const json = changesArg(changes);
      if (json === "{}") throw new Error("contacts.update_contact needs at least one field to change.");
      return text(
        await safeBridgeData(["contacts-update", "--id", id, "--changes", json], OPERATION_PROFILES.contactsWrite)
      );
    }
  );

  server.tool(
    "contacts.normalize_phones",
    "Rewrite national phone numbers in international form: 079 123 45 67 → +41 79 123 45 67, 0049 176 … → +49 176 …, +41 (0)79 … → +41 79 …. Numbers are grouped by the national plan where it is clear (CH, LI, DE mobile and big cities, AT mobile and Vienna, FR, IT mobile, NL and UK mobile, US/CA), otherwise + and the digits as one block. International numbers stored as one block without spaces (+4917600000000) get grouped the same way; numbers with their own spacing stay as they are. Numbers without a leading 0 or + stay as they are. A national number of a foreign contact would get the wrong code, so check the preview. Without apply: true it only returns the planned changes; show them to the user and apply only after a yes. Limit to a group or to contact IDs, or leave both out for all contacts (up to 500 changed contacts per call). With apply it returns saved and failed: [{contactId, error, code}]; contacts that fail do not stop the others. Contacts with a note are saved through the Contacts app (about 7 s each, listed in viaContactsApp; an empty phone label becomes Phone there); after about 40 s the rest come back as failed with code timeBudget, so call again with those IDs.",
    {
      countryCode: z.string().regex(/^\+?\d{1,3}$/).optional().describe("Country code for numbers starting with a single 0 (default 41)"),
      groupId: z.string().min(1).optional().describe("Only contacts in this group"),
      contactIds: z.array(z.string().min(1)).max(100).optional().describe("Only these contacts"),
      apply: z.boolean().optional().describe("Save the changes (default false: preview only)"),
    },
    async ({ countryCode, groupId, contactIds, apply }) => {
      const args = ["contacts-normalize-phones"];
      if (countryCode) args.push("--country-code", countryCode.replace("+", ""));
      if (groupId) args.push("--group", groupId);
      for (const c of contactIds ?? []) args.push("--contact", c);
      if (apply) args.push("--apply");
      return text(await safeBridgeData(args, OPERATION_PROFILES.contactsWrite));
    }
  );

  server.tool(
    "contacts.set_phone_labels",
    "Set the labels of existing phone numbers (mobile, home, work, main, iphone, other, or a custom label) without changing the numbers or their order. Numbers match by digits, so 079 … and +41 79 … are the same. A contact whose number is missing or matches more than once is skipped as a whole (failed with code numberNotFound or numberAmbiguous). Without apply: true it only returns the planned changes with previous and new label; show them to the user and apply only after a yes. With apply it returns saved and failed; contacts with a note are saved through the Contacts app (about 7 s each, listed in viaContactsApp), and after about 40 s the rest come back as failed with code timeBudget, so call again with those.",
    {
      contacts: z
        .array(
          z.object({
            contactId: z.string().min(1).describe("Contact ID"),
            phones: z
              .array(z.object({ value: z.string().min(3).describe("Phone number as stored or in any format"), label: z.string().min(1).max(100).describe("New label") }))
              .min(1)
              .max(20),
          })
        )
        .min(1)
        .max(500)
        .describe("Contacts with the numbers to relabel (up to 500)"),
      apply: z.boolean().optional().describe("Save the changes (default false: preview only)"),
    },
    async ({ contacts, apply }) => {
      const args = ["contacts-set-phone-labels", "--changes", JSON.stringify(contacts)];
      if (apply) args.push("--apply");
      return text(await safeBridgeData(args, OPERATION_PROFILES.contactsWrite));
    }
  );

  server.tool(
    "contacts.list_contacts",
    "List all contacts, sorted by name, with paging (summaries: name, organization, emails, phones). For a full pass page through with offset until hasMore is false; use contacts.read_contact for details.",
    {
      limit: z.number().int().min(1).max(500).optional().describe("Max contacts (default 100, max 500)"),
      offset: z.number().int().min(0).optional().describe("Contacts to skip (default 0)"),
    },
    async ({ limit, offset }) => {
      const args = ["contacts-list"];
      if (limit) args.push("--limit", String(limit));
      if (offset) args.push("--offset", String(offset));
      return text(await safeBridgeData(args, OPERATION_PROFILES.contactsRead));
    }
  );

  server.tool(
    "contacts.list_group_members",
    "List the contacts in a group, sorted by name, with paging.",
    {
      id: z.string().min(1).describe("Group ID (from contacts.list_groups)"),
      limit: z.number().int().min(1).max(200).optional().describe("Max contacts (default 50)"),
      offset: z.number().int().min(0).optional().describe("Contacts to skip (default 0)"),
    },
    async ({ id, limit, offset }) => {
      const args = ["contacts-group-members", "--id", id];
      if (limit) args.push("--limit", String(limit));
      if (offset) args.push("--offset", String(offset));
      return text(await safeBridgeData(args, OPERATION_PROFILES.contactsRead));
    }
  );

  server.tool(
    "contacts.create_group",
    "Create a contact group, e.g. as a category or pipeline stage (Customers, Leads, Suppliers). Group names must be unique.",
    { name: z.string().min(1).max(200).describe("Group name") },
    async ({ name }) =>
      text(await safeBridgeData(["contacts-group-create", "--name", name], OPERATION_PROFILES.contactsWrite))
  );

  server.tool(
    "contacts.rename_group",
    "Rename a contact group. Returns the previous name.",
    {
      id: z.string().min(1).describe("Group ID (from contacts.list_groups)"),
      name: z.string().min(1).max(200).describe("New name"),
    },
    async ({ id, name }) =>
      text(await safeBridgeData(["contacts-group-rename", "--id", id, "--name", name], OPERATION_PROFILES.contactsWrite))
  );

  server.tool(
    "contacts.delete_group",
    "Delete a contact group. The contacts themselves stay. Fails if the group has members unless force is true; ask the user before forcing. Returns the former member IDs.",
    {
      id: z.string().min(1).describe("Group ID (from contacts.list_groups)"),
      force: z.boolean().optional().describe("Delete even if the group has members (default false)"),
    },
    async ({ id, force }) => {
      const args = ["contacts-group-delete", "--id", id];
      if (force) args.push("--force");
      return text(await safeBridgeData(args, OPERATION_PROFILES.contactsWrite));
    }
  );

  for (const [tool, command, verb] of [
    ["contacts.add_to_group", "contacts-group-add", "Add 1–100 contacts to a group. Contacts already in it are reported as alreadyMembers. Contacts and group must be in the same account."],
    ["contacts.remove_from_group", "contacts-group-remove", "Remove 1–100 contacts from a group. The contacts themselves stay."],
  ] as const) {
    server.tool(
      tool,
      verb,
      {
        id: z.string().min(1).describe("Group ID (from contacts.list_groups)"),
        contactIds: z.array(z.string().min(1)).min(1).max(100).describe("Contact IDs (from contacts.search)"),
      },
      async ({ id, contactIds }) => {
        const args = [command, "--id", id];
        for (const c of contactIds) args.push("--contact", c);
        return text(await safeBridgeData(args, OPERATION_PROFILES.contactsWrite));
      }
    );
  }
}
