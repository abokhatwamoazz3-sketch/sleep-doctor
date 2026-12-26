# Power Options > Multimedia settings > When sharing media.
Register-SdCheck @{
    Id       = 'media-sharing'
    Name     = 'Allow sleep while media sharing is on'
    Impact   = 'Medium'
    Why      = 'The "When sharing media" power setting can be set to "Prevent idling to sleep". Then the PC never sleeps while another device (a TV, a console, a phone) could stream music or video from it.'
    Tradeoff = 'If you stream from this PC to a TV, the PC can now sleep during a long pause. Playback that is running keeps it awake as usual.'
    Test     = {
        param($Facts)
        $s = $Facts.Settings.MediaSharing
        if (-not $s) { return New-SdResult -Status NotApplicable -Summary 'Windows does not show the media sharing setting on this PC.' }
        $bad = @()
        if ($s.Ac -eq 1) { $bad += 'plugged in' }
        if ($Facts.Caps.HasBattery -and $s.Dc -eq 1) { $bad += 'on battery' }
        if ($bad.Count -eq 0) { return New-SdResult -Status Ok -Summary 'Media sharing does not stop the PC from sleeping.' }
        return New-SdResult -Status Recommended -Summary ('Media sharing is set to stop the PC from sleeping ({0}).' -f ($bad -join ', '))
    }
    Apply    = {
        param($Facts, $Selected)
        $s = $Facts.Settings.MediaSharing
        $ac = $null; $dc = $null
        if ($s.Ac -eq 1) { $ac = 0 }
        if ($Facts.Caps.HasBattery -and $s.Dc -eq 1) { $dc = 0 }
        if ($null -eq $ac -and $null -eq $dc) { return $null }
        Set-SdPowerSetting -Scheme $Facts.Scheme -Sub $script:SdSub.Media -Setting $script:SdSetting.MediaSharing -Ac $ac -Dc $dc
        $u = [ordered]@{ Scheme = $Facts.Scheme; Ac = $null; Dc = $null }
        if ($null -ne $ac) { $u.Ac = $s.Ac }
        if ($null -ne $dc) { $u.Dc = $s.Dc }
        return [pscustomobject]$u
    }
    Undo     = {
        param($U)
        $ac = $null; $dc = $null
        if ($null -ne $U.Ac) { $ac = [int64]$U.Ac }
        if ($null -ne $U.Dc) { $dc = [int64]$U.Dc }
        Set-SdPowerSetting -Scheme $U.Scheme -Sub $script:SdSub.Media -Setting $script:SdSetting.MediaSharing -Ac $ac -Dc $dc
    }
}
