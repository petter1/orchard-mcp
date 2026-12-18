import ArgumentParser
import Foundation

@main
struct AppleBridge: AsyncParsableCommand {
    // Strip --output <path> from arguments before ArgumentParser sees them.
    // This allows any subcommand to write to a file instead of stdout,
    // needed for .app bundle mode on macOS Sequoia where stdout is not capturable.
    static func main() async {
        // Install before parsing so a SIGTERM during arg parsing (rare, but
        // possible if node tears us down before we finish startup) still
        // reaps any osascript spawned by a partial subcommand.
        OsascriptRunner.installSignalHandlers()

        var args = Array(CommandLine.arguments.dropFirst())
        // Reason: the TS bridge appends `--output <path>` as the last pair, so
        // only that pair is stripped; a user value that happens to read
        // "--output" earlier in the arguments stays a value.
        if args.count >= 2, args[args.count - 2] == "--output" {
            JSONOutput.outputPath = args[args.count - 1]
            args.removeLast(2)
        }
        do {
            var command = try Self.parseAsRoot(args)
            if var asyncCommand = command as? AsyncParsableCommand {
                try await asyncCommand.run()
            } else {
                try command.run()
            }
        } catch {
            Self.exit(withError: error)
        }
    }

    static let configuration = CommandConfiguration(
        commandName: "apple-bridge",
        abstract: "Native macOS bridge for Apple Calendar, Mail, Reminders, Numbers, Pages, and Keynote.",
        version: "0.6.5-fork.1",
        subcommands: [
            Calendars.self,
            Events.self,
            Search.self,
            EventCreate.self,
            EventUpdate.self,
            EventDelete.self,
            MailAccounts.self,
            MailUnread.self,
            MailSearchCmd.self,
            MailListMessages.self,
            MailMessage.self,
            MailFlagged.self,
            MailCreateDraft.self,
            MailSaveAttachment.self,
            MailExportMessage.self,
            MailMove.self,
            MailCreateMailbox.self,
            MailSetStatus.self,
            ReminderLists.self,
            RemindersCmd.self,
            RemindersToday.self,
            ReminderCreateList.self,
            ReminderCreate.self,
            ReminderComplete.self,
            ReminderUpdate.self,
            ReminderDelete.self,
            ReminderDeleteList.self,
            FileList.self,
            FileInfo.self,
            FileSearchCmd.self,
            FileRead.self,
            FileMove.self,
            FileCopy.self,
            FileCreateFolder.self,
            FileTrash.self,
            Doctor.self,
            // Numbers
            NumbersSearch.self,
            NumbersRead.self,
            NumbersWrite.self,
            NumbersCreate.self,
            NumbersListSheets.self,
            NumbersAddSheet.self,
            NumbersRemoveSheet.self,
            NumbersGetFormulas.self,
            NumbersExport.self,
            NumbersInfo.self,
            // Pages
            PagesSearch.self,
            PagesRead.self,
            PagesWrite.self,
            PagesCreate.self,
            PagesFindReplace.self,
            PagesInsertTable.self,
            PagesListSections.self,
            PagesExport.self,
            PagesInfo.self,
            // Keynote
            KeynoteSearch.self,
            KeynoteRead.self,
            KeynoteCreate.self,
            KeynoteAddSlide.self,
            KeynoteEditSlide.self,
            KeynoteRemoveSlide.self,
            KeynoteReorderSlides.self,
            KeynoteListSlides.self,
            KeynoteListThemes.self,
            KeynoteExport.self,
            KeynoteInfo.self,
            // Notes
            NotesListFolders.self,
            NotesListNotes.self,
            NotesSearchCmd.self,
            NotesRead.self,
            // Messages (read-only)
            MessagesListChats.self,
            MessagesReadChat.self,
            MessagesSearch.self,
            // Contacts
            ContactsListGroups.self,
            ContactsSearchCmd.self,
            ContactsRead.self,
            ContactsCreate.self,
            ContactsUpdate.self,
            ContactsNormalizePhones.self,
            ContactsSetPhoneLabels.self,
            ContactsGroupCreate.self,
            ContactsGroupRename.self,
            ContactsGroupDelete.self,
            ContactsList.self,
            ContactsGroupMembers.self,
            ContactsGroupAdd.self,
            ContactsGroupRemove.self,
        ]
    )
}

// MARK: - Calendar Subcommands

struct Calendars: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "List all calendars with account info."
    )

    func run() async throws {
        await CalendarBridge.listCalendars()
    }
}

struct Events: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "List events in a date range. Recurring events are expanded."
    )

    @Option(name: .long, parsing: .unconditional, help: "Start date (ISO 8601, e.g. 2026-02-17 or 2026-02-17T00:00:00Z)")
    var start: String

    @Option(name: .long, parsing: .unconditional, help: "End date (ISO 8601)")
    var end: String

    @Option(name: .long, parsing: .unconditional, help: "Filter by calendar ID (from 'calendars' subcommand)")
    var calendar: String?

    func run() async throws {
        await CalendarBridge.listEvents(startISO: start, endISO: end, calendarID: calendar)
    }
}

struct Search: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Search events by title, notes, or location within a date range."
    )

    @Argument(help: "Search query")
    var query: String

    @Option(name: .long, parsing: .unconditional, help: "Start date (ISO 8601)")
    var start: String

    @Option(name: .long, parsing: .unconditional, help: "End date (ISO 8601)")
    var end: String

    func run() async throws {
        await CalendarBridge.searchEvents(query: query, startISO: start, endISO: end)
    }
}

struct EventFieldOptions: ParsableArguments {
    @Option(name: .long, parsing: .unconditional, help: "Event title")
    var title: String?

    @Option(name: .long, parsing: .unconditional, help: "Start (ISO 8601; date only for all-day events)")
    var start: String?

    @Option(name: .long, parsing: .unconditional, help: "End (ISO 8601; for all-day events the last day, inclusive)")
    var end: String?

