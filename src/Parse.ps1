# Parse.ps1
# Pure functions that turn powercfg text and wake events into objects.
# powercfg output is translated into the Windows language, so these parsers
# only rely on the parts that are not: GUIDs, hex values, [PROCESS]-style tags,
# the request category names and device names.

$script:SdGuidPattern = '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'

function ConvertFrom-SdSchemeLine {
    param([string[]]$Lines)
    foreach ($l in @($Lines)) {
        $m = [regex]::Match([string]$l, $script:SdGuidPattern)
        if ($m.Success) { return $m.Value.ToLower() }
    }
    return $null
}

function ConvertFrom-SdPowercfgQuery {
    # The last two 0x........ values in "powercfg /query <scheme> <sub> <setting>"
    # are the plugged-in (AC) and battery (DC) values, in that order.
    param([string[]]$Lines)
    $hex = @()
    foreach ($l in @($Lines)) {
        foreach ($m in [regex]::Matches([string]$l, '0x([0-9a-fA-F]{8})\b')) { $hex += $m.Groups[1].Value }
    }
    if ($hex.Count -lt 2) { return $null }
    $ac = [Convert]::ToInt64($hex[$hex.Count - 2], 16)
    $dc = [Convert]::ToInt64($hex[$hex.Count - 1], 16)
    return [pscustomobject]@{ Ac = $ac; Dc = $dc }
}

function ConvertFrom-SdDeviceList {
    # "powercfg /devicequery wake_armed" prints one device per line, or a
    # translated word for "none". A real device name never lacks a space or
    # brackets and is never a single word like NONE / KEINE / AUCUN.
    param([string[]]$Lines)
    $out = @()
    foreach ($l in @($Lines)) {
        $t = ([string]$l).Trim()
        if ($t -eq '') { continue }
        if ($t -notmatch '[\s(\[]' -and $t -cmatch '^[\p{Lu}]+$') { continue }
        $out += $t
    }
    return $out
}

function ConvertFrom-SdSleepRequests {
    # Parses "powercfg /requests" into one object per caller and category.
    param([string[]]$Lines)
    $out = @()
    $category = $null
    $current = $null
    foreach ($raw in @($Lines)) {
        $l = ([string]$raw).Trim()
        if ($l -eq '') { $current = $null; continue }
        if ($l -cmatch '^([A-Z]+):$') { $category = $Matches[1]; $current = $null; continue }
        if ($l -match '^\[(PROCESS|SERVICE|DRIVER)\]\s*(.+)$') {
            $kind = $Matches[1].ToUpper()
            $text = $Matches[2].Trim()
            $name = $text
            $path = ''
            if ($kind -eq 'PROCESS') {
                $path = $text
                $name = ($text -split '\\')[-1]
            } elseif ($kind -eq 'SERVICE') {
                $path = $text
                $sm = [regex]::Match($text, '\(([^()]+)\)\s*$')
                if ($sm.Success) { $name = $sm.Groups[1].Value } else { $name = ($text -split '\\')[-1] }
            } else {
                # Drivers: the friendly name is what powercfg /requestsoverride expects.
                $dm = [regex]::Match($text, '^(.*?)\s*\([^()]*\\[^()]*\)\s*$')
                if ($dm.Success) { $name = $dm.Groups[1].Value }
            }
            $current = [pscustomobject]@{ Category = $category; Kind = $kind; Name = $name; Path = $path; Reason = '' }
            $out += $current
            continue
        }
        if ($current -and -not $current.Reason) { $current.Reason = $l }
    }
    return $out
}

function ConvertFrom-SdOverrides {
    # "powercfg /requestsoverride" with no arguments lists overrides under
    # [SERVICE], [PROCESS] and [DRIVER] headings, one "name REQUEST ..." per line.
    param([string[]]$Lines)
    $out = @()
    $kind = $null
    foreach ($raw in @($Lines)) {
        $l = ([string]$raw).Trim()
        if ($l -eq '') { continue }
        if ($l -match '^\[(PROCESS|SERVICE|DRIVER)\]$') { $kind = $Matches[1].ToUpper(); continue }
        if (-not $kind) { continue }
        $m = [regex]::Match($l, '^(.*?)((\s+(DISPLAY|SYSTEM|AWAYMODE|EXECUTION))+)\s*$')
        if ($m.Success) {
            $out += [pscustomobject]@{ Kind = $kind; Name = $m.Groups[1].Value.Trim(); Requests = @($m.Groups[2].Value.Trim() -split '\s+') }
        } else {
            $out += [pscustomobject]@{ Kind = $kind; Name = $l; Requests = @() }
        }
    }
    return $out
}

