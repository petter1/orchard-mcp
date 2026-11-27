import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { z } from "zod";
import {
  appendMailLocatorArgs,
  MAIL_BATCH_MAX_IDS,
  MAIL_DRAFT_MAX_ATTACHMENTS,
  normalizeMailboxPath,
  requireMailLocator,
} from "../mailSafety.js";
import { OPERATION_PROFILES, safeBridgeData } from "../safety.js";

export const MAIL_EXPORT_MAX_IDS = 20;

/** Validate mail.export_message input and build the bridge call. */
export function buildMailExportCall(input: {
  messageId?: string;
  messageIds?: string[];
  account: string;
  mailbox: string;
  format?: "pdf" | "eml";
  path?: string;
}) {
  const { messageId, messageIds, account, mailbox, path } = input;
  const format = input.format ?? "pdf";
  if ((messageId === undefined) === (messageIds === undefined)) {
    throw new Error("mail.export_message needs exactly one of messageId or messageIds.");
  }
  const ids = messageIds ?? [messageId as string];
  if (ids.length > MAIL_EXPORT_MAX_IDS) {
    throw new Error(`mail.export_message accepts at most ${MAIL_EXPORT_MAX_IDS} message IDs.`);
  }
  if (new Set(ids).size !== ids.length) {
    throw new Error("mail.export_message: messageIds contains duplicates.");
  }
  const multi = messageIds !== undefined;
  if (multi && format !== "pdf") {
    throw new Error("mail.export_message: several messages can only be combined as pdf.");
  }
  const args = ["mail-export"];
  for (const id of ids) args.push("--id", id);
  args.push("--account", account, "--mailbox", mailbox, "--format", format);
  if (multi) args.push("--combine");
  if (path) args.push("--path", path);
  return {
    args,
    profile: multi ? OPERATION_PROFILES.mailExportBatch : OPERATION_PROFILES.mailExport,
  };
}

const batchLocatorSchema = {
  messageIds: z
    .array(z.string().min(1))
    .min(1)
    .max(MAIL_BATCH_MAX_IDS)
    .describe(`Message IDs (from mail.search etc.), 1 to ${MAIL_BATCH_MAX_IDS}`),
  account: z
    .string()
    .min(1)
    .describe("Mail account name from the search/list result"),
  mailbox: z
    .string()
    .min(1)
    .describe("Mailbox name/path from the search/list result"),
};

async function setMailStatus(
  messageIds: string[],
  account: string,
  mailbox: string,
  status: { read?: boolean; flagged?: boolean }
) {
  const args = ["mail-set-status"];
  for (const id of new Set(messageIds)) {
    args.push("--id", id);
  }
  args.push("--account", account, "--mailbox", mailbox);
  if (status.read !== undefined) args.push("--read", String(status.read));
  if (status.flagged !== undefined) args.push("--flagged", String(status.flagged));
  const data = await safeBridgeData(args, OPERATION_PROFILES.mailStatus);
  return {
    content: [{ type: "text" as const, text: JSON.stringify(data, null, 2) }],
  };
}

export const MAIL_SEARCH_TIMEOUT_HINT =
  "Narrow the search: pass account and mailbox from mail.list_accounts, use searchIn 'subject', " +
  "or list the mailbox with mail.list_messages and a since/before date window.";

/** Add a way forward to timeouts of mail.search; other errors pass unchanged. */
export async function withMailSearchTimeoutHint<T>(run: () => Promise<T>): Promise<T> {
  try {
    return await run();
  } catch (err) {
    if (err instanceof Error && /timed out|safety budget/.test(err.message)) {
      throw new Error(`${err.message}. ${MAIL_SEARCH_TIMEOUT_HINT}`, { cause: err });
    }
    throw err;
  }
}

