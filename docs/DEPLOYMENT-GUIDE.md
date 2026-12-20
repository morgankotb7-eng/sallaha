# Sallaha — Pilot Deployment Guide (IT team PCs)

## 0. Before you start (one time, IT)
1. **Review `app/config/sallaha.config.json`** — see section 5. Fill in your own values:
   - `HelpdeskMailbox` = `servicedesk@company.example` (the SDP mailbox, confirmed). Add an SDP rule for `[AUTO-FIXED]` subjects (section 4) so these mails are filed as statistics, not as new open tickets.
   - `InternalHosts` = `servicedesk.company.example:443`. Add the SAP application server and the file server (`{Name, Host, Port}`) before the pilot.
   - `SiteName` = your company or site name; set it per site (e.g. `HQ`, `Plant-2`) if you want per-site statistics.
2. **Validate the config without installing anything:**
   `powershell -NoProfile -ExecutionPolicy Bypass -File app\Sallaha.ps1 -SelfTest`
   It prints `Config valid: True`, the proactive checks, and the Diagnose result of every playbook. **It is read-only.**
3. **Run the test suite once on a Windows PC:**
   `powershell -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1`
   It should end with `RESULT: N passed, 0 failed`. It uses only temp folders and never touches real caches.
4. **(Recommended) Sign the scripts:** see `docs/SECURITY.md` section 2. Then add the signer to Defender/EDR allow rules.
5. **Tell your security/EDR team before the pilot.** It is a PowerShell process started from HKCU\Run with `-WindowStyle Hidden`, which looks like malware persistence to EDR heuristics. **On the first test laptop the EDR terminated the installer at exactly this step.** Get the signed scripts allowlisted before using `Install.cmd`; until then use `InstallNoAutostart.cmd`.

## 1. Install on a pilot PC (as the normal user, no admin)
1. Copy the whole `Sallaha` folder to the PC, or run it from a read-only share.
2. Double-click **`Install.cmd`**.
3. The installer:
   - validates the config and refuses to install if it is invalid,
   - copies the program to `%LOCALAPPDATA%\Programs\Sallaha`,
   - creates `%LOCALAPPDATA%\Sallaha\{logs,quarantine,reports}`,
   - adds `HKCU\...\Run\Sallaha` (start at login), a Start Menu shortcut, and an entry in *Settings > Apps*,
   - starts Sallaha (a green tray icon appears).
4. **No autostart:** `InstallNoAutostart.cmd` (or `install.ps1 -NoAutostart`) does everything except the Run key; the user starts Sallaha from the Start Menu. The Run key is always written last, so a blocked write leaves a working install.
5. Re-running `Install.cmd` upgrades the program and keeps an IT-customized config. To force a new config, run `install.ps1 -Config <path>`.

## 2. Uninstall
- *Settings > Apps > Sallaha > Uninstall*, or `Uninstall.cmd`.
- `uninstall.ps1 -KeepLogs` keeps the logs for review.
- It removes the Run key, the shortcut, the Apps entry, the program folder and the data folder. Nothing else was ever changed.

## 3. Pilot test script (10 minutes per PC)
| # | Do this | Expect |
|---|---|---|
| 1 | Run `SelfTest.cmd` | Config valid, checks listed, no ERROR lines |
| 2 | Click the tray icon | RTL Arabic window, 10 big tiles |
| 3 | Type `التيمز واقف` and press Enter | Consent dialog for "Teams cache". Press **No** → "OK, nothing changed" |
| 4 | Type `الاوتلوك مش بيفتح` → **Yes** | Outlook closes and reopens; "fixed" balloon; an `[AUTO-FIXED]` mail reaches the helpdesk mailbox |
| 5 | Type `عايز اغير الباسورد` | "Didn't understand", plus a **Send to IT** button |
| 6 | Press **Send to IT** | Outlook opens a draft `[SALLAHA-TICKET]` with the report attached; you press Send |
| 7 | Pause a print job, wait 10 min, click the Printer tile | Your stuck job is cancelled |
| 8 | Set `"DryRun": true`, repeat #4 | "Dry-run: nothing was changed"; log shows `DryRunDone` |
| 9 | Set `"KillSwitch": true`, click a tile | "Sallaha is disabled by IT" |
| 10 | Open `%LOCALAPPDATA%\Sallaha\logs\*.jsonl` | One line per state transition |

