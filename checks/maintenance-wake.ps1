# "Allow scheduled maintenance to wake up my computer" (Control Panel >
# Security and Maintenance > Maintenance). On by default on many PCs.
Register-SdCheck @{
    Id       = 'maintenance-wake'
    Name     = 'Stop automatic maintenance from waking the PC at night'
    Impact   = 'Medium'
    Why      = 'Windows runs "automatic maintenance" (disk checks, update clean-up, defragmenting) every night, by default around 2 AM, and can wake the PC from sleep to do it.'
    Tradeoff = 'Maintenance then runs the next time the PC is on and idle, which can make it busy for a few minutes.'
    Test     = {
        param($Facts)
        $v = $Facts.MaintenanceWake
        if ($v.Exists -and [int]$v.Value -eq 0) { return New-SdResult -Status Ok -Summary 'Automatic maintenance is not allowed to wake the PC.' }
        # Maintenance wake-ups show up as the TaskScheduler maintenance tasks.
        $night = 0
        foreach ($g in @($Facts.WakeSummary)) { if ($g.Kind -eq 'Timer' -and $g.Name -match '(?i)maintenance|TaskScheduler') { $night += $g.Night } }
        if ($night -gt 0) {
            return New-SdResult -Status Recommended -Summary ('Automatic maintenance woke the PC {0} time(s) at night in the last {1} days.' -f $night, $Facts.Days)
        }
        return New-SdResult -Status Optional -Summary 'Automatic maintenance is allowed to wake the PC at night.'
    }
    Apply    = {
        param($Facts, $Selected)
        $before = $Facts.MaintenanceWake
        Set-SdRegDword -Path $script:SdMaintenanceKey -Name 'WakeUp' -Value 0
        return [pscustomobject]@{ Existed = [bool]$before.Exists; Value = $before.Value }
    }
    Undo     = {
        param($U)
        if ($U.Existed) { Set-SdRegDword -Path $script:SdMaintenanceKey -Name 'WakeUp' -Value ([int]$U.Value) }
        else { Remove-SdRegValue -Path $script:SdMaintenanceKey -Name 'WakeUp' }
    }
}
