import Contacts
import Foundation

/// Field changes for contacts-create and contacts-update, passed as JSON.
/// Absent fields stay as they are; an empty string clears a text field.
struct ContactChanges: Decodable {
    struct Labeled: Decodable {
        let value: String
        let label: String?
    }

    var givenName: String?
    var middleName: String?
    var familyName: String?
    var nickname: String?
    var organization: String?
    var department: String?
    var jobTitle: String?
    /// YYYY-MM-DD, --MM-DD (no year) or "" to clear.
    var birthday: String?
    var addPhones: [Labeled]?
    var removePhones: [String]?
    var addEmails: [Labeled]?
    var removeEmails: [String]?
    var addUrls: [Labeled]?
    var removeUrls: [String]?
}

extension ContactsBridge {
    static let maxGroupBatch = 100
    static let maxNormalizeChanges = 500

    private static let deniedMessage = "Contacts access denied. Grant access in System Settings > Privacy & Security > Contacts."

    // MARK: - Contacts

    static func createContact(changesJSON: String, groupIds: [String]) async {
        guard await requestAccess() else { return JSONOutput.error(deniedMessage) }
        guard let changes = decodeChanges(changesJSON) else { return }
        guard [changes.givenName, changes.familyName, changes.organization].contains(where: { !($0 ?? "").isEmpty }) else {
            return JSONOutput.error("A new contact needs a given name, family name, or organization.")
        }
        if let message = removalsInCreate(changes) { return JSONOutput.error(message) }
        let contact = CNMutableContact()
        if let message = apply(changes, to: contact) { return JSONOutput.error(message) }

        let groups: [CNGroup]
        do { groups = try resolveGroups(groupIds) } catch { return JSONOutput.error(error.localizedDescription) }

        let request = CNSaveRequest()
        request.add(contact, toContainerWithIdentifier: nil)
        for group in groups { request.addMember(contact, to: group) }
        do {
            try store.execute(request)
        } catch {
            return JSONOutput.error("Failed to create contact: \(error.localizedDescription)")
        }
        var result = fullDetail(for: contact)
        result["groups"] = groups.map { ["id": $0.identifier, "name": $0.name] }
        JSONOutput.success(result)
    }

    static func updateContact(id: String, changesJSON: String) async {
        let deadline = ContactsWriteDeadline()
        guard await requestAccess() else { return JSONOutput.error(deniedMessage) }
        guard let changes = decodeChanges(changesJSON) else { return }
        let existing: CNContact
        do {
            existing = try store.unifiedContact(withIdentifier: id, keysToFetch: defaultKeys)
        } catch {
            return JSONOutput.error("Contact not found: \(id)")
        }
        let before = fullDetail(for: existing)
        guard let contact = existing.mutableCopy() as? CNMutableContact else {
            return JSONOutput.error("Contact cannot be edited: \(id)")
        }
        if let message = apply(changes, to: contact) { return JSONOutput.error(message) }

        guard deadline.mayStart else {
            return JSONOutput.error("Not saved (timeBudget): the time budget was used up before saving. Call again.")
        }
        let request = CNSaveRequest()
        request.update(contact)
        var viaContactsApp = false
        do {
            try store.execute(request)
        } catch {
            // Reason: a contact with a note fails with Cocoa error 134092 (see
            // saveUpdates); the Contacts app can save it.
            let ns = error as NSError
            if let reason = updateViaContactsApp(existing: existing, changed: contact, deadline: deadline) {
                return JSONOutput.error("Failed to update contact: \(ns.localizedDescription) (\(ns.domain) \(ns.code)); Contacts app: \(reason)")
            }
            viaContactsApp = true
        }
        let after = fullDetail(for: contact)
        // Reason: the previous values let the caller undo the change by hand;
        // Contacts has no undo for framework writes.
        var previous: [String: Any] = [:]
        // Reason: a field can be new (birthday set on a contact without one),
        // so look at the keys of both sides; "" marks a field that was empty.
        for key in Set(before.keys).union(after.keys) where key != "id" {
            if !isEqual(before[key], after[key]) { previous[key] = before[key] ?? "" }
        }
        JSONOutput.success(["contact": after, "previous": previous, "changedFields": previous.keys.sorted(),
                            "viaContactsApp": viaContactsApp])
    }

