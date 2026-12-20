# Code signing (prepared; the certificate comes from IT)

Sallaha is PowerShell. On PCs where the execution policy is `AllSigned`, or where AppLocker/WDAC only allows signed
scripts, every `.ps1` / `.psm1` must carry a valid Authenticode signature from a certificate the PC trusts.

## What IT provides
- A **code-signing certificate** (EKU "Code Signing", 1.3.6.1.5.5.7.3.3) issued by the internal CA, installed in the
  signer's `Cert:\CurrentUser\My` (exportable private key not needed).
- The issuing CA trusted on the PCs (domain PCs usually already trust the internal CA), and the signer certificate in
  **Trusted Publishers** (GPO: Computer Configuration > Policies > Windows Settings > Security Settings > Public Key Policies).

## Sign (on the signer's PC, from the kit folder)
```
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Sign-Sallaha.ps1 -Thumbprint <thumbprint> [-TimestampServer http://timestamp.digicert.com]
```
A timestamp keeps signatures valid after the certificate expires; leave it out on networks without internet.

## Check
```
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Test-SallahaSignature.ps1 -Thumbprint <thumbprint>
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Test-SallahaSignature.ps1 -Path "$env:LOCALAPPDATA\Programs\Sallaha"
```
Exit code 0 = every script is signed, valid and by that certificate. Any change to a file after signing makes its
signature invalid, so sign last, then build the pilot kit / publish the update.

## Test on one PC with the strict policy (no admin needed)
```
powershell -ExecutionPolicy AllSigned -File "%LOCALAPPDATA%\Programs\Sallaha\Sallaha.ps1" -SelfTest
```
If it prints the self-test, the PC accepts the signatures. The updater checks SHA-256 hashes of every file
(manifest.json) in addition to the signature, so a changed file on the share is refused even before Windows checks it.
