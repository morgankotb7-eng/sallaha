# Test report — v1: 3/5 Dec 2026, v2 + v3 (WPF UI): 6 Dec 2026, v4: 12/13 Dec 2026

> History of every test round. Since 3.1 only the WPF window ships: the v1/v2 test launchers named in §1–§4
> (`V2Go.cmd`, `UIv2.cmd`, `Live-V2.ps1`, `LiveTypedUI.cmd`, `Live-Demo.ps1`) and the engine-switch check of §6.2 were removed
> with the old window. Their results stay here as the record of what was tested; the playbook results still apply.
> Since 4.1 the v3 launchers (`UIv3.cmd`, `RealFixV3.cmd`, `CheckInstallV3.cmd`, `tools/Live-UIv3.ps1`), the v3 plan, raw
> results and screenshots were removed too: the v4 checks replace them (`V41Check.cmd`, `tools/LiveUIv4En.cmd`, `tools/LiveUIv4Ar.cmd`,
> `tools/LiveUIv4Real.cmd`, `tools/Check-InstallV4.ps1`). §6 stays as the record.

## 1. Automated suite (`tests/Run-Tests.ps1`, no external modules)
| Where | Result |
|---|---|
| PowerShell 7.4 on Linux (build sandbox) | **88 / 88 passed** |
| **Windows PowerShell 5.1 on a real Windows 11 Enterprise laptop** (company domain PC, FullLanguage, standard user) | **88 / 88 passed** (final run 5 Dec, after all live fixes) |
| **v2 — Windows PowerShell 5.1.26100 on the same laptop** (6 Dec, `V2Go.cmd`) | **106 / 106 passed** (105 from the v2 kit + 1 new regression test from the live run, see §4.3) |

Coverage: intent matcher (normalizer, junk/long input, bidi stripping, fuzzy), config validation (14 cases incl. secrets, hosts, UNC paths), path guard (traversal, sibling prefix, 8.3, UNC, Documents, protected types, **a real NTFS junction to Documents**), quarantine + restore, all 10 state-machine endings, every playbook against mocked Windows (incl. New Outlook), checks, email composer (CR/LF injection), rate limits, stats channel, corrupted state file, central kill switch.

Static checks: PowerShell parser on all 22 scripts (0 errors); PSScriptAnalyzer with PS 5.1 syntax/command compatibility rules (only a known false positive for `Get-ChildItem -CodeSigningCert`); `tools/ps_lint.py`.

## 2. Intent accuracy
| Set | First contact | After tuning |
|---|---|---|
| 60 realistic Egyptian Arabic / English / Franco sentences | 58/60 (96.7%) | 60/60 |
| 20 blind sentences written after the vocabulary was frozen | 17/20 (85%) | 20/20 |
Quote **85–97%** as the realistic first-contact range; collect real phrases in the pilot.

## 3. Live run on the real laptop (Sallaha installed per-user, no admin)
| Scenario | Result |
|---|---|
| Self-test (read-only) | All checks ran: disk 216 GB free, OneDrive running, uptime, network, default printer offline (real finding), 10 playbook diagnoses |
| Tray app start, RTL Egyptian-Arabic window, 10 tiles | OK |
| Teams tile → consent → **No** | `Declined`, nothing changed |
| Teams tile → consent → **Yes** in dry-run | `DryRunDone`, steps logged, nothing changed |
| Disk tile → **real temp cleanup** | `Fixed`: 320 old temp files (337 MB) deleted, 0 documents touched |
| Teams tile → **real Teams cache reset** | `Fixed`: 25 cache items quarantined, Teams restarted and verified |
| Network tile → Healthy → **Send to IT** | Report file written (model, OS, domain, RAM, state history); New Outlook opened a draft via mailto (nothing sent) |
| Proactive checks timer | Ran every cycle; printer offline + disk numbers logged |
| `-Stop` / `StopSallaha.cmd` | Running copy exits cleanly (`stop-requested` logged) |
| AUTO-FIXED email | Correctly **skipped** (New Outlook has no COM) → led to the StatsSharePath channel |

