# Changelog

## [Unreleased]

### Added
- Linux: `contacts.list_contacts` through icloud-mcp `list_contacts`, with the macOS input (`limit` 1–500, default 100, `offset`) and summary shape (`id`, `name`, `organization`, `emails`, `phones`, `phoneLabels` from the vCard TYPE). Page with `nextOffset`; a page can hold fewer than `limit`. At most 2000 contacts are scanned per call: `scanLimitReached` comes with a warning, and an offset above 2000 is refused. `addressLabels` is not available on Linux.

### Fixed
- Contacts write calls (`set_phone_labels`, `normalize_phones`, `update_contact`, group membership) no longer run past the 60 s bridge timeout with many contacts. The per-call deadline now covers every save step, not only the Contacts-app fallback: framework batches and single saves start only within 40 s; contacts not started, also in later batches, come back in `failed` with code `timeBudget`, so the answer always lists `saved`, `failed` and `viaContactsApp`. `ContactsAppDeadline` is now `ContactsWriteDeadline`. Test-only override `ORCHARD_TEST_CONTACTS_START_BUDGET` (off by default) lowers the budget.

## [0.6.5-fork.1] - 2026-11-28

### Added
- `mail_export_message` combines several messages into one PDF: pass `messageIds` (1–20, same account and mailbox, `pdf` only). Each message starts on a new page with its header block, in the given order, rendered with the same remote-content block as before and merged with PDFKit. IDs that are not found are listed in `notFound`; the call fails only if none is found. The single-message call and its result are unchanged. New `mailExportBatch` safety profile (240 s, mail lane).
- `contacts.normalize_phones` groups foreign numbers by their national numbering plan where the shape is clear: DE `+49 176 12345678` / `+49 30 1234567`, AT `+43 664 1234567` / `+43 1 5123456`, FR `+33 6 12 34 56 78`, IT `+39 347 123 4567`, LI `+423 234 56 78`, NL `+31 6 12345678`, UK `+44 7700 900123`, US/CA `+1 212 555 0123`. Other shapes stay `+` and the digits as one block. Only spaces change.
- `contacts.normalize_phones` also groups international numbers stored as one block without spaces (`+4917600000000` → `+49 176 00000000`) when the shape is clear. Values with their own spaces or separators stay as they are.
- Contact summaries (`contacts.list_contacts`, `contacts.search`, `contacts.list_group_members`) include `phoneLabels` parallel to `phones` and `addressLabels`.
- `contacts.set_phone_labels` sets the labels of existing phone numbers (mobile, home, work …) with a preview, keeping value and order; numbers match by digits, missing or ambiguous numbers skip the contact. Contacts with a note go through the Contacts app.
- `contacts.list_contacts` lists all contacts sorted by name, up to 500 per call with paging, for full passes such as duplicate checks.
- Source builds sign `AppleBridge.app` with a stable local identity (`ORCHARD_SIGNING_IDENTITY`, default `Orchard lokal`) when the keychain has one, so macOS keeps its permission grants across rebuilds. Without it the build signs ad hoc as before.
- **Contacts editing and groups** (`contacts_create_contact`, `contacts_update_contact`, `contacts_normalize_phones`, `contacts_list_group_members`, `contacts_create_group`, `contacts_rename_group`, `contacts_delete_group`, `contacts_add_to_group`, `contacts_remove_from_group`): sort contacts CRM-style with groups as categories or pipeline stages. Updates change only given fields, add or remove phones, emails, and URLs one by one (phones match in any format), and return the previous values. `normalize_phones` rewrites `079 …`, `0041 …`, and `+41 (0)79 …` as `+41 79 …` and previews unless `apply: true`. Contacts are never deleted; a group with members is deleted only with `force` (contacts stay). `contacts_read_contact` now lists the contact's groups and department. New `contactsWrite` safety profile.
- **Messages, read-only** (`messages_list_chats`, `messages_read_chat`, `messages_search`): reads `~/Library/Messages/chat.db` with SQLite opened read-only (`query_only`), through `AppleBridge.app` so Full Disk Access is granted to the bridge only. Bodies stored only as `attributedBody` are read by a bounded typedstream parser (layout learned from anipottsbuilds/imessage-mcp, MIT) without instantiating archived objects. Reactions are left out, attachments are listed by name and type without paths, and participants get contact names when Contacts access is already granted (never requested). Search is case- and accent-insensitive over the newest 20,000 messages of its window. No tool sends or marks anything as read. New `messagesRead`/`messagesSearch` safety profiles.
- **`mail_move`**: move 1–25 messages (by message ID) from a known source mailbox to another mailbox, optionally in another account. Source and target mailboxes are verified before anything moves; the result lists `moved` (with the new account/mailbox locator), `notFound`, and `failed` IDs. Message IDs stay valid after the move. New `mailMove` safety profile (60 s, mail lane).
- **`mail_create_draft` attachments and save-only**: new `attachments` (up to 10 files under the home directory, 25 MB together, checked before Mail.app is touched) and `openWindow` (default `true`; `false` saves the draft without a compose window). The draft is now always saved to Drafts, and the result carries its `messageId` plus `draftAccount`/`draftMailbox` for `mail_read_message` (or `messageId: null` with a note when Mail has not listed it yet). Still never sends.
- **`mail_export_message`**: export one message (account and mailbox required) to a file under the home directory, default `~/Downloads`. `pdf` (default) renders the HTML or text body with a header block as paginated A4 via WebKit, with JavaScript off and every non-`data:` load blocked (no tracking pixels); inline `cid:` images are embedded. `eml` saves the raw source. Never overwrites. New `mailExport` safety profile (45 s, mail lane).
- **`mail_create_mailbox`**: create a mailbox in an account, nested paths with `/`. Path is validated before Mail.app is touched; existing mailboxes return `created: false`.
- **`mail_set_flag`** and **`mail_mark_read`**: set flagged or read status on 1–25 messages in one mailbox (account and mailbox required). Results list `updated`, `notFound`, and `failed` IDs. Both use the new `mail-set-status` bridge command and `mailStatus` safety profile (60 s, mail lane).
- **`detail: "compact"`** for `calendar_list_events`, `calendar_today`, and `calendar_search`: returns only id, title, start, end, isAllDay, calendar, location, and isRecurring as unindented JSON, so multi-week answers stay small. Default (`full`) is unchanged.
- **`mail_list_messages`**: list one mailbox newest first with `limit`/`offset` paging (max 200 per page) and optional `since`/`before` received-date window (local time unless an offset is given). Returns headers with a working account/mailbox locator, `total`, and `hasMore`.
- **`calendar_create_event`, `calendar_update_event`, `calendar_delete_event`** (EventKit). One event per call, read-only calendars refused. Recurring events require `occurrenceStart` (one occurrence) or `span: futureEvents`; a series is never changed implicitly. All-day events take dates with an inclusive last day; moving an event without a new end keeps its duration. New `calendarWrite` safety profile.
- **`reminders_update_reminder`** (EventKit): change title, due date, notes, priority, list, or completion of one reminder. Avoids the AppleScript route that timed out on large lists. A date-only due date creates a day-only reminder (also for `reminders_create_reminder`), which is returned as `dueDate: "yyyy-MM-dd"` with `dueAllDay: true`.

