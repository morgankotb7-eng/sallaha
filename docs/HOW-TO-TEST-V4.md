# How to check every v4 feature yourself (about 20 minutes)

Start with `V4Check.cmd` (double-click, ~20 min): it runs the 148 automated tests, the live window checks in English and
Arabic, light and dark, one real reversible fix with Undo, Undo + Try again (`_results\ui-v4-undoretry.txt`), the share
features below, the uninstall/restore check and installs v4. Read the
`_results\*.txt` files (each check line says OK or FAIL) and look at `docs\screenshots\v4-*.jpg`. 

`tools\LiveUpdate.cmd` (~4 min, also part of V4Check) checks the share features live on this PC with a separate test copy in %TEMP% (dry run;
the installed Sallaha is closed for the run and started again): update 4.0.0 -> 4.0.1 from a share, IT rolling a ring back,
a broken version rolled back by itself and not tried again, a tampered package refused, kill switch per fix and for all,
a no-code playbook offered only once approved, its dry run, and an unsafe no-code file refused. Result: `_results\live-update.txt`.

Then, by hand:

| Feature | How to see it |
|---|---|
| Welcome + privacy screen | First start of the installed v4 shows it. Read it, press "I understand". About > Privacy notice shows it again. |
| Credit | Bottom of the left rail and the About page: "By Mohamed Kotb / Senior Service Desk Team Lead". |
| No company name | Header reads "SALLAHA · SELF-HEALING IT"; Ask IT preview and prepared e-mails carry no site/company line (SiteName is empty). |
| Health score | Home, inside the navy card: "Health NN / 100". Fill the disk or skip restarts and it drops. |
| "Did it work?" + Undo | Fix page > Teams (with Teams closed) > Fix it. The result card shows "Yes, it works", "No, still a problem" and "Undo". |
| Fix it later | Fix page > Outlook > on the consent card press "Fix it later…" and pick a time. It runs then without asking. |
| 24-hour follow-up | One day after a fix a notification asks "Is it still working?" (the live check shows the card). |
| IT already knows | Put an announcement for topic `network` in AnnouncementsPath, then Ask IT > Network > Send: the "IT already knows" box appears. |
| Copy diagnostics | About > Copy diagnostics, then paste (Ctrl+V) into Notepad. |
| Tamper-evident log | About > Check the activity log ("N entries, none changed or removed"). Edit a line in `%LOCALAPPDATA%\Sallaha\audit.log` and check again: it names the line. |
| Dark mode | Windows Settings > Personalization > Colors > App mode Dark, restart Sallaha (or set `"Theme": "dark"`). |
| High DPI | Windows display scale 125 % / 150 %: the window never asks for more than the screen and nothing is cut (the live check tests the smallest size). |
| New fixes | Fix page > Mail > "Outlook / Teams keeps asking for the password", and Apps > "Office add-in disappeared". Both ask first. |
| IT console | Add your Windows username to `itStaff` in roster.json (RosterPath). The "IT" item appears in the rail. |
| Weekly / monthly report | IT console > Weekly report (HTML) / Monthly report (PDF). Files go to Documents\Sallaha Reports. Or `tools\New-SallahaReport.ps1`. |
| Mass outage alert | Shows in the IT console and the reports when one problem comes from 5+ PCs within an hour (setting `OutageHosts`). |
| Playbook ideas + Approve | IT console lists request topics with 5+ requests and no fix; Approve copies the template to NoCodePlaybooksPath\approved. |
| Central roster | `docs/CENTRAL-FILES.md`. Ask IT > "Send this request to" lists the central teams. |
| Rings + kill switch | rollout.json `"killAll": true` stops all fixes on every PC within 10 minutes; `killFixes` stops one fix. |
| Busy PC | `tools\LiveSlow.cmd` (~15 min) runs the live UI check while CPU burners saturate the cores, once with motion and once without; results in `_results\slow-load-*.txt`. Only its own burners are stopped. |
| Undo + Try again | After a fix, Undo. If the app still holds a file, the card says so and offers Try again; close the app and press it. Live check: `tools\LiveUIv4UndoRetry.cmd`. |
| Update + rollback | `tools\Publish-SallahaUpdate.ps1`, then point a ring at the version in rollout.json. A version that had to be rolled back is remembered on that PC (`update-blocked.json`) and not installed again until IT publishes another one. |
| Offline queue | With the IT portal unreachable, Ask IT > Send keeps the request; Activity > Saved requests > Review and send. |
| Uninstall with restore | `Uninstall.cmd` prints the restore command (backup kept 7 days). |
| Pilot kit | `tools\New-PilotKit.ps1` (see `docs/PILOT-v4.md`). |
| Code signing | `docs/CODE-SIGNING.md`: `tools\Sign-Sallaha.ps1` then `tools\Test-SallahaSignature.ps1`. |
