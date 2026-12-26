# A laptop whose lid is set to "Do nothing" on battery stays fully awake in a
# bag: it gets hot and the battery is empty by the time you open it.
Register-SdCheck @{
    Id       = 'lid-action'
    Name     = 'Make closing the lid put the laptop to sleep (on battery)'
    Impact   = 'Big'
    Why      = 'When the lid action on battery is "Do nothing", closing the lid leaves the laptop fully on. In a bag it gets hot and drains the battery.'
    Tradeoff = 'If you close the lid on battery to keep music or a download going, it will now sleep instead. Plugged-in behavior is not changed.'
    Test     = {
        param($Facts)
        if (-not $Facts.Caps.LidPresent) { return New-SdResult -Status NotApplicable -Summary 'This PC has no lid.' }
        $s = $Facts.Settings.LidAction
        if (-not $s) { return New-SdResult -Status NotApplicable -Summary 'Windows does not show a lid setting on this PC.' }
        if ($s.Dc -eq 0) {
            return New-SdResult -Status Recommended -Summary 'Closing the lid on battery does nothing, so the laptop stays on in your bag.'
        }
        $names = @{ 0 = 'do nothing'; 1 = 'sleep'; 2 = 'hibernate'; 3 = 'shut down' }
        return New-SdResult -Status Ok -Summary ('Closing the lid on battery will {0}.' -f $names[[int]$s.Dc])
    }
    Apply    = {
        param($Facts, $Selected)
        $before = $Facts.Settings.LidAction
        Set-SdPowerSetting -Scheme $Facts.Scheme -Sub $script:SdSub.Buttons -Setting $script:SdSetting.LidAction -Dc 1
        return [pscustomobject]@{ Scheme = $Facts.Scheme; Dc = $before.Dc }
    }
    Undo     = {
        param($U)
        Set-SdPowerSetting -Scheme $U.Scheme -Sub $script:SdSub.Buttons -Setting $script:SdSetting.LidAction -Dc ([int64]$U.Dc)
    }
}
