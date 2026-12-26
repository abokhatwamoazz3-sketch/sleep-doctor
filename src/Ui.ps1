# Ui.ps1
# Everything that prints or asks. Kept apart from Core so the engine can be tested.

function Write-SdLine { param([string]$Text = '', [string]$Color = 'Gray'); Write-Host $Text -ForegroundColor $Color }

function Write-SdWrapped {
    param([string]$Text, [string]$Indent = '      ', [string]$Color = 'Gray', [int]$Width = 92)
    $line = $Indent
    foreach ($w in ($Text -split '\s+')) {
        if ($line.Length + $w.Length + 1 -gt $Width -and $line.Trim()) { Write-SdLine $line $Color; $line = $Indent }
        if ($line.Trim()) { $line += ' ' }
        $line += $w
    }
    if ($line.Trim()) { Write-SdLine $line $Color }
}

function Get-SdStatusColor {
    param([string]$Status)
    switch ($Status) { 'Recommended' { 'Yellow' } 'Optional' { 'Cyan' } 'Advice' { 'Magenta' } 'Ok' { 'Green' } 'Error' { 'Red' } default { 'DarkGray' } }
}

function Show-SdFacts {
    param([Parameter(Mandatory)]$Facts)
    Write-SdLine ''
    Write-SdLine ("sleep-doctor {0}" -f $script:SdVersion) Cyan
    $kind = 'Desktop PC'
    if ($Facts.Caps.HasBattery) { $kind = 'Laptop' }
    $sleep = 'classic sleep (S3)'
    if ($Facts.Caps.ModernStandby) { $sleep = 'Modern Standby (stays half awake while asleep)' }
    elseif (-not $Facts.Caps.S3) { $sleep = 'sleep type unknown' }
    Write-SdLine ("  {0}, {1}" -f $kind, $sleep)
    $wakes = @($Facts.WakeEvents).Count
    Write-SdLine ("  Wake-ups recorded in the last {0} days: {1} ({2} at night)" -f $Facts.Days, $wakes, (Get-SdNightWakeCount -Facts $Facts))
    if (-not $Facts.IsAdmin) { Write-SdLine '  Not running as administrator: some checks are limited and fixes may fail.' Yellow }
}

function Show-SdScan {
    param([Parameter(Mandatory)][object[]]$Results)
    $n = 0
    $numbered = @()
    foreach ($r in $Results) {
        $s = $r.Result.Status
        if ($s -eq 'NotApplicable') { continue }
        Write-SdLine ''
        $tag = $s.ToUpper()
        if ($s -eq 'Recommended' -or $s -eq 'Optional') {
            $n++
            $numbered += $r
            Write-SdLine ("{0,2}. [{1}] {2}" -f $n, $tag, $r.Check.Name) (Get-SdStatusColor $s)
        } else {
            Write-SdLine ("    [{0}] {1}" -f $tag, $r.Check.Name) (Get-SdStatusColor $s)
        }
        Write-SdWrapped $r.Result.Summary
        foreach ($d in $r.Result.Details) { Write-SdWrapped ('- ' + $d) '      ' 'DarkGray' }
        if ($s -eq 'Recommended' -or $s -eq 'Optional') {
            Write-SdWrapped ('Why: ' + $r.Check.Why) '      ' 'DarkGray'
            if ($r.Check.Tradeoff) { Write-SdWrapped ('You give up: ' + $r.Check.Tradeoff) '      ' 'DarkGray' }
            foreach ($i in $r.Result.Items) {
                $mark = ' '
                if ($i.Suggested) { $mark = '*' }
                $extra = ''
                if ($i.Detail) { $extra = '  (' + $i.Detail + ')' }
                Write-SdLine ("        {0} {1}{2}" -f $mark, $i.Label, $extra) DarkGray
            }
        }
    }
    $na = @($Results | Where-Object { $_.Result.Status -eq 'NotApplicable' }).Count
    if ($na) { Write-SdLine ''; Write-SdLine ("    {0} check(s) do not apply to this PC." -f $na) DarkGray }
    return $numbered
}

function ConvertFrom-SdNumberList {
    # "1,3 5-7" -> 1,3,5,6,7
    param([string]$Text, [int]$Max)
    $out = @()
    foreach ($part in ($Text -split '[,\s]+')) {
        if ($part -match '^(\d+)-(\d+)$') { $a = [int]$Matches[1]; $b = [int]$Matches[2]; for ($i = $a; $i -le $b; $i++) { $out += $i } }
        elseif ($part -match '^\d+$') { $out += [int]$part }
    }
    return @($out | Where-Object { $_ -ge 1 -and $_ -le $Max } | Select-Object -Unique)
}

