# Read-only device check. Installing a driver needs admin, so Sallaha never downloads or installs one: the card offers
# Windows Update (Windows installs the drivers it has) and a ready ticket with the device name, class, hardware ID and code.
@{
    Id = 'devices.report'; TitleKey = 'pb.devices.report'; SilentSafe = $false; Reversible = $false
    Diagnose = {
        param($ctx)
        $devs = @(Select-SallahaProblemDevices -Devices @(& $ctx.Platform.GetProblemDevices))
        $f = @()
        foreach ($d in $devs) { $f += ('{0} ({1}): {2} [code {3}{4}]' -f $d.Name, $d.Class, $d.Reason, $d.Code, $(if ($d.HardwareId) { ', ' + $d.HardwareId } else { '' })) }
        if ($devs.Count -eq 0) { $f += 'No device problems found' }
        @{ NeedsFix = $false; EscalateOnly = ($devs.Count -gt 0); Findings = $f; Data = @{ Count = $devs.Count; Devices = $devs; Replug = (@($devs | Where-Object { @(10, 43) -contains [int]$_.Code }).Count -gt 0) }; MessageKey = 'diag.devices'; LogDetail = ('devices with a driver problem: ' + $devs.Count) }
    }
    Fix = { param($ctx, $diag) @{ Ok = $false; Detail = 'read-only playbook' } }
    Verify = { param($ctx, $diag) $false }
}
