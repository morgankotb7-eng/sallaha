# Sallaha / صلّحها — Design Plan (v1 reviewed; v2 in §17)

## 1. Overview
A per-user, no-admin self-healing agent for Windows 10/11 employee PCs in a company. It runs in the user's session from a tray icon, runs silent health checks on a timer, offers one-click fixes for common problems, and links to ManageEngine ServiceDesk Plus (SDP) by **email only** (SDP's mail fetching turns emails into requests). No API keys on PCs.

## 2. Goals / Non-goals
Goals
- Zero admin: install, run, fix, uninstall as a standard user.
- Safe by construction: allowlisted actions, allowlisted paths, quarantine-instead-of-delete for caches, dry-run, kill switch (local + central).
- Egyptian-Arabic UI, RTL; English technical logs.
- Measurable: every auto-fix is emailed `[AUTO-FIXED]` so SDP can count deflected tickets.

Non-goals (v1)
- Anything needing elevation: spooler restart, DNS flush (`Clear-DnsClientCache` needs admin), service restarts, driver/printer installs, Windows Update, registry outside HKCU, `sfc`/`DISM`, network adapter reset.
- LLM or cloud calls. Remote control. Central dashboard (SDP is the dashboard).
- New Outlook (olk.exe) automation: it has no COM object model, so email falls back to `mailto:` + an attachment the user adds.

## 3. Stack decision
**Windows PowerShell 5.1 + WinForms (System.Windows.Forms).**
- Ships in every Windows 10/11 image → nothing to install, no admin, no paid libs.
- WinForms gives NotifyIcon (tray), balloon notifications, RTL forms (`RightToLeft` + `RightToLeftLayout`).
- Rejected: compiled C#/.NET app (needs build pipeline + code signing to avoid SmartScreen; harder for IT to audit), Electron/Python (big runtime, AV noise, install footprint), PowerShell 7 (not preinstalled).
- Code targets PS 5.1 syntax (no `?.`, no ternary, no `-Parallel`) so it also runs on PS 7.

## 4. Architecture
```
app/
  Sallaha.ps1                 entry point: single-instance mutex, language-mode guard, tray, timer
  src/Sallaha.Core.psm1       config load+validate, logging, safe-path guard, quarantine, intent matcher,
                              playbook state machine runner, email composer, text sanitizer, rate limiter
  src/Sallaha.Platform.psm1   THE ONLY place that touches Windows (processes, CIM, COM, registry, net).
                              Exposed as $Platform hashtable of scriptblocks → replaceable by mocks in tests.
  src/Sallaha.Checks.psm1     proactive checks (pure logic over Platform)
  src/playbooks/*.ps1         one file per playbook, returns a hashtable definition
  ui/Sallaha.UI.psm1          WinForms main window + consent dialog (a module: event handlers stay bound to it)
  config/sallaha.config.json  IT-editable settings
  config/vocab.json           Egyptian/English IT vocabulary for intent matching
  config/strings.ar-EG.json, strings.en.json
install.ps1 / uninstall.ps1 / Install.cmd / Uninstall.cmd
tests/Run-Tests.ps1           dependency-free test runner (Windows' built-in Pester 3.4 is too old; no download needed)
```

Data locations (all per-user, no admin):
- Program: `%LOCALAPPDATA%\Programs\Sallaha`
- Data: `%LOCALAPPDATA%\Sallaha\{logs,quarantine,reports,state.json}`
- Autostart: `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\Sallaha`
- Apps & Features entry: `HKCU\...\Uninstall\Sallaha`
- Start Menu shortcut: `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Sallaha.lnk`

