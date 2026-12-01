# Changelog

All notable changes to πui are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

The latest version is shown in the UI under `#/releases`.

## [Unreleased]

### Added

- **Mobile-Layout für Smartphones (≤700px)** — Sidebar wird zum Overlay-
  Drawer (Backdrop, startet zugeklappt, Session-Wechsel/Neu schließen ihn),
  Topbar kompakt (cwd/uptime-Pills aus, Model-Name gekürzt, ≥40px
  Touch-Targets), Modals/Picker volle Höhe, Composer-Textarea 16px (iOS
  verhindert sonst Zoom-on-Focus). Desktop unverändert.

- **Server-seitige Model-Prefs (`/api/model-prefs`)** — Favoriten und die
  clientseitige Allow-List waren localStorage-only (gerätegebunden). Jetzt
  liegt der Stand der Wahrheit im agentDir (`.aiui-models.json`, außerhalb
  jedes cwd), der Client spiegelt nach localStorage und pusht nach jedem
  Write (SettingsPanel, ModelPicker), beim Load zieht er den Serverstand
  (Server gewinnt). Gleiche Geräte-übergreifende Prefs für Handy + Web.

- **Infra-Agent** — `agents/infra/`: Homelab-Wächter mit Snapshot des
  configs-Repos als carried Skill (`skills/infra-knowledge/references/`,
  Allowlist + Secret-Scan + Manifest, Sync per
  `scripts/sync-infra-knowledge.sh`). Model-Pin: deepseek-v4-vision-exp.

- **Host-Actions (ADR-0006 Phase 2 nachgeholt)** — ein Widget-Key kann
  vom Host freigegebene Aktionen deklarieren
  (`hostActions: [{ name, description }]`, Provision-Skript
  `--host-action name=beschreibung`): der Agent bekommt ein
  `host_action`-Tool, dessen Schema genau die allowlisteten Namen kennt —
  der Agent wirkt auf der Host-Seite, nicht nur im Panel. Security-Story
  wie im ADR gefordert: (1) Allowlist pro Key, serverseitig im Tool-Call
  erzwungen; (2) jede Ausführung sichtbar im Widget bestätigt
  (RiskConfirmation-Karte: Warn-Icon, Beschreibung, Args, Checkbox-gated
  Confirm, Ablehnen); (3) Host-JS bekommt nie aiui-Credentials — bei
  Bestätigung feuert das Widget `ai-chat:host-action` an die Host-Seite,
  der Host meldet über `el.resolveHostAction(id, { ok, result })` zurück,
  und das Widget relayt die Antwort mit seinem Token
  (`POST /api/widget/host-action/answer`). Decline erreicht den Host nie;
  Timeout/Abort lösen mit Status statt den Run zu blocken (ask-Tool-
  Muster, `server/host-actions.js`). Demo: `dev/embed-demo.html`.

- **Upload-Fokus: PDF / IMG / MD / TXT — drei Pakete in einem Zug:**
  1. **Attachment-Chips sagen, was mitreist** — Typ-Icon, menschliche Größe,
     PDF-Seitenzahl (best-effort pdfjs beim Upload), Klick öffnet die
     Raw-Vorschau (Bilder/PDF nativ, md/txt als Text). Pure Chip-Mathe in
     `src/lib/attachment-chip.js`.
  2. **Vision-Bridge** (`server/vision-bridge.js`, pi-web-ui-Muster) — der
     Client blockt Attachment-Bilder auf Text-only-Modellen, aber
     @-mentionierte Bilder umgingen den Guard in undefinierte SDK-Fehlerlage.
     Jetzt: ein vision-fähiges Modell beschreibt die Bilder (One-Shot über
     die bestehende `ModelRuntime.completeSimple` — keine neue Dependency),
     die Beschreibung fährt als Text-Evidence mit, die Rohbilder fallen weg.
     Bridge-Modell: `AIUI_VISION_MODEL` sonst erstes Katalog-Bildmodell ≠
     aktuell; Cache `<name>.vision.md` neben der Datei.
  3. **Dokumenten-Bibliothek + `#dokname`** — uploads/ IST die Bibliothek.
     `#` öffnet das Dokument-Autocomplete (`/api/library`), und das Token
     holt den Inhalt DIREKT in den Kontext: Text inline (24k-Cap), PDF über
     den frischen read_pdf-OCR-Cache (24k-Cap) sonst Textlayer (16k-Cap;
     Scans verweisen auf read_pdf), Bilder als Vision-Content (Text-only →
     Bridge). Unaufgelöste `#tags` bleiben einfach stehen.

### Changed

- **Default-Model → `tu@deepseek-v4-vision-exp-284b`** (Reasoning + Vision,
  393k ctx) für neu geseedete agentDirs; Bestands-Dirs auf lubu werden per
  Migration nachgezogen (nur exakte Alt-Default-Treffer).

- **Cache-Keeper gepinnt statt gebaut (pi-pocket-Steal, SDK-Aufholjagd)** —
  die Recherche zeigte: pockets Prompt-Cache-Keeper ist inzwischen **SDK-
  eingebaut** (`core/cache-warmer.js`: Replay des letzten Requests mit
  `maxTokens: 1` bei 90 % der Cache-TTL während Tool-Call-Pausen,
  Mindest-Ersparnis 0.05 $, Modi off/streaming/idle). aiui erbt ihn pro User
  (SettingsManager aus dem agentDir). Der Default-Tempel pinnt jetzt
  explizit `cacheWarming: "streaming"` — bewusst NICHT `"idle"`: Idle-Warming
  würde bei einem Multi-User-Server auch für abgemeldete User Geld verbrennen.
  Bestands-User behalten ohnehin den Default (streaming).

### Added