| SAP tile → **real SAP GUI cache clear** (after W14 fix) | `Fixed` |
| Outlook tile → **real New Outlook restart** | `Fixed` (olk stopped and started again) |
| Browser tile → consent → **No** | `Declined` |
| OneDrive tile (off in config) | `NotEnabled` message + send-to-IT button |
| Printer tile (Xerox offline) | `NeedsIT` (escalate only, nothing changed) |
| Drives / slow-PC tiles | `Healthy` |
| Tile click while a check is running | queued and run afterwards |
| `InstallNoAutostart.cmd` (fresh + upgrade) | all 6 steps OK, app running, no Run key |
| `Uninstall.cmd` | "Sallaha removed."; program and data folders gone |

| **Typed free text in the real window** (`tools\LiveTypedUI.cmd`, 20 blind sentences, dry-run, consent auto "No") | **20/20** routed to the right playbook / "not understood" + ticket button |
| **Stuck print job** (`tools\LiveExtras.cmd`: own job held on *Microsoft Print to PDF*, paused as the user) | `Fixed`; job cancelled **without admin** (after fix W18) |
| **Disconnected mapped drive** (persistent `HKCU\Network` mapping, not connected) | `Fixed`, drive connected; unreachable share → not reported as fixed, 1 s, no prompt |
| **StatsSharePath** | unreachable share → `error:` logged, no crash; reachable folder → one valid JSON line |
| **Classic Outlook COM** (self-addressed only) | `[AUTO-FIXED]` mail sent with `Send()` in 7 s and **received in the Inbox**; ticket draft displayed with the report attached, then discarded (not sent) |

| **New English UI** (5 Dec): health strip, drawn tiles, result card, consent dialog | rendered on the real laptop at 1389x868 with the taskbar; Printer -> "Needs the IT team" + Send to IT; Teams -> consent -> Not now -> "Nothing changed"; 20/20 typed sentences again (English and Arabic input), 0 UI errors in the log |

19 real-device issues found and fixed (see `designs/design_draft.md` §15).

## 4. v2 on the real laptop (6 Dec 2026)
Same PC: Windows 11 Enterprise, Windows PowerShell 5.1.26100 (STA, FullLanguage), standard user, classic Outlook running.
Installed per-user with `V2Go.cmd` (`install.ps1 -NoAutostart`: the installed config, `HelpdeskMailbox` = the tester's own mailbox,
was kept; no Run key written). Kit config for release: `servicedesk@company.example`.

### 4.1 Automated suite and accuracy (Windows PS 5.1)
| Suite | Result |
|---|---|
| `tests/Run-Tests.ps1` | **106 / 106 passed**, 0 failed (final run 12:17, after the fixes below) |
| Intent matcher | main 60/60, blind 20/20 |
| Smart-ticket routing (topic choice) | main 42/42, blind 20/20 (blind set first contact was 13/20 = 65%, quoted as the honest first-contact figure) |

### 4.2 Live checks (`tools/Live-V2.ps1`, read-only on real data)
| Check | Result on the laptop |
|---|---|
| Windows password expiry (LDAP, no admin) | 44.9 days, expires 20 Jan 2027, `mustChange=False`, 0.5–1.0 s |
| Password check through the checks module | no warning (outside the 7-day window), detail 44 days |
| Downloads cleanup on the **real** Downloads, **dry run** | `DryRunDone`: 17 old installers = 2,407 MB found, **nothing deleted** |
| Downloads cleanup, **real delete on a throw-away test folder** | `Fixed`; kept `keep.docx`, `keep.zip`, the new `new.exe` and `sub\deep.exe` (only old top-level installers removed) |
| Mailbox health (classic Outlook COM, stats only) | mailbox 42 GB, Junk 9 items, Deleted Items 12 items, Online Archive **not enabled**; playbook answered "No" -> `Declined`, **nothing emptied** |
| IT announcements parser (local sample) | valid notice kept; notice with a link dropped |
| Smart-ticket e-mail (built, not sent) | To `tester@company.example`, subject `[SAL-T:password] Password change / reset - SAP ERP` |