## 5. Playbook contract
Each playbook is a hashtable:
```
Id, Title(ar/en key), Intents[], SilentSafe(bool), Reversible(bool), RequiresClosing[] (process names),
Diagnose  { param($ctx) → @{ NeedsFix=bool; Findings=@(); Data=@{} } }   # read-only
Fix       { param($ctx,$diag) → @{ Ok=bool; Undo=@(...) } }              # records undo info
Verify    { param($ctx,$diag) → bool }
Rollback  { param($ctx,$undo) → bool }   # optional; default = restore quarantine items in Undo
```
State machine (Core `Invoke-Playbook`):
```
Start → [KillSwitch? → Disabled] → [enabled in config? else → Disabled]
Diagnosing → (NeedsFix=false → Healthy)
          → Explained → (SilentSafe && auto-allowed ? Fixing : AwaitingConsent)
AwaitingConsent → (No → Declined) (Yes → Fixing) (timeout → Declined)
Fixing → [DryRun → DryRunDone (logs planned actions, changes nothing)]
       → Verifying → (true → Fixed) (false/exception → RollingBack)
RollingBack → (ok → RolledBack) (fail → RollbackFailed)
Any exception in Diagnose → DiagnoseError (no change made).
Terminal states: Healthy, Fixed, Declined, Disabled, DryRunDone, RolledBack, RollbackFailed, DiagnoseError.
Escalate (ticket email offer) when terminal ∈ {RolledBack, RollbackFailed, DiagnoseError} or user says "still broken".
```
Each transition is logged as one JSONL line (`ts, runId, playbook, from, to, detail`).
Step timeout: each step runs with a per-playbook `TimeoutSec` checked by the runner where it can be (process waits); long ops are bounded inside Platform calls.

