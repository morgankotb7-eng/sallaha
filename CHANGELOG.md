# Changelog

## 4.1.0 - 17 Dec 2026 (branch v4-roadmap)
- Clear "Done" cards. After a fix: "Done: fixed" and "Done. <fix name> worked and the result was checked." After a request sent by Outlook: "Done: request sent to IT". When the portal opens: "Almost done: submit it in the portal" (the ticket exists only after Submit, so it is not called done). When an e-mail waits for review: "Ready: review and press Send". Every request card shows its reference (SAL-R:xxxxxxxx); the Service Desk ticket number appears under My requests once IT receives it (IT-side exporter). Fix tickets now carry the same reference.
- New read-only check "Camera, mouse or other device not working" (devices.report + proactive check `devices`). It lists devices that Device Manager marks with a driver problem (camera, mouse, keyboard, audio, Bluetooth, printer, screen, biometric, smart card); a device with no driver yet is recognised from its USB/Bluetooth class. It never downloads or installs a driver (needs admin, supply-chain risk). The card offers a ready ticket with the device name, class, hardware ID (never the serial-bearing device path) and error code, plus "Open Windows Update". One balloon only when the set of problem devices changes; Home lists it while it lasts. Device names are not written to the checks log.
- New read-only check "Updates and restart" (updates.check + proactive check `restart`). Detects updates waiting for a restart (one reminder a day, replacing the "not restarted for N days" one), shows the Office Click-to-Run version, and offers "Check for Office updates" (Office's own updater, no admin) and "Open Windows Update". The Office button is hidden when IT manages Office updates by policy. Sallaha never restarts the PC and installs nothing itself. Launches are a fixed allowlist, logged in the audit chain, and off under the kill switch, in a dry run, or when the check is not enabled.
- Typing "camera not working", "الكاميرا مش شغالة", "usb device not recognized", "windows update stuck" or "الجهاز عايز ريستارت عشان التحديثات" finds the new checks; existing intents unchanged (66/66 and 20/20 on the Python mirror of the matcher).
- Config version 4: upgraded PCs get the two new fixes and two new checks once, like earlier upgrades.
- Design and the two fresh reviews: docs/designs/v4.1-done-devices-updates.md. New one-click check: V41Check.cmd.
- Fixes from the hands-on test on the laptop (17 Dec 2026): the عربي and Colour buttons now reopen Sallaha in the new language or colour (they only said "saved" before); hovering a row or tile no longer throws an error (the hover handler lost the module's functions); the result card scrolls into view when a row at the bottom of the Fix page is clicked; the "Devices OK" card has a Send to IT button; Activity rows say "Fixed" again.
- Arabic counts agree with the number: "من 4 أيام", "من يومين", "يوم واحد", "30 يوم" (also minutes, hours, devices, files, requests, messages). The word forms are in the Arabic strings file (`_count.forms`); English is unchanged.
- PC health on Home explains itself on hover: which items took points off (for example "-15 Recent fixes did not work"), or that nothing did.

## Requests, Ask IT topics and icons - 14 Dec 2026 (branch v4-roadmap; version still 4.0.0)
- Ask IT: 24 topics (11 new: phishing, SAP access, VPN, MFA, shared mailbox, new joiner, meeting room, phone/scanner, SharePoint access, website unblock, slow PC), mapped to real Service Desk categories. Self-help: 13 answers (5 new).
- "Copy details for IT" on Home (computer name, serial, asset tag, IP, MAC, domain, last restart).
- "My requests" on Ask IT: every request carries a short reference `[SAL-R:xxxxxxxx]`; its status (received, in progress, on hold, resolved, closed, cancelled) is read from `request-status.json`, which IT writes with `tools\Export-RequestStatus.ps1` (no names, no text).
- IT tools: `New-Announcement.ps1` (outage announcements), `Export-RequestStatus.ps1` (on-premises key or Zoho OAuth for the Cloud edition), `Setup-SdpOAuth.ps1` (stores the OAuth values encrypted for one Windows account; nothing in the repo).
- Icons: on rows and Home tiles the icon turns amber on a navy chip while the pointer or keyboard focus is on it.
- Pilot scheduling (14 Dec 2026): `tools\ScheduleStatusExport.cmd` registers a per-user task 'Sallaha status export' (every 10 min, no admin needed) that runs the Cloud export into a local folder. Measured on the laptop: LastTaskResult 0, `request-status.json` written with the closed TEST request. To move to a server/share later, re-run `Schedule-StatusExport.ps1 -Folder <share>` under a service account.
- Live check of the Cloud export (14 Dec 2026, laptop): `Setup-SdpOAuth.ps1` stored the OAuth values; `tools\LiveStatusCloud.cmd` refreshed the token and called the list API. Found and fixed: for ServiceDesk Plus Cloud `-SdpUrl` must include the portal (`https://servicedesk.<domain>/app/itdesk`); without it the API answers 200 with an empty list. One TEST request (#57869, subject with `[SAL-R:KQTT2346]`) was created in the Service Desk: the export showed it as `inprogress` (Open, technician assigned by an automatic rule), then I closed it (closure code Cancelled) and the export showed `closed`. No other request was touched.

## Design update on 4.0.0 - 14 Dec 2026 (branch v4-roadmap; version number unchanged)
Look and feel
- New colour identity "Graphite and amber": warm graphite rail and hero, cream page, amber as the one action colour (light and dark). No standard blue or green. Status colours stay separate: green = fine, red = error, burnt orange = needs attention.
- Dark mode rebuilt on the same palette (page, cards, raised surfaces, text, chips). Text and status colours checked for WCAG contrast (4.5:1 for text, 3:1 for large/amber on graphite); the check is part of the test suite.
- Quiet motion: Health number counts up, pages fade in (160 ms), result cards rise in, a running fix pulses its top bar, buttons press in, the consent and welcome cards fade in. Off automatically when Windows animations are off, on remote sessions, or with `Motion: off` in the config / `SALLAHA_NO_MOTION=1`.
- The IT weekly report and the tray icon use the same palette.
- New logo (hexagon nut with a pulse line, graphite on cream) in the rail, Welcome card, tray and Start Menu icon.
- The builder's name is shown once on Home (signature card) and on About, plus the Welcome footer; it is no longer repeated in the navigation rail (a test guards this).
- New test `tools\LiveSlow.cmd`: runs the live UI check under heavy CPU load and with motion off for comparison.

## 4.0.0 — 12 Dec 2026 (branch v4-roadmap)
Users
- First run: a Welcome screen, then a plain privacy screen that says the PC name and Windows username are recorded with every fix and request (and whether statistics go to IT on this PC). Nothing runs until it was read once. It can be read again from About.
- "Did it work?" after every fix (Yes / No; No opens a ready request), Undo for fixes that moved things to quarantine or backed them up, and a 24-hour follow-up ("Is it still working?").
- "Fix it later": the consent card offers in 1 hour / 1 PM / 5 PM / tomorrow 9 AM; the fix runs then without asking again.
- Health score 0-100 on Home, from the proactive checks (disk, network, restart, OneDrive, apps, printer, password, failed fixes), every point explained.
- "IT already knows": when an IT announcement covers the topic, Ask IT says so before a request is sent (Send anyway stays possible).
- Offline queue: a request made while the IT portal cannot be reached is kept on the PC and offered again when the connection is back; statistics lines wait locally and are sent later.
- About page: version, update ring, the builder credit, what is recorded, Copy diagnostics (PC facts, never typed text), Check the activity log.
- Builder credit under the navigation rail and on About: "By Mohamed Kotb / Senior Service Desk Team Lead". The company name is removed from the window, texts and prepared e-mails.
- Dark mode follows Windows (setting `Theme`: system / light / dark). High DPI: the minimum window size never exceeds the work area (125-200 % scaling on small screens).
- Two new fixes from the most common requests: Outlook/Teams keep asking for the password (saved sign-ins cleared, asks first) and an Office add-in disappeared / crash memory (backed up, cleared, undoable).
IT and the manager
- IT console (visible to `itStaff` in the central roster): IT hours returned (fixes that worked x IT's own minutes per ticket, formula shown), fixes that did not work, requests, possible mass outages (one problem from many PCs within an hour), sites, repeat-problem PCs, playbook ideas from recurring requests with an Approve button, weekly HTML and monthly PDF reports. Every number is counted from the statistics records.
- Central team roster (`RosterPath\roster.json`) with a cached copy; the local config is only the fallback.
- Staged rollout rings and a kill switch per fix or for all (`RolloutPath\rollout.json`); automatic update from a share with SHA-256 manifest check and automatic rollback when the new version does not report ready.
- Undo moves a folder back in one rename (a file the app still holds open can no longer leave it half moved) and parks a recreated folder under a fresh name; when Undo cannot finish, the card explains why and offers Try again.
- The shipped config carries placeholders (`servicedesk@company.example`) instead of the real service desk mailbox and portal; the real values stay on the IT kit.
- A version the updater had to roll back is remembered on that PC and not installed again at every check (no reinstall loop); a newer version clears it.
- No-code playbooks (JSON, three allowed step types, dry run, undo) approved centrally.
- Tamper-evident activity log (hash chain) for fixes, undo, requests, schedules, approvals and updates.
- Uninstall keeps a backup and can be undone (`-Restore`); a failed step is rolled back.
- Tools: `New-PilotKit.ps1`, `Collect-PilotResults.ps1`, pilot feedback form, `Test-SallahaSignature.ps1`, `Publish-SallahaUpdate.ps1`, `New-SallahaReport.ps1`, `V4Check.cmd`, `tools\LiveUpdate.cmd` (live check of update, rollback, rings, kill switch, no-code). `RunAllTests.cmd` no longer clears other runs' results.
- Config v3 (new keys: RosterPath, RolloutPath, UpdateSharePath, NoCodePlaybooksPath, AllowLocalSharePaths (pilot/test only), MinutesPerFix, Theme, FollowUpHours, OutageHosts). A v2 config gets the two new fixes once.

## 3.3.0 — 8 Dec 2026
- Send to a team: new setting `TicketTeams` (list of Id, Name en/ar, Members = the e-mail of every person in the team). When it is filled, the Ask IT form shows "Send this request to"
  with the default Service Desk route first and one entry per team. A chosen team gets the prepared request by e-mail To every member, with the Service Desk address in Cc
  (that Cc is what makes the Service Desk open a ticket; the subject also carries `[SAL-T:topic][TEAM:id]`). It is sent straight away only with `TicketSendMode = send`,
  otherwise the draft opens for the user to press Send. Empty list = nothing changes.
- The central stats record which team a request went to (`topic>team`, state `SentToTeam` or `MailPrepared`). Still no user text.
- Taskbar icon: setting the shortcut identity is retried when a freshly saved shortcut is briefly locked (it failed once on a real PC, which also caused a false installer warning).
- A ticket appears in the Service Desk automatically only if the Service Desk turns incoming mail into tickets (mail-to-ticket). Sallaha does not call the Service Desk API.

## 3.2.2 — 8 Dec 2026
- Central statistics (when `StatsSharePath` is set): besides auto-fixes, the share now also gets a record when a fix FAILED
  (needs IT / rolled back) and when a user opened the IT portal for a ticket (topic only, never the user's words). Records carry a `kind`.
- New `tools\Summarize-Stats.ps1 -Path <share>`: counts fixes, failed fixes and opened tickets per playbook/topic and PC. Read-only.
- The portal result card now says the ticket exists only after the user presses Submit. Activity keeps saying "Requests prepared".
- Reviewed the "NEEDS-FIX" lines of the self-test: they are the Diagnose step of user-started fixes (restart Outlook, reset OneDrive),
  which always offer the fix with a consent text; the Home page only shows real findings from the proactive checks. No change needed.

## 3.2.1 — 8 Dec 2026
- Taskbar: Sallaha now shows its own icon (gold wrench) instead of the PowerShell icon, and can be pinned with that icon.
  The app gets its own Windows identity (`Sallaha.App`); the installer writes `sallaha.ico` and gives the Start Menu shortcut
  the same icon and identity. Pin it from the Start Menu entry (right-click > Pin to taskbar). No admin needed.

## 3.2.0 — 8 Dec 2026
- "Open a ticket with IT" no longer needs e-mail. With `TicketPortalUrl` set (the company's ServiceDesk Plus address), the
  button opens the portal in the browser and copies the request (the user's words, topic, PC name, user name, short technical
  report) so the user pastes it into a New Incident. The ticket is then created by the user in the SDP, so the SDP sets the
  requester's Site from Active Directory and its own rules route it to Help Desk, Sales or the factory technicians.
- If the portal cannot be opened, or `TicketPortalUrl` is empty, the old e-mail path is used (nothing else changed).
- If the text cannot be copied, the folder with the request file opens instead.
- `UpdateInstalled.cmd` now also resets the installed settings to this copy's shipped config.

## 3.1.1 — 8 Dec 2026
- Home: "Can't find a fix? Open a ticket with IT" link (opens the Ask IT form).
- "Last restart" wording for 1 and 2 days (was "1 days ago").

## 3.1.0 — 6 Dec 2026 (design "Command Center", picked by the owner from three options)
- Navy icon rail (88 px) with short labels; the selected page has a gold icon and a lighter navy tile.
- Home: one navy hero card that states the single most important thing (not checked / checking / all good / the top problem)
  with one gold action (Fix it now, Clean up, Show me how, Ask IT) and "Check again".
- Three status cards beside it (Windows password, Disk, Last restart) with OK / CHECK badges; a value that is not known
  says so ("Not available on this PC") instead of showing a fake OK.
- Ask bar with a placeholder, and four quick fixes (Outlook, Teams, Network, Slow PC) with colour-coded icons; the same
  colours mark the topics on the Fix page.
- Removed from Home: the recent-activity list and the "Open logs" link (the tray menu still has Open logs).
  Activity now lists only what was fixed ("Fixed recently"); declines and dry runs stay in the log.
- "1 days ago" reads "Yesterday".
- Only the new window ships: the v2 WinForms window, the `UiEngine` setting and its fall back, and the v1/v2 test
  launchers were removed. If the window cannot start, `ui-error` is logged and the user sees a short message.
- Settings > Apps shows the real version (was always 1.0.0).
- 116/116 tests on the laptop; `UIv3.cmd` English and Arabic all OK, smallest window: nothing clipped.

## 3.0.0 — 6 Dec 2026
- New window (UI v3) in WPF with a Windows 11 Settings layout: left navigation (Home, Fix a problem, Ask IT, Help, Activity) and pages.
- Home: health status with real facts (password days, free disk, last restart), "Needs attention" list from the latest check with one action per row, ask box with an inline result, recent activity.
- Consent is an in-window overlay (safe answer is the default, page behind disabled, 400 ms click guard, answer only for the request on screen).
- Ask IT is a page (13 topics, prefill from the ask box as in v2); Help shows answers as steps in the page; Activity lists the last 30 days from the local log.
- Arabic right-to-left from the start; engine switch `UiEngine = wpf | winforms` with an automatic fall back to the v2 window if WPF cannot start.
- 116 automated tests pass on Windows PowerShell 5.1 (106 + 10 for v3); live UI check `UIv3.cmd` (dry run, English and Arabic).
- Faster start (4.6 s cold, 2.3 s from the Start Menu when running), worker opens off the UI thread, flat combo box, one real fix verified, installed on the test laptop.

## 2.0.0 — 6 Dec 2026
- Smart tickets: 13 ServiceDesk Plus topics, Arabic/English, pre-filled fields (SAP ERP / SAP HCM, employee code, IP), `[SAL-T:<topic>]` subjects for SDP business rules.
- Self-help answers (8), IT announcements banner, Windows password expiry chip and reminder.
- New playbooks: `downloads.cleanup` (old installers only, file list shown first), `outlook.mailbox` (mailbox health).
- UI in a navy + gold brand look, ticket and how-to dialogs sized to their content, Arabic input right-to-left.
- Password expiry re-read on the first check after start; config v1 → v2 auto-upgrade.
- 106 automated tests pass on Windows PowerShell 5.1.

## 1.4 — 5 Dec 2026
- English UI v2 (health strip, drawn tiles, result card), 88 tests, 19 real-device fixes (see docs/designs/design_draft.md §15).
