# Read-only network diagnosis. Fixing network needs admin, so problems go to IT with this report attached.
@{
    Id = 'network.report'; TitleKey = 'pb.network.report'; SilentSafe = $true; Reversible = $false
    Diagnose = {
        param($ctx)
        $p = $ctx.Platform; $f = @(); $bad = 0
        $n = & $p.GetNetInfo
        if (-not $n.Gateway) { $f += 'No default gateway (cable/Wi-Fi disconnected?)'; $bad++ }
        else {
            $f += "IP $($n.IP) via $($n.Interface), gateway $($n.Gateway), DNS $($n.Dns)"
            if (& $p.Ping $n.Gateway) { $f += 'Gateway ping OK' } else { $f += 'Gateway ping no reply (informational: ICMP may be blocked)' }
        }
        foreach ($h in @($ctx.Config.InternalHosts)) {
            if (-not $h) { continue }
            if (-not (Test-SallahaHostName $h.Host)) { continue }
            $dnsOk = & $p.ResolveDns $h.Host
            $tcpOk = $false; if ($dnsOk) { $tcpOk = & $p.TcpTest $h.Host ([int]$h.Port) 2000 }
            if (-not $dnsOk) { $f += "$($h.Name) ($($h.Host)): DNS FAILED"; $bad++ }
            elseif (-not $tcpOk) { $f += "$($h.Name) ($($h.Host):$($h.Port)): NOT REACHABLE"; $bad++ }
            else { $f += "$($h.Name): OK" }
        }
        @{ NeedsFix = $false; EscalateOnly = ($bad -gt 0); Findings = $f; Data = @{ Problems = $bad }; MessageKey = 'diag.network' }
    }
    Fix = { param($ctx, $diag) @{ Ok = $false; Detail = 'read-only playbook' } }
    Verify = { param($ctx, $diag) $false }
}