## 6. Safety model (hard rules, enforced in code, not config)
1. **Action allowlist**: the runner only executes playbooks whose Id is in the code-level registry AND `EnabledFixes` in config. Config can disable, never add code.
2. **Path guard `Test-SafeCachePath`**: target must resolve (no `..`) under one of the code-defined cache roots (Teams, Edge/Chrome cache subfolders, SAP GUI Cache, %TEMP%); must not be under Documents/Desktop/Pictures/OneDrive roots; must not be or contain a reparse point (junction/symlink) — never followed; protected extensions (`.ost .pst .nst .docx .xlsx .pptx .pdf .msg .eml` etc.) never touched even inside caches.
3. **Quarantine instead of delete** for caches: move into `%LOCALAPPDATA%\Sallaha\quarantine\<runId>\` (same volume → fast rename). Rollback = move back. Quarantine purged after `QuarantineRetentionDays` (default 3). Temp cleanup is the one true delete: only `%TEMP%` files older than `TempMinAgeDays` (default 7), skipped if locked.
4. **Never kill** a process not owned by the current user/session, and only names in `KillableProcesses`.
5. **Consent** required unless playbook is `SilentSafe` AND config `AllowSilentFixes=true`. Silent-safe list v1: temp cleanup (old files only), reconnect mapped drives, reset default printer to the user's previous default. Nothing that closes an app is silent.
6. **Dry-run** (`DryRun=true`) — diagnose + log the plan, no changes, no emails.
7. **Kill switch**: `KillSwitch=true` in local config, or file `KILL` present at `CentralKillSwitchPath` (UNC on an internal file server) → agent stops all checks/fixes, shows nothing, logs once.
8. **No secrets**: config validation rejects keys/values that look like secrets (password, token, apikey, secret, connectionstring).
9. **Network**: only `InternalHosts` (validated hostnames/IPs), default gateway, and Outlook. No HTTP, no telemetry.
10. **Input sanitization**: typed text → max 300 chars, control chars stripped, used only for matching (never executed / interpolated in commands). Email subject: CR/LF stripped, length capped.
11. **Language mode guard**: if PowerShell is in ConstrainedLanguage (AppLocker/WDAC), exit gracefully with a log line (COM/Add-Type would fail).
12. **Email rate limit**: max `MaxAutoFixEmailsPerDay` (default 5), same playbook dedup within 4h.

## 7. Fix library (no-admin verified)
| Id | What | Silent? | Reversible | Evidence |
|---|---|---|---|---|
| teams.cache | close Teams (classic+new), quarantine cache dirs, restart Teams | no | yes (quarantine) | user-profile paths; MS "Clear the Teams client cache" |
| outlook.restart | close hung OUTLOOK.EXE, restart; option `/safe` | no | n/a | own process |
| onedrive.reset | `OneDrive.exe /reset` then start OneDrive | no | no (warn) | per-user command |
| temp.cleanup | delete %TEMP% files older than 7 days | yes | no (zero-value data) | own profile |
| browser.cache | Edge/Chrome Cache, Code Cache, GPUCache only (never cookies/history/passwords) | no | yes | own profile |
| print.queue | Remove-PrintJob for user's own jobs on default printer; reset default printer | partly | default printer yes | MS docs: no admin needed for Remove-PrintJob |
| drives.reconnect | re-map HKCU\Network entries that are disconnected via `net use` | yes | n/a | own mappings |
| apps.hung | kill not-responding allowlisted apps owned by user | no | n/a | own processes |
| sap.cache | quarantine `%LOCALAPPDATA%\SAP\SAP GUI\Cache` except `Landscape` & `Security` subfolders | no | yes | SAP GUI admin guide |
| network.report | read-only report: IP config, gateway ping, DNS resolve + TCP connect to InternalHosts | yes | n/a | read-only |

Dropped (need admin): DNS cache flush, spooler restart, Winsock/IP reset, service restarts.

## 8. Proactive checks (default every 30 min, min 5, max 240)
disk (free % and GB on system drive) · OneDrive (configured but not running / not responding) · Outlook/Teams not responding · uptime days ≥ `RebootReminderDays` (notify only, never reboot) · network (gateway, DNS, TCP to InternalHosts) · default printer missing/offline.
Each check maps to a playbook; result → silent fix (if allowed) or a balloon asking permission. Notification throttle: same issue max once per `NotifyCooldownMinutes` (default 120).

## 9. Intent matching (no LLM)
- Normalize: lowercase; Arabic: remove tashkeel + tatweel, أ/إ/آ→ا, ة→ه, ى→ي, ؤ→و, ئ→ي; Arabic-Indic digits → Latin; punctuation → space.
- Tokenize; strip Arabic prefixes (و، ف، ب، ل، ال، بال، وال، فال، لل) to get stems; keep original too.
- vocab.json: per intent, `subjects` (what) and `symptoms` (how) term lists + `phrases` (strong multi-word cues) + negatives. Score = 3×(subject hit) + 2×(symptom hit) + 4×(phrase hit); fuzzy subject match Levenshtein ≤1 for tokens ≥5 chars.
- Generic symptoms (مش شغال, واقف, بطيء) only count when a subject matched or intent declares them as subjects.
- Decision: top score ≥ 2 (threshold in vocab.json) → intent; if top two within 1 point → show both choices; else "unknown" → icon grid + "send to IT".
- Franco-Arabic (e.g. "el net fasel") supported via vocab entries.

## 10. Service desk link
- Fixed → short email `[AUTO-FIXED] <playbook> - <COMPUTERNAME>` to `HelpdeskMailbox` from user's Outlook (COM, classic Outlook). SDP mail rule can auto-close on subject tag (doc note for SDP admin).
- Not fixed → after user consent, preview text, then email `[SALLAHA-TICKET] ...` with full diagnosis `.txt` attached.
- Classic Outlook missing or New Outlook only → open `mailto:` with subject/body (short) and open the reports folder so the user attaches the file. Logged.
- Outlook Object Model Guard may prompt if AV status is unknown — documented.

## 11. Security notes
- AV/EDR: hidden PowerShell from HKCU Run with `-ExecutionPolicy Bypass` resembles malware persistence → sign all scripts with the company code-signing cert, add the signer/hash to Defender/EDR allow rules, pilot first.
- Config in user-writable folder: tampering can't elevate (the user can already delete their own caches); hard rules are in code. Optional central config/kill switch on read-only share.
- Logs contain hostname/username, no document names, no mail content.

## 12. Tests
`tests/Run-Tests.ps1` (no external modules): intent accuracy on 60 sentences (report %), normalizer, state machine paths (healthy, fixed, declined, dry-run, verify fail→rollback ok, rollback fail, diagnose error, kill switch, disabled), path guard (traversal, junction, protected ext, documents), quarantine+restore on real temp dirs, config validation (bad email, bad host, secret key, interval bounds), email composer (CRLF injection), rate limiter, checks with mocked Platform.
A Python mirror (`tools/intent_eval.py`) of the matcher runs the same 60 sentences (+20 blind) for a second opinion. Fuzzy matching applies to subject terms of 6+ chars only (5 caused "الساب"≈"اللاب").

## 13. Self-review findings (resolved)
- R1 Junction in cache dir pointing at Documents → deletion of real files. **Fix**: reparse-point check on every item before move; recursion never follows links (guard + `-Attributes !ReparsePoint`).
- R2 SAP Landscape cache delete could remove the systems list if the server is unreachable. **Fix**: exclude `Landscape`, `Security`.
- R3 Killing Outlook loses an open draft. **Fix**: consent text says it; try `CloseMainWindow()` first, wait 10s, then kill.
- R4 New Outlook has no COM. **Fix**: mailto fallback.
- R5 ConstrainedLanguage mode breaks COM. **Fix**: guard + log.
- R6 Notification spam. **Fix**: cooldown + per-day email cap.
- R7 Multiple instances (user double-clicks). **Fix**: named mutex `Local\Sallaha.<user>`.
- R8 Quarantine on a different volume = slow copy. Caches and data dir are both under the profile → same volume; if move fails, item is skipped, not deleted.
- R9 Default printer "reset" could pick a wrong printer. **Fix**: only restore the last known-good default stored in state.json, never guess.
- R10 OneDrive reset is irreversible and triggers full re-scan. **Fix**: consent with warning; never silent; verify process back within 120s else start it.
- R11 Fast Startup makes "last boot" lie. Uptime uses `LastBootUpTime` which Fast Startup doesn't reset → that's what we want to catch (users who "shut down" but never restart).
- R12 UI freeze during long fixes. **Fix**: fixes run in a background runspace; UI polls with a timer.

## 14. Fresh-reviewer round (independent reviewer, no shared context) — resolutions
| # | Finding | Decision |
|---|---|---|
| 1 | OneDrive reset: exe path varies, async, KFM side effects | Probe per-user + Program Files paths; consent text warns "may take hours, Desktop/Documents may look empty until resync"; verify window 300s; **disabled by default** (opt-in in EnabledFixes). |
| 2 | Moving in-use cache files → half state | All target processes AND helpers (msedgewebview2 children of Teams, etc.) must be gone before move; any failed move → result `Partial` → treated as failure → rollback restores what moved. |
| 3 | Path guard TOCTOU / prefix bugs | `GetFullPath`; reject `..`, `~`(8.3), `\\?\`, UNC; every ancestor checked for reparse points; prefix match with trailing separator, case-insensitive; re-check right before each move. |
| 4 | Redirected/network AppData | Roots must be on a local drive letter and same drive as data dir; otherwise playbook skipped (`NotApplicable`). |
| 5 | Silent temp delete too aggressive | Age = max(Creation, LastWrite); skip locked (exclusive-open test), protected extensions, reparse points; files only; caps 5000 files / 2 GB per run; empty dirs pruned only if older than threshold. |
| 6 | Deny-list too weak | Per-playbook **allow-list of folder names** (browser: `Cache`, `Code Cache`, `GPUCache` only). SAP: children of `%LOCALAPPDATA%\SAP\SAP GUI\Cache` except `Landscape`,`Security` (verified in SAP GUI admin guide); `%APPDATA%\SAP\Common` never touched. |
| 7 | EDR / user-writable code | Sign scripts; launch with `-File` (never `-EncodedCommand`); documented honestly: code in a user-writable folder can be modified by anything running as that user — signing + AllSigned/WDAC is the real control. |
| 8 | UNC kill switch freezes / NTLM leak | Path read preferably from `HKLM\SOFTWARE\Policies\Sallaha\CentralKillSwitchPath` (GPO, read-only to users), config only as fallback; must be `\\host\...` with host in InternalHosts; checked in background with 3 s timeout; **fail-open** with last cached state. |
| 9 | WinForms/COM threading | `powershell.exe -STA`; worker runspace with modules imported via InitialSessionState; synchronized hashtable + UI Timer marshalling; NotifyIcon disposed on exit; COM objects released. |
| 10 | PS 5.1 encoding | All Arabic only in JSON; read via `[IO.File]::ReadAllText(...,UTF8)`, write UTF-8 no BOM via one helper; own JSON→hashtable converter. |
| 11 | Email gaps | Tickets use `.Display()` → the user presses Send (preview + consent built in). `[AUTO-FIXED]` uses `.Send()` with `DeleteAfterSubmit`. SDP rule: count only, never auto-close (subject is spoofable). COM done in worker with timeout. |
| 12 | Edge cases | Kills scoped to current SessionId; ICMP gateway result is informational (TCP decides); crash backoff (5 consecutive tick errors → pause 1 h); log size cap 5 MB/day; state.json atomic write + default on corruption; single run lock (one playbook at a time). Do-not-disturb (presentation mode) deferred to v1.1 — needs P/Invoke. |
| 13 | Fix feasibility | Default-printer restore also sets HKCU `LegacyDefaultPrinterMode=1`; drive reconnect single attempt, no credentials, 24 h backoff per drive; hung apps sampled 3× over ~15 s. `ipconfig /flushdns` excluded too. |
| 14 | PS 5.1 runtime | No `Add-Type -TypeDefinition` (only `-AssemblyName`); New Teams launched via `ms-teams:` URI; CIM calls with `-OperationTimeoutSec 15`. |
| 15 | Config abuse | InternalHosts capped at 20 entries, valid host regex, port 1–65535; secret check described as a lint only. |

## 15. Findings from the first real-Windows run (Windows 11 Enterprise 26200, PS 5.1, Lenovo, New Outlook)
| # | Found on the real PC | Fix |
|---|---|---|
| W1 | Disk check crashed: `[math]::Max(1, UInt64)` picked the Int32 overload (511 GB disk) | cast to `[double]` |
| W2 | Click handlers of WinForms buttons did not run from automation input; errors in handlers were swallowed silently | UI turned into a module; `Add-SallahaClick` wires Click + MouseUp with debounce; `Invoke-SallahaSafe` logs every handler error with stack trace |
| W3 | Duplicate consent dialog (UI timer 500 ms vs worker poll 300 ms race) | each request shown once (reference check) |
| W4 | Duplicate "send to IT" confirm: Click arrived after the modal closed | debounce measured from the end of the action |
| W5 | `Get-NetIPConfiguration` took ~20 s | .NET `NetworkInterface` (~10 ms) |
| W6 | `Win32_Printer` CIM timed out with an offline network printer | already bounded (15 s) and non-fatal; logged |
| W7 | User runs **New Outlook**: `[AUTO-FIXED]` COM mail skipped, Outlook restart did not see `olk.exe` | outlook.restart supports olk; tickets use COM only if classic OUTLOOK.EXE runs, else mailto; new `StatsSharePath` stats channel needing no mail client |
| W8 | English findings rendered with flipped brackets in the RTL label | LRM marks around each line |
| W9 | "337 MB" shown as "MB 337" in Arabic consent text | Arabic unit word |
| W10 | Start Menu shortcut could not bring up the window of a running copy; installer could not stop a copy started another way | `-Show` and `-Stop` (named events) |
| W11 | Installer hung before copying (most likely slow WMI) and printed nothing | step messages, transcript in logs, WMI timeout 10 s, `-Stop` child timeout 15 s, start verification |
| W12 | AUTO-FIXED mail result was not in the audit log | `autofixed-mail` log event (mail + stats result) |
| W13 | Installer was terminated by the EDR while writing `HKCU\...\Run` for a hidden PowerShell (transcript stopped at "Start at login") | not bypassed: the Run key is now the **last** step; new `-NoAutostart` / `InstallNoAutostart.cmd`; security must allowlist the signed scripts before autostart is enabled |
| W14 | SAP cache clear always rolled back: `sapgui` was not in `KillableProcesses` | added `sapgui`; new test "every process a playbook closes is allowed by the shipped config" |
| W15 | Main window opened behind other windows (Windows focus-steal prevention) | TopMost / Activate / BringToFront, then TopMost off |
| W16 | OneDrive tile (disabled by IT config) showed a confusing result | `NotEnabled` result text + "send to IT" button |
| W17 | A tile click during a background check was silently ignored | one pending job is queued and runs when the worker is free |
| W18 | Cancelling a stuck print job: `Remove-PrintJob` returns **Access denied** to a standard user even for his own job | delete the `Win32_PrintJob` instance (owner-only filter), fall back to `Remove-PrintJob`; jobs already `Deleting` are not counted as stuck; regression test |
| W19 | Ticket mail threw under StrictMode when the result had no `Error` key | `ContainsKey` guards; regression test |

## 16. UI v2 (English, 5 Dec 2026)
- Default `Language` is now `en`; `ar-EG` stays fully supported (same keys in both string files, test-enforced). Users can type in English or Arabic in either language.
- One set of design tokens (`$script:Theme`) in the UI module: navy header, turquoise accent, status colours (success / info / warning / error / neutral).
- Header shows live, local-only health: system disk free, days since restart, network, and fixes in the last 30 days from the local log (time saved = estimate, 15 min per fix, explained in a tooltip). No WMI on the UI thread.
- Tiles are owner-drawn Buttons (keyboard focus, Enter/Space and AccessibleName kept), with icon chip, title and a one-line hint. Highlight for "Which one do you mean?" is kept in `BackColor` (the typed-UI test reads it).
- Result card: state colour bar + icon + title, one plain message, technical findings on a muted line (full text in a tooltip). Ticket button inside the card.
- Consent dialog: proposed fix title, what will happen, the undo promise; Enter/Esc still answer "Not now".
- Symmetric layouts (centred tiles, top colour bars) so the Arabic RTL mirror does not need separate drawing code.


## 17. v2 (6 Dec 2026): from fixing PCs to cutting the ticket queue
Why: 30 days of real service desk requests (read-only) showed where the work is: password changes (Windows, SAP, e-mail),
"how to" questions (passwords again, printer set-up, e-mail) and e-mailed requests that arrive with no category and no group.
v1's ten fixes do not touch most of that volume. Full plan and the EGM review that
cut it down: `designs/v2_plan.md` (its §10 overrides the rest).

### 17.1 What v2 adds
| Feature | How it works | Guard rails |
|---|---|---|
| **Smart tickets** | The user writes the need in Arabic or English (or presses **New request**). The matcher picks one of 13 topics from `config/tickets.json` (mapped to the real SDP Category > Subcategory > Item); the dialog asks only that topic's 1–2 fields, pre-filled when the text is unambiguous (e.g. *SAP ERP* vs *SAP HCM*, a 3–8 digit employee code, an IPv4). It builds an e-mail with subject `[SAL-T:<topic>] <topic title>[ - <choice>]` so one SDP business rule per topic can categorise it on arrival. | Playbook > how-to > ticket when scores tie. Only listed choice values go in the subject (no free text, no user name, brackets / bidi marks stripped). `TicketSendMode = display` by default: Outlook opens the mail, the user presses Send. Daily cap + "same topic within 10 min?" confirm. Logs hold topic and field *names* only. |
| **Self-help answers** | 8 IT-editable answers in `config/howto.json` (change password, password expiry, signature, out of office, camera/mic, Follow-Me printer, free space, request software); shown as numbered steps with "Still need help? Ask IT". | An answer only wins if it scores above every playbook; every action points to a known topic or playbook (validated). |
| **IT announcements** | Banner under the header + one balloon per notice; a matching ticket or fix shows "IT already knows". | UNC path on an `InternalHosts` host only (HKLM policy first), refused if writable by broad groups; `until` required (≤ 72 h, explicit offset); text with a link, an e-mail address or the word *password* is dropped; max 3; fixed footer "IT will never ask for your password". |
| **Password expiry** | LDAP `msDS-UserPasswordExpiryTimeComputed` for the signed-in user (no admin); header chip "WINDOWS PASSWORD"; one balloon a day inside `ExpiryWarnDays` (7). | 8 s watchdog, never on the UI thread; cached in state 12 h, **1 h when within 2 × the warning window, and fresh on the first check after start** (live finding V1). |
| **Downloads cleanup** (`downloads.cleanup`) | Old installers only (`.exe .msi .msix .iso .crdownload .part .tmp`), top level of Downloads, older than 30 days; the consent dialog lists every file and size before anything happens. | Downloads stays a forbidden root; this playbook gets a narrow exception (documents, archives, sub-folders, reparse points and new files never touched). Permanent delete is said in the consent footer. Downloads inside OneDrive → not applicable. |
| **Mailbox health** (`outlook.mailbox`) | Classic Outlook COM: mailbox size, Junk and Deleted Items counts; one action "Empty Junk and Deleted Items" (Exchange keeps them as Recoverable Items); large mailbox without Online Archive → "Request Online Archive" ticket. | Outlook is never started; COM in a child runspace with a watchdog; no PST archive (records / security decision, cut in review). |
| Config | `ConfigVersion 2`; a v1 file is upgraded once (adds the two fixes and the password check); new keys range-checked. | Unknown keys warn, never fail. |

Cut in the review (not in v2): printer add (Point-and-Print needs admin after PrintNightmare; kept as a how-to + `printer-setup`
ticket topic), PST archive, screenshots in tickets, SDP API from PCs (would need a technician key on every PC).

### 17.2 Ticket routing (no SDP API key anywhere)
PC → Outlook (user presses Send) → `servicedesk@company.example` (SDP mail fetch) → SDP business rule on the
`[SAL-T:<topic>]` subject + requester domain → category / subcategory / item set on arrival. Without the rules nothing gets worse:
the mail arrives uncategorised, as today. Rules table: `SDP-SETUP.md`.

### 17.3 Results (details in `TEST-REPORT.md` §4)
106 automated tests pass on Windows PowerShell 5.1 (intent 60/60 + 20/20; smart-ticket routing 42/42 + 20/20, blind first
contact 13/20, quoted as the honest number). Live on the laptop: SAP ERP and SAP HCM Arabic sentences pre-filled correctly,
Downloads dry run found 17 old installers (2.4 GB) and deleted nothing, mailbox stats read (42 GB, no Online Archive) and
nothing emptied, consent list shows no selected text, "Got it" does not click through.

### 17.4 Findings from the v2 live run (fixed)
| # | Finding | Fix |
|---|---|---|
| V1 | Password chip kept a 12 h cached "8 days" after the password was changed | fresh LDAP read on the first check after start; 1 h cache near expiry; regression test |
| V2 | Arabic typed in the English window's ask box ran left-to-right and was cut | ask box follows the first letter's direction |
| V3 | A live test's throw-away clean-up counted in "Fixed for you" | test runs log to a temp folder |
| V4 | How-to said "(PASSWORD)", chip says "WINDOWS PASSWORD" | wording aligned EN + AR |

### 17.5 Rollout order
1. Create the SDP business rules (`SDP-SETUP.md`), then pilot with 10–20 users with `HelpdeskMailbox = servicedesk@company.example`.
2. Security: sign the scripts and allow-list the signer, then turn on autostart (`Install.cmd`); until then `InstallNoAutostart.cmd`.
3. After two pilot weeks: compare "user request" / "How to" / "Inquiry Help" volumes and the share of e-mail tickets that arrive
   categorised; decide on `TicketSendMode = send` and on an announcements share.

### 17.6 UI v2.0 — brand look (6 Dec 2026)
Feedback: the v2 window looked pale and scattered (many icon colours, a teal accent that is not ours, flat white cards).
Direction: same identity as the IT-manager deck. Navy `#002D62` carries the structure; gold `#FDB913` is used only for the
one primary action in each window (Diagnose, Fix it, Prepare e-mail, Got it) and for the signature line under the header;
everything else stays quiet.
| Area | Change |
|---|---|
| Tokens | One brand palette in `$script:Theme` (navy, navy panel/hairline, gold + navy text on gold, tinted neutrals, toned status colours); the per-tile rainbow tints were removed |
| Header | Brand navy; health chips on a deeper panel with a hairline; larger values; gold logo tile with a navy glyph (also the tray icon) |
| Tiles | One icon style (navy glyph on a soft blue tile), 12 px radius, soft shadow, navy 2 px border on hover and focus |
| Buttons | Primary = gold with navy text (contrast above 7:1); secondary = white with a navy outline and a soft hover |
| Result card | Status colour as a bar on the leading edge instead of a thin top line |
| Dialogs | Navy band; ticket dialog lays the description directly under the topic's fields (no empty band); how-to box sized to its steps |
| Focus | The ask box gets focus on open (no tile starts with a focus ring) |
Screenshots: `docs/screenshots/v2-ui-*.jpg`. Arabic (RTL) uses the same tokens; layouts are symmetric, so nothing is drawn twice.

