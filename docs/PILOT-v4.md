# Sallaha 4.0 pilot (3-5 PCs)

The pilot answers three questions with measured numbers only: do the fixes work on real PCs, do users understand the
app (privacy screen, "Did it work?"), and do statistics reach IT. Nothing in this plan assumes a result.

## 0. Before the pilot (IT, one time, about 30 minutes)
1. Create the shares (read for users, write for IT) and put the folders on one internal server listed in `InternalHosts`:
   `\\<server>\sallaha\stats` (users: create files + append data only), `\\<server>\sallaha\central` (users: read),
   `\\<server>\sallaha\updates` (users: read).
2. In the pilot config (`app\config\sallaha.config.json`): `StatsSharePath`, `RosterPath`, `RolloutPath`,
   `UpdateSharePath`, `AnnouncementsPath` = those UNC paths; `SiteName` per site (e.g. `HQ`, `Plant-1`);
   `DryRun: false`; `AllowLocalSharePaths: false`. See `docs/CENTRAL-FILES.md` for the files that go in `central`.
3. Copy the real `roster.json` (teams + `itStaff`) to `central` - the real e-mail addresses live only there, never in the repo.
4. Sign the scripts if the pilot PCs require it (`docs/CODE-SIGNING.md`).
5. Build the kit: `powershell -File tools\New-PilotKit.ps1` -> `_results\Sallaha-4.0.0-pilot.zip`. The script refuses a
   config with DryRun or AllowLocalSharePaths on.

## 1. On each pilot PC (the user's own login, no admin, 5 minutes)
1. Copy the zip, right-click -> Properties -> Unblock, unzip.
2. Double-click `InstallNoAutostart.cmd` (or `Install.cmd` if your EDR allows the Run key).
3. Sallaha opens with the Welcome and the privacy screen. The user reads it and presses "I understand".
4. Check: the tray icon is there; Home shows the health score; `SelfTest.cmd` ends without FAIL lines.
5. Write the PC name, site, user and Windows build in the pilot sheet (table below).

## 2. During the pilot (5 working days)
- Users work normally and use Sallaha when something breaks. They answer "Did it work?" after each fix.
- Day 2: IT opens the IT console (it appears for users listed in `itStaff`) and checks that records arrive from every PC.
- Day 3: IT posts a test announcement (`announcements.json`, `until` within 72 h) and checks that it shows on all PCs,
  and that "IT already knows" appears in Ask IT for its topic.
- Day 4: optional update test: publish 4.0.1 with `tools\Publish-SallahaUpdate.ps1`, set `"targets": {"pilot": "4.0.1"}`
  in `rollout.json`; within one check interval the pilot PCs update; set it back to `4.0.0` to test the rollback path.
- Any day: if anything goes wrong, create the file `KILL` in `CentralKillSwitchPath` (or `"killAll": true` in
  rollout.json): every PC stops fixing within 10 minutes (it keeps showing announcements).

## 3. Collecting results (last day)
- On each PC: double-click `CollectPilot.cmd` -> one zip on the Desktop (no user text inside: the saved requests and
  ticket texts are left out on purpose). Collect the zips.
- Each user fills `pilot-feedback-form.html` (opens in the browser, works offline) and pastes the copied answers to IT.
- IT: `powershell -File tools\New-SallahaReport.ps1 -StatsPath \\<server>\sallaha\stats -Period weekly`.

## 4. Go / no-go (decided from the collected numbers)
| Check | Source | Pass when |
|---|---|---|
| Fixes that worked vs did not | weekly report | no fix type fails more often than it works |
| "Did it work?" answers | weekly report | most answers are yes; every "no" was looked at |
| Errors | `logs` in the pilot zips (`ui-error`, `worker-error`) | none that stop the window or a fix |
| Statistics reach IT | IT console | records from every pilot PC |
| Users understood the privacy screen | feedback form | nobody was surprised by what is recorded |
| A real mail-to-ticket from a real team | SDP | the request arrives in the right group (owner confirms) |

## Pilot sheet
| PC | Site | User | Windows | Installed | Collected zip | Notes |
|---|---|---|---|---|---|---|
| | | | | | | |
