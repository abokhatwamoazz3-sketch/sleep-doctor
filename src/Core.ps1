# Core.ps1
# The check registry, the facts every check reads, the undo journal and the
# engine that applies and reverts fixes. Checks live in checks\*.ps1.

$script:SdVersion = '0.1.0'
$script:SdChecks = [ordered]@{}
$script:SdStatusOrder = @{ Recommended = 0; Optional = 1; Advice = 2; Ok = 3; NotApplicable = 4; Error = 5 }

# Power setting GUIDs (the same on every Windows).
$script:SdSub = @{
    Sleep   = '238c9fa8-0aad-41ed-83f4-97be242c8f20'
    Buttons = '4f971e89-eebd-4455-a8de-9e59040e7347'
    Media   = '9596fb26-9850-41fd-ac3e-f7c3c00afd4b'
}
$script:SdSetting = @{
    SleepAfter      = '29f6c1db-86da-48c5-9fdb-f2b67b1f44da'
    HibernateAfter  = '9d7815a6-7ee4-497e-8888-515a05f02364'
    WakeTimers      = 'bd3b718a-0680-4d9d-8ab2-e1d2b4ac806d'
    LidAction       = '5ca83367-6e45-459f-a27b-476b1d01c936'
    MediaSharing    = '03680956-93bc-4294-bba6-4e0f09bb717f'
}
$script:SdMaintenanceKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance'

# ---------- Check registration ----------

function Register-SdCheck {
    param([Parameter(Mandatory)][hashtable]$Definition)
    $d = $Definition
    foreach ($k in 'Id', 'Name', 'Impact', 'Why', 'Test') {
        if (-not $d.ContainsKey($k) -or $null -eq $d[$k] -or $d[$k] -eq '') { throw "Check '$($d.Id)' is missing '$k'." }
    }
    if ($d.Id -notmatch '^[a-z0-9]+(-[a-z0-9]+)*$') { throw "Check id '$($d.Id)' must be lower-case words joined by dashes." }
    if ($script:SdChecks.Contains($d.Id)) { throw "Two checks use the id '$($d.Id)'." }
    if ('Big', 'Medium', 'Small' -notcontains $d.Impact) { throw "Check '$($d.Id)': Impact must be Big, Medium or Small." }
    if (-not $d.ContainsKey('Kind')) { $d.Kind = 'Change' }
    if ('Change', 'Advice' -notcontains $d.Kind) { throw "Check '$($d.Id)': Kind must be Change or Advice." }
    if ($d.Kind -eq 'Change' -and (-not $d.Apply -or -not $d.Undo)) { throw "Check '$($d.Id)' is a Change, so it needs Apply and Undo." }
    if (-not $d.ContainsKey('Tradeoff')) { $d.Tradeoff = '' }
    $script:SdChecks[$d.Id] = $d
}

function Get-SdChecks { return @($script:SdChecks.Values) }
function Get-SdCheck { param([string]$Id); return $script:SdChecks[$Id] }

function Get-SdCheckFiles {
    param([Parameter(Mandatory)][string]$Folder)
    return @(Get-ChildItem -LiteralPath $Folder -Filter '*.ps1' | Sort-Object Name |
            Where-Object { -not $_.Name.StartsWith('_') } | ForEach-Object { $_.FullName })
}

function New-SdResult {
    param(
        [Parameter(Mandatory)][ValidateSet('Recommended', 'Optional', 'Ok', 'NotApplicable', 'Advice')][string]$Status,
        [Parameter(Mandatory)][string]$Summary,
        [string[]]$Details = @(),
        [object[]]$Items = @()
    )
    return [pscustomobject]@{ Status = $Status; Summary = $Summary; Details = @($Details); Items = @($Items) }
}

function New-SdItem {
    # One choice inside a list fix (one device, one task, one app).
    param([Parameter(Mandatory)][string]$Key, [Parameter(Mandatory)][string]$Label, [string]$Detail = '', [bool]$Suggested = $true, $Data = $null)
    return [pscustomobject]@{ Key = $Key; Label = $Label; Detail = $Detail; Suggested = $Suggested; Data = $Data }
}

# ---------- Facts ----------

