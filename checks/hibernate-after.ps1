# Modern Standby laptops keep Wi-Fi and apps half awake while "asleep", so a
# laptop can lose a big part of its battery overnight in a bag. Hibernating
# after a couple of hours stops that drain completely.
Register-SdCheck @{
    Id       = 'hibernate-after'
    Name     = 'Hibernate after a while asleep on battery'
    Impact   = 'Big'
    Why      = 'In sleep, a laptop still uses some battery. Many newer laptops use "Modern Standby", which keeps Wi-Fi and some apps running and can drain several percent an hour. Hibernation saves everything to the drive and uses no battery, so switching to it after a few hours asleep stops the drain.'
    Tradeoff = 'Waking from hibernation takes a few seconds longer than from sleep. Hibernation needs a file on the C: drive about the size of half your memory (it is created if missing).'
    Test     = {
        param($Facts)
        if (-not $Facts.Caps.HasBattery) { return New-SdResult -Status NotApplicable -Summary 'This PC has no battery.' }
        if (-not $Facts.Caps.S4 -and $Facts.Caps.HiberFilePresent) { return New-SdResult -Status NotApplicable -Summary 'This PC cannot hibernate.' }
        $s = $Facts.Settings.HibernateAfter
        if (-not $s) { return New-SdResult -Status NotApplicable -Summary 'Windows does not show a "hibernate after" setting on this PC.' }
        if ($Facts.Caps.HiberFilePresent -and $s.Dc -gt 0) {
            return New-SdResult -Status Ok -Summary ('On battery, the laptop hibernates after {0} asleep.' -f (Format-SdDuration $s.Dc))
        }
        $why = 'it never switches to hibernation'
        if (-not $Facts.Caps.HiberFilePresent) { $why = 'hibernation is turned off' }
        if ($Facts.Caps.ModernStandby) {
            return New-SdResult -Status Recommended -Summary ('This laptop uses Modern Standby and {0}, so sleep in a bag can drain the battery.' -f $why)
        }
        return New-SdResult -Status Optional -Summary ('When asleep on battery, {0}. A few days asleep can empty the battery.' -f $why)
    }
    Apply    = {
        param($Facts, $Selected)
        $hours = 3
        if ($Facts.Caps.ModernStandby) { $hours = 2 }
        $hadFile = [bool]$Facts.Caps.HiberFilePresent
        if (-not $hadFile) { Set-SdHibernate -Enabled $true }
        $before = $Facts.Settings.HibernateAfter
        try {
            Set-SdPowerSetting -Scheme $Facts.Scheme -Sub $script:SdSub.Sleep -Setting $script:SdSetting.HibernateAfter -Dc ([int64]($hours * 3600))
        } catch {
            if (-not $hadFile) { Set-SdHibernate -Enabled $false }
            throw
        }
        return [pscustomobject]@{ Scheme = $Facts.Scheme; Dc = $before.Dc; HadHiberFile = $hadFile }
    }
    Undo     = {
        param($U)
        Set-SdPowerSetting -Scheme $U.Scheme -Sub $script:SdSub.Sleep -Setting $script:SdSetting.HibernateAfter -Dc ([int64]$U.Dc)
        if (-not $U.HadHiberFile) { Set-SdHibernate -Enabled $false }
    }
}
