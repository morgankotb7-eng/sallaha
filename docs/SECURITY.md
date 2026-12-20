# Sallaha — Security & Safety Notes

## 1. Threat model, honestly
- Sallaha runs **as the logged-on user, with the user's rights only**. It cannot do anything the user couldn't already do by hand: no elevation, no services, no HKLM writes.
- The program folder `%LOCALAPPDATA%\Programs\Sallaha` is **user-writable**, like every per-user app (Teams classic, VS Code user install, etc.). Malware running as the user could modify the scripts. The hard safety rules in code (path guard, allow-list) protect against *mistakes*, not against an attacker who already runs code as the user. The real control is **code signing + AllSigned/WDAC** (below).
- Config tampering by the user changes nothing important: the user can already delete their own caches. Hard rules are in code, not in config. The UNC kill-switch path is validated against the InternalHosts list. Prefer the HKLM policy value, so a tampered config cannot point the agent at an outside SMB host (NTLM-leak vector).

## 2. Code signing (recommended before wider rollout)
1. Get a code-signing certificate from the internal CA, issued to IT and stored in `Cert:\CurrentUser\My` of the person signing.
2. Run `tools\Sign-Sallaha.ps1` (no admin). It signs every `.ps1/.psm1` and prints the result.
3. Distribute the signer certificate to *Trusted Publishers* by GPO. Then `AllSigned` or WDAC can allow Sallaha and nothing else.
4. Re-sign after every edit. **Editing the config JSON does not need re-signing**, because JSON files are data, not code.

## 3. AV / EDR false-positive notes
Patterns that look suspicious to EDR, and what we do about them:
| Pattern | Why it's there | Mitigation |
|---|---|---|
| `powershell.exe -ExecutionPolicy Bypass -WindowStyle Hidden` from HKCU\Run | per-user autostart without admin | Sign scripts; EDR allow rule on signer or path+hash; we use `-File`, **never** `-EncodedCommand`. **Observed:** the EDR on the first test PC terminated the installer at this step; the Run key is now written last and `-NoAutostart` skips it |
| Killing Outlook/Teams processes | restart fixes | only own-session, allow-listed names, user consent |
| Moving many files out of AppData | cache reset | only into own quarantine, same volume |
| `New-Object -ComObject Outlook.Application` + Send | helpdesk stats email | Outlook's Object Model Guard may prompt if AV status is unknown; tickets use `.Display()` (user presses Send) |
| `net use` | reconnect mapped drives | user's own existing mappings, one try, no credentials |
No `Add-Type -TypeDefinition`/C# compile, no downloads, no `Invoke-Expression`, no web requests.

## 4. Safety rules enforced in code
- Only 12 coded playbook IDs are loadable; unknown playbook files are ignored.
- Path guard (`Test-SallahaSafePath`): must be strictly under a coded cache root, never under Documents/Desktop/Pictures/Downloads/Videos/Music/OneDrive or Sallaha's own data folder. It rejects `..`, 8.3 short names, UNC and `\\?\` paths, and any junction or symlink in the full chain. It rejects document types (`.ost .pst .docx .xlsx .pdf .msg` ...). A whole folder is refused if *anything* inside it is a link or a document.
- Caches are quarantined (moved), never deleted, and are restored automatically on failed verification. The only real delete is `%LOCALAPPDATA%\Temp` files older than 7 days. It also has an extended protected-type list, skips files in use (exclusive-open test), and is capped at 5,000 files / 2 GB per run.
- System processes (explorer, lsass, svchost, ...) can never be closed, even if added to config.
- Consent is required for anything that closes an app. v3 (WPF): the consent overlay opens the window first (a hidden window never swallows a request), disables everything behind it, starts with focus on "Not now", and Enter/Esc = "Not now"; "Fix it" is never the default and ignores clicks in its first 400 ms. The answer is written only for the request on screen; if the worker already timed out, the overlay closes and nothing is written. Closing the window while it is open = "Not now".
- Dry-run and kill switch (local and central, fail-open, 10-minute cache).
- UI markup holds no text: every string (translations, IT announcements) is set as a property after the XAML is parsed, so nothing can be injected as XAML. UI error logs from the ask box and the ticket form carry the exception type and position only, never its message (which could quote what the user typed).
- Input sanitization: user text is capped at 300 characters, and control characters and bidi-override characters are removed. It is never executed and never logged. Email subjects are stripped of CR/LF.
- Config lint rejects secret-looking keys and values (a lint, not a guarantee).
- Network: TCP connect/DNS to configured InternalHosts (max 20) and the gateway only. No HTTP, no telemetry.

- **Downloads exception (v2, `downloads.cleanup`):** Downloads stays a forbidden root for every other playbook. This one playbook lifts it for itself only (`-AllowForbidden`), and only for top-level files with the extensions `.exe .msi .msix .iso .crdownload .part .tmp`, older than `DownloadsMinAgeDays` (default 30, min 7). Never documents, never archives (`.zip` may be the only copy of a file), never sub-folders, never a Downloads folder that sits inside OneDrive. The consent dialog lists the exact files first; caps 500 files / 20 GB per run.
- **Mailbox (v2, `outlook.mailbox`):** classic Outlook only and only if it is already running (COM in a child runspace with a timeout, so a busy Outlook cannot freeze Sallaha). It empties Junk and Deleted Items after consent; Exchange keeps them as Recoverable Items for its retention period. No PST export: company mail stays in Exchange. A large mailbox gets a "Request archive" button (a ticket), not a local workaround.
- **Smart tickets (v2):** the e-mail opens in Outlook for the user to review (`TicketSendMode = display`, default). The subject is fixed text: `[SAL-T:<topic>] <topic title>` plus, at most, one value picked from a coded list. Free text, user names and field values never reach the subject, so SDP rules cannot be steered by what a user types. `[ ]`, CR/LF, zero-width and bidi marks are stripped. A loop guard caps requests per day (`TicketMaxPerDay`) and asks before a second request on the same topic within 10 minutes. `tickets.json` / `howto.json` are validated at start (ids, lengths, field types, no links in how-to text); an invalid file switches smart tickets off and the v1 ticket path is used.
- **IT announcements (v2) are untrusted input:** path from HKLM policy first (GPO, users cannot change it), config second, and it must be a UNC path on an `InternalHosts` host. Sallaha refuses the folder if Everyone / Authenticated Users / Domain Users can write to it, probes TCP 445 for 2 s and reads with a 5 s timeout (max 64 KB). Each notice needs an explicit-zone `until` no more than 72 h ahead; text is single-line, length-capped, and rejected if it contains a link, a UNC path, an e-mail address or password wording, so a compromised share cannot become a phishing channel. Max 3 notices; read only inside the background checks job.
- **Password expiry (v2):** one read-only LDAP query for the user's own `msDS-UserPasswordExpiryTimeComputed` (no admin), in a child runspace with an 8 s timeout, at most every 12 h. Sallaha never asks for, stores or changes a password; it only shows the days left and the official way to change it.

## 5. Privacy
Logs hold computer name, user name, playbook, state transitions and findings. They hold no document names, no mail content and no typed text. For smart tickets the log keeps only the topic id and the *names* of the filled fields, never the description or the field values. Ticket emails include the computer name, user name and a system snapshot (OS, model, RAM, last boot); the user sees this before sending.

## 6. Constrained Language Mode
If AppLocker/WDAC puts PowerShell in ConstrainedLanguage mode, Sallaha exits at start, writes a log line and does not run half-working. Signing + allow rule solves it.