    @Option(name: .long, parsing: .unconditional, help: "All-day event (true/false)")
    var allDay: Bool?

    @Option(name: .long, parsing: .unconditional, help: "Location (empty string clears it)")
    var location: String?

    @Option(name: .long, parsing: .unconditional, help: "Notes (empty string clears them)")
    var notes: String?

    @Option(name: .long, parsing: .unconditional, help: "URL (empty string clears it)")
    var url: String?

    var fields: CalendarBridge.EventFields {
        CalendarBridge.EventFields(title: title, start: start, end: end, allDay: allDay, location: location, notes: notes, url: url)
    }
}

extension CalendarBridge.Span: ExpressibleByArgument {}
extension CalendarBridge.Recurrence.Frequency: ExpressibleByArgument {}

struct EventCreate: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "event-create",
        abstract: "Create a calendar event."
    )

    @Option(name: .long, parsing: .unconditional, help: "Calendar ID (default: the default calendar for new events)")
    var calendar: String?

    @OptionGroup var options: EventFieldOptions

    @Option(name: .long, parsing: .unconditional, help: "Repeat: daily, weekly, monthly or yearly")
    var `repeat`: CalendarBridge.Recurrence.Frequency?

    @Option(name: .long, parsing: .unconditional, help: "Repeat every N periods (default 1)")
    var repeatInterval: Int?

    @Option(name: .long, parsing: .unconditional, help: "Number of occurrences in total")
    var repeatCount: Int?

    @Option(name: .long, parsing: .unconditional, help: "Last day of the series (ISO 8601)")
    var repeatUntil: String?

    func run() async throws {
        let recurrence = `repeat`.map {
            CalendarBridge.Recurrence(frequency: $0, interval: repeatInterval, count: repeatCount, until: repeatUntil)
        }
        if recurrence == nil, repeatInterval != nil || repeatCount != nil || repeatUntil != nil {
            JSONOutput.error("--repeat-interval, --repeat-count and --repeat-until need --repeat.")
            return
        }
        await CalendarBridge.createEvent(calendarID: calendar, fields: options.fields, recurrence: recurrence)
    }
}

struct EventUpdate: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "event-update",
        abstract: "Update a calendar event or one occurrence of a series."
    )

    @Option(name: .long, parsing: .unconditional, help: "Event ID (from events)")
    var id: String

    @Option(name: .long, parsing: .unconditional, help: "Start of the occurrence to change (recurring events)")
    var occurrenceStart: String?

    @Option(name: .long, parsing: .unconditional, help: "thisEvent (default) or futureEvents")
    var span: CalendarBridge.Span = .thisEvent

    @OptionGroup var options: EventFieldOptions

    func run() async throws {
        await CalendarBridge.updateEvent(id: id, occurrenceISO: occurrenceStart, span: span, fields: options.fields)
    }
}

struct EventDelete: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "event-delete",
        abstract: "Delete a calendar event or one occurrence of a series."
    )

    @Option(name: .long, parsing: .unconditional, help: "Event ID (from events)")
    var id: String

    @Option(name: .long, parsing: .unconditional, help: "Start of the occurrence to delete (recurring events)")
    var occurrenceStart: String?

    @Option(name: .long, parsing: .unconditional, help: "thisEvent (default) or futureEvents")
    var span: CalendarBridge.Span = .thisEvent

    func run() async throws {
        await CalendarBridge.deleteEvent(id: id, occurrenceISO: occurrenceStart, span: span)
    }
}

// MARK: - Mail Subcommands

struct MailAccounts: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mail-accounts",
        abstract: "List all mail accounts with mailboxes and unread counts."
    )

    func run() async throws {
        MailBridge.listAccounts()
    }
}

struct MailUnread: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mail-unread",
        abstract: "Unread summary per account with recent message subjects."
    )

    @Option(name: .long, parsing: .unconditional, help: "Max unread messages to return per account (default: 10)")
    var limit: Int = 10

    func run() async throws {
        MailBridge.unreadSummary(limit: limit)
    }
}

struct MailSearchCmd: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mail-search",
        abstract: "Search messages by subject, sender, body, or all fields."
    )

    @Option(name: .long, parsing: .unconditional, help: "Search query (matches subject and sender)")
    var query: String

    @Option(name: .long, parsing: .unconditional, help: "Filter to specific account name")
    var account: String?

    @Option(name: .long, parsing: .unconditional, help: "Mailbox to search in (default: inbox)")
    var mailbox: String?

    @Option(name: .long, parsing: .unconditional, help: "Max results to return (default: 20)")
    var limit: Int = 20

    @Option(name: .long, parsing: .unconditional, help: "Fields to search: subject, sender, body, all (default: all)")
    var searchIn: String = "all"

    @Option(name: .long, parsing: .unconditional, help: "Number of results to skip for pagination")
    var offset: Int?

    func run() async throws {
        MailBridge.search(query: query, account: account, mailbox: mailbox, limit: limit, searchIn: searchIn, offset: offset)
    }
}

struct MailListMessages: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mail-list",
        abstract: "List messages of one mailbox with paging and a date window."
    )

    @Option(name: .long, parsing: .unconditional, help: "Mail account name")
    var account: String

    @Option(name: .long, parsing: .unconditional, help: "Mailbox name/path")
    var mailbox: String

    @Option(name: .long, parsing: .unconditional, help: "Only messages received at or after this ISO 8601 date/time")
    var since: String?

    @Option(name: .long, parsing: .unconditional, help: "Only messages received before this ISO 8601 date/time")
    var before: String?

    @Option(name: .long, parsing: .unconditional, help: "Max results (default: 50)")
    var limit: Int = 50

    @Option(name: .long, parsing: .unconditional, help: "Number of results to skip (default: 0)")
    var offset: Int = 0

    func run() async throws {
        let sinceDate: Date?
        let beforeDate: Date?
        do {
            sinceDate = try since.map(DateParsing.parseISO)
            beforeDate = try before.map(DateParsing.parseISO)
        } catch {
            JSONOutput.error("\(error)")
            return
        }
        MailBridge.listMessages(
            account: account, mailbox: mailbox,
            since: sinceDate, before: beforeDate,
            limit: max(1, min(limit, 200)), offset: max(0, offset)
        )
    }
}

