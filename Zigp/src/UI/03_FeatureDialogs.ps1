# ==============================================================================
# UI 03: WORLD, ECONOMY, 2-BUILDER, REWARDS & ALLIANCE SETTINGS DIALOGS
# ==============================================================================
function Sync-ScoutCaveDialogUi([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    foreach ($it in $ctx.ScoutChips) { $it.Chip.IsActive = ($ctx.StepScouts.Value -eq $it.Val) }
    foreach ($it in $ctx.FallbackChips) { $it.Chip.IsActive = ($ctx.StepFallback.Value -eq $it.Val) }

    $anyCaveSel = ($ctx.CaveHigh.Checked -or $ctx.CaveMed.Checked -or $ctx.CaveLow.Checked)
    $ctx.ChipAll.IsActive = ($ctx.CaveHigh.Checked -and $ctx.CaveMed.Checked -and $ctx.CaveLow.Checked)
    $ctx.ChipHM.IsActive = ($ctx.CaveHigh.Checked -and $ctx.CaveMed.Checked -and (-not $ctx.CaveLow.Checked))
    $ctx.ChipHi.IsActive = ($ctx.CaveHigh.Checked -and (-not $ctx.CaveMed.Checked) -and (-not $ctx.CaveLow.Checked))
    $ctx.ChipOff.IsActive = (-not $anyCaveSel)

    foreach ($sm in $ctx.ScoutModeChips) {
        $sm.Chip.Enabled = $anyCaveSel
        $sm.Chip.IsActive = ($anyCaveSel -and ($ctx.SelScoutState.MaxScouts -eq $sm.Val))
    }

    if (-not $anyCaveSel) {
        $ctx.StatusHint.Text = U "\u0110ang t\u1eaft d\u00f2 Hang (0 l\u00ednh xu\u1ea5t tr\u1ea1i)  \u2022  Ch\u1ec9 nh\u1eadn Qu\u00e0 L\u00e0ng / Th\u01b0 r\u01b0\u01a1ng."
    }
    elseif ($ctx.SelScoutState.MaxScouts -le 0) {
        $ctx.StatusHint.Text = U "D\u00f9ng to\u00e0n b\u1ed9 Trinh s\u00e1t trong Tr\u1ea1i \u0111\u1ec3 \u01b0u ti\u00ean d\u00f2 Hang xong nhanh nh\u1ea5t."
    }
    else {
        $ctx.StatusHint.Text = (U "Gi\u1edbi h\u1ea1n t\u1ed1i \u0111a ") + "$($ctx.SelScoutState.MaxScouts) " + (U "l\u00ednh d\u00f2 Hang  \u2022  L\u00ednh d\u01b0 t\u1ef1 \u0111i D\u00f2 S\u01b0\u01a1ng (n\u1ebfu b\u1eadt) ho\u1eb7c ngh\u1ec9 \u01edf Tr\u1ea1i.")
    }
}

function Update-ScoutCaveDialogStatus([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $running = Get-RunningAccountProcesses
    if ($running.Count -eq 0) {
        $fTag = if ($ctx.FogEnable.Checked) { U "S\u01b0\u01a1ng ON" } else { U "S\u01b0\u01a1ng OFF" }
        $cTag = if ($ctx.CaveEnable.Checked) { "Hang ON" } else { "Hang OFF" }
        $ctx.StatusLabel.Text = (U "Tr\u1ea1ng th\u00e1i: Ch\u01b0a m\u1edf Game  \u2022  ") + $fTag + " / " + $cTag
        return
    }
    $parts = @()
    foreach ($acc in ($running.Keys | Sort-Object)) {
        $sv = Get-BoxScoutSaveState $acc
        $pct = if ($sv.LastExplorePct -ne "") { " ($($sv.LastExplorePct))" } else { "" }
        $parts += "${acc}: $($sv.ActiveScouts)/$($sv.RealScoutLimit)$pct | Hang $($sv.CaveInvestigated)/$($sv.CaveDiscovered), " + (U "L\u00e0ng ") + "$($sv.VilVisited)/$($sv.VilDiscovered)"
    }
    $ctx.StatusLabel.Text = ($parts -join "  |  ")
}

function Invoke-ScoutCaveDialogApply([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $ctx.StepScouts.CommitTypedText($false)
    $ctx.StepFallback.CommitTypedText($false)

    if ((-not $ctx.FogEnable.Checked) -and (-not $ctx.CaveEnable.Checked)) {
        $ctx.FogEnable.SetCheckedSilent($true)
    }
    if ($ctx.CaveEnable.Checked -and (-not $ctx.CaveHigh.Checked) -and (-not $ctx.CaveMed.Checked) -and (-not $ctx.CaveLow.Checked) -and (-not $ctx.ClaimVil.Checked) -and (-not $ctx.ClaimMail.Checked)) {
        $ctx.CaveHigh.SetCheckedSilent($true)
        $ctx.ClaimVil.SetCheckedSilent($true)
        Sync-ScoutCaveDialogUi $ctx
    }

    $script:ScoutConfig.Enabled = [bool]$ctx.FogEnable.Checked
    $script:ScoutConfig.MaximizeAllScouts = [bool]$ctx.MaxAllScouts.Checked
    $script:ScoutConfig.WaitReportCompletion = [bool]$ctx.WaitReportCompletion.Checked
    $script:ScoutConfig.MaxScoutsInCamp = [int]$ctx.StepScouts.Value
    $script:ScoutConfig.FallbackRecheckSeconds = [int]$ctx.StepFallback.Value
    [RoKWin32]::UseBackgroundInput = [bool]$ctx.BgMode.Checked

    $script:CaveConfig.Enabled = [bool]$ctx.CaveEnable.Checked
    $script:CaveConfig.CaveHigh = [bool]$ctx.CaveHigh.Checked
    $script:CaveConfig.CaveMed = [bool]$ctx.CaveMed.Checked
    $script:CaveConfig.CaveLow = [bool]$ctx.CaveLow.Checked
    $script:CaveConfig.ClaimVil = [bool]$ctx.ClaimVil.Checked
    $script:CaveConfig.ClaimMail = [bool]$ctx.ClaimMail.Checked
    $script:CaveConfig.MaxScouts = [int]$ctx.SelScoutState.MaxScouts

    Save-AutomationConfigsToDisk

    if ($null -ne $chkExploreFogCave -and $chkExploreFogCave.Checked -ne $ctx.Banner.MasterChecked) {
        $script:SyncingChecks = $true
        try { $chkExploreFogCave.Checked = $ctx.Banner.MasterChecked } finally { $script:SyncingChecks = $false }
    }
    if (Get-Command Update-LeftFuncCards -ErrorAction SilentlyContinue) {
        Update-LeftFuncCards
    }
    $masterOnSc = [bool]$ctx.Banner.MasterChecked
    if (Get-Command Invoke-ZigpFeatureFlagSync -ErrorAction SilentlyContinue) {
        Invoke-ZigpFeatureFlagSync -Feature "FogCave" -Enabled $masterOnSc -Control $form -SyncFallback {
            param($enFlag)
            Sync-AllBoxesAutoFogCaveSave ([bool]$enFlag)
        }
    } else {
        Sync-AllBoxesAutoFogCaveSave $masterOnSc
    }
}

function Invoke-ScoutCaveDialogReset([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $ctx.FogEnable.SetCheckedSilent($true)
    $ctx.CaveEnable.SetCheckedSilent($true)
    $ctx.MaxAllScouts.SetCheckedSilent($true)
    $ctx.WaitReportCompletion.SetCheckedSilent($true)
    $ctx.BgMode.SetCheckedSilent($true)
    $ctx.StepScouts.Value = 2
    $ctx.StepFallback.Value = 120
    $ctx.SelScoutState.MaxScouts = 0
    $ctx.CaveHigh.SetCheckedSilent($true)
    $ctx.CaveMed.SetCheckedSilent($true)
    $ctx.CaveLow.SetCheckedSilent($true)
    $ctx.ClaimVil.SetCheckedSilent($true)
    $ctx.ClaimMail.SetCheckedSilent($true)
    Sync-ScoutCaveDialogUi $ctx
    Update-ScoutCaveDialogStatus $ctx
}

function Invoke-ScoutCaveDialogRunNow([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $ctx.Banner.SetMasterCheckedSilent($true)
    Invoke-ScoutCaveDialogApply $ctx
    $runStepNow = {
        param($cArg)
        $running = Get-RunningAccountProcesses $false
        foreach ($acc in ($running.Keys | Sort-Object)) {
            if (Get-Command Invoke-ScoutFogCaveStepForBox -ErrorAction SilentlyContinue) {
                Invoke-ScoutFogCaveStepForBox $acc $true
            }
        }
        if ($cArg -and $cArg.Dialog -and (-not $cArg.Dialog.IsDisposed) -and $cArg.Dialog.Visible) {
            try { Update-ScoutCaveDialogStatus $cArg } catch {}
        }
        if (Test-Path function:Refresh-AllBoxesGrid) { Refresh-AllBoxesGrid }
    }
    if ((Get-Command Test-ZigpShouldRunSync -ErrorAction SilentlyContinue) -and (-not (Test-ZigpShouldRunSync)) -and (Get-Command Schedule-ZigpUiTimerOnce -ErrorAction SilentlyContinue)) {
        Schedule-ZigpUiTimerOnce "dlg_run_fogcave" 40 $runStepNow $ctx
    } else {
        & $runStepNow $ctx
    }
}

function Invoke-ScoutCaveDialogSave([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    Invoke-ScoutCaveDialogApply $ctx
    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
        $sumSc = if (Get-Command Get-ScoutCaveConfigSummaryText -ErrorAction SilentlyContinue) { Get-ScoutCaveConfigSummaryText } else { Get-CaveConfigSummaryText }
        Write-AppLog "DO_SUONG" ((U "\u0110\u00e3 l\u01b0u c\u00e0i \u0111\u1eb7t [D\u00f2 S\u01b0\u01a1ng & D\u00f2 Hang]: ") + $sumSc)
    }
    $ctx.Dialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ctx.Dialog.Close()
}

function Show-ScoutCaveConfigDialog {
    param([switch]$TestNoShow)

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "C\u00e0i \u0111\u1eb7t D\u00f2 S\u01b0\u01a1ng & D\u00f2 Hang") 540 548

    $banner = New-FeatureBanner $dlg 16 10 508 "" `
    (U "D\u00f2 S\u01b0\u01a1ng & D\u00f2 Hang (Trinh S\u00e1t)") `
    (U "T\u1ef1 \u0111i\u1ec1u Trinh s\u00e1t m\u1edf S\u01b0\u01a1ng m\u00f9 tr\u1ef1c ti\u1ebfp, d\u00f2 Hang b\u00ed \u1ea9n, gom Qu\u00e0 L\u00e0ng & Th\u01b0 r\u01b0\u01a1ng ng\u1ea7m 100%.") `
        "scout" $null $chkExploreFogCave

    # --- Section 1: Direct Fog Scouting ---
    [void](New-UiSectionHeader $dlg (U "1. D\u00f2 S\u01b0\u01a1ng Tr\u1ef1c Ti\u1ebfp") 16 66 508)
    $initFogEn = if ($script:ScoutConfig -and $null -ne $script:ScoutConfig.Enabled) { [bool]$script:ScoutConfig.Enabled } else { $true }
    $cFogEnable = New-UiToggleCard $dlg 12  88  252 28 (U "B\u1eadt Auto D\u00f2 S\u01b0\u01a1ng") "" $null $initFogEn
    $cardBgMode = New-UiToggleCard $dlg 272 88  256 28 (U "Ch\u1ea1y n\u1ec1n (kh\u00f4ng chi\u1ebfm chu\u1ed9t)") "" $null ([bool][RoKWin32]::UseBackgroundInput)
    $cardMaxAll = New-UiToggleCard $dlg 12  120 252 28 (U "D\u00f9ng t\u1ed1i \u0111a Trinh s\u00e1t r\u1ea3nh") "" $null ([bool]$script:ScoutConfig.MaximizeAllScouts)
    $cardWaitRep = New-UiToggleCard $dlg 272 120 256 28 (U "\u0110\u1ee3i b\u00e1o c\u00e1o xong m\u1edbi g\u00e1n m\u1edbi") "" $null ([bool]$script:ScoutConfig.WaitReportCompletion)

    $lMaxS = New-Object System.Windows.Forms.Label
    $lMaxS.Text = U "S\u1ed1 Trinh s\u00e1t t\u1ed1i \u0111a:"
    $lMaxS.UseMnemonic = $false
    $lMaxS.ForeColor = $script:UiTextSub
    $lMaxS.Location = New-Object System.Drawing.Point(16, 158)
    $lMaxS.Size = New-Object System.Drawing.Size(142, 20)
    $dlg.Controls.Add($lMaxS)

    $initMaxScInCamp = if ($script:ScoutConfig -and $null -ne $script:ScoutConfig.MaxScoutsInCamp) { [Math]::Max(1, [Math]::Min(3, [int]$script:ScoutConfig.MaxScoutsInCamp)) } else { 2 }
    $stepScouts = New-UiStepper $dlg 162 154 104 26 1 3 1 $initMaxScInCamp ""
    $scChips = @()
    $cx = 274
    foreach ($n in @(1, 2, 3)) {
        $ch = New-UiChip $dlg "$n" $cx 155 46 24
        $ch.Tag = $n
        $ch.Add_Click({
                param($s, $e)
                $c = $s.FindForm().Tag
                $c.StepScouts.Value = [int]$s.Tag
                Sync-ScoutCaveDialogUi $c
            })
        $scChips += @{ Val = $n; Chip = $ch }
        $cx += 52
    }

    $lFb = New-Object System.Windows.Forms.Label
    $lFb.Text = U "Qu\u00e9t l\u1ea1i d\u1ef1 ph\u00f2ng:"
    $lFb.UseMnemonic = $false
    $lFb.ForeColor = $script:UiTextSub
    $lFb.Location = New-Object System.Drawing.Point(16, 190)
    $lFb.Size = New-Object System.Drawing.Size(142, 20)
    $dlg.Controls.Add($lFb)

    $initFbSec = if ($script:ScoutConfig -and $null -ne $script:ScoutConfig.FallbackRecheckSeconds) { [Math]::Max(30, [Math]::Min(900, [int]$script:ScoutConfig.FallbackRecheckSeconds)) } else { 120 }
    $stepFallback = New-UiStepper $dlg 162 186 104 26 30 900 30 $initFbSec "s"
    $fbChips = @()
    $fx = 274
    foreach ($sec in @(60, 120, 180, 300)) {
        $ch = New-UiChip $dlg "${sec}s" $fx 187 56 24
        $ch.Tag = $sec
        $ch.Add_Click({
                param($s, $e)
                $c = $s.FindForm().Tag
                $c.StepFallback.Value = [int]$s.Tag
                Sync-ScoutCaveDialogUi $c
            })
        $fbChips += @{ Val = $sec; Chip = $ch }
        $fx += 62
    }

    # --- Section 2: Mysterious Caves & Tribal Villages ---
    [void](New-UiSectionHeader $dlg (U "2. D\u00f2 Hang B\u00ed \u1ea8n & Qu\u00e0 L\u00e0ng") 16 222 508)
    $initCaveEn = if ($script:CaveConfig -and $null -ne $script:CaveConfig.Enabled) { [bool]$script:CaveConfig.Enabled } else { $true }
    $cCaveEnable = New-UiToggleCard $dlg 12 244 516 28 (U "B\u1eadt Auto D\u00f2 Hang & Qu\u00e0 L\u00e0ng") "" $null $initCaveEn

    $lblScCap = New-Object System.Windows.Forms.Label
    $lblScCap.Text = U "S\u1ed1 l\u00ednh d\u00f2 hang:"
    $lblScCap.UseMnemonic = $false
    $lblScCap.ForeColor = $script:UiTextSub
    $lblScCap.Location = New-Object System.Drawing.Point(16, 281)
    $lblScCap.Size = New-Object System.Drawing.Size(114, 20)
    $dlg.Controls.Add($lblScCap)

    $initMaxSc = if ($null -ne $script:CaveConfig.MaxScouts -and [int]$script:CaveConfig.MaxScouts -ge 1 -and [int]$script:CaveConfig.MaxScouts -le 3) {
        [int]$script:CaveConfig.MaxScouts
    }
    else {
        0
    }
    $selScoutState = @{ MaxScouts = $initMaxSc }

    $scoutModeChips = @()
    $sx = 134
    foreach ($opt in @(
            @{ Val = 1; Label = (U "1 l\u00ednh"); W = 90 },
            @{ Val = 2; Label = (U "2 l\u00ednh"); W = 90 },
            @{ Val = 3; Label = (U "3 l\u00ednh"); W = 90 },
            @{ Val = 0; Label = (U "T\u1ed1i \u0111a"); W = 104 }
        )) {
        $ch = New-UiChip $dlg $opt.Label $sx 278 $opt.W 25
        $ch.Tag = [int]$opt.Val
        $ch.Add_Click({
                param($s, $e)
                $c = $s.FindForm().Tag
                $c.SelScoutState.MaxScouts = [int]$s.Tag
                Sync-ScoutCaveDialogUi $c
            })
        $scoutModeChips += @{ Val = [int]$opt.Val; Chip = $ch }
        $sx += ($opt.W + 6)
    }

    $lblScoutHint = New-Object System.Windows.Forms.Label
    $lblScoutHint.UseMnemonic = $false
    $lblScoutHint.ForeColor = $script:UiTextMuted
    $lblScoutHint.Font = New-Object System.Drawing.Font("Segoe UI", 8.0)
    $lblScoutHint.Location = New-Object System.Drawing.Point(16, 307)
    $lblScoutHint.Size = New-Object System.Drawing.Size(508, 18)
    $dlg.Controls.Add($lblScoutHint)

    $lblTierSub = New-Object System.Windows.Forms.Label
    $lblTierSub.Text = U "C\u1ea5p \u0111\u1ed9 Hang b\u00ed \u1ea9n c\u1ea7n d\u00f2:"
    $lblTierSub.UseMnemonic = $false
    $lblTierSub.ForeColor = $script:UiTextSub
    $lblTierSub.Location = New-Object System.Drawing.Point(16, 333)
    $lblTierSub.Size = New-Object System.Drawing.Size(210, 18)
    $dlg.Controls.Add($lblTierSub)

    $cChipAll = New-UiChip $dlg (U "T\u1ea5t c\u1ea3")   232 331 64 22
    $cChipHM = New-UiChip $dlg (U "Cao + V\u1eeba")     300 331 74 22
    $cChipHi = New-UiChip $dlg (U "Ch\u1ec9 Cao")       378 331 66 22
    $cChipOff = New-UiChip $dlg (U "T\u1eaft Hang")      448 331 76 22

    $cHigh = New-UiToggleCard $dlg 12  358 166 28 (U "Hang Cao")  "" "cave_high" ([bool]$script:CaveConfig.CaveHigh)
    $cMed = New-UiToggleCard $dlg 184 358 166 28 (U "Hang V\u1eeba") "" "cave_med"  ([bool]$script:CaveConfig.CaveMed)
    $cLow = New-UiToggleCard $dlg 356 358 168 28 (U "Hang Th\u1ea5p") "" "cave_low"  ([bool]$script:CaveConfig.CaveLow)

    $initVil = if ($null -ne $script:CaveConfig.ClaimVil) { [bool]$script:CaveConfig.ClaimVil }  else { $true }
    $initMail = if ($null -ne $script:CaveConfig.ClaimMail) { [bool]$script:CaveConfig.ClaimMail } else { $true }
    $cVil = New-UiToggleCard $dlg 12 392 516 28 (U "Nh\u1eadn h\u1ebft Qu\u00e0 L\u00e0ng b\u1ed9 l\u1ea1c (Gom nhanh 1 th\u1ec3 & th\u0103m l\u00e0ng \u0111\u00e3 m\u1edf s\u01b0\u01a1ng)") "" "gift"  $initVil
    $cMail = New-UiToggleCard $dlg 12 424 516 28 (U "T\u1ef1 nh\u1eadn Th\u01b0 R\u01b0\u01a1ng hang \u0111\u1ed9ng & B\u00e1o c\u00e1o th\u00e1m hi\u1ec3m v\u1ec1 T\u00fai \u0111\u1ed3")     "" "scout" $initMail

    $lblStatus = New-QuietStatusBar $dlg 16 462 508

    $btnRunNow = New-MinimalButton (U "Ch\u1ea1y ngay")    16  502 110 32 $false
    $btnReset = New-MinimalButton (U "M\u1eb7c \u0111\u1ecbnh") 132 502 96  32 $false
    $btnSave = New-MinimalButton (U "L\u01b0u")          342 502 98  32 $true
    $btnCancel = New-MinimalButton (U "\u0110\u00f3ng")    446 502 78  32 $false
    $dlg.Controls.AddRange(@($btnRunNow, $btnReset, $btnSave, $btnCancel))

    $ctx = @{
        Dialog               = $dlg
        Banner               = $banner
        FogEnable            = $cFogEnable
        CaveEnable           = $cCaveEnable
        BgMode               = $cardBgMode
        MaxAllScouts         = $cardMaxAll
        WaitReportCompletion = $cardWaitRep
        StepScouts           = $stepScouts
        StepFallback         = $stepFallback
        ScoutChips           = $scChips
        FallbackChips        = $fbChips
        SelScoutState        = $selScoutState
        ScoutModeChips       = $scoutModeChips
        StatusHint           = $lblScoutHint
        ChipAll              = $cChipAll
        ChipHM               = $cChipHM
        ChipHi               = $cChipHi
        ChipOff              = $cChipOff
        CaveHigh             = $cHigh
        CaveMed              = $cMed
        CaveLow              = $cLow
        ClaimVil             = $cVil
        ClaimMail            = $cMail
        StatusLabel          = $lblStatus
    }
    $dlg.Tag = $ctx

    $stepScouts.Add_ValueChanged({ param($s, $e) Sync-ScoutCaveDialogUi ($s.FindForm().Tag) })
    $stepFallback.Add_ValueChanged({ param($s, $e) Sync-ScoutCaveDialogUi ($s.FindForm().Tag) })
    foreach ($cc in @($cHigh, $cMed, $cLow, $cVil, $cMail)) {
        $cc.Add_CheckedChanged({ param($s, $e) Sync-ScoutCaveDialogUi ($s.FindForm().Tag) })
    }
    $cChipAll.Add_Click({
            param($s, $e)
            $c = $s.FindForm().Tag
            $c.CaveHigh.SetCheckedSilent($true); $c.CaveMed.SetCheckedSilent($true); $c.CaveLow.SetCheckedSilent($true)
            Sync-ScoutCaveDialogUi $c
        })
    $cChipHM.Add_Click({
            param($s, $e)
            $c = $s.FindForm().Tag
            $c.CaveHigh.SetCheckedSilent($true); $c.CaveMed.SetCheckedSilent($true); $c.CaveLow.SetCheckedSilent($false)
            Sync-ScoutCaveDialogUi $c
        })
    $cChipHi.Add_Click({
            param($s, $e)
            $c = $s.FindForm().Tag
            $c.CaveHigh.SetCheckedSilent($true); $c.CaveMed.SetCheckedSilent($false); $c.CaveLow.SetCheckedSilent($false)
            Sync-ScoutCaveDialogUi $c
        })
    $cChipOff.Add_Click({
            param($s, $e)
            $c = $s.FindForm().Tag
            $c.CaveHigh.SetCheckedSilent($false); $c.CaveMed.SetCheckedSilent($false); $c.CaveLow.SetCheckedSilent($false)
            if ((-not $c.ClaimVil.Checked) -and (-not $c.ClaimMail.Checked)) { $c.ClaimVil.SetCheckedSilent($true) }
            Sync-ScoutCaveDialogUi $c
        })

    Sync-ScoutCaveDialogUi $ctx
    Update-ScoutCaveDialogStatus $ctx
    if (-not $TestNoShow) {
        $fnRefresh = Get-Command Update-ScoutCaveDialogStatus -ErrorAction Stop
        [void](Attach-DialogAutoRefresh $dlg ({ & $fnRefresh $ctx }.GetNewClosure()) 2500)
    }

    $btnReset.Add_Click({ param($s, $e) Invoke-ScoutCaveDialogReset ($s.FindForm().Tag) })
    $btnRunNow.Add_Click({ param($s, $e) Invoke-ScoutCaveDialogRunNow ($s.FindForm().Tag) })
    $btnSave.Add_Click({ param($s, $e) Invoke-ScoutCaveDialogSave ($s.FindForm().Tag) })
    $btnCancel.Add_Click({ param($s, $e) $s.FindForm().Close() })

    if ($TestNoShow) {
        $fnSave = Get-Command Invoke-ScoutCaveDialogSave -ErrorAction Stop
        $fnReset = Get-Command Invoke-ScoutCaveDialogReset -ErrorAction Stop
        $fnRunNow = Get-Command Invoke-ScoutCaveDialogRunNow -ErrorAction Stop
        return @{
            Dialog       = $dlg
            Banner       = $banner
            Controls     = @{
                FogEnable              = $cFogEnable
                CaveEnable             = $cCaveEnable
                BgMode                 = $cardBgMode
                MaxAllScouts           = $cardMaxAll
                WaitReportCompletion   = $cardWaitRep
                MaxScoutsInCamp        = $stepScouts
                FallbackRecheckSeconds = $stepFallback
                CaveMaxScouts          = $selScoutState
                CaveHigh               = $cHigh
                CaveMed                = $cMed
                CaveLow                = $cLow
                ClaimVil               = $cVil
                ClaimMail              = $cMail
                StatusLabel            = $lblStatus
            }
            SaveButton   = $btnSave
            ResetButton  = $btnReset
            RunNowButton = $btnRunNow
            CancelButton = $btnCancel
            SaveAction   = ({ & $fnSave $ctx }.GetNewClosure())
            ResetAction  = ({ & $fnReset $ctx }.GetNewClosure())
            RunNowAction = ({ & $fnRunNow $ctx }.GetNewClosure())
        }
    }
    if ($form) { [void]$dlg.ShowDialog($form) } else { [void]$dlg.ShowDialog() }
}

function Show-ScoutConfigDialog {
    param([switch]$TestNoShow)
    return (Show-ScoutCaveConfigDialog -TestNoShow:$TestNoShow)
}

function Sync-FarmHarvestDialogUi([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
}

function Update-FarmHarvestDialogStatus([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
}

function Invoke-FarmHarvestDialogApply([hashtable]$ctx, [bool]$forceMasterOn = $false) {
    if ($null -eq $ctx) { return }
    $ctx.MaxDistKm.CommitTypedText($false)
    $ctx.MinRssRemain.CommitTypedText($false)

    if ((-not $ctx.FarmEnable.Checked) -and (-not $ctx.HarvestEnable.Checked)) {
        $ctx.FarmEnable.Checked = $true
    }
    if ($ctx.FarmEnable.Checked -and (-not $ctx.FarmFood.Checked) -and (-not $ctx.FarmWood.Checked) -and (-not $ctx.FarmStone.Checked) -and (-not $ctx.FarmGold.Checked)) {
        $ctx.FarmFood.Checked = $true
    }

    $script:FarmConfig.Enabled = [bool]$ctx.FarmEnable.Checked
    $script:FarmConfig.FarmFood = [bool]$ctx.FarmFood.Checked
    $script:FarmConfig.FarmWood = [bool]$ctx.FarmWood.Checked
    $script:FarmConfig.FarmStone = [bool]$ctx.FarmStone.Checked
    $script:FarmConfig.FarmGold = [bool]$ctx.FarmGold.Checked
    $script:FarmConfig.FarmAllianceRss = if ($ctx.ContainsKey("FarmAllianceRss") -and $null -ne $ctx.FarmAllianceRss) { [bool]$ctx.FarmAllianceRss.Checked } else { $true }
    $script:FarmConfig.TerritoryMode = if ($ctx.ModeTerritory.Checked) { 2 } else { 1 }
    $script:FarmConfig.MaxDistKm = [int]$ctx.MaxDistKm.Value
    $script:FarmConfig.MinRssRemain = [int]$ctx.MinRssRemain.Value

    $script:HarvestConfig.Enabled = [bool]$ctx.HarvestEnable.Checked
    $script:HarvestConfig.HarvestFood = [bool]$ctx.FarmFood.Checked
    $script:HarvestConfig.HarvestWood = [bool]$ctx.FarmWood.Checked
    $script:HarvestConfig.HarvestStone = [bool]$ctx.FarmStone.Checked
    $script:HarvestConfig.HarvestGold = [bool]$ctx.FarmGold.Checked

    Save-AutomationConfigsToDisk

    $masterOn = if ($forceMasterOn) { $true } elseif ($null -ne $chkAutoFarm) { [bool]$chkAutoFarm.Checked } else { $true }
    if ($null -ne $chkAutoFarm -and $chkAutoFarm.Checked -ne $masterOn) {
        $script:SyncingChecks = $true
        try { $chkAutoFarm.Checked = $masterOn } finally { $script:SyncingChecks = $false }
    }
    if (Get-Command Update-LeftFuncCards -ErrorAction SilentlyContinue) {
        Update-LeftFuncCards
    }
    if (Get-Command Invoke-ZigpFeatureFlagSync -ErrorAction SilentlyContinue) {
        Invoke-ZigpFeatureFlagSync -Feature "FarmHarvest" -Enabled $masterOn -Control $form -SyncFallback {
            param($enFlag)
            Sync-AllBoxesAutoFarmHarvestSave ([bool]$enFlag)
        }
    } else {
        Sync-AllBoxesAutoFarmHarvestSave $masterOn
    }
}

function Invoke-FarmHarvestDialogReset([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $ctx.FarmEnable.Checked = $true
    $ctx.HarvestEnable.Checked = $true
    $ctx.FarmFood.Checked = $true; $ctx.FarmWood.Checked = $true
    $ctx.FarmStone.Checked = $true; $ctx.FarmGold.Checked = $true
    if ($ctx.ContainsKey("FarmAllianceRss") -and $null -ne $ctx.FarmAllianceRss) { $ctx.FarmAllianceRss.Checked = $true }
    $ctx.ModeTerritory.Checked = $false
    $ctx.MaxDistKm.Value = 50
    $ctx.MinRssRemain.Value = 100
}

function Invoke-FarmHarvestDialogRunNow([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    Invoke-FarmHarvestDialogApply $ctx $true
    $runStepNow = {
        $running = Get-RunningAccountProcesses $false
        foreach ($acc in ($running.Keys | Sort-Object)) {
            if (Get-Command Invoke-AutoFarmHarvestStepForBox -ErrorAction SilentlyContinue) {
                Invoke-AutoFarmHarvestStepForBox $acc $true
            }
        }
        if (Get-Command Refresh-AllBoxesGrid -ErrorAction SilentlyContinue) { Refresh-AllBoxesGrid }
    }
    if ((Get-Command Test-ZigpShouldRunSync -ErrorAction SilentlyContinue) -and (-not (Test-ZigpShouldRunSync)) -and (Get-Command Schedule-ZigpUiTimerOnce -ErrorAction SilentlyContinue)) {
        Schedule-ZigpUiTimerOnce "dlg_run_farm" 40 $runStepNow
    } else {
        & $runStepNow
    }
}

function Invoke-FarmHarvestDialogSave([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    Invoke-FarmHarvestDialogApply $ctx $false
    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
        $sumFh = if (Get-Command Get-FarmHarvestConfigSummaryText -ErrorAction SilentlyContinue) { Get-FarmHarvestConfigSummaryText } else { Get-FarmConfigSummaryText }
        Write-AppLog "FARM_RSS" ((U "\u0110\u00e3 l\u01b0u c\u00e0i \u0111\u1eb7t [Auto \u0110i Farm & Thu Ho\u1ea1ch]: ") + $sumFh)
    }
    $ctx.Dialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ctx.Dialog.Close()
}

function Show-FarmConfigDialog {
    param([switch]$TestNoShow)

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "C\u1ea5u h\u00ecnh khai th\u00e1c t\u00e0i nguy\u00ean") 512 246

    $emeraldCol = [System.Drawing.Color]::FromArgb(16, 185, 129)
    $cardBg     = [System.Drawing.Color]::FromArgb(18, 23, 34)
    $txtCol     = [System.Drawing.Color]::FromArgb(236, 241, 249)

    $pnlBox = New-Object System.Windows.Forms.Panel
    $pnlBox.Location = New-Object System.Drawing.Point(14, 10)
    $pnlBox.Size = New-Object System.Drawing.Size(484, 180)
    $pnlBox.BackColor = $cardBg
    $pnlBox.BorderStyle = "FixedSingle"
    $dlg.Controls.Add($pnlBox)

    $newFarmRow = {
        param([int]$x, [int]$y, [int]$w, [string]$title, [string]$iconKey, [bool]$checked, [string]$accTag)
        $r = New-UiToggleCard $pnlBox $x $y $w 28 $title "" $iconKey $checked $emeraldCol
        $r.BackColor = $cardBg
        if ($accTag) { $r.AccessibleName = $accTag }
        return $r
    }

    $lblTypes = New-Object System.Windows.Forms.Label
    $lblTypes.Text = U "Lo\u1ea1i RSS:"
    $lblTypes.UseMnemonic = $false
    $lblTypes.ForeColor = $txtCol
    $lblTypes.Location = New-Object System.Drawing.Point(12, 14)
    $lblTypes.Size = New-Object System.Drawing.Size(72, 24)
    $lblTypes.TextAlign = "MiddleLeft"
    $pnlBox.Controls.Add($lblTypes)

    $cFood  = & $newFarmRow 88  12 62 "" "food"  ([bool]$script:FarmConfig.FarmFood)  "FarmFood"
    $cWood  = & $newFarmRow 156 12 62 "" "wood"  ([bool]$script:FarmConfig.FarmWood)  "FarmWood"
    $cStone = & $newFarmRow 224 12 62 "" "stone" ([bool]$script:FarmConfig.FarmStone) "FarmStone"
    $cGold  = & $newFarmRow 292 12 62 "" "gold"  ([bool]$script:FarmConfig.FarmGold)  "FarmGold"

    $initFarmEn = if ($script:FarmConfig -and $null -ne $script:FarmConfig.Enabled) { [bool]$script:FarmConfig.Enabled } else { $true }
    $initHarvEn = if ($script:HarvestConfig -and $null -ne $script:HarvestConfig.Enabled) { [bool]$script:HarvestConfig.Enabled } else { $true }
    $initFarmAlliance = if ($script:FarmConfig -and $null -ne $script:FarmConfig.FarmAllianceRss) { [bool]$script:FarmConfig.FarmAllianceRss } else { $true }
    $cFarmEnable   = & $newFarmRow 12  48 196 (U "Auto \u0110i Farm")       "buff_gather" $initFarmEn ""
    $cHarvEnable   = & $newFarmRow 218 48 210 (U "Auto Thu ho\u1ea1ch")     "harvest"     $initHarvEn ""
    $cModeTerr     = & $newFarmRow 12  82 224 (U "Ko Farm RSS LM kh\u00e1c") "buff_shield" ($script:FarmConfig.TerritoryMode -eq 2) ""
    $cFarmAlliance = & $newFarmRow 244 82 228 (U "Farm RSS Li\u00ean minh") "alliance"    $initFarmAlliance "FarmAllianceRss"

    $initMaxKm  = if ($null -ne $script:FarmConfig.MaxDistKm -and [int]$script:FarmConfig.MaxDistKm -gt 0) { [Math]::Min(2000, [Math]::Max(1, [int]$script:FarmConfig.MaxDistKm)) } else { 50 }
    $initMinRss = if ($null -ne $script:FarmConfig.MinRssRemain -and [int]$script:FarmConfig.MinRssRemain -ge 0) { [Math]::Min(10000000, [Math]::Max(0, [int]$script:FarmConfig.MinRssRemain)) } else { 100 }

    $lblKm = New-Object System.Windows.Forms.Label
    $lblKm.Text = U "B\u00e1n k\u00ednh (Km):"
    $lblKm.UseMnemonic = $false
    $lblKm.ForeColor = $txtCol
    $lblKm.Location = New-Object System.Drawing.Point(12, 128)
    $lblKm.Size = New-Object System.Drawing.Size(96, 24)
    $lblKm.TextAlign = "MiddleLeft"
    $pnlBox.Controls.Add($lblKm)

    $stepKm = New-UiStepper $pnlBox 112 126 98 26 1 2000 5 $initMaxKm "" $null $false

    $lblRss = New-Object System.Windows.Forms.Label
    $lblRss.Text = U "T\u00e0i nguy\u00ean >"
    $lblRss.UseMnemonic = $false
    $lblRss.ForeColor = $txtCol
    $lblRss.Location = New-Object System.Drawing.Point(228, 128)
    $lblRss.Size = New-Object System.Drawing.Size(88, 24)
    $lblRss.TextAlign = "MiddleLeft"
    $pnlBox.Controls.Add($lblRss)

    $stepMinRss = New-UiStepper $pnlBox 320 126 124 26 0 10000000 100 $initMinRss "" $null $true

    $btnFarmSave   = New-MinimalButton (U "L\u01b0u") 306 200 92 32 $true
    $btnFarmCancel = New-MinimalButton (U "H\u1ee7y") 404 200 94 32 $false
    $dlg.Controls.AddRange(@($btnFarmSave, $btnFarmCancel))

    $ctx = @{
        Dialog          = $dlg
        FarmEnable      = $cFarmEnable
        HarvestEnable   = $cHarvEnable
        FarmFood        = $cFood
        FarmWood        = $cWood
        FarmStone       = $cStone
        FarmGold        = $cGold
        FarmAllianceRss = $cFarmAlliance
        ModeTerritory   = $cModeTerr
        MaxDistKm       = $stepKm
        MinRssRemain    = $stepMinRss
    }
    $dlg.Tag = $ctx

    $btnFarmSave.Add_Click({ param($s, $e) Invoke-FarmHarvestDialogSave ($s.FindForm().Tag) })
    $btnFarmCancel.Add_Click({ param($s, $e) $s.FindForm().Close() })

    if ($TestNoShow) {
        $fnSave = Get-Command Invoke-FarmHarvestDialogSave -ErrorAction Stop
        $fnReset = Get-Command Invoke-FarmHarvestDialogReset -ErrorAction Stop
        $fnRunNow = Get-Command Invoke-FarmHarvestDialogRunNow -ErrorAction Stop
        return @{
            Dialog       = $dlg
            Controls     = @{
                FarmEnable      = $cFarmEnable
                HarvestEnable   = $cHarvEnable
                FarmFood        = $cFood
                FarmWood        = $cWood
                FarmStone       = $cStone
                FarmGold        = $cGold
                FarmAllianceRss = $cFarmAlliance
                ModeTerritory   = $cModeTerr
                MaxDistKm       = $stepKm
                MinRssRemain    = $stepMinRss
            }
            SaveButton   = $btnFarmSave
            CancelButton = $btnFarmCancel
            SaveAction   = ({ & $fnSave $ctx }.GetNewClosure())
            ResetAction  = ({ & $fnReset $ctx }.GetNewClosure())
            RunNowAction = ({ & $fnRunNow $ctx }.GetNewClosure())
        }
    }
    if ($form) { [void]$dlg.ShowDialog($form) } else { [void]$dlg.ShowDialog() }
}

function Show-AutoBarbConfigDialog {
    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "C\u00e0i \u0111\u1eb7t Auto \u0110\u00e1nh Qu\u00e1i & Nh\u1eadn Qu\u00e0") 530 484

    $banner = New-FeatureBanner $dlg 16 10 498 "" `
    (U "Auto \u0110\u00e1nh Qu\u00e1i (Man R\u1ee3) & Nh\u1eadn Qu\u00e0") `
    (U "T\u1ef1 t\u00ednh l\u01b0\u1ee3ng l\u00ednh v\u1eeba \u0111\u1ee7 theo c\u1ea5p qu\u00e1i, s\u0103n n\u1ed1i chu\u1ed7i gi\u1ea3m AP & t\u1ef1 nh\u1eadn to\u00e0n b\u1ed9 qu\u00e0 ng\u1ea7m.") `
        "barbarian" $null $chkAutoBarb

    $initLv = if ($null -ne $script:BarbConfig.TargetLv -and [int]$script:BarbConfig.TargetLv -ge 0) { [Math]::Min(55, [Math]::Max(0, [int]$script:BarbConfig.TargetLv)) }    else { 0 }
    $initMaxM = if ($null -ne $script:BarbConfig.MaxMarches -and [int]$script:BarbConfig.MaxMarches -ge 1) { [Math]::Min(5, [Math]::Max(1, [int]$script:BarbConfig.MaxMarches)) }  else { 1 }
    $initKm = if ($null -ne $script:BarbConfig.MaxDistKm -and [int]$script:BarbConfig.MaxDistKm -gt 0) { [Math]::Min(200, [Math]::Max(5, [int]$script:BarbConfig.MaxDistKm)) }   else { 40 }
    $initSafePct = if ($null -ne $script:BarbConfig.SafetyPct -and [int]$script:BarbConfig.SafetyPct -ge 105) { [Math]::Min(250, [Math]::Max(105, [int]$script:BarbConfig.SafetyPct)) }   else { 125 }

    # --- Section 1: Target Barbarian Level ---
    [void](New-UiSectionHeader $dlg (U "C\u1ea5p qu\u00e1i m\u1ee5c ti\u00eau") 16 68 498)
    $rLvAuto = New-UiToggleCard $dlg 12  88 250 30 (U "T\u1ef1 \u0111\u1ed9ng C\u1ea5p cao nh\u1ea5t \u0111\u00e3 m\u1edf") "" $null ($initLv -le 0) $null $true
    $rLvCustom = New-UiToggleCard $dlg 268 88 246 30 (U "Gi\u1edbi h\u1ea1n c\u1ea5p qu\u00e1i t\u1ed1i \u0111a")        "" $null ($initLv -gt 0) $null $true
    $rLvAuto.Add_CheckedChanged({ if ($rLvAuto.Checked) { $rLvCustom.SetCheckedSilent($false); $stepBarbLv.Enabled = $false } })
    $rLvCustom.Add_CheckedChanged({ if ($rLvCustom.Checked) { $rLvAuto.SetCheckedSilent($false); $stepBarbLv.Enabled = $true } })

    $lblLv = New-Object System.Windows.Forms.Label
    $lblLv.Text = U "C\u1ea5p t\u1ed1i \u0111a (1..55):"
    $lblLv.Location = New-Object System.Drawing.Point(16, 126)
    $lblLv.Size = New-Object System.Drawing.Size(134, 20)
    $dlg.Controls.Add($lblLv)

    $stepBarbLv = New-UiStepper $dlg 154 122 114 26 1 55 1 $(if ($initLv -gt 0) { $initLv } else { 12 }) "" $null $false
    $stepBarbLv.Enabled = ($initLv -gt 0)
    $lvChips = @()
    $lx = 276
    foreach ($lvp in @(5, 10, 15, 25)) {
        $ch = New-UiChip $dlg "Lv$lvp" $lx 123 54 24
        $lvCap = $lvp
        $ch.Add_Click({
                $rLvCustom.SetCheckedSilent($true)
                $rLvAuto.SetCheckedSilent($false)
                $stepBarbLv.Enabled = $true
                $stepBarbLv.Value = $lvCap
            }.GetNewClosure())
        $lvChips += @{ Val = $lvp; Chip = $ch }
        $lx += 59
    }

    # --- Section 2: Troops, Marches & Range ---
    [void](New-UiSectionHeader $dlg (U "\u0110i\u1ec1u l\u00ednh v\u1eeba \u0111\u1ee7 & Ph\u1ea1m vi s\u0103n") 16 158 498)

    $lblM = New-Object System.Windows.Forms.Label
    $lblM.Text = U "S\u1ed1 \u0111\u1ea1o \u0111i s\u0103n:"
    $lblM.Location = New-Object System.Drawing.Point(16, 184)
    $lblM.Size = New-Object System.Drawing.Size(134, 20)
    $dlg.Controls.Add($lblM)

    $stepBarbM = New-UiStepper $dlg 154 180 114 26 1 5 1 $initMaxM "" $null $false
    $mChips = @()
    $mx = 276
    foreach ($mv in @(1, 2, 3, 5)) {
        $ch = New-UiChip $dlg ("$mv " + (U "\u0111\u1ea1o")) $mx 181 54 24
        $mCap = $mv
        $ch.Add_Click({ $stepBarbM.Value = $mCap }.GetNewClosure())
        $mChips += @{ Val = $mv; Chip = $ch }
        $mx += 59
    }

    $lblSafe = New-Object System.Windows.Forms.Label
    $lblSafe.Text = U "H\u1ec7 s\u1ed1 l\u00ednh v\u1eeba \u0111\u1ee7:"
    $lblSafe.Location = New-Object System.Drawing.Point(16, 216)
    $lblSafe.Size = New-Object System.Drawing.Size(134, 20)
    $dlg.Controls.Add($lblSafe)

    $stepSafe = New-UiStepper $dlg 154 212 114 26 105 250 5 $initSafePct "%" $null $false
    $sfChips = @()
    $sx = 276
    foreach ($sv in @(115, 125, 140, 160)) {
        $ch = New-UiChip $dlg "${sv}%" $sx 213 54 24
        $sCap = $sv
        $ch.Add_Click({ $stepSafe.Value = $sCap }.GetNewClosure())
        $sfChips += @{ Val = $sv; Chip = $ch }
        $sx += 59
    }

    $lblBKm = New-Object System.Windows.Forms.Label
    $lblBKm.Text = U "Ph\u1ea1m vi t\u1ed1i \u0111a:"
    $lblBKm.Location = New-Object System.Drawing.Point(16, 248)
    $lblBKm.Size = New-Object System.Drawing.Size(134, 20)
    $dlg.Controls.Add($lblBKm)

    $stepBKm = New-UiStepper $dlg 154 244 114 26 5 200 5 $initKm "km" $null $false
    $bKmChips = @()
    $bx = 276
    foreach ($kv in @(20, 40, 60, 100)) {
        $ch = New-UiChip $dlg "${kv}km" $bx 245 54 24
        $kCap = $kv
        $ch.Add_Click({ $stepBKm.Value = $kCap }.GetNewClosure())
        $bKmChips += @{ Val = $kv; Chip = $ch }
        $bx += 59
    }

    $syncBarbChips = {
        foreach ($it in $lvChips) { $it.Chip.IsActive = ($rLvCustom.Checked -and $stepBarbLv.Value -eq $it.Val) }
        foreach ($it in $mChips) { $it.Chip.IsActive = ($stepBarbM.Value -eq $it.Val) }
        foreach ($it in $sfChips) { $it.Chip.IsActive = ($stepSafe.Value -eq $it.Val) }
        foreach ($it in $bKmChips) { $it.Chip.IsActive = ($stepBKm.Value -eq $it.Val) }
    }
    $stepBarbLv.Add_ValueChanged($syncBarbChips)
    $stepBarbM.Add_ValueChanged($syncBarbChips)
    $stepSafe.Add_ValueChanged($syncBarbChips)
    $stepBKm.Add_ValueChanged($syncBarbChips)
    $rLvAuto.Add_CheckedChanged($syncBarbChips)
    $rLvCustom.Add_CheckedChanged($syncBarbChips)
    & $syncBarbChips

    # --- Section 3: Smart Combat & Reward Options ---
    [void](New-UiSectionHeader $dlg (U "Ch\u1ebf \u0111\u1ed9 s\u0103n & T\u1ef1 \u0111\u1ed9ng nh\u1eadn qu\u00e0 (0 t\u1ed1n Gem)") 16 280 498)
    $cStayAfter = New-UiToggleCard $dlg 12  300 248 30 (U "\u0110\u1ee9ng l\u1ea1i s\u0103n n\u1ed1i chu\u1ed7i (-AP)")   "" $null ([bool]$script:BarbConfig.StayAfter)
    $cUseVice = New-UiToggleCard $dlg 266 300 248 30 (U "K\u00e8m Ph\u00f3 t\u01b0\u1edbng (+S\u00e1t th\u01b0\u01a1ng & EXP)") "" $null ([bool]$script:BarbConfig.UseVice)
    $cUseAp = New-UiToggleCard $dlg 12  332 248 30 (U "D\u00f9ng b\u00ecnh AP mi\u1ec5n ph\u00ed trong t\u00fai")   "" $null ([bool]$script:BarbConfig.UseApItem)
    $cClaimRw = New-UiToggleCard $dlg 266 332 248 30 (U "Nh\u1eadn qu\u00e0 Qu\u00e1i, NV, Th\u01b0 & Radar")       "" $null ([bool]$script:BarbConfig.ClaimReward)

    $lblStatus = New-QuietStatusBar $dlg 16 372 498
    $updateBarbStatus = {
        $running = Get-RunningAccountProcesses
        if ($running.Count -eq 0) {
            $lblStatus.Text = (U "Tr\u1ea1ng th\u00e1i: Ch\u01b0a m\u1edf Game  |  L\u00ednh v\u1eeba \u0111\u1ee7 ") + "$($stepSafe.Value)%  |  <= $($stepBKm.Value)km"
            return
        }
        $parts = @()
        foreach ($acc in ($running.Keys | Sort-Object)) {
            $sv = Get-BoxScoutSaveState $acc
            $parts += "${acc}: $($sv.BarbActiveMarches)/$($sv.BarbMaxMarches) " + (U "\u0111\u1ea1o") + " | AP $($sv.BarbCurAp) | $($sv.BarbDispatches) " + (U "tr\u1eadn") + " / +$($sv.BarbRewardCnt) " + (U "qu\u00e0")
        }
        $lblStatus.Text = ($parts -join "   ||   ")
    }
    & $updateBarbStatus
    [void](Attach-DialogAutoRefresh $dlg $updateBarbStatus 2500)

    $applyBarbDialog = {
        $stepBarbLv.CommitTypedText($false)
        $stepBarbM.CommitTypedText($false)
        $stepSafe.CommitTypedText($false)
        $stepBKm.CommitTypedText($false)

        $script:BarbConfig.TargetLv = if ($rLvCustom.Checked) { [int]$stepBarbLv.Value } else { 0 }
        $script:BarbConfig.MaxMarches = [int]$stepBarbM.Value
        $script:BarbConfig.SafetyPct = [int]$stepSafe.Value
        $script:BarbConfig.MaxDistKm = [int]$stepBKm.Value
        $script:BarbConfig.StayAfter = [bool]$cStayAfter.Checked
        $script:BarbConfig.UseVice = [bool]$cUseVice.Checked
        $script:BarbConfig.UseApItem = [bool]$cUseAp.Checked
        $script:BarbConfig.ClaimReward = [bool]$cClaimRw.Checked

        if ($null -ne $chkAutoBarb -and $chkAutoBarb.Checked -ne $banner.MasterChecked) {
            $script:SyncingChecks = $true
            try { $chkAutoBarb.Checked = $banner.MasterChecked } finally { $script:SyncingChecks = $false }
        }
        if (Get-Command Update-LeftFuncCards -ErrorAction SilentlyContinue) { Update-LeftFuncCards }
        Save-AutomationConfigsToDisk
        $wantBarb = [bool]($banner.MasterChecked -or ($chkAutoBarb -and $chkAutoBarb.Checked))
        if (Get-Command Invoke-ZigpFeatureFlagSync -ErrorAction SilentlyContinue) {
            Invoke-ZigpFeatureFlagSync -Feature "Barb" -Enabled $wantBarb -Control $form -SyncFallback {
                param($enFlag)
                Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    if ([bool]$enFlag) { [void](Enable-BoxDirectAutoBarbSave $_.Name) }
                    else { Disable-BoxDirectAutoBarbSave $_.Name }
                }
            }
        } else {
            Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                if ($wantBarb) { [void](Enable-BoxDirectAutoBarbSave $_.Name) }
                else { Disable-BoxDirectAutoBarbSave $_.Name }
            }
        }
    }

    $btnBarbRun = New-MinimalButton (U "Ch\u1ea1y ngay")    16  408 110 32 $false
    $btnBarbReset = New-MinimalButton (U "M\u1eb7c \u0111\u1ecbnh") 132 408 96  32 $false
    $btnBarbSave = New-MinimalButton (U "L\u01b0u")          332 408 98  32 $true
    $btnBarbClose = New-MinimalButton (U "\u0110\u00f3ng")    436 408 78  32 $false
    $dlg.Controls.AddRange(@($btnBarbRun, $btnBarbReset, $btnBarbSave, $btnBarbClose))

    $btnBarbReset.Add_Click({
            $rLvAuto.SetCheckedSilent($true)
            $rLvCustom.SetCheckedSilent($false)
            $stepBarbLv.Enabled = $false
            $stepBarbLv.Value = 12
            $stepBarbM.Value = 1
            $stepSafe.Value = 125
            $stepBKm.Value = 40
            $cStayAfter.SetCheckedSilent($true)
            $cUseVice.SetCheckedSilent($true)
            $cUseAp.SetCheckedSilent($false)
            $cClaimRw.SetCheckedSilent($true)
            & $syncBarbChips
        })
    $btnBarbRun.Add_Click({
            $banner.SetMasterCheckedSilent($true)
            & $applyBarbDialog
            $runBarbNow = {
                param($dArg)
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) { Invoke-AutoBarbStepForBox $acc $true }
                if ($dArg -and $dArg.Dlg -and (-not $dArg.Dlg.IsDisposed) -and $dArg.Dlg.Visible -and $dArg.UpdateFn) {
                    try { & $dArg.UpdateFn } catch {}
                }
                Refresh-AllBoxesGrid
            }
            $bTag = @{ Dlg = $dlg; UpdateFn = $updateBarbStatus }
            if ((Test-Path function:Test-ZigpShouldRunSync) -and (-not (Test-ZigpShouldRunSync)) -and (Test-Path function:Schedule-ZigpUiTimerOnce)) {
                Schedule-ZigpUiTimerOnce "dlg_run_barb" 40 $runBarbNow $bTag
            } else {
                & $runBarbNow $bTag
            }
        })
    $btnBarbSave.Add_Click({
            & $applyBarbDialog
            Write-AppLog "DANH_QUAI" ((U "\u0110\u00e3 l\u01b0u c\u00e0i \u0111\u1eb7t [Auto \u0110\u00e1nh Qu\u00e1i]: ") + (Get-BarbConfigSummaryText))
            $dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK
            $dlg.Close()
        })
    $btnBarbClose.Add_Click({ $dlg.Close() })
    [void]$dlg.ShowDialog($form)
}

function Show-HarvestConfigDialog {
    param([switch]$TestNoShow)
    return (Show-FarmConfigDialog -TestNoShow:$TestNoShow)
}

function Show-TrainConfigDialog {
    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "C\u00e0i \u0111\u1eb7t Auto Luy\u1ec7n L\u00ednh & Ch\u1eefa L\u00ednh") 512 492

    $banner = New-FeatureBanner $dlg 16 10 480 "" `
    (U "Auto Luy\u1ec7n L\u00ednh & Ch\u1eefa L\u00ednh B\u1ec7nh Vi\u1ec7n") `
    (U "T\u1ef1 thu & luy\u1ec7n l\u00ednh m\u1edbi + T\u1ef1 ch\u1eefa l\u00ednh b\u1ecb th\u01b0\u01a1ng trong B\u1ec7nh vi\u1ec7n & xin Tr\u1ee3 gi\u00fap LM ng\u1ea7m 100% (0 Gem).") `
        "infantry" $null $chkAutoTrain

    [void](New-UiSectionHeader $dlg (U "1. Nh\u00e0 l\u00ednh hu\u1ea5n luy\u1ec7n") 16 68 200)
    $tChipAll = New-UiChip $dlg (U "T\u1ea5t c\u1ea3")       236 65 66 22
    $tChipMain = New-UiChip $dlg (U "B\u1ed9/Cung/K\u1ef5")   307 65 92 22
    $tChipFarm = New-UiChip $dlg (U "Xe T1 Farm")             404 65 92 22

    $cInf = New-UiToggleCard $dlg 12  92  238 30 (U "B\u1ed9 binh")        "" "infantry" ([bool]$script:TrainConfig.TrainInfantry)
    $cArc = New-UiToggleCard $dlg 258 92  238 30 (U "Cung th\u1ee7")       "" "archer"   ([bool]$script:TrainConfig.TrainArcher)
    $cCav = New-UiToggleCard $dlg 12  124 238 30 (U "K\u1ef5 binh")        "" "cavalry"  ([bool]$script:TrainConfig.TrainCavalry)
    $cSie = New-UiToggleCard $dlg 258 124 238 30 (U "Xe c\u00f4ng th\u00e0nh") "" "siege" ([bool]$script:TrainConfig.TrainSiege)

    [void](New-UiSectionHeader $dlg (U "2. C\u1ea5p l\u00ednh hu\u1ea5n luy\u1ec7n") 16 162 480)
    $rTierMax = New-UiToggleCard $dlg 12  182 242 30 (U "C\u1ea5p cao nh\u1ea5t \u0111\u00e3 m\u1edf (T5 -> T1)") "" $null ([bool]$script:TrainConfig.PreferMaxTier) $null $true
    $rTier1 = New-UiToggleCard $dlg 258 182 238 30 (U "Ch\u1ec9 luy\u1ec7n C\u1ea5p 1 (T1)") "" $null (-not [bool]$script:TrainConfig.PreferMaxTier) $null $true

    [void](New-UiSectionHeader $dlg (U "3. B\u1ec7nh vi\u1ec7n - T\u1ef1 Ch\u1eefa Ngay Khi C\u00f3 L\u00ednh B\u1ecb Th\u01b0\u01a1ng (0 Gem)") 16 220 480)
    $initHeal = if ($null -ne $script:TrainConfig.AutoHeal) { [bool]$script:TrainConfig.AutoHeal }      else { $true }
    $initBatch = if ($null -ne $script:TrainConfig.HealBatchSize) { [Math]::Max(0, [Math]::Min(100000, [int]$script:TrainConfig.HealBatchSize)) } else { 0 }
    $cAutoHeal = New-UiToggleCard $dlg 12 240 296 30 (U "C\u00f3 l\u00ednh l\u00e0 t\u1ef1 ch\u1eefa ngay & xin Help LM") "" $null $initHeal

    $lblBatch = New-Object System.Windows.Forms.Label
    $lblBatch.Text = U "M\u1ebb (0=H\u1ebft):"
    $lblBatch.Location = New-Object System.Drawing.Point(314, 246)
    $lblBatch.Size = New-Object System.Drawing.Size(74, 20)
    $lblBatch.ForeColor = [System.Drawing.Color]::FromArgb(186, 196, 214)
    $lblBatch.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
    $dlg.Controls.Add($lblBatch)

    $stepHealBatch = New-UiStepper $dlg 390 242 106 27 0 100000 500 $initBatch ""

    [void](New-UiSectionHeader $dlg (U "4. Auto T\u0103ng T\u1ed1c Qu\u00e2n \u0110\u1ed9i (0 Gem)") 16 278 480)
    $cTrnSpd = New-UiToggleCard $dlg 12  298 242 30 (U "Auto t\u0103ng t\u1ed1c Luy\u1ec7n l\u00ednh") "" "speedup" ([bool]$script:TrainConfig.AutoSpeedup)
    $cHealSpd = New-UiToggleCard $dlg 258 298 238 30 (U "Auto t\u0103ng t\u1ed1c Ch\u1eefa th\u01b0\u01a1ng") "" "speedup" ([bool]$script:TrainConfig.AutoSpeedupHeal)
    $cTrnUniv = New-UiToggleCard $dlg 12  332 484 30 (U "D\u00f9ng ti\u1ebfp T\u0103ng t\u1ed1c Chung khi h\u1ebft TT Hu\u1ea5n luy\u1ec7n / Ch\u1eefa th\u01b0\u01a1ng") "" $null ([bool]$script:TrainConfig.SpeedupUniversal)

    $syncTrainChips = {
        $tChipAll.IsActive = ($cInf.Checked -and $cArc.Checked -and $cCav.Checked -and $cSie.Checked -and $rTierMax.Checked)
        $tChipMain.IsActive = ($cInf.Checked -and $cArc.Checked -and $cCav.Checked -and (-not $cSie.Checked))
        $tChipFarm.IsActive = ((-not $cInf.Checked) -and (-not $cArc.Checked) -and (-not $cCav.Checked) -and $cSie.Checked -and $rTier1.Checked)
    }
    $rTierMax.Add_CheckedChanged({ if ($rTierMax.Checked) { $rTier1.SetCheckedSilent($false); & $syncTrainChips } })
    $rTier1.Add_CheckedChanged({ if ($rTier1.Checked) { $rTierMax.SetCheckedSilent($false); & $syncTrainChips } })
    foreach ($tc in @($cInf, $cArc, $cCav, $cSie)) { $tc.Add_CheckedChanged($syncTrainChips) }

    $tChipAll.Add_Click({
            $cInf.SetCheckedSilent($true); $cArc.SetCheckedSilent($true); $cCav.SetCheckedSilent($true); $cSie.SetCheckedSilent($true)
            $rTierMax.SetCheckedSilent($true); $rTier1.SetCheckedSilent($false)
            & $syncTrainChips
        })
    $tChipMain.Add_Click({
            $cInf.SetCheckedSilent($true); $cArc.SetCheckedSilent($true); $cCav.SetCheckedSilent($true); $cSie.SetCheckedSilent($false)
            & $syncTrainChips
        })
    $tChipFarm.Add_Click({
            $cInf.SetCheckedSilent($false); $cArc.SetCheckedSilent($false); $cCav.SetCheckedSilent($false); $cSie.SetCheckedSilent($true)
            $rTierMax.SetCheckedSilent($false); $rTier1.SetCheckedSilent($true)
            & $syncTrainChips
        })
    & $syncTrainChips

    $lblStatus = New-QuietStatusBar $dlg 16 372 480
    $updateTrainStatus = {
        $running = Get-RunningAccountProcesses
        if ($running.Count -eq 0) {
            $lblStatus.Text = U "Tr\u1ea1ng th\u00e1i: Ch\u01b0a c\u00f3 Box \u0111ang m\u1edf Game (0 = Ch\u1eefa t\u1ed1i \u0111a \u0111\u1ee7 TN 1 l\u1ea7n)."
            return
        }
        $parts = @()
        foreach ($acc in ($running.Keys | Sort-Object)) {
            $sv = Get-BoxScoutSaveState $acc
            $hInfo = if ($sv.HealActiveCnt -gt 0) {
                (U ", Vi\u1ec7n: ch\u1eefa ") + "$($sv.HealActiveCnt)"
            }
            elseif ($sv.HealWoundedCnt -gt 0) {
                (U ", Vi\u1ec7n: ch\u1edd ") + "$($sv.HealWoundedCnt)"
            }
            elseif ($sv.HealCollectCnt -gt 0) {
                (U ", \u0110\u00e3 ch\u1eefa +") + "$($sv.HealCollectCnt)"
            }
            else { "" }
            $parts += "${acc}: $($sv.TrainActiveBld)/$($sv.TrainTotalBld) " + (U "tr\u1ea1i") + " (+" + $sv.TrainCollectCnt + ")" + $hInfo
        }
        $lblStatus.Text = ($parts -join "  |  ")
    }
    & $updateTrainStatus
    [void](Attach-DialogAutoRefresh $dlg $updateTrainStatus 2500)

    $applyDialogToTrainConfig = {
        if ((-not $cInf.Checked) -and (-not $cArc.Checked) -and (-not $cCav.Checked) -and (-not $cSie.Checked) -and (-not $cAutoHeal.Checked) -and (-not $cHealSpd.Checked)) {
            $cInf.SetCheckedSilent($true)
            $cAutoHeal.SetCheckedSilent($true)
            & $syncTrainChips
        }
        $script:TrainConfig.TrainInfantry = [bool]$cInf.Checked
        $script:TrainConfig.TrainArcher = [bool]$cArc.Checked
        $script:TrainConfig.TrainCavalry = [bool]$cCav.Checked
        $script:TrainConfig.TrainSiege = [bool]$cSie.Checked
        $script:TrainConfig.PreferMaxTier = [bool]$rTierMax.Checked
        $script:TrainConfig.AutoHeal = [bool]$cAutoHeal.Checked
        $script:TrainConfig.HealBatchSize = [Math]::Max(0, [Math]::Min(100000, [int]$stepHealBatch.Value))
        $script:TrainConfig.AutoSpeedup = [bool]$cTrnSpd.Checked
        $script:TrainConfig.AutoSpeedupHeal = [bool]$cHealSpd.Checked
        $script:TrainConfig.SpeedupUniversal = [bool]$cTrnUniv.Checked

        if ($null -ne $chkAutoTrain -and $chkAutoTrain.Checked -ne $banner.MasterChecked) {
            $script:SyncingChecks = $true
            try { $chkAutoTrain.Checked = $banner.MasterChecked } finally { $script:SyncingChecks = $false }
        }
        if (Get-Command Update-LeftFuncCards -ErrorAction SilentlyContinue) { Update-LeftFuncCards }
        Save-AutomationConfigsToDisk
        $wantTrain = [bool]($banner.MasterChecked -or ($chkAutoTrain -and $chkAutoTrain.Checked))
        if (Get-Command Invoke-ZigpFeatureFlagSync -ErrorAction SilentlyContinue) {
            Invoke-ZigpFeatureFlagSync -Feature "Train" -Enabled $wantTrain -Control $form -SyncFallback {
                param($enFlag)
                Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    if ([bool]$enFlag) { [void](Enable-BoxDirectAutoTrainSave $_.Name) }
                    else { Disable-BoxDirectAutoTrainSave $_.Name }
                }
            }
        } else {
            Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                if ($wantTrain) { [void](Enable-BoxDirectAutoTrainSave $_.Name) }
                else { Disable-BoxDirectAutoTrainSave $_.Name }
            }
        }
    }

    $btnTRunNow = New-MinimalButton (U "Ch\u1ea1y ngay")    16  414 110 32 $false
    $btnTReset = New-MinimalButton (U "M\u1eb7c \u0111\u1ecbnh") 132 414 96  32 $false
    $btnTSave = New-MinimalButton (U "L\u01b0u")          316 414 96  32 $true
    $btnTCancel = New-MinimalButton (U "\u0110\u00f3ng")    418 414 78  32 $false
    $dlg.Controls.AddRange(@($btnTRunNow, $btnTReset, $btnTSave, $btnTCancel))

    $btnTReset.Add_Click({
            $cInf.SetCheckedSilent($true); $cArc.SetCheckedSilent($true); $cCav.SetCheckedSilent($true); $cSie.SetCheckedSilent($true)
            $rTierMax.SetCheckedSilent($true); $rTier1.SetCheckedSilent($false)
            $cAutoHeal.SetCheckedSilent($true); $stepHealBatch.Value = 0
            $cTrnSpd.SetCheckedSilent($false); $cHealSpd.SetCheckedSilent($false); $cTrnUniv.SetCheckedSilent($false)
            & $syncTrainChips
        })
    $btnTRunNow.Add_Click({
            $banner.SetMasterCheckedSilent($true)
            & $applyDialogToTrainConfig
            $runTrainNow = {
                param($dArg)
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) { Invoke-AutoTrainStepForBox $acc $true }
                if ($dArg -and $dArg.Dlg -and (-not $dArg.Dlg.IsDisposed) -and $dArg.Dlg.Visible -and $dArg.UpdateFn) {
                    try { & $dArg.UpdateFn } catch {}
                }
                Refresh-AllBoxesGrid
            }
            $tTag = @{ Dlg = $dlg; UpdateFn = $updateTrainStatus }
            if ((Test-Path function:Test-ZigpShouldRunSync) -and (-not (Test-ZigpShouldRunSync)) -and (Test-Path function:Schedule-ZigpUiTimerOnce)) {
                Schedule-ZigpUiTimerOnce "dlg_run_train" 40 $runTrainNow $tTag
            } else {
                & $runTrainNow $tTag
            }
        })
    $btnTSave.Add_Click({
            & $applyDialogToTrainConfig
            Write-AppLog "LUYEN_QUAN" ((U "\u0110\u00e3 l\u01b0u c\u00e0i \u0111\u1eb7t [Auto Luy\u1ec7n L\u00ednh]: ") + (Get-TrainConfigSummaryText))
            $dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK
            $dlg.Close()
        })
    $btnTCancel.Add_Click({ $dlg.Close() })
    [void]$dlg.ShowDialog($form)
}

function Show-CaveConfigDialog {
    param([switch]$TestNoShow)
    return (Show-ScoutCaveConfigDialog -TestNoShow:$TestNoShow)
}

function Update-BuildDialogRowStyle([string]$bKey) { return }

function Sync-BuildDialogDependentStates([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $ctx.SidePanel.Enabled = [bool]$ctx.SideEnable.Checked
    $spdOn = [bool]$ctx.AutoSpeedup.Checked
    $ctx.HelpGate.Enabled = $spdOn
    $ctx.HelpPct.Enabled = ($spdOn -and [bool]$ctx.HelpGate.Checked)
    $ctx.BuildUniv.Enabled = $spdOn
    $ctx.ChThres.Enabled = $spdOn
    $chOn = ($spdOn -and [bool]$ctx.ChThres.Checked)
    $ctx.ChLv.Enabled = $chOn
    $ctx.SpdTypeCombo.Enabled = $chOn
}

function Update-BuildDialogStatus([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $running = Get-RunningAccountProcesses
    if ($running.Count -eq 0) {
        $ctx.StatusLabel.Text = U "Tr\u1ea1ng th\u00e1i: Ch\u01b0a c\u00f3 Box \u0111ang m\u1edf Game."
        return
    }
    $parts = @()
    foreach ($acc in ($running.Keys | Sort-Object)) {
        $sv = Get-BoxScoutSaveState $acc
        $parts += "${acc}: " + (U "Th\u1ee3 ") + "$($sv.BuildBusyQueues)/$($sv.BuildTotalQueues)"
    }
    $ctx.StatusLabel.Text = ($parts -join "  |  ")
}

function Invoke-BuildDialogCommit([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $ctx.Dialog.ActiveControl = $null
    $ctx.TcGoal.CommitTypedText($false)
    $ctx.HelpPct.CommitTypedText($false)
    $ctx.ChLv.CommitTypedText($false)

    $script:BuildConfig.AutoUseRss = [bool]$ctx.AutoUseRss.Checked
    $script:BuildConfig.EnableSideBuildings = [bool]$ctx.SideEnable.Checked
    $script:BuildConfig.AutoSpeedup = [bool]$ctx.AutoSpeedup.Checked
    $script:BuildConfig.SpeedupHelpGate = [bool]$ctx.HelpGate.Checked
    $script:BuildConfig.SpeedupHelpPct = [Math]::Max(0, [Math]::Min(100, [int]$ctx.HelpPct.Value))
    $script:BuildConfig.SpeedupUniversal = [bool]$ctx.BuildUniv.Checked
    $script:BuildConfig.SpeedupChThresholdEnabled = [bool]$ctx.ChThres.Checked
    $script:BuildConfig.SpeedupChLevel = [Math]::Max(1, [Math]::Min(25, [int]$ctx.ChLv.Value))
    $cIdx = if ($ctx.SpdTypeCombo.SelectedIndex -ge 0 -and $ctx.SpdTypeCombo.SelectedIndex -lt $ctx.SpdTypeItems.Count) { $ctx.SpdTypeCombo.SelectedIndex } else { 9 }
    $script:BuildConfig.SpeedupChItemSec = [int]$ctx.SpdTypeItems[$cIdx].Sec

    $tcVal = [Math]::Max(1, [Math]::Min(25, [int]$ctx.TcGoal.Value))
    $script:BuildConfig.Enabled["TownCenter"] = $true
    $script:BuildConfig.Levels["TownCenter"] = $tcVal
    $script:BuildConfig.Targets["TownCenter"] = $tcVal

    foreach ($sd in $ctx.SideDefs) {
        $k = [string]$sd.Key
        $ctx.BldInputs[$k].CommitTypedText($false)
        $isEn = [bool]$ctx.BldChecks[$k].Checked
        $val = [Math]::Max(1, [Math]::Min(25, [int]$ctx.BldInputs[$k].Value))
        $script:BuildConfig.Enabled[$k] = $isEn
        $script:BuildConfig.Levels[$k] = $val
        $script:BuildConfig.Targets[$k] = if ($isEn -and $ctx.SideEnable.Checked) { $val } else { 0 }
    }
    Save-BuildConfigToDisk

    if ($null -ne $chkAutoBuild -and $chkAutoBuild.Checked -ne $ctx.Banner.MasterChecked) {
        $script:SyncingChecks = $true
        try { $chkAutoBuild.Checked = $ctx.Banner.MasterChecked } finally { $script:SyncingChecks = $false }
        if (Get-Command Update-LeftFuncCards -ErrorAction SilentlyContinue) { Update-LeftFuncCards }
    }

    $wantBuild = [bool]($ctx.Banner.MasterChecked -or ($chkAutoBuild -and $chkAutoBuild.Checked))
    if (Get-Command Invoke-ZigpFeatureFlagSync -ErrorAction SilentlyContinue) {
        Invoke-ZigpFeatureFlagSync -Feature "Build" -Enabled $wantBuild -Control $form -SyncFallback {
            param($enFlag)
            Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                if ([bool]$enFlag) { [void](Enable-BoxDirectAutoBuildSave $_.Name) }
                else { Disable-BoxDirectAutoBuildSave $_.Name }
            }
        }
    } else {
        Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
            if ($wantBuild) { [void](Enable-BoxDirectAutoBuildSave $_.Name) }
            else { Disable-BoxDirectAutoBuildSave $_.Name }
        }
    }
}

function Invoke-BuildDialogReset([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $ctx.BulkState.Busy = $true
    try {
        $ctx.TcGoal.SetValueSilent(17)
        $ctx.AutoUseRss.SetCheckedSilent($true)
        $ctx.SideEnable.SetCheckedSilent($true)
        $ctx.AutoSpeedup.SetCheckedSilent($false)
        $ctx.HelpGate.SetCheckedSilent($true)
        $ctx.HelpPct.SetValueSilent(100)
        $ctx.BuildUniv.SetCheckedSilent($false)
        $ctx.ChThres.SetCheckedSilent($false)
        $ctx.ChLv.SetValueSilent(17)
        $ctx.SpdTypeCombo.SelectedIndex = 9
        foreach ($sd in $ctx.SideDefs) {
            $k = [string]$sd.Key
            $ctx.BldChecks[$k].SetCheckedSilent($false)
            $ctx.BldInputs[$k].SetValueSilent([int]$sd.DefLv)
        }
    }
    finally {
        $ctx.BulkState.Busy = $false
    }
    Sync-BuildDialogDependentStates $ctx
    Update-BuildDialogStatus $ctx
}

function Show-BuildConfigDialog {
    param([switch]$TestNoShow)
    Load-BuildConfigFromDisk

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "C\u00e0i \u0111\u1eb7t Auto X\u00e2y") 560 584

    $initMaster = ($null -ne $chkAutoBuild -and [bool]$chkAutoBuild.Checked)
    $banner = New-FeatureBanner $dlg 16 10 528 "" `
        (U "Auto X\u00e2y") `
        (U "Th\u1ee3 1: Nh\u00e0 Ch\u00ednh & \u0110K  |  Th\u1ee3 2: Chu\u1ea9n b\u1ecb \u0110K & n\u00e2ng CT ph\u1ee5 \u0111\u00e3 ch\u1ecdn.") `
        "cityhall" $null $chkAutoBuild
    $banner.SetMasterCheckedSilent($initMaster)

    $initTcLv = if ($script:BuildConfig -and $script:BuildConfig.Levels -and $script:BuildConfig.Levels.ContainsKey("TownCenter")) {
        [Math]::Max(1, [Math]::Min(25, [int]$script:BuildConfig.Levels["TownCenter"]))
    } else { 17 }
    $initAutoRss   = if ($null -ne $script:BuildConfig.AutoUseRss)                { [bool]$script:BuildConfig.AutoUseRss }                else { $true }
    $initSideEn    = if ($null -ne $script:BuildConfig.EnableSideBuildings)       { [bool]$script:BuildConfig.EnableSideBuildings }       else { $true }
    $initBSpd      = if ($null -ne $script:BuildConfig.AutoSpeedup)               { [bool]$script:BuildConfig.AutoSpeedup }               else { $false }
    $initHelpGate  = if ($null -ne $script:BuildConfig.SpeedupHelpGate)           { [bool]$script:BuildConfig.SpeedupHelpGate }           else { $true }
    $initHelpPct   = if ($null -ne $script:BuildConfig.SpeedupHelpPct)            { [Math]::Max(0, [Math]::Min(100, [int]$script:BuildConfig.SpeedupHelpPct)) } else { 100 }
    $initBUniv     = if ($null -ne $script:BuildConfig.SpeedupUniversal)          { [bool]$script:BuildConfig.SpeedupUniversal }          else { $false }
    $initChThresOn = if ($null -ne $script:BuildConfig.SpeedupChThresholdEnabled) { [bool]$script:BuildConfig.SpeedupChThresholdEnabled } else { $false }
    $initChLv      = if ($null -ne $script:BuildConfig.SpeedupChLevel)            { [Math]::Max(1, [Math]::Min(25, [int]$script:BuildConfig.SpeedupChLevel)) } else { 17 }
    $initChSec     = if ($null -ne $script:BuildConfig.SpeedupChItemSec)          { [int]$script:BuildConfig.SpeedupChItemSec }          else { 604800 }

    $lblTcGoal = New-Object System.Windows.Forms.Label
    $lblTcGoal.Text = U "C\u1ea5p T\u00f2a th\u1ecb ch\u00ednh m\u1ee5c ti\u00eau:"
    $lblTcGoal.Location = New-Object System.Drawing.Point(16, 68)
    $lblTcGoal.Size = New-Object System.Drawing.Size(220, 24)
    $lblTcGoal.Font = New-Object System.Drawing.Font("Segoe UI", 9.0, [System.Drawing.FontStyle]::Bold)
    $lblTcGoal.ForeColor = [System.Drawing.Color]::FromArgb(241, 245, 249)
    $lblTcGoal.TextAlign = "MiddleLeft"
    $dlg.Controls.Add($lblTcGoal)

    $stepTcGoal = New-UiStepper $dlg 428 66 112 28 1 25 1 $initTcLv ""

    $cAutoRss = New-UiToggleCard $dlg 16 98 310 28 (U "T\u1ef1 th\u00eam t\u00e0i nguy\u00ean n\u1ebfu thi\u1ebfu") "" $null $initAutoRss
    $cSideBlds = New-UiToggleCard $dlg 16 130 270 28 (U "N\u00e2ng c\u00e1c c\u00f4ng tr\u00ecnh ph\u1ee5") "" $null $initSideEn

    $pnlSideBlds = New-Object System.Windows.Forms.Panel
    $pnlSideBlds.Location = New-Object System.Drawing.Point(16, 162)
    $pnlSideBlds.Size = New-Object System.Drawing.Size(528, 160)
    $pnlSideBlds.BackColor = [System.Drawing.Color]::FromArgb(15, 18, 26)
    $pnlSideBlds.BorderStyle = "FixedSingle"
    Enable-ControlDoubleBuffer $pnlSideBlds
    $dlg.Controls.Add($pnlSideBlds)

    $sideDefs = @(
        @{ Key = "AllianceCenter"; Name = (U "Trung T\u00e2m LM:"); DefLv = 14 },
        @{ Key = "Campus";         Name = (U "H\u1ecdc vi\u1ec7n:");    DefLv = 16 },
        @{ Key = "GuardTower";     Name = (U "Th\u00e1p canh:");     DefLv = 7  },
        @{ Key = "Market";         Name = (U "Ch\u1ee3 phi\u00ean:"); DefLv = 17 },
        @{ Key = "BuildingCastle"; Name = (U "L\u00e2u \u0111\u00e0i:"); DefLv = 5 },
        @{ Key = "SiegeWorkshop";  Name = (U "V\u0169 kh\u00ed bao v\u00e2y:"); DefLv = 8 },
        @{ Key = "Barracks";       Name = (U "Doanh tr\u1ea1i:");   DefLv = 16 },
        @{ Key = "Stable";         Name = (U "Chu\u1ed3ng ng\u1ef1a:"); DefLv = 8 },
        @{ Key = "ArcheryRange";   Name = (U "Tr\u01b0\u1eddng b\u1eafn:"); DefLv = 12 },
        @{ Key = "Hospital";       Name = (U "B\u1ec7nh vi\u1ec7n:"); DefLv = 8 }
    )

    $bldChecks = @{}
    $bldInputs = @{}
    $bulkState = @{ Busy = $false }

    $onSideValueChanged = {
        param($sender, $e)
        $f = if ($sender) { $sender.FindForm() } else { $null }
        $c = if ($f) { $f.Tag } else { $null }
        if ($null -eq $c -or $c.BulkState.Busy) { return }
        $kTag = if ($sender -and $sender.Tag) { [string]$sender.Tag } else { "" }
        if ($kTag -and $c.BldChecks.ContainsKey($kTag)) {
            $cc = $c.BldChecks[$kTag]
            if ($cc -and (-not $cc.Checked)) {
                $cc.SetCheckedSilent($true)
            }
        }
    }

    for ($idx = 0; $idx -lt $sideDefs.Count; $idx++) {
        $sd = $sideDefs[$idx]
        $bKey = [string]$sd.Key
        $col = [int][Math]::Floor($idx / 5)
        $row = $idx % 5
        $baseX = 8 + ($col * 260)
        $baseY = 6 + ($row * 30)

        $isEn = if ($script:BuildConfig -and $script:BuildConfig.Enabled -and $script:BuildConfig.Enabled.ContainsKey($bKey)) {
            [bool]$script:BuildConfig.Enabled[$bKey]
        } else { $false }
        $curVal = if ($script:BuildConfig -and $script:BuildConfig.Levels -and $script:BuildConfig.Levels.ContainsKey($bKey)) {
            [int]$script:BuildConfig.Levels[$bKey]
        } else { [int]$sd.DefLv }
        $curVal = [Math]::Max(1, [Math]::Min(25, $curVal))

        $cardB = New-UiToggleCard $pnlSideBlds $baseX $baseY 164 26 $sd.Name "" $null $isEn
        $cardB.BackColor = $pnlSideBlds.BackColor
        $cardB.Tag = $bKey

        $stepB = New-UiStepper $pnlSideBlds ($baseX + 168) $baseY 80 25 1 25 1 $curVal ""
        $stepB.BackColor = $pnlSideBlds.BackColor
        $stepB.Tag = $bKey

        $bldChecks[$bKey] = $cardB
        $bldInputs[$bKey] = $stepB
        $stepB.Add_ValueChanged($onSideValueChanged)
    }

    $cBuildSpd = New-UiToggleCard $dlg 16 328 240 28 (U "D\u00f9ng t\u0103ng t\u1ed1c x\u00e2y d\u1ef1ng") "" "speedup" $initBSpd

    $cHelpGate = New-UiToggleCard $dlg 36 360 318 28 (U "Ch\u1ec9 d\u00f9ng t\u0103ng t\u1ed1c khi l\u01b0\u1ee3t tr\u1ee3 gi\u00fap >=") "" $null $initHelpGate
    $stepHelpPct = New-UiStepper $dlg 362 361 96 26 0 100 5 $initHelpPct "%"

    $lblHelpNote = New-Object System.Windows.Forms.Label
    $lblHelpNote.Text = U "Gi\u00e1 tr\u1ecb 100: Ch\u1ec9 d\u00f9ng t\u0103ng t\u1ed1c khi l\u01b0\u1ee3t tr\u1ee3 gi\u00fap \u0111\u1ea1t t\u1ed1i \u0111a"
    $lblHelpNote.Location = New-Object System.Drawing.Point(58, 391)
    $lblHelpNote.Size = New-Object System.Drawing.Size(470, 16)
    $lblHelpNote.Font = New-Object System.Drawing.Font("Segoe UI", 8.0, [System.Drawing.FontStyle]::Italic)
    $lblHelpNote.ForeColor = [System.Drawing.Color]::FromArgb(148, 163, 184)
    $dlg.Controls.Add($lblHelpNote)

    $cBuildUniv = New-UiToggleCard $dlg 36 410 280 28 (U "D\u00f9ng th\u00eam t\u0103ng t\u1ed1c th\u01b0\u1eddng") "" $null $initBUniv
    $cChThres = New-UiToggleCard $dlg 36 442 450 28 (U "M\u1ed1c nh\u00e0 ch\u00ednh ch\u1ec9 s\u1eed d\u1ee5ng lo\u1ea1i t\u0103ng t\u1ed1c ch\u1ec9 \u0111\u1ecbnh:") "" $null $initChThresOn

    $lblChLv = New-Object System.Windows.Forms.Label
    $lblChLv.Text = "Level:"
    $lblChLv.Location = New-Object System.Drawing.Point(58, 476)
    $lblChLv.Size = New-Object System.Drawing.Size(48, 22)
    $lblChLv.Font = New-Object System.Drawing.Font("Segoe UI", 9.0)
    $lblChLv.ForeColor = [System.Drawing.Color]::FromArgb(241, 245, 249)
    $lblChLv.TextAlign = "MiddleLeft"
    $dlg.Controls.Add($lblChLv)

    $stepChLv = New-UiStepper $dlg 108 474 88 26 1 25 1 $initChLv ""

    $lblSpdType = New-Object System.Windows.Forms.Label
    $lblSpdType.Text = U "Lo\u1ea1i t\u0103ng t\u1ed1c:"
    $lblSpdType.Location = New-Object System.Drawing.Point(214, 476)
    $lblSpdType.Size = New-Object System.Drawing.Size(102, 22)
    $lblSpdType.Font = New-Object System.Drawing.Font("Segoe UI", 9.0)
    $lblSpdType.ForeColor = [System.Drawing.Color]::FromArgb(241, 245, 249)
    $lblSpdType.TextAlign = "MiddleLeft"
    $dlg.Controls.Add($lblSpdType)

    $spdTypeItems = @(
        @{ Label = (U "1 ph\u00fat");  Sec = 60 },
        @{ Label = (U "5 ph\u00fat");  Sec = 300 },
        @{ Label = (U "15 ph\u00fat"); Sec = 900 },
        @{ Label = (U "60 ph\u00fat"); Sec = 3600 },
        @{ Label = (U "3 gi\u1edd");   Sec = 10800 },
        @{ Label = (U "8 gi\u1edd");   Sec = 28800 },
        @{ Label = (U "15 gi\u1edd");  Sec = 54000 },
        @{ Label = (U "24 gi\u1edd");  Sec = 86400 },
        @{ Label = (U "3 ng\u00e0y");  Sec = 259200 },
        @{ Label = (U "7 ng\u00e0y");  Sec = 604800 }
    )
    $cmbSpdType = New-Object System.Windows.Forms.ComboBox
    $cmbSpdType.Location = New-Object System.Drawing.Point(320, 475)
    $cmbSpdType.Size = New-Object System.Drawing.Size(130, 24)
    $cmbSpdType.DropDownStyle = "DropDownList"
    $cmbSpdType.BackColor = [System.Drawing.Color]::FromArgb(24, 30, 42)
    $cmbSpdType.ForeColor = [System.Drawing.Color]::FromArgb(241, 245, 249)
    $cmbSpdType.Font = New-Object System.Drawing.Font("Segoe UI", 9.0)
    $selSpdIdx = 9
    for ($si = 0; $si -lt $spdTypeItems.Count; $si++) {
        [void]$cmbSpdType.Items.Add($spdTypeItems[$si].Label)
        if ($spdTypeItems[$si].Sec -eq $initChSec) { $selSpdIdx = $si }
    }
    $cmbSpdType.SelectedIndex = $selSpdIdx
    $dlg.Controls.Add($cmbSpdType)

    $lblStatus = New-QuietStatusBar $dlg 16 504 528

    $ctx = @{
        Dialog       = $dlg
        Banner       = $banner
        TcGoal       = $stepTcGoal
        AutoUseRss   = $cAutoRss
        SideEnable   = $cSideBlds
        SidePanel    = $pnlSideBlds
        SideDefs     = $sideDefs
        BldChecks    = $bldChecks
        BldInputs    = $bldInputs
        BulkState    = $bulkState
        AutoSpeedup  = $cBuildSpd
        HelpGate     = $cHelpGate
        HelpPct      = $stepHelpPct
        BuildUniv    = $cBuildUniv
        ChThres      = $cChThres
        ChLv         = $stepChLv
        SpdTypeCombo = $cmbSpdType
        SpdTypeItems = $spdTypeItems
        StatusLabel  = $lblStatus
    }
    $dlg.Tag = $ctx
    $script:ActiveBuildDlgCtx = $ctx

    $onDepChanged = {
        param($sender, $e)
        $f = if ($sender) { $sender.FindForm() } else { $null }
        $c = if ($f) { $f.Tag } else { $script:ActiveBuildDlgCtx }
        Sync-BuildDialogDependentStates $c
    }
    Sync-BuildDialogDependentStates $ctx
    $cSideBlds.Add_CheckedChanged($onDepChanged)
    $cBuildSpd.Add_CheckedChanged($onDepChanged)
    $cHelpGate.Add_CheckedChanged($onDepChanged)
    $cChThres.Add_CheckedChanged($onDepChanged)

    Update-BuildDialogStatus $ctx
    [void](Attach-DialogAutoRefresh $dlg { Update-BuildDialogStatus $script:ActiveBuildDlgCtx } 2500)

    $btnBRunNow = New-MinimalButton (U "Ch\u1ea1y ngay")    16  540 106 32 $false
    $btnBReset  = New-MinimalButton (U "M\u1eb7c \u0111\u1ecbnh") 128 540 94  32 $false
    $btnBSave   = New-MinimalButton (U "L\u01b0u")          360 540 96  32 $true
    $btnBCancel = New-MinimalButton (U "\u0110\u00f3ng")    462 540 82  32 $false
    $dlg.Controls.AddRange(@($btnBRunNow, $btnBReset, $btnBSave, $btnBCancel))

    $resetAction = {
        Invoke-BuildDialogReset $script:ActiveBuildDlgCtx
    }
    $btnBReset.Add_Click($resetAction)

    $runNowAction = {
        $c = $script:ActiveBuildDlgCtx
        $c.Banner.SetMasterCheckedSilent($true)
        Invoke-BuildDialogCommit $c
        $runBuildNow = {
            param($cArg)
            $running = Get-RunningAccountProcesses $false
            foreach ($acc in ($running.Keys | Sort-Object)) { Invoke-AutoBuildStepForBox $acc $true }
            if ($cArg -and $cArg.Dialog -and (-not $cArg.Dialog.IsDisposed) -and $cArg.Dialog.Visible) {
                try { Update-BuildDialogStatus $cArg } catch {}
            }
            Refresh-AllBoxesGrid
        }
        if ((Get-Command Test-ZigpShouldRunSync -ErrorAction SilentlyContinue) -and (-not (Test-ZigpShouldRunSync)) -and (Get-Command Schedule-ZigpUiTimerOnce -ErrorAction SilentlyContinue)) {
            Schedule-ZigpUiTimerOnce "dlg_run_build" 40 $runBuildNow $c
        } else {
            & $runBuildNow $c
        }
    }
    $btnBRunNow.Add_Click($runNowAction)

    $saveAction = {
        $c = $script:ActiveBuildDlgCtx
        Invoke-BuildDialogCommit $c
        Write-AppLog "XAY_DUNG" ((U "\u0110\u00e3 l\u01b0u c\u00e0i \u0111\u1eb7t [Auto X\u00e2y]: ") + (Get-BuildConfigSummaryText))
        $c.Dialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $c.Dialog.Close()
    }
    $btnBSave.Add_Click($saveAction)
    $btnBCancel.Add_Click({ $script:ActiveBuildDlgCtx.Dialog.Close() })

    if ($TestNoShow) {
        return @{
            Dialog         = $dlg
            Banner         = $banner
            RunNowButton   = $btnBRunNow
            ResetButton    = $btnBReset
            SaveButton     = $btnBSave
            CancelButton   = $btnBCancel
            SaveAction     = $saveAction
            ResetAction    = $resetAction
            RunNowAction   = $runNowAction
            Controls       = @{
                TownCenterGoalStepper     = $stepTcGoal
                AutoUseRss                = $cAutoRss
                EnableSideBuildings       = $cSideBlds
                SideBuildingsPanel        = $pnlSideBlds
                BuildingChecks            = $bldChecks
                BuildingSteppers          = $bldInputs
                AutoSpeedup               = $cBuildSpd
                SpeedupHelpGate           = $cHelpGate
                SpeedupHelpPctStepper     = $stepHelpPct
                SpeedupUniversal          = $cBuildUniv
                SpeedupChThresholdEnabled = $cChThres
                SpeedupChLevelStepper     = $stepChLv
                SpeedupChTypeCombo        = $cmbSpdType
                StatusLabel               = $lblStatus
            }
        }
    }

    [void]$dlg.ShowDialog($form)
}

