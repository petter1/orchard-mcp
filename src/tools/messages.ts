import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { z } from "zod";
import { OPERATION_PROFILES, safeBridgeData } from "../safety.js";

// Read-only by design (Fork decision, Phase 6): no tool sends, marks read,
// or changes anything. Replies are drafted as text for the owner to send.
const READ_ONLY_NOTE =
  "Read-only: Orchard never sends, marks as read, or changes messages. To reply, draft the text for the user to send themselves. " +
  "Needs Full Disk Access for AppleBridge.app (not for the MCP client).";

function json(data: unknown) {
  return { content: [{ type: "text" as const, text: JSON.stringify(data, null, 2) }] };
}

const isoDate = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}(T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:\d{2})?)?$/, "ISO 8601 date, e.g. 2026-11-27 or 2026-11-27T18:00");

export function registerMessagesTools(server: McpServer): void {
  server.tool(
    "messages.list_chats",
    `List Messages conversations (iMessage, SMS, RCS), most recent first, with participants (contact names when Contacts access is granted), unread count, and a short preview of the last message. ${READ_ONLY_NOTE}`,
    {
      limit: z.number().int().min(1).max(100).optional().describe("Max chats (default 20, max 100)"),
      offset: z.number().int().min(0).optional().describe("Chats to skip for paging (default 0)"),
      unreadOnly: z.boolean().optional().describe("Only chats with unread incoming messages"),
    },
    async ({ limit, offset, unreadOnly }) => {
      const args = ["messages-chats"];
      if (limit !== undefined) args.push("--limit", String(limit));
      if (offset !== undefined) args.push("--offset", String(offset));
      if (unreadOnly) args.push("--unread-only");
      return json(await safeBridgeData(args, OPERATION_PROFILES.messagesRead));
    }
  );

  server.tool(
    "messages.read_chat",
    `Read the newest messages of one conversation in chronological order. Page back with before = nextBefore from the previous result. Reactions (tapbacks) are left out; attachments are listed by name and type only. ${READ_ONLY_NOTE}`,
    {
      chatId: z.number().int().min(1).describe("Chat ID from messages.list_chats"),
      limit: z.number().int().min(1).max(200).optional().describe("Max messages (default 50, max 200)"),
      before: isoDate.optional().describe("Only messages before this date (paging)"),
      since: isoDate.optional().describe("Only messages from this date on"),
      maxLength: z
        .number()
        .int()
        .min(50)
        .max(10_000)
        .optional()
        .describe("Max characters per message (default 1000)"),
    },
    async ({ chatId, limit, before, since, maxLength }) => {
      const args = ["messages-read", "--chat", String(chatId)];
      if (limit !== undefined) args.push("--limit", String(limit));
      if (before) args.push("--before", before);
      if (since) args.push("--since", since);
      if (maxLength !== undefined) args.push("--max-length", String(maxLength));
      return json(await safeBridgeData(args, OPERATION_PROFILES.messagesRead));
    }
  );

  server.tool(
    "messages.search",
    `Search message text (case and accent insensitive), newest first, optionally in one chat and a date window. Searches at most the newest 20000 matching-window messages; returns partial: true with searchedBack when older history was not reached. ${READ_ONLY_NOTE}`,
    {
      query: z.string().min(2).max(200).describe("Text to find (at least 2 characters)"),
      chatId: z.number().int().min(1).optional().describe("Limit to one chat ID"),
      since: isoDate.optional().describe("Only messages from this date on"),
      before: isoDate.optional().describe("Only messages before this date"),
      limit: z.number().int().min(1).max(50).optional().describe("Max hits (default 20, max 50)"),
    },
    async ({ query, chatId, since, before, limit }) => {
      const args = ["messages-search", "--query", query];
      if (chatId !== undefined) args.push("--chat", String(chatId));
      if (since) args.push("--since", since);
      if (before) args.push("--before", before);
      if (limit !== undefined) args.push("--limit", String(limit));
      return json(await safeBridgeData(args, OPERATION_PROFILES.messagesSearch));
    }
  );
}
