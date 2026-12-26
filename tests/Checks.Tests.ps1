# Checks, fixes and undo, run against made-up PCs from Profiles.ps1.

function Use-SdProfile {
    param([string]$Name, [hashtable]$Extra = @{})
    $p = Get-SdProfile $Name
    foreach ($k in $Extra.Keys) { $p[$k] = $Extra[$k] }
    Reset-SdFake -Profile $p
    return (Get-SdFacts)
}

function Get-SdTestResult {
    param($Facts, [string]$Id)
    return @(Invoke-SdChecks -Facts $Facts -Only @($Id))[0].Result
}

function Get-SdFakeSetting { param([string]$Name, [string]$Sub); return $script:Fake.Settings[$Sub + '|' + $script:SdSetting[$Name]] }

It 'every check is complete and has a unique id' {
    $checks = @(Get-SdChecks)
    Assert-True ($checks.Count -ge 10) "Only $($checks.Count) checks registered"
    foreach ($c in $checks) { Assert-True ($c.Why.Length -gt 40) "$($c.Id) needs a real Why" }
    $threw = $false
    try { Register-SdCheck @{ Id = 'lid-action'; Name = 'x'; Impact = 'Big'; Why = 'x'; Test = { } } } catch { $threw = $true }
    Assert-True $threw 'A duplicate id should be refused'
}

It 'a healthy laptop gets nothing Recommended' {
    $f = Use-SdProfile 'healthy-laptop'
    $rec = @(Invoke-SdChecks -Facts $f | Where-Object { $_.Result.Status -eq 'Recommended' -or $_.Result.Status -eq 'Error' })
    Assert-Equal 0 $rec.Count (($rec | ForEach-Object { $_.Check.Id + ': ' + $_.Result.Summary }) -join '; ')
}

It 'a laptop that drains in the bag gets the lid, sleep and hibernate fixes' {
    $f = Use-SdProfile 'bag-drain-laptop'
    foreach ($id in 'lid-action', 'sleep-timeout', 'hibernate-after') {
        Assert-Equal 'Recommended' (Get-SdTestResult $f $id).Status $id
    }
}

It 'lid fix changes only the battery value and undo restores it' {
    $f = Use-SdProfile 'bag-drain-laptop'
    $entry = Invoke-SdApply -Check (Get-SdCheck 'lid-action') -Facts $f
    $s = Get-SdFakeSetting 'LidAction' $script:SdSub.Buttons
    Assert-Equal 1 $s.Dc
    Assert-Equal 0 $s.Ac 'Plugged-in lid action must not change'
    Invoke-SdUndoEntry -Entry $entry
    Assert-Equal 0 (Get-SdFakeSetting 'LidAction' $script:SdSub.Buttons).Dc
    Assert-Equal 0 @(Get-SdOpenJournalEntries).Count
}

It 'sleep timer fix applies only the chosen side' {
    $f = Use-SdProfile 'bag-drain-laptop'
    $r = Get-SdTestResult $f 'sleep-timeout'
    Assert-Equal 2 $r.Items.Count
    $dcOnly = @($r.Items | Where-Object { $_.Key -eq 'dc' })
    $entry = Invoke-SdApply -Check (Get-SdCheck 'sleep-timeout') -Facts $f -Selected $dcOnly
    $s = Get-SdFakeSetting 'SleepAfter' $script:SdSub.Sleep
    Assert-Equal 900 $s.Dc
    Assert-Equal 0 $s.Ac
    Invoke-SdUndoEntry -Entry $entry
    Assert-Equal 0 (Get-SdFakeSetting 'SleepAfter' $script:SdSub.Sleep).Dc
}

It 'hibernate fix turns hibernation on, sets 2 hours on Modern Standby, and undo turns it off again' {
    $f = Use-SdProfile 'bag-drain-laptop'
    $entry = Invoke-SdApply -Check (Get-SdCheck 'hibernate-after') -Facts $f
    Assert-True $script:Fake.Hibernate
    Assert-Equal 7200 (Get-SdFakeSetting 'HibernateAfter' $script:SdSub.Sleep).Dc
    Invoke-SdUndoEntry -Entry $entry
    Assert-True (-not $script:Fake.Hibernate)
    Assert-Equal 0 (Get-SdFakeSetting 'HibernateAfter' $script:SdSub.Sleep).Dc
}

