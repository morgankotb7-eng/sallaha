# Sallaha / صلّحها v4.1 — self-healing IT helper (per-user, no admin)

> Built by Mohamed Kotb · Senior Service Desk Team Lead

> English UI by default (set `"Language": "ar-EG"` in `app\config\sallaha.config.json` for Egyptian Arabic, or press عربي on the About page). Users can type problems in English or Arabic.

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

## 10-minute check on a laptop
1. Unzip anywhere (e.g. `C:\Users\<you>\Downloads\Sallaha`). If downloaded from mail/web: right-click the zip → Properties → **Unblock** first.
2. Double-click `V41Check.cmd` and wait about 10 minutes. Read `_results\v41-tests.txt` (expect `0 failed`), `_results\ui-v4-en.txt` and `_results\ui-v4-ar.txt` (every step `OK`) and `_results\install-v4.txt`. Nothing is e-mailed or submitted.
3. To try it by hand first in dry run: set `"DryRun": true` in `app\config\sallaha.config.json` and double-click `Install.cmd` (or `InstallNoAutostart.cmd` if your EDR blocks the Run key; see docs/TEST-REPORT.md §4). Nothing changes in dry run.
4. Set `"DryRun": false` and run `UpdateInstalled.cmd` for real fixes.
5. `Uninstall.cmd` removes everything and restores what Sallaha moved.

See `docs/DEPLOYMENT-GUIDE.md` and `docs/PILOT-v4.md` for the pilot, and `docs/SDP-SETUP.md` for the SDP mail rules (smart tickets).

## What v2 adds
Smart tickets (13 SDP topics, Arabic/English, pre-filled fields, `[SAL-T:<topic>]` subject for SDP rules), 8 self-help answers,
IT announcements banner, Windows password expiry, Downloads cleanup (old installers only, list shown first), mailbox health
(classic Outlook). Details: `docs/designs/design_draft.md` §17, results: `docs/TEST-REPORT.md` §4.
Before rollout set `HelpdeskMailbox`, `TicketPortalUrl` and the `InternalHosts` service desk entry in `app\config\sallaha.config.json`: the repository ships placeholders (`servicedesk@company.example`); the real values and team roster stay on the IT kit/share only.

## What v3 adds
A new window in WPF: Home (one status card with its fix button, password / disk / restart cards, ask box, quick fixes),
Fix a problem, Ask IT (smart tickets as a page), Help and Activity. Arabic is right-to-left. Consent is an in-window
overlay where "Not now" is the default. Since 3.1 the WPF window is the only window: the v2 WinForms window and the
`UiEngine` setting were removed (an old config that still has `UiEngine` loads; the setting is ignored). Details: `docs/designs/design_draft.md` §18,
results: `docs/TEST-REPORT.md` §6.

## What v4 adds
First-run Welcome + privacy screen (PC name and username recorded, said plainly), "Did it work?", Undo, 24-hour follow-up,
"Fix it later", health score, "IT already knows", offline queue, About + Copy diagnostics, dark mode, high-DPI sizing, two new
fixes, and for IT: the IT console (hours returned, outages, sites, repeat PCs, playbook ideas with Approve, weekly/monthly
reports), central roster, rollout rings + kill switch, update from a share with rollback, no-code playbooks, tamper-evident log,
uninstall with restore. Full list: `CHANGELOG.md`. Central files: `docs/CENTRAL-FILES.md`. Pilot: `docs/PILOT-v4.md`.
Signing: `docs/CODE-SIGNING.md`. One-click laptop check: `V41Check.cmd` (results in `_results\`).

## What 4.1 adds
Clear "Done" messages after a fix, an e-mail or a ticket (with a reference number), a device/driver check (finds a camera,
mouse, printer or USB device with a driver problem and gets IT the details; it installs no driver), an updates check (pending
restart, Office update), and fixes from a hands-on test on a real laptop (language and colour switch, Arabic counts and
right-to-left numbers, health score explained on hover). Details: `CHANGELOG.md`, design: `docs/designs/v4.1-done-devices-updates.md`.

## License
Copyright (c) 2026 Mohamed Kotb El-Zomrany. All rights reserved. You may read the code and try Sallaha on your own PC;
copying, changing, re-publishing or removing the author's name needs written permission. Full terms: `LICENSE`.
