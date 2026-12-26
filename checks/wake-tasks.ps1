# Individual scheduled tasks that are marked "Wake the computer to run this task".
Register-SdCheck @{
    Id       = 'wake-tasks'
    Name     = 'Stop individual scheduled tasks from waking the PC'
    Impact   = 'Medium'
    Why      = 'Some scheduled tasks are marked "Wake the computer to run this task". App updaters and backup tools add these. Turning off that one setting keeps the task but lets it wait until the PC is on.'
    Tradeoff = 'The task still runs, just the next time the PC is awake. Windows protects some of its own tasks, and those may refuse the change.'
    Test     = {
        param($Facts)
        $tasks = @($Facts.WakeTasks)
        if ($tasks.Count -eq 0) { return New-SdResult -Status Ok -Summary 'No scheduled task is set to wake the PC.' }
        $items = @()
        $anyNight = $false
        foreach ($t in $tasks) {
            $full = ($t.Path.Trim('\') + '\' + $t.Name).Trim('\')
            $night = 0
            foreach ($g in @($Facts.WakeSummary)) {
                if ($g.Kind -eq 'Timer' -and ($g.Name -like "*$($t.Name)*")) { $night += $g.Night }
            }
            $isWindowsTask = $t.Path -like '\Microsoft\*'
            $detail = ''
            if ($night -gt 0) { $detail = ('woke the PC {0} time(s) at night' -f $night); $anyNight = $true }
            elseif ($isWindowsTask) { $detail = 'Windows task; Windows may refuse the change' }
            $items += New-SdItem -Key $full -Label $full -Detail $detail -Suggested (($night -gt 0) -or -not $isWindowsTask) -Data $t
        }
        if (@($items | Where-Object { $_.Suggested }).Count -eq 0) {
            return New-SdResult -Status Optional -Summary ('{0} Windows task(s) may wake the PC; none did at night recently.' -f $tasks.Count) -Items $items
        }
        $status = 'Optional'
        if ($anyNight) { $status = 'Recommended' }
        return New-SdResult -Status $status -Summary ('{0} scheduled task(s) are allowed to wake the PC.' -f $tasks.Count) -Items $items
    }
    Apply    = {
        param($Facts, $Selected)
        $done = @()
        $firstError = $null
        foreach ($i in $Selected) {
            try { Set-SdTaskWake -Path $i.Data.Path -Name $i.Data.Name -WakeToRun $false; $done += [pscustomobject]@{ Path = $i.Data.Path; Name = $i.Data.Name } }
            catch { if (-not $firstError) { $firstError = $_.Exception.Message }; Write-Warning ("Windows refused to change {0}: {1}" -f $i.Label, $_.Exception.Message) }
        }
        if ($done.Count -eq 0) { if ($firstError) { throw $firstError }; return $null }
        return [pscustomobject]@{ Tasks = $done }
    }
    Undo     = {
        param($U)
        foreach ($t in @($U.Tasks)) { Set-SdTaskWake -Path $t.Path -Name $t.Name -WakeToRun $true }
    }
}
