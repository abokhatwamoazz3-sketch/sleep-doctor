# FakePlatform.ps1
# Replaces every function in src\Platform.ps1 with an in-memory fake, so the
# checks, fixes and undo can be tested on any OS. Reset-SdFake loads a profile.

function Reset-SdFake {
    param([Parameter(Mandatory)][hashtable]$Profile)
    $p = $Profile
    $script:Fake = @{
        Admin       = $true
        Scheme      = '381b4222-f694-41f0-9685-ff5bb260df2e'
        Caps        = [pscustomobject]@{ LidPresent = $true; S3 = $false; S4 = $true; ModernStandby = $true; HiberFilePresent = $true; HasBattery = $true }
        Settings    = @{}
        Hibernate   = $true
        WakeEvents  = @()
        Armed       = @()
        Tasks       = @()
        RequestLines = @()
        Overrides   = @()
        Reg         = @{}
        Calls       = New-Object System.Collections.ArrayList
        FailDevices = @()
        FailTasks   = @()
        FailSettings = @()
        FailHibernate = $false
    }
    foreach ($k in $p.Keys) {
        if ($k -eq 'Settings') { foreach ($s in $p.Settings.Keys) { $script:Fake.Settings[$s] = [pscustomobject]@{ Ac = $p.Settings[$s].Ac; Dc = $p.Settings[$s].Dc } } }
        else { $script:Fake[$k] = $p[$k] }
    }
    $c = $script:Fake.Caps
    $script:Fake.Caps = [pscustomobject]@{ LidPresent = $c.LidPresent; S3 = $c.S3; S4 = $c.S4; ModernStandby = $c.ModernStandby; HiberFilePresent = $c.HiberFilePresent; HasBattery = $c.HasBattery }
    # Hibernate follows the hiberfile flag unless the profile says otherwise.
    if (-not $p.ContainsKey('Hibernate')) { $script:Fake.Hibernate = [bool]$script:Fake.Caps.HiberFilePresent }
    $script:Fake.Tasks = @($script:Fake.Tasks | ForEach-Object { [pscustomobject]@{ Path = $_.Path; Name = $_.Name; Author = $_.Author; WakeToRun = $true } })
}

function Get-SdFakeState {
    # A plain snapshot used to check that "undo" restores everything.
    $settings = @{}
    foreach ($k in $script:Fake.Settings.Keys) { $settings[$k] = ('{0}/{1}' -f $script:Fake.Settings[$k].Ac, $script:Fake.Settings[$k].Dc) }
    $tasks = @($script:Fake.Tasks | ForEach-Object { '{0}{1}={2}' -f $_.Path, $_.Name, $_.WakeToRun })
    $reg = @{}
    foreach ($k in $script:Fake.Reg.Keys) { $reg[$k] = $script:Fake.Reg[$k] }
    $ovr = @($script:Fake.Overrides | ForEach-Object { '{0}:{1}:{2}' -f $_.Kind, $_.Name, ($_.Requests -join ' ') })
    $obj = [ordered]@{
        Settings = ($settings.GetEnumerator() | Sort-Object Name | ForEach-Object { $_.Name + '=' + $_.Value }) -join ';'
        Armed = (@($script:Fake.Armed | Sort-Object) -join ';')
        Tasks = ($tasks -join ';')
        Reg = ($reg.GetEnumerator() | Sort-Object Name | ForEach-Object { $_.Name + '=' + $_.Value }) -join ';'
        Overrides = ($ovr | Sort-Object) -join ';'
        Hibernate = $script:Fake.Hibernate
    }
    return ($obj.GetEnumerator() | ForEach-Object { $_.Key + ':' + $_.Value }) -join ' | '
}

function Get-SdFakeSettingKey { param($Sub, $Setting); return ($Sub + '|' + $Setting) }

function Test-SdAdmin { return [bool]$script:Fake.Admin }
function Get-SdActiveScheme { return $script:Fake.Scheme }

function Get-SdPowerSetting {
    param([string]$Scheme, [string]$Sub, [string]$Setting)
    $k = Get-SdFakeSettingKey $Sub $Setting
    if (-not $script:Fake.Settings.ContainsKey($k)) { return $null }
    $s = $script:Fake.Settings[$k]
    return [pscustomobject]@{ Ac = [int64]$s.Ac; Dc = [int64]$s.Dc }
}