- **Linux backend (icloud-mcp)**: on Linux, Orchard registers Calendar, Contacts, and Mail tools (21, same names as on macOS) and serves them from iCloud through an `icloud-mcp` child process (`ICLOUD_MCP_BIN`). Only `ICLOUD_*` variables are forwarded; credentials stay with icloud-mcp. iCloud objects get opaque Orchard ids; calls run through new `icloud*` safety profiles; recurring changes, batch moves, and flag updates keep the macOS guardrails (flag updates pass the current MODSEQ). `package.json` now allows `linux`; `postinstall` skips the Swift bridge there. See README, section Linux.

### Fixed
- Contacts writes that fall back to the Contacts app (`normalize_phones`, `set_phone_labels`, `update_contact`, removing from a group) now share one deadline per call: fallbacks start only within 40 s, and each Contacts-app script gets only the time left up to 50 s, so the bridge answers before its 60 s timeout instead of losing the whole result. After every script, also one that timed out or failed, the contact is read back: stored values count as saved, otherwise it is listed in `failed` with code `contactsAppTimeout` or the previous code.
- `contacts.update_contact` failed with Cocoa error 134092 for contacts that have a note. Those contacts are now changed through the Contacts app and every field is checked afterwards (`viaContactsApp: true`); the note stays. `previous` now also lists fields that were empty before (for example a newly set birthday).
- `contacts.normalize_phones` ran into the 60 s bridge timeout when many contacts with notes needed the Contacts app (about 7 s each). It now stops after about 40 s and returns the rest as `failed` with code `timeBudget`. Contacts saved that way are listed in `viaContactsApp`, with the number of empty phone labels the Contacts app turned into "Phone".
- `contacts.normalize_phones` failed with Cocoa error 134092 for contacts that have a note (saving faults in the note, which needs a restricted entitlement). Those contacts are now rewritten through the Contacts app and checked afterwards.
- `contacts.normalize_phones` with `apply` stopped at the first failing batch of 50 and saved nothing from it. A failing batch is now saved contact by contact; the result lists `saved` and `failed` with the error code per contact.
- `contacts.remove_from_group` removed nothing although Contacts saved without error. When the membership stays, it now removes through the Contacts app (needs the Automation grant for Contacts) and reports what still failed.
- Messages tests no longer read the real address book when they run against a synthetic database.
- **`mail_save_attachment` without `path` always failed.** The default directory `/tmp/orchard-mcp-attachments` lies outside the home directory, which the bridge refuses. The default is now `~/Downloads`.
- **Large AppleScript results always timed out.** `OsascriptRunner` read stdout only after the script exited; output above the pipe buffer (~64 KB, e.g. a message source) blocked osascript until the timeout. Both pipes are now drained while the script runs.
- **Messages showed no contact names.** CNContact phone predicates only match numbers written as stored, so `+41 79 …` never met `079 …`. Names now come from one Contacts table per run, matched on the last nine digits (emails case-insensitive); a number shared by two different contacts gets no name.
- **Broad `mail_search` timed out and returned nothing.** A `mailbox: "all"` search now stops starting new mailboxes after 15 s and returns `partial: true` with the matches found so far, `hasMore: true`, and the `unsearchedMailboxes` (account + mailbox) to search one by one. Timeouts of `mail_search` now name the alternatives (specific account and mailbox, `searchIn: "subject"`, or `mail_list_messages` with a date window). A single slow mailbox cannot be interrupted by AppleScript and can still reach the 30 s limit.
- **macOS 14 full-access usage keys**: `Info.plist` now declares `NSCalendarsFullAccessUsageDescription` and `NSRemindersFullAccessUsageDescription`, which `requestFullAccessToEvents`/`requestFullAccessToReminders` expect on macOS 14+. Usage strings now mention creating and changing items.
- **`system_doctor` reported Calendar/Contacts as denied although the tools worked.** macOS attaches TCC grants to the `AppleBridge.app` identity, but the doctor ran the bare binary and returned success, so the "access denied" fallback to the app bundle never triggered. The doctor now runs through the app bundle (new `preferApp` bridge option, set on the `systemDoctor` safety profile; skipped when `APPLE_BRIDGE_BIN` is overridden without `APPLE_BRIDGE_APP`). `orchard-mcp setup` uses the same path for its permission checks and validation.
- **Contacts access could never be granted.** `Info.plist` lacked `NSContactsUsageDescription`, so macOS denied Contacts without showing a dialog and all `contacts_*` tools failed. A metadata test now checks the usage description for every TCC-gated framework. Existing installs may need `tccutil reset AddressBook io.l22.apple-bridge` once before the dialog appears.
- **IDs from `mail_search` without an account did not work in `mail_read_message`.** Searches in the unified inbox returned no account and a hard-coded `INBOX` mailbox, so the follow-up lookup searched a non-existent top-level mailbox. The search now reads account and mailbox from each message when they are not given, so every result carries a working locator.
- **Calendar day windows returned the wrong day.** `ISO8601DateFormatter` defaults to GMT: a local all-day event on the 18th was returned as `2026-11-17T23:00:00Z`, and a date-only query `2026-11-18` started at UTC midnight (01:00 in Europe/Zurich). All bridge timestamps now carry the local offset (e.g. `2026-11-18T00:00:00+01:00`), and one shared parser reads date-only and offset-less input as local time (calendar events/search, reminder due dates). Contact birthdays are returned as a plain day (`yyyy-MM-dd`) instead of a shifted timestamp. New Swift regression test (`tests/swift-dates.test.ts`, skipped without `swiftc`).
- **Unanswered permission dialogs hung Calendar, Reminders, Contacts, and `system_doctor`.** EventKit/Contacts requests wait for the user without a time limit; a dialog parked in Notification Center (or re-asked after an ad-hoc re-sign of `AppleBridge.app`) blocked each call until the caller's timeout with no hint. A shared `PermissionGate` now waits at most 8 s: tools return an error that says the dialog is waiting and how to reset it (`tccutil reset …`), and the doctor reports `status: "pending"` per service. The doctor's safety budget is raised to 45 s to fit the worst case.