    /// Write the difference between `existing` and `changed` through the
    /// Contacts app, then read the contact back. Nil when the stored contact
    /// matches `changed` in every field update_contact can touch, else why not.
    private static func updateViaContactsApp(existing: CNContact, changed: CNMutableContact, deadline: ContactsWriteDeadline) -> String? {
        let id = existing.identifier
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789:-")
        guard id.unicodeScalars.allSatisfy(safe.contains) else { return "unexpected contact ID" }
        let lit = appleScriptLiteral
        var lines: [String] = []
        let texts: [(String, String, String)] = [
            ("first name", existing.givenName, changed.givenName),
            ("middle name", existing.middleName, changed.middleName),
            ("last name", existing.familyName, changed.familyName),
            ("nickname", existing.nickname, changed.nickname),
            ("organization", existing.organizationName, changed.organizationName),
            ("department", existing.departmentName, changed.departmentName),
            ("job title", existing.jobTitle, changed.jobTitle),
        ]
        for (property, old, new) in texts where old != new {
            lines.append("set \(property) of p to \(lit(new))")
        }
        if existing.birthday != changed.birthday {
            if let b = changed.birthday, let month = b.month, let day = b.day {
                // Reason: the Contacts app stores a birthday without year as 1604.
                let year = (b.year == nil || b.year == NSDateComponentUndefined) ? 1604 : b.year!
                lines += ["set d to current date", "set day of d to 1", "set year of d to \(year)",
                          "set month of d to \(month)", "set day of d to \(day)", "set time of d to 43200",
                          "set birth date of p to d"]
            } else {
                lines.append("delete birth date of p")
            }
        }
        func diff<T>(_ kind: String, _ old: [CNLabeledValue<T>], _ new: [CNLabeledValue<T>], _ text: (T) -> String) {
            let oldIds = Set(old.map(\.identifier)), newIds = Set(new.map(\.identifier))
            for entry in old where !newIds.contains(entry.identifier) {
                lines.append("delete (every \(kind) of p whose value is \(lit(text(entry.value))))")
            }
            for entry in new where !oldIds.contains(entry.identifier) {
                lines.append("make new \(kind) at end of \(kind)s of p with properties {label:\(lit(entry.label ?? "")), value:\(lit(text(entry.value)))}")
            }
        }
        diff("phone", existing.phoneNumbers, changed.phoneNumbers) { $0.stringValue }
        diff("email", existing.emailAddresses, changed.emailAddresses) { $0 as String }
        diff("url", existing.urlAddresses, changed.urlAddresses) { $0 as String }
        guard !lines.isEmpty else { return "nothing to change" }
        let script = """
        tell application "Contacts"
        set p to person id "\(id)"
        \(lines.joined(separator: "\n"))
        save
        end tell
        """
        let run = runInContactsApp(script, deadline: deadline)
        // Reason: read back also after a timeout or error; the Contacts app
        // may have saved anyway.
        guard let stored = try? store.unifiedContact(withIdentifier: id, keysToFetch: defaultKeys) else { return "contact not readable afterwards" }
        let want = fullDetail(for: changed), have = fullDetail(for: stored)
        let differing = want.keys.filter { !isEqual(want[$0], have[$0]) }.sorted()
        switch ContactsAppVerdict.of(run, stored: differing.isEmpty, fallbackCode: "contactsApp") {
        case .saved: return nil
        case .failed(let code, let error):
            if run == .ok { return "saved, but these fields differ afterwards: \(differing.joined(separator: ", "))" }
            return "\(error) (\(code))"
        }
    }