### 4.3 UI on screen (`UIv2.cmd` -> `tools/Live-UIv2.ps1`, window in dry run, every dialog closed by hand)
| Scenario | Result |
|---|---|
| Arabic sentence about a **SAP ERP** password ("نسيت باسورد الساب ... كود الموظف 45821") | ticket dialog opened on *Password change / reset*, **System = SAP ERP**, **Employee code = 45821**, Arabic description right-to-left, preview subject `... - SAP ERP`; Cancel, nothing sent |
| Arabic sentence about a **SAP HCM / SuccessFactors** password ("نسيت باسورد السكسس ... الاجازات") | **System = SAP HCM**, no code (none in the text), right-to-left description, subject `... - SAP HCM`; Cancel |
| Downloads cleanup consent | title, count and size, scrollable file list with **nothing pre-selected**, new footer "These files are deleted permanently. Only files that are re-created or can be downloaded again are chosen."; answered **Not now** -> `Declined` |
| How-to answer -> **Got it** pressed over the tiles/result card | dialog closed; nothing behind it started (watched 3 s: no playbook, no ticket) |
| Header chips | "FIXED FOR YOU (30 DAYS)" fits, value "9 fixes, ~135 min"; "WINDOWS PASSWORD" shows "Expires in 44 days" after the first check |
| Typed Arabic in the main ask box | now right-to-left (fix below) |

Screenshots: `docs/screenshots/v2-test-*.jpg` (this run) and `v2-ui-*.jpg` (final brand look, design_draft §17.6).

**UI v2.0 re-check after the brand redesign (same day, 12:41):** `V2Go.cmd` again **106/106**; main window, ticket dialog (every topic: the description now follows the fields), Downloads consent (answered Not now) and how-to (box sized to its steps, Got it clean) checked on screen; the ask box has focus on open.

**Found and fixed during this run (now regression-tested):**
| # | Found on the real PC | Fix |
|---|---|---|
| V1 | Password chip still said "8 days" after the password had been changed (LDAP said 44.9): the expiry was cached for 12 h | re-read LDAP on the first check after Sallaha starts, and after 1 h when the cached value is within twice the warning window; new regression test; confirmed live: chip went from "8 days" to "44 days" on the first check |
| V2 | Arabic text in the English main window's ask box ran left-to-right and its start was cut off | the ask box switches to right-to-left when the first letter is Arabic (and back for English) |
| V3 | The live test's throw-away Downloads clean-up was counted in "Fixed for you" (the counter went 8 -> 9) | `Live-V2.ps1` writes that test run to a temporary log folder |
| V4 | How-to text said "top bar (PASSWORD)" but the chip is labelled "WINDOWS PASSWORD" | text aligned (EN + AR) |

Not done on purpose (safety rules): no e-mail sent to anyone but the tester's own mailbox (none sent in this run at all); no Outlook security prompt answered; the real Junk / Deleted Items were not emptied; nothing deleted from the real Downloads; the autostart Run key stays off; SDP read only (GET), no API key on the PC.

