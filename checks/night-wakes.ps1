# Not a fix: the wake-up history that the other checks use.
Register-SdCheck @{
    Id     = 'night-wakes'
    Name   = 'What woke the PC at night'
    Impact = 'Small'
    Kind   = 'Advice'
    Why    = 'Windows records every wake-up and what caused it. This shows the ones between midnight and 6 AM, when nobody is usually at the PC.'
    Test   = {
        param($Facts)
        if (@($Facts.WakeEvents).Count -eq 0) {
            return New-SdResult -Status Ok -Summary ('No wake-ups were found in the last {0} days (or Windows did not record any).' -f $Facts.Days)
        }
        $night = @($Facts.WakeSummary | Where-Object { $_.Night -gt 0 -and $_.Kind -ne 'User' })
        if ($night.Count -eq 0) { return New-SdResult -Status Ok -Summary ('No wake-ups at night in the last {0} days.' -f $Facts.Days) }
        $total = 0
        $details = @()
        foreach ($g in $night) {
            $total += $g.Night
            $what = 'device'
            if ($g.Kind -eq 'Timer') { $what = 'scheduled task' } elseif ($g.Kind -eq 'Unknown') { $what = 'unknown cause' }
            $details += ('{0} x  {1} ({2})' -f $g.Night, $g.Name, $what)
        }
        $unknown = @($night | Where-Object { $_.Kind -eq 'Unknown' }).Count
        if ($unknown -gt 0) { $details += 'Unknown wake-ups are often a network adapter or a BIOS/UEFI wake setting (Wake on LAN, RTC alarm).' }
        return New-SdResult -Status Advice -Summary ('The PC woke up {0} time(s) at night in the last {1} days.' -f $total, $Facts.Days) -Details ($details | Select-Object -First 8)
    }
}