## 18. UI v3 — WPF, Windows Settings layout (6 Dec 2026)
Why: the v2 window showed everything at once (chips, ask box, ten equal tiles, a fixed result card); nothing said what to
do first. Direction approved by the owner: Windows 11 Settings layout, built in WPF (in Windows, no install, no admin).
| Area | v3 |
|---|---|
| Layout | Left navigation (Home, Fix a problem, Ask IT, Help, Activity); selected item = soft navy surface + gold bar on the leading edge; trust line + log link at the bottom |
| Home | Hero status with three states (not checked yet / checking / result "as of HH:mm") and real facts; "Needs attention" rows with one action each; ask box with the result inline under it; last 3 runs |
| Fix a problem | Settings-style rows in four groups (Apps, Connection, Performance, Mail); result inline at the top of the page |
| Consent | In-window overlay: dim + card, file list read-only, Not now is the default, Fix it in gold |
| Ask IT | The smart-ticket form as a page: topics on the left, fields + description + preview on the right; daily cap and "recent topic" confirm are inline |
| Help / Activity | Answers as numbered steps in the page; 30-day numbers (fixes, estimated time saved, requests) + run list |
| Engine | `UiEngine = wpf | winforms`; the v2 window stays one release as an automatic fall back |
| Text | No text in the XAML; every string from `strings.*.json`, 71 new keys in EN and AR |
Engineering: `app/ui/Sallaha.Wpf.xaml` (static markup) + `app/ui/Sallaha.Wpf.psm1`; `Dispatcher.Run()` loop, DispatcherTimers,
WinForms tray kept; worker contract unchanged (the checks job also returns its findings for Home). Results: `TEST-REPORT.md` §6.
Screenshots of the v3 window were removed in 4.1 (the window changed since).