function Get-SdWakeSource {
    # Turns one wake event into { Kind = Timer|Device|User|Unknown; Name }.
    param([Parameter(Mandatory)]$Event)
    $text = ([string]$Event.SourceText).Trim()
    if (-not $text) {
        $mm = [regex]::Match([string]$Event.Message, '(?im)^\s*[^:\r\n]*:\s*(.+)$\s*\z')
        if ($mm.Success) { $text = $mm.Groups[1].Value.Trim() }
    }
    if (-not $text -or $text -match '^(Unknown|0)$') { return [pscustomobject]@{ Kind = 'Unknown'; Name = 'Unknown' } }
    $task = [regex]::Match($text, "NT TASK\\([^']+)")
    if ($task.Success) { return [pscustomobject]@{ Kind = 'Timer'; Name = $task.Groups[1].Value.Trim() } }
    if ($text -match '(?i)timer') {
        $q = [regex]::Match($text, "'([^']+)'")
        $n = 'A wake timer'
        if ($q.Success) { $n = $q.Groups[1].Value }
        return [pscustomobject]@{ Kind = 'Timer'; Name = $n }
    }
    if ($text -match '(?i)power button|lid|sleep button') { return [pscustomobject]@{ Kind = 'User'; Name = $text } }
    $name = $text -replace '^(?i)device\s*-\s*', ''
    return [pscustomobject]@{ Kind = 'Device'; Name = $name.Trim() }
}

function Test-SdNightTime {
    # Midnight to 6 AM, when nobody is usually at the computer.
    param([Parameter(Mandatory)][datetime]$Time)
    return ($Time.Hour -ge 0 -and $Time.Hour -lt 6)
}

function Get-SdWakeSummary {
    # Groups wakes by source, counting the ones at night.
    param([object[]]$Events)
    $groups = @{}
    foreach ($e in @($Events)) {
        if (-not $e) { continue }
        $src = Get-SdWakeSource -Event $e
        $key = $src.Kind + '|' + $src.Name
        if (-not $groups.ContainsKey($key)) {
            $groups[$key] = [pscustomobject]@{ Kind = $src.Kind; Name = $src.Name; Total = 0; Night = 0; Last = $null }
        }
        $g = $groups[$key]
        $g.Total++
        if (Test-SdNightTime -Time $e.Time) { $g.Night++ }
        if (-not $g.Last -or $e.Time -gt $g.Last) { $g.Last = $e.Time }
    }
    return @($groups.Values | Sort-Object @{ Expression = 'Night'; Descending = $true }, @{ Expression = 'Total'; Descending = $true }, Name)
}

function Get-SdRequestExplanation {
    # Plain-English reason for a "something is keeping the PC awake" entry.
    param([Parameter(Mandatory)]$Request)
    $n = ([string]$Request.Name).ToLower()
    $r = ([string]$Request.Reason).ToLower()
    $browsers = 'chrome.exe', 'msedge.exe', 'firefox.exe', 'brave.exe', 'opera.exe', 'vivaldi.exe'
    if ($r -match 'audio stream') { return 'Sound is playing, or an app is holding the speakers or microphone open (a paused video tab, a music app, a voice chat app).' }
    if ($browsers -contains $n -and $r -match 'webrtc') { return 'A browser tab is in a call or is using the camera or microphone (Meet, Zoom in the browser, Discord).' }
    if ($browsers -contains $n -and $r -match 'video|wake lock|playing|media') { return 'A browser tab is playing a video or asked to keep the screen on.' }
    if ($browsers -contains $n) { return 'A browser tab asked Windows to stay awake.' }
    if ($n -match 'wuauserv|usosvc|bits|trustedinstaller|tiworker|musnotif') { return 'Windows Update is working. Let it finish; this is normal and goes away by itself.' }
    if ($r -match 'legacy kernel caller') { return 'An older driver is keeping the PC awake. Game controllers, VPNs and some audio drivers do this.' }
    if ($n -match 'srvnet|lanmanserver' -or $r -match 'remote file|file share') { return 'Another device has a file open from a shared folder on this PC.' }
    if ($n -match 'termservice|rdp') { return 'Someone is connected with Remote Desktop.' }
    if ($n -match 'spotify|vlc|wmplayer|itunes|musicbee|foobar') { return 'A music or video player is keeping the PC awake while it plays.' }
    if ($n -match 'steam|epicgames|battle\.net|eadesktop|origin') { return 'A game launcher is downloading or updating and keeps the PC awake until it finishes.' }
    if ($n -match 'discord|teams|zoom|slack|skype') { return 'A chat or call app is keeping the PC awake.' }
    if ($n -match 'onedrive|dropbox|googledrive|backup') { return 'A sync or backup app is keeping the PC awake while it copies files.' }
    $why = ''
    if ($Request.Reason) { $why = (' Its reason: "{0}".' -f $Request.Reason) }
    return ('{0} asked Windows not to sleep.{1}' -f $Request.Name, $why)
}

function Test-SdProtectedRequest {
    # Never offer to override these: they finish by themselves and matter.
    param([Parameter(Mandatory)]$Request)
    $n = ([string]$Request.Name).ToLower()
    return ($n -match 'wuauserv|usosvc|bits|trustedinstaller|tiworker|musnotif|srvnet|lanmanserver|termservice')
}

function Format-SdDuration {
    param([int64]$Seconds)
    if ($Seconds -le 0) { return 'never' }
    if ($Seconds % 3600 -eq 0) { $h = $Seconds / 3600; if ($h -eq 1) { return '1 hour' } return ('{0} hours' -f $h) }
    if ($Seconds % 60 -eq 0) { $m = $Seconds / 60; if ($m -eq 1) { return '1 minute' } return ('{0} minutes' -f $m) }
    return ('{0} seconds' -f $Seconds)
}