struct MailMessage: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mail-message",
        abstract: "Get full message content by message ID."
    )

    @Option(name: .long, parsing: .unconditional, help: "Message ID (from mail-search or mail-unread)")
    var id: String

    @Option(name: .long, parsing: .unconditional, help: "Mail account name from the search/list result")
    var account: String?

    @Option(name: .long, parsing: .unconditional, help: "Mailbox name/path from the search/list result")
    var mailbox: String?

    @Option(name: .long, parsing: .unconditional, help: "Max body characters to return (default: 4000, 0 = unlimited)")
    var maxBodyLength: Int = 4000

    func run() async throws {
        MailBridge.readMessage(messageId: id, maxBodyLength: maxBodyLength, account: account, mailbox: mailbox)
    }
}

struct MailFlagged: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mail-flagged",
        abstract: "List flagged messages across all accounts."
    )

    @Option(name: .long, parsing: .unconditional, help: "Max results to return (default: 20)")
    var limit: Int = 20

    @Option(name: .long, parsing: .unconditional, help: "Number of results to skip for pagination")
    var offset: Int?

    func run() async throws {
        MailBridge.flagged(limit: limit, offset: offset)
    }
}

struct MailCreateDraft: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mail-create-draft",
        abstract: "Create a draft email in Mail.app."
    )

    @Option(name: .long, parsing: .unconditional, help: "Recipient email addresses (comma-separated)")
    var to: String

    @Option(name: .long, parsing: .unconditional, help: "CC email addresses (comma-separated)")
    var cc: String?

    @Option(name: .long, parsing: .unconditional, help: "BCC email addresses (comma-separated)")
    var bcc: String?

    @Option(name: .long, parsing: .unconditional, help: "Email subject")
    var subject: String

    @Option(name: .long, parsing: .unconditional, help: "Email body text")
    var body: String

    @Option(name: .long, parsing: .unconditional, help: "Sender email address (from mail-accounts)")
    var account: String?

    @Option(name: .long, parsing: .unconditionalSingleValue, help: "File to attach, under the home directory (repeat for several)")
    var attachment: [String] = []

    @Option(name: .long, parsing: .unconditional, help: "Keep the compose window open (default: true)")
    var openWindow: Bool = true

    func run() async throws {
        let toAddrs = to.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let ccAddrs = cc?.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let bccAddrs = bcc?.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        MailBridge.createDraft(to: toAddrs, cc: ccAddrs, bcc: bccAddrs, subject: subject, body: body, account: account, attachments: attachment, openWindow: openWindow)
    }
}

struct MailSaveAttachment: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mail-save-attachment",
        abstract: "Save a message attachment to disk."
    )

    @Option(name: .long, parsing: .unconditional, help: "Message ID (from mail-search or mail-unread)")
    var id: String

    @Option(name: .long, parsing: .unconditional, help: "Mail account name from the search/list result")
    var account: String?

    @Option(name: .long, parsing: .unconditional, help: "Mailbox name/path from the search/list result")
    var mailbox: String?

    @Option(name: .long, parsing: .unconditional, help: "Attachment index (0-based, from mail-message output)")
    var index: Int

    @Option(name: .long, parsing: .unconditional, help: "Output directory")
    var path: String = "~/Downloads"

    func run() async throws {
        MailBridge.saveAttachment(messageId: id, index: index, outputDir: path, account: account, mailbox: mailbox)
    }
}

struct MailExportMessage: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mail-export",
        abstract: "Export a message as .eml (raw source) or .pdf (rendered, remote content blocked)."
    )

    @Option(name: .long, parsing: .unconditionalSingleValue, help: "Message ID (from mail-search or mail-unread); repeat with --combine")
    var id: [String]

    @Option(name: .long, parsing: .unconditional, help: "Mail account name from the search/list result")
    var account: String

    @Option(name: .long, parsing: .unconditional, help: "Mailbox name/path from the search/list result")
    var mailbox: String

    @Option(name: .long, parsing: .unconditional, help: "Export format: eml or pdf")
    var format: String = "pdf"

    @Option(name: .long, parsing: .unconditional, help: "Output directory under the home directory")
    var path: String = "~/Downloads"

    @Flag(name: .long, help: "Combine all --id messages into one PDF, one message per new page")
    var combine = false

    func validate() throws {
        guard !id.isEmpty else { throw ValidationError("At least one --id is required.") }
        guard id.count <= 20 else { throw ValidationError("At most 20 --id values are allowed.") }
        if combine {
            guard format == "pdf" else { throw ValidationError("--combine works only with --format pdf.") }
        } else {
            guard id.count == 1 else { throw ValidationError("Several --id values need --combine.") }
        }
    }

    @MainActor
    func run() async throws {
        if combine {
            MailBridge.exportCombinedPDF(messageIds: id, account: account, mailbox: mailbox, outputDir: path)
        } else {
            MailBridge.exportMessage(messageId: id[0], account: account, mailbox: mailbox, format: format, outputDir: path)
        }
    }
}

struct MailMove: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mail-move",
        abstract: "Move messages by message ID to another mailbox."
    )

    @Option(name: .long, parsing: .unconditionalSingleValue, help: "Message ID (repeat for a batch)")
    var id: [String]

    @Option(name: .long, parsing: .unconditional, help: "Source mail account name")
    var account: String

    @Option(name: .long, parsing: .unconditional, help: "Source mailbox name/path")
    var mailbox: String

    @Option(name: .long, parsing: .unconditional, help: "Target mail account name (default: source account)")
    var targetAccount: String?

    @Option(name: .long, parsing: .unconditional, help: "Target mailbox name/path")
    var targetMailbox: String

    func validate() throws {
        guard !id.isEmpty else { throw ValidationError("At least one --id is required.") }
    }

    func run() async throws {
        MailBridge.moveMessages(
            messageIds: id,
            account: account,
            mailbox: mailbox,
            targetAccount: targetAccount ?? account,
            targetMailbox: targetMailbox
        )
    }
}

