<#
.SYNOPSIS
  sleep-doctor: finds out why a Windows PC will not sleep, wakes up by itself,
  or drains its battery while asleep, and fixes it with changes you can undo.

.EXAMPLE
  .\sleepdoc.ps1             # menu
  .\sleepdoc.ps1 scan        # look only, change nothing
  .\sleepdoc.ps1 fix         # choose fixes
  .\sleepdoc.ps1 fix -Yes    # apply every Recommended fix with the suggested choices
  .\sleepdoc.ps1 history     # wake-ups per cause, before and after your fixes
  .\sleepdoc.ps1 study       # open Windows' Sleep Study (battery drain in sleep)
  .\sleepdoc.ps1 undo -All   # put every change back
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][ValidateSet('menu', 'scan', 'fix', 'undo', 'history', 'study', 'help')][string]$Command = 'menu',
    [string[]]$Only,
    [switch]$Yes,
    [switch]$IncludeOptional,
    [switch]$All,
    [int]$Days = 14,
    [switch]$NoElevate,
    [switch]$PauseAtEnd,
    [string]$DataDir
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'src\Platform.ps1')
. (Join-Path $PSScriptRoot 'src\Parse.ps1')
. (Join-Path $PSScriptRoot 'src\Core.ps1')
. (Join-Path $PSScriptRoot 'src\Ui.ps1')
foreach ($checkFile in Get-SdCheckFiles (Join-Path $PSScriptRoot 'checks')) { . $checkFile }
if ($DataDir) { $script:SdDataDir = $DataDir }

if ($Command -eq 'help') { Get-Help $PSCommandPath -Detailed; return }

# Seeing what keeps the PC awake and changing power settings need administrator rights.
if (-not $NoElevate -and -not (Test-SdAdmin)) {
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $PSCommandPath), $Command, '-PauseAtEnd', '-Days', $Days)
    foreach ($p in 'Yes', 'IncludeOptional', 'All') { if ((Get-Variable $p -ValueOnly)) { $argList += "-$p" } }
    if ($Only) { $argList += '-Only'; $argList += ($Only -join ',') }
    if ($DataDir) { $argList += '-DataDir'; $argList += ('"{0}"' -f $DataDir) }
    try {
        Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argList | Out-Null
        Write-Host 'Continuing in the administrator window.'
        return
    } catch {
        Write-Host 'Administrator rights were not given; running with limited checks.' -ForegroundColor Yellow
    }
}

$logDir = Join-Path (Get-SdDataDir) 'logs'
if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
try { Start-Transcript -Path (Join-Path $logDir ((Get-Date).ToString('yyyyMMdd-HHmmss') + "-$Command.log")) | Out-Null } catch { }

try {
    function Get-FactsOnce {
        if (-not $script:factsCache) { Write-Host 'Reading this PC...' -ForegroundColor DarkGray; $script:factsCache = Get-SdFacts -Days $Days }
        return $script:factsCache
    }
    switch ($Command) {
        'scan' {
            $f = Get-FactsOnce
            Show-SdFacts $f
            [void](Show-SdScan -Results (Invoke-SdChecks -Facts $f -Only $Only))
            Write-SdLine ''
            Write-SdLine 'Nothing was changed. Run "fix" to choose what to apply.' Cyan
        }
        'fix' { [void](Invoke-SdFixCommand -Facts (Get-FactsOnce) -Yes:$Yes -IncludeOptional:$IncludeOptional -Only $Only) }
        'undo' { [void](Invoke-SdUndoCommand -All:$All -Yes:$Yes) }
        'history' { Show-SdHistory (Get-FactsOnce) }
        'study' { Invoke-SdStudy }
        'menu' {
            while ($true) {
                Write-SdLine ''
                Write-SdLine 'sleep-doctor' Cyan
                Write-SdLine '  1. Scan: why this PC will not sleep or wakes up (changes nothing)'
                Write-SdLine '  2. Fix: choose what to change'
                Write-SdLine '  3. History: what woke the PC, before and after fixes'
                Write-SdLine '  4. Sleep Study: battery drain while asleep (newer laptops)'
                Write-SdLine '  5. Undo: put changes back'
                Write-SdLine '  Q. Quit'
                $c = Read-Host 'Choose'
                switch -Regex ($c) {
                    '^\s*1' { $f = Get-FactsOnce; Show-SdFacts $f; [void](Show-SdScan -Results (Invoke-SdChecks -Facts $f)) }
                    '^\s*2' { [void](Invoke-SdFixCommand -Facts (Get-FactsOnce)); $script:factsCache = $null }
                    '^\s*3' { Show-SdHistory (Get-FactsOnce) }
                    '^\s*4' { Invoke-SdStudy }
                    '^\s*5' { [void](Invoke-SdUndoCommand); $script:factsCache = $null }
                    '^\s*[qQ]' { return }
                }
            }
        }
    }
} finally {
    try { Stop-Transcript | Out-Null } catch { }
    if ($PauseAtEnd) { Read-Host 'Press Enter to close' | Out-Null }
}
