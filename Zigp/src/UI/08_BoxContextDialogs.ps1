# ==============================================================================
# UI 08: BOX CONTEXT MENU HELPERS, COPY ACTIONS & 7 ACCOUNT/CITY OP DIALOGS
# ==============================================================================

function Get-SelectedBoxNamesFromGrid {
    $ordered = New-Object System.Collections.Generic.List[string]
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

    if ($null -ne $dgvBox -and $null -ne $dgvBox.SelectedRows -and $dgvBox.SelectedRows.Count -gt 0) {
        $rows = New-Object System.Collections.ArrayList
        foreach ($r in $dgvBox.SelectedRows) {
            if ($null -ne $r -and $r.Index -ge 0) {
                [void]$rows.Add($r)
            }
        }
        $sortedRows = @($rows | Sort-Object { [int]$_.Index })
        foreach ($r in $sortedRows) {
            $bn = [string]$r.Cells["BoxName"].Value
            if ($bn -and $seen.Add($bn)) {
                $ordered.Add($bn)
            }
        }
    }

    if ($ordered.Count -eq 0 -and $script:SelectedAccName) {
        $cand = [string]$script:SelectedAccName
        if ($cand) {
            $candDir = Join-Path $AccountsRoot $cand
            if (Test-Path -LiteralPath $candDir) {
                $ordered.Add($cand)
            }
        }
    }

    return @($ordered.ToArray())
}

function Copy-SelectedBoxesField([string]$field) {
    $targets = @(Get-SelectedBoxNamesFromGrid)
    if ($targets.Count -eq 0) { return }

    $meta = Get-AccountMeta
    $rowByAcc = @{}
    if ($null -ne $dgvBox -and $null -ne $dgvBox.Rows) {
        foreach ($r in $dgvBox.Rows) {
            if ($null -eq $r) { continue }
            $bn = [string]$r.Cells["BoxName"].Value
            if ($bn -and (-not $rowByAcc.ContainsKey($bn))) {
                $rowByAcc[$bn] = $r
            }
        }
    }

    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($acc in $targets) {
        $entry = Ensure-AccountMetaEntry $meta $acc
        $val = ""
        switch ($field) {
            "Email" {
                $val = if ($entry.Username) { [string]$entry.Username } else { "" }
            }
            "Pass" {
                $val = if ($entry.Password) { [string]$entry.Password } else { "" }
            }
            "Status" {
                $val = if ($rowByAcc.ContainsKey($acc)) { [string]$rowByAcc[$acc].Cells["Status"].Value } else { "" }
            }
            "Proxy" {
                $rawPx = if ($entry.Proxy) { [string]$entry.Proxy } else { "" }
                $val = if ($rawPx -and ($rawPx -ine "Local")) { $rawPx } else { "" }
            }
            "Note" {
                $val = if ($entry.Label) { [string]$entry.Label } else { "" }
            }
            default { $val = "" }
        }
        $lines.Add($val)
    }

    $joined = ($lines.ToArray() -join [Environment]::NewLine)
    $allEmpty = (($lines.ToArray() -join "") -eq "")
    if ($allEmpty) {
        try { [System.Windows.Forms.Clipboard]::Clear() } catch {}
        Write-AppLog "COPY" ((U "Kh\u00f4ng c\u00f3 d\u1eef li\u1ec7u [") + $field + (U "] cho ") + $targets.Count + " Box.")
    } else {
        try { [System.Windows.Forms.Clipboard]::SetText($joined) } catch {}
        Write-AppLog "COPY" ((U "\u0110\u00e3 sao ch\u00e9p [") + $field + (U "] c\u1ee7a ") + $targets.Count + " Box.")
    }
}

function Invoke-LaunchStoppedBoxesAfterAccountOp([string[]]$targets) {
    $runningMap = Get-RunningAccountProcesses $true
    $stopped = @($targets | Where-Object { -not $runningMap.ContainsKey($_) })
    if ($stopped.Count -eq 0) { return }
    if ($stopped.Count -eq 1) {
        Launch-AccountBox $stopped[0]
    } elseif (Get-Command Start-SelectedBoxesStaggered -ErrorAction SilentlyContinue) {
        Start-SelectedBoxesStaggered $stopped
    } else {
        foreach ($bn in $stopped) { Launch-AccountBox $bn }
    }
}