## [0.6.3] - 2026-05-27

### Fixed
- **Orphaned `osascript` from `mail-message` per-account fallback (and any other Swift-driven `osascript` call) when `apple-bridge` was killed before its own watchdog could fire.** v0.6.1 routes the timeout-side kill through `process.kill(-pgid, ...)` on the assumption that the `osascript` grandchild lives in `apple-bridge`'s process group. On macOS, `Foundation.Process` actually spawns into a **new** process group, so the group-kill only ever reaches `apple-bridge`; the `osascript` grandchild then survives as `PPID=1` and keeps Mail.app's Apple Event queue wedged for as long as it loops over `every mailbox of every account`. Two such orphans were observed in the wild after ~16 minutes of runtime (single Outlook message id, per-account scan path in `MailBridge.readMessage`).
  - New `OsascriptRunner` module installs `SIGTERM`/`SIGINT`/`SIGHUP` handlers in `AppleBridge.main()` that `SIGKILL` the currently-running `osascript` child before re-raising the signal. The handler is async-signal-safe (single `sig_atomic_t` PID slot, only `kill`/`signal`/`raise` calls). This guarantees osascript dies even if `apple-bridge` is killed by node, by the user, or by the OS before the in-process watchdog runs.
  - `Mail.swift`, `Notes.swift`, `Numbers.swift`, `Pages.swift`, `Keynote.swift`, `Doctor.swift`: replaced six near-duplicate `runAppleScript`/`runJXA`/`runOsascriptBounded` helpers (and three `TimeoutFlag` classes) with a single shared `OsascriptRunner.run` / `runOsascript.runRaw`. Every module now gets the registered-PID-on-spawn + signal-trap behaviour, plus a uniform 120s watchdog by default (Mail keeps its 90s, Doctor keeps its 5s).