function Set-SdPowerSetting {
    param([string]$Scheme, [string]$Sub, [string]$Setting, [AllowNull()]$Ac = $null, [AllowNull()]$Dc = $null)
    [void]$script:Fake.Calls.Add("set $Setting ac=$Ac dc=$Dc")
    $k = Get-SdFakeSettingKey $Sub $Setting
    if ($script:Fake.FailSettings -contains $Setting) { throw "powercfg refused $Setting" }
    if (-not $script:Fake.Settings.ContainsKey($k)) { throw "No such setting $k" }
    if ($null -ne $Ac) { $script:Fake.Settings[$k].Ac = [int64]$Ac }
    if ($null -ne $Dc) { $script:Fake.Settings[$k].Dc = [int64]$Dc }
}

function Get-SdSleepRequestLines {
    if (-not $script:Fake.Admin) { return $null }
    return $script:Fake.RequestLines
}

function Get-SdRequestOverrideLines {
    $lines = @()
    foreach ($kind in 'SERVICE', 'PROCESS', 'DRIVER') {
        $lines += "[$kind]"
        foreach ($o in @($script:Fake.Overrides | Where-Object { $_.Kind -eq $kind })) { $lines += ($o.Name + ' ' + ($o.Requests -join ' ')) }
        $lines += ''
    }
    return $lines
}

function Set-SdRequestOverride {
    param([string]$Kind, [string]$Name, [string[]]$Requests = @())
    [void]$script:Fake.Calls.Add("override $Kind $Name $($Requests -join ' ')")
    $script:Fake.Overrides = @($script:Fake.Overrides | Where-Object { -not ($_.Kind -eq $Kind -and $_.Name -eq $Name) })
    if (@($Requests).Count -gt 0) { $script:Fake.Overrides += [pscustomobject]@{ Kind = $Kind; Name = $Name; Requests = @($Requests) } }
}

function Get-SdWakeArmedDevices { return @($script:Fake.Armed) }

function Set-SdDeviceWake {
    param([string]$Name, [bool]$Enabled)
    if ($script:Fake.FailDevices -contains $Name) { throw "Access denied for $Name" }
    if ($Enabled) { if ($script:Fake.Armed -notcontains $Name) { $script:Fake.Armed = @($script:Fake.Armed) + $Name } }
    else { $script:Fake.Armed = @($script:Fake.Armed | Where-Object { $_ -ne $Name }) }
}

function Set-SdHibernate {
    param([bool]$Enabled)
    if ($script:Fake.FailHibernate) { throw 'Hibernation is blocked by policy' }
    $script:Fake.Hibernate = $Enabled
    $script:Fake.Caps.HiberFilePresent = $Enabled
}

function Save-SdSleepStudy { param([string]$Path); return $false }

function Get-SdCapabilities { return $script:Fake.Caps }

function Get-SdWakeEvents { param([int]$Days = 14); return @($script:Fake.WakeEvents) }

function Get-SdWakeTasks { return @($script:Fake.Tasks | Where-Object { $_.WakeToRun } | ForEach-Object { [pscustomobject]@{ Path = $_.Path; Name = $_.Name; Author = $_.Author } }) }

function Set-SdTaskWake {
    param([string]$Path, [string]$Name, [bool]$WakeToRun)
    if ($script:Fake.FailTasks -contains $Name) { throw 'Access is denied.' }
    $t = @($script:Fake.Tasks | Where-Object { $_.Path -eq $Path -and $_.Name -eq $Name })
    if ($t.Count -eq 0) { throw "No task $Path$Name" }
    $t[0].WakeToRun = $WakeToRun
}

function Get-SdRegValue {
    param([string]$Path, [string]$Name)
    $k = $Path + '|' + $Name
    if ($script:Fake.Reg.ContainsKey($k)) { return [pscustomobject]@{ Exists = $true; Value = $script:Fake.Reg[$k] } }
    return [pscustomobject]@{ Exists = $false; Value = $null }
}
function Set-SdRegDword { param([string]$Path, [string]$Name, [int]$Value); $script:Fake.Reg[$Path + '|' + $Name] = $Value }
function Remove-SdRegValue { param([string]$Path, [string]$Name); $script:Fake.Reg.Remove($Path + '|' + $Name) }

$script:FakeNow = [datetime]'2026-12-20T12:00:00'
function Get-SdNow { return $script:FakeNow }
