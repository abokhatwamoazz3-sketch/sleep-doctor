# Platform.ps1
# Every call that touches the real machine goes through a function in this file.
# Tests replace these functions with fakes (tests/FakePlatform.ps1), so checks
# must never call powercfg, the registry, the event log or scheduled tasks directly.
# Keep this file ASCII only: Windows PowerShell 5.1 reads scripts as ANSI.

function Test-SdAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# ---------- powercfg ----------

function Invoke-SdPowercfg {
    # Runs powercfg.exe and returns its output lines plus the exit code.
    param([Parameter(Mandatory)][string[]]$Arguments)
    $out = & powercfg.exe @Arguments 2>&1
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Lines = @($out | ForEach-Object { [string]$_ }) }
}

function Get-SdActiveScheme {
    # powercfg /getactivescheme is localized, but the GUID in it is not.
    $r = Invoke-SdPowercfg -Arguments @('/getactivescheme')
    return ConvertFrom-SdSchemeLine -Lines $r.Lines
}

function Get-SdPowerSetting {
    # Returns @{ Ac = <int64>; Dc = <int64> } or $null when this PC does not have the setting.
    param([Parameter(Mandatory)][string]$Scheme, [Parameter(Mandatory)][string]$Sub, [Parameter(Mandatory)][string]$Setting)
    $r = Invoke-SdPowercfg -Arguments @('/query', $Scheme, $Sub, $Setting)
    if ($r.ExitCode -ne 0) { return $null }
    return ConvertFrom-SdPowercfgQuery -Lines $r.Lines
}

function Set-SdPowerSetting {
    # Pass -Ac and/or -Dc. A $null side is left alone.
    param(
        [Parameter(Mandatory)][string]$Scheme, [Parameter(Mandatory)][string]$Sub, [Parameter(Mandatory)][string]$Setting,
        [AllowNull()]$Ac = $null, [AllowNull()]$Dc = $null
    )
    if ($null -ne $Ac) {
        $r = Invoke-SdPowercfg -Arguments @('/setacvalueindex', $Scheme, $Sub, $Setting, [string][int64]$Ac)
        if ($r.ExitCode -ne 0) { throw ("powercfg could not change the plugged-in value: {0}" -f ($r.Lines -join ' ')) }
    }
    if ($null -ne $Dc) {
        $r = Invoke-SdPowercfg -Arguments @('/setdcvalueindex', $Scheme, $Sub, $Setting, [string][int64]$Dc)
        if ($r.ExitCode -ne 0) { throw ("powercfg could not change the battery value: {0}" -f ($r.Lines -join ' ')) }
    }
    # Re-applying the active plan makes the new values take effect now.
    $active = Get-SdActiveScheme
    if ($active -and $active -eq $Scheme) { [void](Invoke-SdPowercfg -Arguments @('/setactive', $Scheme)) }
}

function Get-SdSleepRequestLines {
    # What is stopping sleep right now. Needs administrator rights.
    $r = Invoke-SdPowercfg -Arguments @('/requests')
    if ($r.ExitCode -ne 0) { return $null }
    return $r.Lines
}

function Get-SdRequestOverrideLines {
    $r = Invoke-SdPowercfg -Arguments @('/requestsoverride')
    if ($r.ExitCode -ne 0) { return @() }
    return $r.Lines
}

function Set-SdRequestOverride {
    # An empty -Requests list removes the override for that name.
    param([Parameter(Mandatory)][ValidateSet('PROCESS', 'SERVICE', 'DRIVER')][string]$Kind, [Parameter(Mandatory)][string]$Name, [string[]]$Requests = @())
    $args2 = @('/requestsoverride', $Kind, $Name) + @($Requests)
    $r = Invoke-SdPowercfg -Arguments $args2
    if ($r.ExitCode -ne 0) { throw ("powercfg could not set the override for {0}: {1}" -f $Name, ($r.Lines -join ' ')) }
}

function Get-SdWakeArmedDevices {
    # Device names are not translated, so this works on every Windows language.
    $r = Invoke-SdPowercfg -Arguments @('/devicequery', 'wake_armed')
    if ($r.ExitCode -ne 0) { return @() }
    return @(ConvertFrom-SdDeviceList -Lines $r.Lines)
}

function Set-SdDeviceWake {
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][bool]$Enabled)
    $verb = '/devicedisablewake'
    if ($Enabled) { $verb = '/deviceenablewake' }
    $r = Invoke-SdPowercfg -Arguments @($verb, $Name)
    if ($r.ExitCode -ne 0) { throw ("powercfg could not change wake for {0}: {1}" -f $Name, ($r.Lines -join ' ')) }
}

function Set-SdHibernate {
    param([Parameter(Mandatory)][bool]$Enabled)
    $state = 'off'
    if ($Enabled) { $state = 'on' }
    $r = Invoke-SdPowercfg -Arguments @('/hibernate', $state)
    if ($r.ExitCode -ne 0) { throw ("powercfg could not turn hibernation {0}: {1}" -f $state, ($r.Lines -join ' ')) }
}

function Save-SdSleepStudy {
    # Writes Windows' own Sleep Study report (Modern Standby PCs) to an HTML file.
    param([Parameter(Mandatory)][string]$Path)
    $r = Invoke-SdPowercfg -Arguments @('/sleepstudy', '/output', $Path)
    return ($r.ExitCode -eq 0 -and (Test-Path -LiteralPath $Path))
}