function Get-SdSettingSafe {
    param($Scheme, $Sub, $Setting)
    if (-not $Scheme) { return $null }
    try { return Get-SdPowerSetting -Scheme $Scheme -Sub $Sub -Setting $Setting } catch { return $null }
}

function Get-SdFacts {
    # Reads everything once. Each part fails soft, so one broken source
    # never stops the whole scan.
    param([int]$Days = 14)
    $f = [ordered]@{}
    $f.IsAdmin = $false
    try { $f.IsAdmin = [bool](Test-SdAdmin) } catch { }
    $f.Scheme = $null
    try { $f.Scheme = Get-SdActiveScheme } catch { }
    $f.Caps = $null
    try { $f.Caps = Get-SdCapabilities } catch { }
    if (-not $f.Caps) { $f.Caps = [pscustomobject]@{ LidPresent = $false; S3 = $false; S4 = $false; ModernStandby = $false; HiberFilePresent = $false; HasBattery = $false } }
    $f.Settings = @{}
    $f.Settings.SleepAfter = Get-SdSettingSafe $f.Scheme $script:SdSub.Sleep $script:SdSetting.SleepAfter
    $f.Settings.HibernateAfter = Get-SdSettingSafe $f.Scheme $script:SdSub.Sleep $script:SdSetting.HibernateAfter
    $f.Settings.WakeTimers = Get-SdSettingSafe $f.Scheme $script:SdSub.Sleep $script:SdSetting.WakeTimers
    $f.Settings.LidAction = Get-SdSettingSafe $f.Scheme $script:SdSub.Buttons $script:SdSetting.LidAction
    $f.Settings.MediaSharing = Get-SdSettingSafe $f.Scheme $script:SdSub.Media $script:SdSetting.MediaSharing
    $f.Days = $Days
    $f.WakeEvents = @()
    try { $f.WakeEvents = @(Get-SdWakeEvents -Days $Days) } catch { }
    $f.WakeSummary = @(Get-SdWakeSummary -Events $f.WakeEvents)
    $f.ArmedDevices = @()
    try { $f.ArmedDevices = @(Get-SdWakeArmedDevices) } catch { }
    $f.WakeTasks = @()
    try { $f.WakeTasks = @(Get-SdWakeTasks) } catch { }
    $f.RequestsRead = $false
    $f.Requests = @()
    try {
        $lines = Get-SdSleepRequestLines
        if ($null -ne $lines) { $f.RequestsRead = $true; $f.Requests = @(ConvertFrom-SdSleepRequests -Lines $lines) }
    } catch { }
    $f.Overrides = @()
    try { $f.Overrides = @(ConvertFrom-SdOverrides -Lines (Get-SdRequestOverrideLines)) } catch { }
    $f.MaintenanceWake = [pscustomobject]@{ Exists = $false; Value = $null }
    try { $f.MaintenanceWake = Get-SdRegValue -Path $script:SdMaintenanceKey -Name 'WakeUp' } catch { }
    return [pscustomobject]$f
}

function Get-SdNightWakeCount {
    param($Facts, [string]$Kind)
    $n = 0
    foreach ($g in @($Facts.WakeSummary)) { if (-not $Kind -or $g.Kind -eq $Kind) { $n += $g.Night } }
    return $n
}

# ---------- Running checks ----------

function Invoke-SdChecks {
    param([Parameter(Mandatory)]$Facts, [string[]]$Only)
    $results = @()
    foreach ($c in Get-SdChecks) {
        if ($Only -and $Only -notcontains $c.Id) { continue }
        try {
            $r = & $c.Test $Facts
            if (-not $r) { $r = New-SdResult -Status NotApplicable -Summary 'No result.' }
        } catch {
            $r = [pscustomobject]@{ Status = 'Error'; Summary = "Check failed: $($_.Exception.Message)"; Details = @(); Items = @() }
        }
        $results += [pscustomobject]@{ Check = $c; Result = $r }
    }
    return @($results | Sort-Object { $script:SdStatusOrder[$_.Result.Status] }, { @{ Big = 0; Medium = 1; Small = 2 }[$_.Check.Impact] })
}

# ---------- Journal ----------

function Get-SdJournalPath { return (Join-Path (Get-SdDataDir) 'journal.json') }