## [0.6.2] - 2026-05-19

### Fixed
- **Mail.app re-lockup via two gaps in the v0.6.1 watchdog story.** v0.6.1 stopped the unbounded body-search lockup, but two adjacent code paths still produced orphaned `osascript` processes that wedged Mail.app's Apple Event queue:
  - `bridge.ts`: when the timeout fired, `SIGTERM` was sent to the process group and `SIGKILL` scheduled 2 s later — but the Swift bridge has no `SIGTERM` handler and dies on the first signal, so `child.on("close")` fired immediately and `settle()` cancelled the `SIGKILL` timer before it ran. Any `osascript` grandchild blocked in a Mach RPC to Mail.app/Notes.app then stayed alive with `PPID=1`, holding Mail's event queue indefinitely. The escalation is now sticky: once committed it cannot be cancelled by the parent's close, and the `SIGKILL` timer is `.unref()`d so it never blocks Node shutdown.
  - `Doctor.swift`: `checkMailAccess()` and `checkNotesAccess()` ran `osascript -e 'tell application "Mail" to count of accounts'` (and the Notes equivalent) with `task.waitUntilExit()` and no timeout. When Mail.app was busy, this blocked until Node's 30 s timer fired and then triggered the bug above — `system_doctor` was the actual orphan source observed in the field. Both checks now use a shared `runOsascriptBounded` helper with a 5 s `SIGTERM`/`SIGKILL` watchdog and report `accessible: false` with a clear note instead of waiting.