It 'hibernate fix leaves hibernation off when the timer cannot be set' {
    $f = Use-SdProfile 'bag-drain-laptop' @{ FailSettings = @($script:SdSetting.HibernateAfter) }
    $threw = $false
    try { [void](Invoke-SdApply -Check (Get-SdCheck 'hibernate-after') -Facts $f) } catch { $threw = $true }
    Assert-True $threw
    Assert-True (-not $script:Fake.Hibernate) 'Hibernation should be rolled back'
    Assert-Equal 0 @(Read-SdJournal).Count 'A failed fix must not be journaled'
}

It 'hibernate check is fine once a laptop hibernates on battery' {
    $f = Use-SdProfile 'healthy-laptop'
    $r = Get-SdTestResult $f 'hibernate-after'
    Assert-Equal 'Ok' $r.Status
    Assert-True ($r.Summary -match '3 hours')
}

It 'wake timers are Recommended when tasks woke the PC at night' {
    $f = Use-SdProfile 'desktop-night-wakes'
    $r = Get-SdTestResult $f 'wake-timers'
    Assert-Equal 'Recommended' $r.Status
    Assert-True ($r.Summary -match '2 time') $r.Summary
    $entry = Invoke-SdApply -Check (Get-SdCheck 'wake-timers') -Facts $f
    $s = Get-SdFakeSetting 'WakeTimers' $script:SdSub.Sleep
    Assert-Equal 0 $s.Ac
    Assert-Equal 1 $s.Dc 'A desktop has no battery side to change'
    Invoke-SdUndoEntry -Entry $entry
    Assert-Equal 1 (Get-SdFakeSetting 'WakeTimers' $script:SdSub.Sleep).Ac
}

It 'maintenance wake fix removes the value again on undo when it was not there' {
    $f = Use-SdProfile 'desktop-night-wakes'
    Assert-Equal 'Optional' (Get-SdTestResult $f 'maintenance-wake').Status 'Other tasks woke the PC, not maintenance'
    $entry = Invoke-SdApply -Check (Get-SdCheck 'maintenance-wake') -Facts $f
    Assert-Equal 0 $script:Fake.Reg[$script:SdMaintenanceKey + '|WakeUp']
    Invoke-SdUndoEntry -Entry $entry
    Assert-True (-not $script:Fake.Reg.ContainsKey($script:SdMaintenanceKey + '|WakeUp'))
}

It 'maintenance wake is Recommended when maintenance itself woke the PC' {
    $p = Get-SdProfile 'desktop-night-wakes'
    $wakes = @($p.WakeEvents) + @(New-SdWake '2026-12-18T02:00:05' "Timer - Windows will execute 'NT TASK\Microsoft\Windows\TaskScheduler\Regular Maintenance' scheduled task that requested waking the computer.")
    $f = Use-SdProfile 'desktop-night-wakes' @{ WakeEvents = $wakes }
    $r = Get-SdTestResult $f 'maintenance-wake'
    Assert-Equal 'Recommended' $r.Status
    Assert-True ($r.Summary -match '1 time') $r.Summary
}

It 'maintenance wake undo puts back an existing value' {
    $f = Use-SdProfile 'desktop-night-wakes' @{ Reg = @{ ($script:SdMaintenanceKey + '|WakeUp') = 1 } }
    $entry = Invoke-SdApply -Check (Get-SdCheck 'maintenance-wake') -Facts $f
    Invoke-SdUndoEntry -Entry $entry
    Assert-Equal 1 $script:Fake.Reg[$script:SdMaintenanceKey + '|WakeUp']
}

It 'suggests the mouse and network adapter but never the keyboard' {
    $f = Use-SdProfile 'desktop-night-wakes'
    $r = Get-SdTestResult $f 'wake-devices'
    Assert-Equal 'Recommended' $r.Status 'The mouse woke the PC at night'
    $s = @($r.Items | Where-Object { $_.Suggested } | ForEach-Object { $_.Key })
    Assert-True ($s -contains 'HID-compliant mouse')
    Assert-True ($s -contains 'Realtek PCIe GbE Family Controller')
    Assert-True ($s -notcontains 'HID Keyboard Device')
    $mouse = @($r.Items | Where-Object { $_.Key -eq 'HID-compliant mouse' })[0]
    Assert-True ($mouse.Detail -match '2 time') $mouse.Detail
}