function Read-SdJournal {
    $p = Get-SdJournalPath
    if (-not (Test-Path -LiteralPath $p)) { return @() }
    $raw = Get-Content -LiteralPath $p -Raw
    if (-not $raw -or -not $raw.Trim()) { return @() }
    # Windows PowerShell 5.1 returns a JSON array as one object; foreach unrolls it.
    $parsed = ConvertFrom-Json $raw
    foreach ($x in $parsed) { $x }
}

function Write-SdJournal {
    param([object[]]$Entries)
    $dir = Get-SdDataDir
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $json = ConvertTo-Json -InputObject @($Entries) -Depth 8
    Set-Content -LiteralPath (Get-SdJournalPath) -Value $json -Encoding UTF8
}

function Add-SdJournalEntry {
    param([Parameter(Mandatory)][string]$CheckId, [Parameter(Mandatory)][string]$Label, $UndoData)
    $entries = @(Read-SdJournal)
    $entry = [pscustomobject]@{
        Id = [guid]::NewGuid().ToString('N').Substring(0, 8)
        Time = (Get-SdNow).ToString('s')
        CheckId = $CheckId
        Label = $Label
        UndoData = $UndoData
        Undone = $false
    }
    Write-SdJournal -Entries ($entries + $entry)
    return $entry
}

function ConvertFrom-SdJournalTime {
    # Times are stored as local time in the sortable 'yyyy-MM-ddTHH:mm:ss' form.
    # PowerShell 7 turns them back into dates when it reads the JSON; 5.1 keeps text.
    param([Parameter(Mandatory)]$Text)
    if ($Text -is [datetime]) { return $Text }
    return [datetime]::ParseExact([string]$Text, 's', [Globalization.CultureInfo]::InvariantCulture)
}

# ---------- Apply and undo ----------

function Invoke-SdApply {
    # Applies one check with the chosen items. Returns the journal entry, or $null.
    param([Parameter(Mandatory)]$Check, [Parameter(Mandatory)]$Facts, [object[]]$Selected = @())
    if ($Check.Kind -ne 'Change') { return $null }
    $undo = & $Check.Apply $Facts @($Selected)
    if ($null -eq $undo) { return $null }
    return Add-SdJournalEntry -CheckId $Check.Id -Label $Check.Name -UndoData $undo
}

function Invoke-SdUndoEntry {
    param([Parameter(Mandatory)]$Entry)
    $check = Get-SdCheck -Id $Entry.CheckId
    if (-not $check) { throw "This version does not know the fix '$($Entry.CheckId)', so it cannot undo it." }
    & $check.Undo $Entry.UndoData
    $entries = @(Read-SdJournal)
    foreach ($e in $entries) { if ($e.Id -eq $Entry.Id) { $e.Undone = $true } }
    Write-SdJournal -Entries $entries
}

function Get-SdOpenJournalEntries {
    return @(Read-SdJournal | Where-Object { -not $_.Undone } | Sort-Object Time -Descending)
}

# ---------- Before / after ----------

function Get-SdNightWakeComparison {
    # Night wakes per night before and after the first fix that is still in place.
    param([Parameter(Mandatory)]$Facts)
    $open = @(Read-SdJournal | Where-Object { -not $_.Undone })
    if ($open.Count -eq 0) { return $null }
    $since = ConvertFrom-SdJournalTime @($open | Sort-Object Time)[0].Time
    $now = Get-SdNow
    $windowStart = $now.AddDays(-$Facts.Days)
    $before = 0; $after = 0
    foreach ($e in @($Facts.WakeEvents)) {
        if (-not (Test-SdNightTime -Time $e.Time)) { continue }
        if ((Get-SdWakeSource -Event $e).Kind -eq 'User') { continue }
        if ($e.Time -ge $since) { $after++ } else { $before++ }
    }
    $nightsBefore = [math]::Max(1, [int][math]::Floor(($since - $windowStart).TotalDays))
    $nightsAfter = [int][math]::Floor(($now - $since).TotalDays)
    return [pscustomobject]@{
        Since = $since; Before = $before; NightsBefore = $nightsBefore; After = $after; NightsAfter = $nightsAfter
    }
}