- Regression test in `tests/bridge.test.ts` reproduces the orphan: a stub bridge forks a stdio-detached perl grandchild that maps `SIGTERM` to `SIG_IGN`. Without the fix the grandchild survives the bridge timeout; with the fix it is `SIGKILL`ed after the grace period.

## [0.6.1] - 2026-05-13

### Fixed
- **Mail.app lockup from unbounded body searches.** `mail.search` with `searchIn` `body`/`all` + `mailbox: "all"` + no specific account issued an AppleScript that iterated `every message of every mailbox of every account` with `content contains`, forcing Mail to load message bodies en masse. Mail.app could be locked on Apple Event processing for many minutes, during which Force Quit / dock-quit did nothing (the quit Apple Event was queued behind the in-flight search). The TS bridge then orphaned the osascript subprocess when its timeout fired, leaving Mail wedged indefinitely.
  - `Mail.swift`: `MailBridge.search` now refuses the pathological combination before invoking Mail; clients get a clear error pointing at the narrowing options (`--account`, `--mailbox`, or `--search-in subject|sender`).
  - `Mail.swift`: `runAppleScript` now has a 90-second watchdog (`task.terminate()` followed by `SIGKILL` after a 2-second grace) so a hung script auto-frees Mail.app instead of holding it hostage forever.
  - `bridge.ts`: switched from `execFile` to `spawn` with `detached: true`; on timeout the entire process group is killed via `process.kill(-pid, "SIGTERM")` so `osascript` grandchildren are terminated alongside `apple-bridge` instead of being orphaned to `launchd`.
  - `bridge.ts`: added `BridgeOptions.timeoutMs` for per-call overrides; mail scan commands (`mail.search`, `mail.unread_summary`, `mail.flagged`) pass 120 s so the in-Swift 90 s watchdog surfaces a clean error before the TS-side kill cuts execution short.

### Changed
- **`npm run build:swift` now refreshes the `AppleBridge.app` bundle.** The TS bridge invokes the binary inside `swift/.build/AppleBridge.app/Contents/MacOS/apple-bridge`, but the previous `build:swift` only produced `.build/release/apple-bridge` — dev iterations silently ran against the stale `.app` copy. The script now also copies the freshly-built binary into the bundle, refreshes `Info.plist`, and re-`codesign`s, matching the logic in `scripts/postinstall.sh`'s `build_from_source`.

## [0.6.0] - 2026-05-12

### Changed
- TypeScript bumped to `^6.0.0` (from `^5.7.0`)
- `@types/node` bumped to `^25.0.0` (from `^22.0.0`)
- `zod` bumped to `^4.4.0` (from `^3.25.0`); existing schema surface (`z.string/number/object` + `.optional/.min/.max/.int/.describe`) is unchanged between v3 and v4 — no migration needed
- `swift-argument-parser` floor bumped to `1.7.1` (from `1.3.0`)
- `engines.node` minimum bumped to `>=22.0.0` (from `>=18.0.0`); Node 18 EOL was 2025-04-30, aligning with current LTS
- CI now tests on a Node `[22, 24]` matrix (was Node 18) to match the supported floor

