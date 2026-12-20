# Sallaha — Self-Healing IT Helper for Employee PCs
*Summary for IT management · Pilot proposal · v2.0 (6 Dec 2026)*

## What it is
Sallaha ("fix it" in Egyptian Arabic) is a small agent that runs in each employee's Windows session. It finds common PC problems, fixes the safe ones by itself, and walks the employee through the rest in plain Egyptian Arabic. When a fix doesn't work, it opens a ready-to-send ticket email to the Service Desk with the full diagnosis attached, so the technician doesn't have to ask the user anything.

**Zero cost and no admin rights:** it is built on Windows PowerShell 5.1 and WPF (.NET Framework), both already on every Windows 10/11 PC. There are no licenses, no servers, no Intune, no cloud APIs and no admin rights, at install or at run time.

## What it fixes (v1)
| Area | What Sallaha does | Needs user OK? |
|---|---|---|
| Disk space | Deletes the user's old temp files (>7 days, never documents, never files in use) | No (silent) |
| Mapped drives | Reconnects the user's disconnected network drives (one try, no stored passwords) | No (silent) |
| Network | Read-only check of gateway, DNS and SAP/mail/file servers; report to IT | No (read-only) |
| Teams | Closes Teams, resets its cache (classic + new), restarts it | Yes |
| Outlook | Restarts a frozen Outlook; Safe Mode on the second try | Yes |
| Printing | Cancels the user's own stuck jobs; restores the last good default printer | Yes |
| Browser | Clears only the Edge/Chrome cache (never passwords, cookies or history) | Yes |
| SAP GUI | Clears the local SAP GUI cache, keeps the systems list | Yes |
| Frozen apps | Closes allow-listed apps that stay "Not Responding" | Yes |
| OneDrive | `OneDrive /reset` (off by default; can take hours to resync) | Yes |

Proactive checks run every 30 minutes: low disk, OneDrive stopped, Outlook/Teams frozen, days since last restart, network reachability, and default printer missing or offline.

## What v2 adds: cutting the ticket queue, not only fixing PCs
A typical service desk queue is dominated by password changes, "how to" questions and e-mailed requests that arrive with no
category or group. v2 goes after that load:

| v2 feature | What the employee sees | What the Service Desk gets |
|---|---|---|
| **Smart tickets** | Types the need in Arabic or English; Sallaha picks the topic and asks only 1–2 questions (e.g. *SAP ERP* or *SAP HCM*, employee code) | A structured e-mail with a `[SAL-T:<topic>]` subject that an SDP business rule can categorise on arrival |
| **Self-help answers** | Step-by-step answers for common "how do I" questions (password, signature, out of office, printer, disk space, software request) | Fewer "How to" and "Inquiry Help" tickets |
| **IT announcements** | A banner when IT has posted a known outage; "IT already knows" before a duplicate ticket | Fewer duplicate tickets during incidents |
| **Password expiry** | Days left in the header and one reminder a day in the last 7 days | Fewer expired-password lock-outs and resets |
| **Downloads cleanup** | Old installers listed with sizes, deleted only after OK | Fewer disk-space tickets |
| **Mailbox health** | Mailbox size; one click to empty Junk and Deleted Items; "Request Online Archive" for large mailboxes | Full-mailbox issues reported with the numbers attached |

No SDP API key on any PC and no new server: tickets reach SDP through the mailbox fetch that is already live.

## Safety model
1. **Allow-list only.** It runs only 12 coded playbooks. Config can switch a playbook off but cannot add new actions.
2. **It never deletes user data.** Caches are *moved* to a quarantine folder (3-day retention) and moved back automatically if the fix fails. It never touches Documents, Desktop, OneDrive, OST/PST or Office files, and never follows junctions or symlinks.
3. **Every fix is verified.** Each playbook runs diagnose (read-only), explain, consent, fix, verify, and rolls back on failure.
4. **Full audit log.** Every step is written locally (English JSON lines, 30-day retention). The text the user types is not logged.
5. **Dry-run mode** and a **kill switch**: local config, or one `KILL` file on a file share stops every PC at once.
6. **No secrets and no outbound traffic.** It stores no API keys and sends no telemetry. It talks only to the internal hosts IT lists, plus the user's own Outlook.

## Service Desk (ManageEngine SDP) integration, email only
- **Auto-fixed:** a short `[AUTO-FIXED]` email from the user's Outlook, capped at 5 a day. SDP counts these as deflected tickets.
- **Not fixed:** a `[SALLAHA-TICKET]` email opens with the diagnosis attached. The user reviews it and presses Send.

## Expected impact (to be measured in the pilot)
Industry experience is that a large share of first-line tickets are repeat "restart / clear cache / reconnect" issues. The pilot will measure:
- the number of `[AUTO-FIXED]` emails (tickets avoided)
- the ticket volume per category before and after
- the time-to-fix for these categories (minutes instead of queue time)
- how complete the escalated tickets are (no back-and-forth)

**Pilot plan:** 2 weeks on IT-team PCs, then 1 site (about 30 users) for 4 weeks, then a go/no-go decision based on those numbers.

## Validation so far
On a real company Windows 11 Enterprise laptop (standard user, PowerShell 5.1):
- **106/106** automated tests passed (v2, 6 Dec 2026); intent matching 60/60 + 20/20 blind; smart-ticket routing 42/42 + 20/20 blind.
- v2 live: SAP ERP and SAP HCM requests written in Arabic were routed and pre-filled correctly; the Downloads dry run found 17 old installers (2.4 GB) and deleted nothing; password expiry read without admin in under 1 second.
- A real temp cleanup freed 337 MB and touched no documents.
- A real Teams cache reset quarantined 25 items, then restarted Teams and verified it was running.
- A ticket report came out complete: model, OS, domain and the full state history.
- 12 issues found on the real device were fixed before the pilot.

## How it compares
Commercial DEX platforms (Nexthink, ControlUp, Lakeside SysTrack, Riverbed Aternity) and Intune Remediations do far more: fleet analytics, admin-level remote actions and dashboards. They need per-device licenses, a central platform and a SYSTEM-level agent. Sallaha is deliberately small. It costs nothing, needs no admin rights or server, is in Egyptian Arabic, and plugs into the SDP setup we already have by email. It is a **complement and a low-risk first step**, not a replacement.

## Known limits
- Fixes that need admin rights are not possible: spooler restart, DNS flush, network reset, drivers, updates.
- New Outlook (olk.exe) has no automation interface. Tickets fall back to a pre-filled `mailto:` and the user attaches the report. Auto-fix statistics then go to an internal file share (`StatsSharePath`) instead of email.
- Production use should sign the scripts with the company code-signing certificate and add them to the Defender/EDR allow-list. On the first test laptop the EDR blocked the start-at-sign-in registry entry (expected behaviour, not bypassed); until the allow-list is in place, the no-autostart install is used.