## 4. ServiceDesk Plus (mail fetching) setup — SDP admin
- Make sure the helpdesk mailbox is fetched by SDP (it already is, if users email IT today).
- **Business rule 1 (stats):** subject contains `[AUTO-FIXED]` → set Category = *Self-Healed*, Status = *Closed*, Technician = none. **Only for new requests. Never let this rule touch existing tickets** (the subject tag can be spoofed by anyone).
- **Business rule 2 (tickets):** subject contains `[SALLAHA-TICKET]` → Mode = *Sallaha*, then normal triage.
- **Business rules 3+ (v2 smart tickets):** one rule per `[SAL-T:<topic>]` tag sets Category / Subcategory / Item. Full table and a sample request: `docs/SDP-SETUP.md`. Optional: without them, requests still arrive as normal e-mail requests with the suggested category in the body.
- **Report:** requests by Category = Self-Healed per week/site = tickets deflected. Compare with the same categories in the 4 weeks before the pilot.

## 5. Config reference (`sallaha.config.json`)
| Key | Default | Notes |
|---|---|---|
| Language | `ar-EG` | `ar-EG` or `en` |
| KillSwitch | false | true = agent does nothing |
| StatsSharePath | "" | UNC folder on an internal file server (host must be in InternalHosts). `TicketTeams` (optional) lists the teams a user can send a request to: `[ { "Id": "help-desk", "Name": { "en": "Help Desk", "ar": "Help Desk" }, "Members": ["a@yourcompany.com", "b@yourcompany.com"] } ]`. The request goes To every member and Cc the `HelpdeskMailbox`; the ticket appears by itself when the Service Desk turns mail with its address in To or Cc into tickets (mail-to-ticket). Do not commit real staff addresses to the shared repo: put them in the installed settings file.