    /// Rewrite national numbers (0…, 00…, +41 (0)…) as +<country> …. Without
    /// `apply` only the planned changes are returned.
    static func normalizePhones(countryCode: String, groupId: String?, contactIds: [String], apply: Bool) async {
        // Reason: the time budget counts from the call's start, not from the first save.
        let deadline = ContactsWriteDeadline()
        guard await requestAccess() else { return JSONOutput.error(deniedMessage) }
        let code = countryCode.filter(\.isNumber)
        guard (1...3).contains(code.count) else {
            return JSONOutput.error("Country code must be 1 to 3 digits, e.g. 41.")
        }
        let keys: [CNKeyDescriptor] = [
            CNContactIdentifierKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
        ]
        var contacts: [CNContact] = []
        do {
            if !contactIds.isEmpty {
                contacts = try store.unifiedContacts(matching: CNContact.predicateForContacts(withIdentifiers: contactIds), keysToFetch: keys)
            } else if let groupId = groupId {
                contacts = try store.unifiedContacts(matching: CNContact.predicateForContactsInGroup(withIdentifier: groupId), keysToFetch: keys)
            } else {
                let request = CNContactFetchRequest(keysToFetch: keys)
                request.unifyResults = true
                try store.enumerateContacts(with: request) { c, _ in contacts.append(c) }
            }
        } catch {
            return JSONOutput.error("Failed to read contacts: \(error.localizedDescription)")
        }

        var planned: [[String: Any]] = []
        var pending: [(contact: CNMutableContact, changes: [[String: String]])] = []
        var outcome = SaveOutcome()
        var truncated = false
        func flush() {
            saveUpdates(pending.map { item in
                let id = item.contact.identifier
                return (item.contact, phonesScript(contactId: id, changes: item.changes), { phonesStored(contactId: id, changes: item.changes) })
            }, deadline: deadline, into: &outcome)
            pending = []
        }
        for contact in contacts {
            var rewritten = contact.phoneNumbers
            var changes: [[String: String]] = []
            for (index, entry) in rewritten.enumerated() {
                guard let new = PhoneNumbers.international(entry.value.stringValue, countryCode: code) else { continue }
                changes.append(["from": entry.value.stringValue, "to": new])
                rewritten[index] = entry.settingValue(CNPhoneNumber(stringValue: new))
            }
            guard !changes.isEmpty else { continue }
            if planned.count >= maxNormalizeChanges { truncated = true; break }
            planned.append([
                "contactId": contact.identifier,
                "name": CNContactFormatter.string(from: contact, style: .fullName) ?? "",
                "changes": changes,
            ])
            guard apply, let mutable = contact.mutableCopy() as? CNMutableContact else { continue }
            mutable.phoneNumbers = rewritten
            pending.append((mutable, changes))
            if pending.count == 50 { flush() }
        }
        if apply { flush() }
        var result: [String: Any] = [
            "applied": apply,
            "countryCode": "+" + code,
            "contactsScanned": contacts.count,
            "contactsChanged": planned.count,
            "planned": planned,
            "truncated": truncated,
        ]
        if apply {
            result["saved"] = outcome.saved
            result["failed"] = outcome.failed
            // The Contacts app cannot keep an empty label; it saves "Phone".
            let byId = Dictionary(planned.map { ($0["contactId"] as? String ?? "", $0) }, uniquingKeysWith: { a, _ in a })
            result["viaContactsApp"] = outcome.viaContactsApp.map { id -> [String: Any] in
                let changes = byId[id]?["changes"] as? [[String: String]] ?? []
                let empty = contacts.first { $0.identifier == id }?.phoneNumbers.filter { entry in
                    (entry.label ?? "").isEmpty && changes.contains { $0["from"] == entry.value.stringValue }
                }.count ?? 0
                return ["contactId": id, "emptyLabelsNowPhone": empty]
            }
        }
        if truncated { result["hint"] = "Only the first \(maxNormalizeChanges) contacts were handled. Run again for the rest." }
        JSONOutput.success(result)
    }

    // MARK: - Groups