## 5. Still open / not verified on Windows
- **Autostart at sign-in is blocked by the EDR** on this laptop (the installer was terminated while writing the HKCU Run key). This is the security product doing its job and was **not** bypassed. Action: sign the scripts and ask Security to allowlist the signer/path, then use `Install.cmd`. Until then use `InstallNoAutostart.cmd` (Start Menu shortcut). The blocked attempt may have raised an EDR alert on the test PC.
- StatsSharePath on a real file server (tested against an unreachable share and a local folder only).
- A stuck job on a real physical printer (the live test used a held job on *Microsoft Print to PDF*; same Windows API path).
- A mapped drive to a real departmental file server (the live test used the PC's own read-only `print$` share).
- v2: the SDP business rules for the `[SAL-T:<topic>]` subjects are documented (`SDP-SETUP.md`) but not created in SDP yet; until then smart-ticket e-mails arrive uncategorised, as today.
- v2: announcements from a real IT file share (tested with a local sample file only).
- v2: `TicketSendMode = send` (Sallaha presses Send) is not piloted; the default `display` (user presses Send in Outlook) is what was tested.
- v2: "Empty Junk and Deleted Items" on a real mailbox (only the stats and the "No" path were run, by rule); covered by the mocked test.

## 6. v3 — WPF window, Windows Settings layout (6 Dec 2026, real laptop, dry run)
Plan and raw results: removed in 4.1 (see the note at the top); the numbers below are the record.

### 6.1 Automated suite (Windows PowerShell 5.1.26100, STA)
`116 passed, 0 failed, 0 skipped` (106 from v2 + 10 for v3). Intent 60/60 + blind 20/20, smart-ticket routing 42/42 + 20/20
(logic unchanged). On PowerShell 7 / Linux the WPF parse test is skipped and counted (115 + 1 skipped).
v3 tests: static ASCII XAML (no code-behind class, no event attributes, no text in markup), every required element name
present once, navigation map, every string key used by the UI in EN and AR, Fix rows map to real playbooks, consent
overlay safety rules, `UiEngine` default/validation/selection, private logging in the ask-box and ticket handlers,
Activity parsing of the local log, and `XamlReader.Parse` of the real window on Windows.

### 6.2 Engine switch (3.0 only; removed in 3.1 with the v2 window)
| Run | Expected | Result |
|---|---|---|
| Left-over `ui-wpf.starting` marker (last WPF start never finished) | v2 WinForms window, `ui-fallback` logged with reason `crash-marker`, marker removed | OK |
| No marker | WPF window, marker removed by the running UI, no `ui-error` | OK |

### 6.3 UI on screen (`UIv3.cmd` -> `tools/Live-UIv3.ps1`, English and Arabic, -DryRun, nothing sent or deleted)
| Step | English | Arabic (RTL) |
|---|---|---|
| Home with real data: password 44 days, 219 GB free, last restart; check found the printer problem -> "1 thing needs attention" with a [Fix] row | OK | OK |
| Unknown sentence -> inline "I'm not sure what you mean" + Send to IT | OK | OK |
| Downloads cleanup on the real Downloads folder -> consent overlay: 11 files listed (17 installers, 2,407 MB), Enter/Esc = Not now, Fix it not default, page behind disabled, focus on Not now | OK | OK |
| Not now -> `downloads.cleanup:Declined`, "Nothing changed", page enabled again | OK | OK |
| SAP ERP Arabic sentence -> Ask IT page, topic password, system SAP ERP, employee code 45821, description right-to-left | OK | OK |
| SAP HCM Arabic sentence -> system SAP HCM | OK | OK |
| Help answer -> Got it -> back to the answers, nothing behind it started (3 s watched) | OK | OK |
| Activity: 30-day numbers + runs from the local log | OK | OK |
Screenshots of the v3 window were removed in 4.1 (the window changed since).

### 6.4 Findings from the live runs (fixed)
- The driver's timer needs the WPF assemblies loaded first (it hung on the first run; the app itself was fine).
- Screenshots of the Arabic window came out mirrored when rendering the inner grid: the window itself is rendered now.
- Ticket preview in Arabic: LRM marks keep `[SAL-T:...]` in order (WPF ignores LRE/PDF); same for "MB"/"GB" sizes in the
  Arabic consent and mailbox texts.
- Help answer text still pointed at the v2 "top bar"; it now says Home page (EN + AR).
- The grey default combo box (Ask IT fields) was replaced by a flat one in the same style as the rest of the window.

### 6.5 Start-up time (second round, all measured on the laptop)
| Change | Effect |
|---|---|
| Platform/Checks modules no longer loaded by the window process (only the worker uses them) | less work before the tray appears |
| Worker runspace opens asynchronously (`OpenAsync`); the pump starts the job once open | the window never freezes ~1 s when a check or fix starts |
| Vocabulary, ticket topics and answers load after the window paints (or on first use) | config read 840 ms -> 60 ms before showing |
| Tray icon: no font enumeration | -100 to -200 ms |
| Fix / Ask IT pages built on first visit; Activity log read cached per file and filled after paint | smaller first paint |
| `Sallaha.ps1 -Show` with Sallaha already running signals the window before loading any module; pump every 250 ms | Start Menu -> window: 3.0 s -> 2.3 s |
Result: cold start (process start -> window visible) 6.1 s -> **4.6 s**; Start Menu with Sallaha running -> window **2.3 s**,
of which about 1.8 s is Windows starting `powershell.exe` for the shortcut. Phase timings are logged in `ui-shown.marks`.
The plan's 1.5 s is not reachable from a PowerShell shortcut; a tray click shows the window in about 0.3 s.

### 6.6 Smallest window and DPI
At the minimum size (960 x 640, which stands in for a small screen or a larger scaling) nothing sticks out sideways on
Home, Ask IT and Activity, English and Arabic (`clipped=[]`, screenshots `v3-min-*`). The laptop runs at 150%; 100% and
125% need a Windows display-setting change and a sign-out, so they were not switched on this PC. WPF lays out in
device-independent units, so the minimum-size check covers the layout side; the remaining risk is only sharpness.

### 6.7 One real fix through the overlay (`RealFixV3.cmd`, not a dry run)
SAP GUI cache, chosen because it is reversible (items moved to quarantine) and touches nothing open: the driver checked
that SAP Logon was not running, then answered "Fix it" after the 400 ms guard -> `sap.cache:Fixed`, result card "Fixed".
It ran from a throw-away copy whose config sends no e-mail (`autofixed-mail: skipped:config`).
Screenshots `v3-realfix-consent-en.jpg`, `v3-realfix-result-en.jpg`.

### 6.8 Installed on the laptop (`InstallNoAutostart.cmd`, then `CheckInstallV3.cmd`)
v3.0.0 installed per-user, his config kept (not dry run), `start` logged with `ui=wpf`, no `ui-error` or `ui-fallback`
since the start; the window opens from the Start Menu signal. Autostart stays off (EDR), as before.

### 6.9 Design "Command Center" (3.1.0), same checks again
The owner picked option C of three design options. After the change: automated suite 116/116 on the laptop (WPF parse
included), engine switch OK, `UIv3.cmd` English and Arabic: every step OK (consent overlay, SAP ERP / SAP HCM tickets,
Help "Got it", smallest window `clipped=[]` on Home, Ask IT and Activity). Two things found on the first run and fixed
before the second: the password card showed "-" on a PC with no password data (now "Not available on this PC", no badge),
and the quick-fix row ended 10 px short of the cards above it. All `v3-*` screenshots were taken again.



## 7. v4 (4.0.0) — 12/13 Dec 2026, real laptop, Windows PowerShell 5.1.26100 (`V4Check.cmd`, final run 01:37–01:54, 13 Dec)
Every number below is copied from `_results\*.txt` of that run. Nothing was e-mailed or submitted; the real-fix steps only
touch the Teams cache (when Teams is closed) or a test folder in %TEMP%, and both are put back.

| Check | Result |
|---|---|
| Automated suite (`tests\Run-Tests.ps1`) | 148 passed, 0 failed, 0 skipped |
| Intent accuracy | main 66/66, blind 20/20 |
| Smart ticket routing | main 42/42, blind 20/20 |
| Live window, English / Arabic / English dark / Arabic dark | 18 OK, 0 FAIL each (credit, no company name, health score, IT console via central roster, privacy saved, diagnostics with PC name, audit chain, Fix it later with 2 slots, follow-up recorded with PC + user, weekly HTML and monthly PDF reports, nothing clipped at 960x640) |
| Real fix + Undo (`-RealFix`, Teams cache) | teams.cache Fixed, "Did it work?" and Undo offered, Undo put everything back; 13 OK, 0 FAIL (welcome/privacy steps not shown: the owner had already accepted them on this PC) |
| Undo + Try again (`-UndoRetry`) | real no-code fix moved a test folder; with one file held open the first Undo failed and offered Try again; after release Try again put all 5 files back; 20 OK, 0 FAIL |
| Share features (`tools\Live-Update.ps1`) | update 4.0.0 -> 4.0.1 from a share and ready; IT ring back to 4.0.0; broken 4.0.2 rolled back by itself and not tried again; tampered 4.0.3 refused; kill switch per fix and killAll; no-code offered only once approved, dry run changed nothing, unsafe file refused; audit chain intact; 33 OK, 0 FAIL |
| Uninstall / restore | removed program, shortcut and data with a backup; restore brought back 4.0.0, shortcut and data |
| Install in place + check | 4.0.0, ConfigVersion 3, 12 teams kept, SiteName empty, ready.json from the fresh start, one program folder, ui-error 0, worker-error 0 |

### 7.1 Found and fixed during the v4 runs
- Undo of a folder could fail for good: `Move-Item` leaves a folder half moved when a file inside is still open, and the next
  attempt then tripped over its own parked copy. Undo now moves folders back in one rename and parks a recreated folder under a
  fresh name; the card explains why and offers Try again (two Windows tests reproduce it).
- After an automatic rollback the previous version reinstalled the failed one at every check. The failed version is now remembered
  on that PC until IT publishes another one.
- A month with no records made the monthly report fail; reg.exe warnings were treated as errors; the worker could start a job
  before its runspace was free; consent buttons greyed out while busy; the rail overlapped at small heights; Diagnose was dark on
  dark in dark mode; the install check could read an old ready.json. All fixed and covered by the runs above.
- The live UI check now builds its test folder under the long temp path: Sallaha's guard refuses 8.3 short names such as
  `MOHAME~1.KOT`, which is what `%TEMP%` is on this laptop (the product itself uses `%LOCALAPPDATA%\Temp`, the long form).

### 7.2 Not verified here
- Other PCs (pilot), a signed build, a real mail-to-ticket for a real team, real IT shares: they need the owner (see `docs\PILOT-v4.md`, `docs\CODE-SIGNING.md`, `docs\CENTRAL-FILES.md`).
- DPI: only this laptop's scaling and the smallest window size were checked.
- The IT console numbers are real but come from one test PC.

## Design update on 4.0.0 (Graphite and amber palette + quiet motion), 14 Dec 2026
All numbers below are from the real run on the laptop (Windows PowerShell 5.1.26100, FullLanguage, standard user), `V4Check.cmd`.

| Check | Result |
|---|---|
| Automated suite (`RunAllTests.cmd`) | **151 passed, 0 failed, 0 skipped** (first run 148 + 2 failures that were real bugs: a dark-mode colour that was mapped twice, and the test not importing the colour module; both fixed and re-run) |
| New tests | old navy/blue/gold gone from the XAML; mapping idempotent in both themes; status colours kept; WCAG contrast of 20 text/background pairs (4.5:1 text, 3:1 amber on graphite) |
| Live UI, 4 runs (EN/AR x light/dark) | 21 checks OK each, 0 FAIL, nothing clipped at 960x640, no company name in the caption |
| Motion step (live, motion on) | page fade ends at opacity 1 and Visible; Health number ends on its real value ("100 / 100") after the count-up |
| Real fix + Undo, Undo + Try again | 16 OK and 23 OK, 0 FAIL |
| Share features (update, rollback, rings, kill switch) | 33 OK, 0 FAIL |
| Install in place of the old version | 32 of 32 files identical to the kit, no ui-error or worker-error since start |

### Logo and builder name (same day)
- New mark: a hexagon (a nut = fix) with a pulse line (health), graphite on a cream tile, used in the rail, the Welcome card, the tray icon and the Start Menu icon. Drawn with shapes, so no font is needed. It keeps the same colours in dark mode.
- The builder's name is shown in a signature card on Home, in a larger card on About and on the Welcome footer; it is not repeated in the navigation rail. The live check verifies the Home card and a test guards the rail. Re-run after this change: 151 tests passed; live UI 21 OK x4, real fix and undo/retry 0 FAIL, share features 33 OK, install 32/32 style check with no ui/worker errors.

### Slow / busy PC test (this laptop, 12 logical processors, `tools\LiveSlow.cmd`)
CPU burners are started on every core and the normal live UI check (EN, light) is run on top; only the burners are stopped afterwards.

| Load | Motion | Result | Time |
|---|---|---|---|
| none | on | 21 OK, 0 FAIL | 77 s |
| 12 burners (1 per core) | on | **21 OK, 0 FAIL**; Health number settled on 100 / 100; page fade ended at opacity 1; nothing clipped | 361 s |
| 24 burners (2 per core) | on | 6 OK, 0 FAIL, but the background health scan did not finish in 150 s and the run hit its 8-minute limit | 481 s |
| 24 burners (2 per core) | off | 11 OK, 0 FAIL, same timeout | 480 s |

Reading: the animation finishes correctly under load and is not what makes the app slow; with motion off the extreme load is just as slow. Under full saturation the background scan is starved (normally about 9 s). This is a CPU-starvation result of one PC, not a statement about other PCs.

Not measured: contrast of the colours was computed, not checked on a second monitor; a low-spec PC (as opposed to a busy one) was not available.


## 8. Requests, Ask IT topics, icon hover - 14 Dec 2026, real laptop (`V4Check.cmd`, 12:50-13:05, measured)
- Automated suite: 157 passed, 0 failed, 0 skipped. Intent: main 66/66, blind 20/20. Ticket routing: main 67/67, blind 44/44.
- Live UI (EN light, AR light, EN dark, AR dark): 24 OK, 0 FAIL each. Real fix: 19 OK, 0 FAIL. Undo + Try again: 26 OK, 0 FAIL.
- Install in place of the old copy: installed files identical to the kit 32 of 32; version 4.0.0; ui-error=0, worker-error=0.
- Not tested: Zoho OAuth and live status from a real Sallaha request (needs the owner to run `tools\Setup-SdpOAuth.ps1`); the amber hover was run by the live UI check (no errors) but not judged by eye. No Service Desk request was created or changed.
- Topic names mapped to the real Service Desk categories, subcategories and items (export of 14 Dec 2026; all 24 topics compared by script). `RunAllTests.cmd` rerun on the laptop at 13:11: 157 passed, 0 failed, 0 skipped; intent 66/66 and 20/20; routing 67/67 and 44/44.

Live Cloud check, 14 Dec 2026 (laptop, `tools\LiveStatusCloud.cmd`): with the portal path in -SdpUrl the export found the TEST request #57869 ([SAL-R:KQTT2346]) and wrote status `inprogress` (Open with a technician); after closing it in the Service Desk the next export wrote `closed`. Before the fix (no portal in the address) it returned 0 rows with HTTP 200. Installed app re-installed from this copy: 32 of 32 files identical, version 4.0.0, ui-error=0, worker-error=0. Not yet tested: a request sent from a Sallaha PC by mail.