It 'device fix keeps going when one device refuses, and undo re-arms only what it changed' {
    $f = Use-SdProfile 'desktop-night-wakes' @{ FailDevices = @('Realtek PCIe GbE Family Controller') }
    $r = Get-SdTestResult $f 'wake-devices'
    $sel = @($r.Items | Where-Object { $_.Suggested })
    $entry = Invoke-SdApply -Check (Get-SdCheck 'wake-devices') -Facts $f -Selected $sel 3>$null
    Assert-Equal 'HID Keyboard Device;Realtek PCIe GbE Family Controller' (@($script:Fake.Armed | Sort-Object) -join ';')
    Assert-Equal 1 @($entry.UndoData.Devices).Count
    Invoke-SdUndoEntry -Entry $entry
    Assert-True ($script:Fake.Armed -contains 'HID-compliant mouse')
}

It 'suggests the task that woke the PC and third-party tasks, not other Windows tasks' {
    $f = Use-SdProfile 'desktop-night-wakes'
    $r = Get-SdTestResult $f 'wake-tasks'
    Assert-Equal 'Recommended' $r.Status
    $s = @($r.Items | Where-Object { $_.Suggested } | ForEach-Object { $_.Data.Name })
    Assert-True ($s -contains 'Universal Orchestrator Start')
    Assert-True ($s -contains 'ExampleUpdaterTaskMachineCore')
    Assert-True ($s -notcontains 'mcupdate')
}

It 'task fix skips a task Windows protects and undo restores the rest' {
    $f = Use-SdProfile 'desktop-night-wakes' @{ FailTasks = @('Universal Orchestrator Start') }
    $before = Get-SdFakeState
    $r = Get-SdTestResult $f 'wake-tasks'
    $entry = Invoke-SdApply -Check (Get-SdCheck 'wake-tasks') -Facts $f -Selected @($r.Items | Where-Object { $_.Suggested }) 3>$null
    Assert-Equal 1 @($entry.UndoData.Tasks).Count
    $updater = @($script:Fake.Tasks | Where-Object { $_.Name -eq 'ExampleUpdaterTaskMachineCore' })[0]
    Assert-True (-not $updater.WakeToRun)
    Invoke-SdUndoEntry -Entry $entry
    Assert-Equal $before (Get-SdFakeState)
}

It 'sleep blockers need administrator rights' {
    $f = Use-SdProfile 'desktop-night-wakes' @{ Admin = $false }
    Assert-Equal 'NotApplicable' (Get-SdTestResult $f 'sleep-blockers').Status
}

It 'sleep blockers explain everything but never offer to override Windows Update' {
    $f = Use-SdProfile 'desktop-night-wakes'
    $r = Get-SdTestResult $f 'sleep-blockers'
    Assert-Equal 'Optional' $r.Status
    Assert-Equal 4 $r.Details.Count ($r.Details -join ' / ')
    Assert-True (($r.Details -join ' ') -match 'Windows Update')
    $keys = @($r.Items | ForEach-Object { $_.Key })
    Assert-True ($keys -notcontains 'SERVICE:wuauserv')
    $chrome = @($r.Items | Where-Object { $_.Key -eq 'PROCESS:chrome.exe' })[0]
    Assert-Equal 'DISPLAY SYSTEM' ($chrome.Data.Requests -join ' ')
    Assert-True $chrome.Suggested
    $sync = @($r.Items | Where-Object { $_.Key -eq 'PROCESS:examplesync.exe' })[0]
    Assert-Equal 'SYSTEM' ($sync.Data.Requests -join ' ') 'EXECUTION is overridden as SYSTEM'
    $drv = @($r.Items | Where-Object { $_.Key -eq 'DRIVER:Realtek High Definition Audio' })[0]
    Assert-True (-not $drv.Suggested) 'Drivers are offered but not pre-selected'
}

It 'sleep blockers skip apps that already have an override, and undo removes ours' {
    $f = Use-SdProfile 'desktop-night-wakes' @{ Overrides = @([pscustomobject]@{ Kind = 'PROCESS'; Name = 'chrome.exe'; Requests = @('SYSTEM') }) }
    $before = Get-SdFakeState
    $r = Get-SdTestResult $f 'sleep-blockers'
    Assert-True (@($r.Items | ForEach-Object { $_.Key }) -notcontains 'PROCESS:chrome.exe')
    $entry = Invoke-SdApply -Check (Get-SdCheck 'sleep-blockers') -Facts $f -Selected @($r.Items)
    Assert-Equal 3 @($script:Fake.Overrides).Count
    Invoke-SdUndoEntry -Entry $entry
    Assert-Equal $before (Get-SdFakeState)
}