function Get-SdAutoSelection {
    # What "fix -Yes" applies: Recommended changes (plus Optional with
    # -IncludeOptional), each with its suggested items.
    param([Parameter(Mandatory)][object[]]$Results, [switch]$IncludeOptional)
    $out = @()
    foreach ($r in $Results) {
        if ($r.Check.Kind -ne 'Change') { continue }
        $ok = $r.Result.Status -eq 'Recommended' -or ($IncludeOptional -and $r.Result.Status -eq 'Optional')
        if (-not $ok) { continue }
        $items = @($r.Result.Items | Where-Object { $_.Suggested })
        if ($r.Result.Items.Count -gt 0 -and $items.Count -eq 0) { continue }
        $out += [pscustomobject]@{ Entry = $r; Items = $items }
    }
    return $out
}

function Read-SdItemChoice {
    param([Parameter(Mandatory)]$Entry)
    $items = @($Entry.Result.Items)
    if ($items.Count -eq 0) { return @() }
    Write-SdLine ("  {0}:" -f $Entry.Check.Name) Cyan
    for ($i = 0; $i -lt $items.Count; $i++) {
        $mark = ' '
        if ($items[$i].Suggested) { $mark = '*' }
        $extra = ''
        if ($items[$i].Detail) { $extra = '  (' + $items[$i].Detail + ')' }
        Write-SdLine ("    {0,2}. {1} {2}{3}" -f ($i + 1), $mark, $items[$i].Label, $extra)
    }
    $a = Read-Host '  Which ones? Enter for the ones marked *, numbers like 1,3, A for all, N for none'
    if (-not $a.Trim()) { return @($items | Where-Object { $_.Suggested }) }
    if ($a -match '^\s*[aA]') { return $items }
    if ($a -match '^\s*[nN]') { return @() }
    return @(ConvertFrom-SdNumberList -Text $a -Max $items.Count | ForEach-Object { $items[$_ - 1] })
}

function Invoke-SdApplyPlan {
    param([Parameter(Mandatory)]$Facts, [Parameter(Mandatory)][object[]]$Plan)
    $applied = 0
    foreach ($p in $Plan) {
        $c = $p.Entry.Check
        if ($p.Entry.Result.Items.Count -gt 0 -and @($p.Items).Count -eq 0) { continue }
        try {
            $entry = Invoke-SdApply -Check $c -Facts $Facts -Selected @($p.Items)
            if ($entry) { $applied++; Write-SdLine ("  done   {0}" -f $c.Name) Green }
            else { Write-SdLine ("  skip   {0} (nothing to change)" -f $c.Name) DarkGray }
        } catch {
            Write-SdLine ("  failed {0}: {1}" -f $c.Name, $_.Exception.Message) Red
        }
    }
    Write-SdLine ''
    if ($applied -gt 0) {
        Write-SdLine ("{0} fix(es) applied. Every one can be put back with: undo" -f $applied) Cyan
        Write-SdLine 'Give it a few nights, then run "history" to see the wake-ups before and after.' Cyan
    }
    return $applied
}

function Invoke-SdFixCommand {
    param([Parameter(Mandatory)]$Facts, [switch]$Yes, [switch]$IncludeOptional, [string[]]$Only)
    $results = @(Invoke-SdChecks -Facts $Facts -Only $Only)
    if ($Yes) {
        $plan = @(Get-SdAutoSelection -Results $results -IncludeOptional:$IncludeOptional)
        if ($plan.Count -eq 0) { Write-SdLine 'Nothing recommended to change.' Green; return 0 }
        return Invoke-SdApplyPlan -Facts $Facts -Plan $plan
    }
    Show-SdFacts $Facts
    $numbered = @(Show-SdScan -Results $results)
    $changeable = @($numbered | Where-Object { $_.Check.Kind -eq 'Change' })
    if ($changeable.Count -eq 0) { Write-SdLine ''; Write-SdLine 'Nothing to fix. Sleep looks healthy.' Green; return 0 }
    Write-SdLine ''
    $a = Read-Host 'Which fixes? R = all Recommended, A = all, numbers like 1,3, Enter = none'
    $chosen = @()
    if ($a -match '^\s*[rR]') { $chosen = @($numbered | Where-Object { $_.Result.Status -eq 'Recommended' }) }
    elseif ($a -match '^\s*[aA]') { $chosen = $numbered }
    elseif ($a.Trim()) { $chosen = @(ConvertFrom-SdNumberList -Text $a -Max $numbered.Count | ForEach-Object { $numbered[$_ - 1] }) }
    $chosen = @($chosen | Where-Object { $_.Check.Kind -eq 'Change' })
    if ($chosen.Count -eq 0) { Write-SdLine 'Nothing changed.'; return 0 }
    $plan = @()
    foreach ($c in $chosen) {
        $items = @()
        if ($c.Result.Items.Count -gt 0) { $items = @(Read-SdItemChoice -Entry $c) }
        $plan += [pscustomobject]@{ Entry = $c; Items = $items }
    }
    return Invoke-SdApplyPlan -Facts $Facts -Plan $plan
}

