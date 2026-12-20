<p align="center">
  <img src="docs/media/banner.jpg" alt="Sallaha - asks first, logs every step, undo anytime. Built by Mohamed Kotb, Senior Service Desk Team Lead" width="860">
</p>

<h1 align="center">Sallaha · صلّحها</h1>
<p align="center"><b>The self-healing IT assistant that fixes the everyday PC problems before they become tickets.</b><br>
Runs on every Windows PC as the user · no admin rights · no server · asks before every change · undo anytime · English and Arabic</p>

<p align="center">
  <img alt="Windows 10/11" src="https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4">
  <img alt="PowerShell 5.1" src="https://img.shields.io/badge/PowerShell-5.1-5391FE">
  <img alt="No admin rights" src="https://img.shields.io/badge/admin%20rights-not%20needed-2E7D32">
  <img alt="English and Arabic" src="https://img.shields.io/badge/UI-English%20%7C%20Arabic%20RTL-F2A900">
  <img alt="170 automated tests" src="https://img.shields.io/badge/tests-170%20passing-2E7D32">
  <img alt="Version 4.1.0" src="https://img.shields.io/badge/version-4.1.0-1B2A4A">
</p>

<p align="center"><img src="docs/media/demo.gif" alt="Sallaha finds the fix, asks first, fixes it, and can undo it" width="860"></p>

---

## Why Sallaha exists

Most of what reaches a service desk is not hard. Outlook frozen. Teams acting up. A print job stuck in the queue.
Outlook asking for the password again after a password change. A full disk. A camera with a driver problem.

Each of these takes an engineer a few minutes. Together they fill the queue, push the SLA, and keep the team away from
the problems that really need a person.

**Sallaha takes that layer off the queue.** It lives next to the clock on every PC, checks the PC on its own, fixes the
common problems itself after the user says OK, and when it cannot fix something, it hands IT a ticket that is already
complete. The service desk gets fewer tickets, better tickets, and numbers it can show.

## What it does, in three moves

| 1 · Detect | 2 · Fix | 3 · Escalate, ready |
|---|---|---|
| Checks the PC every 30 minutes: disk, OneDrive, frozen apps, days since restart, network, printer, password expiry, devices with driver problems, pending restart. | Runs one of **16 built-in playbooks** after the user's OK: diagnose, explain, fix, verify, and roll back if it did not help. Every fix can be undone. | When a fix needs IT, it prepares the ticket with the PC name, serial number, error codes and a short technical report, and gives the user a reference number. |

<p align="center"><img src="docs/media/fix-consent.jpg" alt="Sallaha says exactly what it will do and asks first" width="860"></p>

## What it gives each person

### The employee
- Types the problem in English or Egyptian Arabic ("الأوتلوك مهنّج") and gets the right fix, answer or IT form.
- One click fixes, with a clear answer every time: **Done: fixed**, or **Done: request sent to IT** with a reference.
- **13 step-by-step self-help answers** (password change, signature, out of office, Wi-Fi, disk space, printing, phishing and more).
- "Fix it later" scheduling, a 24-hour "Did it work?" follow-up, and a health score for their own PC.

### The service desk team
- **Fewer repeat tickets**: the common fixes happen on the PC, at the moment the problem happens.
- **Better tickets**: **24 smart ticket topics** ask only the 1-2 questions that matter and arrive with the device details,
  so the first reply is a fix, not a question. A `[SAL-T:<topic>]` subject lets ServiceDesk Plus rules route them on arrival.
- **"IT already knows"**: during an outage, users see the announcement instead of opening duplicate tickets.
- **Mass-outage signal**: the same problem from several PCs within an hour is flagged in the IT console.

### The IT manager
- **IT console dashboard**: IT hours returned, fixes that worked, fixes that did not work, requests via Sallaha,
  results by site, PCs with repeat problems, and new playbook ideas from recurring requests (one click to approve).
- **Weekly HTML and monthly PDF reports**, ready to forward.
- **Every number is measured**: the console counts only what PCs actually recorded. The only estimate is the minutes one
  avoided ticket costs, and IT sets that number itself.