It 'media sharing fix and undo' {
    $f = Use-SdProfile 'desktop-night-wakes'
    Assert-Equal 'Recommended' (Get-SdTestResult $f 'media-sharing').Status
    $entry = Invoke-SdApply -Check (Get-SdCheck 'media-sharing') -Facts $f
    Assert-Equal 0 (Get-SdFakeSetting 'MediaSharing' $script:SdSub.Media).Ac
    Assert-Equal 1 (Get-SdFakeSetting 'MediaSharing' $script:SdSub.Media).Dc 'No battery side on a desktop'
    Invoke-SdUndoEntry -Entry $entry
    Assert-Equal 1 (Get-SdFakeSetting 'MediaSharing' $script:SdSub.Media).Ac
}

It 'night wake report lists causes, most first, and explains unknown wake-ups' {
    $f = Use-SdProfile 'desktop-night-wakes'
    $r = Get-SdTestResult $f 'night-wakes'
    Assert-Equal 'Advice' $r.Status
    Assert-True ($r.Summary -match '5 time') $r.Summary
    Assert-True ($r.Details[0] -match '^2 x') $r.Details[0]
    Assert-True (($r.Details -join ' ') -match 'Universal Orchestrator Start')
    Assert-True (($r.Details -join ' ') -match 'Wake on LAN')
}

foreach ($profileName in 'bag-drain-laptop', 'desktop-night-wakes') {
    It "fix -Yes then undo -All restores everything ($profileName)" {
        $f = Use-SdProfile $profileName
        $before = Get-SdFakeState
        $results = @(Invoke-SdChecks -Facts $f)
        $plan = @(Get-SdAutoSelection -Results $results -IncludeOptional)
        Assert-True ($plan.Count -ge 3) "Only $($plan.Count) fixes planned"
        [void](Invoke-SdApplyPlan -Facts $f -Plan $plan 6>$null 3>$null)
        Assert-True ($before -ne (Get-SdFakeState)) 'Nothing changed'
        Assert-Equal 0 @(Invoke-SdChecks -Facts (Get-SdFacts) | Where-Object { $_.Result.Status -eq 'Recommended' -and $_.Check.Id -ne 'wake-tasks' }).Count 'Still Recommended after fixing'
        [void](Invoke-SdUndoCommand -All 6>$null)
        Assert-Equal $before (Get-SdFakeState)
    }
}

It 'a check that crashes shows as an error instead of stopping the scan' {
    $f = Use-SdProfile 'healthy-laptop'
    Register-SdCheck @{ Id = 'zz-crash'; Name = 'Crashes'; Impact = 'Small'; Kind = 'Advice'; Why = 'test'; Test = { throw 'boom' } }
    try {
        $results = @(Invoke-SdChecks -Facts $f)
        $crash = @($results | Where-Object { $_.Check.Id -eq 'zz-crash' })[0]
        Assert-Equal 'Error' $crash.Result.Status
        Assert-True ($crash.Result.Summary -match 'boom')
        Assert-Equal @(Get-SdChecks).Count $results.Count
    } finally { $script:SdChecks.Remove('zz-crash') }
}

It 'the journal survives a single entry (Windows PowerShell 5.1 JSON quirk)' {
    $f = Use-SdProfile 'bag-drain-laptop'
    [void](Invoke-SdApply -Check (Get-SdCheck 'lid-action') -Facts $f)
    $j = @(Read-SdJournal)
    Assert-Equal 1 $j.Count
    Assert-Equal 'lid-action' $j[0].CheckId
}

It 'history compares night wake-ups before and after the first fix' {
    $f = Use-SdProfile 'desktop-night-wakes'
    $script:FakeNow = [datetime]'2026-12-16T00:00:00'
    try { [void](Invoke-SdApply -Check (Get-SdCheck 'wake-timers') -Facts $f) } finally { $script:FakeNow = [datetime]'2026-12-20T12:00:00' }
    $c = Get-SdNightWakeComparison -Facts $f
    Assert-Equal 2 $c.Before
    Assert-Equal 3 $c.After
    Assert-Equal 4 $c.NightsAfter
}