struct MailCreateMailbox: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mail-create-mailbox",
        abstract: "Create a mailbox (folder) in a mail account."
    )

    @Option(name: .long, parsing: .unconditional, help: "Mail account name")
    var account: String

    @Option(name: .long, parsing: .unconditional, help: "Mailbox name; use '/' for nested mailboxes")
    var name: String

    func run() async throws {
        MailBridge.createMailbox(account: account, name: name)
    }
}

struct MailSetStatus: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mail-set-status",
        abstract: "Set read and/or flagged status on messages by message ID."
    )

    @Option(name: .long, parsing: .unconditionalSingleValue, help: "Message ID (repeat for a batch)")
    var id: [String]

    @Option(name: .long, parsing: .unconditional, help: "Mail account name from the search/list result")
    var account: String

    @Option(name: .long, parsing: .unconditional, help: "Mailbox name/path from the search/list result")
    var mailbox: String

    @Option(name: .long, parsing: .unconditional, help: "Set read status (true/false)")
    var read: Bool?

    @Option(name: .long, parsing: .unconditional, help: "Set flagged status (true/false)")
    var flagged: Bool?

    func validate() throws {
        guard !id.isEmpty else { throw ValidationError("At least one --id is required.") }
        guard read != nil || flagged != nil else { throw ValidationError("Pass --read and/or --flagged.") }
    }

    func run() async throws {
        MailBridge.setStatus(messageIds: id, account: account, mailbox: mailbox, read: read, flagged: flagged)
    }
}

// MARK: - Reminders Subcommands

struct ReminderLists: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "reminder-lists",
        abstract: "List all reminder lists with account and color."
    )

    func run() async throws {
        await RemindersBridge.listLists()
    }
}

struct RemindersCmd: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "reminders",
        abstract: "List reminders with optional filters."
    )

    @Option(name: .long, parsing: .unconditional, help: "Filter to a specific list name")
    var list: String?

    @Option(name: .long, parsing: .unconditional, help: "Filter: incomplete (default), completed, overdue, dueToday, all")
    var filter: String = "incomplete"

    @Option(name: .long, parsing: .unconditional, help: "Max reminders to return (default: 50)")
    var limit: Int = 50

    func run() async throws {
        await RemindersBridge.listReminders(listName: list, filter: filter, limit: limit)
    }
}

struct RemindersToday: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "reminders-today",
        abstract: "Incomplete reminders due today plus overdue across all lists."
    )

    func run() async throws {
        await RemindersBridge.today()
    }
}

struct ReminderCreateList: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "reminder-create-list",
        abstract: "Create a new reminder list."
    )

    @Option(name: .long, parsing: .unconditional, help: "Name for the new list")
    var name: String

    func run() async throws {
        await RemindersBridge.createList(name: name)
    }
}

struct ReminderCreate: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "reminder-create",
        abstract: "Create a new reminder in a list."
    )

    @Option(name: .long, parsing: .unconditional, help: "List name to add the reminder to")
    var list: String

    @Option(name: .long, parsing: .unconditional, help: "Reminder title")
    var title: String

    @Option(name: .long, parsing: .unconditional, help: "Due date (ISO 8601, e.g. 2026-02-18 or 2026-02-18T10:00:00Z)")
    var due: String?

    @Option(name: .long, parsing: .unconditional, help: "Priority: 0=none, 1=high, 5=medium, 9=low (default: 0)")
    var priority: Int = 0

    @Option(name: .long, parsing: .unconditional, help: "Notes for the reminder")
    var notes: String?

    func run() async throws {
        await RemindersBridge.createReminder(listName: list, title: title, dueDate: due, priority: priority, notes: notes)
    }
}

struct ReminderUpdate: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "reminder-update",
        abstract: "Change title, due date, notes, priority, list, or completion of a reminder."
    )

    @Option(name: .long, parsing: .unconditional, help: "Reminder ID")
    var id: String

    @Option(name: .long, parsing: .unconditional, help: "New title")
    var title: String?

    @Option(name: .long, parsing: .unconditional, help: "Due date (ISO 8601; date only = no time; empty clears)")
    var dueDate: String?

    @Option(name: .long, parsing: .unconditional, help: "Notes (empty clears)")
    var notes: String?

    @Option(name: .long, parsing: .unconditional, help: "Priority 0-9 (0 = none, 1 = high, 5 = medium, 9 = low)")
    var priority: Int?

    @Option(name: .long, parsing: .unconditional, help: "Move to the reminder list with this name")
    var list: String?

    @Option(name: .long, parsing: .unconditional, help: "Completed (true/false)")
    var completed: Bool?

    func validate() throws {
        if title == nil && dueDate == nil && notes == nil && priority == nil && list == nil && completed == nil {
            throw ValidationError("Pass at least one field to change.")
        }
    }

    func run() async throws {
        await RemindersBridge.updateReminder(id: id, changes: .init(
            title: title, dueDate: dueDate, notes: notes, priority: priority, listName: list, completed: completed
        ))
    }
}

struct ReminderComplete: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "reminder-complete",
        abstract: "Mark a reminder as completed."
    )

    @Option(name: .long, parsing: .unconditional, help: "Reminder ID (from reminders command output)")
    var id: String

    func run() async throws {
        await RemindersBridge.completeReminder(id: id)
    }
}

struct ReminderDelete: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "reminder-delete",
        abstract: "Delete a reminder."
    )

    @Option(name: .long, parsing: .unconditional, help: "Reminder ID (from reminders command output)")
    var id: String

    func run() async throws {
        await RemindersBridge.deleteReminder(id: id)
    }
}