function Show-GiftConfigDialog {
    param([switch]$TestNoShow)
    return (Show-AutoUseConfigDialog -TestNoShow:$TestNoShow -InitialTab 1)
}

function Show-AllianceConfigDialog {
    Load-AllianceConfigFromDisk

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "C\u00e0i \u0111\u1eb7t Auto Li\u00ean Minh") 512 316

    $banner = New-FeatureBanner $dlg 16 10 480 "" `
    (U "Auto Li\u00ean Minh") `
    (U "T\u1ef1 tr\u1ee3 gi\u00fap \u0111\u1ed3ng \u0111\u1ed9i, t\u1eb7ng c\u00f4ng ngh\u1ec7 & nh\u1eadn qu\u00e0 Li\u00ean minh ng\u1ea7m 100% (0 Gem).") `
        "alliance" $null $chkAutoAlliance

    [void](New-UiSectionHeader $dlg (U "Ch\u1ee9c n\u0103ng t\u1ef1 \u0111\u1ed9ng trong Li\u00ean minh") 16 68 250)
    $aChipAll = New-UiChip $dlg (U "Ch\u1ecdn h\u1ebft") 342 65 74 22
    $aChipNone = New-UiChip $dlg (U "B\u1ecf h\u1ebft")   422 65 74 22

    $cHelp = New-UiToggleCard $dlg 12 94  484 34 (U "Auto tr\u1ee3 gi\u00fap \u0111\u1ed3ng \u0111\u1ed9i (X\u00e2y d\u1ef1ng, Nghi\u00ean c\u1ee9u, Ch\u1eefa th\u01b0\u01a1ng)") "" $null ([bool]$script:AllianceConfig.AutoHelp)
    $cTech = New-UiToggleCard $dlg 12 130 484 34 (U "Auto t\u1eb7ng c\u00f4ng ngh\u1ec7 LM (\u01afu ti\u00ean \u0111\u1ec1 xu\u1ea5t R4/R5, ch\u1ec9 t\u00e0i nguy\u00ean, 0 Gem)") "" $null ([bool]$script:AllianceConfig.AutoDonateTech)
    $cGift = New-UiToggleCard $dlg 12 166 484 34 (U "Auto nh\u1eadn qu\u00e0 t\u1eb7ng LM (R\u01b0\u01a1ng th\u01b0\u1eddng, Kho b\u00e1u, Qu\u00e0 l\u1edbn & TN L\u00e3nh th\u1ed5)") "" $null ([bool]$script:AllianceConfig.AutoClaimGifts)

    $syncAlliChips = {
        $aChipAll.IsActive = ($cHelp.Checked -and $cTech.Checked -and $cGift.Checked)
        $aChipNone.IsActive = ((-not $cHelp.Checked) -and (-not $cTech.Checked) -and (-not $cGift.Checked))
    }
    foreach ($ac in @($cHelp, $cTech, $cGift)) { $ac.Add_CheckedChanged($syncAlliChips) }
    $aChipAll.Add_Click({ $cHelp.SetCheckedSilent($true); $cTech.SetCheckedSilent($true); $cGift.SetCheckedSilent($true); & $syncAlliChips })
    $aChipNone.Add_Click({ $cHelp.SetCheckedSilent($false); $cTech.SetCheckedSilent($false); $cGift.SetCheckedSilent($false); & $syncAlliChips })
    & $syncAlliChips

    $lblStatus = New-QuietStatusBar $dlg 16 212 480
    $updateAlliStatus = {
        $running = Get-RunningAccountProcesses
        if ($running.Count -eq 0) {
            $lblStatus.Text = U "Tr\u1ea1ng th\u00e1i: Ch\u01b0a c\u00f3 Box \u0111ang m\u1edf Game."
            return
        }
        $parts = @()
        foreach ($acc in ($running.Keys | Sort-Object)) {
            $sv = Get-BoxScoutSaveState $acc
            if ($sv.AlliState -eq "NO_ALLIANCE") {
                $parts += "${acc}: " + (U "Ch\u01b0a v\u00e0o LM")
            }
            else {
                $parts += "${acc}: TG $($sv.AlliHelpCnt) " + (U "\u00b7") + " CN $($sv.AlliTechCnt) " + (U "\u00b7 Qu\u00e0 ") + "$($sv.AlliGiftCnt)"
            }
        }
        $lblStatus.Text = ($parts -join "  |  ")
    }
    & $updateAlliStatus
    [void](Attach-DialogAutoRefresh $dlg $updateAlliStatus 2500)

    $commitAlliDialog = {
        $script:AllianceConfig.AutoHelp = [bool]$cHelp.Checked
        $script:AllianceConfig.AutoDonateTech = [bool]$cTech.Checked
        $script:AllianceConfig.AutoClaimGifts = [bool]$cGift.Checked
        Save-AllianceConfigToDisk

        if ($null -ne $chkAutoAlliance -and $chkAutoAlliance.Checked -ne $banner.MasterChecked) {
            $script:SyncingChecks = $true
            try { $chkAutoAlliance.Checked = $banner.MasterChecked } finally { $script:SyncingChecks = $false }
        }
        if (Get-Command Update-LeftFuncCards -ErrorAction SilentlyContinue) { Update-LeftFuncCards }

        $wantAlli = [bool]($banner.MasterChecked -or ($chkAutoAlliance -and $chkAutoAlliance.Checked))
        if (Get-Command Invoke-ZigpFeatureFlagSync -ErrorAction SilentlyContinue) {
            Invoke-ZigpFeatureFlagSync -Feature "Alliance" -Enabled $wantAlli -Control $form -SyncFallback {
                param($enFlag)
                Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    if ([bool]$enFlag) { [void](Enable-BoxDirectAutoAllianceSave $_.Name) }
                    else { Disable-BoxDirectAutoAllianceSave $_.Name }
                }
            }
        } else {
            Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                if ($wantAlli) { [void](Enable-BoxDirectAutoAllianceSave $_.Name) }
                else { Disable-BoxDirectAutoAllianceSave $_.Name }
            }
        }
    }

    $btnARunNow = New-MinimalButton (U "Ch\u1ea1y ngay")    16  260 110 32 $false
    $btnAReset = New-MinimalButton (U "M\u1eb7c \u0111\u1ecbnh") 132 260 96  32 $false
    $btnASave = New-MinimalButton (U "L\u01b0u")          316 260 96  32 $true
    $btnACancel = New-MinimalButton (U "\u0110\u00f3ng")    418 260 78  32 $false
    $dlg.Controls.AddRange(@($btnARunNow, $btnAReset, $btnASave, $btnACancel))

    $btnAReset.Add_Click({
            $cHelp.SetCheckedSilent($true)
            $cTech.SetCheckedSilent($true)
            $cGift.SetCheckedSilent($true)
            & $syncAlliChips
        })
    $btnARunNow.Add_Click({
            $banner.SetMasterCheckedSilent($true)
            & $commitAlliDialog
            $runAlliNow = {
                param($dArg)
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) { Invoke-AutoAllianceStepForBox $acc $true }
                if ($dArg -and $dArg.Dlg -and (-not $dArg.Dlg.IsDisposed) -and $dArg.Dlg.Visible -and $dArg.UpdateFn) {
                    try { & $dArg.UpdateFn } catch {}
                }
                Refresh-AllBoxesGrid
            }
            $aTag = @{ Dlg = $dlg; UpdateFn = $updateAlliStatus }
            if ((Test-Path function:Test-ZigpShouldRunSync) -and (-not (Test-ZigpShouldRunSync)) -and (Test-Path function:Schedule-ZigpUiTimerOnce)) {
                Schedule-ZigpUiTimerOnce "dlg_run_alliance" 40 $runAlliNow $aTag
            } else {
                & $runAlliNow $aTag
            }
        })
    $btnASave.Add_Click({
            & $commitAlliDialog
            Write-AppLog "LIEN_MINH" ((U "\u0110\u00e3 l\u01b0u c\u00e0i \u0111\u1eb7t [Auto Li\u00ean Minh]: ") + (Get-AllianceConfigSummaryText))
            $dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK
            $dlg.Close()
        })
    $btnACancel.Add_Click({ $dlg.Close() })
    [void]$dlg.ShowDialog($form)
}

function Show-ClanManagerDialog {
    Load-ClanConfigFromDisk
    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "Li\u00ean Minh (T\u1ef1 T\u1ea1o & M\u1eddi C\u00f9ng Server)") 620 486
    $banner = New-FeatureBanner $dlg 16 10 588 "" `
    (U "T\u1ef1 \u0110\u1ed9ng T\u1ea1o Li\u00ean Minh & M\u1eddi Box C\u00f9ng Server") `
    (U "Box t\u1ea1o l\u00e2u nh\u1ea5t m\u1ed7i Server t\u1ef1 t\u1ea1o LM m\u1edbi, auto m\u1eddi c\u00e1c Box c\u00f9ng Server v\u00e0 c\u00e1c Box kh\u00e1c t\u1ef1 \u0111\u1ed3ng \u00fd gia nh\u1eadp.") `
        "alliance" $null $chkAutoClan

    [void](New-UiSectionHeader $dlg (U "C\u1ea5u h\u00ecnh t\u1ea1o Li\u00ean minh m\u1edbi") 16 66 588)

    $lblName = New-Object System.Windows.Forms.Label
    $lblName.Text = U "T\u00ean LM (ti\u1ec1n t\u1ed1):"
    $lblName.ForeColor = $script:UiTextSub
    $lblName.Location = New-Object System.Drawing.Point(16, 92)
    $lblName.Size = New-Object System.Drawing.Size(112, 20)
    $dlg.Controls.Add($lblName)

    $tbName = New-Object System.Windows.Forms.TextBox
    $tbName.Text = [string]$script:ClanConfig.NamePrefix
    $tbName.BackColor = $script:UiBg
    $tbName.ForeColor = $script:UiTextPrimary
    $tbName.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $tbName.Location = New-Object System.Drawing.Point(130, 89)
    $tbName.Size = New-Object System.Drawing.Size(200, 23)
    $dlg.Controls.Add($tbName)

    $lblAbbr = New-Object System.Windows.Forms.Label
    $lblAbbr.Text = U "Tag (2 k\u00fd t\u1ef1):"
    $lblAbbr.ForeColor = $script:UiTextSub
    $lblAbbr.Location = New-Object System.Drawing.Point(344, 92)
    $lblAbbr.Size = New-Object System.Drawing.Size(90, 20)
    $dlg.Controls.Add($lblAbbr)

    $tbAbbr = New-Object System.Windows.Forms.TextBox
    $tbAbbr.Text = [string]$script:ClanConfig.AbbrPrefix
    $tbAbbr.MaxLength = 4
    $tbAbbr.BackColor = $script:UiBg
    $tbAbbr.ForeColor = $script:UiTextPrimary
    $tbAbbr.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $tbAbbr.Location = New-Object System.Drawing.Point(438, 89)
    $tbAbbr.Size = New-Object System.Drawing.Size(162, 23)
    $dlg.Controls.Add($tbAbbr)

    $cCreate = New-UiToggleCard $dlg 12 122 194 28 (U "T\u1ef1 t\u1ea1o LM (Box l\u00e2u nh\u1ea5t)") "" $null ([bool]$script:ClanConfig.AutoCreate)
    $cInvite = New-UiToggleCard $dlg 210 122 194 28 (U "Auto m\u1eddi Box c\u00f9ng Server") "" $null ([bool]$script:ClanConfig.AutoInvite)
    $cAccept = New-UiToggleCard $dlg 408 122 194 28 (U "Box kh\u00e1c t\u1ef1 \u0111\u1ed3ng \u00fd v\u00e0o LM") "" $null ([bool]$script:ClanConfig.AutoAccept)

    [void](New-UiSectionHeader $dlg (U "Danh s\u00e1ch Server & Box Tr\u01b0\u1edfng LM (t\u1ea1o l\u00e2u nh\u1ea5t)") 16 158 588)

    $dgvSrv = New-Object System.Windows.Forms.DataGridView
    $dgvSrv.Location = New-Object System.Drawing.Point(16, 180)
    $dgvSrv.Size = New-Object System.Drawing.Size(584, 198)
    $dgvSrv.BackgroundColor = $script:UiBg
    $dgvSrv.GridColor = $script:UiBorder
    $dgvSrv.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $dgvSrv.RowHeadersVisible = $false
    $dgvSrv.AllowUserToAddRows = $false
    $dgvSrv.AllowUserToDeleteRows = $false
    $dgvSrv.ReadOnly = $true
    $dgvSrv.SelectionMode = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
    $dgvSrv.EnableHeadersVisualStyles = $false
    $dgvSrv.ColumnHeadersDefaultCellStyle.BackColor = $script:UiSurface
    $dgvSrv.ColumnHeadersDefaultCellStyle.ForeColor = $script:UiTextSub
    $dgvSrv.DefaultCellStyle.BackColor = $script:UiBg
    $dgvSrv.DefaultCellStyle.ForeColor = $script:UiTextPrimary
    $dgvSrv.DefaultCellStyle.SelectionBackColor = $script:UiAccentSoft
    $dgvSrv.DefaultCellStyle.SelectionForeColor = $script:UiTextPrimary
    $dgvSrv.RowTemplate.Height = 24
    [void]$dgvSrv.Columns.Add("Srv", (U "Server (Kingdom)"))
    [void]$dgvSrv.Columns.Add("Leader", (U "Box Tr\u01b0\u1edfng LM"))
    [void]$dgvSrv.Columns.Add("ClanId", (U "ID / T\u00ean LM"))
    [void]$dgvSrv.Columns.Add("Members", (U "Box c\u00f9ng SV"))
    $dgvSrv.Columns[0].Width = 178
    $dgvSrv.Columns[1].Width = 112
    $dgvSrv.Columns[2].Width = 192
    $dgvSrv.Columns[3].Width = 98
    $dlg.Controls.Add($dgvSrv)

    $lblStatus = New-QuietStatusBar $dlg 16 386 584
    $refreshClanGrid = {
        $grps = Get-ClanServerGroups $true
        $dgvSrv.Rows.Clear()
        $totSrv = 0; $totBox = 0
        foreach ($srv in ($grps.Keys | Sort-Object)) {
            $g = $grps[$srv]
            $totSrv++
            $totBox += $g.Boxes.Count
            $clanStr = if ($g.AllianceId -gt 0) {
                $t = if ($g.Abbr) { "[$($g.Abbr)] $($g.Name)" } else { "ID: $($g.AllianceId)" }
                "$t (#$($g.AllianceId))"
            }
            else {
                U "Ch\u01b0a t\u1ea1o (Ch\u1edd Leader)"
            }
            $memStr = "$($g.JoinedCount)/$($g.Boxes.Count) Box"
            [void]$dgvSrv.Rows.Add($g.Server, $g.LeaderBox, $clanStr, $memStr)
        }
        $lblStatus.Text = (U "Ph\u00e1t hi\u1ec7n ") + "$totSrv Server ($totBox Box). " + (U "L\u01b0u \u00fd: T\u1ea1o LM m\u1edbi trong Game c\u1ea7n 500 Gem \u1edf Box Tr\u01b0\u1edfng LM.")
    }
    & $refreshClanGrid

    $commitClanDialog = {
        $script:ClanConfig.NamePrefix = if ($tbName.Text.Trim()) { $tbName.Text.Trim() } else { "Zigp Clan" }
        $script:ClanConfig.AbbrPrefix = if ($tbAbbr.Text.Trim()) { $tbAbbr.Text.Trim().ToUpper() } else { "ZP" }
        $script:ClanConfig.AutoCreate = [bool]$cCreate.Checked
        $script:ClanConfig.AutoInvite = [bool]$cInvite.Checked
        $script:ClanConfig.AutoAccept = [bool]$cAccept.Checked
        Save-ClanConfigToDisk
        if ($null -ne $chkAutoClan -and $chkAutoClan.Checked -ne $banner.MasterChecked) {
            $script:SyncingChecks = $true
            try { $chkAutoClan.Checked = $banner.MasterChecked } finally { $script:SyncingChecks = $false }
        }
        if (Get-Command Update-LeftFuncCards -ErrorAction SilentlyContinue) { Update-LeftFuncCards }
        $wantClan = [bool]($banner.MasterChecked -or ($chkAutoClan -and $chkAutoClan.Checked))
        if (Get-Command Invoke-ZigpFeatureFlagSync -ErrorAction SilentlyContinue) {
            Invoke-ZigpFeatureFlagSync -Feature "Clan" -Enabled $wantClan -Control $form -SyncFallback {
                param($enFlag)
                if ([bool]$enFlag) {
                    $grps = Get-ClanServerGroups $true
                    foreach ($srv in $grps.Keys) {
                        $g = $grps[$srv]
                        foreach ($b in $g.Boxes) {
                            $rStr = if ($b.BoxName -eq $g.LeaderBox) { "LEADER" } else { "MEMBER" }
                            $inv = if ($rStr -eq "LEADER") { $g.InvitePidsCsv } else { "" }
                            [void](Enable-BoxDirectAutoClanSave $b.BoxName $rStr $g.AllianceId $inv)
                        }
                    }
                } else {
                    Disable-AllBoxesAutoClan
                }
            }
        } elseif ($wantClan) {
            $grps = Get-ClanServerGroups $true
            foreach ($srv in $grps.Keys) {
                $g = $grps[$srv]
                foreach ($b in $g.Boxes) {
                    $rStr = if ($b.BoxName -eq $g.LeaderBox) { "LEADER" } else { "MEMBER" }
                    $inv = if ($rStr -eq "LEADER") { $g.InvitePidsCsv } else { "" }
                    [void](Enable-BoxDirectAutoClanSave $b.BoxName $rStr $g.AllianceId $inv)
                }
            }
        }
        else {
            Disable-AllBoxesAutoClan
        }
    }

    $btnCRunNow = New-MinimalButton (U "Ch\u1ea1y ngay")    16  424 110 32 $false
    $btnCRefresh = New-MinimalButton (U "Qu\u00e9t l\u1ea1i SV") 132 424 106 32 $false
    $btnCSave = New-MinimalButton (U "L\u01b0u")          416 424 96  32 $true
    $btnCCancel = New-MinimalButton (U "\u0110\u00f3ng")    518 424 82  32 $false
    $dlg.Controls.AddRange(@($btnCRunNow, $btnCRefresh, $btnCSave, $btnCCancel))

    $btnCRefresh.Add_Click({ & $refreshClanGrid })
    $btnCRunNow.Add_Click({
            $banner.SetMasterCheckedSilent($true)
            & $commitClanDialog
            $runClanNow = {
                param($dArg)
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) { Invoke-AutoClanStepForBox $acc $true }
                if ($dArg -and $dArg.Dlg -and (-not $dArg.Dlg.IsDisposed) -and $dArg.Dlg.Visible -and $dArg.UpdateFn) {
                    try { & $dArg.UpdateFn } catch {}
                }
                Refresh-AllBoxesGrid
            }
            $cTag = @{ Dlg = $dlg; UpdateFn = $refreshClanGrid }
            if ((Test-Path function:Test-ZigpShouldRunSync) -and (-not (Test-ZigpShouldRunSync)) -and (Test-Path function:Schedule-ZigpUiTimerOnce)) {
                Schedule-ZigpUiTimerOnce "dlg_run_clan" 40 $runClanNow $cTag
            } else {
                & $runClanNow $cTag
            }
        })
    $btnCSave.Add_Click({
            & $commitClanDialog
            Write-AppLog "LIEN_MINH" ((U "\u0110\u00e3 l\u01b0u c\u00e0i \u0111\u1eb7t [Li\u00ean Minh]: ") + (Get-ClanConfigSummaryText))
            $dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK
            $dlg.Close()
        })
    $btnCCancel.Add_Click({ $dlg.Close() })
    [void]$dlg.ShowDialog($form)
}

