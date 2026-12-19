# Roadmap des Forks petter1/orchard-mcp

Diese Datei gilt nur für den Fork. Sie soll reichen, damit eine Session ohne Vorwissen weiterarbeiten kann: was offen ist und in welcher Reihenfolge. Technische Repo-Regeln stehen in [AGENTS.md](AGENTS.md), Erledigtes mit allen Live-Test-Notizen in [docs/roadmap-history.md](docs/roadmap-history.md).

- Fork: https://github.com/petter1/orchard-mcp (`origin`)
- Upstream: https://github.com/l22-io/orchard-mcp (`upstream`), MIT, TypeScript + Swift-Bridge
- Schwesterprojekt: https://github.com/petter1/icloud-mcp (Go, iCloud über CalDAV/CardDAV/IMAP/SMTP, siehe dort `ROADMAP.md`)
- Stand 11.12.2026: `main` = upstream 0.6.5 + alle Fork-Änderungen (#1–#26), getaggt bis `v0.6.5-fork.1` (28.11.). 89 Tools (macOS), 29 davon auch auf Linux. `npm test`: 271/271 grün (macOS, 11.12.).
- Upstream geprüft 11.12.2026: `upstream/main` = `0de0967` (19.06.2026), vollständig in `main` enthalten. Upstream reviewt seit Juni 2026 keine PRs.

## Ziel

Orchard im Fork verbessern und lokal nutzen (kein aktives Upstreaming, Entscheid 19.11.). Später läuft Orchard auch auf Linux, mit icloud-mcp als Backend (Dauerlösung, Phase 7).

## Entscheide

| Datum | Entscheid |
|---|---|
| 13.11.2026 | Fork unter `petter1`. ~~Gute Änderungen gehen als PR upstream.~~ Abgelöst durch 19.11. |
| 18.11.2026 | Upstream-PRs und Diskussionen im Upstream-Repo macht nur Yanik, nie Claude (kein Overhead in upstream). |
| 18.11.2026 | Die Linux-Lösung kommt in diesen Fork, nicht in ein eigenes Repo. |
| 18.11.2026 | **icloud-mcp wird auf Linux als Backend eingebunden.** Orchard reicht dort Kalender-, Kontakt- und Mail-Aufrufe an einen icloud-mcp-Prozess weiter. icloud-mcp bleibt ein eigenes Projekt (Go) und bleibt nah am Upstream. Verworfen: den Go-Code nach TypeScript übernehmen, denn dann fielen die Upstream-Updates und Sicherheitsfixes weg. |
| 19.11.2026 | **Kein aktives Upstreaming mehr.** Der Fork darf sich frei entwickeln, upstream kann sich bei Bedarf Commits holen. Upstream-Updates (v. a. Sicherheitsfixes) weiterhin geprüft nachziehen. |
| 19.11.2026 | Roadmap ohne feste Termine, nur Reihenfolge. Sessions arbeiten den nächsten offenen Schritt ab (Abschnitt «Als Nächstes»). |
| 20.11.2026 | Bei #10 und #11 gilt die Mac-Version (Ursache in Swift behoben, live geprüft). Die Cloud-Versionen sind unter `archive/cloud/…` archiviert, Fork-PRs #1 und #2 geschlossen. |
| 20.11.2026 | GitHub immer aktuell halten: jeder fertige Branch und jede Roadmap-Änderung sofort nach `origin` pushen, damit andere Sessions (auch Cloud) keine Arbeit doppelt machen. |
| 27.11.2026 | **Unterwegs (iPhone) über Remote Control, nicht über öffentliche Connectoren.** Eine Claude-Code-Session auf dem Rechner, der Orchard und Budget startet, wird vom iPhone aus gesteuert. Orchard/Budget nie über eine öffentliche Adresse freigeben (Kontakte, Chats Dritter, Kontodaten). Mac heute; **der Linux-Rechner soll die Dauerlösung werden**, weil er besser durchläuft als der Mac. Darum Linux «so gut wie möglich» ausbauen (Phase 7). |
| 11.12.2026 | Roadmap gekürzt: Erledigtes nach `docs/roadmap-history.md`. Neue Lücken der Art «generisches Dateiwerkzeug» (#29, #30, #32, #33) zurückgestellt, siehe «Als Nächstes». |

## Arbeitsregeln für Sessions

- Swift-Bridge bauen und testen geht nur auf macOS (`npm run build`, `npm test`). Auf Linux oder in einer Cloud-Session nur TypeScript bearbeiten, `npm run build:ts`, `npm run lint` und die TS-Tests, die ohne Bridge laufen.
- Eine Änderung pro Branch, Commits auf Englisch. Keine Upstream-PRs durch Claude (Entscheide 18./19.11.).
- **Vor neuer Arbeit:** `git fetch origin`, offene Fork-PRs und diese Roadmap auf `main` prüfen. Nach der Arbeit sofort pushen und die Roadmap auf `main` nachführen (nicht nur im Session-Branch). Erledigtes mit Live-Test-Notizen nach `docs/roadmap-history.md` verschieben, hier nur Status und offene Reste.
- Linux/Cloud: `npm ci --force --ignore-scripts` (wegen `"os": ["darwin"]` und dem Swift-Postinstall), danach laufen `npm run lint` und `npm test`. Der Test «SIGKILL reaches grandchildren» schlägt dort fehl (Prozessgruppen in der Sandbox), auch auf `main`. Swift-Code ohne Build am Mac nicht schreiben.
- **Berechtigungen:** Lokale Builds werden mit «Orchard lokal» signiert (#19), die Freigaben überstehen Neubauten. Claude Code und Claude Desktop starten den lokalen Build (`build/index.js`): Ein Neubau wirkt in allen neuen Sessions, also nur von `main` bauen.
- Nach jedem erledigten Schritt hier den Status nachführen (✅ + Datum).
- **Beide Forks gemeinsam weiterentwickeln (Entscheid 27.11.2026):** Jede neue Funktion oder Lücke in einem Fork auch für den anderen ansehen und dort in der ROADMAP eintragen (Orchard-Tool und icloud-mcp-Gegenstück mit gleicher Bedeutung).
- **Fehlendes Tool → Lücke eintragen (Entscheid 09.12.2026):** Fehlt einer Session in Orchard oder icloud-mcp ein Tool, trägt sie es sofort als Lücke in die ROADMAP des jeweiligen Forks ein (Problem, Verbesserung, Phase, Status «offen») und löst die Aufgabe nicht nur per Umweg. Vorher prüfen, ob schon eine Session am Repo arbeitet (offene Branches/PRs, `git log origin/main`); Roadmap-Änderungen direkt nach `origin/main` pushen. Auch prüfen, ob das Gegenstück im anderen Fork nötig ist. **Was in Orchard gehört:** Zugriff auf Apple-Apps und -Frameworks (Mail, Kalender, Reminders, Kontakte, Notes, Messages, iWork, Spotlight) und auf TCC-geschützte Daten, die nur über die Freigaben von `AppleBridge.app` erreichbar sind. Generische Datei- oder Systemwerkzeuge, die auch per Bash/Skript gehen, gehören nicht hinein (jedes Tool kostet in jeder Session Kontext), sondern als Skript in den passenden Skill.
- **Branches:** Die `pr/*`-Branches (Upstream-Varianten vom 20.11.) und `archive/cloud/*` (Doppelarbeit 18.–20.11.) wurden am 11.12.2026 auf OK des Besitzers gelöscht (17 Branches). Details in der Historie.

## Als Nächstes

Reihenfolge für die nächste Session. Immer den obersten Punkt nehmen, der nicht auf den Besitzer wartet.

1. **Phase 5 live auf Linux gegen echtes iCloud** testen (Lesen zuerst, dann Schreiben mit Wegwerf-Kalender/-Ordner, Kontakte-Gruppen und `normalize_phones`). Vorher keine weiteren Linux-Funktionen bauen: der ganze Linux-Pfad ist bisher nur gegen ein Fake-Backend getestet. Hängt an Phase 7 Schritte 1–3.
2. **#31 `files.trash` als Batch mit Zuordnung** (`mapping`, `keepStructure`, Kollisionsschutz). Gehört in Orchard, weil der Papierkorb über `NSFileManager.trashItem` läuft und Rückgängigmachen sonst Handarbeit ist.
3. **#28 `calendar_create_calendar`.** Nicht mehr dringend: Den Kalender für Calancatal hat der Besitzer am 06.12. von Hand angelegt. Gegenstück icloud-mcp #14.
4. **#34 mehrere Kalender pro Abfrage, #35 `occurrenceStart` in der Ausgabe** (beide Phase 3, klein; #35 zuerst, weil es Fehlgriffe bei Serien verhindert). Danach **#36** Posteingänge aller Konten in einem Aufruf und grössere Batches für `mail_move`, dann **#40** (Notizen-Timeout seit 19.12.), **#39** (gemeldeter `since`-Bug prüfen), **#37**, **#38**, **#41** (alle klein, Filter für den Sessionstart). Danach **#42** WhatsApp nur lesen (grösser, zuerst die Vorabklärungen in Phase 6).
5. **Phase 7** (Linux-Dauerbetrieb) Schritt für Schritt, soweit nicht schon durch Punkt 1 erledigt.
6. **Zurückgestellt: #29, #30, #32, #33.** Das sind generische Dateiwerkzeuge (Speicherbelegung, Duplikate, App-Liste, leere Ordner/Lockdateien). Sie kosten in jeder Session Kontext (schon 89 Tools), stossen an das 60-s-Limit der Bridge und brauchen keine Apple-Freigabe. Besser als Skripte im Skill `mac-bereinigung` (Repo Kalender-und-Tasks). Erst wieder aufnehmen, wenn ein Skript nicht reicht.

## Offene Lücken

Nummern bleiben fortlaufend; icloud-mcp verweist auf sie. Erledigte Lücken #1–#26 stehen in der [Historie](docs/roadmap-history.md).

| # | Problem | Verbesserung | Phase · Status |
|---|---|---|---|
| 27 | **Sicherheit:** macOS-Automation-Freigaben (AppleEvents an Mail, Notes, Kontakte-App, iWork) hängen nicht an Orchard. In Claude Desktop fragt macOS nach «node» (gesehen 02.12.), in Claude Code gilt die Freigabe für `claude`. Damit erben andere Node-Programme bzw. jeder Bash-Befehl von Claude Code den Zugriff (gemeldet 02.12.). | AppleEvents nur noch aus `AppleBridge.app` senden, die macOS fragt dann nach «Orchard» (Analyse und Schritte im Abschnitt «Eigene TCC-Identität»). | 4 · ✅ 11.12.2026 (Option A, live geprüft). Offen beim Besitzer: alte Automation-Freigaben für `node`/`claude` entfernen. |
| 28 | Kalender lassen sich nicht anlegen. Für das Projekt Calancatal sollte ein eigener iCloud-Kalender «Calancatal 2027» entstehen, den der Besitzer mit einer Person teilt; Orchard kann nur Termine in bestehenden Kalendern schreiben (gefunden 06.12.). | `calendar_create_calendar` (EventKit `EKCalendar(for: .event, eventStore:)`): Titel, Farbe, Quelle/Konto wählbar (Standard iCloud, sonst Fehler statt stillem Rückfall auf «Auf meinem Mac»), Rückgabe der Kalender-ID. Kein Löschen von Kalendern. Teilen geht über EventKit nicht (keine API) → bleibt beim Besitzer in der Kalender-App; im Tool-Text erwähnen. Gegenstück icloud-mcp #14 (CalDAV `MKCALENDAR`). | 3 · offen, nicht mehr dringend (Kalender am 06.12. von Hand angelegt) |
| 29 | Kein Tool zeigt Speicherbelegung. Beim Mac-Aufräumen (09.12.2026) brauchten `df`/`du` per Bash mehrere Minuten über `~`, ohne Zwischenstand. | `files.disk_usage`: freier Platz je Volume (`/System/Volumes/Data`) und die grössten Einträge unter einem Pfad (`depth`, `top`), nur unter Home; Zeitbudget mit `partial: true` (wie #16); echte Grösse in Blöcken (dünn besetzte Dateien wie Xcode-`CompilationCache.noindex` melden sonst riesige Scheingrössen). Kein Zugriff auf andere Benutzer-Homes. | – · zurückgestellt (Skript im Skill `mac-bereinigung` statt Tool). Linux/icloud-mcp: kein Gegenstück nötig (lokal). |
| 30 | Duplikate lassen sich nicht finden. `files.search` (Spotlight) kann weder nach Grösse noch nach Inhalt gruppieren; 15 000 Dateien per Bash `shasum` (Perl) waren zu langsam, `md5` ging (09.12.2026). | `files.find_duplicates`: Pfade/Ordner + `minSize`; zuerst nach Grösse gruppieren, nur gleiche Grössen hashen; Gruppen mit `size`, `paths`, `reclaimable` zurückgeben, Vorschlag des Originals (ohne «2»/«Kopie» im Namen, flachster Pfad); Ausschluss von `*.photoslibrary`, `*.bundle`, `.git`; Zeitbudget mit `partial` und `unhashed`. Nur lesen, löscht nichts. | – · zurückgestellt (Skript im Skill `mac-bereinigung` statt Tool). Kein icloud-mcp-Gegenstück. |
| 31 | `files.trash` nimmt nur einen Pfad und gibt keine Zuordnung zurück; `files.move` kann Batch (50), aber kein Papierkorb-Ziel mit erhaltener Ordnerstruktur und Kollisionsschutz (gleiche Dateinamen überschreiben sich im Papierkorb). Rückgängig machen war beim Aufräumen nur per Handarbeit möglich. | `files.trash` mit `paths` (Batch bis 200) und `keepStructure: true` (Unterordner `Aufraeumen-<Datum>/…` im Papierkorb, nie überschreiben); Rückgabe `mapping: [{from, to}]` und `skipped` mit Grund; optional `verifyKeep` (Pfad, der inhaltsgleich bleiben muss: Hash-Vergleich vor dem Verschieben, nützlich für Duplikate). Kein endgültiges Löschen. | – · offen (Als Nächstes Punkt 2). Kein icloud-mcp-Gegenstück. |
| 32 | Es gibt keine Liste installierter Apps mit Grösse und letzter Nutzung (`kMDItemLastUsedDate`); per Bash lieferte `mdls` für alle Apps `(null)`. | `files.list_apps`: `/Applications` und `~/Applications` mit Grösse, Version, `lastUsed` (leer = `unknown`, nie als «ungenutzt» deuten), sortierbar nach Grösse. Nur lesen. | – · zurückgestellt (Skript im Skill `mac-bereinigung` statt Tool). Kein icloud-mcp-Gegenstück. |
| 33 | Leere Ordner und Office-Lockdateien (`~$*.xlsx`, `.~lock.*`) lassen sich nicht gezielt finden. Pauschales Löschen leerer Ordner wäre falsch: ROLI, fxpansion und `.numbers`-Pakete brauchen leere Ordner (09.12.2026). | `files.find_junk`: `kind: emptyDirs \| lockFiles`, mit Ausnahmeliste für App-Pakete (`.numbers`, `.pages`, `.key`, `.bundle`, `.app`, `.photoslibrary`) und `Application Support`; Lockdateien nur, wenn die zugehörige App nicht läuft. Nur lesen, Aufräumen über #31. | – · zurückgestellt (Skript im Skill `mac-bereinigung` statt Tool). Kein icloud-mcp-Gegenstück. |
| 34 | `calendar_list_events` filtert nur einen Kalender (`calendarId`). Für einen Tagesüberblick brauchte es 9 Einzelabfragen (Sessionstart Kalender-Koordination, 11.12.2026). | Parameter `calendarIds: string[]` (bis 10), `calendarId` bleibt kompatibel; dasselbe für `calendar_search`. Linux-Pfad mitziehen. Gegenstück icloud-mcp #15 (`search_events` kennt nur `calendar`, einen Pfad oder alle; `find_free_slots` kann schon kommagetrennte `calendars`). | 3 · offen |
| 35 | Instanzen einer Serie haben in der Ausgabe von `calendar_list_events` dieselbe ID, nur `start` unterscheidet sie; `calendar_update_event`/`_delete_event` brauchen aber `occurrenceStart` (gefunden 11.12.2026). | Pro Instanz ein Feld `occurrenceStart` in der Ausgabe (auch in `detail: "compact"`), genau der Wert, den update/delete erwarten. Der Linux-Pfad liefert es schon (`recurrenceId` von icloud-mcp → `occurrenceStart`, `src/icloud/calendar.ts`); fehlt nur in der Swift-Bridge (macOS). icloud-mcp: nichts zu tun, `search_events` gibt `recurrenceId` pro Instanz aus. | 3 · offen |
| 36 | Ungelesene/neue Mails aller Konten lassen sich nicht in einem Aufruf auflisten: `mail_list_messages` braucht `account` + `mailbox` (ein Postfach pro Aufruf). Die Kalender-Koordination wich beim Sessionstart (11.12.2026) auf AppleScript aus (`messages of INBOX whose date received > cutoff`, 437 Mails über alle Konten). Abgeklärt und kein Fehler: Die Ausgabe hat schon ein ISO-Datum (`date received as «class isot»`, ohne Offset) und `read`; IDs sind bewusst überall die RFC-Message-ID (#3), mit der `mail_move` usw. arbeiten, die Mail.app-`id` wird nicht gebraucht; `unreadCountAvailable: false` in `mail_list_accounts` ist Absicht (Zähler über `mail_unread_summary`). | `mail_list_messages` ohne `account` (bzw. mit `mailbox: "INBOX"` für alle Konten): Posteingänge aller Konten, gemeinsam nach Datum sortiert, mit `since`/`before`, `unreadOnly`, Paging und Zeitbudget mit `partial` (wie #16); `account` pro Mail in der Ausgabe. Dazu das Datum mit Offset ausgeben (`+01:00`, wie beim Kalender), damit kein Client lokal raten muss. `mail_move` nimmt nur 25 IDs pro Aufruf (180 Mails wurden deshalb per AppleScript verschoben): Grenze mit Zeitbudget und `partial` auf 100 anheben. Gegenstück icloud-mcp: nicht nötig (nur ein iCloud-Konto, `search_messages` mit Zeitfenster reicht). | 2 · offen |
| 37 | `reminders_list_reminders` hat keinen Fälligkeitsfilter; bei der Liste «Privat» (639 Einträge) muss alles gelesen und selbst gefiltert werden. `reminders_today` kennt nur heute + überfällig (Sessionstart Kalender-Koordination, 11.12.2026). | `reminders_list_reminders` mit `dueBefore`/`dueAfter` (ISO, lokal wie beim Kalender), Filter in EventKit (`predicateForIncompleteReminders(withDueDateStarting:ending:calendars:)`); `reminders_today` mit optionalem `until` (z. B. Ende Woche). Gegenstück icloud-mcp: hängt an dessen #3 (Reminders über CalDAV abklären). | 3 · offen |
| 38 | `messages_list_chats` hat keinen Filter «seit Datum» (Sessionstart Kalender-Koordination, 11.12.2026). | Parameter `since`: nur Chats mit letzter sichtbarer Nachricht ab diesem Zeitpunkt (SQL auf `MAX(m.date)`, gleiche Sichtbarkeitsregel wie heute). Kein icloud-mcp-Gegenstück. | 6 · offen |
| 39 | **Bug gemeldet, nicht bestätigt:** `messages_read_chat` mit `since` lieferte laut Meldung ältere Nachrichten (Chat ohne Neues: Nachrichten ab 01.12.; anderer Chat: Nachricht vom 28.11. vor späteren) (Sessionstart Kalender-Koordination, 11.12.2026). Code geprüft 11.12.: `since` wird als SQL-Bedingung auf das Datum in Nanosekunden gesetzt und korrekt durchgereicht; mögliche Ursachen: `ORDER BY m.date` mischt alte Sekunden- und neue Nanosekundenwerte (Sortierung, nicht Filter), oder `since` ohne Offset wird anders als lokal gedeutet. | Live mit synthetischer `chat.db` und an der echten DB nachstellen (nur lesen); Sortierung auf denselben Nanosekunden-Ausdruck umstellen; Test für `since` mit Datum ohne Offset. Kein icloud-mcp-Gegenstück. | 6 · zu prüfen |
| 40 | `notes_list_notes` hat keinen Filter «geändert seit» (Sessionstart Kalender-Koordination, 11.12.2026). Seit 19.12.2026 läuft der Aufruf **ohne Ordnerfilter in den Timeout** der Bridge (20 s), am 18.12. ging er noch; pro Ordner (Familie, Privat, Notes) geht es, die übrigen iCloud-Ordner bleiben so ungeprüft. Gebraucht wird «zuletzt geänderte Notizen über alle Ordner» in einem Aufruf. | Parameter `modifiedSince` (ISO), Filter `modification date` im AppleScript (`whose modification date ≥ …` pro Ordner statt alle Notizen zu laden), neueste zuerst, nur Metadaten (Titel, Ordner, Konto, Änderungsdatum, ID). Ordner einzeln abfragen mit Zeitbudget unter dem Bridge-Limit und `partial: true` + `unsearchedFolders` statt Abbruch (Muster wie #16). Kein icloud-mcp-Gegenstück (keine Notizen; geprüft 19.12.). | 2 · offen, Priorität höher (Timeout) |
| 41 | `messages_read_chat` zeigt Link-Vorschauen nur als `pluginPayloadAttachment` ohne URL/Titel; PDF- und Bildanhänge sind nicht lesbar (Sessionstart Kalender-Koordination, 11.12.2026). | Link-Vorschau: URL und Titel aus dem Payload (`payload_data`, LPLinkMetadata) bzw. aus dem Text ausgeben. Anhänge lesen bleibt bewusst aus (Entscheid 27.11.: nur Name + Typ, nie Pfade); falls gewünscht, eigenes Tool mit Entscheid des Besitzers. Kein icloud-mcp-Gegenstück. | 6 · offen |
| 42 | WhatsApp-Chats sind nicht lesbar; beim Sessionstart gibt der Besitzer Screenshots mit (Auftrag 16.12.2026). Phase 6 sah dafür bisher nur Matrix mit mautrix-Bridges vor, was an der Klärung zur Synapse hängt. | `whatsapp_*` wie `messages_*`: Chats auflisten, Chat lesen (mit `since`), suchen, direkt aus der lokalen SQLite-Datenbank der WhatsApp-Mac-App. Kein Senden, kein Gelesen-Markieren, keine eigene Verbindung zu WhatsApp (kein inoffizieller Client wie bei whatsmeow-Servern, darum kaum Sperrrisiko). Vorabklärungen im Abschnitt «Phase 6». Gegenstück icloud-mcp: nicht machbar (kein iCloud-Dienst, auf Linux keine Mac-App). | 6 · offen |
| 43 | **Bug:** Mail-Tools scheitern, sobald eine RFC-Message-ID mit «-» beginnt (z. B. `-…@notifications.google.com`): `mail_move` mit 13 IDs brach zweimal ganz ab mit «AppleBridge.app exited without writing output» (Sessionstart Kalender-Koordination, 18.12.2026). Ursache: Swift ArgumentParser las `--id -abc…` als Option («Missing value for '--id'», Exit 64), die App schrieb keine Ausgabe. Nicht `open`; betraf alle Bridge-Werte (IDs, Suchtexte, Namen, Pfade) auf beiden Wegen. | Alle `@Option` der Bridge mit `parsing: .unconditional` (Listen `.unconditionalSingleValue`), Suchtext von `calendar_search` hinter `--`; `--output` wird nur noch als letztes Paar entfernt. Test `tests/bridge-args.test.ts` (prüft alle Optionen und das gebaute Binary). Live: `mail-message` mit synthetischer Dash-ID über `AppleBridge.app` gibt «Message not found». Gegenstück icloud-mcp: nicht nötig (Werte gehen als JSON-RPC über stdio, keine Kommandozeile; Orchards Linux-Pfad ebenso). | 2 · ✅ 18.12.2026 |

### Offene Reste erledigter Lücken

- **#2:** Mail.app löscht IMAP-Ordner per AppleScript nicht (-10000). Der leere Testordner `Orchard Test` bleibt in iCloud; löschen kann ihn der Besitzer in Mail.app.
- **#16:** Ein einzelnes langsames Postfach lässt sich in `mail_search` nicht unterbrechen (das Zeitbudget greift nur zwischen Postfächern).
- **Phase 6 Matrix:** wartet auf den Entscheid des Besitzers, ob mautrix-Bridges auf der Synapse laufen dürfen.

## Phasen

| Phase | Inhalt | Status |
|---|---|---|
| 1 Setup | Fork, Build + Tests am Mac, lokaler Build in Claude Code und Claude Desktop | ✅ 27.11.2026 |
| 2 Mail | 2a #1, #2 · 2b #3, #4, #7 · 2c #14–#17 | ✅ 28.11.2026, alles live geprüft (2a mit echter Verschiebung 28.11.). Rest: #2, #16 (oben); Bug #43 (Dash-IDs) ✅ 18.12.2026 |
| 3 Kalender & Reminders | #5, #6, #11, #12; offen #28, #34, #35 | ✅ 20.11.2026, live 27.11.2026 |
| 4 Abschluss | Tests, README, #9, Version | ✅ 28.11.2026 (`v0.6.5-fork.1`); #27 ✅ 11.12.2026 |
| 5 Linux | icloud-mcp als Backend | Schritte 1–6 ✅ 20.11.2026, Kontakte-Ausbau ✅ 28.11.; **offen: Live-Test gegen iCloud** |
| 6 Messenger | iMessage lesend, WhatsApp lesend, Matrix | iMessage ✅ 27.11.2026 (live, mit Kontaktnamen); offen #38, #39, #41, #42 (WhatsApp); Matrix wartet auf Entscheid |
| 7 Linux-Dauerbetrieb | Linux-Rechner mit Remote Control | offen |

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

### Umsetzung ✅ 11.12.2026 (Option A, OK des Besitzers 11.12.)

- Alle osascript-Profile in `src/safety.ts` (`mail.*`, `notes`, `numbers`, `pages`, `keynote`, `contacts.write`; `system.doctor` schon vorher) laufen mit `preferApp` über `AppleBridge.app`. Geprüft: `OsascriptRunner` nutzen Mail, Notes, Numbers, Pages, Keynote, ContactsWrite und Doctor; Files und die iWork-Suche (`mdfind`, Profil `files.read`) nicht.
- `Info.plist`: Anzeigename «Orchard» (`CFBundleName`, `CFBundleDisplayName`), `NSAppleEventsUsageDescription`; Bundle-ID unverändert `io.l22.apple-bridge`.
- `callBridgeViaApp`: Kehrt `open -W` vorzeitig zurück (kevent-Fehler), wartet Orchard auf die Ausgabe, solange die App läuft; endet die App ohne Ausgabe, kommt ein klarer Fehler mit der Meldung von `open` statt `ENOENT`. Tests mit einem `open`-Stub.
- Live 11.12. (Worktree-Build, signiert mit «Orchard lokal»): `mail-accounts`, `notes-folders`, `numbers-info` (eine vorhandene Datei, nur lesen) und `contacts-group-create`/`-delete` (Testgruppe) ok. Es kam **kein Dialog**: `io.l22.apple-bridge` hatte die Automation-Freigaben für Mail, Notes und Numbers schon (aus früheren Doctor-Läufen bzw. Freigaben für «apple-bridge»). Der Kontakte-App-Rückfall lässt sich ohne echten Fehlerfall nicht erzwingen; fragt macOS dort einmal, geht der Dialog an «Orchard». Der erste `numbers-info` nach Kaltstart von Numbers scheiterte mit -1700 (Dokument noch nicht offen), der zweite ging; nicht #27-bedingt.
- Latenz pro Aufruf (je 3 Läufe): Mail 843–870 ms über die App gegen 785–799 ms direkt (+ ca. 60 ms); Notes 1,4–2,3 s gegen 1,36–1,42 s, erster App-Lauf 7,9 s (Notes kalt).
- Schritt 3: `osascript -e 'tell application "Notes" to count notes'` aus Bash in Claude Code geht weiterhin, weil `claude` die alte Freigabe noch hat. Erst wenn der Besitzer sie entfernt, fragt macOS bei solchen Bash-Befehlen wieder.

### Ursprüngliche Schritte

1. Branch `fix/apple-events-via-app`: `preferApp: true` für alle osascript-Profile setzen. Vorher in `swift/Sources/AppleBridge/` prüfen, welche Befehle `OsascriptRunner` nutzen (Stand 02.12.: Mail, Notes, Numbers, Pages, Keynote, ContactsWrite, Doctor; Files nicht). Dazu `NSAppleEventsUsageDescription` und Anzeigename «Orchard» im `Info.plist`, Test, dass diese Profile `preferApp` haben, und einen Metadaten-Test für den Plist-Key. Prüfen, dass `callBridgeViaApp` eine fehlende Ausgabedatei (kevent-Fehler von `open -W`) als klaren Fehler meldet und nicht hängt.
2. Neu bauen (signiert mit «Orchard lokal»). Live je einen Lese-Aufruf für Mail, Notes, Numbers und den Kontakte-App-Rückfall. macOS sollte dann nach «Orchard» fragen, nicht nach `node`. Der Besitzer bestätigt die Dialoge sofort (#9).
3. Prüfen, ob sich ein Bash-Befehl mit `osascript -e 'tell application "Notes" to count notes'` danach ohne Freigabe für `claude`/`node` noch durchmogelt. Das erklärt, ob Schritt 4 nötig ist.
4. **Offen beim Besitzer:** Alte Freigaben für `node` und `claude` unter «Automation» entfernt **der Besitzer selbst** (Systemeinstellungen > Datenschutz & Sicherheit > Automation) oder mit `tccutil reset AppleEvents` (setzt **alle** Automation-Freigaben zurück, nur mit ausdrücklichem OK). Claude ändert die TCC-Datenbank nie.
5. `docs/app-safety-audit.md` und README-Abschnitt «Permission dialogs» nachführen.

icloud-mcp: kein Gegenstück nötig. icloud-mcp spricht nur das Netz an (CalDAV/CardDAV/IMAP/SMTP) und nutzt keine AppleEvents, keinen Schlüsselbund und keine TCC-Dienste. Vermerkt in dessen ROADMAP.

## Phase 7: Linux-Rechner als Dauerlösung (unterwegs per iPhone)

Aufgenommen 27.11.2026. Ziel: Auf dem Linux-Rechner läuft dauerhaft eine Claude-Code-Session mit Remote Control. Vom iPhone aus hat sie Orchard (Linux-Weg über icloud-mcp) und Budget. Der Mac muss dafür nicht wach sein.

| Schritt | Inhalt | Status |
|---|---|---|
| 1 | Linux-Rechner als SSH-Verbindung in der Claude-App eintragen (macht der Besitzer), damit Sessions dort laufen können | offen |
| 2 | icloud-mcp Phase 1 auf Linux: eigener Build, Zugangsdaten in `~/.config/icloud-mcp/` (legt der Besitzer an), `--doctor`, Lesen testen | offen |
| 3 | Orchard aus `main` auf Linux bauen (`npm ci --force --ignore-scripts`, `npm run build:ts`), in `~/.claude.json` eintragen, Phase 5 gegen echtes iCloud testen | offen |
| 4 | Budget-MCP auf Linux (`/usr/bin/budget-mcp`, siehe `budget-planungs-app/docs/INSTALL.md`): Datenbank-Sync zwischen Mac und Linux klären | offen |
| 5 | Claude Code auf Linux dauerhaft laufen lassen (z. B. `tmux` oder systemd-User-Dienst) mit Remote Control, Schlafmodus aus | offen |
| 6 | Lücken auf Linux schliessen, soweit machbar (siehe unten) | offen |

Lücken auf Linux gegenüber dem Mac, nach Nutzen geordnet:

- **Kontakte schreiben:** Gruppen, `list_contacts` und `normalize_phones` ✅ 28.11. (via icloud-mcp #10, #11; nicht live getestet). Offen: Kontakte anlegen/bearbeiten und `set_phone_labels` (icloud-mcp #12). Wichtig für die DQM-Runden.
- **Reminders:** neue iCloud-Reminders vermutlich nicht über CalDAV → icloud-mcp #3 abklären.
- **Mail-Entwürfe und Export:** icloud-mcp #6, #7. Andere Mail-Konten als iCloud: icloud-mcp #1.
- **Dateien (iCloud Drive):** z. B. über rclone (Backend `iclouddrive`) prüfen; nur lesend beginnen.
- **Notes, Messages, Numbers/Pages/Keynote:** auf Linux nicht machbar (keine Schnittstelle). Dafür bleibt der Mac.

## Phase 5: Linux mit icloud-mcp als Backend

Umsetzung ✅ 20.11.2026 (`src/icloud/`, Branch `feat/linux-icloud-backend`), erweitert 28.11. um Kontakte-Gruppen, `list_contacts`, `normalize_phones` und Serien (`recurrence`). Auf `linux` registriert `src/server.ts` nur Kalender, Kontakte, Mail und `system_doctor` (29 Tools); Orchard startet icloud-mcp als Kindprozess (`ICLOUD_MCP_BIN`) und liest dessen Zugangsdaten nie. icloud-mcp standardmässig nur lesend; Schreibrechte gezielt über `ICLOUD_MCP_PERMISSIONS`. Abweichungen zu macOS stehen im README-Abschnitt «Linux».

**Offen:** Live-Test auf einem echten Linux-Rechner mit echten Zugangsdaten (Lesen zuerst, dann Schreiben mit Wegwerf-Kalender/-Ordner/-Gruppe). Bisher nur Fake-Backend-Tests und ein Smoke-Test gegen das echte Binary ohne Netz.

Zuordnung, geprüft gegen `src/icloud/` am 11.12.2026:

| Orchard | icloud-mcp |
|---|---|
| `calendar_list_calendars` | `list_calendars` |
| `calendar_list_events`, `calendar_today`, `calendar_search` | `search_events` |
| `calendar_create_event` / `_update_event` / `_delete_event` | `create_event` / `update_event` / `delete_event` (+ `get_event`); Serien als RFC-5545-`rrule`, Orchard `occurrenceStart` + `span` |
| `contacts_search` | `search_contacts` |
| `contacts_list_contacts` | `list_contacts` (Paging mit `nextOffset`, max. 2000 Kontakte pro Scan) |
| `contacts_read_contact` | `get_contact` |
| `contacts_list_groups`, `_list_group_members` | `list_groups`, `list_group_members` (+ `list_address_books` für die IDs) |
| `contacts_create_group` / `_rename_group` / `_delete_group` / `_add_to_group` / `_remove_from_group` | gleichnamig (`contacts.write`) |
| `contacts_normalize_phones` | `normalize_phones` (`contacts.write`, Ratenlimit ca. 20 Schreibvorgänge/min: Rest kommt als `failed`/`rate_limited` mit `retryContactIds`) |
| `mail_list_accounts` | `list_mailboxes` (nur iCloud-Konto) |
| `mail_search`, `mail_list_messages`, `mail_unread_summary`, `mail_flagged` | `search_messages` |
| `mail_read_message` | `get_message` |
| `mail_move` | `move_messages` |
| `mail_set_flag`, `mail_mark_read` | `set_message_flags` |
| `mail_create_mailbox` | `create_mailbox` |
| `system_doctor` | `icloud_capabilities` |
| fehlt auf Linux | `contacts_create_contact`, `_update_contact`, `_set_phone_labels` (icloud-mcp #12), `mail_create_draft` (#6), `mail_export_message` (#7), `mail_save_attachment`, Reminders (#3), Notes, Files, Messages, iWork |

## Phase 6: Messenger (offener Teil)

Ziel: Nachrichten lesen und Antworten als Entwurf vorbereiten. iMessage ist erledigt (Orchard-Eigenbau, `messages_*`, Historie). Offen ist **Matrix als Drehscheibe** für WhatsApp, Signal, Telegram, Instagram und Messenger über mautrix-Bridges. Empfehlung aus der Recherche: `mcp-matrix-ro` (Apache-2.0, Lesen im Code erzwungen). Voraussetzung: Der Besitzer klärt, ob die Bridges auf der Synapse laufen dürfen. Bis dahin nichts auf dem Server einrichten.

**WhatsApp nur lesen (#42)** hängt nicht an Matrix. Vor dem Bau zu klären (am 16.12.2026 noch nichts davon geprüft):

- Pfad und Schema der Datenbank, vermutlich `~/Library/Group Containers/group.net.whatsapp.WhatsApp.shared/ChatStorage.sqlite`, und welche Zugriffsrechte `AppleBridge.app` dafür braucht.
- Chats mit der Funktion «Eingeschränkter Chat» laufen nur auf dem Hauptgerät und fehlen am Mac wohl ganz. Im Tool-Text erwähnen.
- Sprachnachrichten zuerst nur als Anhang mit Dauer anzeigen.
- Das Schema kann sich mit App-Updates ändern: Pflichtspalten prüfen und klar abbrechen statt falsche Daten liefern (wie bei `messages_*`).
- Ideenquellen, Code nicht geprüft, nichts davon installieren: `rubickthemagus/whatsapp-mcp`, `uhgall/whatsapp-mcp` (lesen laut Meldung beide die lokale Datenbank). Vor jeder Übernahme die Lizenz prüfen.

Regeln: nur lesen und Entwürfe, Senden macht der Besitzer selbst; Chats Dritter nie ins Repo (auch nicht in Tests, Fixtures oder Logs); die App-Safety-Grenzen aus `src/safety.ts` gelten auch hier.
