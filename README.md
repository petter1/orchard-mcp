# orchard-mcp

![Orchard MCP](docs/banner.jpg)

MCP server for local macOS apps and files using native frameworks.

Gives any MCP-compatible client (Warp, Claude Desktop, Claude Code, Cursor) structured
access to Apple Calendar, Mail, Reminders, Notes, Contacts, Files, Numbers, Pages, and
Keynote. There are no cloud dependencies and no OAuth setup: data comes from the local
macOS stores and apps already configured on your machine.

## How it works

orchard-mcp reads from local macOS data stores and apps:

- EventKit for Calendar and Reminders
- Contacts.framework for Contacts
- FileManager, Spotlight, PDFKit, and Vision for files and text extraction
- AppleScript/JXA for Mail, Notes, Numbers, Pages, and Keynote

The OS handles account authentication through **System Settings > Internet Accounts**.
orchard-mcp itself never communicates with any remote service and requires no OAuth
client IDs, redirect URIs, or token management.

**Privacy note:** orchard-mcp itself sends no data anywhere. However, the MCP client
that invokes tools receives the returned data (calendar events, emails, reminders,
files, notes, contacts, and documents) as part of the conversation context. Be mindful
of what you ask the client to access.

## App Safety

orchard-mcp refuses broad requests rather than making host apps unresponsive. Mail.app,
Notes, Numbers, Pages, and Keynote calls are serialized through app-specific safety
lanes with timeout, queue, and output-size budgets. Expensive scopes are rejected before
AppleScript/JXA starts.

Examples:

- `mail_save_attachment` requires `account` and `mailbox` from a recent Mail result.
- `mail_move` requires the source `account` and `mailbox` and moves at most 25 messages per call.
- Notes body/all search is refused; use title search, then `notes_read_note`.
- `numbers_read` and `numbers_get_formulas` require a cell range.
- PNG/JPEG Keynote export requires a single slide index.
- Calendar list/search ranges are capped at 31 days.

See [docs/app-safety-audit.md](docs/app-safety-audit.md) for the current audit and
guardrails.