struct ReminderDeleteList: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "reminder-delete-list",
        abstract: "Delete a reminder list."
    )

    @Option(name: .long, parsing: .unconditional, help: "List ID (from reminder-lists command output)")
    var id: String

    @Flag(name: .long, help: "Delete even if the list has reminders")
    var force: Bool = false

    func run() async throws {
        await RemindersBridge.deleteList(id: id, force: force)
    }
}

// MARK: - Files & Folders Subcommands

struct FileList: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "file-list",
        abstract: "List directory contents with metadata."
    )

    @Option(name: .long, parsing: .unconditional, help: "Directory path (relative to ~ or absolute)")
    var path: String = "."

    @Flag(name: .long, help: "List recursively")
    var recursive: Bool = false

    @Option(name: .long, parsing: .unconditional, help: "Max recursion depth (default: 3)")
    var depth: Int = 3

    func run() throws {
        FilesBridge.list(path: path, recursive: recursive, depth: depth)
    }
}

struct FileInfo: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "file-info",
        abstract: "Get detailed file or folder metadata."
    )

    @Option(name: .long, parsing: .unconditional, help: "File path (relative to ~ or absolute)")
    var path: String

    func run() throws {
        FilesBridge.info(path: path)
    }
}

struct FileSearchCmd: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "file-search",
        abstract: "Search files using Spotlight."
    )

    @Option(name: .long, parsing: .unconditional, help: "Search query (Spotlight syntax)")
    var query: String

    @Option(name: .long, parsing: .unconditional, help: "Filter by kind: folder, image, pdf, document, audio, video, presentation, spreadsheet")
    var kind: String?

    @Option(name: .long, parsing: .unconditional, help: "Search scope directory (relative to ~ or absolute)")
    var scope: String?

    func run() throws {
        FilesBridge.search(query: query, kind: kind, scope: scope)
    }
}

struct FileRead: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "file-read",
        abstract: "Read and extract text from a file."
    )

    @Option(name: .long, parsing: .unconditional, help: "File path (relative to ~ or absolute)")
    var path: String

    func run() throws {
        FilesBridge.read(path: path)
    }
}

struct FileMove: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "file-move",
        abstract: "Move or rename files and folders."
    )

    @Option(name: .long, parsing: .unconditional, help: "JSON array of {\"source\": \"...\", \"destination\": \"...\"} pairs")
    var items: String

    func run() throws {
        FilesBridge.move(itemsJSON: items)
    }
}

struct FileCopy: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "file-copy",
        abstract: "Copy a file or folder."
    )

    @Option(name: .long, parsing: .unconditional, help: "Source path")
    var source: String

    @Option(name: .long, parsing: .unconditional, help: "Destination path")
    var dest: String

    func run() throws {
        FilesBridge.copy(source: source, destination: dest)
    }
}

struct FileCreateFolder: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "file-create-folder",
        abstract: "Create a directory with intermediate directories."
    )

    @Option(name: .long, parsing: .unconditional, help: "Directory path to create")
    var path: String

    func run() throws {
        FilesBridge.createFolder(path: path)
    }
}

struct FileTrash: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "file-trash",
        abstract: "Move a file or folder to Trash."
    )

    @Option(name: .long, parsing: .unconditional, help: "File or folder path to trash")
    var path: String

    func run() throws {
        FilesBridge.trash(path: path)
    }
}

// MARK: - Doctor

struct Doctor: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Check permissions and list accessible resources."
    )

    func run() async throws {
        await DoctorBridge.run()
    }
}

// MARK: - Numbers Subcommands

struct NumbersSearch: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "numbers-search", abstract: "Search for Numbers spreadsheets using Spotlight.")
    @Option(name: .long, parsing: .unconditional, help: "Search query") var query: String
    @Option(name: .long, parsing: .unconditional, help: "Max results (default: 20)") var limit: Int = 20
    func run() throws { NumbersBridge.search(query: query, limit: limit) }
}

struct NumbersRead: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "numbers-read", abstract: "Read cell data from a Numbers spreadsheet as JSON.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .numbers file") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Sheet name (default: first sheet)") var sheet: String?
    @Option(name: .long, parsing: .unconditional, help: "Table name (default: first table)") var table: String?
    @Option(name: .long, parsing: .unconditional, help: "Cell range in A1 notation (e.g. A1:C10)") var range: String?
    func run() throws { NumbersBridge.read(file: file, sheet: sheet, table: table, range: range) }
}

struct NumbersWrite: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "numbers-write", abstract: "Write data to cells in a Numbers spreadsheet.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .numbers file") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Sheet name (default: first sheet)") var sheet: String?
    @Option(name: .long, parsing: .unconditional, help: "Table name (default: first table)") var table: String?
    @Option(name: .long, parsing: .unconditional, help: "Starting cell in A1 notation (e.g. A1)") var range: String?
    @Option(name: .long, parsing: .unconditional, help: "JSON array of arrays with cell data") var data: String
    func run() throws { NumbersBridge.write(file: file, sheet: sheet, table: table, range: range, dataJSON: data) }
}

struct NumbersCreate: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "numbers-create", abstract: "Create a new Numbers spreadsheet.")
    @Option(name: .long, parsing: .unconditional, help: "Output file path") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Initial data as JSON array of arrays") var data: String?
    @Option(name: .long, parsing: .unconditional, help: "Template name") var template: String?
    func run() throws { NumbersBridge.create(file: file, dataJSON: data, template: template) }
}

struct NumbersListSheets: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "numbers-list-sheets", abstract: "List all sheets and tables in a Numbers document.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .numbers file") var file: String
    func run() throws { NumbersBridge.listSheets(file: file) }
}

struct NumbersAddSheet: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "numbers-add-sheet", abstract: "Add a new sheet to a Numbers document.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .numbers file") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Name for the new sheet") var name: String
    func run() throws { NumbersBridge.addSheet(file: file, name: name) }
}