Each auto-fix, each failed fix and each ticket opened through the IT portal appends one JSON line (kind, playbook or topic, state; never user text) to `<folder>\<PC>.jsonl`. Read it with `tools\Summarize-Stats.ps1 -Path <folder>`. Works for **New Outlook** users, where the `[AUTO-FIXED]` mail cannot be sent (no COM). Users need create/append rights only |
| CentralKillSwitchPath | "" | UNC folder; a file named `KILL` inside it stops all agents. The host must be in InternalHosts. Preferred: set `HKLM\SOFTWARE\Policies\Sallaha\CentralKillSwitchPath` by GPO (users can't change it) |
| DryRun | false | Diagnose and log only, never change anything |
| AllowSilentFixes | true | false = even silent-safe fixes ask first |
| CheckIntervalMinutes | 30 | 5–240 |
| NotifyCooldownMinutes | 120 | same balloon at most once per cooldown |
| ConsentTimeoutSeconds | 120 | no answer = no |
| HelpdeskMailbox | — | SDP fetch mailbox |
| SendAutoFixedEmails / MaxAutoFixEmailsPerDay | true / 5 | statistics mails, also 4 h dedup per fix |
| DiskFreePercentWarn / DiskFreeGBWarn | 10 / 5 | low-disk thresholds |
| RebootReminderDays | 7 | reminder only, never reboots |
| TempMinAgeDays | 7 | temp files younger than this are never deleted |
| QuarantineRetentionDays / LogRetentionDays | 3 / 30 | |
| InternalHosts | — | max 20 entries `{Name, Host, Port}`, TCP-tested |
| KillableProcesses | Office/Teams/browsers/SAP | system processes are refused by code |
| EnabledFixes / EnabledChecks | all except onedrive.reset | v2 adds `downloads.cleanup`, `outlook.mailbox` and the `password` check |
| TicketPortalUrl | `https://servicedesk.company.example/app/itdesk/` | https address of the IT portal. When set, the ticket button opens it and copies the request; empty = e-mail path (`HelpdeskMailbox`, `TicketSendMode`) |
| TicketSendMode | `display` | `display` = user reviews the e-mail and presses Send; `send` = sent directly (only after the SDP rules are tested) |
| TicketMaxPerDay | 10 | 1–50, smart requests per user per day |
| ExpiryWarnDays | 7 | 1–30, warn this many days before the Windows password expires (one balloon per day) |
| DownloadsMinAgeDays | 30 | 7–365, installers younger than this are never offered for deletion |
| AnnouncementsPath | "" | UNC **folder** holding `announcements.json`. Preferred: `HKLM\SOFTWARE\Policies\Sallaha\AnnouncementsPath` by GPO. Host must be in InternalHosts. **ACL: only the IT group may write; users read.** If Everyone / Authenticated Users / Domain Users can write, Sallaha ignores the folder |

### IT announcements file (`announcements.json`)
```json
{ "announcements": [
  { "id": "sap-2026-12-08", "severity": "outage", "title": "SAP is slow for all users",
    "message": "We are working on it with the vendor. No need to open a ticket.",
    "until": "2026-12-08T18:00:00+02:00", "topics": ["sap", "software-problem"], "sites": [] } ] }
```
`severity`: outage / warning / info. `until` must carry a time zone and be within 72 hours. `topics` are intent, playbook or ticket-topic ids: a user who types about SAP sees "IT is already on it" before sending a duplicate ticket. Text only: links, e-mail addresses and password wording are rejected on purpose.

## 5b. Troubleshooting tools (in `tools\`)
| Tool | What it does |
|---|---|
| `RunAllTests.cmd` (root) | Full test suite + read-only self-test with Windows PowerShell 5.1, output in `_results\` |
| `tools\DebugRunVisible.cmd` | Starts the installed Sallaha exactly like the Run key, in a visible console (startup errors readable) |
| `tools\DebugRun.cmd` | Same with UI tracing, output in `_results\app-run.txt` |
| `tools\StopSallaha.cmd` | Asks the running Sallaha to exit cleanly (`Sallaha.ps1 -Stop`) |
| Logs | `%LOCALAPPDATA%\Sallaha\logs\sallaha-YYYYMMDD.jsonl` (every transition, UI errors with stack traces, `autofixed-mail` result) and `install-*.txt` transcripts |

**New Outlook (olk.exe) users:** `[AUTO-FIXED]` mails cannot be sent (no automation interface), so set `StatsSharePath` to keep the statistics. Tickets open a pre-filled mail in the user's own mail app (mailto) and the report folder; the user attaches the file and presses Send.

## 5c. Live test launchers (in `tools\`, run on a pilot PC)
| Launcher | What it proves | Side effects |
|---|---|---|
| `LiveTypedUI.cmd` | 20 typed sentences through the real window | dry-run; restarts Sallaha |
| `LiveExtras.cmd` | stuck print job cancel, mapped-drive reconnect, stats channel | temporary job on *Microsoft Print to PDF* and a temporary drive mapping, both removed. Note: with "Let Windows manage my default printer" ON, Windows makes the last used printer (PDF) the default |
| `LiveOutlook.cmd` | classic Outlook COM send + ticket draft | sends ONE `[AUTO-FIXED]` mail to `HelpdeskMailbox`; refuses unless it equals the address in `-OnlyTo` |
| `LivePrintProbe.cmd` | which print-cancel method works without admin on this build | temporary jobs on *Microsoft Print to PDF* |

Outlook appends the user's email signature to `[AUTO-FIXED]` mails; make the SDP mail-fetch rule match the subject prefix only.

## 6. Vocabulary (what users type)
`app/config/vocab.json` holds the Egyptian/English words for each problem. To teach Sallaha a new phrase, add it to `subjects` (what is broken), `symptoms` (how it is broken) or `phrases` (a full strong sentence). Normalization is automatic: أ/إ/آ→ا, ة→ه, ى→ي, tashkeel removed, ال/و/ب prefixes handled. After editing, run `tests\Run-Tests.ps1` (or `python3 tools/intent_eval.py ...`) to check accuracy. Collect the "didn't understand" cases from the pilot. The log records the scores, not the text, so ask users what they typed.

## 7. Rollout after the pilot
- Put the folder on a read-only share and run `Install.cmd` through a logon script, or by email instructions. No admin rights or GPO are needed for the install.
- Optional GPO: the `HKLM\SOFTWARE\Policies\Sallaha\CentralKillSwitchPath` value.
