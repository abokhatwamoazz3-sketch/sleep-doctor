# What is stopping the PC from sleeping right now (powercfg /requests).
Register-SdCheck @{
    Id       = 'sleep-blockers'
    Name     = 'Stop apps from keeping the PC awake'
    Impact   = 'Medium'
    Why      = 'Apps and drivers can ask Windows not to sleep. A forgotten browser tab, a music app or an audio driver that keeps the speakers open can stop sleep for hours. An override tells Windows to ignore that one app or driver.'
    Tradeoff = 'The PC can then fall asleep while that app is playing or working if you are not touching it. Windows Update, file sharing and Remote Desktop are never offered.'
    Test     = {
        param($Facts)
        if (-not $Facts.RequestsRead) { return New-SdResult -Status NotApplicable -Summary 'Needs administrator rights to see what keeps the PC awake.' }
        $sleepCats = 'SYSTEM', 'AWAYMODE', 'EXECUTION', 'DISPLAY'
        $groups = [ordered]@{}
        foreach ($r in @($Facts.Requests)) {
            if ($sleepCats -notcontains $r.Category) { continue }
            $k = $r.Kind + '|' + $r.Name
            if (-not $groups.Contains($k)) { $groups[$k] = [pscustomobject]@{ Request = $r; Categories = @() } }
            if ($groups[$k].Categories -notcontains $r.Category) { $groups[$k].Categories += $r.Category }
        }
        if ($groups.Count -eq 0) { return New-SdResult -Status Ok -Summary 'Nothing is stopping the PC from sleeping right now.' }
        $details = @()
        $items = @()
        foreach ($g in $groups.Values) {
            $r = $g.Request
            $details += ('{0}: {1}' -f $r.Name, (Get-SdRequestExplanation -Request $r))
            if (Test-SdProtectedRequest -Request $r) { continue }
            $already = @($Facts.Overrides | Where-Object { $_.Kind -eq $r.Kind -and $_.Name -eq $r.Name }).Count -gt 0
            if ($already) { continue }
            $req = @()
            foreach ($c in $g.Categories) {
                $m = $c
                if ($c -eq 'EXECUTION') { $m = 'SYSTEM' }
                if ($req -notcontains $m) { $req += $m }
            }
            $isCall = ([string]$r.Reason) -match '(?i)webrtc'
            $suggested = ($r.Kind -eq 'PROCESS') -and -not $isCall
            $label = ('{0} ({1})' -f $r.Name, $r.Kind.ToLower())
            $items += New-SdItem -Key ($r.Kind + ':' + $r.Name) -Label $label -Detail ($req -join ' ') -Suggested $suggested -Data ([pscustomobject]@{ Kind = $r.Kind; Name = $r.Name; Requests = $req })
        }
        $status = 'Advice'
        if ($items.Count -gt 0) { $status = 'Optional' }
        return New-SdResult -Status $status -Summary ('{0} thing(s) are keeping the PC awake right now.' -f $groups.Count) -Details $details -Items $items
    }
    Apply    = {
        param($Facts, $Selected)
        $done = @()
        foreach ($i in $Selected) {
            Set-SdRequestOverride -Kind $i.Data.Kind -Name $i.Data.Name -Requests @($i.Data.Requests)
            $done += [pscustomobject]@{ Kind = $i.Data.Kind; Name = $i.Data.Name }
        }
        if ($done.Count -eq 0) { return $null }
        return [pscustomobject]@{ Overrides = $done }
    }
    Undo     = {
        param($U)
        foreach ($o in @($U.Overrides)) { Set-SdRequestOverride -Kind $o.Kind -Name $o.Name -Requests @() }
    }
}