struct NumbersRemoveSheet: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "numbers-remove-sheet", abstract: "Remove a sheet from a Numbers document.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .numbers file") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Sheet name to remove") var name: String
    func run() throws { NumbersBridge.removeSheet(file: file, name: name) }
}

struct NumbersGetFormulas: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "numbers-get-formulas", abstract: "Read formulas from cells in a Numbers spreadsheet.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .numbers file") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Sheet name (default: first sheet)") var sheet: String?
    @Option(name: .long, parsing: .unconditional, help: "Table name (default: first table)") var table: String?
    @Option(name: .long, parsing: .unconditional, help: "Cell range in A1 notation") var range: String?
    func run() throws { NumbersBridge.getFormulas(file: file, sheet: sheet, table: table, range: range) }
}

struct NumbersExport: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "numbers-export", abstract: "Export a Numbers spreadsheet to CSV, PDF, or Excel.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .numbers file") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Export format: csv, pdf, xlsx") var format: String
    @Option(name: .long, parsing: .unconditional, help: "Output file path (default: same name with new extension)") var dest: String?
    func run() throws { NumbersBridge.export(file: file, format: format, dest: dest) }
}

struct NumbersInfo: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "numbers-info", abstract: "Get metadata about a Numbers spreadsheet.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .numbers file") var file: String
    func run() throws { NumbersBridge.info(file: file) }
}

// MARK: - Pages Subcommands

struct PagesSearch: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "pages-search", abstract: "Search for Pages documents using Spotlight.")
    @Option(name: .long, parsing: .unconditional, help: "Search query") var query: String
    @Option(name: .long, parsing: .unconditional, help: "Max results (default: 20)") var limit: Int = 20
    func run() throws { PagesBridge.search(query: query, limit: limit) }
}

struct PagesRead: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "pages-read", abstract: "Read body text from a Pages document.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .pages file") var file: String
    func run() throws { PagesBridge.read(file: file) }
}

struct PagesWrite: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "pages-write", abstract: "Set the body text of a Pages document.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .pages file") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Text to write") var text: String
    func run() throws { PagesBridge.write(file: file, text: text) }
}

struct PagesCreate: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "pages-create", abstract: "Create a new Pages document.")
    @Option(name: .long, parsing: .unconditional, help: "Output file path") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Initial body text") var text: String?
    @Option(name: .long, parsing: .unconditional, help: "Template name") var template: String?
    func run() throws { PagesBridge.create(file: file, text: text, template: template) }
}

struct PagesFindReplace: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "pages-find-replace", abstract: "Find and replace text in a Pages document.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .pages file") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Text to find") var find: String
    @Option(name: .long, parsing: .unconditional, help: "Replacement text") var replace: String
    @Flag(name: .long, help: "Replace all occurrences") var all: Bool = false
    func run() throws { PagesBridge.findReplace(file: file, find: find, replace: replace, all: all) }
}

struct PagesInsertTable: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "pages-insert-table", abstract: "Insert a table into a Pages document.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .pages file") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Table data as JSON array of arrays") var data: String
    func run() throws { PagesBridge.insertTable(file: file, dataJSON: data) }
}

struct PagesListSections: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "pages-list-sections", abstract: "List sections in a Pages document with previews.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .pages file") var file: String
    func run() throws { PagesBridge.listSections(file: file) }
}

struct PagesExport: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "pages-export", abstract: "Export a Pages document to PDF, Word, TXT, or EPUB.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .pages file") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Export format: pdf, docx, txt, epub") var format: String
    @Option(name: .long, parsing: .unconditional, help: "Output file path (default: same name with new extension)") var dest: String?
    func run() throws { PagesBridge.export(file: file, format: format, dest: dest) }
}

struct PagesInfo: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "pages-info", abstract: "Get metadata about a Pages document.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .pages file") var file: String
    func run() throws { PagesBridge.info(file: file) }
}

// MARK: - Keynote Subcommands

struct KeynoteSearch: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "keynote-search", abstract: "Search for Keynote presentations using Spotlight.")
    @Option(name: .long, parsing: .unconditional, help: "Search query") var query: String
    @Option(name: .long, parsing: .unconditional, help: "Max results (default: 20)") var limit: Int = 20
    func run() throws { KeynoteBridge.search(query: query, limit: limit) }
}

struct KeynoteRead: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "keynote-read", abstract: "Read slide content from a Keynote presentation.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .key file") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Slide index (1-based, omit to read all)") var slide: Int?
    func run() throws { KeynoteBridge.read(file: file, slideIndex: slide) }
}

struct KeynoteCreate: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "keynote-create", abstract: "Create a new Keynote presentation.")
    @Option(name: .long, parsing: .unconditional, help: "Output file path") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Theme name") var theme: String?
    func run() throws { KeynoteBridge.create(file: file, theme: theme) }
}

struct KeynoteAddSlide: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "keynote-add-slide", abstract: "Add a slide to a Keynote presentation.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .key file") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Slide layout name") var layout: String?
    @Option(name: .long, parsing: .unconditional, help: "Slide title") var title: String?
    @Option(name: .long, parsing: .unconditional, help: "Slide body text") var body: String?
    @Option(name: .long, parsing: .unconditional, help: "Presenter notes") var notes: String?
    @Option(name: .long, parsing: .unconditional, help: "Insert after this slide index (1-based)") var position: Int?
    func run() throws { KeynoteBridge.addSlide(file: file, layout: layout, title: title, body: body, notes: notes, position: position) }
}

struct KeynoteEditSlide: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "keynote-edit-slide", abstract: "Edit an existing slide in a Keynote presentation.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .key file") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Slide index (1-based)") var slide: Int
    @Option(name: .long, parsing: .unconditional, help: "New title text") var title: String?
    @Option(name: .long, parsing: .unconditional, help: "New body text") var body: String?
    @Option(name: .long, parsing: .unconditional, help: "New presenter notes") var notes: String?
    func run() throws { KeynoteBridge.editSlide(file: file, slideIndex: slide, title: title, body: body, notes: notes) }
}

