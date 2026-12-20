# Step 0 — Research notes

## Existing self-healing / DEX tools and how Sallaha differs
| Tool | Model | Needs | Sallaha difference |
|---|---|---|---|
| Nexthink (Infinity, Remote Actions, Flows) | DEX analytics + PowerShell remote actions; runs as the user when no privileges are needed, or as SYSTEM | Per-device license, cloud platform, installed collector (admin) | No license/platform/admin; Egyptian-Arabic chat-style self-help; SDP by email |
| ControlUp Edge DX, Lakeside SysTrack, Riverbed Aternity | Fleet telemetry + automated remediation | Licensed agent + console | Same as above; Sallaha has no fleet analytics (SDP is the dashboard) |
| Microsoft Intune Remediations | Detection/remediation scripts pushed by Intune | Intune + qualifying license, admin to configure | Works on PCs we cannot touch through Intune |
| Built-in Windows "Get Help" troubleshooters | Generic, English-first, many need admin | — | Company-specific (SAP, internal hosts, helpdesk mailbox), Arabic, logs + ticket |

## Fix-by-fix no-admin verification
| Fix | Verdict | Evidence |
|---|---|---|
| Teams cache (classic `%APPDATA%\Microsoft\Teams`, new `%LOCALAPPDATA%\Packages\MSTeams_8wekyb3d8bbwe\LocalCache\Microsoft\MSTeams`) | Keep | user-profile paths; Microsoft "Clear the Teams client cache" article |
| Outlook restart / `/safe` | Keep | own process; command-line switch |
| OneDrive `/reset` | Keep, **off by default** | per-user command `%localappdata%\Microsoft\OneDrive\onedrive.exe /reset` (Microsoft support "Reset OneDrive"); resync risk |
| User temp cleanup | Keep | own `%LOCALAPPDATA%\Temp` |
| Browser cache | Keep | own `%LOCALAPPDATA%` profile folders |
| Clear own print jobs | Keep | Microsoft docs: "You do not need administrator credentials to run Remove-PrintJob" (user's own jobs) |
| Restart Print Spooler | **Dropped** | service control needs admin |
| Set default printer | Keep | per-user setting (WScript.Network / HKCU) |
| Reconnect mapped drives | Keep | user's own `HKCU\Network` mappings via `net use` |
| Kill hung apps | Keep | own-session processes only |
| SAP GUI cache | Keep (exclude `Landscape`, `Security`) | SAP GUI admin guide: cache is `%LOCALAPPDATA%\SAP\SAP GUI\Cache`; remote landscape files cached in `Cache\Landscape` |
| Network diagnosis | Keep (read-only) | Get-NetIPConfiguration, DNS, TCP connect: no admin |
| DNS flush (`Clear-DnsClientCache`, `ipconfig /flushdns`), Winsock/IP reset | **Dropped** | need elevation |
| New Outlook automation | Not possible | New Outlook has no COM object model → mailto fallback |