function Invoke-SdUndoCommand {
    param([switch]$All, [switch]$Yes)
    $open = @(Get-SdOpenJournalEntries)
    if ($open.Count -eq 0) { Write-SdLine 'There is nothing to undo.' Green; return 0 }
    $pick = $open
    if (-not $All) {
        for ($i = 0; $i -lt $open.Count; $i++) {
            Write-SdLine ("  {0,2}. {1}  ({2})" -f ($i + 1), $open[$i].Label, ((ConvertFrom-SdJournalTime $open[$i].Time).ToString('yyyy-MM-dd HH:mm')))
        }
        $a = Read-Host 'Undo which? A = all, numbers like 1,2, Enter = none'
        if ($a -match '^\s*[aA]') { $pick = $open }
        elseif ($a.Trim()) { $pick = @(ConvertFrom-SdNumberList -Text $a -Max $open.Count | ForEach-Object { $open[$_ - 1] }) }
        else { return 0 }
    }
    $n = 0
    foreach ($e in $pick) {
        try { Invoke-SdUndoEntry -Entry $e; $n++; Write-SdLine ("  undone {0}" -f $e.Label) Green }
        catch { Write-SdLine ("  failed {0}: {1}" -f $e.Label, $_.Exception.Message) Red }
    }
    return $n
}

function Show-SdHistory {
    param([Parameter(Mandatory)]$Facts)
    Write-SdLine ''
    Write-SdLine ("Wake-ups in the last {0} days" -f $Facts.Days) Cyan
    if (@($Facts.WakeSummary).Count -eq 0) { Write-SdLine '  None recorded.'; return }
    Write-SdLine ('  {0,-7} {1,-6} {2,-16} {3}' -f 'Total', 'Night', 'Cause', 'Source') DarkGray
    foreach ($g in $Facts.WakeSummary) {
        $what = @{ Timer = 'scheduled task'; Device = 'device'; User = 'you'; Unknown = 'unknown' }[$g.Kind]
        Write-SdLine ('  {0,-7} {1,-6} {2,-16} {3}' -f $g.Total, $g.Night, $what, $g.Name)
    }
    $cmp = Get-SdNightWakeComparison -Facts $Facts
    if ($cmp) {
        Write-SdLine ''
        $beforeRate = [math]::Round($cmp.Before / [double]$cmp.NightsBefore, 1)
        Write-SdLine ("Before your fixes ({0:yyyy-MM-dd}): {1} night wake-up(s) in {2} night(s), about {3} a night." -f $cmp.Since, $cmp.Before, $cmp.NightsBefore, $beforeRate)
        if ($cmp.NightsAfter -lt 1) {
            Write-SdLine 'Since your fixes: not a full night yet. Check again in a few days.' DarkGray
        } else {
            $afterRate = [math]::Round($cmp.After / [double]$cmp.NightsAfter, 1)
            $color = 'Green'
            if ($afterRate -ge $beforeRate -and $cmp.After -gt 0) { $color = 'Yellow' }
            Write-SdLine ("Since your fixes: {0} night wake-up(s) in {1} night(s), about {2} a night." -f $cmp.After, $cmp.NightsAfter, $afterRate) $color
        }
    }
}

function Invoke-SdStudy {
    $path = Join-Path (Get-SdDataDir) ('sleepstudy-' + (Get-SdNow).ToString('yyyyMMdd-HHmm') + '.html')
    $dir = Split-Path -Parent $path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if (Save-SdSleepStudy -Path $path) {
        Write-SdLine ("Windows Sleep Study saved to {0}" -f $path) Green
        Write-SdLine 'Look at the "Drain" column: rows with a high % per hour show when the battery drained in sleep, and the top offenders inside each row show why.' DarkGray
        try { Invoke-Item -LiteralPath $path } catch { }
    } else {
        Write-SdLine 'Windows did not create a Sleep Study. It exists only on Modern Standby laptops, and needs administrator rights.' Yellow
    }
}
