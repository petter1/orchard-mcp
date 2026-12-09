# Roadmap des Forks petter1/orchard-mcp

Diese Datei gilt nur für den Fork. Sie soll reichen, damit eine Session ohne Vorwissen weiterarbeiten kann. Technische Repo-Regeln stehen in [AGENTS.md](AGENTS.md).

- Fork: https://github.com/petter1/orchard-mcp (`origin`)
- Upstream: https://github.com/l22-io/orchard-mcp (`upstream`), MIT, TypeScript + Swift-Bridge
- Stand 27.11.2026: `main` = upstream 0.6.5 + alle Fork-Änderungen (#1–#16 ausser offenen Live-Tests), 78 Tools, 231/231 Tests. `main` ist der Arbeitsstand für alle Sessions.
- Schwesterprojekt: https://github.com/petter1/icloud-mcp (Go, iCloud über CalDAV/CardDAV/IMAP/SMTP, siehe dort `ROADMAP.md`)

## Ziel

Orchard im Fork verbessern und lokal nutzen (kein aktives Upstreaming, Entscheid 19.11.). Später läuft Orchard auch auf Linux, mit icloud-mcp als Backend.

## Entscheide

| Datum | Entscheid |
|---|---|
| 13.11.2026 | Fork unter `petter1`. Gute Änderungen gehen als PR upstream. |
| 18.11.2026 | Upstream-PRs und Diskussionen im Upstream-Repo macht nur Yanik, nie Claude (kein Overhead in upstream). |
| 18.11.2026 | Die Linux-Lösung kommt in diesen Fork, nicht in ein eigenes Repo. |
| 18.11.2026 | **icloud-mcp wird auf Linux als Backend eingebunden.** Orchard reicht dort Kalender-, Kontakt- und Mail-Aufrufe an einen icloud-mcp-Prozess weiter. icloud-mcp bleibt ein eigenes Projekt (Go) und bleibt nah am Upstream. Verworfen: den Go-Code nach TypeScript übernehmen, denn dann fielen die Upstream-Updates und Sicherheitsfixes weg. |
| 19.11.2026 | **Kein aktives Upstreaming mehr.** Der Fork darf sich frei entwickeln, upstream kann sich bei Bedarf Commits holen. Upstream-Updates (v. a. Sicherheitsfixes) weiterhin geprüft nachziehen. |
| 19.11.2026 | Roadmap ohne feste Termine, nur Reihenfolge. Sessions arbeiten den nächsten offenen Schritt ab. |
| 20.11.2026 | Bei #10 und #11 gilt die Mac-Version (Ursache in Swift behoben, live geprüft). Die Cloud-Versionen sind unter `archive/cloud/…` archiviert, Fork-PRs #1 und #2 geschlossen. |
| 20.11.2026 | GitHub immer aktuell halten: jeder fertige Branch und jede Roadmap-Änderung sofort nach `origin` pushen, damit andere Sessions (auch Cloud) keine Arbeit doppelt machen. |
| 27.11.2026 | **Unterwegs (iPhone) über Remote Control, nicht über öffentliche Connectoren.** Eine Claude-Code-Session auf dem Rechner, der Orchard und Budget startet, wird vom iPhone aus gesteuert. Orchard/Budget nie über eine öffentliche Adresse freigeben (Kontakte, Chats Dritter, Kontodaten). Mac heute; **der Linux-Rechner soll die Dauerlösung werden**, weil er besser durchläuft als der Mac. Darum Linux «so gut wie möglich» ausbauen (Phase 7). |

## Arbeitsregeln für Sessions

- Swift-Bridge bauen und testen geht nur auf macOS (`npm run build`, `npm test`). Auf Linux oder in einer Cloud-Session nur TypeScript bearbeiten, `npm run build:ts`, `npm run lint` und die TS-Tests, die ohne Bridge laufen.
- Eine Änderung pro Branch, Commits auf Englisch. Keine Upstream-PRs durch Claude (Entscheide 18./19.11.). Die `pr/*`-Branches (auf `upstream/main`) liegen bereit, falls Yanik selbst PRs öffnen will.
- **Vor neuer Arbeit:** `git fetch origin`, offene Fork-PRs und diese Roadmap auf `main` prüfen. Nach der Arbeit sofort pushen und die Roadmap auf `main` nachführen (nicht nur im Session-Branch).
- Linux/Cloud: `npm ci --force --ignore-scripts` (wegen `"os": ["darwin"]` und dem Swift-Postinstall), danach laufen `npm run lint` und `npm test`. Der Test «SIGKILL reaches grandchildren» schlägt dort fehl (Prozessgruppen in der Sandbox), auch auf `main`. Swift-Code ohne Build am Mac nicht schreiben.
- Nach jedem erledigten Schritt hier den Status nachführen (✅ + Datum).
- **Beide Forks gemeinsam weiterentwickeln (Entscheid 27.11.2026):** Jede neue Funktion oder Luecke in einem Fork auch fuer den anderen ansehen und dort in der ROADMAP eintragen (Orchard-Tool und icloud-mcp-Gegenstueck mit gleicher Bedeutung).
- **Fehlendes Tool → Lücke eintragen (Entscheid 09.12.2026):** Fehlt einer Session in Orchard oder icloud-mcp ein Tool, trägt sie es sofort als Lücke in die ROADMAP des jeweiligen Forks ein (Problem, Verbesserung, Phase, Status «offen») und löst die Aufgabe nicht nur per Umweg. Vorher prüfen, ob schon eine Session am Repo arbeitet (offene Branches/PRs, `git log origin/main`); Roadmap-Änderungen direkt nach `origin/main` pushen. Auch prüfen, ob das Gegenstück im anderen Fork nötig ist.

## Lücken (gefunden im Alltag, 11.–27.11.2026)

| # | Problem | Verbesserung | Phase |
|---|---|---|---|
| 1 | Mails lassen sich nicht verschieben (nur per AppleScript) | `mail_move` (einzeln + Batch, Zielordner pro Konto), gibt neue ID/Message-ID zurück (#14) | 2 · ✅ 20.11. Branch `feat/mail-move-create-mailbox` (Message-ID bleibt gleich, Rückgabe mit neuem Konto/Ordner) · live getestet ✅ 28.11. (einzeln + Batch mit 2, iCloud INBOX ↔ `Orchard Test`, Lese-/Flag-Status unverändert) |
| 2 | Mail-Ordner lassen sich nicht anlegen | `mail_create_mailbox` | 2 · ✅ 20.11. Branch `feat/mail-move-create-mailbox` · live getestet ✅ 28.11.: Fehler -10000 behoben (`make new mailbox … at acct`, Branch `fix/mail-create-mailbox-at-account`) · offen: Mail.app löscht IMAP-Ordner per AppleScript nicht (-10000), Testordner `Orchard Test` (leer) bleibt in iCloud |
| 3 | IDs aus `mail_search`/`mail_unread_summary` funktionieren nicht in `mail_read_message` | ID durchgängig konsistent (Mail.app-`id`) | 2 · ✅ 20.11. Branch `fix/mail-search-locator`. Ursache: Suche ohne Konto lieferte kein Konto und fest `INBOX`. IDs sind überall die RFC-Message-ID. |
| 4 | Ein Postfach lässt sich nicht ganz auflisten (nur Suche mit Query) | `mail_list_messages` mit Paging + Datumsfilter | 2 · ✅ 20.11. Branch `feat/mail-list-messages` (baut auf `fix/local-time-dates`) |
| 5 | Kalender nur lesend | `calendar_create_event` / `_update_event` / `_delete_event` (EventKit), bei Serien `span: thisEvent` | 3 · ✅ 20.11. Branch `feat/calendar-write` (Serien nur mit `occurrenceStart` oder `span: futureEvents`). Live ✅ 27.11. (Kalender «Yanik», nur Testtermine, danach per ID gelöscht): Anlegen, Titel/Zeit/Notiz ändern (Dauer bleibt), Ganztagestermin am richtigen Tag, Tagesfenster (#11) richtig. Serie mit 3 Terminen: ohne `span` abgelehnt, `thisEvent` an einem Vorkommen, `futureEvents` ab dem 3. (EventKit teilt die Serie, neue ID), Löschen der ganzen Serie. Dabei gefunden und behoben (Branch `feat/calendar-recurrence`): `create_event` konnte keine Serien anlegen → neuer Parameter `recurrence` `{frequency, interval, count\|until}`; `list_events`/`search` mit `start == end` lieferte stumm `[]` → Fehler mit Hinweis «Ende exklusiv». Linux-Pfad ✅ 28.11. Branch `feat/linux-recurrence`: gleiches `recurrence`-Schema, als RFC-5545-`rrule` an icloud-mcp (`until` = letzter Tag inklusive: Zeittermine 23:59:59 lokal als UTC, Ganztagestermine als DATE); `start == end` wird auch unter Linux abgelehnt (gemeinsamer Guard). Nur Fake-Backend-Tests, kein Live-Test gegen iCloud. |
| 6 | Reminders nicht bearbeitbar (Datum, Notiz, Liste); AppleScript läuft bei grossen Listen (~600 Einträge) in Timeouts | `reminders_update_reminder` (EventKit) | 3 · ✅ 20.11. Branch `feat/reminders-update`. Live ✅ 27.11. mit eigener Testliste: Titel, Fälligkeit mit Zeit und nur Datum (`dueAllDay`), Leeren der Fälligkeit, Notiz setzen/leeren, Priorität, erledigt/wieder offen, Verschieben in zweite Testliste und zurück; danach Erinnerung und beide Listen gelöscht. Keine Fehler. |
| 7 | Keine Flags/Gelesen-Status | `mail_set_flag`, `mail_mark_read` | 2 · ✅ 20.11. Branch `feat/mail-flag-read-status`. Live ✅ 27.11.: eine Inbox-Mail markiert und gelesen gesetzt, geprüft, Ausgangszustand wiederhergestellt und geprüft. |
| 8 | **Bug:** Kontakte lassen sich nie freigeben, weil `swift/Sources/AppleBridge/Info.plist` `NSContactsUsageDescription` fehlt. macOS lehnt dann ohne Dialog ab. | Key ergänzen. (Lokal auf dem Mac gepatcht, geht bei `npm update` verloren.) | 1 · ✅ 20.11. Branch `fix/contacts-usage-description` |
| 9 | Berechtigungsdialoge landen unbemerkt im Mitteilungszentrum und gelten dann als abgelehnt | Setup-Hinweis: Dialog sofort bestätigen, sonst `tccutil reset <Dienst> io.l22.apple-bridge` | 4 · ✅ 20.11. README-Abschnitt «Permission dialogs» + Fehlermeldung mit `tccutil`-Befehl (Branch `fix/permission-prompt-timeout`) |
| 10 | **Bug:** `system_doctor` meldet Kalender/Reminders/Kontakte als «denied», obwohl die Tools funktionieren | Doctor wie die übrigen Befehle über `AppleBridge.app` ausführen | 1 · ✅ 20.11. Branch `fix/doctor-via-app-bundle` (auch `orchard-mcp setup`) |
| 11 | **Bug:** `calendar_list_events` liefert bei Tagesfenstern falsche Tage (Abfrage für den 18.11. lieferte Einträge vom 17.11.) | Zeitzonen-/Bereichslogik prüfen, Test mit Tagesfenster in `Europe/Zurich` | 3 · ✅ 20.11. Branch `fix/local-time-dates`. Ursache: `ISO8601DateFormatter` rechnet in GMT, Ganztagestermin vom 18.11. kam als `…17T23:00:00Z`. Swift-Regressionstest. |
| 12 | Grosse Antworten (Kalender 3 Wochen ≈ 120 KB) sprengen den Kontext | Kompaktes Ausgabeformat / Feldauswahl | 3 · ✅ 20.11. Branch `feat/calendar-compact-output` (`detail: "compact"`) |
| 13 | Jeder Neu-Build signiert `AppleBridge.app` ad hoc neu. macOS fragt dann Kalender/Kontakte erneut ab. Der Doctor wartet bei `notDetermined` ohne Zeitlimit auf den Dialog (gesehen 20.11.: hängt > 2 min, MCP-Aufruf läuft nach 20 s in den Timeout). | Doctor soll nur Status melden und nicht selbst nachfragen (oder mit Zeitlimit). Stabile Signatur prüfen. | 4 · ✅ 20.11. Branch `fix/permission-prompt-timeout`: Zeitlimit 8 s für alle Berechtigungsanfragen, Doctor meldet `pending`. Offen: stabile Signatur. |
| 14 | `mail_create_draft` kann keine Anhänge mitgeben. Ein Entwurf mit Anhang geht nur per AppleScript (`make new attachment`, `save`). Ausserdem öffnet das Tool immer ein Compose-Fenster. (gefunden 27.11.) | Parameter `attachments` (Dateipfade, nur unter Home wie `mail_save_attachment`), Option «nur speichern» ohne Fenster, Rückgabe der Message-ID des Entwurfs | 2 · ✅ 27.11. Branch `feat/mail-draft-attachments` (`attachments`, `openWindow: false`, `messageId` + Drafts-Locator), live am Mac getestet. Mail behält per Skript erzeugte Compose-Objekte unsichtbar bis zum Beenden; der Entwurf ist davon nicht betroffen. icloud-mcp-Gegenstück dort #6. |
| 15 | Mails lassen sich nicht exportieren. HTML-Quittungen ohne PDF-Anhang (z. B. Bahn-Tickets) brauchten als Beleg einen Umweg: `source of message` → `.eml` → HTML-Teil → PDF per WebKit (gefunden 27.11.) | `mail_export_message` mit `format: eml \| pdf`, PDF über WebKit mit blockierten externen Bildern (keine Tracking-Pixel), optional mehrere Mails in ein PDF | 2 · ✅ 27.11. Branch `feat/mail-export-message`: `mail_export_message` (`pdf` Standard, `eml`), Ziel unter Home (Standard `~/Downloads`), nie überschreiben. PDF: A4 mit Kopfblock, JavaScript aus, alle Ladevorgänge ausser `data:` gesperrt (geprüft: Kontroll-Server bekam ohne Sperre 1, mit Sperre 0 Anfragen), `cid:`-Bilder eingebettet. Live mit SBB-Quittung geprüft. Dabei gefunden und behoben: `OsascriptRunner` blockierte bei Ausgaben über ~64 KB bis zum Zeitlimit. ✅ 28.11. Branch `feat/mail-export-multi`: `messageIds` (bis 20, nur `pdf`) ergibt ein PDF, jede Mail auf neuer Seite mit Kopfblock in der angegebenen Reihenfolge; jede Mail wird einzeln mit derselben Sperre gerendert und per PDFKit zusammengefügt. Nicht gefundene IDs stehen in `notFound`, Fehler nur, wenn keine gefunden wird. Live mit 2 Mails und 1 Fantasie-ID geprüft (2 Seiten, öffnet). |
| 16 | `mail_search` mit `mailbox: all` und `searchIn: subject` ohne Konto lief ins 30-s-Limit, Body-Suche auch mit Konto (gesehen 27.11.). AppleScript-Filter pro Postfach war schneller. | Pro Postfach suchen und Teilergebnisse zurückgeben statt abbrechen, Fehlermeldung mit Alternative (z. B. `mail_list_messages` mit Datumsfilter) | 2 · ✅ 27.11. Branch `fix/mail-search-partial-results`: Zeitbudget 15 s zwischen den Postfächern, danach `partial: true` + `unsearchedMailboxes`; Zeitüberschreitungen nennen Alternativen. Live geprüft (Body-Suche über iCloud: Teilergebnis nach 27 s). Rest: Ein einzelnes langsames Postfach lässt sich nicht unterbrechen. Verschachtelte Postfächer erscheinen nur mit ihrem Blattnamen (wie bisher in Suchergebnissen). |
| 17 | **Bug:** `mail_save_attachment` ohne `path` nutzt `/tmp/orchard-mcp-attachments`, die Bridge erlaubt aber nur Pfade unter Home. Der Standard schlägt darum immer fehl (gefunden 27.11.). | Standard unter Home (z. B. `~/Downloads`), Beschreibung anpassen | 2 · ✅ 27.11. Branch `fix/save-attachment-default-dir`: Standard `~/Downloads`, live reproduziert und geprüft. |
| 18 | **Bug:** `messages_*` zeigten trotz Kontaktzugriff keine Namen (gesehen 27.11.): Die Telefon-Abfrage von CNContact findet nur exakt gleich geschriebene Nummern. | Einmal pro Aufruf eine Tabelle aus den Kontakten laden, Telefonnummern über die letzten 9 Ziffern vergleichen, mehrdeutige Treffer weglassen. | 2 · ✅ 27.11. Branch `fix/messages-contact-names`, Tests grün. Live ✅ 27.11.: 47 von 100 Chats mit Kontaktnamen; ohne Namen 33 Absender-Kennungen/Kurznummern, 1 E-Mail, 19 Nummern, davon 17 nicht in den Kontakten und 2 mehrdeutig (gewollt weggelassen). Keine Nummer mit eindeutigem Kontakt ohne Namen. |
| 19 | `AppleBridge.app` ist ad hoc signiert. macOS bindet Freigaben (Festplattenvollzugriff, Kontakte, Kalender …) an den cdhash, darum gehen sie bei jedem Neubau verloren (gesehen 27.11.). | Mit einer stabilen lokalen Signatur-Identität signieren (z. B. selbst erstelltes Zertifikat im Schlüsselbund), damit die Freigaben Updates überstehen. Entscheid des Besitzers, weil ein Zertifikat im Schlüsselbund angelegt wird. | 2 · ✅ 27.11. Branch `build/stable-signing`: Zertifikat «Orchard lokal» im Schlüsselbund (OK des Besitzers), `scripts/sign-app.sh` signiert lokale Builds damit, sonst ad hoc. Designated Requirement jetzt `certificate leaf = H"60386bba…"`, bleibt über Neubauten gleich. Das npm-Paket bleibt ad hoc signiert. Nachweis 27.11.: Festplattenvollzugriff einmal neu erteilt, danach Neubau mit geändertem Binary, Messages und Kontakte laufen ohne neue Freigabe. |
| 20 | Kontakte lassen sich nur lesen; Wunsch des Besitzers 27.11.: Kontakte «CRM-Style» ordnen und Nummern auf `+41` umstellen | Kontakte anlegen und bearbeiten, Gruppen als Kategorien/Pipeline-Stufen (anlegen, umbenennen, löschen, Mitglieder), `normalize_phones` mit Vorschau. Kein Löschen von Kontakten. | 2 · ✅ 27.11. Branch `feat/contacts-write`, 9 neue Tools (87), Tests grün (241). Live geprüft 27.11. auf Testdaten: Anlegen, Bearbeiten, Vorschau/Anwenden der Nummern, Gruppen, Schutz bei Löschen. Zwei Fehler gefunden und behoben (Branch `fix/contacts-live-findings`): Geburtstag ohne Jahr kam als `0001-…`, Entfernen aus einer Gruppe meldete Erfolg ohne Wirkung (jetzt einzelne Karten + Prüfung nach dem Speichern). Nachtest 27.11.: Geburtstag ✅; Entfernen wirkte auch mit einzelnen Karten nicht → Rückfall über AppleScript der Kontakte-App (`remove … from …`), live ✅ (Branch `fix/contacts-group-remove`, braucht Automation-Freigabe für Kontakte). Testgruppe gelöscht; Testkontakt löscht der Besitzer von Hand. Messages-Namen live ✅ (19 von 27 Teilnehmern). Notizen bleiben unerreichbar (Apple-Entitlement). Gegenstück icloud-mcp #10. Linux: ✅ 28.11. via icloud-mcp #10 (Branch `feat/linux-contacts-groups`): Gruppen-Tools und `normalize_phones` mit gleichen Eingabe-Schemas wie macOS, Gruppen-IDs `icg1.`; Schreib-Tools brauchen `contacts.write` (fehlen im Nur-Lese-Modus von icloud-mcp). Ratenlimit: icloud-mcp erlaubt ca. 20 Schreibvorgänge/min (Burst 3), `normalize_phones` mit `apply` speichert pro Aufruf nur wenige Kontakte, der Rest kommt als `failed` mit `rate_limited` (plus `retryContactIds`) → nach ca. 1 min mit diesen IDs erneut aufrufen; Orchard wartet nicht selbst. Max. 100 Kontakte pro Aufruf. Nur Fake-Backend-Tests, nicht live getestet. |
| 21 | Kein Tool listet alle Kontakte auf; die DQM-Runde (`~/Repositories/kontakte-dqm`) braucht einen vollständigen Durchgang (Duplikate, fehlende Firma) (gemeldet 27.11.). | `contacts.list_contacts`: alle Kontakte nach Name sortiert, bis 500 pro Aufruf, mit Paging; teilt die Logik mit `list_group_members`. | 2 · ✅ 27.11. Branch `feat/contacts-list`, 88 Tools. Gegenstück icloud-mcp #11. Linux: ✅ 28.11. via icloud-mcp #11 (`list_contacts`, Branch `feat/linux-list-contacts`; Paging mit `nextOffset`, max. 2000 Kontakte pro Scan, ohne `addressLabels`). |
| 22 | **Bug:** Kontakte mit Notiz lassen sich über das Framework nicht speichern: Cocoa-Fehler 134092, weil das Speichern die Notiz lädt und dafür ein Apple-Entitlement fehlt (gefunden 27.11. in der DQM-Runde, 6 von 99 Kontakten). Betrifft `normalize_phones` und `update_contact`. | Rückfall über AppleScript der Kontakte-App mit Prüfung danach. | 2 · `normalize_phones` ✅ 27.11. (Branch `fix/normalize-phones-notes`, live mit Testkontakt + Notiz geprüft). Live in der DQM-Runde: 22 Kontakte nachgeholt. Danach Zeitbudget (40 s, Rest als `timeBudget`) und `viaContactsApp` ✅ 27.11. Bekannte Grenze: Die Kontakte-App speichert ein leeres Label immer als «Phone». `update_contact` ✅ 27.11. (Branch `fix/update-contact-with-note`): gleicher Rückfall für Namen, Firma, Abteilung, Funktion, Geburtstag (auch ohne Jahr und leeren), Telefon, E-Mail und URL, danach Abgleich aller Felder; mit Testkontakt + Notiz live geprüft, Notiz bleibt. Dazu: `previous` nennt jetzt auch Felder, die vorher leer waren. |
| 23 | `normalize_phones` gruppiert nur Schweizer Nummern (`+41 79 123 45 67`), ausländische kommen als ein Block (`+49…`) (DQM-Runde 27.11.) | Gruppierung für häufige Länder (z. B. DE, AT, FR, IT) nach dem jeweiligen Nummernplan, sonst unverändert lassen. Klein, nur Darstellung. | ✅ 27.11. Branch `feat/foreign-phone-format`. Gruppiert CH, LI, DE (Mobil 15x/16x/17x, Berlin/Hamburg/Frankfurt/München), AT (Mobil 6xx, Wien), FR, IT (Mobil), NL (Mobil), UK (Mobil), US/CA; unklare Formen bleiben ein Block. 27.11. Nachtrag, Branch `feat/regroup-compact-international`: auch bereits internationale Blöcke ohne Leerzeichen (`+4917600000000`) werden gruppiert, wenn die Form klar ist; Werte mit eigenen Leerzeichen oder Trennzeichen bleiben unverändert. |
| 24 | Labels bestehender Telefonnummern lassen sich nur über Entfernen + Hinzufügen ändern (Reihenfolge ändert sich); Wunsch des Besitzers 27.11. für DQM-Runde R6 (mobile / home / work) | `contacts.set_phone_labels`: pro Kontakt `{value, label}`, Vergleich über Ziffern, fehlende/mehrfache Nummer → Kontakt übersprungen, Vorschau mit previous, Batch bis 500, Kontakte mit Notiz über die Kontakte-App (setzt das gewünschte Label, nicht «Phone»). | 2 · ✅ 27.11. Branch `feat/contacts-phone-labels`, 89 Tools, live am Testkontakt mit und ohne Notiz geprüft. Speicher-Ablauf (Batch → einzeln → Kontakte-App, Zeitbudget) jetzt gemeinsam mit `normalize_phones`. |
| 25 | **Bug:** `set_phone_labels` mit `apply` und 200 Kontakten endete mit «apple-bridge timed out after 60000ms», ohne Liste gespeicherter/fehlgeschlagener Kontakte; gespeichert war mehr als gemeldet (DQM-Runde R6, 28.11.). Ursache: Das Zeitbudget (40 s) galt nur für den Start eines Rückfalls, jeder Kontakte-App-Aufruf durfte danach noch 40 s laufen (bis ~79 s). | Eine Frist pro Aufruf (`ContactsAppDeadline`): Rückfälle starten bis 40 s, jeder osascript-Aufruf bekommt nur die Restzeit bis 50 s (höchstens 40 s). Nach jedem Kontakte-App-Aufruf, auch bei Timeout oder Fehler, Rücklesen über das Framework: gespeichert → `saved`, sonst `failed` mit `contactsAppTimeout` bzw. dem bisherigen Code. Gilt für `normalize_phones`, `set_phone_labels`, `update_contact` und Entfernen aus Gruppen. | 2 · ✅ 28.11. Branch `fix/contacts-app-deadline`, Tests grün (247), Fristrechnung und Einordnung als Unit-Test. Live am Testkontakt mit Notiz: `set_phone_labels` hin und zurück (3.8 s / 37.3 s), `update_contact` hin und zurück (11 s / 18 s), alles unter 55 s. icloud-mcp hat keinen solchen Rückfall. |
| 26 | **Bug:** `set_phone_labels` mit `apply` und 318 Kontakten lief trotz #25 wieder in «apple-bridge timed out after 60000ms»; danach 132 gespeichert, 186 offen (DQM-Runde R6, 28.11.). Ursache: Die Frist aus #25 galt nur für Kontakte-App-Rückfälle; die Framework-Speicherschleife (Batch → einzeln, über alle 50er-Blöcke) lief ohne Frist weiter. | Dieselbe Frist pro Aufruf (`ContactsWriteDeadline`, vorher `ContactsAppDeadline`) für jeden Speicherschritt: Batch, Einzelspeicherung und Rückfall starten nur bis 40 s; nicht gestartete Kontakte, auch spätere Blöcke, kommen als `failed` mit `timeBudget`. Gilt für `normalize_phones`, `set_phone_labels`, `update_contact` und Gruppenmitglieder. Test-Override `ORCHARD_TEST_CONTACTS_START_BUDGET` (nur senken, Standard aus). | 2 · ✅ 28.11. Branch `fix/contacts-loop-deadline`. Schleifen-Entscheid als Unit-Test mit simulierter Zeit (318 Kontakte). Live am Testkontakt: mit Override 0 → `timeBudget`, nichts geändert (0.2 s); normal hin und zurück 1.3 s / 1.9 s (über Kontakte-App, Notiz). Batch von 50 nur mit echten Kontakten messbar, daher nicht gemessen; Reserve 20 s. |
| 27 | **Sicherheit:** macOS-Automation-Freigaben (AppleEvents an Mail, Notes, Kontakte-App, iWork) hängen nicht an Orchard. In Claude Desktop fragt macOS nach «node» (gesehen 02.12.), in Claude Code gilt die Freigabe für `claude`. Damit erben andere Node-Programme bzw. jeder Bash-Befehl von Claude Code den Zugriff (gemeldet 02.12.). | AppleEvents nur noch aus `AppleBridge.app` senden, die macOS fragt dann nach «Orchard» (Analyse und Schritte im Abschnitt «Eigene TCC-Identität»). | 4 · Analyse ✅ 02.12. Umsetzung wartet auf das OK des Besitzers. |
| 28 | Kalender lassen sich nicht anlegen. Für das Projekt Calancatal sollte ein eigener iCloud-Kalender «Calancatal 2027» entstehen, den der Besitzer mit einer Person teilt; Orchard kann nur Termine in bestehenden Kalendern schreiben (gefunden 06.12.). | `calendar_create_calendar` (EventKit `EKCalendar(for: .event, eventStore:)`): Titel, Farbe, Quelle/Konto wählbar (Standard iCloud, sonst Fehler statt stillem Rückfall auf «Auf meinem Mac»), Rückgabe der Kalender-ID. Kein Löschen von Kalendern. Teilen geht über EventKit nicht (keine API) → bleibt beim Besitzer in der Kalender-App; im Tool-Text erwähnen. Gegenstück icloud-mcp #14 (CalDAV `MKCALENDAR`). | 3 · offen |
| 29 | Kein Tool zeigt Speicherbelegung. Beim Mac-Aufräumen (09.12.2026) brauchten `df`/`du` per Bash mehrere Minuten über `~`, ohne Zwischenstand. | `files.disk_usage`: freier Platz je Volume (`/System/Volumes/Data`) und die grössten Einträge unter einem Pfad (`depth`, `top`), nur unter Home; Zeitbudget mit `partial: true` (wie #16); echte Grösse in Blöcken (dünn besetzte Dateien wie Xcode-`CompilationCache.noindex` melden sonst riesige Scheingrössen). Kein Zugriff auf andere Benutzer-Homes. | 5 · offen. Linux/icloud-mcp: kein Gegenstück nötig (lokal). |
| 30 | Duplikate lassen sich nicht finden. `files.search` (Spotlight) kann weder nach Grösse noch nach Inhalt gruppieren; 15 000 Dateien per Bash `shasum` (Perl) waren zu langsam, `md5` ging (09.12.2026). | `files.find_duplicates`: Pfade/Ordner + `minSize`; zuerst nach Grösse gruppieren, nur gleiche Grössen hashen; Gruppen mit `size`, `paths`, `reclaimable` zurückgeben, Vorschlag des Originals (ohne «2»/«Kopie» im Namen, flachster Pfad); Ausschluss von `*.photoslibrary`, `*.bundle`, `.git`; Zeitbudget mit `partial` und `unhashed`. Nur lesen, löscht nichts. | 5 · offen. Kein icloud-mcp-Gegenstück. |
| 31 | `files.trash` nimmt nur einen Pfad und gibt keine Zuordnung zurück; `files.move` kann Batch (50), aber kein Papierkorb-Ziel mit erhaltener Ordnerstruktur und Kollisionsschutz (gleiche Dateinamen überschreiben sich im Papierkorb). Rückgängig machen war beim Aufräumen nur per Handarbeit möglich. | `files.trash` mit `paths` (Batch bis 200) und `keepStructure: true` (Unterordner `Aufraeumen-<Datum>/…` im Papierkorb, nie überschreiben); Rückgabe `mapping: [{from, to}]` und `skipped` mit Grund; optional `verifyKeep` (Pfad, der inhaltsgleich bleiben muss: Hash-Vergleich vor dem Verschieben, nützlich für Duplikate). Kein endgültiges Löschen. | 5 · offen. Kein icloud-mcp-Gegenstück. |
| 32 | Es gibt keine Liste installierter Apps mit Grösse und letzter Nutzung (`kMDItemLastUsedDate`); per Bash lieferte `mdls` für alle Apps `(null)`. | `files.list_apps`: `/Applications` und `~/Applications` mit Grösse, Version, `lastUsed` (leer = `unknown`, nie als «ungenutzt» deuten), sortierbar nach Grösse. Nur lesen. | 5 · offen. Kein icloud-mcp-Gegenstück. |
| 33 | Leere Ordner und Office-Lockdateien (`~$*.xlsx`, `.~lock.*`) lassen sich nicht gezielt finden. Pauschales Löschen leerer Ordner wäre falsch: ROLI, fxpansion und `.numbers`-Pakete brauchen leere Ordner (09.12.2026). | `files.find_junk`: `kind: emptyDirs \| lockFiles`, mit Ausnahmeliste für App-Pakete (`.numbers`, `.pages`, `.key`, `.bundle`, `.app`, `.photoslibrary`) und `Application Support`; Lockdateien nur, wenn die zugehörige App nicht läuft. Nur lesen, Aufräumen über #31. | 5 · offen. Kein icloud-mcp-Gegenstück. |

## Doppelarbeit 18.–20.11.2026 (erledigt)

- Cloud-Sessions 18./19.11. und die Mac-Session 20.11. haben #8–#12 parallel gelöst, weil die Cloud-Arbeit nicht auf `main` lag. Entscheid 20.11.: Mac-Version bleibt. Cloud-Stände archiviert unter `archive/cloud/fix/contacts-usage-description`, `archive/cloud/fix/doctor-via-app-bundle`, `archive/cloud/fix/calendar-local-day-window`, `archive/cloud/docs/permission-dialog-hint`, `archive/cloud/claude/inspiring-cray-n2nrrt`, `archive/cloud/claude/nice-hamilton-yu3ghi`.
- Hinweis aus der Cloud-Session: Ab macOS 14 erwartet `requestFullAccessToEvents`/`…Reminders` die Keys `NSCalendarsFullAccessUsageDescription` und `NSRemindersFullAccessUsageDescription`. ✅ 20.11. ergänzt (Branch `fix/full-access-usage-keys`, in `main`, Metadaten-Test). Bridge noch nicht neu gebaut, weil jeder Neubau die macOS-Dialoge erneut auslöst; beim nächsten Build am Mac mitnehmen.
- Upstream (l22-io) reviewt seit Juni 2026 keine PRs. Fremde offene PRs überschneiden sich: #13 `calendar.create_event` (nur Anlegen) mit #5, #15 «inbox of account»-Fix mit Mail-Code von #3.

## Branches (Stand 20.11.2026, gepusht nach `origin`)

| Branch | Basis | Inhalt | Upstream-PR (nur durch Yanik) |
|---|---|---|---|
| `fix/doctor-via-app-bundle` | `main` | #10 | ja |
| `fix/contacts-usage-description` | `main` | #8 | ja |
| `fix/mail-search-locator` | `main` | #3 | ja |
| `fix/local-time-dates` | `main` | #11 | ja |
| `fix/permission-prompt-timeout` | `main` | #13, #9 | ja |
| `feat/mail-move-create-mailbox` | `main` | #1, #2 | ja, nach Live-Test |
| `feat/mail-flag-read-status` | `main` | #7 | ja, nach Live-Test |
| `feat/mail-list-messages` | `fix/local-time-dates` | #4 | ja, nach #11 |
| `feat/calendar-write` | `fix/local-time-dates` | #5 | ja, nach #11 und Live-Test |
| `feat/reminders-update` | `fix/local-time-dates` | #6 | ja, nach #11 und Live-Test |
| `feat/calendar-compact-output` | `main` | #12 | ja |
| `feat/mail-draft-attachments` | `main` | #14 | nein (nur Fork) |
| `fix/mail-search-partial-results` | `main` | #16 | nein (nur Fork) |
| `feat/mail-export-message` | `main` | #15 | nein (nur Fork) |
| `feat/mail-export-multi` | `main` | #15 | nein (nur Fork) |
| `fix/save-attachment-default-dir` | `main` | #17 | ja (Bug auch upstream) |
| `feat/messages-read` | `main` | Phase 6 iMessage | nein (nur Fork) |
| `fix/full-access-usage-keys` | `main` | macOS-14-Keys für EventKit | ja |
| `fork/local` | `main` | früher Sammelbranch; seit 20.11. ist `main` gleich weit, `fork/local` nicht mehr nötig | nein |

Upstream-Varianten ✅ 20.11.: Jeder Branch liegt zusätzlich als `pr/<branch>` direkt auf `upstream/main` (eigene Commits per Cherry-Pick, ohne `ROADMAP.md` und Fork-Zeile in `AGENTS.md`). Alle `pr/*` ohne Konflikte, Typecheck sauber, Tests grün (153 + neue Tests). `pr/feat/mail-list-messages`, `pr/feat/calendar-write` und `pr/feat/reminders-update` bauen auf `pr/fix/local-time-dates`. Gepusht, aber kein Upstream-PR durch Claude. Jeder Branch hat einen eigenen `## [Unreleased]`-Block im `CHANGELOG.md` und eigene Tool-Zahlen in README/AGENTS/CONTRIBUTING. Beim Zusammenführen gibt es dort einfache Konflikte.

**Berechtigungen:** Lokale Builds werden seit 27.11. mit «Orchard lokal» signiert (#19), die Freigaben überstehen Neubauten. Claude Code startet seit 27.11. den lokalen Build (`build/index.js`): Ein Neubau wirkt damit in allen neuen Sessions, also nur von `main` bauen.

## Phasen

| Phase | Inhalt | Status |
|---|---|---|
| 1 Setup | Fork ✅ 13.11. · Build + Tests auf dem Mac ✅ 20.11. (153/153) · Bugs #8 und #10 ✅ 20.11. (Branches, nicht gepusht) · Claude-Code-Config (user scope in `~/.claude.json`) zeigt auf den lokalen Build ✅ 27.11. (88 Tools über MCP geprüft) · Claude Desktop (normale Chats): Eintrag `orchard` in `claude_desktop_config.json` auf denselben Build ✅ 27.11., wirkt nach Neustart der App | ✅ 27.11.2026 |
| 2a Mail | #1, #2 | ✅ 20.11.2026 (Branch, live nur ohne echte Verschiebung getestet) |
| 2b Mail | #3, #4, #7 | ✅ 20.11.2026 (Branches) |
| 2c Mail | #14, #15, #16, #17 | ✅ 28.11.2026 |
| 3 Kalender & Reminders | #5, #6, #11, #12 | ✅ 20.11.2026 (Branches). Live ✅ 27.11.2026 (#5, #6, #11). |
| 4 Abschluss | Tests, README, #9, Version taggen | #9 ✅ 20.11. · alles gepusht ✅ 20.11. · Live-Tests am Mac ✅ 27.11. (Kalender #5, Reminders #6, Mail markieren #7, Messages #18) · `mail_move` + `mail_create_mailbox` live getestet ✅ 28.11. · Version `v0.6.5-fork.1` getaggt ✅ 28.11. · ✅ 28.11.2026 |
| 5 Linux | siehe unten | Schritte 1–6 ✅ 20.11.2026 (Branch `feat/linux-icloud-backend`, in `main`). Offen: Test auf einem echten Linux-Rechner gegen iCloud. |
| 7 Linux-Dauerbetrieb | siehe unten | offen (27.11.2026) |
| 6 Messenger | siehe unten | Recherche ✅ 27.11. · iMessage lesend ✅ 27.11. (Branch `feat/messages-read`), live geprüft ✅ 27.11.: 20 Chats, 1698 Nachrichten alle mit Text oder Anhang, jede Abfrage unter 200 ms; Kontaktnamen fehlen, solange AppleBridge.app keinen Kontaktzugriff hat · Matrix wartet auf Entscheid zu den Bridges |

Hinweis: Phase 1 muss vor den anderen laufen. Fällt sie später, verschieben sich die übrigen.

## Eigene TCC-Identität für AppleEvents (#27)

Aufgenommen 02.12.2026. Anlass: In Claude Desktop erschien die Frage «"node" möchte Notes.app steuern».

### Befund (am laufenden System geprüft, 02.12.2026, nichts an TCC geändert)

macOS ordnet eine AppleEvent-Freigabe dem «verantwortlichen Prozess» zu, nicht dem Prozess, der das Event sendet. Ein Kindprozess erbt den Verantwortlichen von seinem Elternprozess. Eigener Verantwortlicher wird ein Prozess nur auf zwei Wegen: Er wird über LaunchServices gestartet (`open`, Doppelklick), oder sein Elternprozess startet ihn mit «disclaim». Geprüft mit `responsibility_get_pid_responsible_for_pid` an den laufenden Orchard-Prozessen:

| Start durch | Prozesskette | Verantwortlich, also Inhaber der Freigabe |
|---|---|---|
| Claude Desktop (normale Chats, `claude_desktop_config.json`) | `Claude` → `Claude.app/Contents/Helpers/disclaimer` → `node build/index.js` | **`node`** (`/opt/homebrew/Cellar/node/<Version>/bin/node`, ad hoc signiert) |
| Claude Code (`~/.claude.json`) | `claude.app` (Claude Code) → `node build/index.js` | **`claude`** (Claude-Code-Binary) |

Die Bridge läuft heute auf zwei Wegen (`src/bridge.ts`):

- **Direkt** (Standard): `node` startet `apple-bridge`. Für Mail, Notes, Numbers, Pages, Keynote und den Kontakte-App-Rückfall startet `apple-bridge` wiederum `osascript` (`OsascriptRunner.swift`). Alle drei erben den Verantwortlichen von `node`. Die AppleEvents kommen technisch von `osascript`, die Freigabe gilt aber für `node` bzw. `claude`.
- **Über `AppleBridge.app`** (`open -W -n -a … --args … --output <Datei>`): LaunchServices startet die App, die damit selbst verantwortlich ist (`io.l22.apple-bridge`, signiert mit «Orchard lokal», #19). So laufen heute nur `messages_*`, `system_doctor` und der Rückfall bei «access denied» (Kalender, Reminders, Kontakte). Von den AppleEvents läuft heute nur die App-Prüfung des Doctors so (`tell application … to return name`).

Folgen:

- Claude Desktop: Die Freigabe gilt für das Homebrew-`node`. Jedes andere Node-Programm, das ohne eigenen Verantwortlichen läuft, steuert damit ohne Rückfrage Mail und Notes, zum Beispiel ein anderer MCP-Server in Claude Desktop. Weil `node` ad hoc signiert ist, fragt macOS ausserdem nach jedem `brew upgrade node` neu.
- Claude Code: Die Freigabe gilt für `claude`. Jeder Bash-Befehl einer Claude-Code-Session (`osascript -e 'tell application "Mail" …'`) und jeder andere MCP-Server erbt sie. Das ist breiter als der Fall mit `node`.
- Kalender, Reminders und Kontakte (EventKit/Contacts) sind nicht betroffen: Direkt ohne Freigabe kommt «access denied», danach greift der Rückfall über die App.

### Optionen

| Option | Was | Aufwand | Bewertung |
|---|---|---|---|
| A | **AppleEvents nur über `AppleBridge.app`:** Alle Profile in `src/safety.ts`, deren Befehle `osascript` starten (`mail*`, `notes`, `numbers*`, `pages*`, `keynote*`, Kontakte-Schreiben mit Kontakte-App-Rückfall), erhalten `preferApp: true`. Dazu im `Info.plist`: `NSAppleEventsUsageDescription` und Anzeigename «Orchard» (`CFBundleName`/`CFBundleDisplayName`). Die Bundle-ID bleibt `io.l22.apple-bridge`, damit Kalender-, Kontakt- und Vollzugriff-Freigaben gültig bleiben. | klein: TypeScript, ein Plist und Tests; der Weg existiert schon | **Empfohlen.** Nutzt den vorhandenen, stabil signierten Helfer (#19). Kosten gemessen am 02.12.: ca. 90 ms pro Aufruf statt 65 ms, kalt einmal ca. 470 ms. Bei AppleScript-Laufzeiten von Sekunden fällt das nicht ins Gewicht. |
| B | **Disclaim-Start statt `open`:** `apple-bridge` startet sich beim Aufruf über `posix_spawn` mit `responsibility_spawnattrs_setdisclaim` selbst neu (wie Claudes `disclaimer`). Dann ist das Bundle-Binary verantwortlich, und stdio bleibt erhalten (keine Ausgabedatei, kein `open -W`). | mittel: Swift, private API | Später, falls A Probleme macht (z. B. `open -W` meldete im Test einmal «Unable to block on applications (kevent)»). Die private API kann sich mit macOS-Updates ändern. |
| C | **Eigenes Binary für den MCP-Server** (Node-SEA o. ä.) bzw. **Launcher-App für `node`** | mittel bis gross | Verworfen. Ein Binary, das Claude Code direkt startet, bleibt unter `claude` verantwortlich. Als `.app` über `open` gestartet, fehlt stdio für MCP. Die Signatur müsste bei jedem Build neu gemacht werden. |
| D | **Developer-ID-Signatur** statt «Orchard lokal» | Kosten für das Apple-Entwicklerkonto | Nicht nötig: Für TCC reicht die stabile lokale Signatur (#19). Nur sinnvoll, wenn Orchard verteilt werden soll. |

Folgen für die Clients: keine. `~/.claude.json` (Eintrag `orchard`) und `claude_desktop_config.json` starten weiter `node …/build/index.js`. Die Identität kommt aus `AppleBridge.app`. Die App läuft weiter ohne Hardened Runtime (`scripts/sign-app.sh` setzt kein `--options runtime`). Kommt diese später dazu, braucht sie das Entitlement `com.apple.security.automation.apple-events`. Der Linux-Pfad (`src/icloud/`, icloud-mcp) bleibt unberührt, weil er keine AppleEvents nutzt.

### Nächste Schritte (Umsetzung erst nach OK des Besitzers)

1. Branch `fix/apple-events-via-app`: `preferApp: true` für alle osascript-Profile setzen. Vorher in `swift/Sources/AppleBridge/` prüfen, welche Befehle `OsascriptRunner` nutzen (Stand 02.12.: Mail, Notes, Numbers, Pages, Keynote, ContactsWrite, Doctor; Files nicht). Dazu `NSAppleEventsUsageDescription` und Anzeigename «Orchard» im `Info.plist`, Test, dass diese Profile `preferApp` haben, und einen Metadaten-Test für den Plist-Key. Prüfen, dass `callBridgeViaApp` eine fehlende Ausgabedatei (kevent-Fehler von `open -W`) als klaren Fehler meldet und nicht hängt.
2. Neu bauen (signiert mit «Orchard lokal»). Live je einen Lese-Aufruf für Mail, Notes, Numbers und den Kontakte-App-Rückfall. macOS sollte dann nach «Orchard» fragen, nicht nach `node`. Der Besitzer bestätigt die Dialoge sofort (#9).
3. Prüfen, ob sich ein Bash-Befehl mit `osascript -e 'tell application "Notes" to count notes'` danach ohne Freigabe für `claude`/`node` noch durchmogelt. Das erklärt, ob Schritt 4 nötig ist.
4. Alte Freigaben für `node` und `claude` unter «Automation» entfernt **der Besitzer selbst** (Systemeinstellungen > Datenschutz & Sicherheit > Automation) oder mit `tccutil reset AppleEvents` (setzt **alle** Automation-Freigaben zurück, nur mit ausdrücklichem OK). Claude ändert die TCC-Datenbank nie.
5. `docs/app-safety-audit.md` und README-Abschnitt «Permission dialogs» nachführen.

icloud-mcp: kein Gegenstück nötig. icloud-mcp spricht nur das Netz an (CalDAV/CardDAV/IMAP/SMTP) und nutzt keine AppleEvents, keinen Schlüsselbund und keine TCC-Dienste. Vermerkt in dessen ROADMAP.

## Phase 7: Linux-Rechner als Dauerlösung (unterwegs per iPhone)

Aufgenommen 27.11.2026. Ziel: Auf dem Linux-Rechner läuft dauerhaft eine Claude-Code-Session mit Remote Control. Vom iPhone aus hat sie Orchard (Linux-Weg über icloud-mcp) und Budget. Der Mac muss dafür nicht wach sein.

| Schritt | Inhalt | Status |
|---|---|---|
| 1 | Linux-Rechner als SSH-Verbindung in der Claude-App eintragen (macht der Besitzer), damit Sessions dort laufen können | offen |
| 2 | icloud-mcp Phase 1 auf Linux: eigener Build, Zugangsdaten in `~/.config/icloud-mcp/` (legt der Besitzer an), `--doctor`, Lesen testen | offen |
| 3 | Orchard aus `main` auf Linux bauen (`npm ci --ignore-scripts`, `npm run build:ts`), in `~/.claude.json` eintragen, Phase 5 gegen echtes iCloud testen | offen |
| 4 | Budget-MCP auf Linux (`/usr/bin/budget-mcp`, siehe `budget-planungs-app/docs/INSTALL.md`): Datenbank-Sync zwischen Mac und Linux klären | offen |
| 5 | Claude Code auf Linux dauerhaft laufen lassen (z. B. `tmux` oder systemd-User-Dienst) mit Remote Control, Schlafmodus aus | offen |
| 6 | Lücken auf Linux schliessen, soweit machbar (siehe unten) | offen |

Lücken auf Linux gegenüber dem Mac, nach Nutzen geordnet:

- **Kontakte schreiben** (Gruppen, `normalize_phones`, `list_contacts`): über CardDAV machbar → icloud-mcp #10, #11. Wichtig für die DQM-Runden. `list_contacts` ✅ 28.11. (via icloud-mcp #11); Gruppen und `normalize_phones` ✅ 28.11. (via icloud-mcp #10, Ratenlimit ca. 20 Schreibvorgänge/min: Rest kommt als `failed`/`rate_limited`, erneut aufrufen; nicht live getestet).
- **Reminders:** neue iCloud-Reminders vermutlich nicht über CalDAV → icloud-mcp #3 abklären.
- **Mail-Entwürfe und Export:** icloud-mcp #6, #7. Andere Mail-Konten als iCloud: icloud-mcp #1.
- **Dateien (iCloud Drive):** z. B. über rclone (Backend `iclouddrive`) prüfen; nur lesend beginnen.
- **Notes, Messages, Numbers/Pages/Keynote:** auf Linux nicht machbar (keine Schnittstelle). Dafür bleibt der Mac.

## Phase 5: Linux mit icloud-mcp als Backend

Voraussetzung: icloud-mcp Phase 1 (eigener Build aus dem Fork, Lesen gegen iCloud getestet).

Heute ist Orchard nur für macOS gebaut: `package.json` hat `"os": ["darwin"]`, `scripts/postinstall.sh` baut die Swift-Bridge, und `src/server.ts` registriert alle Tool-Module.

Stand 20.11.2026: Schritte 1–6 umgesetzt (`src/icloud/`, 21 Tools, 208/208 Tests). Geprüft auf dem Mac mit erzwungener Linux-Weiche, Fake-Backend und einem Smoke-Test gegen das echte icloud-mcp-Binary mit lokalen Tools (`icloud_capabilities`, `validate_event`; kein Netz, keine echten Zugangsdaten). Dabei gefunden und behoben: Nach einem Protokollfehler blieb der Kindprozess verwaist. **Offen:** auf Linux mit echten Zugangsdaten testen (Lesen zuerst, dann Schreiben mit Wegwerf-Kalender/-Ordner); Abweichungen zu macOS stehen im README-Abschnitt «Linux».

Plan:
1. **Plattformweiche** in `src/server.ts`: Auf `darwin` bleibt alles wie heute. Auf `linux` werden nur Kalender, Kontakte und Mail registriert. Notes, Reminders, Files, Numbers, Pages und Keynote gibt es auf Linux nicht.
2. **Backend-Client:** Orchard startet icloud-mcp als Kindprozess (stdio) und ruft es als MCP-Client auf (`@modelcontextprotocol/sdk` Client + `StdioClientTransport`). Pfad zum Binary per Umgebungsvariable (z. B. `ICLOUD_MCP_BIN`). Zugangsdaten bleiben in der Konfiguration von icloud-mcp (`~/.config/icloud-mcp/`, Dateien mit Rechten 600). Orchard liest sie nie.
3. **Tool-Abbildung:** Die Orchard-Namen bleiben, damit Clients auf Mac und Linux dieselben Tools sehen. Zuordnung, geprüft gegen icloud-mcp v1.2.0 am 20.11.2026:

   | Orchard | icloud-mcp |
   |---|---|
   | `calendar_list_calendars` | `list_calendars` |
   | `calendar_list_events`, `calendar_today` | `search_events` (Zeitfenster) |
   | `calendar_search` | `search_events` |
   | `calendar_create_event` / `_update_event` / `_delete_event` | `create_event` / `update_event` / `delete_event` (Serien-Semantik abgleichen: Orchard `occurrenceStart` + `span`) |
   | `contacts_search` | `search_contacts` |
   | `contacts_read_contact` | `get_contact` |
   | `contacts_list_groups` | `list_address_books` (nur annähernd) |
   | `mail_list_accounts` | `icloud_capabilities` / Konfiguration (nur iCloud-Konto) |
   | `mail_search`, `mail_unread_summary`, `mail_flagged` | `search_messages` (mit Filtern) |
   | `mail_read_message` | `get_message` |
   | `mail_list_messages` | `search_messages` ohne Text, mit Zeitfenster (prüfen) bzw. `list_mailboxes` für die Ordner |
   | `mail_move` | `move_message` (einzeln), `move_messages` (Batch, im icloud-mcp-Fork `main` seit 20.11.) |
   | `mail_set_flag`, `mail_mark_read` | `set_message_flags` |
   | `mail_create_mailbox` | `create_mailbox` (im icloud-mcp-Fork `main` seit 20.11., upstream fehlt es) |
   | `mail_create_draft`, `mail_save_attachment` | fehlt bzw. anders (`send_message` sendet direkt, nicht als Entwurf). Entwurf mit Anhang als icloud-mcp #6 vorgemerkt. |

4. **Sicherheit:** Die App-Safety-Grenzen aus `src/safety.ts` (Zeit, Ausgabegrösse, breite Anfragen ablehnen) gelten auch für den Linux-Pfad. icloud-mcp standardmässig nur lesend starten (`ICLOUD_MCP_READ_ONLY=true`). Schreibrechte nur gezielt freigeben.
5. **Paket:** `"os"` um `linux` erweitern. `postinstall.sh` überspringt auf Linux den Swift-Build. README-Abschnitt «Linux» ergänzen.
6. **Tests:** Backend-Client mit einem Fake-MCP-Server testen. Diese Tests laufen ohne macOS und ohne iCloud.

Phase 5 bleibt im Fork (Entscheid 19.11.: kein aktives Upstreaming).

## Phase 6: Messenger

Aufgenommen 18.11.2026, Nummer 6 seit 26.11. (Phase 5 Linux war da schon umgesetzt).

Ziel: Nachrichten lesen und Antworten als Entwurf vorbereiten. Zuerst iMessage, danach Signal, WhatsApp, Matrix, Telegram, Instagram-DMs und Facebook Messenger.

**Grundsatz: zuerst bestehende Lösungen suchen und einbinden, nicht selbst bauen.**

Zu prüfen:
- **iMessage:** bestehende MCP-Server oder direkter Lesezugriff auf `~/Library/Messages/chat.db`. Das geht nur unter macOS und braucht Festplattenvollzugriff.
- **Matrix als Drehscheibe:** Mit Bridges (z. B. die mautrix-Familie für WhatsApp, Signal, Telegram, Instagram und Messenger) liefen alle Dienste über **eine** Matrix-Schnittstelle, auch auf Linux. Ein Matrix-Server (Synapse) steht zur Verfügung. Ob Bridges darauf laufen dürfen, klärt der Besitzer selbst ab. Bis dahin nichts auf dem Server einrichten.
- Pro Kandidat festhalten: Lizenz, Wartungsstand, Lesen/Entwurf/Senden getrennt schaltbar, wo Zugangsdaten liegen.

Regeln:
- **Nur lesen und Entwürfe.** Senden macht der Besitzer selbst. Kein Tool, das ohne Bestätigung sendet.
- **Chats Dritter nie ins Repo**, auch nicht in Tests, Fixtures oder Logs. Testdaten nur synthetisch.
- Die App-Safety-Grenzen aus `src/safety.ts` gelten auch hier (Zeit, Ausgabegrösse, breite Anfragen ablehnen).

### Recherche 27.11.2026 (ohne Code, nichts installiert)

Stand GitHub-API am 27.11.2026. Alle MCP-Kandidaten sind junge Ein-Personen-Projekte (0–34 Sterne). Vor einer Nutzung: Code lesen, Version fest pinnen (nie `@latest`), selbst bauen.

**iMessage** (alle lesen `~/Library/Messages/chat.db` direkt und brauchen dafür Festplattenvollzugriff für die App, die den Server startet)

| Projekt | Lizenz | Letzter Push | Lesen / Entwurf / Senden | Bewertung |
|---|---|---|---|---|
| [anipottsbuilds/imessage-mcp](https://github.com/anipottsbuilds/imessage-mcp) | MIT | 25.11.2026 | nur lesen (Suche, Verläufe, Bilder ohne Ortsdaten), `draft_reply` nur als Text | **beste Passung** zur Regel «nur lesen + Entwürfe»; TypeScript, npm |
| [kashyapmanu/imessage-mcp](https://github.com/kashyapmanu/imessage-mcp) | MIT | 20.10.2026 | nur lesen | klein, kaum genutzt |
| [daveremy/imessage-mcp](https://github.com/daveremy/imessage-mcp) | MIT | 04.08.2026 | lesen + senden | Senden widerspricht der Regel |
| [adelaidasofia/imessage-mcp](https://github.com/adelaidasofia/imessage-mcp) | MIT | 23.11.2026 | lesen, Senden per AppleScript mit Bestätigung | Python; Senden müsste weg |
| [tszaks/imessage-mcp](https://github.com/tszaks/imessage-mcp), [shadow173/imessage-mcp](https://github.com/shadow173/imessage-mcp) | MIT | Okt./Nov. 2026 | lesen + senden (tszaks auch Löschen in `chat.db`) | ausgeschlossen |

**Matrix** (für WhatsApp, Signal, Telegram, Instagram, Messenger über mautrix-Bridges; läuft auch auf Linux)

| Projekt | Lizenz | Letzter Push | Lesen / Entwurf / Senden | Bewertung |
|---|---|---|---|---|
| [RoiArthurB/mcp-matrix-ro](https://github.com/RoiArthurB/mcp-matrix-ro) | Apache-2.0 | 01.11.2026 | **nur lesen, im Code erzwungen** (HTTP-Allowlist nur GET + `/search`, getestet; keine Lesebestätigungen); Token als Datei, Cache ohne Nachrichtentexte | **beste Passung**; Go-Binary; E2EE wird nicht erwähnt, darum für unverschlüsselte Bridge-Räume oder ein eigenes Archivkonto |
| [daedalus-sh/matrix-bridge-mcp](https://github.com/santiagotoscanini/matrix-bridge-mcp) | MIT | 11.11.2026 | nur lesen (Bridge-Chats) | Alternative, Go |
| [Antoni-Czaplicki/matrix-mcp](https://github.com/Antoni-Czaplicki/matrix-mcp) | MIT | 23.11.2026 | voller Zugriff inkl. Senden, Löschen, Bridge-Befehle, rohe Admin-API; E2EE | technisch am stärksten, widerspricht aber der Regel; nur mit entfernten Schreib-Tools denkbar |
| [qechris/matrix-mcp](https://github.com/qechris/matrix-mcp) (Rust), [Baho73/mcp-server-matrix](https://github.com/Baho73/mcp-server-matrix) (Python), [elkimek/matrix-bridge](https://github.com/elkimek/matrix-bridge) (GPL-3.0) | | 2026 | lesen + senden | nicht nötig |
| [mautrix](https://github.com/mautrix) whatsapp / signal / telegram / meta (+ neues instagram) | AGPL-3.0 | 26.11.2026 | Bridges, keine MCP-Server | aktiv gepflegt (monatliche Releases). Instagram läuft seit Aug. 2026 nur über die neue Instagram-Bridge, Telegram seit Apr. 2026 als Go-Version. AGPL ist für Selbstbetrieb unproblematisch. |

**Befunde**
- Matrix kennt keine serverseitigen Entwürfe. «Entwurf» heisst dort und bei iMessage: Claude schreibt den Text, der Besitzer sendet selbst. Das deckt sich mit der Regel.
- Festplattenvollzugriff für Claude oder das Terminal ist eine sehr breite Freigabe. Eine eigene Orchard-Lösung (`messages_*`, nur lesend, SQLite in der Swift-Bridge) bräuchte die Freigabe nur für `AppleBridge.app`. Das passt zum bestehenden TCC-Muster, ist aber Eigenbau.

**Empfehlung**
1. **Matrix:** `mcp-matrix-ro` (Apache-2.0, Lesen im Code erzwungen). Voraussetzung: Der Besitzer klärt, ob die mautrix-Bridges auf der Synapse laufen dürfen (siehe oben). Bis dahin nichts einrichten.
2. **iMessage:** Entscheid des Besitzers zwischen (a) `anipottsbuilds/imessage-mcp` nach Code-Review, gepinnt, mit Festplattenvollzugriff für die Claude-App, oder (b) einem schmalen Orchard-Eigenbau, nur lesend, mit der Freigabe nur für `AppleBridge.app`. Empfehlung (b), weil die Freigabe enger ist und es keine fremde npm-Abhängigkeit braucht. Das widerspricht allerdings dem Grundsatz «zuerst bestehende Lösungen», darum entscheidet der Besitzer.

Entscheid 27.11.2026: **iMessage als Orchard-Eigenbau (b)**, dabei von (a) lernen.

### iMessage-Umsetzung ✅ 27.11.2026 (Branch `feat/messages-read`)

- Tools `messages_list_chats`, `messages_read_chat`, `messages_search`, nur lesend: SQLite `SQLITE_OPEN_READONLY` + `query_only`, kein Tool sendet oder markiert. Läuft immer über `AppleBridge.app` (`preferApp`), Festplattenvollzugriff also nur für die Bridge.
- Übernommen aus anipottsbuilds/imessage-mcp (MIT): Aufbau von `attributedBody` (typedstream, zwei Root-Präfixe, Längen-Codierung), begrenzter Leser ohne Objekt-Instanzierung, Pflichtspalten prüfen statt Schema annehmen, Datum in Sekunden oder Nanosekunden ab 2001, `￼` als Anhang-Platzhalter, `busy_timeout`, klare Meldung bei fehlendem Vollzugriff.
- Eigene Entscheide: Tapbacks und Gruppen-Ereignisse ausgeblendet; Anhänge nur Name + Typ, nie Pfade; Kontaktnamen nur, wenn der Kontaktzugriff schon erteilt ist (nie nachfragen); Suche dekodiert höchstens die neuesten 20 000 Nachrichten im Fenster und meldet sonst `partial`.
- Tests mit synthetischer `chat.db` (Blobs von Apples `NSArchiver`, also gegen Foundation geprüft), keine echten Chats im Repo. Datei bleibt nach allen Aufrufen bitgleich.
- **Offen:** Live-Test mit der echten `chat.db`. Dafür muss der Besitzer `AppleBridge.app` den Festplattenvollzugriff geben (Systemeinstellungen > Datenschutz & Sicherheit > Festplattenvollzugriff > +). Live-Test ✅ 27.11. (siehe Phase 6). Claude Code nutzt seit 27.11. den lokalen Build, die Freigabe gilt also für `swift/.build/AppleBridge.app`.
- Nicht übernommen (bewusst): Volltext-Index/Cache, Datenschutz-Modi, Bilder ausliefern, Änderungs-Feed, Bearbeitungshistorie. Bei Bedarf später.

Nächster Schritt: Live-Test iMessage; Entscheid des Besitzers zu den Bridges auf der Synapse (Matrix).
