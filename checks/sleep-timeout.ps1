# "Never sleep" is a common leftover from a game, a download or a tweak guide.
Register-SdCheck @{
    Id       = 'sleep-timeout'
    Name     = 'Let the PC go to sleep when nobody is using it'
    Impact   = 'Big'
    Why      = 'With "Sleep after: Never", Windows keeps the PC fully on until you shut it down. On battery that empties the battery; plugged in it wastes power and keeps the fans going.'
    Tradeoff = 'Long downloads or renders that do not tell Windows they are busy can pause when the PC sleeps. Most apps that need to stay awake ask Windows, and Windows waits for them.'
    Test     = {
        param($Facts)
        $s = $Facts.Settings.SleepAfter
        if (-not $s) { return New-SdResult -Status NotApplicable -Summary 'Windows does not show a sleep timer on this PC.' }
        $items = @()
        if ($Facts.Caps.HasBattery -and $s.Dc -eq 0) {
            $items += New-SdItem -Key 'dc' -Label 'On battery: sleep after 15 minutes (now: never)' -Suggested $true -Data 900
        }
        if ($s.Ac -eq 0) {
            $items += New-SdItem -Key 'ac' -Label 'Plugged in: sleep after 30 minutes (now: never)' -Suggested (-not $Facts.Caps.HasBattery -or $s.Dc -eq 0) -Data 1800
        }
        if ($items.Count -eq 0) {
            $parts = @('plugged in: ' + (Format-SdDuration $s.Ac))
            if ($Facts.Caps.HasBattery) { $parts += ('on battery: ' + (Format-SdDuration $s.Dc)) }
            return New-SdResult -Status Ok -Summary ('The PC sleeps when idle (' + ($parts -join ', ') + ').')
        }
        $status = 'Optional'
        if (@($items | Where-Object { $_.Key -eq 'dc' }).Count -gt 0) { $status = 'Recommended' }
        return New-SdResult -Status $status -Summary 'The PC is set to never go to sleep by itself.' -Items $items
    }
    Apply    = {
        param($Facts, $Selected)
        $before = $Facts.Settings.SleepAfter
        $ac = $null; $dc = $null
        foreach ($i in $Selected) { if ($i.Key -eq 'ac') { $ac = [int64]$i.Data } elseif ($i.Key -eq 'dc') { $dc = [int64]$i.Data } }
        if ($null -eq $ac -and $null -eq $dc) { return $null }
        Set-SdPowerSetting -Scheme $Facts.Scheme -Sub $script:SdSub.Sleep -Setting $script:SdSetting.SleepAfter -Ac $ac -Dc $dc
        $u = [ordered]@{ Scheme = $Facts.Scheme; Ac = $null; Dc = $null }
        if ($null -ne $ac) { $u.Ac = $before.Ac }
        if ($null -ne $dc) { $u.Dc = $before.Dc }
        return [pscustomobject]$u
    }
    Undo     = {
        param($U)
        $ac = $null; $dc = $null
        if ($null -ne $U.Ac) { $ac = [int64]$U.Ac }
        if ($null -ne $U.Dc) { $dc = [int64]$U.Dc }
        Set-SdPowerSetting -Scheme $U.Scheme -Sub $script:SdSub.Sleep -Setting $script:SdSetting.SleepAfter -Ac $ac -Dc $dc
    }
}
