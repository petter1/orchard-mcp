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

        let request = CNSaveRequest()
        request.update(contact)
        do {
            try store.execute(request)
        } catch {
            return JSONOutput.error("Failed to update contact: \(error.localizedDescription)")
        }
        let after = fullDetail(for: contact)
        // Reason: the previous values let the caller undo the change by hand;
        // Contacts has no undo for framework writes.
        var previous: [String: Any] = [:]
        for (key, value) in before where key != "id" {
            if !isEqual(value, after[key]) { previous[key] = value }
        }
        JSONOutput.success(["contact": after, "previous": previous, "changedFields": previous.keys.sorted()])
    }

    /// Rewrite national numbers (0…, 00…, +41 (0)…) as +<country> …. Without
    /// `apply` only the planned changes are returned.
    /// Seconds of a normalize call after which no more contacts go through
    /// the Contacts app (bridge timeout is 60 s).
    private static let fallbackBudget: TimeInterval = 40

    static func normalizePhones(countryCode: String, groupId: String?, contactIds: [String], apply: Bool) async {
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
        var saved = 0
        var failed: [[String: Any]] = []
        var viaContactsApp: [[String: Any]] = []
        var truncated = false
        let started = Date()
        // Reason: save in batches of 50; when a batch fails (seen live 27.11.:
        // Cocoa error 134092 for a whole batch), save its contacts one by one
        // so the others still get saved and the failing ones are named.
        func flush() {
            guard !pending.isEmpty else { return }
            defer { pending = [] }
            let batch = CNSaveRequest()
            pending.forEach { batch.update($0.contact) }
            if (try? store.execute(batch)) != nil { saved += pending.count; return }
            for (contact, changes) in pending {
                let single = CNSaveRequest()
                single.update(contact)
                do {
                    try store.execute(single)
                    saved += 1
                } catch {
                    let ns = error as NSError
                    // Reason: a contact with a note fails with Cocoa error
                    // 134092 (the save faults in the note, which needs a
                    // restricted entitlement). The Contacts app can save it.
                    // Reason: about 7 s per contact; stop before the 60 s
                    // bridge timeout so the caller gets a result.
                    if Date().timeIntervalSince(started) > fallbackBudget {
                        failed.append([
                            "contactId": contact.identifier,
                            "error": "Not tried: time budget used up. Call again with the remaining IDs; saved contacts are already done.",
                            "code": "timeBudget",
                        ])
                        continue
                    }
                    if setPhonesViaContactsApp(contactId: contact.identifier, changes: changes) {
                        saved += 1
                        // The Contacts app cannot keep an empty label; it saves "Phone".
                        let emptyLabels = contact.phoneNumbers.filter { entry in
                            (entry.label ?? "").isEmpty && changes.contains { $0["to"] == entry.value.stringValue }
                        }.count
                        viaContactsApp.append(["contactId": contact.identifier, "emptyLabelsNowPhone": emptyLabels])
                        continue
                    }
                    failed.append([
                        "contactId": contact.identifier,
                        "error": ns.localizedDescription,
                        "code": "\(ns.domain) \(ns.code)",
                    ])
                }
            }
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
            result["saved"] = saved
            result["failed"] = failed
            result["viaContactsApp"] = viaContactsApp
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
            do {
                try store.execute(request)
            } catch {
                return JSONOutput.error("Failed to change group members (contacts and group must be in the same account): \(error.localizedDescription)")
            }
        }
        var after = Set((try? memberIds(of: groupId)) ?? [])
        var failed = requested.filter { after.contains($0) != add }
        if !add, !failed.isEmpty, removeViaContactsApp(groupId: groupId, contactIds: failed) {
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
                : "Removal did not take effect, also not through the Contacts app. Allow apple-bridge to control Contacts (System Settings > Privacy & Security > Automation) or change it in the Contacts app."
        }
        JSONOutput.success(result)
    }

    /// Rewrite phone values `from` → `to` through the Contacts app, then check
    /// the stored numbers. True only when every change is visible afterwards.
    private static func setPhonesViaContactsApp(contactId: String, changes: [[String: String]]) -> Bool {
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789:-")
        guard contactId.unicodeScalars.allSatisfy(safe.contains), !changes.isEmpty else { return false }
        func literal(_ v: String) -> String {
            "\"" + v.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        let lines = changes.compactMap { c -> String? in
            guard let from = c["from"], let to = c["to"] else { return nil }
            return "if value of ph is \(literal(from)) then set value of ph to \(literal(to))"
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
        guard let result = OsascriptRunner.runRaw(script: script, timeout: 40),
              result.status == 0, !result.timedOut,
              let stored = try? store.unifiedContact(withIdentifier: contactId, keysToFetch: [CNContactPhoneNumbersKey as CNKeyDescriptor])
        else { return false }
        let values = Set(stored.phoneNumbers.map { $0.value.stringValue })
        return changes.allSatisfy { values.contains($0["to"] ?? "") && !values.contains($0["from"] ?? "") }
    }

    /// Reason: CNSaveRequest.removeMember saves without error but leaves the
    /// membership in place (seen live 27.11., also with the stored cards);
    /// the Contacts app's AppleScript `remove … from …` works. Returns false
    /// when the script could not run (no Automation grant, timeout).
    private static func removeViaContactsApp(groupId: String, contactIds: [String]) -> Bool {
        // IDs come from the caller; allow only the characters Contacts uses so
        // nothing can break out of the AppleScript string literals.
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789:-")
        let ids = [groupId] + contactIds
        guard ids.allSatisfy({ $0.unicodeScalars.allSatisfy(safe.contains) }) else { return false }
        let removals = contactIds.map { "remove person id \"\($0)\" from g" }.joined(separator: "\n")
        let script = """
        tell application "Contacts"
        set g to group id "\(groupId)"
        \(removals)
        save
        end tell
        """
        guard let result = OsascriptRunner.runRaw(script: script, timeout: 40) else { return false }
        return result.status == 0 && !result.timedOut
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
