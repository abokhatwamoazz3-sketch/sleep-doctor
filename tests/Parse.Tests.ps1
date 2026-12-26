# Parsers, with English and translated powercfg output.

It 'reads plugged-in and battery values from powercfg /query' {
    $lines = @(
        'Power Scheme GUID: 381b4222-f694-41f0-9685-ff5bb260df2e  (Balanced)',
        '  Subgroup GUID: 238c9fa8-0aad-41ed-83f4-97be242c8f20  (Sleep)',
        '    Power Setting GUID: 29f6c1db-86da-48c5-9fdb-f2b67b1f44da  (Sleep after)',
        '      Minimum Possible Setting: 0x00000000',
        '      Maximum Possible Setting: 0xffffffff',
        '      Possible Settings increment: 0x00000001',
        '      Possible Settings units: Seconds',
        '    Current AC Power Setting Index: 0x00000708',
        '    Current DC Power Setting Index: 0x00000384'
    )
    $r = ConvertFrom-SdPowercfgQuery -Lines $lines
    Assert-Equal 1800 $r.Ac
    Assert-Equal 900 $r.Dc
}

It 'reads powercfg /query in German' {
    $lines = @(
        'GUID des Energieschemas: 381b4222-f694-41f0-9685-ff5bb260df2e  (Ausbalanciert)',
        '    GUID der Energieeinstellung: 5ca83367-6e45-459f-a27b-476b1d01c936  (Zuklappen)',
        '      Index der moeglichen Einstellung: 000',
        '      Angezeigter Name der moeglichen Einstellung: Nichts unternehmen',
        '    Index der aktuellen Wechselstromeinstellung: 0x00000001',
        '    Index der aktuellen Gleichstromeinstellung: 0x00000000'
    )
    $r = ConvertFrom-SdPowercfgQuery -Lines $lines
    Assert-Equal 1 $r.Ac
    Assert-Equal 0 $r.Dc
}

It 'returns nothing when powercfg does not know the setting' {
    Assert-True ($null -eq (ConvertFrom-SdPowercfgQuery -Lines @('Invalid Parameters -- try "/?" for help')))
}

It 'finds the active plan GUID whatever the language' {
    Assert-Equal '381b4222-f694-41f0-9685-ff5bb260df2e' (ConvertFrom-SdSchemeLine -Lines @('GUID du mode de gestion de l alimentation : 381B4222-F694-41F0-9685-FF5BB260DF2E  (Utilisation normale)'))
}

It 'lists wake-armed devices and skips the word for none' {
    Assert-Equal 0 @(ConvertFrom-SdDeviceList -Lines @('NONE', '')).Count
    Assert-Equal 0 @(ConvertFrom-SdDeviceList -Lines @('KEINE')).Count
    $d = @(ConvertFrom-SdDeviceList -Lines @('HID-compliant mouse', 'Intel(R) Ethernet Connection (7) I219-V', ''))
    Assert-Equal 2 $d.Count
    Assert-Equal 'Intel(R) Ethernet Connection (7) I219-V' $d[1]
}

It 'parses powercfg /requests into callers, categories and reasons' {
    $r = @(ConvertFrom-SdSleepRequests -Lines (Get-SdProfile 'desktop-night-wakes').RequestLines)
    Assert-Equal 5 $r.Count
    Assert-Equal 'DISPLAY' $r[0].Category
    Assert-Equal 'chrome.exe' $r[0].Name
    Assert-Equal 'Video Wake Lock' $r[0].Reason
    $drv = @($r | Where-Object { $_.Kind -eq 'DRIVER' })[0]
    Assert-Equal 'Realtek High Definition Audio' $drv.Name
    Assert-Equal 'An audio stream is currently in use.' $drv.Reason
    $svc = @($r | Where-Object { $_.Kind -eq 'SERVICE' })[0]
    Assert-Equal 'wuauserv' $svc.Name
    Assert-Equal 'EXECUTION' $svc.Category
}

It 'treats a "None." block as nothing keeping the PC awake' {
    Assert-Equal 0 @(ConvertFrom-SdSleepRequests -Lines (Get-SdProfile 'healthy-laptop').RequestLines).Count
}

