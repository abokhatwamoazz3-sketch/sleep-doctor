# Profiles.ps1
# Made-up PCs used by the tests. No real people, devices or serial numbers.

function New-SdSettings {
    # -Values @{ SleepAfter = @(1800, 900); LidAction = @(1, 0) } -> fake settings table
    param([hashtable]$Values)
    $map = @{
        SleepAfter = $script:SdSub.Sleep; HibernateAfter = $script:SdSub.Sleep; WakeTimers = $script:SdSub.Sleep
        LidAction = $script:SdSub.Buttons; MediaSharing = $script:SdSub.Media
    }
    $out = @{}
    foreach ($k in $Values.Keys) {
        $out[$map[$k] + '|' + $script:SdSetting[$k]] = @{ Ac = $Values[$k][0]; Dc = $Values[$k][1] }
    }
    return $out
}

function New-SdWake {
    param([string]$When, [string]$Source, [string]$Message = '')
    return [pscustomobject]@{ Time = [datetime]$When; SourceText = $Source; SourceType = ''; Message = $Message }
}

function Get-SdProfile {
    param([Parameter(Mandatory)][string]$Name)
    switch ($Name) {
        'healthy-laptop' {
            return @{
                Settings = (New-SdSettings @{ SleepAfter = @(1800, 600); HibernateAfter = @(0, 10800); WakeTimers = @(2, 0); LidAction = @(1, 1); MediaSharing = @(0, 0) })
                Reg = @{ ($script:SdMaintenanceKey + '|WakeUp') = 0 }
                Armed = @('HID Keyboard Device')
                RequestLines = @('DISPLAY:', 'None.', '', 'SYSTEM:', 'None.', '', 'AWAYMODE:', 'None.', '', 'EXECUTION:', 'None.', '', 'PERFBOOST:', 'None.', '', 'ACTIVELOCKSCREEN:', 'None.')
                WakeEvents = @((New-SdWake '2026-12-18T08:10:00' 'Power Button'))
            }
        }
        'bag-drain-laptop' {
            # Modern Standby laptop: lid does nothing on battery, never sleeps,
            # hibernation off.
            return @{
                Caps = [pscustomobject]@{ LidPresent = $true; S3 = $false; S4 = $false; ModernStandby = $true; HiberFilePresent = $false; HasBattery = $true }
                Settings = (New-SdSettings @{ SleepAfter = @(0, 0); HibernateAfter = @(0, 0); WakeTimers = @(1, 1); LidAction = @(0, 0); MediaSharing = @(0, 0) })
                Armed = @()
                RequestLines = @('DISPLAY:', 'None.', '', 'SYSTEM:', 'None.')
            }
        }
        'desktop-night-wakes' {
            return @{
                Caps = [pscustomobject]@{ LidPresent = $false; S3 = $true; S4 = $true; ModernStandby = $false; HiberFilePresent = $true; HasBattery = $false }
                Settings = (New-SdSettings @{ SleepAfter = @(1800, 1800); HibernateAfter = @(0, 0); WakeTimers = @(1, 1); MediaSharing = @(1, 1) })
                Armed = @('HID-compliant mouse', 'HID Keyboard Device', 'Realtek PCIe GbE Family Controller')
                Tasks = @(
                    @{ Path = '\Microsoft\Windows\UpdateOrchestrator\'; Name = 'Universal Orchestrator Start'; Author = 'Microsoft Corporation' },
                    @{ Path = '\'; Name = 'ExampleUpdaterTaskMachineCore'; Author = 'Example Software' },
                    @{ Path = '\Microsoft\Windows\Media Center\'; Name = 'mcupdate'; Author = 'Microsoft Corporation' }
                )
                WakeEvents = @(
                    (New-SdWake '2026-12-14T03:02:11' "Timer - Windows will execute 'NT TASK\Microsoft\Windows\UpdateOrchestrator\Universal Orchestrator Start' scheduled task that requested waking the computer."),
                    (New-SdWake '2026-12-15T03:01:40' "Timer - Windows will execute 'NT TASK\Microsoft\Windows\UpdateOrchestrator\Universal Orchestrator Start' scheduled task that requested waking the computer."),
                    (New-SdWake '2026-12-16T01:45:00' 'Device -HID-compliant mouse'),
                    (New-SdWake '2026-12-16T02:30:00' 'Device -HID-compliant mouse'),
                    (New-SdWake '2026-12-16T09:00:00' 'Device -HID Keyboard Device'),
                    (New-SdWake '2026-12-17T04:20:00' ''  "The system has returned from a low power state.`r`n`r`nWake Source: Unknown")
                )
                RequestLines = @(
                    'DISPLAY:',
                    '[PROCESS] \Device\HarddiskVolume3\Program Files\Google\Chrome\Application\chrome.exe',
                    'Video Wake Lock',
                    '',
                    'SYSTEM:',
                    '[DRIVER] Realtek High Definition Audio (HDAUDIO\FUNC_01&VEN_10EC&DEV_0256&SUBSYS_00000000&REV_1000\4&0000000&0&0001)',
                    'An audio stream is currently in use.',
                    '[PROCESS] \Device\HarddiskVolume3\Program Files\Google\Chrome\Application\chrome.exe',
                    'Video Wake Lock',
                    '',
                    'AWAYMODE:',
                    'None.',
                    '',
                    'EXECUTION:',
                    '[SERVICE] \Device\HarddiskVolume3\Windows\System32\svchost.exe (wuauserv)',
                    'Windows Update is installing updates',
                    '[PROCESS] \Device\HarddiskVolume3\Program Files\ExampleSync\examplesync.exe',
                    'Syncing',
                    '',
                    'PERFBOOST:',
                    'None.'
                )
            }
        }
    }
    throw "Unknown profile $Name"
}
