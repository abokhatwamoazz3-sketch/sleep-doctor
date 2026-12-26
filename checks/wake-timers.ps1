# Wake timers let scheduled tasks (mostly Windows Update and app updaters)
# turn the PC on in the middle of the night.
Register-SdCheck @{
    Id       = 'wake-timers'
    Name     = 'Stop scheduled tasks from waking the PC'
    Impact   = 'Medium'
    Why      = 'Wake timers let scheduled tasks switch the PC on from sleep, usually at night, to install updates or run maintenance. That is the most common reason a PC wakes up by itself.'
    Tradeoff = 'Updates and maintenance then run the next time you use the PC instead of at night. Windows still installs updates.'
    Test     = {
        param($Facts)
        $s = $Facts.Settings.WakeTimers
        if (-not $s) { return New-SdResult -Status NotApplicable -Summary 'Windows does not show a wake timer setting on this PC.' }
        $on = @()
        if ($s.Ac -ne 0) { $on += 'plugged in' }
        if ($Facts.Caps.HasBattery -and $s.Dc -ne 0) { $on += 'on battery' }
        if ($on.Count -eq 0) { return New-SdResult -Status Ok -Summary 'Wake timers are off.' }
        $night = Get-SdNightWakeCount -Facts $Facts -Kind 'Timer'
        if ($night -gt 0) {
            return New-SdResult -Status Recommended -Summary ('Wake timers are on ({0}) and woke the PC {1} time(s) at night in the last {2} days.' -f ($on -join ', '), $night, $Facts.Days)
        }
        return New-SdResult -Status Optional -Summary ('Wake timers are on ({0}). They have not woken the PC at night recently.' -f ($on -join ', '))
    }
    Apply    = {
        param($Facts, $Selected)
        $before = $Facts.Settings.WakeTimers
        $dc = $null
        if ($Facts.Caps.HasBattery) { $dc = 0 }
        Set-SdPowerSetting -Scheme $Facts.Scheme -Sub $script:SdSub.Sleep -Setting $script:SdSetting.WakeTimers -Ac 0 -Dc $dc
        $u = [ordered]@{ Scheme = $Facts.Scheme; Ac = $before.Ac; Dc = $null }
        if ($null -ne $dc) { $u.Dc = $before.Dc }
        return [pscustomobject]$u
    }
    Undo     = {
        param($U)
        $dc = $null
        if ($null -ne $U.Dc) { $dc = [int64]$U.Dc }
        Set-SdPowerSetting -Scheme $U.Scheme -Sub $script:SdSub.Sleep -Setting $script:SdSetting.WakeTimers -Ac ([int64]$U.Ac) -Dc $dc
    }
}