It 'parses existing overrides' {
    $o = @(ConvertFrom-SdOverrides -Lines @('[SERVICE]', '', '[PROCESS]', 'chrome.exe SYSTEM DISPLAY', '', '[DRIVER]', 'Realtek High Definition Audio SYSTEM'))
    Assert-Equal 2 $o.Count
    Assert-Equal 'chrome.exe' $o[0].Name
    Assert-Equal 'SYSTEM DISPLAY' ($o[0].Requests -join ' ')
    Assert-Equal 'Realtek High Definition Audio' $o[1].Name
    Assert-Equal 'DRIVER' $o[1].Kind
}

It 'names the cause of each wake-up' {
    $t = Get-SdWakeSource -Event (New-SdWake '2026-12-14T03:00:00' "Timer - Windows will execute 'NT TASK\Microsoft\Windows\UpdateOrchestrator\Reboot' scheduled task that requested waking the computer.")
    Assert-Equal 'Timer' $t.Kind
    Assert-Equal 'Microsoft\Windows\UpdateOrchestrator\Reboot' $t.Name
    $d = Get-SdWakeSource -Event (New-SdWake '2026-12-14T03:00:00' 'Device -USB Composite Device')
    Assert-Equal 'Device' $d.Kind
    Assert-Equal 'USB Composite Device' $d.Name
    Assert-Equal 'User' (Get-SdWakeSource -Event (New-SdWake '2026-12-14T08:00:00' 'Power Button')).Kind
    Assert-Equal 'Unknown' (Get-SdWakeSource -Event (New-SdWake '2026-12-14T03:00:00' '')).Kind
}

It 'falls back to the event message when the event data has no source' {
    $msg = "The system has returned from a low power state.`r`n`r`nSleep Time: 2026-12-14T01:00:00`r`nWake Time: 2026-12-14T03:00:00`r`n`r`nWake Source: Device -HID-compliant mouse"
    $s = Get-SdWakeSource -Event (New-SdWake '2026-12-14T03:00:00' '' $msg)
    Assert-Equal 'Device' $s.Kind
    Assert-Equal 'HID-compliant mouse' $s.Name
}

It 'counts night wake-ups per cause, most first' {
    $sum = @(Get-SdWakeSummary -Events (Get-SdProfile 'desktop-night-wakes').WakeEvents)
    Assert-Equal 2 $sum[0].Night
    $task = @($sum | Where-Object { $_.Name -eq 'Microsoft\Windows\UpdateOrchestrator\Universal Orchestrator Start' })[0]
    Assert-Equal 'Timer' $task.Kind
    Assert-Equal 2 $task.Night
    $kb = @($sum | Where-Object { $_.Name -eq 'HID Keyboard Device' })[0]
    Assert-Equal 1 $kb.Total
    Assert-Equal 0 $kb.Night
}

It 'explains common sleep blockers in plain words' {
    Assert-True ((Get-SdRequestExplanation -Request ([pscustomobject]@{ Name = 'Realtek High Definition Audio'; Reason = 'An audio stream is currently in use.' })) -match 'Sound is playing')
    Assert-True ((Get-SdRequestExplanation -Request ([pscustomobject]@{ Name = 'chrome.exe'; Reason = 'WebRTC has active PeerConnections' })) -match 'call')
    Assert-True ((Get-SdRequestExplanation -Request ([pscustomobject]@{ Name = 'wuauserv'; Reason = '' })) -match 'Windows Update')
    Assert-True (Test-SdProtectedRequest -Request ([pscustomobject]@{ Name = 'wuauserv' }))
    Assert-True (-not (Test-SdProtectedRequest -Request ([pscustomobject]@{ Name = 'chrome.exe' })))
}

It 'formats durations' {
    Assert-Equal 'never' (Format-SdDuration 0)
    Assert-Equal '15 minutes' (Format-SdDuration 900)
    Assert-Equal '2 hours' (Format-SdDuration 7200)
    Assert-Equal '1 hour' (Format-SdDuration 3600)
}