The only permissions needed are macOS TCC grants (for example, "Allow access to
Calendars"), triggered automatically on first use or during setup.

## Status

Current release: 89 tools across Calendar, Mail, Reminders, Files, System, Numbers,
Pages, Keynote, Notes, Contacts, and Messages. See [CHANGELOG.md](CHANGELOG.md) for release
history.

## Requirements

- macOS 14+ (Sonoma or later)
- Node.js 22+

## Install

```bash
npm install -g @l22-io/orchard-mcp
orchard-mcp setup
```

If Xcode Command Line Tools are installed (`xcode-select --install`), `postinstall` builds
`apple-bridge` from source - the strongest install-time guarantee. Otherwise the package
falls back to the shipped prebuilt universal binary (arm64 + x86_64) and verifies its
SHA-256 against the manifest published inside the tarball.

The setup wizard verifies prerequisites, triggers macOS permission prompts, and generates
MCP client configuration.

### Permission dialogs

Answer the macOS permission dialogs right away. They name **Orchard** (`AppleBridge.app`,
bundle ID `io.l22.apple-bridge`): Calendar, Reminders, and Contacts access, and under
Automation the control of Mail, Notes, Contacts, Numbers, Pages, and Keynote. Every
AppleScript runs inside `AppleBridge.app`, so the Automation grant belongs to Orchard and
not to `node`, `claude`, or your terminal, and other programs started by the same MCP
client do not inherit it. If you used an older version, System Settings > Privacy &
Security > Automation may still list `node` or `claude` with Mail or Notes enabled: switch
those off when nothing else needs them.

A dialog that is not answered (for example one that slid into Notification Center) keeps the permission
undecided: Calendar, Reminders, and Contacts tools then fail after about 8 seconds with
"permission dialog is waiting", and `system_doctor` reports `status: "pending"`. Every
rebuild re-signs `AppleBridge.app`. The npm package ships it signed ad hoc, and macOS
ties grants to that signature, so it may ask again after an update. Source builds sign
with the keychain identity named in `ORCHARD_SIGNING_IDENTITY` (default `Orchard lokal`)
when it exists, which keeps grants across rebuilds; create one as a self-signed
code-signing certificate and trust it for code signing. If no dialog appears, reset the decision and retry, e.g.
`tccutil reset Calendar io.l22.apple-bridge` (`Reminders`, `AddressBook` for Contacts).

### Messages (Full Disk Access)

The `messages_*` tools read `~/Library/Messages/chat.db`, which macOS protects with
Full Disk Access. Grant it to `AppleBridge.app` only, not to your terminal or MCP client:
System Settings > Privacy & Security > Full Disk Access > `+`, then pick the bundle
(`swift/.build/AppleBridge.app` for a source build). There is no dialog for this
permission. The tools are read-only: they never send, mark as read, or change anything.

### From Source

See [CONTRIBUTING.md](CONTRIBUTING.md) for building from source.

## MCP Client Configuration

### Warp

Add as an MCP server in Warp settings with:

```json
{"command": "npx", "args": ["@l22-io/orchard-mcp"]}
```

### Claude Desktop

Edit `~/Library/Application Support/Claude/claude_desktop_config.json`:

```json
{
  "mcpServers": {
    "orchard": {
      "command": "npx",
      "args": ["@l22-io/orchard-mcp"]
    }
  }
}
```

### Claude Code

```bash
claude mcp add --scope user orchard -- npx @l22-io/orchard-mcp
```

### Cursor

Add to your MCP settings:

```json
{"command": "npx", "args": ["@l22-io/orchard-mcp"]}
```

## Linux

On Linux, orchard-mcp serves Calendar, Contacts, and Mail from iCloud through
[icloud-mcp](https://github.com/ThomasCrouzet/icloud-mcp), started as a child
process over MCP stdio. The tool names stay the same as on macOS, so one client
configuration works on both. Reminders, Notes, Files, Numbers, Pages, Keynote, Messages,
`mail_create_draft`, `mail_save_attachment`, and `mail_export_message` are not available on Linux.

1. Build or download `icloud-mcp` and create an app-specific Apple password.
2. Point Orchard at the binary and pass the icloud-mcp settings. Orchard forwards
   only `ICLOUD_*` variables and never reads their values:

```json
{
  "mcpServers": {
    "orchard": {
      "command": "npx",
      "args": ["@l22-io/orchard-mcp"],
      "env": {
        "ICLOUD_MCP_BIN": "/usr/local/bin/icloud-mcp",
        "ICLOUD_EMAIL": "file:///home/me/.config/icloud-mcp/email",
        "ICLOUD_PASSWORD": "file:///home/me/.config/icloud-mcp/password",
        "ICLOUD_MCP_ENABLE_CONTACTS": "true",
        "ICLOUD_MCP_ENABLE_MAIL": "true",
        "ICLOUD_MAIL_ADDRESS": "file:///home/me/.config/icloud-mcp/mail_address"
      }
    }
  }
}
```

3. Call `system_doctor`; it lists the enabled domains and runs icloud-mcp's
   read-only probes.

icloud-mcp is read-only by default. Writes need explicit tokens, e.g.
`ICLOUD_MCP_PERMISSIONS=calendar.read,contacts.read,mail.read,calendar.write,mail.mutate`.
Times without an offset are local time (Orchard sets `ICLOUD_MCP_DEFAULT_TZ`
to the local zone unless you set it).

Differences from macOS:

- Ids are opaque Orchard ids that pack the iCloud identity (calendar path and
  UID, mailbox with UIDVALIDITY and UID, address book and UID). Use them only
  with tools on the same machine.
- Mail has one account, `iCloud`. `mail_search`, `mail_flagged`, and
  `mail_unread_summary` look at one mailbox (default INBOX); date filters have
  day granularity.
- `calendar_create_event` needs `calendarId`. A recurring series can change one
  occurrence or the whole series (iCloud cannot split a series); `allDay` cannot
  change on update.
- `contacts_list_groups` lists address books.

## Available Tools

Tool names use underscores for Claude Desktop Chat compatibility.

### Calendar

- `calendar_list_calendars` - List all calendars with account, type, color
- `calendar_list_events` - Events in a date range (recurring events expanded)
- `calendar_today` - Today's events across all calendars
- `calendar_search` - Search events by title, notes, or location
- `calendar_create_event` - Create an event (timed or all-day) in a calendar
- `calendar_update_event` - Change an event or one occurrence of a series (`occurrenceStart`, `span`)
- `calendar_delete_event` - Delete an event or one occurrence of a series

### Mail

- `mail_list_accounts` - List mail accounts with a bounded mailbox-name sample; use `mail_unread_summary` for unread counts
- `mail_unread_summary` - Unread count per account with recent message headers
- `mail_search` - Search messages by subject, sender, body, or all fields with pagination
- `mail_read_message` - Get message content by ID with configurable body truncation; pass account/mailbox locators when available
- `mail_flagged` - List flagged messages across all accounts with pagination
- `mail_list_messages` - List a whole mailbox newest first, with paging and an optional date window
- `mail_create_draft` - Save a draft email in Mail.app (never sends), optionally with file attachments and without opening a compose window; returns the draft's message ID
- `mail_save_attachment` - Save an email attachment to disk by message ID, index, account, and mailbox
- `mail_export_message` - Export a message as PDF (rendered, remote content blocked) or raw `.eml`, e.g. HTML receipts without a PDF attachment; up to 20 messages combine into one PDF, one per page
- `mail_move` - Move up to 25 messages to another mailbox (optionally another account); message IDs stay valid
- `mail_create_mailbox` - Create a mailbox (folder), nested paths with `/`; idempotent
- `mail_set_flag` - Flag or unflag up to 25 messages in one mailbox
- `mail_mark_read` - Mark up to 25 messages in one mailbox as read or unread

### Reminders

- `reminders_list_lists` - List all reminder lists with account, color, item count
- `reminders_list_reminders` - Reminders from a list with filters
- `reminders_today` - Incomplete reminders due today plus overdue reminders
- `reminders_create_list` - Create a new reminder list
- `reminders_create_reminder` - Create a reminder with optional due date, priority, notes
- `reminders_update_reminder` - Change title, due date, notes, priority, list, or completion of a reminder
- `reminders_complete_reminder` - Mark a reminder as completed
- `reminders_delete_reminder` - Delete a reminder
- `reminders_delete_list` - Delete a reminder list

### Files

- `files_list` - List directory contents with metadata
- `files_info` - Get detailed file metadata including Spotlight attributes
- `files_search` - Search files using macOS Spotlight
- `files_read` - Read or extract text from plain text, PDF, images, `.docx`, `.rtf`, `.pages`
- `files_move` - Move or rename files and folders, including batch operations
- `files_copy` - Copy a file or folder
- `files_create_folder` - Create a new directory
- `files_trash` - Move a file or folder to Trash

### System

- `system_doctor` - Check permissions and list accessible accounts/apps

### Numbers

- `numbers_search` - Find Numbers spreadsheets with Spotlight
- `numbers_read` - Read table data from a spreadsheet within a required cell range
- `numbers_write` - Write table data to a spreadsheet
- `numbers_create` - Create a new spreadsheet
- `numbers_list_sheets` - List sheets and tables
- `numbers_add_sheet` - Add a sheet
- `numbers_remove_sheet` - Remove a sheet
- `numbers_get_formulas` - Read formulas within a required cell range
- `numbers_export` - Export as CSV, PDF, or XLSX
- `numbers_info` - Inspect spreadsheet metadata

### Pages

- `pages_search` - Find Pages documents with Spotlight
- `pages_read` - Read document text
- `pages_write` - Replace document text
- `pages_create` - Create a new document
- `pages_find_replace` - Find and replace text
- `pages_insert_table` - Insert table data
- `pages_list_sections` - List document sections
- `pages_export` - Export as PDF, DOCX, TXT, or EPUB
- `pages_info` - Inspect document metadata

### Keynote

- `keynote_search` - Find Keynote decks with Spotlight
- `keynote_read` - Read slide content
- `keynote_create` - Create a new deck
- `keynote_add_slide` - Add a slide
- `keynote_edit_slide` - Edit slide title, body, or notes
- `keynote_remove_slide` - Remove a slide
- `keynote_reorder_slides` - Move slides
- `keynote_list_slides` - List slides
- `keynote_list_themes` - List available themes
- `keynote_export` - Export as PDF, PPTX, PNG, or JPEG; PNG/JPEG requires a slide index
- `keynote_info` - Inspect deck metadata

### Notes

- `notes_list_folders` - List Notes folders
- `notes_list_notes` - List notes with optional folder filtering
- `notes_search` - Search notes by title; body/all search is refused for app safety
- `notes_read_note` - Read a note by ID

### Contacts

- `contacts_list_groups` - List contact groups
- `contacts_search` - Search contacts
- `contacts_read_contact` - Read full contact details by ID, including its groups
- `contacts_create_contact` - Create a contact, optionally in groups
- `contacts_update_contact` - Change fields; phones, emails, and URLs are added or removed one by one; returns previous values
- `contacts_normalize_phones` - Rewrite national numbers as `+41 …` (preview unless `apply: true`)
- `contacts_list_contacts` - List all contacts sorted by name, with paging (up to 500 per call)
- `contacts_set_phone_labels` - Set labels of existing phone numbers (mobile, home, work …) with preview; value and order stay
- `contacts_list_group_members` - List the contacts in a group
- `contacts_create_group` / `contacts_rename_group` - Groups as categories or pipeline stages
- `contacts_delete_group` - Delete a group; refuses one with members unless `force` (contacts stay)
- `contacts_add_to_group` / `contacts_remove_from_group` - Change membership of up to 100 contacts (removal falls back to the Contacts app, which needs the Automation grant for Contacts)

Contacts can be created and edited but not deleted, and notes cannot be read
or written (restricted Apple entitlement). Phone numbers match regardless of
format (`079 …`, `+41 79 …`, `0041 79 …`).

### Messages (read-only)
- `messages_list_chats` - Conversations, most recent first, with participants, unread count, and last-message preview
- `messages_read_chat` - Messages of one conversation in order, paged with `before`; reactions left out, attachments by name only
- `messages_search` - Case- and accent-insensitive text search, newest first, optional chat and date window

## Architecture

Two-layer design:

1. **TypeScript MCP server** (`src/`) - handles MCP protocol over stdio, Zod schemas, and tool routing
2. **Swift CLI** (`swift/`) - native binary (`apple-bridge`) using macOS frameworks and app automation

The TypeScript layer spawns the Swift binary with `child_process.spawn` and parses JSON
responses. All subcommands return a `{"status": "ok"|"error", "data": ..., "error": ...}`
envelope.

`apple-bridge` normally runs from `swift/.build/AppleBridge.app` so macOS TCC grants are
attached to the app bundle. Direct binary execution is still available through
`APPLE_BRIDGE_BIN` for trusted custom installations.

### Swift CLI Subcommands

```text
apple-bridge calendars
apple-bridge events
apple-bridge search
apple-bridge event-create
apple-bridge event-update
apple-bridge event-delete
apple-bridge mail-accounts
apple-bridge mail-unread
apple-bridge mail-search
apple-bridge mail-list
apple-bridge mail-message
apple-bridge mail-flagged
apple-bridge mail-create-draft
apple-bridge mail-save-attachment
apple-bridge mail-export
apple-bridge mail-move
apple-bridge mail-create-mailbox
apple-bridge mail-set-status
apple-bridge reminder-lists
apple-bridge reminders
apple-bridge reminders-today
apple-bridge reminder-create-list
apple-bridge reminder-create
apple-bridge reminder-update
apple-bridge reminder-complete
apple-bridge reminder-delete
apple-bridge reminder-delete-list
apple-bridge file-list
apple-bridge file-info
apple-bridge file-search
apple-bridge file-read
apple-bridge file-move
apple-bridge file-copy
apple-bridge file-create-folder
apple-bridge file-trash
apple-bridge doctor
apple-bridge numbers-search
apple-bridge numbers-read
apple-bridge numbers-write
apple-bridge numbers-create
apple-bridge numbers-list-sheets
apple-bridge numbers-add-sheet
apple-bridge numbers-remove-sheet
apple-bridge numbers-get-formulas
apple-bridge numbers-export
apple-bridge numbers-info
apple-bridge pages-search
apple-bridge pages-read
apple-bridge pages-write
apple-bridge pages-create
apple-bridge pages-find-replace
apple-bridge pages-insert-table
apple-bridge pages-list-sections
apple-bridge pages-export
apple-bridge pages-info
apple-bridge keynote-search
apple-bridge keynote-read
apple-bridge keynote-create
apple-bridge keynote-add-slide
apple-bridge keynote-edit-slide
apple-bridge keynote-remove-slide
apple-bridge keynote-reorder-slides
apple-bridge keynote-list-slides
apple-bridge keynote-list-themes
apple-bridge keynote-export
apple-bridge keynote-info
apple-bridge notes-folders
apple-bridge notes-list
apple-bridge notes-search
apple-bridge notes-read
apple-bridge contacts-groups
apple-bridge contacts-search
apple-bridge contacts-read
apple-bridge contacts-create
apple-bridge contacts-update
apple-bridge contacts-normalize-phones
apple-bridge contacts-group-create
apple-bridge contacts-group-rename
apple-bridge contacts-group-delete
apple-bridge contacts-list
apple-bridge contacts-set-phone-labels
apple-bridge contacts-group-members
apple-bridge contacts-group-add
apple-bridge contacts-group-remove
apple-bridge messages-chats
apple-bridge messages-read
apple-bridge messages-search
```

## Environment Variables

- `APPLE_BRIDGE_BIN` - Override path to the Swift binary
- `APPLE_BRIDGE_APP` - Override path to the AppleBridge `.app` bundle
- `APPLE_BRIDGE_MESSAGES_DB` - Read another Messages database instead of `~/Library/Messages/chat.db` (tests)

## License

MIT
