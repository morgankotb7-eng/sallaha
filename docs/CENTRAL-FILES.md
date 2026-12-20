# Central files (one place for IT, read by every PC)

All paths are UNC folders on a server listed in `InternalHosts`. A GPO value under `HKLM\SOFTWARE\Policies\Sallaha`
(read-only to users) wins over the user-writable config for `RosterPath`, `RolloutPath`, `UpdateSharePath`,
`NoCodePlaybooksPath`, `AnnouncementsPath` and `CentralKillSwitchPath`.

## roster.json (in RosterPath) - teams for "Send to a team", and who sees the IT console
```json
{ "version": 1,
  "teams": [ { "Id": "sap-sales", "Name": { "en": "SAP Sales", "ar": "SAP Sales" }, "Members": ["first.last@company.example"] } ],
  "itStaff": ["windows-username-of-it-manager", "another-it-user"] }
```
Invalid entries are skipped and logged; duplicates make the file invalid. PCs keep the last good copy
(`%LOCALAPPDATA%\Sallaha\roster-cache.json`) when the share is offline, and fall back to the local config last.
Real addresses live only in this file on the share (and in the owner's laptop config), never in the repo.

## rollout.json (in RolloutPath) - rings, kill switch, target versions
```json
{ "killAll": false, "killFixes": ["sap.cache"],
  "rings": [ { "name": "pilot", "hosts": ["PC-001", "PC-002"] }, { "name": "early", "percent": 10 }, { "name": "broad", "percent": 100 } ],
  "targets": { "pilot": "4.0.1", "early": "4.0.0", "broad": "4.0.0" } }
```
A PC belongs to the first ring that names it, otherwise to the first ring whose `percent` is above its stable bucket
(0-99 from the PC name, so the same PC always lands in the same ring). `killAll` stops every fix on every PC;
`killFixes` stops only those fixes. Setting a ring's target lower than what it runs rolls the ring back.

## updates (UpdateSharePath\<version>\) - published by tools\Publish-SallahaUpdate.ps1
Each version folder holds the app plus `manifest.json` (SHA-256 of every file). A package with a changed, missing or
extra file, or one that carries `config\sallaha.config.json`, is refused. On update the PC keeps the old version as
`Programs\Sallaha.prev`, starts the new one and waits for it to report ready (90 s); if it does not, the old version is
put back automatically. Every step is in the log and in the tamper-evident audit log.

## approved\ (in NoCodePlaybooksPath) - no-code playbooks
`nc.<name>.json` files. Steps allowed: `closeApp` / `startApp` (only apps in `KillableProcesses`) and `moveToQuarantine`
(a folder under `%LOCALAPPDATA%` or `%APPDATA%`, at least three levels deep, through the same path guard as the built-in
fixes, so Undo works). Every run asks the user first and shows the steps; dry run lists the plan without changing
anything. Templates ship in `app\config\nocode\`; the IT console offers them when a request topic keeps coming back
and copies the file here when IT presses Approve.

## announcements.json (AnnouncementsPath) - written with tools\New-Announcement.ps1
Shown as the banner on Home and as "IT already knows" before a request on the same topic.
IT does not edit the file by hand: `New-Announcement.ps1 -Folder <AnnouncementsPath> -Id mail-0305 -Severity outage -Title "..." -Message "..." -Topics vpn -Hours 3`
checks the notice with the same rules the PCs use (text only, no links / e-mail addresses / password wording, title up to 80 and message up to 300
characters, visible at most 72 hours, known topic ids) and refuses a notice a PC would drop. `-List` shows what is active, `-Remove <id>` takes one down,
`-WhatIf` prints the file without writing it. Expired notices are removed whenever the tool runs.

## request-status.json (same folder as announcements.json) - written by tools\Export-RequestStatus.ps1
Feeds the "My requests" list on the Ask IT page. One entry per request: `ref` (the 8-character code in the subject as `[SAL-R:xxxxxxxx]`),
`id` (the ServiceDesk Plus request number), `status` (one of received, inprogress, onhold, resolved, closed, cancelled) and `updated`.
No names, subjects or free text. A PC only shows entries whose `ref` it created itself and reads the file at most 512 KB, with the same
share checks as announcements. Without this file the list still works, it shows "Prepared" and, after 30 minutes with the file present but
no entry, "Not seen by the Service Desk yet".
Set up (IT, once): the live SDP is the Cloud edition, so use OAuth: the SDP admin creates a Zoho "Self Client" with the scope `SDPOnDemand.requests.READ` and generates a refresh token; keep client id, secret and refresh token outside the repo: run `tools\Setup-SdpOAuth.ps1` once as the account that runs the task (hidden prompts, stored encrypted with DPAPI for that account only; environment variables `SDP_CLIENT_ID`, `SDP_CLIENT_SECRET`, `SDP_REFRESH_TOKEN` still work), then schedule
`powershell -File tools\Export-RequestStatus.ps1 -Cloud -Folder <AnnouncementsPath> -SdpUrl https://servicedesk.<company-domain>/app/<portal>` every 5-10 minutes. (On-premises SDP: `SDP_API_KEY` instead of `-Cloud`.)
`-FromFile <saved SDP answer.json>` runs the same conversion without SDP (used by the tests).

## Statistics (StatsSharePath) - one <PC>.jsonl per PC
One line per event: `ts, site, host, user, kind, playbook, state` (kinds: fix, fix-failed, ticket, feedback, followup,
health, undo). PC name and Windows username are recorded (the privacy screen says so). Never what the user typed.
While the share is offline the lines wait in `%LOCALAPPDATA%\Sallaha\stats-queue.jsonl` and are sent later.

Cloud edition: the address must include the portal name (the part after /app/ in the browser address bar, for example /app/itdesk). Without it the API answers 200 with an empty list, because it looks at a different portal.