function Get-AllianceBuildDialogScopeKey([hashtable]$ctx) {
    if ($null -eq $ctx -or $null -eq $ctx.ScopeCombo -or $null -eq $ctx.ScopeValues) { return "ALL" }
    $idx = [int]$ctx.ScopeCombo.SelectedIndex
    if ($idx -ge 0 -and $idx -lt $ctx.ScopeValues.Count) {
        return [string]$ctx.ScopeValues[$idx]
    }
    return "ALL"
}

function Sync-AllianceBuildDialogDependentStates([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    if ($ctx.FlagTroops -and $ctx.BuildFlag) {
        $ctx.FlagTroops.Enabled = [bool]$ctx.BuildFlag.Checked
    }
    if ($ctx.FortressTroops -and $ctx.BuildFortress) {
        $ctx.FortressTroops.Enabled = [bool]$ctx.BuildFortress.Checked
    }
    if ($ctx.MineTroops -and $ctx.BuildMine) {
        $ctx.MineTroops.Enabled = [bool]$ctx.BuildMine.Checked
    }
    $autoMineOn = [bool]($ctx.AutoBuildMine -and $ctx.AutoBuildMine.Checked)
    if ($ctx.MineTypeCombo) { $ctx.MineTypeCombo.Enabled = $autoMineOn }
    if ($ctx.TargetX)       { $ctx.TargetX.Enabled = $autoMineOn }
    if ($ctx.TargetY)       { $ctx.TargetY.Enabled = $autoMineOn }
    if ($ctx.RadiusKm -and $ctx.RadiusEnabled) {
        $ctx.RadiusKm.Enabled = [bool]$ctx.RadiusEnabled.Checked
    }
}

function Set-AllianceBuildDialogControlsFromProfile([hashtable]$ctx, $profile) {
    if ($null -eq $ctx) { return }
    $p = if (Get-Command Normalize-AllianceBuildProfile -ErrorAction SilentlyContinue) {
        Normalize-AllianceBuildProfile $profile
    } else {
        $profile
    }
    if ($null -eq $p) { return }

    $ctx.BuildFlag.SetCheckedSilent([bool]$p.BuildFlag)
    $ctx.FlagTroops.SetValueSilent([int]$p.FlagTroops)
    $ctx.BuildFortress.SetCheckedSilent([bool]$p.BuildFortress)
    $ctx.FortressTroops.SetValueSilent([int]$p.FortressTroops)
    $ctx.BuildMine.SetCheckedSilent([bool]$p.BuildMine)
    $ctx.MineTroops.SetValueSilent([int]$p.MineTroops)

    $ctx.AutoBuildMine.SetCheckedSilent([bool]$p.AutoBuildMine)
    $mIdx = 2
    if ($ctx.MineTypes) {
        for ($i = 0; $i -lt $ctx.MineTypes.Count; $i++) {
            if ([string]$ctx.MineTypes[$i] -ieq [string]$p.MineType) { $mIdx = $i; break }
        }
    }
    if ($ctx.MineTypeCombo.Items.Count -gt 0) {
        $ctx.MineTypeCombo.SelectedIndex = $mIdx
    }
    $ctx.TargetX.SetValueSilent([int]$p.TargetX)
    $ctx.TargetY.SetValueSilent([int]$p.TargetY)

    $ctx.UseSiegeOnly.SetCheckedSilent([bool]$p.UseSiegeOnly)
    $ctx.RadiusEnabled.SetCheckedSilent([bool]$p.RadiusEnabled)
    $ctx.RadiusKm.SetValueSilent([int]$p.RadiusKm)

    $sIdx = if ([string]$p.TroopSort -ieq "DESC") { 1 } else { 0 }
    if ($ctx.TroopSortCombo.Items.Count -gt 1) {
        $ctx.TroopSortCombo.SelectedIndex = $sIdx
    }

    Sync-AllianceBuildDialogDependentStates $ctx
}

function Load-AllianceBuildDialogForSelectedScope([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    if (Get-Command Load-AllianceBuildConfigFromDisk -ErrorAction SilentlyContinue) {
        Load-AllianceBuildConfigFromDisk
    }
    $scope = Get-AllianceBuildDialogScopeKey $ctx
    $prof = if ($scope -eq "ALL") {
        if ($script:AllianceBuildConfig -and $script:AllianceBuildConfig.Default) {
            $script:AllianceBuildConfig.Default
        } elseif (Get-Command New-DefaultAllianceBuildProfile -ErrorAction SilentlyContinue) {
            New-DefaultAllianceBuildProfile
        } else { $null }
    } else {
        if (Get-Command Get-EffectiveAllianceBuildConfigForBox -ErrorAction SilentlyContinue) {
            Get-EffectiveAllianceBuildConfigForBox $scope
        } else { $null }
    }
    Set-AllianceBuildDialogControlsFromProfile $ctx $prof
}

function Update-AllianceBuildDialogStatus([hashtable]$ctx) {
    if ($null -eq $ctx -or $null -eq $ctx.StatusLabel) { return }
    $running = if (Get-Command Get-RunningAccountProcesses -ErrorAction SilentlyContinue) {
        Get-RunningAccountProcesses
    } else { @{} }
    if ($null -eq $running -or $running.Count -eq 0) {
        $ctx.StatusLabel.Text = U "Tr\u1ea1ng th\u00e1i: Ch\u01b0a m\u1edf Game"
        return
    }
    $parts = @()
    foreach ($acc in ($running.Keys | Sort-Object)) {
        $sv = if (Get-Command Get-BoxScoutSaveState -ErrorAction SilentlyContinue) {
            Get-BoxScoutSaveState $acc
        } else { $null }
        if ($sv) {
            $stTag = if ($sv.AlliBuildStatus) { [string]$sv.AlliBuildStatus } else { "READY" }
            $parts += "${acc}: $stTag (D:$($sv.AlliBuildDispatchCnt))"
        } else {
            $parts += "${acc}: READY"
        }
    }
    $ctx.StatusLabel.Text = ($parts -join "  |  ")
}

function Invoke-AllianceBuildDialogApply([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    foreach ($stCtrl in @($ctx.FlagTroops, $ctx.FortressTroops, $ctx.MineTroops, $ctx.TargetX, $ctx.TargetY, $ctx.RadiusKm)) {
        if ($stCtrl) { $stCtrl.CommitTypedText($false) }
    }

    $scope = Get-AllianceBuildDialogScopeKey $ctx
    $mIdx = [int]$ctx.MineTypeCombo.SelectedIndex
    $mineType = if ($ctx.MineTypes -and $mIdx -ge 0 -and $mIdx -lt $ctx.MineTypes.Count) {
        [string]$ctx.MineTypes[$mIdx]
    } else { "Stone" }
    $sIdx = [int]$ctx.TroopSortCombo.SelectedIndex
    $troopSort = if ($ctx.TroopSorts -and $sIdx -ge 0 -and $sIdx -lt $ctx.TroopSorts.Count) {
        [string]$ctx.TroopSorts[$sIdx]
    } else { "ASC" }

    $rawProfile = @{
        BuildFlag      = [bool]$ctx.BuildFlag.Checked
        FlagTroops     = [int]$ctx.FlagTroops.Value
        BuildFortress  = [bool]$ctx.BuildFortress.Checked
        FortressTroops = [int]$ctx.FortressTroops.Value
        BuildMine      = [bool]$ctx.BuildMine.Checked
        MineTroops     = [int]$ctx.MineTroops.Value
        AutoBuildMine  = [bool]$ctx.AutoBuildMine.Checked
        MineType       = $mineType
        TargetX        = [int]$ctx.TargetX.Value
        TargetY        = [int]$ctx.TargetY.Value
        UseSiegeOnly   = [bool]$ctx.UseSiegeOnly.Checked
        RadiusEnabled  = [bool]$ctx.RadiusEnabled.Checked
        RadiusKm       = [int]$ctx.RadiusKm.Value
        TroopSort      = $troopSort
    }

    if (Get-Command Set-AllianceBuildConfigForScope -ErrorAction SilentlyContinue) {
        [void](Set-AllianceBuildConfigForScope $scope $rawProfile)
    }

    if ($null -ne $chkAutoAllianceBuild -and $chkAutoAllianceBuild.Checked -ne $ctx.Banner.MasterChecked) {
        $script:SyncingChecks = $true
        try { $chkAutoAllianceBuild.Checked = [bool]$ctx.Banner.MasterChecked } finally { $script:SyncingChecks = $false }
    }
    if (Get-Command Update-LeftFuncCards -ErrorAction SilentlyContinue) {
        Update-LeftFuncCards
    }

    $wantAb = [bool]($ctx.Banner.MasterChecked -or ($chkAutoAllianceBuild -and $chkAutoAllianceBuild.Checked))
    if (Get-Command Invoke-ZigpFeatureFlagSync -ErrorAction SilentlyContinue) {
        Invoke-ZigpFeatureFlagSync -Feature "AllianceBuild" -Enabled $wantAb -Control $form -SyncFallback {
            param($enFlag)
            if (Get-Command Sync-AllBoxesAutoAllianceBuildSave -ErrorAction SilentlyContinue) {
                Sync-AllBoxesAutoAllianceBuildSave ([bool]$enFlag)
            }
        }
    } elseif (Get-Command Sync-BoxFeatureFlags -ErrorAction SilentlyContinue) {
        [void](Sync-BoxFeatureFlags -Feature "AllianceBuild" -Enabled $wantAb)
    } elseif (Get-Command Sync-AllBoxesAutoAllianceBuildSave -ErrorAction SilentlyContinue) {
        Sync-AllBoxesAutoAllianceBuildSave $wantAb
    }
}

function Invoke-AllianceBuildDialogSave([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    Invoke-AllianceBuildDialogApply $ctx
    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
        $scope = Get-AllianceBuildDialogScopeKey $ctx
        $sumScope = if ($scope -eq "ALL") { "" } else { $scope }
        $sumTxt = if (Get-Command Format-AllianceBuildConfigSummaryText -ErrorAction SilentlyContinue) {
            Format-AllianceBuildConfigSummaryText $sumScope
        } else { "" }
        $scopeLbl = if ($scope -eq "ALL") { U "T\u1ea5t c\u1ea3 Box" } else { $scope }
        Write-AppLog "XAY_LM" ((U "\u0110\u00e3 l\u01b0u c\u00e0i \u0111\u1eb7t [<X\u00e2y Li\u00ean Minh>] (") + $scopeLbl + "): " + $sumTxt)
    }
    $ctx.Dialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ctx.Dialog.Close()
}

function Show-AllianceBuildConfigDialog {
    param(
        [string]$InitialBox = "",
        [switch]$TestNoShow
    )

    if (Get-Command Load-AllianceBuildConfigFromDisk -ErrorAction SilentlyContinue) {
        Load-AllianceBuildConfigFromDisk
    }

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "C\u1ea5u h\u00ecnh - <X\u00e2y Li\u00ean Minh>") 520 536

    $banner = New-FeatureBanner $dlg 16 10 488 "" `
        (U "C\u1ea5u h\u00ecnh - <X\u00e2y Li\u00ean Minh>") `
        (U "\u0110i\u1ec1u qu\u00e2n x\u00e2y d\u1ef1ng c\u00f4ng tr\u00ecnh Li\u00ean Minh & Auto X\u00e2y B\u00e3i Li\u00ean Minh ng\u1ea7m 100% (0 Gem)") `
        "alliance" $null $chkAutoAllianceBuild

    $lblScope = New-Object System.Windows.Forms.Label
    $lblScope.Text = U "\u00c1p d\u1ee5ng cho:"
    $lblScope.UseMnemonic = $false
    $lblScope.ForeColor = $script:UiTextSub
    $lblScope.Font = New-Object System.Drawing.Font("Segoe UI", 8.75, [System.Drawing.FontStyle]::Bold)
    $lblScope.Location = New-Object System.Drawing.Point(16, 68)
    $lblScope.Size = New-Object System.Drawing.Size(104, 22)
    $lblScope.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $dlg.Controls.Add($lblScope)

    $cmbScope = New-Object System.Windows.Forms.ComboBox
    $cmbScope.DropDownStyle = "DropDownList"
    $cmbScope.BackColor = $script:UiSurface
    $cmbScope.ForeColor = $script:UiTextPrimary
    $cmbScope.Font = New-Object System.Drawing.Font("Segoe UI", 8.75)
    $cmbScope.Location = New-Object System.Drawing.Point(126, 66)
    $cmbScope.Size = New-Object System.Drawing.Size(378, 24)
    $scopeValues = New-Object System.Collections.Generic.List[string]
    [void]$cmbScope.Items.Add((U "T\u1ea5t c\u1ea3 Box (M\u1eb7c \u0111\u1ecbnh)"))
    [void]$scopeValues.Add("ALL")
    $boxNames = @()
    if (Get-Command Get-AllAccountBoxNamesFast -ErrorAction SilentlyContinue) {
        $boxNames = @(Get-AllAccountBoxNamesFast | Sort-Object { if ($_ -match '(\d+)$') { [int]$matches[1] } else { 9999 } }, { $_ })
    } elseif ($AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot)) {
        $boxNames = @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name } | Sort-Object { if ($_ -match '(\d+)$') { [int]$matches[1] } else { 9999 } }, { $_ })
    }
    $initScopeIdx = 0
    foreach ($bn in $boxNames) {
        if (-not $bn) { continue }
        [void]$cmbScope.Items.Add($bn)
        [void]$scopeValues.Add($bn)
        if ($InitialBox -and ($bn -ieq $InitialBox.Trim())) {
            $initScopeIdx = $scopeValues.Count - 1
        }
    }
    $dlg.Controls.Add($cmbScope)

    [void](New-UiSectionHeader $dlg (U "Ch\u1ee9c n\u0103ng ch\u00ednh") 16 100 320)

    $lblTroopsHdr = New-Object System.Windows.Forms.Label
    $lblTroopsHdr.Text = U "S\u1ed1 qu\u00e2n m\u1ed7i \u0111\u1ed9i"
    $lblTroopsHdr.UseMnemonic = $false
    $lblTroopsHdr.ForeColor = [System.Drawing.Color]::FromArgb(148, 163, 184)
    $lblTroopsHdr.Font = New-Object System.Drawing.Font("Segoe UI", 8.25, [System.Drawing.FontStyle]::Bold)
    $lblTroopsHdr.Location = New-Object System.Drawing.Point(364, 100)
    $lblTroopsHdr.Size = New-Object System.Drawing.Size(140, 18)
    $lblTroopsHdr.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $dlg.Controls.Add($lblTroopsHdr)

    $cBuildFlag      = New-UiToggleCard $dlg 16  122 336 28 (U "\u0110i\u1ec1u qu\u00e2n x\u00e2y c\u1edd") "" $null $true
    $stepFlagTroops  = New-UiStepper    $dlg 364 123 140 26 0 1000000 1000 0 "" $null $true

    $cBuildFortress     = New-UiToggleCard $dlg 16  154 336 28 (U "\u0110i\u1ec1u qu\u00e2n x\u00e2y ph\u00e1o \u0111\u00e0i") "" $null $true
    $stepFortressTroops = New-UiStepper    $dlg 364 155 140 26 0 1000000 1000 0 "" $null $true

    $cBuildMine     = New-UiToggleCard $dlg 16  186 336 28 (U "\u0110i\u1ec1u qu\u00e2n x\u00e2y b\u00e3i li\u00ean minh") "" $null $true
    $stepMineTroops = New-UiStepper    $dlg 364 187 140 26 0 1000000 1000 0 "" $null $true

    $lblTroopsNote = New-Object System.Windows.Forms.Label
    $lblTroopsNote.Text = U "S\u1ed1 qu\u00e2n = 0: L\u1ea5y t\u1ed1i \u0111a qu\u00e2n h\u1ee3p l\u1ec7 trong s\u1ee9c ch\u1ee9a."
    $lblTroopsNote.UseMnemonic = $false
    $lblTroopsNote.ForeColor = $script:UiTextMuted
    $lblTroopsNote.Font = New-Object System.Drawing.Font("Segoe UI", 8.0, [System.Drawing.FontStyle]::Italic)
    $lblTroopsNote.Location = New-Object System.Drawing.Point(24, 218)
    $lblTroopsNote.Size = New-Object System.Drawing.Size(480, 16)
    $dlg.Controls.Add($lblTroopsNote)

    $cAutoBuildMine = New-UiToggleCard $dlg 16 242 488 28 (U "Auto X\u00e2y B\u00e3i Li\u00ean Minh") "" $null $false

    $lblMineType = New-Object System.Windows.Forms.Label
    $lblMineType.Text = U "Lo\u1ea1i b\u00e3i:"
    $lblMineType.UseMnemonic = $false
    $lblMineType.ForeColor = $script:UiTextSub
    $lblMineType.Location = New-Object System.Drawing.Point(24, 278)
    $lblMineType.Size = New-Object System.Drawing.Size(64, 22)
    $lblMineType.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $dlg.Controls.Add($lblMineType)

    $cmbMineType = New-Object System.Windows.Forms.ComboBox
    $cmbMineType.DropDownStyle = "DropDownList"
    $cmbMineType.BackColor = $script:UiSurface
    $cmbMineType.ForeColor = $script:UiTextPrimary
    $cmbMineType.Font = New-Object System.Drawing.Font("Segoe UI", 8.75)
    $cmbMineType.Location = New-Object System.Drawing.Point(90, 276)
    $cmbMineType.Size = New-Object System.Drawing.Size(130, 24)
    [void]$cmbMineType.Items.Add((U "B\u00e3i l\u00faa"))
    [void]$cmbMineType.Items.Add((U "B\u00e3i g\u1ed7"))
    [void]$cmbMineType.Items.Add((U "B\u00e3i \u0111\u00e1"))
    [void]$cmbMineType.Items.Add((U "B\u00e3i v\u00e0ng"))
    $mineTypes = @("Food", "Wood", "Stone", "Gold")
    $cmbMineType.SelectedIndex = 2
    $dlg.Controls.Add($cmbMineType)

    $lblX = New-Object System.Windows.Forms.Label
    $lblX.Text = "X:"
    $lblX.UseMnemonic = $false
    $lblX.ForeColor = $script:UiTextSub
    $lblX.Location = New-Object System.Drawing.Point(232, 278)
    $lblX.Size = New-Object System.Drawing.Size(20, 22)
    $lblX.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $dlg.Controls.Add($lblX)

    $stepTargetX = New-UiStepper $dlg 254 276 106 26 0 1200 1 0 ""

    $lblY = New-Object System.Windows.Forms.Label
    $lblY.Text = "Y:"
    $lblY.UseMnemonic = $false
    $lblY.ForeColor = $script:UiTextSub
    $lblY.Location = New-Object System.Drawing.Point(372, 278)
    $lblY.Size = New-Object System.Drawing.Size(20, 22)
    $lblY.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $dlg.Controls.Add($lblY)

    $stepTargetY = New-UiStepper $dlg 394 276 110 26 0 1200 1 0 ""

    $lblPlaceNote = New-Object System.Windows.Forms.Label
    $lblPlaceNote.Text = U "\u0110\u1eb7t t\u1ea1i t\u00e2m t\u1ecda \u0111\u1ed9 \u0111\u00e3 nh\u1eadp, kh\u00f4ng t\u1ef1 \u0111\u1ed5i v\u1ecb tr\u00ed ho\u1eb7c lo\u1ea1i b\u00e3i."
    $lblPlaceNote.UseMnemonic = $false
    $lblPlaceNote.ForeColor = $script:UiTextMuted
    $lblPlaceNote.Font = New-Object System.Drawing.Font("Segoe UI", 8.0, [System.Drawing.FontStyle]::Italic)
    $lblPlaceNote.Location = New-Object System.Drawing.Point(24, 307)
    $lblPlaceNote.Size = New-Object System.Drawing.Size(480, 16)
    $dlg.Controls.Add($lblPlaceNote)

    [void](New-UiSectionHeader $dlg (U "T\u00f9y ch\u1ecdn") 16 332 488)

    $cUseSiegeOnly  = New-UiToggleCard $dlg 16 354 488 28 (U "S\u1eed d\u1ee5ng xe \u0111\u1ee5c th\u00e0nh tham gia x\u00e2y d\u1ef1ng") "" $null $true
    $cRadiusEnabled = New-UiToggleCard $dlg 16 386 350 28 (U "Ch\u1ec9 x\u00e2y d\u1ef1ng c\u00f4ng tr\u00ecnh trong b\u00e1n k\u00ednh (km)") "" $null $true
    $stepRadiusKm   = New-UiStepper    $dlg 378 387 126 26 1 500 5 50 "km"

    $lblTroopSort = New-Object System.Windows.Forms.Label
    $lblTroopSort.Text = U "C\u00e1ch ch\u1ecdn l\u00ednh:"
    $lblTroopSort.UseMnemonic = $false
    $lblTroopSort.ForeColor = $script:UiTextSub
    $lblTroopSort.Location = New-Object System.Drawing.Point(24, 420)
    $lblTroopSort.Size = New-Object System.Drawing.Size(180, 22)
    $lblTroopSort.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $dlg.Controls.Add($lblTroopSort)

    $cmbTroopSort = New-Object System.Windows.Forms.ComboBox
    $cmbTroopSort.DropDownStyle = "DropDownList"
    $cmbTroopSort.BackColor = $script:UiSurface
    $cmbTroopSort.ForeColor = $script:UiTextPrimary
    $cmbTroopSort.Font = New-Object System.Drawing.Font("Segoe UI", 8.75)
    $cmbTroopSort.Location = New-Object System.Drawing.Point(264, 419)
    $cmbTroopSort.Size = New-Object System.Drawing.Size(240, 24)
    [void]$cmbTroopSort.Items.Add((U "Level t\u1eeb th\u1ea5p \u0111\u1ebfn cao"))
    [void]$cmbTroopSort.Items.Add((U "Level t\u1eeb cao \u0111\u1ebfn th\u1ea5p"))
    $troopSorts = @("ASC", "DESC")
    $cmbTroopSort.SelectedIndex = 0
    $dlg.Controls.Add($cmbTroopSort)

    $lblStatus = New-QuietStatusBar $dlg 16 452 488

    $btnSave   = New-MinimalButton (U "L\u01b0u") 320 492 92 32 $true
    $btnCancel = New-MinimalButton (U "H\u1ee7y") 418 492 86 32 $false
    $dlg.Controls.AddRange(@($btnSave, $btnCancel))

    $ctx = @{
        Dialog         = $dlg
        Banner         = $banner
        ScopeCombo     = $cmbScope
        ScopeValues    = $scopeValues
        BuildFlag      = $cBuildFlag
        FlagTroops     = $stepFlagTroops
        BuildFortress  = $cBuildFortress
        FortressTroops = $stepFortressTroops
        BuildMine      = $cBuildMine
        MineTroops     = $stepMineTroops
        AutoBuildMine  = $cAutoBuildMine
        MineTypeCombo  = $cmbMineType
        MineTypes      = $mineTypes
        TargetX        = $stepTargetX
        TargetY        = $stepTargetY
        UseSiegeOnly   = $cUseSiegeOnly
        RadiusEnabled  = $cRadiusEnabled
        RadiusKm       = $stepRadiusKm
        TroopSortCombo = $cmbTroopSort
        TroopSorts     = $troopSorts
        SaveButton     = $btnSave
        CancelButton   = $btnCancel
        StatusLabel    = $lblStatus
    }
    $dlg.Tag = $ctx

    $cmbScope.SelectedIndex = $initScopeIdx
    Load-AllianceBuildDialogForSelectedScope $ctx
    Update-AllianceBuildDialogStatus $ctx

    $cmbScope.Add_SelectedIndexChanged({
        param($s, $e)
        $f = if ($s) { $s.FindForm() } else { $null }
        if ($f -and $f.Tag) { Load-AllianceBuildDialogForSelectedScope $f.Tag }
    })
    foreach ($depChk in @($cBuildFlag, $cBuildFortress, $cBuildMine, $cAutoBuildMine, $cRadiusEnabled)) {
        $depChk.Add_CheckedChanged({
            param($s, $e)
            $f = if ($s) { $s.FindForm() } else { $null }
            if ($f -and $f.Tag) { Sync-AllianceBuildDialogDependentStates $f.Tag }
        })
    }

    if (-not $TestNoShow) {
        $fnAbRefresh = Get-Command Update-AllianceBuildDialogStatus -ErrorAction Stop
        [void](Attach-DialogAutoRefresh $dlg ({ & $fnAbRefresh $ctx }.GetNewClosure()) 2500)
    }

    $btnSave.Add_Click({
        param($s, $e)
        $f = if ($s) { $s.FindForm() } else { $null }
        if ($f -and $f.Tag) { Invoke-AllianceBuildDialogSave $f.Tag }
    })
    $btnCancel.Add_Click({
        param($s, $e)
        $f = if ($s) { $s.FindForm() } else { $null }
        if ($f) { $f.Close() }
    })

    if ($TestNoShow) {
        $fnAbSave = Get-Command Invoke-AllianceBuildDialogSave -ErrorAction Stop
        $ctx["SaveAction"] = ({ & $fnAbSave $ctx }.GetNewClosure())
        return $ctx
    }

    if ($form) { [void]$dlg.ShowDialog($form) } else { [void]$dlg.ShowDialog() }
}

function Sync-AutoUseGiftDialogChips([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $ctx.GChipAll.IsActive = ($ctx.ClaimMain.Checked -and $ctx.ClaimSide.Checked -and $ctx.ClaimDaily.Checked -and $ctx.ClaimVip.Checked)
    $ctx.GChipQuest.IsActive = ($ctx.ClaimMain.Checked -and $ctx.ClaimSide.Checked -and $ctx.ClaimDaily.Checked -and (-not $ctx.ClaimVip.Checked))
    $ctx.GChipVip.IsActive = ((-not $ctx.ClaimMain.Checked) -and (-not $ctx.ClaimSide.Checked) -and (-not $ctx.ClaimDaily.Checked) -and $ctx.ClaimVip.Checked)

    if ($ctx.ResChipAll -and $ctx.ResCtrls) {
        $rOn = 0; foreach ($c in $ctx.ResCtrls) { if ($c.Checked) { $rOn++ } }
        $ctx.ResChipAll.IsActive = ($rOn -eq $ctx.ResCtrls.Count)
        $ctx.ResChipNone.IsActive = ($rOn -eq 0)
    }
    if ($ctx.BuffChipAll -and $ctx.AllBuffCtrls) {
        $bOn = 0; foreach ($c in $ctx.AllBuffCtrls) { if ($c.Checked) { $bOn++ } }
        $ctx.BuffChipAll.IsActive = ($bOn -eq $ctx.AllBuffCtrls.Count)
        $ctx.BuffChipNone.IsActive = ($bOn -eq 0)
    }
    if ($ctx.OthChipAll -and $ctx.OthCtrls) {
        $oOn = 0; foreach ($c in $ctx.OthCtrls) { if ($c.Checked) { $oOn++ } }
        $ctx.OthChipAll.IsActive = ($oOn -eq $ctx.OthCtrls.Count)
        $ctx.OthChipNone.IsActive = ($oOn -eq 0)
    }
}

function Update-AutoUseGiftDialogStatus([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $useOn = [bool]$ctx.UseEnable.Checked
    $giftOn = [bool]$ctx.GiftEnable.Checked
    if ($ctx.ResCard) { $ctx.ResCard.Enabled = $useOn }
    if ($ctx.BuffCard) { $ctx.BuffCard.Enabled = $useOn }
    if ($ctx.OtherCard) { $ctx.OtherCard.Enabled = $useOn }
    if ($ctx.GiftCard) { $ctx.GiftCard.Enabled = $giftOn }
    Sync-AutoUseGiftDialogChips $ctx
}

function Invoke-AutoUseGiftDialogApply([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    if ((-not $ctx.UseEnable.Checked) -and (-not $ctx.GiftEnable.Checked)) {
        $ctx.UseEnable.Checked = $true
    }

    $script:AutoUseConfig.Enabled = [bool]$ctx.UseEnable.Checked
    $script:AutoUseConfig.UseFood = [bool]$ctx.UseFood.Checked
    $script:AutoUseConfig.UseWood = [bool]$ctx.UseWood.Checked
    $script:AutoUseConfig.UseStone = [bool]$ctx.UseStone.Checked
    $script:AutoUseConfig.UseGold = [bool]$ctx.UseGold.Checked
    $script:AutoUseConfig.UseGem = [bool]$ctx.UseGem.Checked
    $script:AutoUseConfig.UseSelectResBox = if ($ctx.UseSelectResBox) { [bool]$ctx.UseSelectResBox.Checked } else { [bool]$ctx.UseResChest.Checked }
    $script:AutoUseConfig.UseResPackBox = if ($ctx.UseResPackBox) { [bool]$ctx.UseResPackBox.Checked }   else { [bool]$ctx.UseResChest.Checked }
    $script:AutoUseConfig.UseResChest = [bool]$ctx.UseResChest.Checked

    $script:AutoUseConfig.BuffGather = [bool]$ctx.BuffGather.Checked
    $script:AutoUseConfig.BuffProdFood = [bool]$ctx.BuffProdFood.Checked
    $script:AutoUseConfig.BuffProdWood = [bool]$ctx.BuffProdWood.Checked
    $script:AutoUseConfig.BuffProdStone = [bool]$ctx.BuffProdStone.Checked
    $script:AutoUseConfig.BuffProdGold = [bool]$ctx.BuffProdGold.Checked
    $script:AutoUseConfig.BuffShield = [bool]$ctx.BuffShield.Checked
    $script:AutoUseConfig.BuffAntiScout = if ($ctx.BuffAntiScout) { [bool]$ctx.BuffAntiScout.Checked } else { $false }
    $script:AutoUseConfig.BuffAttack = [bool]$ctx.BuffAttack.Checked
    $script:AutoUseConfig.BuffDefense = [bool]$ctx.BuffDefense.Checked
    $script:AutoUseConfig.BuffArmyCap = [bool]$ctx.BuffArmyCap.Checked

    $script:AutoUseConfig.UseChest = [bool]$ctx.UseChest.Checked
    $script:AutoUseConfig.UseSilverKey = [bool]$ctx.UseSilverKey.Checked
    $script:AutoUseConfig.UseGoldKey = [bool]$ctx.UseGoldKey.Checked
    $script:AutoUseConfig.UseVip = [bool]$ctx.UseVip.Checked
    $script:AutoUseConfig.UseBuilder2 = [bool]$ctx.UseBuilder2.Checked

    Save-AutoUseConfigToDisk
    if ($script:AutoUseAppliedBoxes) { $script:AutoUseAppliedBoxes.Clear() }

    $script:GiftConfig.Enabled = [bool]$ctx.GiftEnable.Checked
    $script:GiftConfig.ClaimMain = [bool]$ctx.ClaimMain.Checked
    $script:GiftConfig.ClaimSide = [bool]$ctx.ClaimSide.Checked
    $script:GiftConfig.ClaimDaily = [bool]$ctx.ClaimDaily.Checked
    $script:GiftConfig.ClaimVip = [bool]$ctx.ClaimVip.Checked
    Save-GiftConfigToDisk

    $mOn = if ($ctx.MasterEnable) { [bool]$ctx.MasterEnable.Checked } else { $true }
    if ($null -ne $chkAutoUse -and $chkAutoUse.Checked -ne $mOn) {
        $script:SyncingChecks = $true
        try { $chkAutoUse.Checked = $mOn } finally { $script:SyncingChecks = $false }
    }
    if (Get-Command Update-LeftFuncCards -ErrorAction SilentlyContinue) {
        Update-LeftFuncCards
    }
    if (Get-Command Invoke-ZigpFeatureFlagSync -ErrorAction SilentlyContinue) {
        Invoke-ZigpFeatureFlagSync -Feature "UseGift" -Enabled $mOn -Control $form -SyncFallback {
            param($enFlag)
            Sync-AllBoxesAutoUseGiftSave ([bool]$enFlag)
        }
    } else {
        Sync-AllBoxesAutoUseGiftSave $mOn
    }
}

function Invoke-AutoUseGiftDialogReset([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $ctx.UseEnable.Checked = $true
    $ctx.GiftEnable.Checked = $true
    if ($ctx.MasterEnable) { $ctx.MasterEnable.Checked = $true }
    foreach ($c in @($ctx.UseFood, $ctx.UseWood, $ctx.UseStone, $ctx.UseGold, $ctx.UseGem, $ctx.UseSelectResBox, $ctx.UseResPackBox, $ctx.UseResChest, $ctx.UseChest, $ctx.UseSilverKey, $ctx.UseGoldKey, $ctx.UseVip, $ctx.UseBuilder2, $ctx.BuffGather)) {
        if ($c) { $c.SetCheckedSilent($true) }
    }
    foreach ($c in @($ctx.BuffProdFood, $ctx.BuffProdWood, $ctx.BuffProdStone, $ctx.BuffProdGold, $ctx.BuffShield, $ctx.BuffAntiScout, $ctx.BuffAttack, $ctx.BuffDefense, $ctx.BuffArmyCap)) {
        if ($c) { $c.SetCheckedSilent($false) }
    }
    foreach ($c in @($ctx.ClaimMain, $ctx.ClaimSide, $ctx.ClaimDaily, $ctx.ClaimVip)) { $c.SetCheckedSilent($true) }
    Sync-AutoUseGiftDialogChips $ctx
    Update-AutoUseGiftDialogStatus $ctx
}

function Invoke-AutoUseGiftDialogRunNow([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    if ($ctx.MasterEnable) { $ctx.MasterEnable.Checked = $true }
    Invoke-AutoUseGiftDialogApply $ctx
    $runUgNow = {
        param($cArg)
        $running = Get-RunningAccountProcesses $false
        foreach ($acc in ($running.Keys | Sort-Object)) {
            if (Get-Command Invoke-AutoGiftUseStepForBox -ErrorAction SilentlyContinue) {
                Invoke-AutoGiftUseStepForBox $acc $true
            }
        }
        if ($cArg -and $cArg.Dialog -and (-not $cArg.Dialog.IsDisposed) -and $cArg.Dialog.Visible) {
            try { Update-AutoUseGiftDialogStatus $cArg } catch {}
        }
        if (Test-Path function:Refresh-AllBoxesGrid) { Refresh-AllBoxesGrid }
    }
    if ((Get-Command Test-ZigpShouldRunSync -ErrorAction SilentlyContinue) -and (-not (Test-ZigpShouldRunSync)) -and (Get-Command Schedule-ZigpUiTimerOnce -ErrorAction SilentlyContinue)) {
        Schedule-ZigpUiTimerOnce "dlg_run_usegift" 40 $runUgNow $ctx
    } else {
        & $runUgNow $ctx
    }
}

function Invoke-AutoUseGiftDialogSave([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    Invoke-AutoUseGiftDialogApply $ctx
    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
        $sumAg = if (Get-Command Get-AutoUseGiftConfigSummaryText -ErrorAction SilentlyContinue) { Get-AutoUseGiftConfigSummaryText } else { Get-AutoUseConfigSummaryText }
        Write-AppLog "AUTO_USE" ((U "\u0110\u00e3 l\u01b0u c\u00e0i \u0111\u1eb7t [Auto S\u1eed D\u1ee5ng & Nh\u1eadn Qu\u00e0]: ") + $sumAg)
    }
    $ctx.Dialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ctx.Dialog.Close()
}

function New-AutoUseFlatGroupPanel($parent, [int]$x, [int]$y, [int]$w, [int]$h) {
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object System.Drawing.Point($x, $y)
    $p.Size = New-Object System.Drawing.Size($w, $h)
    $p.BackColor = [System.Drawing.Color]::FromArgb(18, 23, 34)
    $p.BorderStyle = "FixedSingle"
    $parent.Controls.Add($p)
    return $p
}

function Show-AutoUseConfigDialog {
    param(
        [switch]$TestNoShow,
        [int]$InitialTab = 0
    )

    Load-AutoUseConfigFromDisk
    Load-GiftConfigFromDisk

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "C\u1ea5u h\u00ecnh Auto S\u1eed D\u1ee5ng & Nh\u1eadn Qu\u00e0") 712 494

    $emeraldCol = [System.Drawing.Color]::FromArgb(16, 185, 129)
    $cardBg     = [System.Drawing.Color]::FromArgb(18, 23, 34)

    $newItemRow = {
        param($parent, [int]$x, [int]$y, [int]$w, [string]$title, [string]$iconKey, [bool]$checked)
        $r = New-UiToggleCard $parent $x $y $w 28 $title "" $iconKey $checked $emeraldCol
        $r.BackColor = $cardBg
        return $r
    }

    # --- TOP ENABLE ROW (ONLY 2 CLEAR TOGGLES WITH 22x22 ICONS) ---
    $pnlTop = New-AutoUseFlatGroupPanel $dlg 14 10 684 38
    $initUseEn    = if ($script:AutoUseConfig -and $null -ne $script:AutoUseConfig.Enabled) { [bool]$script:AutoUseConfig.Enabled } else { $true }
    $initGiftEn   = if ($script:GiftConfig -and $null -ne $script:GiftConfig.Enabled) { [bool]$script:GiftConfig.Enabled } else { $true }
    $initMasterEn = if ($chkAutoUse) { [bool]$chkAutoUse.Checked } else { ($initUseEn -or $initGiftEn) }

    $cUseEnable  = & $newItemRow $pnlTop 10  5 196 (U "B\u1eadt Auto S\u1eed D\u1ee5ng")  "bag"  $initUseEn
    $cGiftEnable = & $newItemRow $pnlTop 220 5 204 (U "B\u1eadt Auto Nh\u1eadn Qu\u00e0") "gift" $initGiftEn

    # Hidden master sync checkbox for Apply/Test compatibility
    $cMasterEnable = New-Object System.Windows.Forms.CheckBox
    $cMasterEnable.Visible = $false
    $cMasterEnable.Checked = $initMasterEn
    $dlg.Controls.Add($cMasterEnable)

    # --- GROUP 1: TAI NGUYEN (8 ITEMS) ---
    $pnlResCard = New-AutoUseFlatGroupPanel $dlg 14 54 684 92
    [void](New-UiSectionHeader $pnlResCard (U "1. T\u00e0i nguy\u00ean") 12 5 220)
    $chResAll  = New-UiChip $pnlResCard (U "Ch\u1ecdn h\u1ebft") 528 4 72 20
    $chResNone = New-UiChip $pnlResCard (U "B\u1ecf h\u1ebft")   604 4 70 20

    $initSelBox  = if ($null -ne $script:AutoUseConfig.UseSelectResBox) { [bool]$script:AutoUseConfig.UseSelectResBox } else { [bool]$script:AutoUseConfig.UseResChest }
    $initPackBox = if ($null -ne $script:AutoUseConfig.UseResPackBox)   { [bool]$script:AutoUseConfig.UseResPackBox }   else { [bool]$script:AutoUseConfig.UseResChest }

    $cUseFood       = & $newItemRow $pnlResCard 10  28 162 (U "G\u00f3i L\u00faa")          "pack_food"      ([bool]$script:AutoUseConfig.UseFood)
    $cUseWood       = & $newItemRow $pnlResCard 178 28 162 (U "G\u00f3i G\u1ed7")           "pack_wood"      ([bool]$script:AutoUseConfig.UseWood)
    $cUseStone      = & $newItemRow $pnlResCard 346 28 162 (U "G\u00f3i \u0110\u00e1")      "pack_stone"     ([bool]$script:AutoUseConfig.UseStone)
    $cUseGold       = & $newItemRow $pnlResCard 514 28 162 (U "G\u00f3i V\u00e0ng")         "pack_gold"      ([bool]$script:AutoUseConfig.UseGold)
    $cUseGem        = & $newItemRow $pnlResCard 10  58 162 (U "G\u00f3i Ruby")              "pack_gem"       ([bool]$script:AutoUseConfig.UseGem)
    $cUseSelectBox  = & $newItemRow $pnlResCard 178 58 162 (U "R\u01b0\u01a1ng Ch\u1ecdn")   "res_select_box" $initSelBox
    $cUseResPackBox = & $newItemRow $pnlResCard 346 58 162 (U "H\u1ed9p TN")                "res_pack_box"   $initPackBox
    $cUseResChest   = & $newItemRow $pnlResCard 514 58 162 (U "H\u00f2m D\u1ef1 Tr\u1eef")   "res_chest"      ([bool]$script:AutoUseConfig.UseResChest)

    # --- GROUP 2: BUFF (10 ITEMS) ---
    $pnlBuffCard = New-AutoUseFlatGroupPanel $dlg 14 152 684 122
    [void](New-UiSectionHeader $pnlBuffCard (U "2. Buff") 12 5 220)
    $chBuffAll  = New-UiChip $pnlBuffCard (U "Ch\u1ecdn h\u1ebft") 528 4 72 20
    $chBuffNone = New-UiChip $pnlBuffCard (U "B\u1ecf h\u1ebft")   604 4 70 20

    $cBGather    = & $newItemRow $pnlBuffCard 10  28 162 (U "Thu th\u1eadp")                "buff_gather"    ([bool]$script:AutoUseConfig.BuffGather)
    $cBPFood     = & $newItemRow $pnlBuffCard 178 28 162 (U "SL L\u00faa")                  "buff_food"      ([bool]$script:AutoUseConfig.BuffProdFood)
    $cBPWood     = & $newItemRow $pnlBuffCard 346 28 162 (U "SL G\u1ed7")                   "buff_wood"      ([bool]$script:AutoUseConfig.BuffProdWood)
    $cBPStone    = & $newItemRow $pnlBuffCard 514 28 162 (U "SL \u0110\u00e1")              "buff_stone"     ([bool]$script:AutoUseConfig.BuffProdStone)
    $cBPGold     = & $newItemRow $pnlBuffCard 10  58 162 (U "SL V\u00e0ng")                 "buff_gold"      ([bool]$script:AutoUseConfig.BuffProdGold)
    $cBShield    = & $newItemRow $pnlBuffCard 178 58 162 (U "Khi\u00ean HB")                 "buff_shield"    ([bool]$script:AutoUseConfig.BuffShield)
    $cBAntiScout = & $newItemRow $pnlBuffCard 346 58 162 (U "Do Th\u00e1m")                 "buff_antiscout" ([bool]$script:AutoUseConfig.BuffAntiScout)
    $cBAtk       = & $newItemRow $pnlBuffCard 514 58 162 (U "T\u0103ng C\u00f4ng")          "buff_atk"       ([bool]$script:AutoUseConfig.BuffAttack)
    $cBDef       = & $newItemRow $pnlBuffCard 10  88 162 (U "T\u0103ng Th\u1ee7")           "buff_def"       ([bool]$script:AutoUseConfig.BuffDefense)
    $cBCap       = & $newItemRow $pnlBuffCard 178 88 162 (U "M\u1edf Qu\u00e2n")            "buff_cap"       ([bool]$script:AutoUseConfig.BuffArmyCap)

    # --- GROUP 3: KHAC (5 ITEMS) ---
    $pnlOtherCard = New-AutoUseFlatGroupPanel $dlg 14 280 684 92
    [void](New-UiSectionHeader $pnlOtherCard (U "3. Kh\u00e1c") 12 5 220)
    $chOthAll  = New-UiChip $pnlOtherCard (U "Ch\u1ecdn h\u1ebft") 528 4 72 20
    $chOthNone = New-UiChip $pnlOtherCard (U "B\u1ecf h\u1ebft")   604 4 70 20

    $cUseChest     = & $newItemRow $pnlOtherCard 10  28 162 (U "H\u00f2m Kho B\u00e1u")       "item_chest"   ([bool]$script:AutoUseConfig.UseChest)
    $cUseKeySilver = & $newItemRow $pnlOtherCard 178 28 162 (U "Ch\u00eca B\u1ea1c")           "key_silver"   ([bool]$script:AutoUseConfig.UseSilverKey)
    $cUseKeyGold   = & $newItemRow $pnlOtherCard 346 28 162 (U "Ch\u00eca V\u00e0ng")          "key_gold"     ([bool]$script:AutoUseConfig.UseGoldKey)
    $cUseVip       = & $newItemRow $pnlOtherCard 514 28 162 (U "\u0110i\u1ec3m VIP")           "vip_pts"      ([bool]$script:AutoUseConfig.UseVip)
    $cUseB2        = & $newItemRow $pnlOtherCard 10  58 162 (U "Th\u1ebb Th\u1ee3 2")         "builder_card" ([bool]$script:AutoUseConfig.UseBuilder2)

    # --- GROUP 4: NHAN QUA MIEN PHI (4 ITEMS) ---
    $pnlGiftCard = New-AutoUseFlatGroupPanel $dlg 14 378 684 64
    [void](New-UiSectionHeader $pnlGiftCard (U "4. Nh\u1eadn Qu\u00e0") 12 5 180)
    $gChipAll   = New-UiChip $pnlGiftCard (U "T\u1ea5t c\u1ea3")  452 4 68 20
    $gChipQuest = New-UiChip $pnlGiftCard (U "Nhi\u1ec7m v\u1ee5") 524 4 76 20
    $gChipVip   = New-UiChip $pnlGiftCard (U "Ch\u1ec9 VIP")       604 4 70 20

    $cMain  = & $newItemRow $pnlGiftCard 10  28 162 (U "NV Ch\u00ednh")   "quest_main"  ([bool]$script:GiftConfig.ClaimMain)
    $cSide  = & $newItemRow $pnlGiftCard 178 28 162 (U "NV Ph\u1ee5")     "quest_side"  ([bool]$script:GiftConfig.ClaimSide)
    $cDaily = & $newItemRow $pnlGiftCard 346 28 162 (U "NV Ng\u00e0y")    "quest_daily" ([bool]$script:GiftConfig.ClaimDaily)
    $cVip   = & $newItemRow $pnlGiftCard 514 28 162 (U "R\u01b0\u01a1ng VIP") "vip"     ([bool]$script:GiftConfig.ClaimVip)

    $btnReset  = New-MinimalButton (U "M\u1eb7c \u0111\u1ecbnh") 14  452 90 30 $false
    $btnRunNow = New-MinimalButton (U "Ch\u1ea1y ngay")        110 452 98 30 $false
    $btnSave   = New-MinimalButton (U "L\u01b0u")              510 452 90 30 $true
    $btnClose  = New-MinimalButton (U "H\u1ee7y")              606 452 92 30 $false
    $dlg.Controls.AddRange(@($btnReset, $btnRunNow, $btnSave, $btnClose))

    $resCtrls = @($cUseFood, $cUseWood, $cUseStone, $cUseGold, $cUseGem, $cUseSelectBox, $cUseResPackBox, $cUseResChest)
    $buffCtrls = @($cBPFood, $cBPWood, $cBPStone, $cBPGold, $cBShield, $cBAntiScout, $cBAtk, $cBDef, $cBCap)
    $allBuffCtrls = @($cBGather) + $buffCtrls
    $othCtrls = @($cUseChest, $cUseKeySilver, $cUseKeyGold, $cUseVip, $cUseB2)

    $ctx = @{
        Dialog          = $dlg
        ResCard         = $pnlResCard
        BuffCard        = $pnlBuffCard
        OtherCard       = $pnlOtherCard
        GiftCard        = $pnlGiftCard
        MasterEnable    = $cMasterEnable
        UseEnable       = $cUseEnable
        GiftEnable      = $cGiftEnable
        UseChest        = $cUseChest
        UseSelectResBox = $cUseSelectBox
        UseResPackBox   = $cUseResPackBox
        UseResChest     = $cUseResChest
        UseSilverKey    = $cUseKeySilver
        UseGoldKey      = $cUseKeyGold
        UseFood         = $cUseFood
        UseWood         = $cUseWood
        UseStone        = $cUseStone
        UseGold         = $cUseGold
        UseBuilder2     = $cUseB2
        UseVip          = $cUseVip
        UseGem          = $cUseGem
        BuffGather      = $cBGather
        BuffProdFood    = $cBPFood
        BuffProdWood    = $cBPWood
        BuffProdStone   = $cBPStone
        BuffProdGold    = $cBPGold
        BuffShield      = $cBShield
        BuffAntiScout   = $cBAntiScout
        BuffAttack      = $cBAtk
        BuffDefense     = $cBDef
        BuffArmyCap     = $cBCap
        ResCtrls        = $resCtrls
        BuffCtrls       = $buffCtrls
        AllBuffCtrls    = $allBuffCtrls
        OthCtrls        = $othCtrls
        ResChipAll      = $chResAll
        ResChipNone     = $chResNone
        BuffChipAll     = $chBuffAll
        BuffChipNone    = $chBuffNone
        OthChipAll      = $chOthAll
        OthChipNone     = $chOthNone
        GChipAll        = $gChipAll
        GChipQuest      = $gChipQuest
        GChipVip        = $gChipVip
        ClaimMain       = $cMain
        ClaimSide       = $cSide
        ClaimDaily      = $cDaily
        ClaimVip        = $cVip
    }
    $dlg.Tag = $ctx

    foreach ($gc in @($cMain, $cSide, $cDaily, $cVip)) {
        $gc.Add_CheckedChanged({ param($s, $e) Sync-AutoUseGiftDialogChips ($s.FindForm().Tag) })
    }
    $gChipAll.Add_Click({
            param($s, $e)
            $c = $s.FindForm().Tag
            $c.ClaimMain.SetCheckedSilent($true); $c.ClaimSide.SetCheckedSilent($true); $c.ClaimDaily.SetCheckedSilent($true); $c.ClaimVip.SetCheckedSilent($true)
            Sync-AutoUseGiftDialogChips $c; Update-AutoUseGiftDialogStatus $c
        })
    $gChipQuest.Add_Click({
            param($s, $e)
            $c = $s.FindForm().Tag
            $c.ClaimMain.SetCheckedSilent($true); $c.ClaimSide.SetCheckedSilent($true); $c.ClaimDaily.SetCheckedSilent($true); $c.ClaimVip.SetCheckedSilent($false)
            Sync-AutoUseGiftDialogChips $c; Update-AutoUseGiftDialogStatus $c
        })
    $gChipVip.Add_Click({
            param($s, $e)
            $c = $s.FindForm().Tag
            $c.ClaimMain.SetCheckedSilent($false); $c.ClaimSide.SetCheckedSilent($false); $c.ClaimDaily.SetCheckedSilent($false); $c.ClaimVip.SetCheckedSilent($true)
            Sync-AutoUseGiftDialogChips $c; Update-AutoUseGiftDialogStatus $c
        })

    foreach ($ctrl in ($resCtrls + $allBuffCtrls + $othCtrls + @($cUseEnable, $cGiftEnable, $cMain, $cSide, $cDaily, $cVip))) {
        $ctrl.Add_CheckedChanged({ param($s, $e) Update-AutoUseGiftDialogStatus ($s.FindForm().Tag) })
    }

    $chResAll.Add_Click({
            param($s, $e)
            $c = $s.FindForm().Tag
            foreach ($it in $c.ResCtrls) { $it.SetCheckedSilent($true) }
            Update-AutoUseGiftDialogStatus $c
        })
    $chResNone.Add_Click({
            param($s, $e)
            $c = $s.FindForm().Tag
            foreach ($it in $c.ResCtrls) { $it.SetCheckedSilent($false) }
            Update-AutoUseGiftDialogStatus $c
        })
    $chBuffAll.Add_Click({
            param($s, $e)
            $c = $s.FindForm().Tag
            foreach ($it in $c.AllBuffCtrls) { $it.SetCheckedSilent($true) }
            Update-AutoUseGiftDialogStatus $c
        })
    $chBuffNone.Add_Click({
            param($s, $e)
            $c = $s.FindForm().Tag
            foreach ($it in $c.AllBuffCtrls) { $it.SetCheckedSilent($false) }
            Update-AutoUseGiftDialogStatus $c
        })
    $chOthAll.Add_Click({
            param($s, $e)
            $c = $s.FindForm().Tag
            foreach ($it in $c.OthCtrls) { $it.SetCheckedSilent($true) }
            Update-AutoUseGiftDialogStatus $c
        })
    $chOthNone.Add_Click({
            param($s, $e)
            $c = $s.FindForm().Tag
            foreach ($it in $c.OthCtrls) { $it.SetCheckedSilent($false) }
            Update-AutoUseGiftDialogStatus $c
        })

    Sync-AutoUseGiftDialogChips $ctx
    Update-AutoUseGiftDialogStatus $ctx

    $btnReset.Add_Click({ param($s, $e) Invoke-AutoUseGiftDialogReset ($s.FindForm().Tag) })
    $btnRunNow.Add_Click({ param($s, $e) Invoke-AutoUseGiftDialogRunNow ($s.FindForm().Tag) })
    $btnSave.Add_Click({ param($s, $e) Invoke-AutoUseGiftDialogSave ($s.FindForm().Tag) })
    $btnClose.Add_Click({ param($s, $e) $s.FindForm().Close() })

    if ($TestNoShow) {
        $fnSave = Get-Command Invoke-AutoUseGiftDialogSave -ErrorAction Stop
        $fnReset = Get-Command Invoke-AutoUseGiftDialogReset -ErrorAction Stop
        $fnRunNow = Get-Command Invoke-AutoUseGiftDialogRunNow -ErrorAction Stop
        return @{
            Dialog       = $dlg
            Controls     = @{
                ResCard         = $pnlResCard
                BuffCard        = $pnlBuffCard
                OtherCard       = $pnlOtherCard
                GiftCard        = $pnlGiftCard
                MasterEnable    = $cMasterEnable
                UseEnable       = $cUseEnable
                GiftEnable      = $cGiftEnable
                UseChest        = $cUseChest
                UseSelectResBox = $cUseSelectBox
                UseResPackBox   = $cUseResPackBox
                UseResChest     = $cUseResChest
                UseSilverKey    = $cUseKeySilver
                UseGoldKey      = $cUseKeyGold
                UseFood         = $cUseFood
                UseWood         = $cUseWood
                UseStone        = $cUseStone
                UseGold         = $cUseGold
                UseBuilder2     = $cUseB2
                UseVip          = $cUseVip
                UseGem          = $cUseGem
                BuffGather      = $cBGather
                BuffProdFood    = $cBPFood
                BuffProdWood    = $cBPWood
                BuffProdStone   = $cBPStone
                BuffProdGold    = $cBPGold
                BuffShield      = $cBShield
                BuffAntiScout   = $cBAntiScout
                BuffAttack      = $cBAtk
                BuffDefense     = $cBDef
                BuffArmyCap     = $cBCap
                ClaimMain       = $cMain
                ClaimSide       = $cSide
                ClaimDaily      = $cDaily
                ClaimVip        = $cVip
            }
            SaveButton   = $btnSave
            ResetButton  = $btnReset
            RunNowButton = $btnRunNow
            CancelButton = $btnClose
            SaveAction   = ({ & $fnSave $ctx }.GetNewClosure())
            ResetAction  = ({ & $fnReset $ctx }.GetNewClosure())
            RunNowAction = ({ & $fnRunNow $ctx }.GetNewClosure())
        }
    }
    if ($form) { [void]$dlg.ShowDialog($form) } else { [void]$dlg.ShowDialog() }
}