struct KeynoteRemoveSlide: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "keynote-remove-slide", abstract: "Remove a slide from a Keynote presentation.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .key file") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Slide index to remove (1-based)") var slide: Int
    func run() throws { KeynoteBridge.removeSlide(file: file, slideIndex: slide) }
}

struct KeynoteReorderSlides: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "keynote-reorder-slides", abstract: "Move a slide to a new position.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .key file") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Current slide index (1-based)") var from: Int
    @Option(name: .long, parsing: .unconditional, help: "Target slide index (1-based)") var to: Int
    func run() throws { KeynoteBridge.reorderSlides(file: file, from: from, to: to) }
}

struct KeynoteListSlides: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "keynote-list-slides", abstract: "List all slides in a Keynote presentation.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .key file") var file: String
    func run() throws { KeynoteBridge.read(file: file, slideIndex: nil) }
}

struct KeynoteListThemes: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "keynote-list-themes", abstract: "List all available Keynote themes.")
    func run() throws { KeynoteBridge.listThemes() }
}

struct KeynoteExport: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "keynote-export", abstract: "Export a Keynote presentation to PDF, PowerPoint, PNG, or JPEG.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .key file") var file: String
    @Option(name: .long, parsing: .unconditional, help: "Export format: pdf, pptx, png, jpeg") var format: String
    @Option(name: .long, parsing: .unconditional, help: "Output file or directory path") var dest: String?
    @Option(name: .long, parsing: .unconditional, help: "Export only this slide index (1-based, for image formats)") var slide: Int?
    func run() throws { KeynoteBridge.export(file: file, format: format, dest: dest, slideIndex: slide) }
}

struct KeynoteInfo: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "keynote-info", abstract: "Get metadata about a Keynote presentation.")
    @Option(name: .long, parsing: .unconditional, help: "Path to .key file") var file: String
    func run() throws { KeynoteBridge.info(file: file) }
}

// MARK: - Notes Subcommands

struct NotesListFolders: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "notes-folders", abstract: "List all Notes folders grouped by account.")
    func run() throws { NotesBridge.listFolders() }
}

struct NotesListNotes: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "notes-list", abstract: "List notes, optionally filtered by folder and account.")
    @Option(name: .long, parsing: .unconditional, help: "Folder name") var folder: String?
    @Option(name: .long, parsing: .unconditional, help: "Account name (required when folder is ambiguous)") var account: String?
    @Option(name: .long, parsing: .unconditional, help: "Max results (default: 50)") var limit: Int = 50
    func run() throws { NotesBridge.listNotes(folder: folder, account: account, limit: limit) }
}

struct NotesSearchCmd: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "notes-search", abstract: "Search notes by title, body, or both.")
    @Option(name: .long, parsing: .unconditional, help: "Search query") var query: String
    @Option(name: .long, parsing: .unconditional, help: "Fields to search: title, body, all (default: all)") var searchIn: String = "all"
    @Option(name: .long, parsing: .unconditional, help: "Max results (default: 20)") var limit: Int = 20
    func run() throws { NotesBridge.search(query: query, limit: limit, searchIn: searchIn) }
}

struct NotesRead: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "notes-read", abstract: "Read a note's full content by ID.")
    @Option(name: .long, parsing: .unconditional, help: "Note ID (from notes-list or notes-search)") var id: String
    @Option(name: .long, parsing: .unconditional, help: "Max body characters (default: 8000, 0 = unlimited)") var maxBodyLength: Int = 8000
    func run() throws { NotesBridge.readNote(id: id, maxBodyLength: maxBodyLength) }
}

// MARK: - Messages Subcommands (read-only)

struct MessagesListChats: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "messages-chats",
        abstract: "List Messages conversations, most recent first (read-only)."
    )
    @Option(name: .long, parsing: .unconditional, help: "Max chats (1-100, default 20)") var limit: Int = 20
    @Option(name: .long, parsing: .unconditional, help: "Chats to skip (default 0)") var offset: Int = 0
    @Flag(name: .long, help: "Only chats with unread incoming messages") var unreadOnly = false
    func run() throws { MessagesBridge.listChats(limit: limit, offset: offset, unreadOnly: unreadOnly) }
}

struct MessagesReadChat: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "messages-read",
        abstract: "Read the newest messages of one conversation (read-only)."
    )
    @Option(name: .long, parsing: .unconditional, help: "Chat ID from messages-chats") var chat: Int64
    @Option(name: .long, parsing: .unconditional, help: "Max messages (1-200, default 50)") var limit: Int = 50
    @Option(name: .long, parsing: .unconditional, help: "Only messages before this ISO 8601 date (paging)") var before: String?
    @Option(name: .long, parsing: .unconditional, help: "Only messages from this ISO 8601 date on") var since: String?
    @Option(name: .long, parsing: .unconditional, help: "Max characters per message (50-10000, default 1000)") var maxLength: Int = 1000
    func run() throws { MessagesBridge.readChat(chatId: chat, limit: limit, before: before, since: since, maxLength: maxLength) }
}

struct MessagesSearch: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "messages-search",
        abstract: "Search message text, newest first (read-only)."
    )
    @Option(name: .long, parsing: .unconditional, help: "Text to find (case and accent insensitive)") var query: String
    @Option(name: .long, parsing: .unconditional, help: "Limit to one chat ID") var chat: Int64?
    @Option(name: .long, parsing: .unconditional, help: "Only messages from this ISO 8601 date on") var since: String?
    @Option(name: .long, parsing: .unconditional, help: "Only messages before this ISO 8601 date") var before: String?
    @Option(name: .long, parsing: .unconditional, help: "Max hits (1-50, default 20)") var limit: Int = 20
    func run() throws { MessagesBridge.search(query: query, chatId: chat, since: since, before: before, limit: limit) }
}