<p align="center"><img src="docs/media/it-console.jpg" alt="IT console: hours returned, fixes that worked, requests via Sallaha, by site" width="860"></p>

## How it saves cost, without made-up numbers

```
IT hours returned  =  fixes that worked  ×  minutes one avoided ticket costs  ÷  60
                      (counted from the PCs)  (your own number, default 20, per fix if you like)
```

Sallaha does not promise a percentage. It measures. Run a pilot on a few PCs and the IT console shows what was fixed,
what was not, and how many engineer hours that returned, for your own environment.

## The fixes

| Apps | Connection and printing | Performance and storage | Mail | Devices and updates |
|---|---|---|---|---|
| Restart Outlook | Network check | Close frozen apps | Mailbox health (Junk / Deleted Items) | Device and driver check |
| Reset Teams cache | Reconnect shared folders | Clean temporary files | Outlook / Teams keeps asking for the password | Updates and restart (Office and Windows) |
| Clear browser cache | Fix printing (stuck queue) | Clean old installers from Downloads | | |
| Clear SAP GUI cache | | | | |
| Reset OneDrive | | | | |
| Office add-in disappeared or keeps crashing | | | | |

Each playbook follows the same safe path: **diagnose → explain → ask → fix → verify → roll back if it did not help**.
IT can also add **no-code playbooks** (a JSON file on a share) without shipping a new version.

<p align="center"><img src="docs/media/device-check.jpg" alt="Device and driver check hands IT a ready ticket" width="860"></p>

## Built for a real company network

| Safety and control | Rollout and operations |
|---|---|
| Runs as the user. **No admin rights, no service, no server, no API key on the PC.** | Per-user install in one click; uninstall restores everything Sallaha moved. |
| Asks before every change; "Not now" is the default. | **Rollout rings** (pilot → early → broad) and a **central kill switch**. |
| Every change can be undone; moved files are quarantined, not deleted. | **Updates from a share with automatic rollback.** |
| **Tamper-evident activity log** on every PC. | Central roster of IT teams, IT announcements, offline queue. |
| Path guard: never touches Documents, Desktop or OneDrive. | Code-signing support for AppLocker / WDAC environments. |
| Privacy screen on first run says exactly what is recorded (PC name, username, problem type, result). Nothing typed is recorded. | Light and dark theme, high-DPI, English and Arabic right-to-left. |

## Tested on a real company laptop

- **170 automated tests** pass on Windows PowerShell 5.1 (Windows 11 Enterprise, standard user, no admin rights).
- **Live UI check, 27 steps, in English and in Arabic**: every step passes.
- Installed copy verified file by file against the kit, with zero UI or worker errors after start.
- Intent matching: 60/60 realistic English, Arabic and Franco-Arabic sentences after tuning; 85-97% on first contact.

Full record: [`docs/TEST-REPORT.md`](docs/TEST-REPORT.md).

## Quick start

1. Download this repository (Code → Download ZIP), unzip it, then right-click the zip → Properties → **Unblock** first if Windows asks.
2. Double-click **`InstallNoAutostart.cmd`**, then **`OpenSallaha.cmd`**. Try it in dry run first: set `"DryRun": true` in `app\config\sallaha.config.json`.
3. For your company: set your service desk mailbox, portal address and internal hosts in `app\config\sallaha.config.json`
   (the repository ships placeholders only), then follow [`docs/DEPLOYMENT-GUIDE.md`](docs/DEPLOYMENT-GUIDE.md) and the pilot plan
   [`docs/PILOT-v4.md`](docs/PILOT-v4.md).

| Document | What it covers |
|---|---|
| [`docs/IT-MANAGER-SUMMARY.md`](docs/IT-MANAGER-SUMMARY.md) | One-page summary for IT management |
| [`docs/DEPLOYMENT-GUIDE.md`](docs/DEPLOYMENT-GUIDE.md) | Configuration and rollout |
| [`docs/SDP-SETUP.md`](docs/SDP-SETUP.md) | ServiceDesk Plus rules for smart tickets |
| [`docs/CENTRAL-FILES.md`](docs/CENTRAL-FILES.md) | Rings, kill switch, roster, announcements, updates |
| [`docs/SECURITY.md`](docs/SECURITY.md) | Security design |
| [`docs/TEST-REPORT.md`](docs/TEST-REPORT.md) | Every test round and its results |
| [`CHANGELOG.md`](CHANGELOG.md) | Version history |