    static func createGroup(name: String) async {
        guard await requestAccess() else { return JSONOutput.error(deniedMessage) }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return JSONOutput.error("Group name must not be empty.") }
        if let groups = try? store.groups(matching: nil), groups.contains(where: { $0.name == trimmed }) {
            return JSONOutput.error("A group named \"\(trimmed)\" already exists.")
        }
        let group = CNMutableGroup()
        group.name = trimmed
        let request = CNSaveRequest()
        request.add(group, toContainerWithIdentifier: nil)
        do {
            try store.execute(request)
        } catch {
            return JSONOutput.error("Failed to create group: \(error.localizedDescription)")
        }
        JSONOutput.success(["id": group.identifier, "name": group.name, "memberCount": 0])
    }

    static func renameGroup(id: String, name: String) async {
        guard await requestAccess() else { return JSONOutput.error(deniedMessage) }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return JSONOutput.error("Group name must not be empty.") }
        let group: CNGroup
        do { group = try findGroup(id) } catch { return JSONOutput.error(error.localizedDescription) }
        guard let mutable = group.mutableCopy() as? CNMutableGroup else {
            return JSONOutput.error("Group cannot be edited: \(id)")
        }
        let previous = group.name
        mutable.name = trimmed
        let request = CNSaveRequest()
        request.update(mutable)
        do {
            try store.execute(request)
        } catch {
            return JSONOutput.error("Failed to rename group: \(error.localizedDescription)")
        }
        JSONOutput.success(["id": id, "name": trimmed, "previousName": previous])
    }

    /// Deletes the group only; its contacts stay. Refuses a group with
    /// members unless `force`.
    static func deleteGroup(id: String, force: Bool) async {
        guard await requestAccess() else { return JSONOutput.error(deniedMessage) }
        let group: CNGroup
        do { group = try findGroup(id) } catch { return JSONOutput.error(error.localizedDescription) }
        let members = (try? memberIds(of: id)) ?? []
        if !members.isEmpty && !force {
            return JSONOutput.error("Group \"\(group.name)\" has \(members.count) members. The contacts would stay, but their membership is lost. Pass force to delete it anyway.")
        }
        guard let mutable = group.mutableCopy() as? CNMutableGroup else {
            return JSONOutput.error("Group cannot be deleted: \(id)")
        }
        let request = CNSaveRequest()
        request.delete(mutable)
        do {
            try store.execute(request)
        } catch {
            return JSONOutput.error("Failed to delete group: \(error.localizedDescription)")
        }
        JSONOutput.success(["deleted": true, "id": id, "name": group.name, "formerMemberIds": members])
    }

    /// Contacts sorted by name, a page at a time: all of them, or the members
    /// of `groupId`.
    static func listContacts(groupId: String?, limit: Int, offset: Int) async {
        guard await requestAccess() else { return JSONOutput.error(deniedMessage) }
        var group: CNGroup?
        if let groupId {
            do { group = try findGroup(groupId) } catch { return JSONOutput.error(error.localizedDescription) }
        }
        do {
            var contacts: [CNContact] = []
            let request = CNContactFetchRequest(keysToFetch: defaultKeys)
            request.unifyResults = true
            if let groupId { request.predicate = CNContact.predicateForContactsInGroup(withIdentifier: groupId) }
            try store.enumerateContacts(with: request) { c, _ in contacts.append(c) }
            contacts.sort { sortName($0) < sortName($1) }
            let page = Array(contacts.dropFirst(offset).prefix(limit))
            var result: [String: Any] = [
                "contacts": page.map { summary(for: $0) },
                "total": contacts.count,
                "limit": limit,
                "offset": offset,
                "hasMore": offset + page.count < contacts.count,
            ]
            if let group { result["group"] = ["id": group.identifier, "name": group.name] }
            JSONOutput.success(result)
        } catch {
            JSONOutput.error("Failed to list contacts: \(error.localizedDescription)")
        }
    }

    /// Add or remove contacts in one group. Contacts already in (or not in)
    /// the group are reported, not treated as errors.
    static func changeMembership(groupId: String, contactIds: [String], add: Bool) async {
        let deadline = ContactsWriteDeadline()
        guard await requestAccess() else { return JSONOutput.error(deniedMessage) }
        let ids = Array(NSOrderedSet(array: contactIds)) as? [String] ?? contactIds
        guard !ids.isEmpty, ids.count <= maxGroupBatch else {
            return JSONOutput.error("Pass 1 to \(maxGroupBatch) contact IDs.")
        }
        let group: CNGroup
        do { group = try findGroup(groupId) } catch { return JSONOutput.error(error.localizedDescription) }
        let current = Set((try? memberIds(of: groupId)) ?? [])
        // Reason: removeMember with a unified contact saved without error but
        // left the membership in place (seen live 27.11.). Use the stored
        // cards behind each ID and check the result after saving.
        var cards: [String: [CNContact]] = [:]
        let fetch = CNContactFetchRequest(keysToFetch: [CNContactIdentifierKey as CNKeyDescriptor])
        fetch.predicate = CNContact.predicateForContacts(withIdentifiers: ids)
        fetch.unifyResults = false
        do {
            try store.enumerateContacts(with: fetch) { c, _ in cards[c.identifier, default: []].append(c) }
        } catch {
            return JSONOutput.error("Failed to read contacts: \(error.localizedDescription)")
        }
        var requested: [String] = [], unchanged: [String] = [], notFound: [String] = []
        let request = CNSaveRequest()
        for id in ids {
            guard let found = cards[id], !found.isEmpty else { notFound.append(id); continue }
            if add == current.contains(id) { unchanged.append(id); continue }
            for card in found {
                if add { request.addMember(card, to: group) } else { request.removeMember(card, from: group) }
            }
            requested.append(id)
        }
        if !requested.isEmpty {
            guard deadline.mayStart else {
                return JSONOutput.error("Group members not changed (timeBudget): the time budget was used up before saving. Call again.")
            }
            do {
                try store.execute(request)
            } catch {
                return JSONOutput.error("Failed to change group members (contacts and group must be in the same account): \(error.localizedDescription)")
            }
        }
        var after = Set((try? memberIds(of: groupId)) ?? [])
        var failed = requested.filter { after.contains($0) != add }
        var removalRun: ContactsAppRun?
        if !add, !failed.isEmpty {
            // Reason: read back after every run; a timed-out script may
            // still have removed some members.
            removalRun = removeViaContactsApp(groupId: groupId, contactIds: failed, deadline: deadline)
            after = Set((try? memberIds(of: groupId)) ?? [])
            failed = requested.filter { after.contains($0) }
        }
        let done = requested.filter { after.contains($0) == add }
        var result: [String: Any] = [
            "group": ["id": groupId, "name": group.name],
            add ? "added" : "removed": done,
            add ? "alreadyMembers" : "notMembers": unchanged,
            "notFound": notFound,
        ]
        if !failed.isEmpty {
            result["failed"] = failed
            result["hint"] = add
                ? "Contacts saved the change but the membership did not follow. Change it in the Contacts app."
                : removalRun == .timedOut
                ? "The Contacts app did not finish in time (contactsAppTimeout). Call again with the failed IDs."
                : "Removal did not take effect, also not through the Contacts app. Allow apple-bridge to control Contacts (System Settings > Privacy & Security > Automation) or change it in the Contacts app."
        }
        JSONOutput.success(result)
    }

    /// Result of `saveUpdates`.
    struct SaveOutcome {
        var saved = 0
        var failed: [[String: Any]] = []
        var viaContactsApp: [String] = []
    }

    /// Save updated contacts: as one request, then one by one when that
    /// fails, then through the Contacts app (`viaApp`) for contacts the
    /// framework refuses. Reason: a contact with a note fails with Cocoa error
    /// 134092 (the save faults in the note, which needs a restricted
    /// entitlement); the Contacts app can save it (`script`), at about 7 s per
    /// contact. All of it runs within `deadline` to stay inside the bridge
    /// timeout, also over later flushes of the same call. After
    /// each script `isStored` reads the contact back, and that decides.
    static func saveUpdates(_ items: [(contact: CNMutableContact, script: String?, isStored: () -> Bool)],
                            deadline: ContactsWriteDeadline, into outcome: inout SaveOutcome) {
        // Reason: every save step, framework or Contacts app, starts only
        // within `deadline`; contacts not started are reported as timeBudget.
        var result = outcome
        func skip(_ item: (contact: CNMutableContact, script: String?, isStored: () -> Bool)) {
            result.failed.append([
                "contactId": item.contact.identifier,
                "error": "Not tried: time budget used up. Call again with the remaining IDs; saved contacts are already done.",
                "code": "timeBudget",
            ])
        }
        ContactsWriteDeadline.runSaves(items, mayStart: { deadline.mayStart }, batch: { items in
            let batch = CNSaveRequest()
            items.forEach { batch.update($0.contact) }
            guard (try? store.execute(batch)) != nil else { return false }
            result.saved += items.count
            return true
        }, single: { item in
            let (contact, script, isStored) = item
            let single = CNSaveRequest()
            single.update(contact)
            do {
                try store.execute(single)
                result.saved += 1
            } catch {
                let ns = error as NSError
                let frameworkCode = "\(ns.domain) \(ns.code)"
                guard let script else {
                    result.failed.append(["contactId": contact.identifier, "error": ns.localizedDescription, "code": frameworkCode])
                    return
                }
                guard deadline.mayStart else {
                    skip(item)
                    return
                }
                let run = runInContactsApp(script, deadline: deadline)
                switch ContactsAppVerdict.of(run, stored: isStored(), fallbackCode: frameworkCode) {
                case .saved:
                    result.saved += 1
                    result.viaContactsApp.append(contact.identifier)
                case .failed(let code, let error):
                    result.failed.append(["contactId": contact.identifier, "error": error, "code": code,
                                          "frameworkError": ns.localizedDescription])
                }
            }
        }, skip: skip)
        outcome = result
    }

    /// Set the label of existing phone numbers, keeping value and order.
    /// `changesJSON`: [{contactId, phones: [{value, label}]}]; values match by
    /// digits like normalize_phones. A contact with a number that is missing
    /// or matches more than once is skipped as a whole.
    static func setPhoneLabels(changesJSON: String, apply: Bool) async {
        let deadline = ContactsWriteDeadline()
        guard await requestAccess() else { return JSONOutput.error(deniedMessage) }
        struct Wanted: Decodable { let value: String; let label: String }
        struct Item: Decodable { let contactId: String; let phones: [Wanted] }
        let items: [Item]
        do { items = try JSONDecoder().decode([Item].self, from: Data(changesJSON.utf8)) } catch {
            return JSONOutput.error("Invalid label changes: \(error.localizedDescription)")
        }
        guard (1...maxNormalizeChanges).contains(items.count) else {
            return JSONOutput.error("Pass 1 to \(maxNormalizeChanges) contacts.")
        }
        guard Set(items.map(\.contactId)).count == items.count else {
            return JSONOutput.error("Each contact may appear only once.")
        }
        let keys: [CNKeyDescriptor] = [
            CNContactIdentifierKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
        ]
        var found: [String: CNContact] = [:]
        do {
            for c in try store.unifiedContacts(matching: CNContact.predicateForContacts(withIdentifiers: items.map(\.contactId)), keysToFetch: keys) {
                found[c.identifier] = c
            }
        } catch {
            return JSONOutput.error("Failed to read contacts: \(error.localizedDescription)")
        }
        func readable(_ label: String?) -> String {
            label.map { CNLabeledValue<NSString>.localizedString(forLabel: $0) } ?? ""
        }
        var planned: [[String: Any]] = []
        var unchanged: [String] = []
        var failed: [[String: Any]] = []
        var pending: [(contact: CNMutableContact, labels: [(value: String, label: String)])] = []
        var outcome = SaveOutcome()
        func flush() {
            saveUpdates(pending.map { item in
                let id = item.contact.identifier
                return (item.contact, phoneLabelsScript(contactId: id, labels: item.labels), { phoneLabelsStored(contactId: id, labels: item.labels) })
            }, deadline: deadline, into: &outcome)
            pending = []
        }
        for item in items {
            guard let contact = found[item.contactId] else {
                failed.append(["contactId": item.contactId, "error": "Contact not found.", "code": "notFound"])
                continue
            }
            var entries = contact.phoneNumbers
            var changes: [[String: String]] = []
            var labels: [(value: String, label: String)] = []
            var problem: [String: Any]?
            for wanted in item.phones {
                let label = wanted.label.trimmingCharacters(in: .whitespaces)
                guard !label.isEmpty, let raw = phoneLabel(label) else {
                    problem = ["error": "Empty label for \(wanted.value).", "code": "invalidLabel"]; break
                }
                let key = PhoneNumbers.key(wanted.value)
                let hits = entries.indices.filter { key != nil && PhoneNumbers.key(entries[$0].value.stringValue) == key }
                guard hits.count == 1, let index = hits.first else {
                    problem = ["error": "\(wanted.value) matches \(hits.count) numbers of this contact; nothing changed.",
                               "code": hits.isEmpty ? "numberNotFound" : "numberAmbiguous"]
                    break
                }
                let entry = entries[index]
                guard entry.label != raw else { continue }
                changes.append(["value": entry.value.stringValue, "previous": readable(entry.label), "label": readable(raw)])
                labels.append((entry.value.stringValue, raw))
                entries[index] = CNLabeledValue(label: raw, value: entry.value)
            }
            if var problem {
                problem["contactId"] = item.contactId
                failed.append(problem)
                continue
            }
            guard !changes.isEmpty else { unchanged.append(item.contactId); continue }
            planned.append([
                "contactId": contact.identifier,
                "name": CNContactFormatter.string(from: contact, style: .fullName) ?? "",
                "changes": changes,
            ])
            guard apply, let mutable = contact.mutableCopy() as? CNMutableContact else { continue }
            // Reason: replacing each CNLabeledValue keeps its identifier and
            // position, so value and order stay as they are.
            mutable.phoneNumbers = contact.phoneNumbers.map { entry in
                labels.first { $0.value == entry.value.stringValue }.map { entry.settingLabel($0.label) } ?? entry
            }
            pending.append((mutable, labels))
            if pending.count == 50 { flush() }
        }
        if apply { flush() }
        var result: [String: Any] = [
            "applied": apply,
            "contactsChanged": planned.count,
            "planned": planned,
            "unchanged": unchanged,
        ]
        result["failed"] = failed + outcome.failed
        if apply {
            result["saved"] = outcome.saved
            result["viaContactsApp"] = outcome.viaContactsApp
        }
        JSONOutput.success(result)
    }

    /// Run a Contacts-app script with the time left in `deadline`.
    static func runInContactsApp(_ script: String, deadline: ContactsWriteDeadline) -> ContactsAppRun {
        guard let result = OsascriptRunner.runRaw(script: script, timeout: deadline.scriptTimeout) else { return .failed("osascript did not start") }
        if result.timedOut { return .timedOut }
        if result.status != 0 { return .failed(result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return .ok
    }

    /// AppleScript that sets phone labels in the Contacts app; nil for an
    /// unexpected contact ID.
    private static func phoneLabelsScript(contactId: String, labels: [(value: String, label: String)]) -> String? {
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789:-")
        guard contactId.unicodeScalars.allSatisfy(safe.contains), !labels.isEmpty else { return nil }
        let lines = labels.map { "if value of ph is \(appleScriptLiteral($0.value)) then set label of ph to \(appleScriptLiteral($0.label))" }
            .joined(separator: "\n")
        let script = """
        tell application "Contacts"
        set p to person id "\(contactId)"
        repeat with ph in phones of p
        \(lines)
        end repeat
        save
        end tell
        """
        return script
    }

    /// True when every wanted label is stored.
    private static func phoneLabelsStored(contactId: String, labels: [(value: String, label: String)]) -> Bool {
        guard let stored = try? store.unifiedContact(withIdentifier: contactId, keysToFetch: [CNContactPhoneNumbersKey as CNKeyDescriptor])
        else { return false }
        return labels.allSatisfy { want in
            stored.phoneNumbers.contains { $0.value.stringValue == want.value && $0.label == want.label }
        }
    }

    /// AppleScript string literal for `value`.
    private static func appleScriptLiteral(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// AppleScript that rewrites phone values `from` → `to` in the Contacts
    /// app; nil for an unexpected contact ID.
    private static func phonesScript(contactId: String, changes: [[String: String]]) -> String? {
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789:-")
        guard contactId.unicodeScalars.allSatisfy(safe.contains), !changes.isEmpty else { return nil }
        let lines = changes.compactMap { c -> String? in
            guard let from = c["from"], let to = c["to"] else { return nil }
            return "if value of ph is \(appleScriptLiteral(from)) then set value of ph to \(appleScriptLiteral(to))"
        }.joined(separator: "\n")
        let script = """
        tell application "Contacts"
        set p to person id "\(contactId)"
        repeat with ph in phones of p
        \(lines)
        end repeat
        save
        end tell
        """
        return script
    }

    /// True when every rewritten value is stored and no old one is left.
    private static func phonesStored(contactId: String, changes: [[String: String]]) -> Bool {
        guard let stored = try? store.unifiedContact(withIdentifier: contactId, keysToFetch: [CNContactPhoneNumbersKey as CNKeyDescriptor])
        else { return false }
        let values = Set(stored.phoneNumbers.map { $0.value.stringValue })
        return changes.allSatisfy { values.contains($0["to"] ?? "") && !values.contains($0["from"] ?? "") }
    }

    /// Reason: CNSaveRequest.removeMember saves without error but leaves the
    /// membership in place (seen live 27.11., also with the stored cards);
    /// the Contacts app's AppleScript `remove … from …` works. The caller
    /// reads the membership back afterwards.
    private static func removeViaContactsApp(groupId: String, contactIds: [String], deadline: ContactsWriteDeadline) -> ContactsAppRun {
        // IDs come from the caller; allow only the characters Contacts uses so
        // nothing can break out of the AppleScript string literals.
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789:-")
        let ids = [groupId] + contactIds
        guard ids.allSatisfy({ $0.unicodeScalars.allSatisfy(safe.contains) }) else { return .failed("unexpected ID") }
        let removals = contactIds.map { "remove person id \"\($0)\" from g" }.joined(separator: "\n")
        let script = """
        tell application "Contacts"
        set g to group id "\(groupId)"
        \(removals)
        save
        end tell
        """
        return runInContactsApp(script, deadline: deadline)
    }

    /// Groups that contain `contactId`, for contacts-read.
    static func groups(containing contactId: String) -> [[String: String]] {
        guard let groups = try? store.groups(matching: nil) else { return [] }
        return groups.filter { ((try? memberIds(of: $0.identifier)) ?? []).contains(contactId) }
            .map { ["id": $0.identifier, "name": $0.name] }
    }

    // MARK: - Helpers

    private static func decodeChanges(_ json: String) -> ContactChanges? {
        do {
            return try JSONDecoder().decode(ContactChanges.self, from: Data(json.utf8))
        } catch {
            JSONOutput.error("Invalid contact changes: \(error.localizedDescription)")
            return nil
        }
    }

    private static func removalsInCreate(_ c: ContactChanges) -> String? {
        let removals = [c.removePhones, c.removeEmails, c.removeUrls].compactMap { $0 }.flatMap { $0 }
        return removals.isEmpty ? nil : "A new contact has nothing to remove."
    }

    /// Apply `changes` to `contact`. Returns an error message or nil.
    static func apply(_ changes: ContactChanges, to contact: CNMutableContact) -> String? {
        if let v = changes.givenName { contact.givenName = v }
        if let v = changes.middleName { contact.middleName = v }
        if let v = changes.familyName { contact.familyName = v }
        if let v = changes.nickname { contact.nickname = v }
        if let v = changes.organization { contact.organizationName = v }
        if let v = changes.department { contact.departmentName = v }
        if let v = changes.jobTitle { contact.jobTitle = v }
        if let v = changes.birthday {
            if v.isEmpty {
                contact.birthday = nil
            } else if let day = birthday(v) {
                contact.birthday = day
            } else {
                return "Birthday must be YYYY-MM-DD or --MM-DD: \(v)"
            }
        }

        if let remove = changes.removePhones {
            let keys = Set(remove.compactMap(PhoneNumbers.key))
            let missing = remove.filter { r in !contact.phoneNumbers.contains { PhoneNumbers.key($0.value.stringValue) == PhoneNumbers.key(r) } }
            if !missing.isEmpty { return "Phone number not on this contact: \(missing.joined(separator: ", "))" }
            contact.phoneNumbers = contact.phoneNumbers.filter { !keys.contains(PhoneNumbers.key($0.value.stringValue) ?? "") }
        }
        if let add = changes.addPhones {
            for entry in add {
                guard PhoneNumbers.key(entry.value) != nil else { return "Not a phone number: \(entry.value)" }
                if contact.phoneNumbers.contains(where: { PhoneNumbers.key($0.value.stringValue) == PhoneNumbers.key(entry.value) }) { continue }
                contact.phoneNumbers.append(CNLabeledValue(label: phoneLabel(entry.label), value: CNPhoneNumber(stringValue: entry.value)))
            }
        }

        if let message = applyStrings(remove: changes.removeEmails, add: changes.addEmails, values: &contact.emailAddresses, kind: "Email address", label: emailLabel, valid: { $0.contains("@") }) {
            return message
        }
        if let message = applyStrings(remove: changes.removeUrls, add: changes.addUrls, values: &contact.urlAddresses, kind: "URL", label: urlLabel, valid: { !$0.isEmpty }) {
            return message
        }
        return nil
    }

    private static func applyStrings(
        remove: [String]?, add: [ContactChanges.Labeled]?,
        values: inout [CNLabeledValue<NSString>], kind: String,
        label: (String?) -> String?, valid: (String) -> Bool
    ) -> String? {
        let norm = { (s: String) in s.trimmingCharacters(in: .whitespaces).lowercased() }
        if let remove = remove {
            let present = Set(values.map { norm($0.value as String) })
            let missing = remove.filter { !present.contains(norm($0)) }
            if !missing.isEmpty { return "\(kind) not on this contact: \(missing.joined(separator: ", "))" }
            let drop = Set(remove.map(norm))
            values = values.filter { !drop.contains(norm($0.value as String)) }
        }
        for entry in add ?? [] {
            let value = entry.value.trimmingCharacters(in: .whitespaces)
            guard valid(value) else { return "Not a valid \(kind.lowercased()): \(entry.value)" }
            if values.contains(where: { norm($0.value as String) == norm(value) }) { continue }
            values.append(CNLabeledValue(label: label(entry.label), value: value as NSString))
        }
        return nil
    }

    private static func birthday(_ value: String) -> DateComponents? {
        let parts = value.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        var day = DateComponents()
        if parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]), parts[0].count == 4 {
            day.year = y; day.month = m; day.day = d
        } else if parts.count == 4, parts[0].isEmpty, parts[1].isEmpty, let m = Int(parts[2]), let d = Int(parts[3]) {
            day.month = m; day.day = d
        } else {
            return nil
        }
        guard (1...12).contains(day.month ?? 0), (1...31).contains(day.day ?? 0) else { return nil }
        return day
    }

    private static func phoneLabel(_ label: String?) -> String? {
        switch label?.lowercased() {
        case nil, "": return CNLabelPhoneNumberMobile
        case "mobile": return CNLabelPhoneNumberMobile
        case "iphone": return CNLabelPhoneNumberiPhone
        case "main": return CNLabelPhoneNumberMain
        case "home": return CNLabelHome
        case "work": return CNLabelWork
        case "school": return CNLabelSchool
        case "other": return CNLabelOther
        case "home fax", "homefax": return CNLabelPhoneNumberHomeFax
        case "work fax", "workfax": return CNLabelPhoneNumberWorkFax
        case "pager": return CNLabelPhoneNumberPager
        default: return label
        }
    }

    private static func emailLabel(_ label: String?) -> String? {
        switch label?.lowercased() {
        case nil, "": return CNLabelHome
        case "home": return CNLabelHome
        case "work": return CNLabelWork
        case "school": return CNLabelSchool
        case "icloud": return CNLabelEmailiCloud
        case "other": return CNLabelOther
        default: return label
        }
    }

    private static func urlLabel(_ label: String?) -> String? {
        switch label?.lowercased() {
        case nil, "": return CNLabelURLAddressHomePage
        case "homepage", "home page": return CNLabelURLAddressHomePage
        case "home": return CNLabelHome
        case "work": return CNLabelWork
        case "other": return CNLabelOther
        default: return label
        }
    }

    private static func findGroup(_ id: String) throws -> CNGroup {
        let groups = try store.groups(matching: CNGroup.predicateForGroups(withIdentifiers: [id]))
        guard let group = groups.first else {
            throw NSError(domain: "Contacts", code: 404, userInfo: [NSLocalizedDescriptionKey: "Group not found: \(id)"])
        }
        return group
    }

    private static func resolveGroups(_ ids: [String]) throws -> [CNGroup] {
        try ids.map(findGroup)
    }

    private static func memberIds(of groupId: String) throws -> [String] {
        try store.unifiedContacts(
            matching: CNContact.predicateForContactsInGroup(withIdentifier: groupId),
            keysToFetch: [CNContactIdentifierKey as CNKeyDescriptor]
        ).map(\.identifier)
    }

    private static func sortName(_ c: CNContact) -> String {
        (CNContactFormatter.string(from: c, style: .fullName) ?? c.organizationName).lowercased()
    }

    private static func isEqual(_ a: Any?, _ b: Any?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (x as NSObject, y as NSObject): return x.isEqual(y)
        default:
            guard let a = a, let b = b,
                  let da = try? JSONSerialization.data(withJSONObject: ["v": a], options: .sortedKeys),
                  let db = try? JSONSerialization.data(withJSONObject: ["v": b], options: .sortedKeys) else { return false }
            return da == db
        }
    }
}