- **Mid-Run-Model-Switch als e2e-Pin (pi-web #1527-Parität)** — aiui kann es
  per Bauweise (SDK liest das Model pro Request aus `agent.state`;
  `getSessionInfo` liest Live-State, nicht das Session-File; der Picker war
  nie disabled) — jetzt ist es regressionsgesichert: der `--full`-Smoke
  schaltet mitten im Stream auf ein Zweitmodell desselben Providers und
  verlangt bruchfreies Settle + korrektes Live-Status-Modell. Live verifiziert
  (glm-5.3-flash → glm-4.7 mitten im Turn).

- **Ask-Tool mit Choice-Cards (human-in-the-loop)** — das `ask`-Tool lässt
  den Agenten 1–4 strukturierte Rückfragen stellen (je optional 2–6 Choices
  als Buttons, sonst Freitext): `execute()` parkt den Run, ein `ask`-SSE-
  Event liefert die Karten, `POST /api/ask/answer` löst das Promise und der
  Turn läuft mit den Antworten weiter. Timeout/Abort lösen mit einer
  "no answer"-Notiz statt den Run forever zu blocken. Nur Haupt-App —
  Widget-Embeds rendern keine Cards (`ctxFor` verdrahtet ask nur dort).
  `server/ask.js` + `src/components/AskCard.jsx`, e2e-gepinnt.

- **Visitor-Dir-Sweep (ADR-0006 D2 nachgeholt)** — neben der In-Memory-
  Eviction räumt jetzt ein lazy Sweep (max. 1×/h, getriggert aus `ctxFor`)
  die Visitor-Workspace-Dirs ab: eine Instanz fällt komplett, sobald ihre
  neueste Datei (rekursiv) älter als 7 Tage ist. `sweepVisitorDirs` ist rein
  über (root, maxAge, now) und getestet.

### Changed

- **Dedup: Page-Context-Marker + Bild-Extensions haben je ein Zuhause** —
  der Widget-Page-Context-Marker existierte 3× (Server-Komposition,
  Server-Replay-Strip, Widget-UI-Strip) → `shared/page-context.js`: eine
  Quelle, Marker-Drift schlägt nicht mehr unbemerkt durch. Die Bild-
  Extensions-Listen (@-Mention-Regex, Bibliotheks-Kind, ext→mime im
  Prompt-Pfad) lagen dreifach und hatten gedriftet (avif nur in der
  Bibliothek) → benannte Tiers (`IMAGE_EXTS_MENTION`/`IMAGE_EXTS_LIBRARY`)
  + `imageMimeLoose` in `server/mime.js`, Membership unverändert.

### Fixed

- **Tool-Calls stacken turn-weit platzsparend** — erledigte Calls rendern
  als eine klickbare Punkt-Reihe (ein Punkt je Call, rot bei Fehler,
  aufklappbar mit „· hide"-Toggle), der LAUFENDE Call bleibt immer als
  Live-Card mit Stream sichtbar. Default in allen Work-Details-Modi außer
  verbose; Ergebnis-Flächen (Files written, Usage, Follow-ups) bleiben
  offen. Zwei Teilfixes: (1) Live-Turn faltete gar nicht (mode war immer
  „standard"), (2) der Replay baut einen Entry je SDK-Message — jeder mit
  genau einem toolCall — sodass eine Recherche als ~20 „1 tool call"-Zeilen
  stackte; `turnToolCalls` (turn-rail.js, pure) gruppiert die Calls jetzt
  turn-weit an die letzte Tool-Entry, frühere Zeilen unterdrücken ihr Panel.
- **Login normalisiert die Identität** — der Passwort-Login stellte die
  Session mit dem Namen "wie getippt" aus, während die Mail-Link-Flows
  (Verify/Reset) längst normalisiert ausstellen. `Foo@bar.com` vs
  `foo@bar.com` war damit EIN Konto mit ZWEI Quota-Zählern (doppeltes
  Tagesbudget) und zwei Workspace-Dirs. `verifyCredentials` liefert jetzt
  die kanonische Identität (Registered = normalisierte Mail, Config =
  exakter gelisteter Name; bei Doppel-Match gewinnt die Config — sie bleibt
  die primäre Quelle), `/api/login` stellt die Session damit aus.
  Bestandsdaten: beim Login wird ein Legacy-Workspace der alten Schreibweise
  einmalig in den kanonischen Dir gemerged (`mergeDirInto` in
  `server/pi-session.js` — kollisionsfreie Einträge wandern, Kollisionen
  bleiben für Admin-Recovery liegen, leerer Legacy-Dir fällt weg; idempotent).

- **setModel filtert auf der Base, nicht dem Scoped Key** — `setModel`
  gab den Scope-Key (`widget:<name>/<visitor>`) an `modelFilterFor`, während
  alle anderen Stellen `ctxFor(u).base` nutzen — ein `userModels`-Eintrag
  für den Widget-User wäre im `/api/model`-Pfad verfehlt worden. Jetzt
  dieselbe Basis wie `setModelFromRef`/`getAvailableModels`.

- **Committed Entries tragen keine Phase-Flags mehr (CODING_STANDARDS §2)**
  — turn_end/agent_end/agent_settled committeten `current` inkl.
  thinking/thinkingDone/messageComplete/errorMessage in `entries[]`. Ein
  gemeinsamer Commit-Punkt (`commitEntry` im Reducer) stript die Flags
  einmalig und dedupliziert die vier Copy-Paste-Blöcke; `usage` bleibt
  Wert-Bestandteil, das willRetry-Verhalten (KEINE Error-Row während des
  Retrys) ist unverändert und weiter getestet.

### Security

- **assertInside realpath-Pass** — der Pfad-Guard war rein lexikalisch: ein
  im Workspace gepflanzter Symlink (Agent bash/write kann `ln -s` setzen)
  hätte Ziele außerhalb des Workspaces durchgeschmuggelt — relevant v.a.
  bei `AIUI_SANDBOX=0`, wo der Guard die EINZIGE Grenze ist (Seatbelt löst
  Realpaths selbst auf, dort also Gürtel + Hosenträger). Fehlende Pfade
  (Write-Targets resolven vor Datei-Existenz) klettern zum tiefsten
  existierenden Vorfahren; alles andere failt closed. Symlink-Fälle
  (Lese- und Schreib-Pfad durch den Link) getestet.

- **Statische `/uploads`-Mounts hinter `requireAuth`** — der globale
  uploads/-Dir ist eine Legacy-Fläche (Uploads landen längst im
  Per-User-Workspace), wurde aber ungeprüft ausgeliefert: alte
  Pre-Migrations-Dateien wären anonym abrufbar gewesen. Gleich-Origin-
  Previews (Session-Cookie) funktionieren weiter; der No-Auth-Lokalmodus
  passt durch (`requireAuth`).
- **ADR-0004-StT-Text an die Realität angeglichen** — `/api/stt/config`
  (authed) gibt `STT_TOKEN` bewusst an eingeloggte Browser für direktes
  WS-Streaming (`?token=`-Pattern, Browser kann keine WS-Header setzen);
  der ADR behauptete noch "never reaches the browser". Datierter
  Amendment-Abschnitt dokumentiert jetzt die bewusste Entscheidung samt
  Trade-off (Gateway-Nutzung außerhalb der Quota für alle eingeloggten
  User).
- **Session-Switch-Traversal-Gap geschlossen** — `switchToSession` reichte
  den Client-Pfad ungeprüft an die SDK-`switchSession` weiter; rename/delete
  validierten denselben Input über `assertSessionPath`, switch nicht. Damit
  war jede `.jsonl` auf der Platte ladbar — inkl. Sessions anderer Nutzer
  (Replay via SSE, Anhängen ans Ende). Switch läuft jetzt durch denselben
  Guard + Existenz-Check (leere Session statt stiller No-Op, wie rename);
  der Guard ist exportiert und getestet (`server/pi-session.test.js`).

## [0.5.0] — 2026-11-03

### Added

- **E-Mail-Registrierung, Phasen 0–3 (`docs/proposal-email-registration.md`)**
  — der komplette Zyklus vom Proposal bis zum Admin-Panel:
  1. **Mailer** (`server/mailer.js`): env-konfigurierter SMTP-Transport,
     Budget-Caps im Prozess (`MAIL_DAILY_MAX`, `MAIL_PER_MINUTE`, 0 =
     Kill-Switch), Dry-Run unkonfiguriert — Dev/Tests berühren nie das Netz.
     Templates verify/reset/welcome/test: ein CTA, TTL im Mailtext (abgeleitet
     aus `TOKEN_TTL_MS`), Enumeration-safe Ignore-Hints.
  2. **Registrierung** (`server/email-auth.js`): users store
     `~/.aiui-users.json` (atomic 0600, sibling der Auth-Config), verify/reset-
     Tokens (32B, sha256-at-rest, single-use, 30min — Mint invalidiert ältere
     same-purpose Tokens), whole-address-Case-Fold-Normalisierung, OWASP-
     Uniform-Routen (`/api/auth/{config,register,verify,resend,reset-request,
     reset}`), `REGISTRATION_MODE=invite|open|closed` (Default invite), Login-
     Modal mit Register/Forgot-Tabs + `?verify=`/`?reset=`-Deep-Links.
  3. **Day-Cap**: max. neue Accounts pro UTC-Tag (`REGISTER_DAILY_MAX`,
     Default 20, 0 = Kill-Switch) — aus den `created`-Timestamps abgeleitet,
     restart-safe, zählt nur NEUE Accounts.
  4. **Admin-Endpoints** (Phase 3): `GET /api/admin/users` (sanitisierte
     Liste — Hashes verlassen das Modul nie, Day-Cap-Stand, Invite-Usage im
     Invite-Mode), `POST .../quota` (Quota setzen ohne Handedit),
     `POST .../deactivate` (+ Session-Revoke). Admin = `admins`-Array in der
     Auth-Config, sonst erster User (Spec-Formel).

- **Limit gate sichtbar (pi-pocket-Muster)** — das SDK retryt wiederholbare
  Provider-Fehler (429/overloaded, geerbter `retry`-Block: 8 Versuche,
  Backoff bis 60s) — der Client sah davon nichts. Jetzt: `agent_end` mit
  `willRetry` schaltet eine Live-„retrying"-Statuszeile; die Error-Row des
  Fehlversuchs wird erst beim endgültigen Settle committet, echter
  Teilinhalt bleibt erhalten. (3 Reducer-Tests.)

- **Live-Quota-Counter (Konvergenz-Hebel Quota-Sichtbarkeit)** —
  `/api/prompt` pusht nach jedem konsumierten Prompt ein `quota`-SSE-Event
  (auch im 429-Fall — truthful); der Topbar-Zähler lebt statt nur beim
  `/api/me`-Refresh aktuell zu sein und färbt sich am Cap rot. Reset bewahrt
  ihn (tagesbezogen, nicht sessionbezogen).

- **Queue-Erhalt bei Abort (pi-web-ui #834-Muster)** — `abort()` gibt die
  entleerte Queue zurück (`clearQueue()` → `{steering, followUp}`),
  `/api/abort` als `queued`-Texte, InputBar restored sie in den Draft und
  fokussiert. Gestoppte Texte sind nie wieder weg.

- **Tool-Args-Tabelle (pi-web `tool-fields.ts`-Port)** — Tool-Call-Args
  erscheinen als kompakte Tabelle, sobald ALLE Argumente flache Primitives
  sind; jedes verschachtelte Feld → JSON-View (All-or-Nothing, kein
  Per-Tool-Config, kein abgeschnittener Teilbaum). Pure in
  `src/lib/tool-fields.js` (3 Tests).

### Fixed

- **Registrierte User sperren keine Config-Accounts mehr aus** —
  `verifyCredentials` vereinigt beide Credential-Quellen statt den
  registrierten Hash stillschweigend gewinnen zu lassen (Registrierung mit
  gleichem Name wie ein Auth-File-User = Aussperren). Ebenfalls geschlossen:
  ein **pending** (unverifizierter) User konnte sich bisher schon mit seinem
  Passwort einloggen, und deaktivierte Accounts authentifizierten weiter —
  nur `active` zählt jetzt als Credential-Quelle.
- **verify/reset hinter der IP-Wall** — beide Token-Endpoints waren
  unthrottled (Spec §5 verlangt Limiter auf allen vier Auth-Routen); sie
  teilen sich jetzt die Register-Wall, `rate-ip` → 429.
- **Keine echte Mail bei Re-Registrierung einer aktiven Adresse** — der
  „already have an account"-Fake-Token-Link verbrannte Mail-Budget und 404te
  beim Klick; die Uniform-Response leakt ohnehin nichts.
- **Welcome-Mail mit allen drei Spec-Bullets** — Quota, geteilte Modelle vs.
  eigener Key, „agent stays sandboxed to your workspace" (der Sandbox-Verweis
  fehlte komplett); mail-smoke nutzt die echte Deep-Link-Form
  (`?verify=`/`?reset=`) statt der alten Proposal-Pfadform.

### Added

- **Session-Doc-Mgmt: Rename / Export / Delete (Issue session-doc-
  mgmt)** — Sessions sind Dokumente; die Basis-Pflege hängt jetzt direkt
  an der Sidebar-Zeile (Hover-Aktionen): **Rename** inline (Enter/Esc,
  SDK-eigenes appendSessionInfo — persistiert in der JSONL, neueste
  session_info gewinnt, leerer Name cleart), **Export** als Markdown-Download
  (pure Transform in shared/session-export.js mit derselben Entry-Pipeline
  wie der History-Replay — inkl. toolResult-Pairing, Thinking in <details>,
  Tool-Output auf 2000 Zeichen gekappt, Backtick-Fences bombiert; 7 Tests),
  **Delete** zweistufig (Armierung verfällt nach 2,5s; aktive Session wird
  serverseitig abgelehnt und kriegt keinen Button). Server-Guard: Pfad muss
  resolve() unter dem eigenen sessionDir liegen + .jsonl enden (Traversal),
  fehlende Datei → sauberer Fehler (SDK-Falle: open() auf nicht existierende
  Datei + appendSessionInfo ist ein stiller No-Op).
  Sidebar-Titel zeigt jetzt name || firstMessage.

- **Streaming-Robustheits-Pins (Issue streaming-robustness)** — die zwei
  realexistierenden Bruchkanten sind jetzt gepinnt statt nur gelebt:
  (1) Replay-Duplikate: 4 Reducer-Tests — text_delta vor message_start ist
  No-Op; message_start resettet current (kein First-Chunk-Konkatenat);
  session_history ERSETZT (optimistisches user_prompt dupliziert nicht);
  doppeltes session_history-Replay ist idempotent. (2) StrictMode-Doppel-
  Open (App läuft unter React.StrictMode): smoke prüft den Server-Vertrag
  „jede frische Verbindung bekommt session_status gepusht" ×2 parallele
  Connects; smoke:full re-connectet nach echtem Turn und verlangt das
  History-Replay. Nebenfunde: SSE-Data der Lifecycle-Pushes trägt kein
  .type (nur die event:-Zeile) — der smoke-Parser merged jetzt beides wie
  der Browser-Hook.

- **Model-Panel: Refresh + Minimal-Edit-Switches (Issue models-panel,
  pi-web #938/#930)** — `useModels` bekommt `reload()` (harte Netz-
  Refetch: neue Modelle nach models.json-Änderung erscheinen ohne Page-
  Reload; `refresh()` bleibt die reine View-Neuberechnung für Allow-List-
  Wechsel). Refresh-Buttons im ModelPicker (Spinner im Ladezustand) und im
  Settings-Allowed-Models-Kopf. Minimal-edit: versteckte Treffer erscheinen
  bei aktiver Suche DIREKT im Picker — dimmed, „+" schaltet frei (kein
  Settings-Umweg; auf 10 kappbar, nur mit Suchbegriff).
  **Bugfix daneben:** `isModelAllowed` behandelte `[]` als „alle erlaubt" —
  der Settings-Button „None" war ein No-Op (zeigte alles). Jetzt: null =
  alle, [] = nichts (Test auf neue Semantik gepinnt).

- **File-Preview-Pane (Issue file-preview-pane)** — dsh
  ui-sidebar-documentpreview-Muster, aiui-Schnitt: der FileExplorer zeigt
  markdown (.md) und html (.html/.htm/.svg) jetzt als Preview/Source-
  Umschaltung. Markdown rendert durch dieselbe Pipeline wie der Chat
  (mdComponents aus StreamEntry exportiert — eine Pipeline, zwei Flächen);
  HTML läuft als sandboxed iframe vom raw-Endpoint (allow-scripts für Charts,
  ohne same-origin — Agent-Inhalte bleiben origin-isoliert), Source lädt
  on demand nach. Art-Erkennung pure in `src/lib/preview-kind.js` (8 Tests).
  Bilder/PDF unverändert direkt. Live verifiziert am STRABAG-Report-Bündel:
  report.md (H1/Paragraphen gerendert ↔ Quelle `# STRABAG SE…`),
  index.html (iframe-Preview mit sandbox=allow-scripts ↔ Quelle).

- **Shortcut-Hilfe (Ledger-Item 8)** — `Ctrl/Cmd + /` (überall, auch bei
  fokussiertem Composer) oder `?` (wenn der Fokus nicht in einem Eingabe-
  feld sitzt) öffnet die Tastatur-Übersicht: Global/Composer/Chat-Dialog-
  Sektionen mit Keycap-Chips (dsh ShortcutKeys-Optik), Standard-Modal-Pfad
  (useModal: Trap, Esc, Fokus-Rückkehr). Zusätzlich Keyboard-Button in der
  Sidebar-Fußleiste. Bewusst kein nacktes `?` im Composer — dort muss das
  Fragezeichen beim Stellen von Fragen einfach tippen.

- **Work-Details-Modi (Issue work-details-folding)** — dsh § „Turn Process
  Folding", auf aiui übersetzt: Settings → Work Details schaltet die
  Prozess-Sichtbarkeit ABGESCHLOSSENER Turns — `standard` (Status quo:
  Thinking offen, Tool-Cards zu) · `verbose` (alles offen) · `compact`
  (Thinking zu, Tool-Prozess hinter „N tool calls · show"-Zeile, auf
  Demand aufklappbar). Ergebnisse (Files written, Usage-Row, Follow-ups)
  bleiben in jedem Modus sichtbar; das Live-Turn zeigt immer alles.
  Disclosure-Komponenten nutzen Override-Semantik (userOpen=null = Modus
  gilt, manuelle Toggles bleiben). Modus-Wechsel bewahrt die Scroll-
  Distanz vom Ende (Reveal-Muster, live exakt 2000→2000px verifiziert),
  persistiert per localStorage. Widget: kein Prop → standard = exakt heute.

- **Best-of-UX-Batch (Top-Repos, Ledger-Delta 2026-09-28/10-01)** — vier
  S-Items aus pi-web/dsh, alle im Live-Browser verifiziert:
  1. **Gewichtete Turn-Marks** (pi-web #939 „tool-call count badge"):
   Rail-Mark-Höhe wächst mit den Tool-Calls des Turns (sqrt-Skalierung,
   9–22px) — 1-Zeilen-Antwort vs. 45-Tool-Deep-Research auf einen Blick
   unterscheidbar; aria-label nennt die Zahl.
  2. **Browser-Notification bei Turn-Ende** (pi-web; Ledger: E2E-Turns
   375s+): nur bei granted Permission UND verstecktem Tab; Permission-Frage
   beim ersten Prompt-Send (User-Geste); Klick fokussiert den Tab.
  3. **Session pro Tab merken** (pi-web #887): sessionStorage-Key wird bei
   Session-Wechsel gesetzt, beim Reload EINMAL zurückgesprungen — nur wenn
   die Session noch existiert; New Chat räumt den Key ab; parallele Tabs
   behalten jeweils ihre eigene Session.
  4. **PathLabel** (dsh PathLabel): Pfade als gedämpfte Verzeichnisse +
   prägnanter Dateiname (`src/lib/path-label.js`, 5 Tests) — in Tool-Cards,
   Files-written-Chips und @-mention-Dropdown.

- **Per-Turn Token-Usage-Row (Issue per-turn-usage-workdetails)** —
  dsh-Regel „expandable usage row only when every attempt reports safe,
  exact usage": jede abgeschlossene Assistant-Antwort zeigt ihre exakte
  per-attempt Buchhaltung als aufklappbare Zeile (`TurnUsage`, native
  details wie GenericCard): Summary ↑ in / ↓ out / $ at catalog price,
  aufgeklappt cache read/write · reasoning (Teil von ↓) · total.
  Datenlage geklärt via .links/pi: `AssistantMessage.usage` ist SDK-
  Pflichtfeld und im Session-JSONL persistiert — aiui warf es an zwei
  Nähten weg. Jetzt: `fromMessage` übernimmt es in den Replay-Entry
  (conditional spread — ohne usage kein Key), der Reducer stash es am
  message_end (wie errorMessage; Commit-Punkte übernehmen per Spread).
  Ohne exakte usage (alte Records, Widget) rendert die Row schlicht nichts.
  Live verifiziert: DO&CO-Session 44/44 Turns mit Row (↑ 13.2k ↓ 251,
  Breakdown korrekt), Lazy-Session (keine usage) 0 Rows. Keine Server-
  Änderung nötig. Work-Details-Folding → Folge-Ticket work-details-folding.

- **UI-Sprache vereinheitlicht: EN (Issue ui-language-unification)** —
  Entscheidung (Nutzer 2026-10-15): UI-Chrome = Englisch, zentral in neuer
  Copy-Map `src/lib/copy.js` (Seam für ein späteres i18n-Ticket). Migriert:
  Reveal-Older („ältere anzeigen“ → „Show N older“), Canvas-Sektionen
  (Fortschritt/Lücken/Karten → Progress/Gaps/Cards), Gap-Badges (→ not
  public / not searched), Beleg-/Panel-/Version-Tooltips, EmptyState
  „Beispiele“ → „Examples“, GenericCard „Einträge“, Graph-End-Labels.
  Bewusste Ausnahmen (dokumentiert in copy.js + am Code): Agent-Protokolle
  (followUps-Regex + der „Mögliche Vertiefungen“-Head spiegelt deutsche
  Agent-Output-Sektion), Gaps-Klassifizierungs-Regexes (parsen Agent-Text),
  Widget/embed (deutschsprachiges Produkt). Live verifiziert: „Examples“,
  „⟨ Show 50 older ⟩“; grep-frei bis auf die dokumentierten Ausnahmen.

- **Turn-Navigation: Rail am Transkript-Rand (Issue turn-navigation)** —
  dsh-Muster (fixede Marks außerhalb des Chat-Flows, blendet sich bei
  schmalem Transkript aus): `TurnRail` rendert eine Mark pro User-Turn
  (reine Logik `src/lib/turn-rail.js`, 8 Tests); Klick springt zum Turn —
  auch außerhalb des Lazy-Render-Fensters: `visibleCountForJump` deckt das
  Fenster exakt bis zum Ziel auf, ein Effect scrollt nach dem Render auf
  `[data-entry-idx]` (UserEntries tragen ihren absoluten Index). Innerhalb
  des Fensters springt der Klick smooth (reduced motion: instant), außerhalb
  instant (kein Smooth über 5000px). Marks sind native Buttons (Tab/Enter/
  Fokus-Ring), Tooltip + aria-label mit Turn-Nr und Prompt-Schnitt; außerhalb
  liegende Marks sind dezenter. Versteckt sich unter 1180px Fensterbreite.
  Live verifiziert an der 120-Msg-Session: Sprung auf Turn 1 mountet,
  positioniert exakt, JumpToLatest erscheint korrekt.

- **App-weite Toast-Fläche (Issue toast-surface)** — dsh-Regel „transiente
  Ergebnis-Meldungen gehören einem Owner außerhalb der meldenden Fläche":
  neuer `ToastProvider` (`src/components/Toasts.jsx`) in App-Root + reine
  Queue-Logik (`src/lib/toast-queue.js`, 8 Tests: max 3, älteste fliegt,
  id-Guard). InputBars ad-hoc-setTimeout-Notice (`.ib-notice`) ist entfernt —
  Attachment-Cap/Bild-Ablehnung laufen als `warn`-Toasts, STT-Fehler als
  `error`. Escape-Priorität: Modal-Stack und Composer-Abort gewinnen
  (Capture/stopPropagation bzw. defaultPrevented), sonst schließt Esc den
  obersten Toast. Container `role="status"` + `aria-live="polite"`.
  Im Browser verifiziert: realer Pfad (11. Attachment), Stapelung, Esc-Pop,
  Modal-überlebt-toast. Widget/embed bewusst unberührt.

- **Modal-A11y: Fokus-Management für alle Overlays** — dsh-Lektion
  („top-layer Escape and Tab handling, restoring the previous focus on
  close"): neuer `useModal`-Hook (`src/hooks/useModal.js`) ersetzt `useEscape`
  in allen 8 Overlays (ModelPicker, AgentPicker, ForkPicker, FileExplorer,
  SkillsBrowser, ReleaseNotes, SettingsPanel, LoginModal). Tab zirkuliert im
  Dialog (pure `nextTabTarget` aus dem Widget-Trap — eine Funktion, zwei
  Oberflächen), Escape schließt nur das oberste Overlay (Stack), und der
  Fokus kehrt zum Auslöser zurück (Focus-Historie statt Snapshot — der
  Effect läuft nach dem Autofocus der Komponente). Panels tragen jetzt
  `role="dialog"` + `aria-modal` + `aria-label`; Icon-Buttons (Mic, Attach,
  Send, Stop, TTS, Canvas, Logout, Closes) bekommen `aria-label`.
  Im Browser verifiziert: Tab/Shift+Tab verlässt den Dialog nie, Escape
  schließt, Fokus landet wieder auf dem Auslöser.
  Panel-Sweep 2026-10-15 (alle 8 Overlays + Slash/Mention-Menüs grün):
  zwei Nachfolge-Fixes — ForkPicker-TDZ (panelRef vor useModal deklarieren)
  und ReleaseNotes fehlendes panelRef; useModal stellt restoreTo jetzt per
  useLayoutEffect bereit (läuft VOR dem Autofocus der Panels — rassenfrei).

- **UI/UX-Pass (Inspirationen: chatbot-template + deepseek-harness)** —
  "Jump to latest": schwebender Pfeil-Button über dem Composer, sichtbar nur
  wenn der Reader hochgescrollt hat (`!atTail`, dieselbe `isAtTail`-Schluss-Regel
  wie der Autoscroll — chatbot-templates `MessageScrollerButton`, dsh-Regel
  „back-to-bottom sitzt außerhalb des geclippten Transkripts").
  "Reconnecting"-Indikator in der Topbar bei verlorener SSE-Verbindung (dsh
  `ConnectionIndicator`). Laufende Zeilen (Thinking, Tool-Status) bekommen
  statt Blink-Punkt einen ruhigen Highlight-Sweep (dsh `TextShimmer`).
  Grundlagen: sichtbarer Fokusring (`:focus-visible`) +
  `prefers-reduced-motion` (CSS-Animationen aus; JS-Scrolls springen statt
  animieren via neues `src/lib/motion.js`, 5 Tests).

- **Fehler-Turns sichtbar (Widget + Haupt-App)** — Provider-Fehler
  (z.B. „Modell mit ChatGPT-Account nicht unterstützt") waren UNSICHTBAR:
  Content leer, errorMessage am Message-Objekt — fromMessage lieferte null,
  der User sah seine Nachricht, aber nie eine Antwort und keinen Grund.
  Jetzt: Error-Row im Replay (shared/entry.js) UND live (message_end-Stash →
  Commit als Error-Row in beiden Reducern).

- **Visitor-Session-Resume nach Server-Restart (ADR-0006 Phase 2, jetzt echt)**
  — createAgentSessionRuntime startet eine NEUE Session; der frühere
  „Restart-Persistenz"-Smoke war Scheinbeweis (pkill -f traf die Env-Var-
  Cmdline nicht — der alte Server lief weiter). Neuer Resume
  (resumeWidgetVisitor, neueste Session vor Replay/Prompt) + ECHTER
  Restart-Test mit kill -9: Historie vollständig zurück, EIN Session-File
  (keine Fragmentierung pro Restart).

- **Pure Reducer-Module** — agent-events-reducer.js aus dem Hook extrahiert
  (node-testbar, kein import.meta.env im Test-Graf); 202 Tests (Start der
  Session: 135).

- **Embed-Widget (ADR-0006, Phase 1+2 — ohne Host-Actions)** — aiui als Chat-Widget für fremde
  Seiten: eine Zeile `<script src="…/embed.js" data-key="wk_…">` oder
  `<ai-chat key variant>` (corner/modal/inline), Besucher chatten ohne
  Login mit einem scoped Agent. 3-Schichten-Kette: public Embed-Key
  (scoped/revocable/domain-gebunden, `widgetKeys` in ~/.aiui-auth.json) →
  rate-limited Mint (`POST /api/widget/session`, 1h-HMAC-Token) →
  token-authentifizierte Widget-Endpoints. Visitor-scoped Runtimes: Agent/
  Budget geteilt, Stream/Session/Workspace pro Besucher isoliert (Cap +
  TTL). Page-Context als DATEN-Block, Host-Bridge (`el.open/close/send` +
  `ai-chat:reply/settled`), `/embed` iframe-Fallback mit per-Key
  frame-ancestors, `readonly`-Key-Flag (write/edit/bash verweigern),
  Provision-Skript + Demo-Host-Seite (`dev/embed-demo.html`) +
  Regressionsschutz `scripts/widget-e2e.js` (15 Checks, kein Model-Call).
  *(Korrektur 2026-11-13: Host-Actions aus Phase 2 fehlen noch — bewusst
  auf ein Folge-Issue verschoben; der Titel behauptete ursprünglich Phase
  1+2 vollständig.)*

- **Changes card pro Turn** — klickbare Chips der Dateien, die ein Turn
  tatsächlich geschrieben hat (Quelle: erfolgreiche write/edit-Tool-Calls,
  nie Antworttext); Klick öffnet `/api/file/raw`.

- **Draft-Persistenz pro Session** — der ungesendete Prompt-Text überlebt
  Reloads und Session-Wechsel (localStorage, gekeyt pro User+Session,
  Debounce 300 ms, löscht beim Senden).

- **Attachment-Cap** — max 10 Dateien pro Prompt; jede weitere wird mit
  klarer Meldung abgelehnt (Prompt-Body explodiert nicht mit Base64-Bildern).

### Changed

- **SDK 0.87.1 → 0.99.2** (`@earendil-works/pi-coding-agent`) + alle
  Dependencies aktuell: multer 2, react-markdown 10, concurrently 10,
  vite 8 + plugin-react 6 (Build ~5× schneller), react 19.3, uuid entfernt
  (unbenutzt). check-sdk-exports 10/10, Tests, Build, Smoke, frozen
  Lockfile grün.

### Fixed

- **Zeilenumbrüche beim Einfügen** — lone `\r` kollabierte unter pre-wrap
  zu einem Leerzeichen (pi-web #1015); InputBar normalisiert jetzt
  `\r\n`/`\r` → `\n`.
- **Mobile: Composer über der iOS-Tastatur** — `.app` nutzt 100svh/100dvh
  statt 100vh (pi-web #992).

- **Persistente Session-Tokens** — Logins überleben Service-Restarts
   (Deploys) statt bei jedem Neustart zu sterben: Sessions liegen gehasht
   (sha256) in `~/.aiui-sessions.json` — neben der Auth-Config, außerhalb
   jedes Sandbox-Workspace; ein geleaktes Backup der Datei reicht zum
   Login nicht aus. Atomare Writes (0600), Ablaufen wird beim Boot und
   bei jedem Save geputzt, TTL bleibt 7 Tage.

- **`scripts/surf-login.sh`** — Auto-Login für Browser-Tests gegen eine
   auth-geschützte aiui-Instanz (liest `{ user, pass, url }` aus
   `~/.aiui/agenttest-creds.json`, chmod 600 — secret-frei, deploybar).
   Dazu auf lubu der Quota-limitierte Test-User `agenttest` (40/Tag).
- **Canvas Phase B** — Topbar-Toggle für das Recherche-Panel (einmal
   geschlossen blieb es unbezahlbar geschlossen); Struktur-Karten als
   echter Baum mit Konnektor-Linien statt Einrück-Text; Zahlen-/Geldwerte
   in Karten tabellarisch-monospace; Panel-Slide-in + Mobile-Overlay
   (<1100px, mit Schatten).
- **Canvas Phase A (ADR-0005)** — das Recherche-Panel materialisiert sich
   live während der Recherche und nach Replay/Session-Wechsel: Fortschritt
   (Teilaufgaben mit done/running/pending/degraded), Karten (`profile`,
   `structure`, sonst generische Fallbacks: kv-Tabelle/Tabelle/Markdown/
   JSON, je Karte ein ErrorBoundary), Lücken mit Ehrlichkeits-Badges
   („nicht öffentlich“ vs „nicht recherchiert“) und `next` als dieselben
   klickbaren Chips wie der Chat-Block. Rein klientseitig: useCanvas
   beobachtet write/edit-Tool-Calls gegen die Frontmatter-Glob-Deklaration
   (`canvas: reports/**/canvas.json`), fetcht über den bestehenden
   `/api/file`-Endpoint — SSE-Protokoll unberührt; Server-Beteiligung =
   3-Zeilen-Frontmatter-Passthrough in `/api/agents`. Parser + Glob sind
   reine, getestete Module (`src/lib/canvas-{parse,glob}.js`, Versionstoleranz
   + Längenkappen + Rohdaten-Fallback).

### Fixed

- **Öffentlicher Eingang `skale.dev/aiui` wieder erreichbar** — der alte
  307 auf `lubu.skale.dev/aiui/` war tot: amd1s nginx (138.2.179.13 = amd1,
  das TLS-Relay für lubu.skale.dev — der DNS-Record war korrekt, das Memo
  lag da falsch) war nach einem DNS-Blick beim Boot gecrasht und blieb tot.
  amd2 nginx proxyt jetzt zusätzlich same-origin auf lubu `:8001`
  (`pind.mooo.com`, DDNS-verfolgt, `Host: lubu.skale.dev`) — gleiche Methode
  wie `/throway/`. Cookies sind damit first-party auf `skale.dev`,
  Deep-Links bleiben dort. amd1-nginx wieder repariert + gehärtet
  (legacy-vhost entfernt, Restart=on-failure — s. configs
  `machines/amd1.md`), lubu.skale.dev lebt also auch wieder. Deploy auf
  lubu unverändert. Topologie: `docs/deployment.md`.
- **`/api/file`: absolute Pfade** — `resolveWorkspacePath` schachtelte
   absolute sub-Pfade unter dem cwd ein (`…/_local/Users/…` → ENOENT,
   als „invalid path“ verschluckt). Absolute Pfade innerhalb des
   Workspace lösen jetzt direkt auf; außerhalb wirft der Guard wie zuvor
   (Unit-Tests ergänzt).

### Changed

- **Firmenindex: Model-Pin auf `unii@tu@qwen-3.6-35b-vllm`** — das
   Canvas-Commitment (Plan → canvas.json je Rechercheblock → Block-Format)
   befolgte stepfun-flash:free in 4/4 Läufen nicht, qwen erfüllt alle Pins
   (Seinfeld-E2E grün inkl. `toolSubstr: canvas.json`). Beide gratis; ~83 s
   vs ~45 s. Revert = eine Zeile Frontmatter, falls Free-Tier wichtiger ist
   als Canvas.
- **Firmenindex-Agent: Canvas-Pflicht im Recherche-Flow (Punkt 3)** mit
   vollständigen Inline-Beispiel (fiktive Musterbau GmbH) + „mit dem
   write-Tool“ — Planschwelle gekippt: jeder Auftrag bekommt einen (Mini-)Plan.
  
### Added

- **Retro-Guardrails** — Pre-Commit-Hook zeigt im Erfolg nur die
   Test-Summary statt ~200 Zeilen Testnamen (`AIUI_HOOK_VERBOSE=1` für
   vollen Output; FAIL druckt weiterhin alles); **Spaced-FN-Lint** für
   `agents/` (Ziffern+Leerzeichen+Buchstabe = die Bug-Klasse „FN 123456 f",
   vom Prompt-Beispiel in Antworten kopiert); **`scripts/sandbox-smoke.mjs`**
   eingeccheckt — prüft node/python3/PATH durch den echten Sandbox-Hook
   (Aufruf inkl. lubu-ssh im Header); **E2E**: bei FAIL druckt der Runner
   jetzt die letzten ~300 Zeichen der Antwort (spaced-FN-Diagnosen ohne
   Session-Graben), koppelt `parseFollowUps` an jeden Vertiefungs-Block
   (angekündigt aber nicht parselfähig = FAIL) und pinnt
   `textContains: "Mögliche Vertiefungen"` in allen Recherche-Cases;
   **`docs/session-format.md`** — JSONL-Record-Shapes + Debug-Rezept,
   pointer aus AGENTS.md.

- **Klickbare „Mögliche Vertiefungen“** — der Firmenindex-Agent beendet
   Tiefenrecherchen mit Folgefragen; die Web-UI rendert sie jetzt als
   klickbare Zeilen: ein Klick schickt die Frage als nächsten Prompt und
   startet damit die Vertiefung. Rein client-seitig geparst aus der
   fertigen Antwort (`src/lib/followUps.js`, strikt + lautlos degrade:
   passt das Format nicht, bleibt alles beim gewohnten Markdown — auch
   bei alten Sessions/Replay). Das Agent-Prompt pinnt das Format jetzt
   exakt (Überschrift `**Mögliche Vertiefungen**`, je Zeile `- → Frage?`,
   danach nichts mehr); die Strabag-E2E pinnt die Überschrift zusätzlich
   per `textContains`. v2-Heimat ist `canvas.json → next[]` (ADR-0005) —
   die Chip-Komponente wird dort wiederverwendet.

### Changed

- **Firmenindex: Rundenmodell statt Autonomie** — Standard ist jetzt
   schrittweise: eine Runde beantwortet die gestellte Frage vollständig
   (Plan + Zwischenstände) und endet mit Zwischenbericht + klickbaren
   „Möglichen Vertiefungen“ — dann Stopp. Nicht selbst weitervertiefen,
   kein unaufgefordertes Report-Bündel: der Nutzer steuert per Klick oder
   Antwort („② dazu“, „alle übrigen“, „überspring ③“, „Report jetzt
   bündeln“). Autonome Vollrecherche nur auf ausdrücklichen Wunsch
   („vertiefe selbst“, „in einem Durchgang bis zum Ende“); Aufträge, die
   Bündel + Share selbst verlangen, laufen weiter in einem Zug.

### Fixed

- **`node` fehlte im Sandbox-Bash (bwrap)** — der Service-PATH enthält
   die nvm-bin-dir, aber `~/.nvm` war hinter der bubblewrap-Sandbox
   unsichtbar: Agent-Bash-Calls mit `node …` starben mit 127. Fix: die
   bin-dir des laufenden node (`process.execPath`, bump-robust) wird
   ro-gebunden + in den Tool-PATH injiziert; auf lubu per Sandbox-Smoke
   verifiziert (`node -v` → v24.13.0). Zusätzlich SKILL-Regel: mehrzeilige
   Scripte als Datei (Heredoc), nie `python3 -c` — innere `"` brechen
   sonst das Shell-Quoting.

## [0.4.0] — 2026-09-28

### Added

- **Firmenindex-Agent: Recherche-Flow** — Rückfragen bei Mehrdeutigkeit,
  Rechercheplan zuerst, Zwischenstände bei langen Recherchen, Abschluss mit
  Lücken + Folgefragen, und eine **Vertiefungsrunde vor dem Abschluss**:
   beantwortbare offene Fragen werden selbst zugemacht (hvd/historie +
   Urkunden, Bilanzen je Beteiligung, GLEIF, person/karriere); echte Lücken
   werden als „nicht öffentlich“ vs. „nicht recherchiert“ klassifiziert.
- **Anwalts-Report-Bundles** — `index.html` (visualize-Report-Modus) ist
   Standard-Visitenkarte jedes Shares; Grafik-Sprache: Balken für
   Zahlen-Reihen, Firmen-Tree für Strukturen (FN je Knoten); `rohdaten/` +
   `dokumente/` als **eine rohdaten.zip** (throway-DIRs sind flach, Struktur
   bleibt im Archiv); Share-Link zeigt direkt auf index.html.
- **Agent-E2E-Suite** (`pnpm e2e` / `pnpm e2e:slow`) — wiederverwendbare
   Cases als Daten (`scripts/e2e-cases/`), eigener Server auf freiem Port,
   SSE-Folding + Erwartungen (settled, textContains, toolSubstr, toolMax,
   durationMax, modelContains); Auto-Retry bei Free-Tier-Leerantworten;
   reine Teile unit-getestet (100/100).
- **Kostenloses Default-Model** für den Firmenindex-Agenten gepinnt
   (`unii@kilo@stepfun/step-3.7-flash:free`, benchmarket: ~45s vs. ~10min
   Nemotron-Ultra bei gleicher Antwortqualität).
- **ADR-0005: Canvas** — erweiterbarer Recherche-Canvas-Kontrakt (Karten-
   Registry, generische Fallbacks, Beleg-Links, agent-getriggert).

### Changed

- **Dev-Port 3001 → 3107** (3001 kollidiert auf zwei Maschinen mit
  next-servern).
- **Test-Skript auf Globs** — `node --test <dir>`-Args brechen auf Node
  22.23.1 (Regression, in .2 gefixt); `extensions/pdf-tools.test.js` lief
  bisher gar nicht mit — jetzt 100/100.

## [0.3.2] — 2026-09-13

### Added

- **Model filter (`include` / `notInclude`)** — restrict the model catalog
  via `~/.aiui-auth.json`: `models: { include: [...], notInclude: [...] }`
  deployment-wide, `userModels: { "<user>": {...} }` replaces it per User.
  Patterns anchor at the start of the full `provider@id` — no `*` means
  prefix (`unii@tu@`, `unii@tu@qwen-3.6-35b-vllm`), `*` means glob anywhere
  (`unii@tu@qwen*`, `kilo@*free*`, `opencode@*free`); `notInclude` wins over
  `include`. Enforced in `/api/models` (the picker), `POST /api/model`, and
  agent model pins. Pure logic in `server/model-filter.js`.

### Changed

- **New sessions start with the last-used model** — the picker's choice is
  remembered per User (sidecar `.aiui-model.json` in the agentDir) and
  applied to fresh sessions (new chat, next login). Agent model pins
  (ADR-0004) still win over the remembered choice; a model that has since
  fallen out of the catalog/filter is skipped.
- **read_pdf caches OCR as markdown (pdf2md-style)** — LlamaParse results are
  written next to the PDF as `<name>.pdf.md` and served from there on repeat
  reads while fresh: zero wait, zero credits, full text beyond the 50k-char
  chat cap, browsable in the file explorer and @-mentionable.
- **Uploaded files are visible + reusable** — `uploads/` is no longer hidden
  from the file explorer or the @-mention autocomplete: chat uploads stay
  browsable, mentionable, and re-readable (e.g. `read_pdf` in a later chat).

## [0.3.1] — 2026-09-13

### Fixed

- **Scoped the JSON body limit** — only `/api/prompt` accepts large bodies
  (image dataUrls); every other route, including the public `/api/login`,
  keeps Express' small default. Removes an unnecessary pre-auth memory/DoS
  surface.
- **@-mentioned images are size-capped** (10 MB): larger files keep their
  `@path` token instead of being base64-embedded into the prompt.

### Changed

- **BYOK runtimes re-read on change** — the per-user runtime cache now keys on
  the `auth.json` mtime, so edited keys take effect without a logout/login.
- **Idle context eviction** — user contexts idle for longer than
  `AIUI_IDLE_EVICT_HOURS` (default 24) and not mid-stream are dropped from
  memory on the next request; stored sessions are untouched and resume lazily.
- **File explorer (G5) fixes** from review — async upload reads (a 50MB image
  no longer freezes the event loop for everyone), the base64 `dataUrl` is now
  opt-in (`?dataUrl=1`, only the input bar needs it), image-ness comes from
  the server's mime table via `/api/tree` (no client ext-list drift — svg/bmp
  no longer masquerade as previewable images), upload failures are counted
  instead of masking as success, a failed folder load shows a retry instead
  of "No files", the viewer gets a download affordance and an image-error
  state.

## [0.3.0] — 2026-08-16

### Added
- **Agents** (ADR-0004) — repo-shipped specialist presets: an Agent picker
  in the topbar, agent cards on the welcome screen, and two shipped Agents:
  **English Teacher** (tuned for a 12-year-old Austrian learner — playful
  A2→B1 practice, one gentle correction per message, voice input, spoken
  answers, and homework photos / PDF worksheets the child can upload) and **Deutsch-Assistent** (German documents & images, PDF
  reading, multi-page image assemblies). Switching Agents starts a new
  chat; stored sessions remember their Agent.
- **Voice input (STT)** — Agents with voice support get a mic button:
  speech is transcribed via the DGX gateway (Nemotron, auto EN/DE) through
  a server-side proxy (`POST /api/stt`) and lands in the composer. Enabled
  for the English Teacher; self-hides when the gateway is unreachable.
- **Spoken answers (TTS)** — Agents flagged `tts: true` get a speaker
  toggle in the topbar: each finished answer is read aloud via the
  browser's speech synthesis (no backend, good English voices on Apple
  devices). Enabled for the English Teacher.
- **PDF reading with OCR — baseline for every agent** — a `read_pdf`
  extension tool: per-page text extraction (pdf.js), automatic LlamaParse
  cloud-OCR for scans without a text layer (key via credgoo `llamacloud`),
  and `ocr: true` to force it. Workspace-confined. Shipped as a baseline
  extension (like generate-image) so the English Teacher can read PDF
  worksheets too.
- **Multi-image assemblies** — a set of scanned pages (e.g. a book section)
  is interpreted as ONE ordered document: the Deutsch-Assistent downscales
  images client-side before upload (multi-page sets now fit reliably) and
  synthesizes across page boundaries with per-page citations.
- **Image generation as an extension** — the `generate-image` skill is now
  a baseline `generate_image` tool for every user (same TU Aqueduct
  z-image-turbo backend): no CLI install, images land in the user's
  workspace and render in chat behind the app's base path. Seeded for new
  users and backfilled for existing ones at deploy time.

## [0.2.1] — 2026-07-15

### Added
- **Slash command menu** in the composer — type `/` to open a palette of
  commands (skills, prompts, extensions) plus host actions (`/compact`,
  `/new`, `/model`), with descriptions and live filtering.
- **Inline diff viewer** — write/edit tool calls render a unified diff inline
  (added/removed lines with line numbers) when the tool result contains one.

## [0.2.0] — 2026-07-15

### Added
- **@-mention file autocomplete** in the composer — type `@` to insert a
  workspace file; the server exposes a new `GET /api/files` endpoint that lists
  files git-aware (ignored dirs such as `node_modules` are excluded).
- **Richer tool-call rendering** — each tool call now shows a per-tool glyph
  (edit / terminal / file / spark), the affected file path, `+added/-removed`
  diff stats for write/edit tools, a copy-output button, and running/error
  states.
- **Code-block header** — fenced code blocks show a language label and a copy
  button.
- **Session search** — filter the Recent list in the sidebar.

### Fixed
- **Windows launch** — dropped the `PORT=3001` bash-ism from `dev:server` so the
  Express backend starts under `cmd.exe` (the server already defaults to port
  3001).

## [0.1.5] — 2026-06-24

### Added
- **Image generation via the `generate-image` skill** — the agent now generates
  images on natural requests ("draw me…", "generate an image of…") by calling
  a TU Aqueduct `z-image-turbo` CLI. Generated images are saved to `uploads/`
  and rendered inline as markdown. Works in any chat model (text-only safe —
  images are never sent back to the model).
- **Release notes page** at `#/releases` (this changelog), linked from the
  sidebar version footer.
- `start.sh` helper for local dev/prod/build.

### Changed
- **Model picker filters to `tu@*` models** — only TU Aqueduct models are
  selectable, using full `provider@id` identifiers so selection is unambiguous.
- **Smart autoscroll** — the view only sticks to the bottom when you're near it.
  Scrolling up to read no longer fights the streaming output.
- **Markdown links open in a new tab** (`target="_blank" rel="noopener"`).
- **Markdown images** are prefixed with `BASE_URL` so they render correctly
  behind the `/aiui/` reverse proxy in production.

### Fixed
- **Uploads 404 behind nginx** — mounted the static route at both
  `${VITE_BASE}/uploads` and bare `/uploads`, since nginx `proxy_pass` with a
  trailing slash strips the `/aiui/` prefix before it reaches the server.
- **Session model fallback to openai-codex** — was caused by an expired
  `tu-aqueduct` key and a wrong `defaultProvider` (`amd` vs `amd-local`) in
  project settings.

## [0.1.4] — 2026-06-10

### Added
- File upload (drag/paste/picker) with image preview.
- Model picker overlay with search.
- Collapsible sidebar with skills/prompts/extensions.
- SSE streaming with thinking blocks, tool-call rendering, and markdown output.

### Changed
- Single-file `index.css` styling, emerald accent on dark background.