### Fixed
- `tsconfig.json`: added `"types": ["node"]`. TS 6 no longer auto-discovers `@types/*` under Node16 module resolution; without this every `node:*` import failed to type-check

## [0.5.1] - 2026-05-12

### Security
- Bumped `@modelcontextprotocol/sdk` `^1.24.0` → `^1.29.0` and ran `npm audit fix`, clearing 7 transitive vulnerabilities (high/moderate) in the SDK's HTTP transport dependencies: Hono (auth bypass + path traversal), express, express-rate-limit (rate-limit bypass via IPv6), ajv, fast-uri (path traversal + host confusion), ip-address (XSS), path-to-regexp (ReDoS). Stdio transport never reached this code in practice, but bumping the floor lets npm pick up patched versions.

### Changed
- `@types/node` bumped to `^22.19.0` (within 22.x line, before the 0.6.0 jump to 25.x)
- `tsx` bumped to `^4.21.0`

## [0.3.3] - 2026-03-23

### Added
- Body search via `searchIn` parameter (subject, sender, body, or all fields)
- Cross-mailbox (`mailbox: "all"`) and cross-account (`account: "all"`) search
- Nested mailbox traversal in `mail.list_accounts` (recursive, path-like names)
- Pagination with opt-in `offset` parameter on `mail.search` and `mail.flagged`
- Body truncation on `mail.read_message` (default 4000 chars, configurable via `maxBodyLength`)
- Test suite for mail tool logic (`tests/mail.test.ts`)

### Fixed
- `readMessage` and `saveAttachment` fallback now searches all mailboxes (not just Proton's All Mail)

## [0.3.2] - 2026-03-04

### Added
- Package directory with manifest
- Banner image in README

## [0.3.1] - 2026-03-02

### Changed
- Ship prebuilt universal binary (arm64 + x86_64) in npm package -- no Swift or Xcode required to install
- Postinstall now only codesigns the .app bundle instead of compiling Swift from source
- Updated MCP client configuration examples to use `npx @l22-io/orchard-mcp`

### Added
- GitHub Actions CI workflow (lint, build, test)
- SECURITY.md with GitHub private vulnerability reporting
- Issue template config (blank issues disabled, Discussions link)
- `scripts/prepublish.sh` for building universal binary at publish time

## [0.3.0] - 2026-03-01

### Added
- Files tools: `files.list`, `files.info`, `files.search`, `files.read`, `files.move`, `files.copy`, `files.create_folder`, `files.trash`
- `mail.save_attachment` tool for saving email attachments to disk
- Setup wizard (`orchard-mcp setup`) for guided first-run configuration
- .app bundle fallback for macOS Sequoia TCC permissions
- Automated test suite (tool registration + bridge contract)
- LICENSE (MIT)
- npm package scoped as `@l22-io/orchard-mcp`

### Changed
- Package name from `apple-mcp` to `@l22-io/orchard-mcp`
- `mail.read_message` now returns attachment metadata (name, MIME type, index)

### Fixed
- MIME type error handling in mail attachment operations
- POSIX file path concatenation in `saveAttachment`

## [0.2.0] - 2025-12-15

### Added
- Mail tools: `mail.list_accounts`, `mail.unread_summary`, `mail.search`, `mail.read_message`, `mail.flagged`, `mail.create_draft`
- Reminders tools: full CRUD (`list_lists`, `list_reminders`, `today`, `create_list`, `create_reminder`, `complete_reminder`, `delete_reminder`, `delete_list`)
- `system.doctor` diagnostic tool

## [0.1.0] - 2025-10-01

### Added
- Calendar tools: `calendar.list_calendars`, `calendar.list_events`, `calendar.today`, `calendar.search`
- Swift bridge architecture (TypeScript MCP server + native Swift CLI)
- EventKit integration for Calendar and Reminders
- AppleScript integration for Mail