// MARK: - Contacts Subcommands

struct ContactsListGroups: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "contacts-groups", abstract: "List all contact groups with member counts.")
    func run() async throws { await ContactsBridge.listGroups() }
}

struct ContactsSearchCmd: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "contacts-search", abstract: "Search contacts by name, email, or phone.")
    @Option(name: .long, parsing: .unconditional, help: "Search query") var query: String
    @Option(name: .long, parsing: .unconditional, help: "Max results (default: 20)") var limit: Int = 20
    func run() async throws { await ContactsBridge.search(query: query, limit: limit) }
}

struct ContactsRead: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "contacts-read", abstract: "Read a contact's full details by ID.")
    @Option(name: .long, parsing: .unconditional, help: "Contact ID (from contacts-search)") var id: String
    func run() async throws { await ContactsBridge.readContact(id: id) }
}

struct ContactsCreate: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "contacts-create", abstract: "Create a contact in the default account.")
    @Option(name: .long, parsing: .unconditional, help: "JSON object with fields (givenName, familyName, organization, addPhones, …)") var changes: String
    @Option(name: .customLong("group"), parsing: .unconditionalSingleValue, help: "Group ID to add the contact to (repeatable)") var groups: [String] = []
    func run() async throws { await ContactsBridge.createContact(changesJSON: changes, groupIds: groups) }
}

struct ContactsUpdate: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "contacts-update", abstract: "Change fields of a contact; returns the previous values.")
    @Option(name: .long, parsing: .unconditional, help: "Contact ID") var id: String
    @Option(name: .long, parsing: .unconditional, help: "JSON object with the fields to change") var changes: String
    func run() async throws { await ContactsBridge.updateContact(id: id, changesJSON: changes) }
}

struct ContactsNormalizePhones: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "contacts-normalize-phones", abstract: "Rewrite national phone numbers in international form (preview unless --apply).")
    @Option(name: .long, parsing: .unconditional, help: "Country code for numbers starting with 0 (default 41)") var countryCode: String = "41"
    @Option(name: .long, parsing: .unconditional, help: "Only contacts in this group") var group: String?
    @Option(name: .customLong("contact"), parsing: .unconditionalSingleValue, help: "Only this contact (repeatable)") var contacts: [String] = []
    @Flag(name: .long, help: "Save the changes; without it only a preview is returned") var apply: Bool = false
    func run() async throws { await ContactsBridge.normalizePhones(countryCode: countryCode, groupId: group, contactIds: contacts, apply: apply) }
}

struct ContactsSetPhoneLabels: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "contacts-set-phone-labels", abstract: "Set the labels of existing phone numbers (preview unless --apply).")
    @Option(name: .long, parsing: .unconditional, help: "JSON array [{contactId, phones: [{value, label}]}]") var changes: String
    @Flag(name: .long, help: "Save the changes; without it only a preview is returned") var apply: Bool = false
    func run() async throws { await ContactsBridge.setPhoneLabels(changesJSON: changes, apply: apply) }
}

struct ContactsGroupCreate: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "contacts-group-create", abstract: "Create a contact group.")
    @Option(name: .long, parsing: .unconditional, help: "Group name") var name: String
    func run() async throws { await ContactsBridge.createGroup(name: name) }
}

struct ContactsGroupRename: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "contacts-group-rename", abstract: "Rename a contact group.")
    @Option(name: .long, parsing: .unconditional, help: "Group ID") var id: String
    @Option(name: .long, parsing: .unconditional, help: "New name") var name: String
    func run() async throws { await ContactsBridge.renameGroup(id: id, name: name) }
}

struct ContactsGroupDelete: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "contacts-group-delete", abstract: "Delete a contact group (its contacts stay).")
    @Option(name: .long, parsing: .unconditional, help: "Group ID") var id: String
    @Flag(name: .long, help: "Delete even if the group has members") var force: Bool = false
    func run() async throws { await ContactsBridge.deleteGroup(id: id, force: force) }
}

struct ContactsList: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "contacts-list", abstract: "List all contacts sorted by name, with paging.")
    @Option(name: .long, parsing: .unconditional, help: "Max contacts (1-500, default 100)") var limit: Int = 100
    @Option(name: .long, parsing: .unconditional, help: "Contacts to skip (default 0)") var offset: Int = 0
    func run() async throws {
        await ContactsBridge.listContacts(groupId: nil, limit: min(max(limit, 1), 500), offset: max(offset, 0))
    }
}

struct ContactsGroupMembers: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "contacts-group-members", abstract: "List the contacts in a group.")
    @Option(name: .long, parsing: .unconditional, help: "Group ID") var id: String
    @Option(name: .long, parsing: .unconditional, help: "Max contacts (1-200, default 50)") var limit: Int = 50
    @Option(name: .long, parsing: .unconditional, help: "Contacts to skip (default 0)") var offset: Int = 0
    func run() async throws {
        await ContactsBridge.listContacts(groupId: id, limit: min(max(limit, 1), 200), offset: max(offset, 0))
    }
}

struct ContactsGroupAdd: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "contacts-group-add", abstract: "Add contacts to a group.")
    @Option(name: .long, parsing: .unconditional, help: "Group ID") var id: String
    @Option(name: .customLong("contact"), parsing: .unconditionalSingleValue, help: "Contact ID (repeatable, up to 100)") var contacts: [String]
    func run() async throws { await ContactsBridge.changeMembership(groupId: id, contactIds: contacts, add: true) }
}

struct ContactsGroupRemove: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "contacts-group-remove", abstract: "Remove contacts from a group (the contacts stay).")
    @Option(name: .long, parsing: .unconditional, help: "Group ID") var id: String
    @Option(name: .customLong("contact"), parsing: .unconditionalSingleValue, help: "Contact ID (repeatable, up to 100)") var contacts: [String]
    func run() async throws { await ContactsBridge.changeMembership(groupId: id, contactIds: contacts, add: false) }
}