export function registerMailTools(server: McpServer): void {
  server.tool(
    "mail.list_accounts",
    "List all Apple Mail accounts with a bounded sample of mailbox names. Per-mailbox unread counts are intentionally omitted so account listing does not recursively scan Mail.app; use mail.unread_summary for unread counts. Requires Mail.app to be running.",
    {},
    async () => {
      const data = await safeBridgeData(
        ["mail-accounts"],
        OPERATION_PROFILES.mailMetadata
      );
      return {
        content: [{ type: "text", text: JSON.stringify(data, null, 2) }],
      };
    }
  );

  server.tool(
    "mail.unread_summary",
    "Get unread email summary across all accounts: unread count per account and recent unread message subjects/senders. Requires Mail.app to be running.",
    {
      limit: z
        .number()
        .int()
        .min(1)
        .max(200)
        .optional()
        .describe(
          "Max unread messages to return per account (default: 10, max: 200)"
        ),
    },
    async ({ limit }) => {
      const args = ["mail-unread"];
      if (limit) {
        args.push("--limit", String(limit));
      }
      const data = await safeBridgeData(args, OPERATION_PROFILES.mailScan);
      return {
        content: [{ type: "text", text: JSON.stringify(data, null, 2) }],
      };
    }
  );

  server.tool(
    "mail.search",
    "Search email messages by subject, sender, body, or all fields (default: all). Returns headers only (no body). " +
      "SCOPE RULE: body or all-fields search across mailbox='all' AND no specific account is REFUSED — it can lock " +
      "Mail.app for minutes. Narrow the scope: pick a specific account, a specific mailbox, or set searchIn to " +
      "'subject' or 'sender' before using mailbox='all'. " +
      "A mailbox='all' search stops starting new mailboxes after about 15 s and then returns partial: true, " +
      "the matches found so far, and unsearchedMailboxes (account + mailbox) to search one by one.",
    {
      query: z
        .string()
        .describe("Search term to match against message fields (controlled by searchIn)"),
      account: z
        .string()
        .optional()
        .describe("Optional account name to filter by"),
      mailbox: z
        .string()
        .optional()
        .describe("Mailbox to search in (default: inbox). Use 'all' to search all mailboxes (requires a specific account when searchIn includes body)."),
      searchIn: z
        .enum(["subject", "sender", "body", "all"])
        .optional()
        .describe("Fields to search: subject, sender, body, or all (default: all). Use 'subject' or 'sender' when searching across mailbox='all' without an account filter."),
      limit: z
        .number()
        .int()
        .min(1)
        .max(200)
        .optional()
        .describe("Max results to return (default: 20, max: 200)"),
      offset: z
        .number()
        .int()
        .min(0)
        .optional()
        .describe(
          "Number of results to skip (default: 0). Use with limit for pagination. When provided, response includes total count and hasMore flag."
        ),
    },
    async ({ query, account, mailbox, searchIn, limit, offset }) => {
      const args = ["mail-search", "--query", query];
      if (account) {
        args.push("--account", account);
      }
      if (mailbox) {
        args.push("--mailbox", mailbox);
      }
      if (searchIn) {
        args.push("--search-in", searchIn);
      }
      if (limit) {
        args.push("--limit", String(limit));
      }
      if (offset !== undefined) {
        args.push("--offset", String(offset));
      }
      const data = await withMailSearchTimeoutHint(() =>
        safeBridgeData(args, OPERATION_PROFILES.mailScan)
      );
      return {
        content: [{ type: "text", text: JSON.stringify(data, null, 2) }],
      };
    }
  );

  server.tool(
    "mail.list_messages",
    "List all messages of one mailbox, newest first, with paging and an optional received-date window. Returns headers only (no body) plus total and hasMore. Use it to walk a whole mailbox; use mail.search to filter by text. Dates without an offset are local time (e.g. since 2026-11-01). Requires Mail.app to be running.",
    {
      account: z
        .string()
        .min(1)
        .describe("Mail account name (from mail.list_accounts)"),
      mailbox: z
        .string()
        .min(1)
        .describe('Mailbox name/path, e.g. "INBOX" or "Archive"'),
      since: z
        .string()
        .optional()
        .describe("Only messages received at or after this ISO 8601 date/time"),
      before: z
        .string()
        .optional()
        .describe("Only messages received before this ISO 8601 date/time"),
      limit: z
        .number()
        .int()
        .min(1)
        .max(200)
        .optional()
        .describe("Max results to return (default: 50, max: 200)"),
      offset: z
        .number()
        .int()
        .min(0)
        .optional()
        .describe("Number of results to skip (default: 0)"),
    },
    async ({ account, mailbox, since, before, limit, offset }) => {
      const args = ["mail-list", "--account", account, "--mailbox", mailbox];
      if (since) args.push("--since", since);
      if (before) args.push("--before", before);
      if (limit) args.push("--limit", String(limit));
      if (offset !== undefined) args.push("--offset", String(offset));
      const data = await safeBridgeData(args, OPERATION_PROFILES.mailScan);
      return {
        content: [{ type: "text", text: JSON.stringify(data, null, 2) }],
      };
    }
  );

  server.tool(
    "mail.read_message",
    "Get the full content of an email message by its message ID (from mail.search or mail.unread_summary). Pass account and mailbox from the search result when available so Mail.app can open the message without scanning every mailbox. Returns subject, sender, date, body, to, cc, and attachments (name, MIME type, index for use with mail.save_attachment).",
    {
      messageId: z
        .string()
        .describe("Message ID (from mail.search or mail.unread_summary results)"),
      account: z
        .string()
        .optional()
        .describe("Mail account name from the message search/list result"),
      mailbox: z
        .string()
        .optional()
        .describe("Mailbox name/path from the message search/list result"),
      maxBodyLength: z
        .number()
        .int()
        .min(0)
        .max(1_000_000)
        .optional()
        .describe("Max body characters to return (default: 4000, max: 1_000_000). Use 0 for unlimited."),
    },
    async ({ messageId, account, mailbox, maxBodyLength }) => {
      const args = ["mail-message", "--id", messageId];
      appendMailLocatorArgs(args, { account, mailbox });
      if (maxBodyLength !== undefined) {
        args.push("--max-body-length", String(maxBodyLength));
      }
      const data = await safeBridgeData(args, OPERATION_PROFILES.mailMetadata);
      return {
        content: [{ type: "text", text: JSON.stringify(data, null, 2) }],
      };
    }
  );

  server.tool(
    "mail.create_draft",
    `Create a draft email in Mail.app and save it to the Drafts mailbox. Never sends. By default the compose window stays open for review; set openWindow to false to only save the draft. Optional file attachments (paths under the home directory, at most ${MAIL_DRAFT_MAX_ATTACHMENTS} files and 25 MB together). Returns the draft's messageId (with draftAccount/draftMailbox for mail.read_message) once Mail lists it in Drafts, otherwise messageId null. Requires Mail.app to be running.`,
    {
      to: z
        .string()
        .describe("Recipient email addresses (comma-separated for multiple)"),
      subject: z.string().describe("Email subject line"),
      body: z.string().describe("Email body text"),
      cc: z
        .string()
        .optional()
        .describe("CC email addresses (comma-separated for multiple)"),
      bcc: z
        .string()
        .optional()
        .describe("BCC email addresses (comma-separated for multiple)"),
      account: z
        .string()
        .optional()
        .describe(
          "Sender email address (from mail.list_accounts). Uses default account if omitted."
        ),
      attachments: z
        .array(z.string().min(1))
        .max(MAIL_DRAFT_MAX_ATTACHMENTS)
        .optional()
        .describe(
          "Files to attach: absolute, ~/ or home-relative paths of regular files under the home directory"
        ),
      openWindow: z
        .boolean()
        .optional()
        .describe(
          "Keep the compose window open for review (default: true). false saves the draft without a window."
        ),
    },
    async ({ to, subject, body, cc, bcc, account, attachments, openWindow }) => {
      const args = [
        "mail-create-draft",
        "--to",
        to,
        "--subject",
        subject,
        "--body",
        body,
      ];
      if (cc) {
        args.push("--cc", cc);
      }
      if (bcc) {
        args.push("--bcc", bcc);
      }
      if (account) {
        args.push("--account", account);
      }
      for (const file of attachments ?? []) {
        args.push("--attachment", file);
      }
      if (openWindow !== undefined) {
        args.push("--open-window", String(openWindow));
      }
      const data = await safeBridgeData(args, OPERATION_PROFILES.mailWrite);
      return {
        content: [{ type: "text", text: JSON.stringify(data, null, 2) }],
      };
    }
  );

  server.tool(
    "mail.flagged",
    "List flagged (starred) email messages across all accounts. Returns message headers. Requires Mail.app to be running.",
    {
      limit: z
        .number()
        .int()
        .min(1)
        .max(200)
        .optional()
        .describe("Max results to return (default: 20, max: 200)"),
      offset: z
        .number()
        .int()
        .min(0)
        .optional()
        .describe(
          "Number of results to skip (default: 0). Use with limit for pagination. When provided, response includes total count and hasMore flag."
        ),
    },
    async ({ limit, offset }) => {
      const args = ["mail-flagged"];
      if (limit) {
        args.push("--limit", String(limit));
      }
      if (offset !== undefined) {
        args.push("--offset", String(offset));
      }
      const data = await safeBridgeData(args, OPERATION_PROFILES.mailScan);
      return {
        content: [{ type: "text", text: JSON.stringify(data, null, 2) }],
      };
    }
  );

  server.tool(
    "mail.save_attachment",
    "Save an email attachment to disk. Requires account and mailbox from the message search/list result so Mail.app does not scan every mailbox by message ID. Use mail.read_message first to see available attachments and their indices. Returns the saved file path. Requires Mail.app to be running.",
    {
      messageId: z
        .string()
        .describe("Message ID (from mail.search or mail.read_message results)"),
      account: z
        .string()
        .optional()
        .describe("Mail account name from the message search/list result"),
      mailbox: z
        .string()
        .optional()
        .describe("Mailbox name/path from the message search/list result"),
      index: z
        .number()
        .int()
        .min(0)
        .describe("Attachment index (0-based, from mail.read_message attachments array)"),
      path: z
        .string()
        .optional()
        .describe("Output directory under the home directory (default: ~/Downloads)"),
    },
    async ({ messageId, account, mailbox, index, path }) => {
      requireMailLocator("mail.save_attachment", { account, mailbox });
      const args = [
        "mail-save-attachment",
        "--id",
        messageId,
        "--index",
        String(index),
      ];
      appendMailLocatorArgs(args, { account, mailbox });
      if (path) {
        args.push("--path", path);
      }
      const data = await safeBridgeData(args, OPERATION_PROFILES.mailWrite);
      return {
        content: [{ type: "text", text: JSON.stringify(data, null, 2) }],
      };
    }
  );

  server.tool(
    "mail.export_message",
    `Export messages to a file under the home directory: format 'pdf' (default) renders the HTML or text body with a header block (subject, from, to, date) as an A4 PDF, with JavaScript off and all remote content blocked (no tracking pixels); format 'eml' saves the raw source of one message. Pass messageId for one message, or messageIds (up to ${MAIL_EXPORT_MAX_IDS}, pdf only) to combine several messages into one PDF, each starting on a new page in the given order; IDs that are not found are listed in notFound, and the call fails only if none is found. Use it for receipts that come as HTML without a PDF attachment. All messages must be in the given account and mailbox from a search/list result. Never overwrites: an existing name gets a ' (2)' suffix. Returns the file path. Requires Mail.app to be running.`,
    {
      messageId: z
        .string()
        .min(1)
        .optional()
        .describe("Message ID of one message (from mail.search, mail.list_messages etc.)"),
      messageIds: z
        .array(z.string().min(1))
        .min(1)
        .max(MAIL_EXPORT_MAX_IDS)
        .optional()
        .describe(`Several message IDs for one combined PDF, 1 to ${MAIL_EXPORT_MAX_IDS}, in page order`),
      account: z
        .string()
        .min(1)
        .describe("Mail account name from the search/list result"),
      mailbox: z
        .string()
        .min(1)
        .describe("Mailbox name/path from the search/list result"),
      format: z
        .enum(["pdf", "eml"])
        .optional()
        .describe("pdf (default) or eml (one message only)"),
      path: z
        .string()
        .min(1)
        .optional()
        .describe("Output directory under the home directory (default: ~/Downloads)"),
    },
    async (input) => {
      const { args, profile } = buildMailExportCall(input);
      const data = await safeBridgeData(args, profile);
      return {
        content: [{ type: "text", text: JSON.stringify(data, null, 2) }],
      };
    }
  );

  server.tool(
    "mail.move",
    `Move one or more messages to another mailbox (folder), optionally in another account. Requires the source account and mailbox from a recent mail.search, mail.unread_summary, or mail.flagged result. Up to ${MAIL_BATCH_MAX_IDS} message IDs per call. The message ID (RFC Message-ID) stays the same after the move; use it with the returned target account/mailbox. Reports moved, notFound, and failed IDs separately. The target mailbox must exist (see mail.create_mailbox). Requires Mail.app to be running.`,
    {
      messageIds: z
        .array(z.string().min(1))
        .min(1)
        .max(MAIL_BATCH_MAX_IDS)
        .describe(`Message IDs to move (from mail.search etc.), 1 to ${MAIL_BATCH_MAX_IDS}`),
      account: z
        .string()
        .min(1)
        .describe("Source mail account name from the search/list result"),
      mailbox: z
        .string()
        .min(1)
        .describe("Source mailbox name/path from the search/list result"),
      targetMailbox: z
        .string()
        .min(1)
        .describe('Target mailbox name/path, e.g. "Archive" or "Projects/2026"'),
      targetAccount: z
        .string()
        .min(1)
        .optional()
        .describe("Target mail account name (default: the source account)"),
    },
    async ({ messageIds, account, mailbox, targetMailbox, targetAccount }) => {
      const args = ["mail-move"];
      for (const id of new Set(messageIds)) {
        args.push("--id", id);
      }
      args.push("--account", account, "--mailbox", mailbox, "--target-mailbox", targetMailbox);
      if (targetAccount) {
        args.push("--target-account", targetAccount);
      }
      const data = await safeBridgeData(args, OPERATION_PROFILES.mailMove);
      return {
        content: [{ type: "text", text: JSON.stringify(data, null, 2) }],
      };
    }
  );

  server.tool(
    "mail.create_mailbox",
    'Create a mailbox (folder) in a mail account. Use "/" for nested mailboxes, e.g. "Projects/2026". Idempotent: an existing mailbox is returned with created=false. Requires Mail.app to be running.',
    {
      account: z
        .string()
        .min(1)
        .describe("Mail account name (from mail.list_accounts)"),
      name: z
        .string()
        .describe('Mailbox name or path, e.g. "Receipts" or "Projects/2026"'),
    },
    async ({ account, name }) => {
      const path = normalizeMailboxPath(name);
      const data = await safeBridgeData(
        ["mail-create-mailbox", "--account", account, "--name", path],
        OPERATION_PROFILES.mailWrite
      );
      return {
        content: [{ type: "text", text: JSON.stringify(data, null, 2) }],
      };
    }
  );
  server.tool(
    "mail.set_flag",
    `Flag or unflag messages. Requires account and mailbox from a recent mail.search, mail.unread_summary, or mail.flagged result. Up to ${MAIL_BATCH_MAX_IDS} message IDs per call; reports updated, notFound, and failed IDs. Requires Mail.app to be running.`,
    {
      ...batchLocatorSchema,
      flagged: z.boolean().describe("true to flag, false to remove the flag"),
    },
    async ({ messageIds, account, mailbox, flagged }) =>
      setMailStatus(messageIds, account, mailbox, { flagged })
  );

  server.tool(
    "mail.mark_read",
    `Mark messages as read or unread. Requires account and mailbox from a recent mail.search, mail.unread_summary, or mail.flagged result. Up to ${MAIL_BATCH_MAX_IDS} message IDs per call; reports updated, notFound, and failed IDs. Requires Mail.app to be running.`,
    {
      ...batchLocatorSchema,
      read: z.boolean().describe("true to mark as read, false to mark as unread"),
    },
    async ({ messageIds, account, mailbox, read }) =>
      setMailStatus(messageIds, account, mailbox, { read })
  );
}