## How it is built

```mermaid
flowchart LR
    U[Employee] -->|types a problem or clicks a fix| W[Sallaha window<br/>WPF, English / Arabic]
    W --> M[Intent matcher]
    M --> P[16 playbooks<br/>diagnose · explain · ask · fix · verify · roll back]
    C[Checks every 30 min] --> W
    P --> Q[Quarantine + undo]
    P --> L[Tamper-evident log]
    P -->|cannot fix| T[Smart ticket<br/>with device details]
    T --> SD[(ServiceDesk Plus)]
    L --> S[(Statistics share)]
    S --> IT[IT console + weekly / monthly reports]
    R[(Rollout share:<br/>rings, kill switch, updates)] --> W
```

For developers, the folder layout:

```
Sallaha/
  Install.cmd / InstallNoAutostart.cmd / Uninstall.cmd     double-click entry points (no admin)
  OpenSallaha.cmd               open the installed Sallaha window
  UpdateInstalled.cmd           replace the installed copy with this one (keeps settings and history) -> _results\update.txt
  RunAllTests.cmd               tests + read-only self-test with Windows PowerShell 5.1 -> _results\
  SelfTest.cmd                  read-only self-test only
  V41Check.cmd                  one-click v4.1 check: tests, read-only device/update probe, live UI (EN + AR), install, install check -> _results\v41-*.txt
  V4Check.cmd                   the longer v4 check (~20 min: dark mode, one reversible real fix + Undo, update/rollback, uninstall/restore)
  install.ps1 / uninstall.ps1   per-user installer (HKCU only)
  app/
    Sallaha.ps1                 entry: tray app, -Show, -SelfTest, -CheckOnce, -DryRun
    src/Sallaha.Core.psm1       config, logging, path guard, quarantine, intent matcher, state machine, e-mail, strings
    src/Sallaha.Platform.psm1   the ONLY Windows-touching code (mockable)
    src/Sallaha.Checks.psm1     proactive checks (disk, password, restart, devices, pending restart, ...)
    src/Sallaha.Ops.psm1        health score, IT console, reports, rings, kill switch, updates
    src/Sallaha.Worker.ps1      background runspace (fixes never freeze the UI)
    src/playbooks/*.ps1         16 playbooks: diagnose -> explain -> consent -> fix -> verify -> rollback
    ui/Sallaha.Wpf.psm1 + .xaml the window (WPF) + tray, English and Arabic right-to-left
    config/                     sallaha.config.json, vocab.json, tickets.json, howto.json, nocode/, strings.en.json, strings.ar-EG.json
  tests/Run-Tests.ps1           dependency-free test suite (+ fixtures)
  tools/LiveUIv4En.cmd, LiveUIv4Ar.cmd, LiveUIv4Real.cmd    one live UI run (English / Arabic / one real reversible fix)
  tools/Check-InstallV4.ps1     checks the installed copy (files identical to the kit, start log, no errors) -> _results\install-v4.txt
  tools/intent_eval.py, ps_lint.py, Sign-Sallaha.ps1        intent accuracy, PS 5.1 lint, code signing
  tools/StopSallaha.cmd, DebugRunVisible.cmd, DebugRun.cmd  stop / troubleshoot the installed app
  docs/                         IT manager summary, deployment guide, pilot plan, security notes, designs, test report
```

Run the tests with `RunAllTests.cmd` (results in `_results\`), or the full check with `V41Check.cmd`.

## Author

**Mohamed Kotb El-Zomrany** · Senior Service Desk Team Lead
[LinkedIn](https://www.linkedin.com/in/mohamed-kotb-5386b6176)

## License

Copyright (c) 2026 Mohamed Kotb El-Zomrany. All rights reserved. You may read the code and try Sallaha on your own PC;
copying, changing, re-publishing or removing the author's name needs written permission. Full terms: [`LICENSE`](LICENSE).