# ---------- Hardware power capabilities (same on every Windows language) ----------

$script:SdCapsTypeLoaded = $false
function Get-SdCapabilities {
    # Reads SYSTEM_POWER_CAPABILITIES through CallNtPowerInformation.
    if (-not $script:SdCapsTypeLoaded) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class SdPowerCaps {
    [StructLayout(LayoutKind.Sequential)]
    public struct BATTERY_REPORTING_SCALE { public uint Granularity; public uint Capacity; }
    [StructLayout(LayoutKind.Sequential)]
    public struct SYSTEM_POWER_CAPABILITIES {
        public byte PowerButtonPresent, SleepButtonPresent, LidPresent, SystemS1, SystemS2, SystemS3, SystemS4, SystemS5;
        public byte HiberFilePresent, FullWake, VideoDimPresent, ApmPresent, UpsPresent, ThermalControl;
        public byte ProcessorThrottle, ProcessorMinThrottle, ProcessorMaxThrottle;
        public byte FastSystemS4, Hiberboot, WakeAlarmPresent, AoAc, DiskSpinDown, HiberFileType, AoAcConnectivitySupported;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 6)] public byte[] spare3;
        public byte SystemBatteriesPresent, BatteriesAreShortTerm;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 3)] public BATTERY_REPORTING_SCALE[] BatteryScale;
        public int AcOnLineWake, SoftLidWake, RtcWake, MinDeviceWakeState, DefaultLowLatencyWake;
    }
    [DllImport("powrprof.dll")]
    static extern uint CallNtPowerInformation(int level, IntPtr inBuf, uint inLen, out SYSTEM_POWER_CAPABILITIES outBuf, uint outLen);
    public static SYSTEM_POWER_CAPABILITIES Read() {
        SYSTEM_POWER_CAPABILITIES c;
        uint rc = CallNtPowerInformation(4, IntPtr.Zero, 0, out c, (uint)Marshal.SizeOf(typeof(SYSTEM_POWER_CAPABILITIES)));
        if (rc != 0) throw new Exception("CallNtPowerInformation failed: 0x" + rc.ToString("X"));
        return c;
    }
}
'@
        $script:SdCapsTypeLoaded = $true
    }
    $c = [SdPowerCaps]::Read()
    return [pscustomobject]@{
        LidPresent       = [bool]$c.LidPresent
        S3               = [bool]$c.SystemS3
        S4               = [bool]$c.SystemS4
        ModernStandby    = [bool]$c.AoAc
        HiberFilePresent = [bool]$c.HiberFilePresent
        HasBattery       = [bool]$c.SystemBatteriesPresent
    }
}

# ---------- Event log ----------

function Get-SdWakeEvents {
    # Every "the system has returned from a low power state" event, newest first.
    param([int]$Days = 14)
    $filter = @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Power-Troubleshooter'; Id = 1; StartTime = (Get-Date).AddDays(-$Days) }
    $events = @(Get-WinEvent -FilterHashtable $filter -ErrorAction SilentlyContinue)
    $out = @()
    foreach ($e in $events) {
        $data = @{}
        try {
            $x = [xml]$e.ToXml()
            foreach ($d in $x.Event.EventData.Data) { $data[[string]$d.Name] = [string]$d.'#text' }
        } catch { }
        $msg = ''
        try { $msg = [string]$e.Message } catch { }
        $out += [pscustomobject]@{
            Time       = $e.TimeCreated
            SourceText = [string]$data['WakeSourceText']
            SourceType = [string]$data['WakeSourceType']
            Message    = $msg
        }
    }
    return $out
}

# ---------- Scheduled tasks ----------

function Get-SdWakeTasks {
    # Enabled tasks that are allowed to wake the PC to run.
    $out = @()
    foreach ($t in @(Get-ScheduledTask -ErrorAction SilentlyContinue)) {
        if ($t.State -eq 'Disabled') { continue }
        if (-not $t.Settings -or -not $t.Settings.WakeToRun) { continue }
        $out += [pscustomobject]@{ Path = [string]$t.TaskPath; Name = [string]$t.TaskName; Author = [string]$t.Author }
    }
    return $out
}

function Set-SdTaskWake {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][bool]$WakeToRun)
    $t = Get-ScheduledTask -TaskPath $Path -TaskName $Name -ErrorAction Stop
    $t.Settings.WakeToRun = $WakeToRun
    [void](Set-ScheduledTask -InputObject $t -ErrorAction Stop)
}

# ---------- Registry ----------

function Get-SdRegValue {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Name)
    $result = [pscustomobject]@{ Exists = $false; Value = $null }
    if (-not (Test-Path -LiteralPath $Path)) { return $result }
    $key = Get-Item -LiteralPath $Path
    if ($key.GetValueNames() -notcontains $Name) { return $result }
    $result.Exists = $true
    $result.Value = $key.GetValue($Name)
    return $result
}

function Set-SdRegDword {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][int]$Value)
    if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType DWord -Force | Out-Null
}

function Remove-SdRegValue {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Name)
    if (Test-Path -LiteralPath $Path) { Remove-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue }
}

# ---------- Files ----------

function Get-SdDataDir {
    if ($script:SdDataDir) { return $script:SdDataDir }
    $base = $env:LOCALAPPDATA
    if (-not $base) { $base = [IO.Path]::GetTempPath() }
    return (Join-Path $base 'SleepDoctor')
}

function Get-SdNow { return (Get-Date) }
