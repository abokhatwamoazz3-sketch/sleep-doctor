# Mice, network adapters and USB hubs that are allowed to wake the PC.
# A mouse nudged by a cat or a desk bump, or a network packet, is enough.
Register-SdCheck @{
    Id       = 'wake-devices'
    Name     = 'Stop mice and network adapters from waking the PC'
    Impact   = 'Medium'
    Why      = 'Windows lets some devices wake the PC from sleep. A mouse that moves when the desk is bumped, or a network adapter receiving traffic, is a common reason for a PC that will not stay asleep.'
    Tradeoff = 'You will wake the PC with the keyboard or the power button instead. Keyboards are left alone so you still have an easy way to wake it.'
    Test     = {
        param($Facts)
        $devices = @($Facts.ArmedDevices)
        if ($devices.Count -eq 0) { return New-SdResult -Status Ok -Summary 'No device is allowed to wake the PC except the power button.' }
        $items = @()
        $anyNight = $false
        foreach ($d in $devices) {
            $night = 0
            foreach ($g in @($Facts.WakeSummary)) { if ($g.Kind -eq 'Device' -and $g.Name -eq $d) { $night += $g.Night } }
            $isKeyboard = $d -match '(?i)keyboard|keypad'
            $isLikely = $d -match '(?i)mouse|hid-compliant|pointing|ethernet|wi-?fi|wireless|network|gbe|lan|802\.11|usb root hub|usb composite|xhci|bluetooth'
            $suggested = ($night -gt 0 -and -not $isKeyboard) -or ($isLikely -and -not $isKeyboard)
            $detail = ''
            if ($night -gt 0) { $detail = ('woke the PC {0} time(s) at night' -f $night); $anyNight = $true }
            elseif ($isKeyboard) { $detail = 'keyboard: left on so you can wake the PC' }
            $items += New-SdItem -Key $d -Label $d -Detail $detail -Suggested $suggested -Data $d
        }
        $count = @($items | Where-Object { $_.Suggested }).Count
        if ($count -eq 0) { return New-SdResult -Status Ok -Summary ('Only {0} can wake the PC.' -f ($devices -join ', ')) -Items $items }
        $status = 'Optional'
        if ($anyNight) { $status = 'Recommended' }
        return New-SdResult -Status $status -Summary ('{0} device(s) can wake the PC from sleep.' -f $devices.Count) -Items $items
    }
    Apply    = {
        param($Facts, $Selected)
        $done = @()
        $firstError = $null
        foreach ($i in $Selected) {
            try { Set-SdDeviceWake -Name ([string]$i.Data) -Enabled $false; $done += [string]$i.Data }
            catch { if (-not $firstError) { $firstError = $_.Exception.Message }; Write-Warning ("Could not change {0}: {1}" -f $i.Label, $_.Exception.Message) }
        }
        if ($done.Count -eq 0) { if ($firstError) { throw $firstError }; return $null }
        return [pscustomobject]@{ Devices = $done }
    }
    Undo     = {
        param($U)
        foreach ($d in @($U.Devices)) { Set-SdDeviceWake -Name ([string]$d) -Enabled $true }
    }
}