function Show-BulkEditProxyDialog {
    param(
        [string[]]$targets = $null,
        [switch]$TestNoShow
    )
    if ($null -eq $targets -or $targets.Count -eq 0) {
        $targets = @(Get-SelectedBoxNamesFromGrid)
    }
    if ($targets.Count -eq 0) { return $null }

    $meta = Get-AccountMeta
    $n = $targets.Count
    $isMulti = ($n -gt 1)

    $dlg = New-Object System.Windows.Forms.Form
    $dlgH = if ($isMulti) { 386 } else { 228 }
    Initialize-ModernDialog $dlg ((U "S\u1eeda Proxy (") + $n + " Box)") 520 $dlgH

    $subTxt = if ($isMulti) {
        (U "\u0110ang ch\u1ecdn ") + $n + (U " Box: ") + ($targets[0] + ".." + $targets[$n - 1])
    } else {
        (U "Box \u0111ang ch\u1ecdn: ") + $targets[0]
    }
    $banner = New-FeatureBanner $dlg 0 0 520 "PROXY" (U "S\u1eeda Proxy Box") $subTxt "menu_wrench" $script:UiPrimaryBlue

    $firstEntry = Ensure-AccountMetaEntry $meta $targets[0]
    $firstPx = if ($firstEntry.Proxy -and $firstEntry.Proxy -ine "Local") { [string]$firstEntry.Proxy } else { "" }

    $radSingle = $null
    $radList = $null
    $tbSingle = New-Object System.Windows.Forms.TextBox
    $tbSingle.BackColor = $BgLog
    $tbSingle.ForeColor = $FgWhite
    $tbSingle.BorderStyle = "FixedSingle"
    $tbSingle.Font = New-Object System.Drawing.Font("Consolas", 9.0)

    $btnCheckIp = New-MinimalButton (U "Ki\u1ec3m tra IP") 406 80 100 26 $false
    $lblPxResult = New-Object System.Windows.Forms.Label
    $lblPxResult.UseMnemonic = $false
    $lblPxResult.ForeColor = $script:UiTextMuted
    $lblPxResult.Font = New-Object System.Drawing.Font("Segoe UI", 8.0)

    $tbList = $null

    if (-not $isMulti) {
        $lblHint = New-Object System.Windows.Forms.Label
        $lblHint.Text = U "\u0110\u1ecbnh d\u1ea1ng: ip:port | ip:port:user:pass | socks5://... | bind:IP (Tr\u1ed1ng = M\u1ea1ng g\u1ed1c)"
        $lblHint.UseMnemonic = $false
        $lblHint.ForeColor = $script:UiTextSub
        $lblHint.Location = New-Object System.Drawing.Point(14, 58)
        $lblHint.Size = New-Object System.Drawing.Size(492, 18)
        $dlg.Controls.Add($lblHint)

        $tbSingle.Location = New-Object System.Drawing.Point(14, 82)
        $tbSingle.Size = New-Object System.Drawing.Size(384, 24)
        $tbSingle.Text = $firstPx
        $btnCheckIp.Location = New-Object System.Drawing.Point(406, 81)
        $btnCheckIp.Size = New-Object System.Drawing.Size(100, 26)

        $lblPxResult.Location = New-Object System.Drawing.Point(14, 114)
        $lblPxResult.Size = New-Object System.Drawing.Size(492, 36)
        $lblPxResult.Text = U "\u0110\u1ec3 tr\u1ed1ng v\u00e0 b\u1ea5m L\u01b0u \u0111\u1ec3 chuy\u1ec3n v\u1ec1 M\u1ea1ng g\u1ed1c (Direct)."
        $dlg.Controls.AddRange(@($tbSingle, $btnCheckIp, $lblPxResult))
    } else {
        $radSingle = New-UiToggleCard $dlg 14 58 492 26 ((U "\u00c1p d\u1ee5ng 1 Proxy cho to\u00e0n b\u1ed9 ") + "$n Box") "" $null $true $null $true

        $tbSingle.Location = New-Object System.Drawing.Point(34, 88)
        $tbSingle.Size = New-Object System.Drawing.Size(364, 24)
        $tbSingle.Text = $firstPx
        $btnCheckIp.Location = New-Object System.Drawing.Point(406, 87)
        $btnCheckIp.Size = New-Object System.Drawing.Size(100, 26)

        $lblPxResult.Location = New-Object System.Drawing.Point(34, 116)
        $lblPxResult.Size = New-Object System.Drawing.Size(472, 20)
        $lblPxResult.Text = U "\u0110\u1ec3 tr\u1ed1ng = M\u1ea1ng g\u1ed1c (Direct) | H\u1ed7 tr\u1ee3 ip:port:user:pass, socks5://, bind:IP"

        $radList = New-UiToggleCard $dlg 14 142 492 26 ((U "Danh s\u00e1ch nhi\u1ec1u d\u00f2ng (1 proxy/d\u00f2ng theo th\u1ee9 t\u1ef1 ") + "$n Box)") "" $null $false $null $true

        $tbList = New-Object System.Windows.Forms.TextBox
        $tbList.Multiline = $true
        $tbList.ScrollBars = "Vertical"
        $tbList.AcceptsReturn = $true
        $tbList.BackColor = $BgLog
        $tbList.ForeColor = $FgWhite
        $tbList.BorderStyle = "FixedSingle"
        $tbList.Font = New-Object System.Drawing.Font("Consolas", 8.75)
        $tbList.Location = New-Object System.Drawing.Point(34, 172)
        $tbList.Size = New-Object System.Drawing.Size(472, 146)
        $curListLines = @()
        foreach ($bn in $targets) {
            $enB = Ensure-AccountMetaEntry $meta $bn
            $pxB = if ($enB.Proxy -and $enB.Proxy -ine "Local") { [string]$enB.Proxy } else { "" }
            $curListLines += $pxB
        }
        $tbList.Text = ($curListLines -join [Environment]::NewLine)
        $tbList.Enabled = $false

        $radSingle.Add_CheckedChanged({
            param($s, $e)
            $c = $s.FindForm().Tag
            if ($c.RadSingle.Checked) {
                $c.RadList.SetCheckedSilent($false)
                $c.SingleBox.Enabled = $true
                $c.CheckIpBtn.Enabled = $true
                $c.ListBox.Enabled = $false
            }
        })
        $radList.Add_CheckedChanged({
            param($s, $e)
            $c = $s.FindForm().Tag
            if ($c.RadList.Checked) {
                $c.RadSingle.SetCheckedSilent($false)
                $c.SingleBox.Enabled = $false
                $c.CheckIpBtn.Enabled = $false
                $c.ListBox.Enabled = $true
            }
        })
        $dlg.Controls.AddRange(@($tbSingle, $btnCheckIp, $lblPxResult, $tbList))
    }

    $btnY = $dlgH - 46
    $btnSave = New-MinimalButton (U "L\u01b0u Proxy") 304 $btnY 114 32 $true
    $btnCancel = New-MinimalButton (U "H\u1ee7y") 426 $btnY 80 32 $false
    $dlg.Controls.AddRange(@($btnSave, $btnCancel))

    $ctx = @{
        Dialog     = $dlg
        Targets    = @($targets)
        IsMulti    = $isMulti
        RadSingle  = $radSingle
        RadList    = $radList
        SingleBox  = $tbSingle
        ListBox    = $tbList
        CheckIpBtn = $btnCheckIp
        PxLabel    = $lblPxResult
        SaveButton = $btnSave
        CancelButton = $btnCancel
    }
    $dlg.Tag = $ctx

    $btnCheckIp.Add_Click({
        param($s, $e)
        $c = $s.FindForm().Tag
        $pxChk = $c.SingleBox.Text.Trim()
        if (-not $pxChk) {
            $c.PxLabel.ForeColor = $script:UiTextMuted
            $c.PxLabel.Text = U "\u0110ang \u0111\u1ec3 tr\u1ed1ng (M\u1ea1ng g\u1ed1c Direct)."
            return
        }
        $c.PxLabel.ForeColor = [System.Drawing.Color]::FromArgb(250, 204, 21)
        $c.PxLabel.Text = U "\u0110ang ki\u1ec3m tra IP th\u1ef1c t\u1ebf..."
        $script:ActiveCtxProxyCheckCtx = $c
        $onCtxPxDone = {
            param($res)
            $cc = $script:ActiveCtxProxyCheckCtx
            if (-not $cc) { return }
            if ($cc.Dialog -and (-not $cc.Dialog.IsDisposed)) {
                if ($cc.CheckIpBtn) { $cc.CheckIpBtn.Enabled = $true }
                if ($res -and $res.Ok) {
                    $cc.PxLabel.ForeColor = [System.Drawing.Color]::FromArgb(74, 222, 128)
                } else {
                    $cc.PxLabel.ForeColor = [System.Drawing.Color]::FromArgb(248, 113, 113)
                }
                $cc.PxLabel.Text = if ($res -and $res.Message) { [string]$res.Message } else { "" }
            }
        }
        if ((Test-Path function:Test-BoxProxyConnectionAsync) -and (-not ((Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)))) {
            if ($c.CheckIpBtn) { $c.CheckIpBtn.Enabled = $false }
            [void](Test-BoxProxyConnectionAsync -RawProxy $pxChk -Control $c.Dialog -TaskKey "CtxBoxProxyTest" -OnComplete $onCtxPxDone)
        } else {
            $res = Test-BoxProxyConnection $pxChk
            & $onCtxPxDone $res
        }
    })

    $btnCancel.Add_Click({ param($s, $e) $s.FindForm().Close() })
    $btnSave.Add_Click({
        param($s, $e)
        $c = $s.FindForm().Tag
        $tgs = @($c.Targets)
        $newProxies = New-Object System.Collections.Generic.List[string]
        if ((-not $c.IsMulti) -or ($c.RadSingle -and $c.RadSingle.Checked)) {
            $pxVal = $c.SingleBox.Text.Trim()
            if ($pxVal -and ($pxVal -ine "Local") -and ($pxVal -ine "Direct")) {
                $sp = Parse-BoxProxySpec $pxVal
                if ($sp.Mode -eq "INVALID") {
                    [System.Windows.Forms.MessageBox]::Show((U "Proxy kh\u00f4ng \u0111\u00fang \u0111\u1ecbnh d\u1ea1ng: ") + $pxVal, (U "L\u1ed7i Proxy"), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                    return
                }
            } else {
                $pxVal = ""
            }
            for ($i = 0; $i -lt $tgs.Count; $i++) { $newProxies.Add($pxVal) }
        } else {
            $rawLines = @($c.ListBox.Text -split "`r?`n")
            if ($rawLines.Count -lt $tgs.Count) {
                while ($rawLines.Count -lt $tgs.Count) { $rawLines += "" }
            }
            for ($i = 0; $i -lt $tgs.Count; $i++) {
                $pxVal = ([string]$rawLines[$i]).Trim()
                if ($pxVal -and ($pxVal -ine "Local") -and ($pxVal -ine "Direct")) {
                    $sp = Parse-BoxProxySpec $pxVal
                    if ($sp.Mode -eq "INVALID") {
                        [System.Windows.Forms.MessageBox]::Show((U "D\u00f2ng ") + ($i + 1) + (U " sai \u0111\u1ecbnh d\u1ea1ng Proxy: ") + $pxVal, (U "L\u1ed7i Proxy"), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                        return
                    }
                } else {
                    $pxVal = ""
                }
                $newProxies.Add($pxVal)
            }
        }

        $metaNow = Get-AccountMeta
        for ($i = 0; $i -lt $tgs.Count; $i++) {
            $acc = $tgs[$i]
            $en = Ensure-AccountMetaEntry $metaNow $acc
            $en.Proxy = $newProxies[$i]
            $metaNow[$acc] = $en
        }
        Save-AccountMeta $metaNow

        $shouldSyncBp = (Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)
        if ($shouldSyncBp -or (-not (Test-Path function:Start-ZigpUiBackgroundPsWork))) {
            for ($i = 0; $i -lt $tgs.Count; $i++) {
                $acc = $tgs[$i]
                $en = $metaNow[$acc]
                $accDir = Join-Path $AccountsRoot $acc
                Update-AccountLauncherBat $acc $en
                Ensure-SandboxieBox $acc $accDir $true
            }
            Reload-SandboxieConfiguration

            try {
                [void](Export-BoxesProxifierProfile (Join-Path $ConfigRoot "RoK_PerBox_Proxies.ppx"))
                [void](Export-BoxesProxiFyreConfig (Join-Path $ConfigRoot "app-config.json"))
                [void](Install-OrSyncProxiFyreService $false)
            } catch {}
            if (Test-Path function:Refresh-AllBoxesGrid) { Refresh-AllBoxesGrid }
        } else {
            for ($i = 0; $i -lt $tgs.Count; $i++) {
                $acc = $tgs[$i]
                $en = $metaNow[$acc]
                Update-AccountLauncherBat $acc $en
            }
            $bgBpScript = @'
param($targetsArg, $ctxEnv)
foreach ($acc in @($targetsArg)) {
    if (-not $acc) { continue }
    $accDir = Join-Path $AccountsRoot $acc
    Ensure-SandboxieBox $acc $accDir $true
}
Reload-SandboxieConfiguration
return @{ Ok = $true }
'@
            Start-ZigpUiBackgroundPsWork -TaskKey "CtxBulkProxySbieSync" -ScriptBody $bgBpScript -Argument @($tgs) -Control $form -ReplacePending -OnComplete {
                param($bgRes)
                if (Test-Path function:Install-OrSyncProxiFyreServiceAsync) {
                    [void](Install-OrSyncProxiFyreServiceAsync -PromptBeforeAdmin $false -ForceSync $false -SkipLiveProbe $false -Control $form -TaskKey "CtxBulkProxyPfSync" -OnComplete {
                        param($pfRes)
                        if (Test-Path function:Refresh-AllBoxesGrid) { Refresh-AllBoxesGrid -Force }
                    })
                } elseif (Test-Path function:Refresh-AllBoxesGrid) {
                    Refresh-AllBoxesGrid -Force
                }
            }
            if (Test-Path function:Refresh-AllBoxesGrid) { Refresh-AllBoxesGrid }
        }

        Write-AppLog "PROXY" ((U "\u0110\u00e3 c\u1eadp nh\u1eadt Proxy cho ") + $tgs.Count + " Box.")
        $c.Dialog.Close()
    })

    if ($TestNoShow) { return $ctx }
    if ($form) { [void]$dlg.ShowDialog($form) } else { [void]$dlg.ShowDialog() }
}

function Show-BulkEditNoteDialog {
    param(
        [string[]]$targets = $null,
        [switch]$TestNoShow
    )
    if ($null -eq $targets -or $targets.Count -eq 0) {
        $targets = @(Get-SelectedBoxNamesFromGrid)
    }
    if ($targets.Count -eq 0) { return $null }

    $meta = Get-AccountMeta
    $n = $targets.Count
    $isMulti = ($n -gt 1)

    $dlg = New-Object System.Windows.Forms.Form
    $dlgH = if ($isMulti) { 354 } else { 196 }
    Initialize-ModernDialog $dlg ((U "S\u1eeda Note (") + $n + " Box)") 480 $dlgH

    $subTxt = if ($isMulti) {
        (U "\u0110ang ch\u1ecdn ") + $n + (U " Box: ") + ($targets[0] + ".." + $targets[$n - 1])
    } else {
        (U "Box \u0111ang ch\u1ecdn: ") + $targets[0]
    }
    $banner = New-FeatureBanner $dlg 0 0 480 "NOTE" (U "S\u1eeda Ghi ch\u00fa (Note)") $subTxt "menu_wrench" $script:UiPrimaryBlue

    $labels = @()
    foreach ($bn in $targets) {
        $en = Ensure-AccountMetaEntry $meta $bn
        $labels += [string]$en.Label
    }
    $allSame = $true
    for ($i = 1; $i -lt $labels.Count; $i++) {
        if ($labels[$i] -cne $labels[0]) { $allSame = $false; break }
    }

    $radSingle = $null
    $radList = $null
    $tbSingle = New-Object System.Windows.Forms.TextBox
    $tbSingle.BackColor = $BgLog
    $tbSingle.ForeColor = $FgWhite
    $tbSingle.BorderStyle = "FixedSingle"
    $tbSingle.Font = New-Object System.Drawing.Font("Segoe UI", 9.0)
    $tbList = $null

    if (-not $isMulti) {
        $lbl = New-Object System.Windows.Forms.Label
        $lbl.Text = U "N\u1ed9i dung Ghi ch\u00fa (Note):"
        $lbl.UseMnemonic = $false
        $lbl.ForeColor = $script:UiTextSub
        $lbl.Location = New-Object System.Drawing.Point(14, 60)
        $lbl.Size = New-Object System.Drawing.Size(452, 18)
        $dlg.Controls.Add($lbl)

        $tbSingle.Location = New-Object System.Drawing.Point(14, 84)
        $tbSingle.Size = New-Object System.Drawing.Size(452, 24)
        $tbSingle.Text = $labels[0]
        $dlg.Controls.Add($tbSingle)
    } else {
        $radSingle = New-UiToggleCard $dlg 14 58 452 26 ((U "\u00c1p d\u1ee5ng 1 Note cho to\u00e0n b\u1ed9 ") + "$n Box") "" $null $true $null $true
        $tbSingle.Location = New-Object System.Drawing.Point(34, 88)
        $tbSingle.Size = New-Object System.Drawing.Size(432, 24)
        $tbSingle.Text = if ($allSame) { $labels[0] } else { "" }

        $radList = New-UiToggleCard $dlg 14 120 452 26 ((U "M\u1ed7i d\u00f2ng 1 Note theo th\u1ee9 t\u1ef1 ") + "$n Box") "" $null $false $null $true
        $tbList = New-Object System.Windows.Forms.TextBox
        $tbList.Multiline = $true
        $tbList.ScrollBars = "Vertical"
        $tbList.AcceptsReturn = $true
        $tbList.BackColor = $BgLog
        $tbList.ForeColor = $FgWhite
        $tbList.BorderStyle = "FixedSingle"
        $tbList.Font = New-Object System.Drawing.Font("Segoe UI", 8.75)
        $tbList.Location = New-Object System.Drawing.Point(34, 150)
        $tbList.Size = New-Object System.Drawing.Size(432, 140)
        $tbList.Text = ($labels -join [Environment]::NewLine)
        $tbList.Enabled = $false

        $radSingle.Add_CheckedChanged({
            param($s, $e)
            $c = $s.FindForm().Tag
            if ($c.RadSingle.Checked) {
                $c.RadList.SetCheckedSilent($false)
                $c.SingleBox.Enabled = $true
                $c.ListBox.Enabled = $false
            }
        })
        $radList.Add_CheckedChanged({
            param($s, $e)
            $c = $s.FindForm().Tag
            if ($c.RadList.Checked) {
                $c.RadSingle.SetCheckedSilent($false)
                $c.SingleBox.Enabled = $false
                $c.ListBox.Enabled = $true
            }
        })
        $dlg.Controls.AddRange(@($tbSingle, $tbList))
    }

    $btnY = $dlgH - 46
    $btnSave = New-MinimalButton (U "L\u01b0u Note") 274 $btnY 106 32 $true
    $btnCancel = New-MinimalButton (U "H\u1ee7y") 386 $btnY 80 32 $false
    $dlg.Controls.AddRange(@($btnSave, $btnCancel))

    $ctx = @{
        Dialog       = $dlg
        Targets      = @($targets)
        IsMulti      = $isMulti
        RadSingle    = $radSingle
        RadList      = $radList
        SingleBox    = $tbSingle
        ListBox      = $tbList
        SaveButton   = $btnSave
        CancelButton = $btnCancel
    }
    $dlg.Tag = $ctx

    $btnCancel.Add_Click({ param($s, $e) $s.FindForm().Close() })
    $btnSave.Add_Click({
        param($s, $e)
        $c = $s.FindForm().Tag
        $tgs = @($c.Targets)
        $metaNow = Get-AccountMeta
        if ((-not $c.IsMulti) -or ($c.RadSingle -and $c.RadSingle.Checked)) {
            $val = $c.SingleBox.Text.Trim()
            foreach ($acc in $tgs) {
                $en = Ensure-AccountMetaEntry $metaNow $acc
                $en.Label = $val
                $metaNow[$acc] = $en
            }
        } else {
            $rawLines = @($c.ListBox.Text -split "`r?`n")
            for ($i = 0; $i -lt $tgs.Count; $i++) {
                $acc = $tgs[$i]
                $val = if ($i -lt $rawLines.Count) { ([string]$rawLines[$i]).Trim() } else { "" }
                $en = Ensure-AccountMetaEntry $metaNow $acc
                $en.Label = $val
                $metaNow[$acc] = $en
            }
        }
        Save-AccountMeta $metaNow
        Write-AppLog "NOTE" ((U "\u0110\u00e3 c\u1eadp nh\u1eadt Note cho ") + $tgs.Count + " Box.")
        if (Get-Command Refresh-AllBoxesGrid -ErrorAction SilentlyContinue) { Refresh-AllBoxesGrid }
        $c.Dialog.Close()
    })

    if ($TestNoShow) { return $ctx }
    if ($form) { [void]$dlg.ShowDialog($form) } else { [void]$dlg.ShowDialog() }
}

function Show-BindEmailDialog {
    param(
        [string[]]$targets = $null,
        [switch]$TestNoShow
    )
    if ($null -eq $targets -or $targets.Count -eq 0) {
        $targets = @(Get-SelectedBoxNamesFromGrid)
    }
    if ($targets.Count -eq 0) { return $null }

    $meta = Get-AccountMeta
    $n = $targets.Count
    $isMulti = ($n -gt 1)

    $dlg = New-Object System.Windows.Forms.Form
    $dlgH = if ($isMulti) { 376 } else { 270 }
    Initialize-ModernDialog $dlg ((U "Li\u00ean k\u1ebft mail (") + $n + " Box)") 500 $dlgH

    $subTxt = (U "M\u1edf trang #/limBindInfo qua SDK Lilith & t\u1ef1 \u0111i\u1ec1n Email cho ") + $n + " Box"
    $banner = New-FeatureBanner $dlg 0 0 500 "BIND_MAIL" (U "Li\u00ean k\u1ebft mail") $subTxt "menu_link_mail" $script:UiPrimaryBlue

    $tbEmail = $null
    $tbPass = $null
    $tbMulti = $null

    if (-not $isMulti) {
        $en0 = Ensure-AccountMetaEntry $meta $targets[0]
        $lEm = New-Object System.Windows.Forms.Label
        $lEm.Text = U "Email li\u00ean k\u1ebft:"
        $lEm.UseMnemonic = $false
        $lEm.ForeColor = $script:UiTextSub
        $lEm.Location = New-Object System.Drawing.Point(14, 60)
        $lEm.Size = New-Object System.Drawing.Size(472, 18)

        $tbEmail = New-Object System.Windows.Forms.TextBox
        $tbEmail.BackColor = $BgLog
        $tbEmail.ForeColor = $FgWhite
        $tbEmail.BorderStyle = "FixedSingle"
        $tbEmail.Location = New-Object System.Drawing.Point(14, 82)
        $tbEmail.Size = New-Object System.Drawing.Size(472, 24)
        if ($en0.Username -and ([string]$en0.Username -match '^[^@\s]+@[^@\s]+\.[^@\s]+$')) {
            $tbEmail.Text = [string]$en0.Username
        }

        $lPw = New-Object System.Windows.Forms.Label
        $lPw.Text = U "M\u1eadt kh\u1ea9u t\u00e0i kho\u1ea3n (t\u00f9y ch\u1ecdn - \u0111\u1ec3 tr\u1ed1ng n\u1ebfu ch\u1ec9 li\u00ean k\u1ebft Email):"
        $lPw.UseMnemonic = $false
        $lPw.ForeColor = $script:UiTextSub
        $lPw.Location = New-Object System.Drawing.Point(14, 116)
        $lPw.Size = New-Object System.Drawing.Size(472, 18)

        $tbPass = New-Object System.Windows.Forms.TextBox
        $tbPass.BackColor = $BgLog
        $tbPass.ForeColor = $FgWhite
        $tbPass.BorderStyle = "FixedSingle"
        $tbPass.UseSystemPasswordChar = $true
        $tbPass.Location = New-Object System.Drawing.Point(14, 138)
        $tbPass.Size = New-Object System.Drawing.Size(396, 24)

        $btnShow = New-MinimalButton (U "Hi\u1ec7n") 418 137 68 26 $false
        $btnShow.Add_Click({
            param($s, $e)
            $c = $s.FindForm().Tag
            $c.PassBox.UseSystemPasswordChar = (-not $c.PassBox.UseSystemPasswordChar)
            $s.Text = if ($c.PassBox.UseSystemPasswordChar) { U "Hi\u1ec7n" } else { U "\u1ea8n" }
        })
        $dlg.Controls.AddRange(@($lEm, $tbEmail, $lPw, $tbPass, $btnShow))
    } else {
        $lM = New-Object System.Windows.Forms.Label
        $lM.Text = (U "Nh\u1eadp danh s\u00e1ch ") + $n + (U " d\u00f2ng (email ho\u1eb7c email|m\u1eadt_kh\u1ea9u) theo th\u1ee9 t\u1ef1 Box:")
        $lM.UseMnemonic = $false
        $lM.ForeColor = $script:UiTextSub
        $lM.Location = New-Object System.Drawing.Point(14, 60)
        $lM.Size = New-Object System.Drawing.Size(472, 18)

        $tbMulti = New-Object System.Windows.Forms.TextBox
        $tbMulti.Multiline = $true
        $tbMulti.ScrollBars = "Vertical"
        $tbMulti.AcceptsReturn = $true
        $tbMulti.BackColor = $BgLog
        $tbMulti.ForeColor = $FgWhite
        $tbMulti.BorderStyle = "FixedSingle"
        $tbMulti.Font = New-Object System.Drawing.Font("Consolas", 8.75)
        $tbMulti.Location = New-Object System.Drawing.Point(14, 82)
        $tbMulti.Size = New-Object System.Drawing.Size(472, 186)
        $dlg.Controls.AddRange(@($lM, $tbMulti))
    }

    $launchY = if ($isMulti) { 278 } else { 174 }
    $chkLaunch = New-UiToggleCard $dlg 14 $launchY 472 28 (U "M\u1edf Box ch\u01b0a ch\u1ea1y ngay sau khi l\u01b0u l\u1ec7nh") "" $null $false

    $btnY = $dlgH - 46
    $btnApply = New-MinimalButton (U "Th\u1ef1c hi\u1ec7n") 284 $btnY 116 32 $true
    $btnCancel = New-MinimalButton (U "H\u1ee7y") 406 $btnY 80 32 $false
    $dlg.Controls.AddRange(@($btnApply, $btnCancel))

    $ctx = @{
        Dialog       = $dlg
        Targets      = @($targets)
        IsMulti      = $isMulti
        EmailBox     = $tbEmail
        PassBox      = $tbPass
        MultiBox     = $tbMulti
        LaunchCheck  = $chkLaunch
        ApplyButton  = $btnApply
        CancelButton = $btnCancel
    }
    $dlg.Tag = $ctx

    $btnCancel.Add_Click({ param($s, $e) $s.FindForm().Close() })
    $btnApply.Add_Click({
        param($s, $e)
        $c = $s.FindForm().Tag
        $tgs = @($c.Targets)
        $emailRx = '^[^@\s]+@[^@\s]+\.[^@\s]+$'
        $pairs = New-Object System.Collections.ArrayList
        if (-not $c.IsMulti) {
            $em = $c.EmailBox.Text.Trim()
            if ($em -notmatch $emailRx) {
                [System.Windows.Forms.MessageBox]::Show((U "Email kh\u00f4ng h\u1ee3p l\u1ec7!"), (U "L\u1ed7i Email"), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                return
            }
            [void]$pairs.Add(@{ Email = $em; Pass = [string]$c.PassBox.Text })
        } else {
            $rawLines = @($c.MultiBox.Text -split "`r?`n" | Where-Object { $_ -and $_.Trim() })
            if ($rawLines.Count -ne $tgs.Count) {
                [System.Windows.Forms.MessageBox]::Show((U "Vui l\u00f2ng nh\u1eadp \u0111\u00fang ") + $tgs.Count + (U " d\u00f2ng Email t\u01b0\u01a1ng \u1ee9ng ") + $tgs.Count + " Box!", (U "Thi\u1ebfu d\u1eef li\u1ec7u"), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                return
            }
            for ($i = 0; $i -lt $rawLines.Count; $i++) {
                $ln = $rawLines[$i].Trim()
                $parts = $ln.Split("|", 2)
                $em = $parts[0].Trim()
                $pw = if ($parts.Count -ge 2) { $parts[1] } else { "" }
                if ($em -notmatch $emailRx) {
                    [System.Windows.Forms.MessageBox]::Show((U "D\u00f2ng ") + ($i + 1) + (U " sai \u0111\u1ecbnh d\u1ea1ng Email: ") + $em, (U "L\u1ed7i Email"), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                    return
                }
                [void]$pairs.Add(@{ Email = $em; Pass = $pw })
            }
        }

        $runMap = Get-RunningAccountProcesses $false
        $queuedCnt = 0
        for ($i = 0; $i -lt $tgs.Count; $i++) {
            $acc = $tgs[$i]
            $p = $pairs[$i]
            [void](Enable-BoxBindEmailSave $acc $p.Email $p.Pass)
            if (-not $runMap.ContainsKey($acc)) { $queuedCnt++ }
        }
        if ($queuedCnt -gt 0) {
            Write-AppLog "ACCOUNT_OP" ((U "\u0110\u00e3 x\u1ebfp h\u00e0ng l\u1ec7nh Li\u00ean k\u1ebft mail cho ") + $queuedCnt + (U " Box (s\u1ebd t\u1ef1 ch\u1ea1y ngay khi v\u00e0o Game)"))
        } else {
            Write-AppLog "ACCOUNT_OP" ((U "\u0110\u00e3 g\u1eedi l\u1ec7nh Li\u00ean k\u1ebft mail cho ") + $tgs.Count + " Box.")
        }
        if ($c.LaunchCheck.Checked) {
            Invoke-LaunchStoppedBoxesAfterAccountOp $tgs
        }
        if (Get-Command Refresh-AllBoxesGrid -ErrorAction SilentlyContinue) { Refresh-AllBoxesGrid }
        $c.Dialog.Close()
    })

    if ($TestNoShow) { return $ctx }
    if ($form) { [void]$dlg.ShowDialog($form) } else { [void]$dlg.ShowDialog() }
}

function Show-SetPasswordDialog {
    param(
        [string[]]$targets = $null,
        [switch]$TestNoShow
    )
    if ($null -eq $targets -or $targets.Count -eq 0) {
        $targets = @(Get-SelectedBoxNamesFromGrid)
    }
    if ($targets.Count -eq 0) { return $null }

    $n = $targets.Count
    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg ((U "C\u00e0i m\u1eadt kh\u1ea9u (") + $n + " Box)") 500 356

    $subTxt = (U "C\u00e0i m\u1eadt kh\u1ea9u c\u1ea5p 2 ng\u1ea7m ho\u1eb7c m\u1eadt kh\u1ea9u t\u00e0i kho\u1ea3n Lilith cho ") + $n + " Box"
    $banner = New-FeatureBanner $dlg 0 0 500 "SET_PWD" (U "C\u00e0i m\u1eadt kh\u1ea9u") $subTxt "menu_key" $script:UiPrimaryBlue

    $radSecond = New-UiToggleCard $dlg 14 58 472 28 (U "M\u1eadt kh\u1ea9u c\u1ea5p 2 trong Game (Ng\u1ea7m 100%, 6-12 k\u00fd t\u1ef1 ch\u1eef/s\u1ed1)") "" $null $true $null $true
    $radAccount = New-UiToggleCard $dlg 14 88 472 28 (U "M\u1eadt kh\u1ea9u T\u00e0i kho\u1ea3n Lilith (M\u1edf trang t\u00e0i kho\u1ea3n SDK)") "" $null $false $null $true

    $lNew = New-Object System.Windows.Forms.Label
    $lNew.Text = U "M\u1eadt kh\u1ea9u m\u1edbi:"
    $lNew.UseMnemonic = $false
    $lNew.ForeColor = $script:UiTextSub
    $lNew.Location = New-Object System.Drawing.Point(14, 126)
    $lNew.Size = New-Object System.Drawing.Size(472, 18)

    $tbNew = New-Object System.Windows.Forms.TextBox
    $tbNew.BackColor = $BgLog
    $tbNew.ForeColor = $FgWhite
    $tbNew.BorderStyle = "FixedSingle"
    $tbNew.UseSystemPasswordChar = $true
    $tbNew.Location = New-Object System.Drawing.Point(14, 148)
    $tbNew.Size = New-Object System.Drawing.Size(396, 24)

    $btnShow = New-MinimalButton (U "Hi\u1ec7n") 418 147 68 26 $false

    $lOld = New-Object System.Windows.Forms.Label
    $lOld.Text = U "M\u1eadt kh\u1ea9u c\u0169 (ch\u1ec9 d\u00f9ng khi \u0110\u1ed5i MK c\u1ea5p 2 \u0111\u00e3 c\u00e0i):"
    $lOld.UseMnemonic = $false
    $lOld.ForeColor = $script:UiTextSub
    $lOld.Location = New-Object System.Drawing.Point(14, 182)
    $lOld.Size = New-Object System.Drawing.Size(472, 18)

    $tbOld = New-Object System.Windows.Forms.TextBox
    $tbOld.BackColor = $BgLog
    $tbOld.ForeColor = $FgWhite
    $tbOld.BorderStyle = "FixedSingle"
    $tbOld.UseSystemPasswordChar = $true
    $tbOld.Location = New-Object System.Drawing.Point(14, 204)
    $tbOld.Size = New-Object System.Drawing.Size(472, 24)

    $chkLaunch = New-UiToggleCard $dlg 14 242 472 28 (U "M\u1edf Box ch\u01b0a ch\u1ea1y ngay sau khi l\u01b0u l\u1ec7nh") "" $null $false

    $btnApply = New-MinimalButton (U "Th\u1ef1c hi\u1ec7n") 284 310 116 32 $true
    $btnCancel = New-MinimalButton (U "H\u1ee7y") 406 310 80 32 $false
    $dlg.Controls.AddRange(@($lNew, $tbNew, $btnShow, $lOld, $tbOld, $btnApply, $btnCancel))

    $ctx = @{
        Dialog       = $dlg
        Targets      = @($targets)
        SecondRadio  = $radSecond
        AccountRadio = $radAccount
        NewPwdBox    = $tbNew
        OldPwdBox    = $tbOld
        LaunchCheck  = $chkLaunch
        ApplyButton  = $btnApply
        CancelButton = $btnCancel
    }
    $dlg.Tag = $ctx

    $btnShow.Add_Click({
        param($s, $e)
        $c = $s.FindForm().Tag
        $hide = (-not $c.NewPwdBox.UseSystemPasswordChar)
        $c.NewPwdBox.UseSystemPasswordChar = $hide
        $c.OldPwdBox.UseSystemPasswordChar = $hide
        $s.Text = if ($hide) { U "Hi\u1ec7n" } else { U "\u1ea8n" }
    })
    $radSecond.Add_CheckedChanged({
        param($s, $e)
        $c = $s.FindForm().Tag
        if ($c.SecondRadio.Checked) {
            $c.AccountRadio.SetCheckedSilent($false)
            $c.OldPwdBox.Enabled = $true
        }
    })
    $radAccount.Add_CheckedChanged({
        param($s, $e)
        $c = $s.FindForm().Tag
        if ($c.AccountRadio.Checked) {
            $c.SecondRadio.SetCheckedSilent($false)
            $c.OldPwdBox.Enabled = $false
        }
    })
    $btnCancel.Add_Click({ param($s, $e) $s.FindForm().Close() })
    $btnApply.Add_Click({
        param($s, $e)
        $c = $s.FindForm().Tag
        $tgs = @($c.Targets)
        $mode = if ($c.SecondRadio.Checked) { "SECOND" } else { "ACCOUNT" }
        $newPwd = [string]$c.NewPwdBox.Text
        $oldPwd = [string]$c.OldPwdBox.Text
        if ($mode -eq "SECOND") {
            if ($newPwd -notmatch '^[0-9a-zA-Z]{6,12}$') {
                [System.Windows.Forms.MessageBox]::Show((U "M\u1eadt kh\u1ea9u c\u1ea5p 2 ph\u1ea3i d\u00e0i 6-12 k\u00fd t\u1ef1 v\u00e0 ch\u1ec9 g\u1ed3m ch\u1eef/s\u1ed1 (a-z, A-Z, 0-9)!"), (U "Sai \u0111\u1ecbnh d\u1ea1ng M\u1eadt kh\u1ea9u"), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                return
            }
        } else {
            if ([string]::IsNullOrWhiteSpace($newPwd)) {
                [System.Windows.Forms.MessageBox]::Show((U "Vui l\u00f2ng nh\u1eadp M\u1eadt kh\u1ea9u m\u1edbi cho t\u00e0i kho\u1ea3n Lilith!"), (U "Thi\u1ebfu M\u1eadt kh\u1ea9u"), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                return
            }
        }

        $runMap = Get-RunningAccountProcesses $false
        $queuedCnt = 0
        foreach ($acc in $tgs) {
            [void](Enable-BoxSetPasswordSave $acc $mode $newPwd $oldPwd)
            if (-not $runMap.ContainsKey($acc)) { $queuedCnt++ }
        }
        if ($queuedCnt -gt 0) {
            Write-AppLog "ACCOUNT_OP" ((U "\u0110\u00e3 x\u1ebfp h\u00e0ng l\u1ec7nh C\u00e0i m\u1eadt kh\u1ea9u cho ") + $queuedCnt + (U " Box (s\u1ebd t\u1ef1 ch\u1ea1y ngay khi v\u00e0o Game)"))
        } else {
            Write-AppLog "ACCOUNT_OP" ((U "\u0110\u00e3 g\u1eedi l\u1ec7nh C\u00e0i m\u1eadt kh\u1ea9u [") + $mode + "] cho " + $tgs.Count + " Box.")
        }
        if ($c.LaunchCheck.Checked) {
            Invoke-LaunchStoppedBoxesAfterAccountOp $tgs
        }
        if (Get-Command Refresh-AllBoxesGrid -ErrorAction SilentlyContinue) { Refresh-AllBoxesGrid }
        $c.Dialog.Close()
    })

    if ($TestNoShow) { return $ctx }
    if ($form) { [void]$dlg.ShowDialog($form) } else { [void]$dlg.ShowDialog() }
}

function Expand-GovernorNamePattern([string]$pattern, [string]$accName) {
    $boxNum = if ($accName -match '(\d+)') { $matches[1] } else { $accName }
    $out = $pattern.Replace("{BOX}", $boxNum)
    if ($out.Contains("{RND4}")) {
        $chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
        $rng = New-Object System.Random ([Guid]::NewGuid().GetHashCode())
        $rnd = ""
        for ($i = 0; $i -lt 4; $i++) {
            $rnd += $chars[$rng.Next(0, $chars.Length)]
        }
        $out = $out.Replace("{RND4}", $rnd)
    }
    return $out.Trim()
}

function Show-RenameGovernorDialog {
    param(
        [string[]]$targets = $null,
        [switch]$TestNoShow
    )
    if ($null -eq $targets -or $targets.Count -eq 0) {
        $targets = @(Get-SelectedBoxNamesFromGrid)
    }
    if ($targets.Count -eq 0) { return $null }

    $n = $targets.Count
    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg ((U "\u0110\u1ed5i t\u00ean Th\u1ed1ng \u0110\u1ed1c (") + $n + " Box)") 500 416

    $subTxt = (U "D\u00f9ng Th\u1ebb \u0110\u1ed5i T\u00ean (ID 133) ng\u1ea7m 100%, m\u1eb7c \u0111\u1ecbnh 0 t\u1ed1n Gem cho ") + $n + " Box"
    $banner = New-FeatureBanner $dlg 0 0 500 "RENAME" (U "\u0110\u1ed5i t\u00ean Th\u1ed1ng \u0110\u1ed1c") $subTxt "menu_wrench" $script:UiPrimaryBlue

    $radPattern = New-UiToggleCard $dlg 14 58 472 26 (U "Theo m\u1eabu / Ti\u1ec1n t\u1ed1 ({BOX} = s\u1ed1 Box, {RND4} = ng\u1eabu nhi\u00ean 4 k\u00fd t\u1ef1)") "" $null $true $null $true
    $tbPattern = New-Object System.Windows.Forms.TextBox
    $tbPattern.BackColor = $BgLog
    $tbPattern.ForeColor = $FgWhite
    $tbPattern.BorderStyle = "FixedSingle"
    $tbPattern.Location = New-Object System.Drawing.Point(34, 88)
    $tbPattern.Size = New-Object System.Drawing.Size(452, 24)
    $tbPattern.Text = "Zigp_{BOX}"

    $radList = New-UiToggleCard $dlg 14 118 472 26 ((U "Danh s\u00e1ch t\u1eebng d\u00f2ng (kh\u1edbp th\u1ee9 t\u1ef1 ") + "$n Box)") "" $null $false $null $true
    $tbList = New-Object System.Windows.Forms.TextBox
    $tbList.Multiline = $true
    $tbList.ScrollBars = "Vertical"
    $tbList.AcceptsReturn = $true
    $tbList.BackColor = $BgLog
    $tbList.ForeColor = $FgWhite
    $tbList.BorderStyle = "FixedSingle"
    $tbList.Location = New-Object System.Drawing.Point(34, 148)
    $tbList.Size = New-Object System.Drawing.Size(452, 102)
    $tbList.Enabled = $false

    $chkAllowGem = New-UiToggleCard $dlg 14 260 472 28 (U "Cho ph\u00e9p d\u00f9ng Gem n\u1ebfu h\u1ebft Th\u1ebb \u0110\u1ed5i T\u00ean (M\u1eb7c \u0111\u1ecbnh T\u1eaft = 0 t\u1ed1n Gem)") "" $null $false
    $chkAutoSuffix = New-UiToggleCard $dlg 14 292 472 28 (U "T\u1ef1 th\u00eam h\u1eadu t\u1ed1 ng\u1eabu nhi\u00ean n\u1ebfu b\u1ecb tr\u00f9ng t\u00ean") "" $null $true
    $chkLaunch = New-UiToggleCard $dlg 14 324 472 28 (U "M\u1edf Box ch\u01b0a ch\u1ea1y ngay sau khi l\u01b0u l\u1ec7nh") "" $null $false

    $btnApply = New-MinimalButton (U "\u0110\u1ed5i t\u00ean") 284 370 116 32 $true
    $btnCancel = New-MinimalButton (U "H\u1ee7y") 406 370 80 32 $false
    $dlg.Controls.AddRange(@($tbPattern, $tbList, $btnApply, $btnCancel))

    $ctx = @{
        Dialog          = $dlg
        Targets         = @($targets)
        PatternRadio    = $radPattern
        PatternBox      = $tbPattern
        ListRadio       = $radList
        ListBox         = $tbList
        AllowGemCheck   = $chkAllowGem
        AutoSuffixCheck = $chkAutoSuffix
        LaunchCheck     = $chkLaunch
        ApplyButton     = $btnApply
        CancelButton    = $btnCancel
    }
    $dlg.Tag = $ctx

    $radPattern.Add_CheckedChanged({
        param($s, $e)
        $c = $s.FindForm().Tag
        if ($c.PatternRadio.Checked) {
            $c.ListRadio.SetCheckedSilent($false)
            $c.PatternBox.Enabled = $true
            $c.ListBox.Enabled = $false
        }
    })
    $radList.Add_CheckedChanged({
        param($s, $e)
        $c = $s.FindForm().Tag
        if ($c.ListRadio.Checked) {
            $c.PatternRadio.SetCheckedSilent($false)
            $c.PatternBox.Enabled = $false
            $c.ListBox.Enabled = $true
        }
    })
    $btnCancel.Add_Click({ param($s, $e) $s.FindForm().Close() })
    $btnApply.Add_Click({
        param($s, $e)
        $c = $s.FindForm().Tag
        $tgs = @($c.Targets)
        $names = New-Object System.Collections.Generic.List[string]
        if ($c.PatternRadio.Checked) {
            $pat = $c.PatternBox.Text.Trim()
            if (-not $pat) {
                [System.Windows.Forms.MessageBox]::Show((U "Vui l\u00f2ng nh\u1eadp m\u1eabu t\u00ean!"), (U "Thi\u1ebfu t\u00ean"), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                return
            }
            foreach ($acc in $tgs) {
                $nm = Expand-GovernorNamePattern $pat $acc
                if (-not $nm) {
                    [System.Windows.Forms.MessageBox]::Show((U "T\u00ean sinh ra cho [") + $acc + (U "] kh\u00f4ng h\u1ee3p l\u1ec7!"), (U "L\u1ed7i t\u00ean"), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                    return
                }
                $names.Add($nm)
            }
        } else {
            $rawLines = @($c.ListBox.Text -split "`r?`n" | Where-Object { $_ -and $_.Trim() })
            if ($rawLines.Count -ne $tgs.Count) {
                [System.Windows.Forms.MessageBox]::Show((U "Vui l\u00f2ng nh\u1eadp \u0111\u00fang ") + $tgs.Count + (U " d\u00f2ng t\u00ean t\u01b0\u01a1ng \u1ee9ng ") + $tgs.Count + " Box!", (U "Thi\u1ebfu d\u1eef li\u1ec7u"), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                return
            }
            foreach ($ln in $rawLines) { $names.Add($ln.Trim()) }
        }

        $allowGem = [bool]$c.AllowGemCheck.Checked
        $autoSuffix = [bool]$c.AutoSuffixCheck.Checked
        $runMap = Get-RunningAccountProcesses $false
        $queuedCnt = 0
        for ($i = 0; $i -lt $tgs.Count; $i++) {
            $acc = $tgs[$i]
            [void](Enable-BoxRenameSave $acc $names[$i] $allowGem $autoSuffix)
            if (-not $runMap.ContainsKey($acc)) { $queuedCnt++ }
        }
        if ($queuedCnt -gt 0) {
            Write-AppLog "ACCOUNT_OP" ((U "\u0110\u00e3 x\u1ebfp h\u00e0ng l\u1ec7nh \u0110\u1ed5i t\u00ean cho ") + $queuedCnt + (U " Box (s\u1ebd t\u1ef1 ch\u1ea1y ngay khi v\u00e0o Game)"))
        } else {
            Write-AppLog "ACCOUNT_OP" ((U "\u0110\u00e3 g\u1eedi l\u1ec7nh \u0110\u1ed5i t\u00ean cho ") + $tgs.Count + " Box.")
        }
        if ($c.LaunchCheck.Checked) {
            Invoke-LaunchStoppedBoxesAfterAccountOp $tgs
        }
        if (Get-Command Refresh-AllBoxesGrid -ErrorAction SilentlyContinue) { Refresh-AllBoxesGrid }
        $c.Dialog.Close()
    })

    if ($TestNoShow) { return $ctx }
    if ($form) { [void]$dlg.ShowDialog($form) } else { [void]$dlg.ShowDialog() }
}

function Show-CityEditorDialog {
    param(
        [string[]]$targets = $null,
        [switch]$TestNoShow
    )
    if ($null -eq $targets -or $targets.Count -eq 0) {
        $targets = @(Get-SelectedBoxNamesFromGrid)
    }
    if ($targets.Count -eq 0) { return $null }

    $n = $targets.Count
    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg ((U "Bi\u00ean t\u1eadp th\u00e0nh ph\u1ed1 (") + $n + " Box)") 520 296

    $subTxt = (U "S\u1eafp x\u1ebfp b\u1ed1 c\u1ee5c th\u00e0nh ph\u1ed1 ng\u1ea7m 100% (0 popup, 0 x\u00f3a v\u1eadt ph\u1ea9m) cho ") + $n + " Box"
    $banner = New-FeatureBanner $dlg 0 0 520 "CITY_EDIT" (U "Bi\u00ean t\u1eadp th\u00e0nh ph\u1ed1") $subTxt "menu_wrench" $script:UiPrimaryBlue

    $radAuto = New-UiToggleCard $dlg 14 58 492 28 (U "T\u1ef1 \u0111\u1ed9ng s\u1eafp x\u1ebfp th\u00e0nh ph\u1ed1 g\u1ecdn \u0111\u1eb9p (Ph\u00e2n khu + C\u1ea5t v\u1eadt c\u1ea3n v\u00e0o Kho)") "" $null $true $null $true
    $radSlot = New-UiToggleCard $dlg 14 92 346 28 (U "K\u00edch ho\u1ea1t Slot B\u1ed1 c\u1ee5c \u0111\u00e3 l\u01b0u trong Game:") "" $null $false $null $true
    $cmbSlot = New-UiSelectBox $dlg 368 93 138 26 @("Slot 1", "Slot 2", "Slot 3", "Slot 4", "Slot 5", "Slot 6") 0
    $cmbSlot.Enabled = $false
    $radOpenUi = New-UiToggleCard $dlg 14 126 492 28 (U "M\u1edf giao di\u1ec7n Bi\u00ean t\u1eadp Th\u00e0nh ph\u1ed1 tr\u1ef1c ti\u1ebfp trong Game") "" $null $false $null $true

    $chkLaunch = New-UiToggleCard $dlg 14 166 492 28 (U "M\u1edf Box ch\u01b0a ch\u1ea1y ngay sau khi l\u01b0u l\u1ec7nh") "" $null $false

    $btnApply = New-MinimalButton (U "Th\u1ef1c hi\u1ec7n") 304 250 116 32 $true
    $btnCancel = New-MinimalButton (U "H\u1ee7y") 426 250 80 32 $false
    $dlg.Controls.AddRange(@($btnApply, $btnCancel))

    $ctx = @{
        Dialog       = $dlg
        Targets      = @($targets)
        AutoRadio    = $radAuto
        SlotRadio    = $radSlot
        SlotSelect   = $cmbSlot
        OpenUiRadio  = $radOpenUi
        LaunchCheck  = $chkLaunch
        ApplyButton  = $btnApply
        CancelButton = $btnCancel
    }
    $dlg.Tag = $ctx

    $radAuto.Add_CheckedChanged({
        param($s, $e)
        $c = $s.FindForm().Tag
        if ($c.AutoRadio.Checked) {
            $c.SlotRadio.SetCheckedSilent($false)
            $c.OpenUiRadio.SetCheckedSilent($false)
            $c.SlotSelect.Enabled = $false
        }
    })
    $radSlot.Add_CheckedChanged({
        param($s, $e)
        $c = $s.FindForm().Tag
        if ($c.SlotRadio.Checked) {
            $c.AutoRadio.SetCheckedSilent($false)
            $c.OpenUiRadio.SetCheckedSilent($false)
            $c.SlotSelect.Enabled = $true
        }
    })
    $radOpenUi.Add_CheckedChanged({
        param($s, $e)
        $c = $s.FindForm().Tag
        if ($c.OpenUiRadio.Checked) {
            $c.AutoRadio.SetCheckedSilent($false)
            $c.SlotRadio.SetCheckedSilent($false)
            $c.SlotSelect.Enabled = $false
        }
    })
    $btnCancel.Add_Click({ param($s, $e) $s.FindForm().Close() })
    $btnApply.Add_Click({
        param($s, $e)
        $c = $s.FindForm().Tag
        $tgs = @($c.Targets)
        $mode = "AUTO_ARRANGE"
        $slotIdx = 0
        if ($c.SlotRadio.Checked) {
            $mode = "ENABLE_SLOT"
            $slotIdx = [Math]::Max(1, [Math]::Min(6, ([int]$c.SlotSelect.SelectedIndex + 1)))
        } elseif ($c.OpenUiRadio.Checked) {
            $mode = "OPEN_UI"
        }

        $runMap = Get-RunningAccountProcesses $false
        $queuedCnt = 0
        foreach ($acc in $tgs) {
            [void](Enable-BoxCityEditSave $acc $mode $slotIdx)
            if (-not $runMap.ContainsKey($acc)) { $queuedCnt++ }
        }
        if ($queuedCnt -gt 0) {
            Write-AppLog "ACCOUNT_OP" ((U "\u0110\u00e3 x\u1ebfp h\u00e0ng l\u1ec7nh Bi\u00ean t\u1eadp th\u00e0nh ph\u1ed1 [") + $mode + (U "] cho ") + $queuedCnt + (U " Box (s\u1ebd t\u1ef1 ch\u1ea1y ngay khi v\u00e0o Game)"))
        } else {
            Write-AppLog "ACCOUNT_OP" ((U "\u0110\u00e3 g\u1eedi l\u1ec7nh Bi\u00ean t\u1eadp th\u00e0nh ph\u1ed1 [") + $mode + "] cho " + $tgs.Count + " Box.")
        }
        if ($c.LaunchCheck.Checked) {
            Invoke-LaunchStoppedBoxesAfterAccountOp $tgs
        }
        if (Get-Command Refresh-AllBoxesGrid -ErrorAction SilentlyContinue) { Refresh-AllBoxesGrid }
        $c.Dialog.Close()
    })

    if ($TestNoShow) { return $ctx }
    if ($form) { [void]$dlg.ShowDialog($form) } else { [void]$dlg.ShowDialog() }
}

function Show-BirthdayGiftDialog {
    param(
        [string[]]$targets = $null,
        [switch]$TestNoShow
    )
    if ($null -eq $targets -or $targets.Count -eq 0) {
        $targets = @(Get-SelectedBoxNamesFromGrid)
    }
    if ($targets.Count -eq 0) { return $null }

    $n = $targets.Count
    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg ((U "Nh\u1eadn qu\u00e0 sinh nh\u1eadt (") + $n + " Box)") 520 314

    $subTxt = (U "Qu\u00e9t Th\u01b0 h\u1ec7 th\u1ed1ng + Qu\u00e0 VIP + Qu\u00e0 S\u1ef1 ki\u1ec7n mi\u1ec5n ph\u00ed (0 Gem) & Giftcode cho ") + $n + " Box"
    $banner = New-FeatureBanner $dlg 0 0 520 "BIRTHDAY" (U "Nh\u1eadn qu\u00e0 sinh nh\u1eadt") $subTxt "menu_gift" $script:UiPrimaryBlue

    $chkClaimInGame = New-UiToggleCard $dlg 14 58 492 28 (U "T\u1ef1 \u0111\u1ed9ng nh\u1eadn to\u00e0n b\u1ed9 Qu\u00e0 Th\u01b0 H\u1ec7 th\u1ed1ng + Qu\u00e0 VIP + Qu\u00e0 S\u1ef1 ki\u1ec7n mi\u1ec5n ph\u00ed (0 Gem)") "" $null $true
    $chkUseCdKey = New-UiToggleCard $dlg 14 92 492 28 (U "\u0110\u1ed5i Giftcode Sinh nh\u1eadt / S\u1ef1 ki\u1ec7n (t\u00f9y ch\u1ecdn):") "" $null $false

    $tbCdKey = New-Object System.Windows.Forms.TextBox
    $tbCdKey.BackColor = $BgLog
    $tbCdKey.ForeColor = $FgWhite
    $tbCdKey.BorderStyle = "FixedSingle"
    $tbCdKey.Font = New-Object System.Drawing.Font("Consolas", 9.0)
    $tbCdKey.Location = New-Object System.Drawing.Point(34, 124)
    $tbCdKey.Size = New-Object System.Drawing.Size(472, 24)
    $tbCdKey.Enabled = $false
    $dlg.Controls.Add($tbCdKey)

    $chkOpenVipWeb = New-UiToggleCard $dlg 14 156 492 28 (U "M\u1edf c\u1ed5ng Qu\u00e0 VIP / CSKH Lilith (PSPLua) n\u1ebfu c\u00f3 qu\u00e0 web") "" $null $false
    $chkLaunch = New-UiToggleCard $dlg 14 190 492 28 (U "M\u1edf Box ch\u01b0a ch\u1ea1y ngay sau khi l\u01b0u l\u1ec7nh") "" $null $false

    $btnApply = New-MinimalButton (U "Nh\u1eadn qu\u00e0") 304 268 116 32 $true
    $btnCancel = New-MinimalButton (U "H\u1ee7y") 426 268 80 32 $false
    $dlg.Controls.AddRange(@($btnApply, $btnCancel))

    $ctx = @{
        Dialog       = $dlg
        Targets      = @($targets)
        ClaimCheck   = $chkClaimInGame
        CdKeyCheck   = $chkUseCdKey
        CdKeyBox     = $tbCdKey
        OpenWebCheck = $chkOpenVipWeb
        LaunchCheck  = $chkLaunch
        ApplyButton  = $btnApply
        CancelButton = $btnCancel
    }
    $dlg.Tag = $ctx

    $chkUseCdKey.Add_CheckedChanged({
        param($s, $e)
        $c = $s.FindForm().Tag
        $c.CdKeyBox.Enabled = [bool]$c.CdKeyCheck.Checked
    })
    $btnCancel.Add_Click({ param($s, $e) $s.FindForm().Close() })
    $btnApply.Add_Click({
        param($s, $e)
        $c = $s.FindForm().Tag
        $tgs = @($c.Targets)
        $claimInGame = [bool]$c.ClaimCheck.Checked
        $cdKey = if ($c.CdKeyCheck.Checked) { $c.CdKeyBox.Text.Trim() } else { "" }
        $openVipWeb = [bool]$c.OpenWebCheck.Checked

        if ($c.CdKeyCheck.Checked -and (-not $cdKey)) {
            [System.Windows.Forms.MessageBox]::Show((U "Vui l\u00f2ng nh\u1eadp m\u00e3 Giftcode ho\u1eb7c b\u1ecf ch\u1ecdn m\u1ee5c \u0110\u1ed5i Giftcode!"), (U "Thi\u1ebfu Giftcode"), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            return
        }
        if ((-not $claimInGame) -and (-not $cdKey) -and (-not $openVipWeb)) {
            [System.Windows.Forms.MessageBox]::Show((U "Vui l\u00f2ng ch\u1ecdn \u00edt nh\u1ea5t 1 t\u00f9y ch\u1ecdn nh\u1eadn qu\u00e0!"), (U "Ch\u01b0a ch\u1ecdn"), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            return
        }

        $runMap = Get-RunningAccountProcesses $false
        $queuedCnt = 0
        foreach ($acc in $tgs) {
            [void](Enable-BoxBirthdayGiftSave $acc $claimInGame $cdKey $openVipWeb)
            if (-not $runMap.ContainsKey($acc)) { $queuedCnt++ }
        }
        if ($queuedCnt -gt 0) {
            Write-AppLog "ACCOUNT_OP" ((U "\u0110\u00e3 x\u1ebfp h\u00e0ng l\u1ec7nh Nh\u1eadn qu\u00e0 sinh nh\u1eadt cho ") + $queuedCnt + (U " Box (s\u1ebd t\u1ef1 ch\u1ea1y ngay khi v\u00e0o Game)"))
        } else {
            Write-AppLog "ACCOUNT_OP" ((U "\u0110\u00e3 g\u1eedi l\u1ec7nh Nh\u1eadn qu\u00e0 sinh nh\u1eadt cho ") + $tgs.Count + " Box.")
        }
        if ($c.LaunchCheck.Checked) {
            Invoke-LaunchStoppedBoxesAfterAccountOp $tgs
        }
        if (Get-Command Refresh-AllBoxesGrid -ErrorAction SilentlyContinue) { Refresh-AllBoxesGrid }
        $c.Dialog.Close()
    })

    if ($TestNoShow) { return $ctx }
    if ($form) { [void]$dlg.ShowDialog($form) } else { [void]$dlg.ShowDialog() }
}
