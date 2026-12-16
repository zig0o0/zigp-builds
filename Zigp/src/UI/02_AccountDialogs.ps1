# ==============================================================================
# UI 02: ACCOUNT, BATCH BOX, PROXY MANAGER, MAIL READER & SYSOPT DIALOGS
# ==============================================================================
function New-StyledGrid([bool]$multiSelect = $false) {
    $dgv = New-Object System.Windows.Forms.DataGridView
    Style-DarkGrid $dgv $multiSelect
    return $dgv
}


function Show-GameMailReaderDialog($accName) {
    if (-not $accName) { return }
    $mailDir = Join-Path $AccountsRoot "$accName\save\mailcache"
    $files = @()
    if (Test-Path $mailDir) {
        $files = @(Get-ChildItem -Path $mailDir -Filter "Persistent.Mail.*" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    }
    if ($files.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show(
            (U "Box [") + $accName + (U "] hi\u1ec7n ch\u01b0a c\u00f3 file th\u01b0 n\u00e0o trong save\\mailcache."),
            (U "H\u1ed9p th\u01b0 tr\u1ed1ng")
        )
        return
    }

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg ((U "H\u1ed9p Th\u01b0 Th\u1ef1c T\u1ebf Trong Game (save\\mailcache) - ") + $accName) 620 420

    $tb = New-Object System.Windows.Forms.TextBox
    $tb.Multiline = $true
    $tb.ReadOnly = $true
    $tb.ScrollBars = "Vertical"
    $tb.Dock = "Fill"
    $tb.BackColor = $BgLog
    $tb.ForeColor = $FgWhite
    $tb.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)

    $sb = New-Object System.Text.StringBuilder
    foreach ($f in $files) {
        $md = Parse-RoKSaveKeyValues $f.FullName
        [void]$sb.AppendLine("==================================================================")
        [void]$sb.AppendLine("File: $($f.Name) | Unread: $($md['unread']) | Server: $($md['serverId'])")
        if ($md['title']) { [void]$sb.AppendLine("Tieu de : $($md['title'])") }
        if ($md['subTitle']) { [void]$sb.AppendLine("Tom tat : $($md['subTitle'])") }
        if ($md['content']) {
            $cleanBody = ($md['content'] -replace '<[^>]+>', '')
            [void]$sb.AppendLine("Noi dung: $cleanBody")
        }
        [void]$sb.AppendLine("")
    }
    $tb.Text = $sb.ToString()
    $dlg.Controls.Add($tb)
    [void]$dlg.ShowDialog($form)
}

function Sync-EditAccountModeUi([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $isEx = ($ctx.State.Mode -eq "EXISTING")
    $ctx.GuestBadge.Visible = (-not $isEx)
    $ctx.SwitchToCredBtn.Visible = (-not $isEx)
    $ctx.UserLabel.Visible = $isEx
    $ctx.UserText.Visible = $isEx
    $ctx.PassLabel.Visible = $isEx
    $ctx.PassText.Visible = $isEx
    $ctx.ShowPassBtn.Visible = $isEx

    if ($isEx) {
        $stRaw = if ($ctx.Entry.LoginStatus) { [string]$ctx.Entry.LoginStatus } else { "PENDING" }
        $rsnRaw = if ($ctx.Entry.LoginStatusReason) { " (" + [string]$ctx.Entry.LoginStatusReason + ")" } else { "" }
        $ctx.LoginBadge.Text = $stRaw + $rsnRaw
        switch ($stRaw.ToUpperInvariant()) {
            "LOGGED_IN"   { $ctx.LoginBadge.BackColor = $StatusGreen; $ctx.LoginBadge.ForeColor = [System.Drawing.Color]::FromArgb(110, 231, 183) }
            "MANUAL_AUTH" { $ctx.LoginBadge.BackColor = [System.Drawing.Color]::FromArgb(74, 48, 12); $ctx.LoginBadge.ForeColor = [System.Drawing.Color]::FromArgb(253, 224, 71) }
            "FAILED"      { $ctx.LoginBadge.BackColor = [System.Drawing.Color]::FromArgb(82, 22, 28); $ctx.LoginBadge.ForeColor = [System.Drawing.Color]::FromArgb(252, 165, 165) }
            "LOGGING_IN"  { $ctx.LoginBadge.BackColor = [System.Drawing.Color]::FromArgb(20, 40, 74); $ctx.LoginBadge.ForeColor = [System.Drawing.Color]::FromArgb(147, 197, 253) }
            "LAUNCHING"   { $ctx.LoginBadge.BackColor = [System.Drawing.Color]::FromArgb(20, 40, 74); $ctx.LoginBadge.ForeColor = [System.Drawing.Color]::FromArgb(147, 197, 253) }
            default       { $ctx.LoginBadge.BackColor = [System.Drawing.Color]::FromArgb(30, 41, 59); $ctx.LoginBadge.ForeColor = $script:UiTextPrimary }
        }
        $ctx.FillBtn.Text = U "\u0110i\u1ec1n \u0110N Ngay"
    }
    else {
        $ctx.LoginBadge.BackColor = $script:UiSurface
        $ctx.LoginBadge.ForeColor = $script:UiTextPrimary
        $ctx.LoginBadge.Text = "GUEST"
        $ctx.FillBtn.Text = U "B\u1ea5m Guest Login Ngay"
    }
}

function Invoke-EditAccountSave([hashtable]$ctx) {
    if ($null -eq $ctx) { return $false }
    $ctx.State.LastGuardError = ""
    $rawPx = $ctx.ProxyText.Text.Trim()
    if ($rawPx) {
        $chkSp = Parse-BoxProxySpec $rawPx
        if ($chkSp.Mode -eq "INVALID") {
            $ctx.State.LastGuardError = "INVALID_PROXY"
            if (-not $ctx.TestNoShow) {
                [System.Windows.Forms.MessageBox]::Show((U "Proxy kh\u00f4ng \u0111\u00fang \u0111\u1ecbnh d\u1ea1ng! H\u00e3y nh\u1eadp ip:port, ip:port:user:pass ho\u1eb7c bind:IP."), (U "Sai \u0111\u1ecbnh d\u1ea1ng Proxy")) | Out-Null
            }
            return $false
        }
    }

    $newVer = if ($ctx.VerVnRadio.Checked) { "vn" } else { "intl" }
    $verChanged = ($newVer -ne $ctx.OrigVer)
    if ($verChanged) {
        $runNowVer = Get-RunningAccountProcesses $true
        if ($null -ne $runNowVer -and $runNowVer.ContainsKey($ctx.AccName)) {
            $ctx.State.LastGuardError = "RUNNING_BOX_GUARD"
            $ctx.VerLockLabel.Text = U "(\u0110ang ch\u1ea1y)"
            $ctx.VerVnRadio.SetCheckedSilent($ctx.OrigVer -eq "vn")
            $ctx.VerIntlRadio.SetCheckedSilent($ctx.OrigVer -ne "vn")
            if (-not $ctx.TestNoShow) {
                [System.Windows.Forms.MessageBox]::Show(
                    (U "H\u00e3y D\u1eebng Box tr\u01b0\u1edbc khi \u0111\u1ed5i phi\u00ean b\u1ea3n Game!"),
                    (U "Box \u0111ang ch\u1ea1y"),
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Warning
                ) | Out-Null
            }
            return $false
        }
    }

    $verFolderOk = Get-RoKGameDirForVersion $newVer
    if (-not $verFolderOk -or (-not (Test-Path -LiteralPath $verFolderOk))) {
        $ctx.State.LastGuardError = "MISSING_GAME_DIR"
        if (-not $ctx.TestNoShow) {
            $askDir = [System.Windows.Forms.MessageBox]::Show(
                ((U "Ch\u01b0a c\u1ea5u h\u00ecnh th\u01b0 m\u1ee5c Game cho phi\u00ean b\u1ea3n [") + (Get-RoKGameVersionLabel $newVer $false) + (U "].`nM\u1edf c\u1eeda s\u1ed5 ch\u1ecdn th\u01b0 m\u1ee5c ngay?")),
                (U "Thi\u1ebfu th\u01b0 m\u1ee5c Game"),
                [System.Windows.Forms.MessageBoxButtons]::YesNo,
                [System.Windows.Forms.MessageBoxIcon]::Warning
            )
            if ($askDir -eq [System.Windows.Forms.DialogResult]::Yes) {
                [void](Show-GamePathsConfigDialog)
                $verFolderOk = Get-RoKGameDirForVersion $newVer
            }
        }
        if (-not $verFolderOk -or (-not (Test-Path -LiteralPath $verFolderOk))) {
            return $false
        }
    }

    if ($ctx.State.Mode -eq "EXISTING") {
        $uNew = $ctx.UserText.Text.Trim()
        $pNew = [string]$ctx.PassText.Text
        if ((-not $uNew) -or (-not $pNew)) {
            $ctx.State.LastGuardError = "MISSING_CREDS"
            if (-not $ctx.TestNoShow) {
                [System.Windows.Forms.MessageBox]::Show(
                    (U "Vui l\u00f2ng nh\u1eadp \u0111\u1ea7y \u0111\u1ee7 T\u00e0i kho\u1ea3n v\u00e0 M\u1eadt kh\u1ea9u cho ch\u1ebf \u0111\u1ed9 TK/MK!"),
                    (U "Thi\u1ebfu th\u00f4ng tin t\u00e0i kho\u1ea3n"),
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Warning
                ) | Out-Null
            }
            return $false
        }
        $credChanged = ($uNew -ine $ctx.OrigUser) -or ($pNew -cne $ctx.OrigPass)
        $ctx.Entry.Username = $uNew
        $ctx.Entry.Password = $pNew
        $ctx.Entry.OnboardingMode = "EXISTING"
        if ($credChanged -or (-not $ctx.Entry.LoginStatus)) {
            $ctx.Entry.LoginStatus = "PENDING"
            $ctx.Entry.LoginStatusReason = ""
        }
        if ($uNew -ine $ctx.OrigUser) {
            $ctx.Entry.BoundUsername = ""
            if (Get-Command Clear-BoxActiveSdkForRelogin -ErrorAction SilentlyContinue) {
                $runNowEdit = Get-RunningAccountProcesses $false
                if (-not $runNowEdit.ContainsKey($ctx.AccName)) {
                    try { [void](Clear-BoxActiveSdkForRelogin $ctx.AccName) } catch {}
                }
            }
        }
    }
    else {
        $ctx.Entry.Username = ""
        $ctx.Entry.Password = ""
        $ctx.Entry.OnboardingMode = "GUEST"
    }

    $ctx.Entry.Label = $ctx.NoteText.Text.Trim()
    $ctx.Entry.Idfa = $ctx.IdfaText.Text.Trim()
    $ctx.Entry.Proxy = $rawPx
    $ctx.Entry.TargetKingdom = ($ctx.KingdomText.Text -replace '[^0-9]', '').Trim()
    $ctx.Entry.TargetZone = [Math]::Max(0, [Math]::Min(6, [int]$ctx.ZoneSelect.SelectedIndex))
    if ($verChanged -and (Get-Command Backup-BoxSdkSession -ErrorAction SilentlyContinue)) {
        try {
            $oldAppUid = ""
            $preSwitchRep = Get-RealBoxSaveReport $ctx.AccName $ctx.AccDir
            if ($preSwitchRep -and $preSwitchRep.AppUid) { $oldAppUid = [string]$preSwitchRep.AppUid }
            if ((-not $oldAppUid -or $oldAppUid -notmatch '^[1-9]\d+$') -and (Test-Path -LiteralPath (Join-Path $ctx.AccDir "save\playAppUid"))) {
                try { $oldAppUid = ([System.IO.File]::ReadAllText((Join-Path $ctx.AccDir "save\playAppUid"), [System.Text.Encoding]::ASCII)).Trim() } catch {}
            }
            if (($oldAppUid -notmatch '^[1-9]\d+$') -and (Get-Command ConvertFrom-LimpcAcifBytes -ErrorAction SilentlyContinue)) {
                $oldSdkId = (Get-BoxSdkIds $ctx.AccName).AppId
                foreach ($oldAc in @(
                    (Join-Path $ctx.AccDir "Profile\.limpc\$oldSdkId\prod\acif.dat"),
                    (Join-Path $ctx.AccDir "save\limpc\$oldSdkId\prod\acif.dat")
                )) {
                    if (Test-Path -LiteralPath $oldAc) {
                        try {
                            $decOld = ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes($oldAc))
                            if ($decOld -match '"app_uid"\s*:\s*([1-9]\d+)') {
                                $oldAppUid = $matches[1]
                                break
                            }
                        } catch {}
                    }
                }
            }
            if ($oldAppUid -match '^[1-9]\d+$') {
                [void](Backup-BoxSdkSession $ctx.AccName $oldAppUid)
            }
        } catch {}
    }

    $ctx.Entry.GameVersion = $newVer
    $ctx.Meta[$ctx.AccName] = $ctx.Entry
    Save-AccountMeta $ctx.Meta

    if ($verChanged) {
        $saveDirSw = Join-Path $ctx.AccDir "save"
        foreach ($staleArt in @("LoginData", "playAppUid")) {
            $staleArtPath = Join-Path $saveDirSw $staleArt
            if (Test-Path -LiteralPath $staleArtPath) {
                Remove-Item -LiteralPath $staleArtPath -Force -ErrorAction SilentlyContinue
            }
        }
        if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($ctx.AccName) }

        [void](Repair-AccountJunctions $ctx.AccDir $newVer)
        Update-AccountLauncherBat $ctx.AccName $ctx.Entry

        if (Get-Command Restore-BoxSdkSession -ErrorAction SilentlyContinue) {
            try {
                $sessRootSw = Join-Path $saveDirSw "sdk_sessions"
                if (Test-Path -LiteralPath $sessRootSw) {
                    $targetSdkAppId = (Get-BoxSdkIds $ctx.AccName).AppId
                    $bestUid = ""
                    $bestTick = [DateTime]::MinValue
                    foreach ($sd in @(Get-ChildItem -LiteralPath $sessRootSw -Directory -ErrorAction SilentlyContinue)) {
                        if ($sd.Name -notmatch '^[1-9]\d+$') { continue }
                        $tagF = Join-Path $sd.FullName "sdk_app_id.txt"
                        $acifF = Join-Path $sd.FullName "acif.dat"
                        if (-not (Test-Path -LiteralPath $acifF)) { continue }
                        $tagVal = ""
                        if (Test-Path -LiteralPath $tagF) {
                            try { $tagVal = ([System.IO.File]::ReadAllText($tagF, [System.Text.Encoding]::ASCII)).Trim() } catch {}
                        }
                        if ($tagVal -and ($tagVal -eq $targetSdkAppId)) {
                            $wt = (Get-Item -LiteralPath $acifF -ErrorAction SilentlyContinue).LastWriteTimeUtc
                            if (-not $bestUid -or $wt -gt $bestTick) {
                                $bestUid = $sd.Name
                                $bestTick = $wt
                            }
                        }
                    }
                    if ($bestUid) {
                        [void](Restore-BoxSdkSession $ctx.AccName $bestUid)
                    }
                }
            } catch {}
        }

        Ensure-BoxEulaAgreedCache $ctx.AccName
        if ($script:LimpcTokenCache) {
            foreach ($tk in @($script:LimpcTokenCache.Keys)) {
                if ($tk -eq $ctx.AccName -or $tk.StartsWith("$($ctx.AccName)|", [System.StringComparison]::OrdinalIgnoreCase)) {
                    [void]$script:LimpcTokenCache.Remove($tk)
                }
            }
        }
        if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($ctx.AccName) }
        if ($ctx.Entry.OnboardingMode -eq "EXISTING") {
            $hasNewTok = Test-BoxHasSavedLimpcToken $ctx.AccName ([string]$ctx.Entry.Username)
            if ($hasNewTok) {
                $ctx.Entry.BoundUsername = [string]$ctx.Entry.Username
                $ctx.Entry.LoginStatus = "LOGGED_IN"
                $ctx.Entry.LoginStatusReason = ""
            }
            else {
                $ctx.Entry.BoundUsername = ""
                $ctx.Entry.LoginStatus = "PENDING"
                $ctx.Entry.LoginStatusReason = ""
            }
            $ctx.Meta[$ctx.AccName] = $ctx.Entry
            Save-AccountMeta $ctx.Meta
        }
        $ctx.OrigVer = $newVer
    }
    else {
        Update-AccountLauncherBat $ctx.AccName $ctx.Entry
    }

    [void](Enable-BoxAutoServerSave $ctx.AccName ([string]$ctx.Entry.TargetKingdom) ([int]$ctx.Entry.TargetZone))
    $shouldSyncEdit = (Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)
    if ($shouldSyncEdit -or (-not (Test-Path function:Start-ZigpUiBackgroundPsWork))) {
        Ensure-SandboxieBox $ctx.AccName $ctx.AccDir
        try { [void](Install-OrSyncProxiFyreService $false) } catch {}
    } else {
        $bgEditBody = @'
param($eArg, $ctxEnv)
Ensure-SandboxieBox $eArg.Acc $eArg.Dir
return @{ Ok = $true }
'@
        Start-ZigpUiBackgroundPsWork -TaskKey ("EditAccSbie:" + $ctx.AccName) -ScriptBody $bgEditBody -Argument @{ Acc = $ctx.AccName; Dir = $ctx.AccDir } -Control $form -ReplacePending -OnComplete {
            param($bgR)
            if (Test-Path function:Install-OrSyncProxiFyreServiceAsync) {
                [void](Install-OrSyncProxiFyreServiceAsync -PromptBeforeAdmin $false -ForceSync $false -SkipLiveProbe $false -Control $form -TaskKey "EditAccPfSync")
            }
        }
    }
    $verShortLog = Get-RoKGameVersionLabel $newVer $true
    $srvLogTxt = if ($ctx.Entry.TargetKingdom) { "#$($ctx.Entry.TargetKingdom)" + $(if ($ctx.Entry.TargetZone -gt 0) { " Khu $($ctx.Entry.TargetZone)" } else { "" }) } else { "SV moi nhat" }
    if ($ctx.Entry.OnboardingMode -eq "EXISTING") {
        $maskedEdit = if (Get-Command Get-MaskedUsernameDisplay -ErrorAction SilentlyContinue) { Get-MaskedUsernameDisplay $ctx.Entry.Username } else { $ctx.Entry.Username }
        Write-AppLog $ctx.AccName ((U "\u0110\u00e3 l\u01b0u TK [") + $maskedEdit + " | $verShortLog], Server [" + $srvLogTxt + "], IDFA & Proxy [" + $(if ($rawPx) { $rawPx } else { "Direct" }) + "].")
    }
    else {
        Write-AppLog $ctx.AccName ((U "\u0110\u00e3 l\u01b0u [") + $verShortLog + "], Server [" + $srvLogTxt + "], IDFA & Proxy [" + $(if ($rawPx) { $rawPx } else { "Direct" }) + (U "] cho Box TK Kh\u00e1ch."))
    }
    $ctx.Dialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ctx.Dialog.Close()
    return $true
}

function Show-EditAccountDialog($accName, [switch]$TestNoShow) {
    if (-not $accName) { return $null }
    $meta = Get-AccountMeta
    $entry = Ensure-AccountMetaEntry $meta $accName
    $accDir = Join-Path $AccountsRoot $accName
    $rep = Get-RealBoxSaveReport $accName $accDir

    $origUser = if ($entry.Username) { [string]$entry.Username } else { "" }
    $origPass = if ($entry.Password) { [string]$entry.Password } else { "" }
    $origVer  = Resolve-BoxGameVersion $accName
    $isExistingInit = ([string]$entry.OnboardingMode -eq "EXISTING") -or (-not [string]::IsNullOrWhiteSpace($origUser))
    $editState = @{
        Mode           = if ($isExistingInit) { "EXISTING" } else { "GUEST" }
        PassRevealed   = $false
        LastGuardError = ""
    }

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg ((U "C\u1ea5u h\u00ecnh Box, T\u00e0i kho\u1ea3n, Server, Proxy & IDFA: ") + $accName) 450 555
    $dlg.ForeColor = $FgWhite
    $dlg.Font = New-Object System.Drawing.Font("Segoe UI", 9)

    $ctx = @{
        Dialog         = $dlg
        AccName        = $accName
        AccDir         = $accDir
        OrigUser       = $origUser
        OrigPass       = $origPass
        OrigVer        = $origVer
        Meta           = $meta
        Entry          = $entry
        State          = $editState
        TestNoShow     = [bool]$TestNoShow
    }
    $dlg.Tag = $ctx

    $l1 = New-Object System.Windows.Forms.Label
    $l1.Text = U "1. T\u00e0i kho\u1ea3n & Ch\u1ebf \u0111\u1ed9 \u0110\u0103ng nh\u1eadp:"
    $l1.UseMnemonic = $false
    $l1.Location = "16, 10"
    $l1.Size = "260, 18"

    $lblLoginBadge = New-Object System.Windows.Forms.Label
    $lblLoginBadge.Location = "280, 9"
    $lblLoginBadge.Size = "154, 20"
    $lblLoginBadge.BorderStyle = "FixedSingle"
    $lblLoginBadge.Font = New-Object System.Drawing.Font("Consolas", 8, [System.Drawing.FontStyle]::Bold)
    $lblLoginBadge.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter

    $lblGuestBadge = New-Object System.Windows.Forms.Label
    $lblGuestBadge.Location = "16, 32"
    $lblGuestBadge.Size = "284, 26"
    $lblGuestBadge.BackColor = $script:UiSurface
    $lblGuestBadge.ForeColor = $script:UiTextPrimary
    $lblGuestBadge.BorderStyle = "FixedSingle"
    $lblGuestBadge.Font = New-Object System.Drawing.Font("Consolas", 8.5, [System.Drawing.FontStyle]::Bold)
    $lblGuestBadge.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $lblGuestBadge.Padding = New-Object System.Windows.Forms.Padding(8, 0, 0, 0)
    $lblGuestBadge.Text = if ($rep.AppUid) {
        (U "TK Kh\u00e1ch #") + $rep.AppUid + $(if ($rep.HasLoginToken) { (U " (Token OK)") } else { "" })
    } else {
        U "TK Kh\u00e1ch m\u1edbi theo IDFA Box"
    }

    $bSwitchToCred = New-FlatButton (U "Chuy\u1ec3n sang TK/MK") 306 31 128 27 $script:UiSurface $FgWhite

    $lUser = New-Object System.Windows.Forms.Label
    $lUser.Text = U "T\u00e0i kho\u1ea3n:"
    $lUser.Location = "16, 35"
    $lUser.Size = "74, 18"

    $tUser = New-Object System.Windows.Forms.TextBox
    $tUser.Location = "92, 32"
    $tUser.Size = "342, 24"
    $tUser.BackColor = $BgLog
    $tUser.ForeColor = $FgWhite
    $tUser.BorderStyle = "FixedSingle"
    $tUser.Text = $origUser

    $lPass = New-Object System.Windows.Forms.Label
    $lPass.Text = U "M\u1eadt kh\u1ea9u:"
    $lPass.Location = "16, 65"
    $lPass.Size = "74, 18"

    $tPass = New-Object System.Windows.Forms.TextBox
    $tPass.Location = "92, 62"
    $tPass.Size = "276, 24"
    $tPass.BackColor = $BgLog
    $tPass.ForeColor = $FgWhite
    $tPass.BorderStyle = "FixedSingle"
    $tPass.UseSystemPasswordChar = $true
    $tPass.Text = $origPass

    $bShowPass = New-FlatButton (U "Hi\u1ec7n") 374 61 60 25 ([System.Drawing.Color]::FromArgb(51, 65, 85)) $FgWhite

    $l3 = New-Object System.Windows.Forms.Label; $l3.Text = (U "2. Ghi ch\u00fa Box (Note):"); $l3.UseMnemonic = $false; $l3.Location = "16, 98"; $l3.Size = "160, 18"
    $tNote = New-Object System.Windows.Forms.TextBox; $tNote.Location = "180, 95"; $tNote.Size = "254, 25"; $tNote.BackColor = $BgLog; $tNote.ForeColor = $FgWhite; $tNote.BorderStyle = "FixedSingle"; $tNote.Text = $entry.Label

    $l4 = New-Object System.Windows.Forms.Label; $l4.Text = (U "3. M\u00e3 Thi\u1ebft B\u1ecb \u0111\u1ed9c l\u1eadp (IDFA):"); $l4.UseMnemonic = $false; $l4.Location = "16, 128"; $l4.Size = "418, 18"
    $tIdfa = New-Object System.Windows.Forms.TextBox; $tIdfa.Location = "16, 148"; $tIdfa.Size = "418, 25"; $tIdfa.BackColor = $BgLog; $tIdfa.ForeColor = $FgWhite; $tIdfa.BorderStyle = "FixedSingle"; $tIdfa.Text = $(if ($rep.IdfaOnDisk) { $rep.IdfaOnDisk } else { $entry.Idfa })

    $l5 = New-Object System.Windows.Forms.Label
    $l5.Text = U "4. Proxy IP ri\u00eang (ip:port:user:pass | socks5://... | bind:IP):"
    $l5.UseMnemonic = $false
    $l5.ForeColor = $script:UiTextSub
    $l5.Font = New-Object System.Drawing.Font("Segoe UI", 8.75, [System.Drawing.FontStyle]::Bold)
    $l5.Location = "16, 180"
    $l5.Size = "418, 18"

    $tProxy = New-Object System.Windows.Forms.TextBox
    $tProxy.Location = "16, 200"
    $tProxy.Size = "306, 25"
    $tProxy.BackColor = $BgLog
    $tProxy.ForeColor = $FgWhite
    $tProxy.BorderStyle = "FixedSingle"
    $tProxy.Text = $(if ($entry.Proxy -and $entry.Proxy -ne "Local") { $entry.Proxy } else { "" })

    $bTestPx = New-FlatButton (U "Ki\u1ec3m tra IP") 328 198 106 27 $script:UiSurface $FgWhite

    $lblPxInfo = New-Object System.Windows.Forms.Label
    $lblPxInfo.Location = "16, 229"
    $lblPxInfo.Size = "418, 18"
    $lblPxInfo.UseMnemonic = $false
    $lblPxInfo.Font = New-Object System.Drawing.Font("Segoe UI", 8.25, [System.Drawing.FontStyle]::Bold)
    $lblPxInfo.ForeColor = $FgMuted
    $lblPxInfo.Text = if ($rep.IpAddress) {
        (U "IP l\u1ea7n \u0111\u0103ng nh\u1eadp g\u1ea7n nh\u1ea5t trong Save: ") + "$($rep.IpAddress) ($($rep.Region))"
    }
    else {
        U "\u0110\u1ec3 tr\u1ed1ng = d\u00f9ng m\u1ea1ng g\u1ed1c | Game TCP h\u1ed7 tr\u1ee3 ProxiFyre / Proxifier / bind:IP"
    }

    $lSrv = New-Object System.Windows.Forms.Label
    $lSrv.Text = U "5. Server \u0111\u00edch & Khu \u0111\u00e1p (VD: 4121 + Khu 3 | Tr\u1ed1ng = SV m\u1edbi nh\u1ea5t):"
    $lSrv.UseMnemonic = $false
    $lSrv.ForeColor = $script:UiTextSub
    $lSrv.Font = New-Object System.Drawing.Font("Segoe UI", 8.75, [System.Drawing.FontStyle]::Bold)
    $lSrv.Location = "16, 252"
    $lSrv.Size = "418, 18"

    $tTargetKd = New-Object System.Windows.Forms.TextBox
    $tTargetKd.Location = "16, 273"
    $tTargetKd.Size = "128, 25"
    $tTargetKd.BackColor = $BgLog
    $tTargetKd.ForeColor = $FgWhite
    $tTargetKd.BorderStyle = "FixedSingle"
    $tTargetKd.Text = $(if ($entry.TargetKingdom) { [string]$entry.TargetKingdom } else { "" })

    $editZoneItems = @(
        (U "Khu ng\u1ea5u nhi\u00ean (M\u1eb7c \u0111\u1ecbnh)"),
        "Khu 1 (I)",
        "Khu 2 (II)",
        "Khu 3 (III)",
        "Khu 4 (IV)",
        "Khu 5 (V)",
        "Khu 6 (VI)"
    )
    $initEditZ = if ($null -ne $entry.TargetZone -and [int]$entry.TargetZone -ge 0 -and [int]$entry.TargetZone -le 6) { [int]$entry.TargetZone } else { 0 }
    $cmbEditZone = New-UiSelectBox $dlg 152 272 282 26 $editZoneItems $initEditZ

    $lGameVer = New-Object System.Windows.Forms.Label
    $lGameVer.Text = U "6. Phi\u00ean b\u1ea3n game:"
    $lGameVer.ForeColor = $script:UiTextSub
    $lGameVer.Font = New-Object System.Drawing.Font("Segoe UI", 8.75, [System.Drawing.FontStyle]::Bold)
    $lGameVer.Location = "16, 311"
    $lGameVer.Size = "122, 20"

    $radEditVerVn = New-UiToggleCard $dlg 140 308 94 26 (U "Vi\u1ec7t Nam") "" $null ($origVer -eq "vn") $null $true $false
    $radEditVerIntl = New-UiToggleCard $dlg 236 308 94 26 (U "Qu\u1ed1c t\u1ebf") "" $null ($origVer -ne "vn") $null $true $false
    $ctx.VerVnRadio = $radEditVerVn
    $ctx.VerIntlRadio = $radEditVerIntl
    $radEditVerVn.Add_CheckedChanged({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c -and $c.VerVnRadio.Checked) { $c.VerIntlRadio.SetCheckedSilent($false) }
    })
    $radEditVerIntl.Add_CheckedChanged({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c -and $c.VerIntlRadio.Checked) { $c.VerVnRadio.SetCheckedSilent($false) }
    })

    $lblEditVerLock = New-Object System.Windows.Forms.Label
    $lblEditVerLock.Location = "332, 311"
    $lblEditVerLock.Size = "102, 20"
    $lblEditVerLock.ForeColor = $FgMuted
    $lblEditVerLock.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblEditVerLock.UseMnemonic = $false

    $runInitEdit = Get-RunningAccountProcesses $false
    $isRunningInit = ($null -ne $runInitEdit) -and $runInitEdit.ContainsKey($accName)
    if ($isRunningInit) {
        $radEditVerVn.Enabled = $false
        $radEditVerIntl.Enabled = $false
        $lblEditVerLock.Text = U "(\u0110ang ch\u1ea1y)"
    }

    $bSave = New-MinimalButton (U "L\u01b0u C\u1ea5u H\u00ecnh Box") 16 350 204 34 $true
    $bFill = New-MinimalButton (U "\u0110i\u1ec1n \u0110N Ngay") 230 350 204 34 $false
    $bExpPpx = New-MinimalButton (U "Xu\u1ea5t Profile Proxifier (.ppx)") 16 392 418 32 $false
    $bReset = New-MinimalButton (U "X\u00f3a Phi\u00ean C\u0169 & C\u1ea5p IDFA M\u1edbi") 16 432 418 34 $false
    $bDel = New-FlatButton (U "X\u00d3A BOX N\u00c0Y KH\u1eceI DANH S\u00c1CH") 16 474 418 36 ([System.Drawing.Color]::FromArgb(127, 29, 29)) $FgWhite

    $ctx.GuestBadge = $lblGuestBadge
    $ctx.LoginBadge = $lblLoginBadge
    $ctx.SwitchToCredBtn = $bSwitchToCred
    $ctx.UserLabel = $lUser
    $ctx.UserText = $tUser
    $ctx.PassLabel = $lPass
    $ctx.PassText = $tPass
    $ctx.ShowPassBtn = $bShowPass
    $ctx.NoteText = $tNote
    $ctx.IdfaText = $tIdfa
    $ctx.ProxyText = $tProxy
    $ctx.PxInfoLabel = $lblPxInfo
    $ctx.KingdomText = $tTargetKd
    $ctx.ZoneSelect = $cmbEditZone
    $ctx.VerLockLabel = $lblEditVerLock
    $ctx.SaveButton = $bSave
    $ctx.FillBtn = $bFill
    $ctx.TestPxBtn = $bTestPx

    Sync-EditAccountModeUi $ctx

    $bSwitchToCred.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) {
            $c.State.Mode = "EXISTING"
            Sync-EditAccountModeUi $c
            $c.UserText.Focus()
        }
    })

    $bShowPass.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) {
            $c.State.PassRevealed = (-not $c.State.PassRevealed)
            $c.PassText.UseSystemPasswordChar = (-not $c.State.PassRevealed)
            $c.ShowPassBtn.Text = if ($c.State.PassRevealed) { U "\u1ea8n" } else { U "Hi\u1ec7n" }
        }
    })

    $bTestPx.Add_Click({
            $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
            if (-not $c) { return }
            $c.PxInfoLabel.ForeColor = [System.Drawing.Color]::FromArgb(250, 204, 21)
            $c.PxInfoLabel.Text = U "\u0110ang ki\u1ec3m tra IP th\u1ef1c t\u1ebf qua curl.exe..."
            $script:ActiveEditPxTestCtx = $c
            $onEditPxDone = {
                param($res)
                $ec = $script:ActiveEditPxTestCtx
                if (-not $ec) { return }
                if ($ec.Dialog -and (-not $ec.Dialog.IsDisposed)) {
                    if ($ec.TestPxBtn) { $ec.TestPxBtn.Enabled = $true }
                    if ($res -and $res.Ok) {
                        $ec.PxInfoLabel.ForeColor = [System.Drawing.Color]::FromArgb(74, 222, 128)
                    } else {
                        $ec.PxInfoLabel.ForeColor = [System.Drawing.Color]::FromArgb(248, 113, 113)
                    }
                    $ec.PxInfoLabel.Text = if ($res -and $res.Message) { [string]$res.Message } else { "" }
                }
            }
            if ((Test-Path function:Test-BoxProxyConnectionAsync) -and (-not ((Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)))) {
                if ($c.TestPxBtn) { $c.TestPxBtn.Enabled = $false }
                [void](Test-BoxProxyConnectionAsync -RawProxy $c.ProxyText.Text -Control $c.Dialog -TaskKey "EditBoxProxyTest" -OnComplete $onEditPxDone)
            } else {
                $res = Test-BoxProxyConnection $c.ProxyText.Text
                & $onEditPxDone $res
            }
        })

    $bExpPpx.Add_Click({
            $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
            if (-not $c) { return }
            $rawPx = $c.ProxyText.Text.Trim()
            if ($rawPx) {
                $chkSp = Parse-BoxProxySpec $rawPx
                if ($chkSp.Mode -eq "INVALID") {
                    [System.Windows.Forms.MessageBox]::Show((U "Proxy kh\u00f4ng \u0111\u00fang \u0111\u1ecbnh d\u1ea1ng! Vui l\u00f2ng nh\u1eadp ip:port ho\u1eb7c ip:port:user:pass."), (U "L\u1ed7i Proxy"))
                    return
                }
            }
            $c.Entry.Proxy = $rawPx
            $c.Meta[$c.AccName] = $c.Entry
            Save-AccountMeta $c.Meta
            Update-AccountLauncherBat $c.AccName $c.Entry
            Ensure-SandboxieBox $c.AccName $c.AccDir

            $defaultPpx = Join-Path $ConfigRoot "RoK_PerBox_Proxies.ppx"
            $defaultJson = Join-Path $ConfigRoot "app-config.json"
            $expRes = Export-BoxesProxifierProfile $defaultPpx
            $expFyre = Export-BoxesProxiFyreConfig $defaultJson
            Write-AppLog "PROXY" ((U "\u0110\u00e3 xu\u1ea5t Profile Proxy (") + $expRes.Count + " Box) -> " + $expRes.Path + " & " + $expFyre.Path)
            [System.Windows.Forms.MessageBox]::Show(
                (U "\u0110\u00e3 xu\u1ea5t c\u1ea5u h\u00ecnh \u0111\u1ecbnh tuy\u1ebfn cho ") + $expRes.Count + (U " Box:`n1) ProxiFyre Free (app-config.json): ") + $expFyre.Path + (U "`n2) Proxifier (.ppx): ") + $expRes.Path,
                (U "Xu\u1ea5t C\u1ea5u H\u00ecnh Proxy Th\u00e0nh C\u00f4ng")
            )
        })

    $saveEditAction = { Invoke-EditAccountSave $ctx }.GetNewClosure()
    $ctx.SaveAction = $saveEditAction
    $bSave.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) { [void](Invoke-EditAccountSave $c) }
    })

    $bFill.Add_Click({
            $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
            if (-not $c) { return }
            if ($c.State.Mode -eq "EXISTING") {
                $uNew = $c.UserText.Text.Trim()
                $pNew = [string]$c.PassText.Text
                if ((-not $uNew) -or (-not $pNew)) {
                    [System.Windows.Forms.MessageBox]::Show(
                        (U "Vui l\u00f2ng nh\u1eadp \u0111\u1ea7y \u0111\u1ee7 T\u00e0i kho\u1ea3n v\u00e0 M\u1eadt kh\u1ea9u tr\u01b0\u1edbc khi \u0111i\u1ec1n \u0111\u0103ng nh\u1eadp!"),
                        (U "Thi\u1ebfu th\u00f4ng tin t\u00e0i kho\u1ea3n"),
                        [System.Windows.Forms.MessageBoxButtons]::OK,
                        [System.Windows.Forms.MessageBoxIcon]::Warning
                    ) | Out-Null
                    return
                }
                if (($uNew -ine $c.OrigUser) -or ($pNew -cne $c.OrigPass)) {
                    $c.Entry.LoginStatus = "PENDING"
                    $c.Entry.LoginStatusReason = ""
                    if ($uNew -ine $c.OrigUser) { $c.Entry.BoundUsername = "" }
                }
                elseif ($c.Entry.LoginStatus -eq "FAILED") {
                    $c.Entry.LoginStatus = "PENDING"
                    $c.Entry.LoginStatusReason = ""
                }
                $c.Entry.Username = $uNew
                $c.Entry.Password = $pNew
                $c.Entry.OnboardingMode = "EXISTING"
                $c.Entry.Label = $c.NoteText.Text.Trim()
            }
            else {
                $c.Entry.Username = ""
                $c.Entry.Password = ""
                $c.Entry.OnboardingMode = "GUEST"
            }
            $c.Meta[$c.AccName] = $c.Entry
            Save-AccountMeta $c.Meta
            $c.Dialog.Close()
            [void](Send-CredentialsToGame $c.AccName)
        })

    $bReset.Add_Click({
            $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
            if (-not $c) { return }
            $running = Get-RunningAccountProcesses
            if ($running.ContainsKey($c.AccName)) {
                [System.Windows.Forms.MessageBox]::Show((U "H\u00e3y D\u1eebng Box tr\u01b0\u1edbc khi x\u00f3a phi\u00ean!"), "Box dang chay")
                return
            }
            $newEntry = Reset-BoxToFreshGuestIdentity $c.AccName
            $newIdfa = if ($newEntry) { $newEntry.Idfa } else { "" }
            Write-AppLog $c.AccName ((U "\u0110\u00e3 x\u00f3a s\u1ea1ch d\u1eef li\u1ec7u c\u0169 & c\u1ea5p IDFA TK Kh\u00e1ch m\u1edbi 100%: ") + $newIdfa)
            $c.Dialog.Close()
        })

    $bDel.Add_Click({
            $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
            if (-not $c) { return }
            $ans = [System.Windows.Forms.MessageBox]::Show(
                (U "X\u00d3A ho\u00e0n to\u00e0n Box [") + $c.AccName + (U "] kh\u1ecfi danh s\u00e1ch v\u00e0 \u1ed5 c\u1ee9ng?"),
                (U "X\u00e1c nh\u1eadn X\u00f3a Box"),
                [System.Windows.Forms.MessageBoxButtons]::YesNo,
                [System.Windows.Forms.MessageBoxIcon]::Warning
            )
            if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
                Remove-AccountFolderSafely $c.AccName
                Write-AppLog $c.AccName (U "\u0110\u00e3 x\u00f3a Box an to\u00e0n.")
                $script:SelectedAccName = ""
                $c.Dialog.Close()
            }
        })

    $dlg.Controls.AddRange(@($l1, $lblLoginBadge, $lblGuestBadge, $bSwitchToCred, $lUser, $tUser, $lPass, $tPass, $bShowPass, $l3, $tNote, $l4, $tIdfa, $l5, $tProxy, $bTestPx, $lblPxInfo, $lSrv, $tTargetKd, $lGameVer, $lblEditVerLock, $bSave, $bFill, $bExpPpx, $bReset, $bDel))
    if ($TestNoShow) {
        $dlg.PerformLayout()
        return @{
            Dialog     = $dlg
            State      = $editState
            SaveButton = $bSave
            SaveAction = $saveEditAction
            Controls   = @{
                UserText    = $tUser
                PassText    = $tPass
                NoteText    = $tNote
                IdfaText    = $tIdfa
                ProxyText   = $tProxy
                KingdomText = $tTargetKd
                ZoneSelect  = $cmbEditZone
                VerVnRadio  = $radEditVerVn
                VerIntlRadio = $radEditVerIntl
                VerLockLabel = $lblEditVerLock
            }
        }
    }
    [void]$dlg.ShowDialog($form)
    Refresh-AllBoxesGrid
}

function Show-BulkProxyManagerDialog {
    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "Qu\u1ea3n L\u00fd Kho Proxy & T\u1ef1 \u0110\u1ed9ng Chia IP Ri\u00eang T\u1eebng Box") 780 492

    $lblGuide = New-Object System.Windows.Forms.Label
    $lblGuide.Location = "14, 8"
    $lblGuide.Size = "752, 36"
    $lblGuide.ForeColor = $FgWhite
    $lblGuide.Text = U "D\u00e1n th\u1eb3ng danh s\u00e1ch Proxy (ip:port:user:pass, ip:port, socks5://, http://) v\u00e0o \u00f4 b\u00ean tr\u00e1i -> Tool t\u1ef1 \u0111\u1ed9ng chia \u0111\u1ec1u m\u1ed7i Box 1 IP ri\u00eang!`nProxy d\u01b0 trong Kho s\u1ebd t\u1ef1 \u0111\u1ed9ng c\u1ea5p cho c\u00e1c Box t\u1ea1o m\u1edbi sau n\u00e0y. B\u1ea5m [Ki\u1ec3m Tra IP Th\u1eadt] \u0111\u1ec3 ki\u1ec3m tra IP ra m\u1ea1ng c\u1ee7a t\u1eebng Box."

    $lblLeftTitle = New-Object System.Windows.Forms.Label
    $lblLeftTitle.Location = "14, 48"
    $lblLeftTitle.Size = "368, 18"
    $lblLeftTitle.ForeColor = $FgBlueHeader
    $lblLeftTitle.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $lblLeftTitle.Text = U "1. Nh\u1eadp / D\u00e1n Danh S\u00e1ch Proxy (T\u1ef1 chia cho c\u00e1c Box):"

    $bPasteSplit = New-FlatButton (U "D\u00e1n & T\u1ef1 Chia Ngay") 14 69 138 25 ([System.Drawing.Color]::FromArgb(16, 185, 129)) ([System.Drawing.Color]::FromArgb(15, 23, 42))
    $bReSplit    = New-FlatButton (U "T\u1ef1 Chia L\u1ea1i") 156 69 106 25 ([System.Drawing.Color]::FromArgb(51, 65, 85)) $FgWhite
    $bClearPool  = New-FlatButton (U "X\u00f3a Tr\u1eafng") 266 69 86 25 ([System.Drawing.Color]::FromArgb(127, 29, 29)) $FgWhite

    $tbPool = New-Object System.Windows.Forms.TextBox
    $tbPool.Multiline = $true
    $tbPool.WordWrap = $false
    $tbPool.ScrollBars = "Both"
    $tbPool.AcceptsReturn = $true
    $tbPool.Location = "14, 98"
    $tbPool.Size = "368, 184"
    $tbPool.BackColor = $BgLog
    $tbPool.ForeColor = [System.Drawing.Color]::FromArgb(186, 230, 253)
    $tbPool.Font = New-Object System.Drawing.Font("Consolas", 9)

    $lblPoolStats = New-Object System.Windows.Forms.Label
    $lblPoolStats.Location = "14, 285"
    $lblPoolStats.Size = "368, 18"
    $lblPoolStats.ForeColor = [System.Drawing.Color]::FromArgb(134, 239, 172)
    $lblPoolStats.Font = New-Object System.Drawing.Font("Segoe UI", 8.25, [System.Drawing.FontStyle]::Bold)

    $lblRightTitle = New-Object System.Windows.Forms.Label
    $lblRightTitle.Location = "398, 48"
    $lblRightTitle.Size = "368, 18"
    $lblRightTitle.ForeColor = $FgBlueHeader
    $lblRightTitle.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $lblRightTitle.Text = U "2. Proxy \u0110\u00e3 Chia Cho T\u1eebng Box (Acc_1 -> Acc_N):"

    $chkWrapPool = New-Object System.Windows.Forms.CheckBox
    $chkWrapPool.Location = "398, 71"
    $chkWrapPool.Size = "368, 22"
    $chkWrapPool.ForeColor = $FgWhite
    $chkWrapPool.Font = New-Object System.Drawing.Font("Segoe UI", 8.25)
    $chkWrapPool.Checked = $false
    $chkWrapPool.Text = U "Xoay v\u00f2ng n\u1ebfu thi\u1ebfu Proxy (M\u1eb7c \u0111\u1ecbnh: 1 IP / 1 Box)"

    $tbBoxMap = New-Object System.Windows.Forms.TextBox
    $tbBoxMap.Multiline = $true
    $tbBoxMap.WordWrap = $false
    $tbBoxMap.ScrollBars = "Both"
    $tbBoxMap.AcceptsReturn = $true
    $tbBoxMap.Location = "398, 98"
    $tbBoxMap.Size = "368, 184"
    $tbBoxMap.BackColor = $BgLog
    $tbBoxMap.ForeColor = $FgWhite
    $tbBoxMap.Font = New-Object System.Drawing.Font("Consolas", 9)

    $lblMapHint = New-Object System.Windows.Forms.Label
    $lblMapHint.Location = "398, 285"
    $lblMapHint.Size = "368, 18"
    $lblMapHint.ForeColor = [System.Drawing.Color]::FromArgb(148, 163, 184)
    $lblMapHint.Font = New-Object System.Drawing.Font("Segoe UI", 8)
    $lblMapHint.Text = U "C\u00f3 th\u1ec3 s\u1eeda ri\u00eang t\u1eebng d\u00f2ng Acc_X|proxy n\u1ebfu mu\u1ed1n g\u00e1n th\u1ee7 c\u00f4ng."

    $meta = Get-AccountMeta
    $dirs = @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | Sort-Object {
            if ($_.Name -match '(\d+)$') { [int]$matches[1] } else { 9999 }
        })
    $boxNames = @($dirs | ForEach-Object { $_.Name })

    $uiState = @{
        InternalSync = $true
        PoolDirty    = $false
        MapDirty     = $false
    }

    $updateStatsBannerFn = {
        param([int]$poolCnt, [int]$assignedCnt, [int]$totalBoxes)
        $spare = if ($poolCnt -gt $totalBoxes) { ($poolCnt - $totalBoxes) } else { 0 }
        $lblPoolStats.Text = (U "Kho: ") + "$poolCnt Proxy | " + (U "\u0110\u00e3 chia: ") + "$assignedCnt/$totalBoxes Box | " + (U "D\u1ef1 ph\u00f2ng: ") + "$spare"
    }

    $syncPoolPreviewToMapFn = {
        $rawPoolInput = @($tbPool.Text -split "\r?\n")
        $expLocal = Expand-ProxyPoolInputLines $rawPoolInput $false
        $splitRes = Build-AutoSplitProxyLines $expLocal.ValidPool $boxNames ([bool]$chkWrapPool.Checked)
        $uiState.InternalSync = $true
        try {
            $tbBoxMap.Text = ($splitRes.MapLines -join "`r`n")
        } finally {
            $uiState.InternalSync = $false
        }
        & $updateStatsBannerFn $splitRes.PoolCount $splitRes.AssignedCount $splitRes.TotalBoxes
    }

    $savedPoolInit = @(Get-SavedProxyPoolLines)
    $initMapLines = @()
    $initAssigned = 0
    foreach ($d in $dirs) {
        $en = Ensure-AccountMetaEntry $meta $d.Name
        $px = if ($en.Proxy -and $en.Proxy -ne "Local") { [string]$en.Proxy } else { "" }
        if ($px -ne "") { $initAssigned++ }
        $initMapLines += "$($d.Name)|$px"
    }
    $tbPool.Text = ($savedPoolInit -join "`r`n")
    $tbBoxMap.Text = ($initMapLines -join "`r`n")
    & $updateStatsBannerFn $savedPoolInit.Count $initAssigned $boxNames.Count
    $uiState.InternalSync = $false

    $tbPool.Add_TextChanged({
            if ($uiState.InternalSync) { return }
            $uiState.PoolDirty = $true
            $uiState.MapDirty = $true
            & $syncPoolPreviewToMapFn
        })

    $chkWrapPool.Add_CheckedChanged({
            if ($uiState.InternalSync) { return }
            $uiState.PoolDirty = $true
            $uiState.MapDirty = $true
            & $syncPoolPreviewToMapFn
        })

    $tbBoxMap.Add_TextChanged({
            if ($uiState.InternalSync) { return }
            $uiState.PoolDirty = $false
            $uiState.MapDirty = $true
        })

    $lblOut = New-Object System.Windows.Forms.Label
    $lblOut.Location = "14, 307"
    $lblOut.Size = "752, 18"
    $lblOut.ForeColor = $FgBlueHeader
    $lblOut.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $lblOut.Text = U "K\u1ebft qu\u1ea3 chia Proxy & ki\u1ec3m tra IP th\u1ef1c t\u1ebf (curl.exe):"

    $tbResult = New-Object System.Windows.Forms.TextBox
    $tbResult.Multiline = $true
    $tbResult.ReadOnly = $true
    $tbResult.ScrollBars = "Vertical"
    $tbResult.Location = "14, 327"
    $tbResult.Size = "752, 110"
    $tbResult.BackColor = $BgLog
    $tbResult.ForeColor = [System.Drawing.Color]::FromArgb(134, 239, 172)
    $tbResult.Font = New-Object System.Drawing.Font("Consolas", 9)
    $stInit = Get-ProxiFyreEngineState
    $tbResult.Text = if ($stInit.ServiceRunning) {
        U "\u2714 D\u1ecbch v\u1ee5 ProxiFyre \u0110ANG CH\u1ea0Y ng\u1ea7m! D\u00e1n danh s\u00e1ch ip:port:user:pass v\u00e0o \u00f4 b\u00ean tr\u00e1i \u0111\u1ec3 t\u1ef1 \u0111\u1ed9ng chia cho c\u00e1c Box."
    }
    else {
        U "D\u00e1n danh s\u00e1ch Proxy v\u00e0o \u00f4 b\u00ean tr\u00e1i -> B\u1ea5m [T\u1ef1 Chia & L\u01b0u Proxy] ho\u1eb7c [K\u00edch Ho\u1ea1t ProxiFyre] \u0111\u1ec3 \u0111\u1ecbnh tuy\u1ebfn IP ri\u00eang t\u1eebng Box!"
    }

    $bSaveAll    = New-FlatButton (U "\u2714 T\u1ef1 Chia & L\u01b0u Proxy") 14 445 226 34 ([System.Drawing.Color]::FromArgb(74, 222, 128)) ([System.Drawing.Color]::FromArgb(15, 23, 42))
    $bTestAll    = New-FlatButton (U "\u26a1 Ki\u1ec3m Tra IP Th\u1eadt") 248 445 146 34 ([System.Drawing.Color]::FromArgb(14, 165, 233)) $FgWhite
    $bCancelTest = New-FlatButton (U "H\u1ee7y") 400 445 68 34 ([System.Drawing.Color]::FromArgb(127, 29, 29)) $FgWhite
    $bCancelTest.Enabled = $false
    $bExpPpx     = New-FlatButton (U "\u26a1 K\u00edch Ho\u1ea1t ProxiFyre (Mi\u1ec5n Ph\u00ed)") 476 445 290 34 ([System.Drawing.Color]::FromArgb(30, 64, 175)) $FgWhite

    $script:ActiveBulkProxyDlgCtx = @{
        Dlg         = $dlg
        TbResult    = $tbResult
        BSaveAll    = $bSaveAll
        BTestAll    = $bTestAll
        BCancelTest = $bCancelTest
        BExpPpx     = $bExpPpx
        BPasteSplit = $bPasteSplit
        BReSplit    = $bReSplit
        BClearPool  = $bClearPool
        SumLine     = ""
        TestPending = $false
        TestArgs    = $null
    }

    $applyLinesFn = {
        param([bool]$forceSplitFromPool = $false, [bool]$deferSbie = $false)
        $boxNamesNow = @()
        if ($AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot)) {
            $rawDirs = [System.IO.Directory]::GetDirectories($AccountsRoot)
            $boxNamesNow = @($rawDirs | ForEach-Object { [System.IO.Path]::GetFileName($_) } | Sort-Object {
                    if ($_ -match '(\d+)$') { [int]$matches[1] } else { 9999 }
                })
        }

        $wasPoolDirty = [bool]$uiState.PoolDirty
        $wasMapDirty  = [bool]$uiState.MapDirty
        $rawPoolLines = @($tbPool.Text -split "\r?\n")
        $poolExp = Expand-ProxyPoolInputLines $rawPoolLines $true
        $errList = @()
        if ($poolExp.InvalidLines.Count -gt 0) {
            foreach ($bad in $poolExp.InvalidLines) {
                $errList += "Pool -> $bad"
            }
        }

        if ($forceSplitFromPool -or $wasPoolDirty) {
            $splitNow = Build-AutoSplitProxyLines $poolExp.ValidPool $boxNamesNow ([bool]$chkWrapPool.Checked)
            $uiState.InternalSync = $true
            try {
                $tbPool.Text = ($poolExp.ValidPool -join "`r`n")
                $tbBoxMap.Text = ($splitNow.MapLines -join "`r`n")
            } finally {
                $uiState.InternalSync = $false
            }
        }

        $mapInput = @($tbBoxMap.Text -split "\r?\n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" })
        $m = Get-AccountMeta
        $seqIdx = 0
        $savedCnt = 0
        $assignedCnt = 0
        $extraPlainForPool = @()
        $anyMetaChanged = $false
        $touchedBoxes = $null

        foreach ($ln in $mapInput) {
            $targetAcc = ""
            $pxVal = ""
            if ($ln -match '^(Acc_\d+)\s*\|\s*(.*)$') {
                $targetAcc = $matches[1]
                $pxVal = $matches[2].Trim()
            }
            else {
                $extraPlainForPool += $ln
                if ($seqIdx -lt $boxNamesNow.Count) {
                    $targetAcc = $boxNamesNow[$seqIdx]
                    $pxVal = $ln
                    $seqIdx++
                }
            }
            if (-not $targetAcc) { continue }
            if ($pxVal -and $pxVal -ne "Local") {
                $sp = Parse-BoxProxySpec $pxVal
                if ($sp.Mode -eq "INVALID") {
                    $errList += "$targetAcc -> $pxVal"
                    continue
                }
            } else {
                $pxVal = ""
            }
            $accFolder = Join-Path $AccountsRoot $targetAcc
            if ([System.IO.Directory]::Exists($accFolder)) {
                $en = Ensure-AccountMetaEntry $m $targetAcc
                $prevPxNorm = if ($en.Proxy -and $en.Proxy -ne "Local") { [string]$en.Proxy } else { "" }
                $pxChanged = ($prevPxNorm -ne $pxVal)
                if ($pxChanged) {
                    $en.Proxy = $pxVal
                    $m[$targetAcc] = $en
                    $anyMetaChanged = $true
                    if (-not $deferSbie) {
                        Update-AccountLauncherBat $targetAcc $en
                        Ensure-SandboxieBox $targetAcc $accFolder $true
                    }
                    if ($null -eq $touchedBoxes) { $touchedBoxes = @() }
                    $touchedBoxes += @{ Name = $targetAcc; Dir = $accFolder; Entry = $en }
                }
                $savedCnt++
                if ($pxVal -ne "") { $assignedCnt++ }
            }
        }
        if ((-not $deferSbie) -and $touchedBoxes -and $touchedBoxes.Count -gt 0) {
            Reload-SandboxieConfiguration
        }

        $finalPool = @($poolExp.ValidPool)
        if ($extraPlainForPool.Count -gt 0) {
            $mergedExp = Expand-ProxyPoolInputLines ($finalPool + $extraPlainForPool) $false
            $finalPool = @($mergedExp.ValidPool)
        }
        if ($forceSplitFromPool -or $wasPoolDirty -or $extraPlainForPool.Count -gt 0) {
            Save-ProxyPoolLines $finalPool
        }
        if ($anyMetaChanged) {
            Save-AccountMeta $m
        }

        $refreshedMap = @()
        $actualAssigned = 0
        foreach ($bnNow in $boxNamesNow) {
            $en = Ensure-AccountMetaEntry $m $bnNow
            $px = if ($en.Proxy -and $en.Proxy -ne "Local") { [string]$en.Proxy } else { "" }
            if ($px -ne "") { $actualAssigned++ }
            $refreshedMap += "$bnNow|$px"
        }
        if ($anyMetaChanged -or $forceSplitFromPool -or $wasPoolDirty -or $wasMapDirty) {
            $uiState.InternalSync = $true
            try {
                $newPoolTxt = ($finalPool -join "`r`n")
                $newMapTxt  = ($refreshedMap -join "`r`n")
                if ($tbPool.Text -ne $newPoolTxt) { $tbPool.Text = $newPoolTxt }
                if ($tbBoxMap.Text -ne $newMapTxt) { $tbBoxMap.Text = $newMapTxt }
            } finally {
                $uiState.InternalSync = $false
            }
            & $updateStatsBannerFn $finalPool.Count $actualAssigned $boxNamesNow.Count
        }
        $uiState.PoolDirty = $false
        $uiState.MapDirty  = $false

        $spareCnt = if ($finalPool.Count -gt $boxNamesNow.Count) { ($finalPool.Count - $boxNamesNow.Count) } else { 0 }
        return @{
            Saved        = $savedCnt
            Assigned     = $actualAssigned
            TotalBoxes   = $boxNamesNow.Count
            PoolCount    = $finalPool.Count
            SpareCount   = $spareCnt
            Errors       = $errList
            TouchedBoxes = if ($touchedBoxes) { $touchedBoxes } else { @() }
        }
    }

    $runSaveAndSyncUiFn = {
        param([bool]$forceSplit = $false)
        $tbResult.ForeColor = [System.Drawing.Color]::FromArgb(250, 204, 21)
        $tbResult.Text = U "\u0110ang chia Proxy & \u0111\u1ed3ng b\u1ed9 ProxiFyre ng\u1ea7m..."

        $shouldSyncPf = (Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)
        $r = & $applyLinesFn $forceSplit (-not $shouldSyncPf)
        if ($r.Errors.Count -gt 0) {
            $tbResult.ForeColor = [System.Drawing.Color]::FromArgb(248, 113, 113)
            $tbResult.Text = (U "D\u00f2ng sai \u0111\u1ecbnh d\u1ea1ng Proxy:`r`n") + ($r.Errors -join "`r`n")
            return
        }
        Write-AppLog "PROXY" ((U "\u0110\u00e3 chia Proxy cho ") + "$($r.Assigned)/$($r.TotalBoxes) Box (Kho: $($r.PoolCount), " + (U "D\u1ef1 ph\u00f2ng: ") + "$($r.SpareCount)).")
        $sumLine = (U "\u2714 \u0110\u00e3 t\u1ef1 \u0111\u1ed9ng chia Proxy cho ") + "$($r.Assigned)/$($r.TotalBoxes) Box | " + (U "Kho l\u01b0u: ") + "$($r.PoolCount) Proxy (" + (U "D\u1ef1 ph\u00f2ng Box m\u1edbi: ") + "$($r.SpareCount))!"
        $tbResult.ForeColor = [System.Drawing.Color]::FromArgb(134, 239, 172)
        $tbResult.Text = $sumLine
        if ($script:ActiveBulkProxyDlgCtx) { $script:ActiveBulkProxyDlgCtx.SumLine = $sumLine }

        if ($shouldSyncPf -or (-not (Test-Path function:Start-ZigpUiBackgroundPsWork))) {
            $syncRes = @{ Ok = $false }
            try { $syncRes = Install-OrSyncProxiFyreService $false } catch {}
            if (-not $dlg.IsDisposed) {
                $tbResult.ForeColor = [System.Drawing.Color]::FromArgb(134, 239, 172)
                if ($syncRes.Ok) {
                    $tbResult.Text = $sumLine + "`r`n" + (U "\u2714 ProxiFyre \u0111\u00e3 \u0111\u1ed3ng b\u1ed9 ng\u1ea7m t\u1ef1 \u0111\u1ed9ng (Kh\u00f4ng c\u1ea7n h\u1ecfi quy\u1ec1n Admin)!")
                } else {
                    $tbResult.Text = $sumLine
                }
            }
            Refresh-AllBoxesGrid
        } else {
            $bgSbieScript = @'
param($boxesArg, $ctxEnv)
foreach ($bx in @($boxesArg)) {
    if ($bx -and $bx.Name -and $bx.Dir) {
        if ($bx.Entry) { Update-AccountLauncherBat $bx.Name $bx.Entry }
        Ensure-SandboxieBox $bx.Name $bx.Dir $true
    }
}
if ($boxesArg -and @($boxesArg).Count -gt 0) {
    Reload-SandboxieConfiguration
}
return @{ Ok = $true }
'@
            Start-ZigpUiBackgroundPsWork -TaskKey "BulkProxySbieSync" -ScriptBody $bgSbieScript -Argument @($r.TouchedBoxes) -Control $dlg -ReplacePending -OnComplete {
                param($bgRes)
                $bCtx = $script:ActiveBulkProxyDlgCtx
                $tCtrl = if ($bCtx -and $bCtx.Dlg -and (-not $bCtx.Dlg.IsDisposed)) { $bCtx.Dlg } else { $form }
                if (Test-Path function:Install-OrSyncProxiFyreServiceAsync) {
                    [void](Install-OrSyncProxiFyreServiceAsync -PromptBeforeAdmin $false -ForceSync $false -SkipLiveProbe $false -Control $tCtrl -TaskKey "BulkProxyPfSync" -OnComplete {
                        param($syncRes)
                        $bc = $script:ActiveBulkProxyDlgCtx
                        if ($bc -and $bc.Dlg -and (-not $bc.Dlg.IsDisposed) -and $bc.TbResult) {
                            $bc.TbResult.ForeColor = [System.Drawing.Color]::FromArgb(134, 239, 172)
                            if ($syncRes -and $syncRes.Ok) {
                                $bc.TbResult.Text = $bc.SumLine + "`r`n" + (U "\u2714 ProxiFyre \u0111\u00e3 \u0111\u1ed3ng b\u1ed9 ng\u1ea7m t\u1ef1 \u0111\u1ed9ng (Kh\u00f4ng c\u1ea7n h\u1ecfi quy\u1ec1n Admin)!")
                            } else {
                                $bc.TbResult.Text = $bc.SumLine
                            }
                        }
                        Refresh-AllBoxesGrid
                    })
                } else {
                    Refresh-AllBoxesGrid
                }
            }
        }
    }

    $bPasteSplit.Add_Click({
            $clipTxt = ""
            try { $clipTxt = [System.Windows.Forms.Clipboard]::GetText() } catch {}
            if (-not $clipTxt -or $clipTxt.Trim() -eq "") {
                $tbResult.ForeColor = [System.Drawing.Color]::FromArgb(250, 204, 21)
                $tbResult.Text = U "Clipboard \u0111ang tr\u1ed1ng! H\u00e3y Copy danh s\u00e1ch ip:port:user:pass tr\u01b0\u1edbc ho\u1eb7c d\u00e1n th\u1eb3ng v\u00e0o \u00f4 s\u1ed1 1."
                return
            }
            $uiState.InternalSync = $true
            try {
                $tbPool.Text = $clipTxt.Trim()
            } finally {
                $uiState.InternalSync = $false
            }
            $uiState.PoolDirty = $true
            & $syncPoolPreviewToMapFn
            & $runSaveAndSyncUiFn $true
        })

    $bReSplit.Add_Click({
            $uiState.PoolDirty = $true
            & $syncPoolPreviewToMapFn
            $tbResult.ForeColor = [System.Drawing.Color]::FromArgb(134, 239, 172)
            $tbResult.Text = U "\u0110\u00e3 chia l\u1ea1i danh s\u00e1ch Proxy t\u1eeb Kho sang c\u00e1c Box. B\u1ea5m [T\u1ef1 Chia & L\u01b0u Proxy] \u0111\u1ec3 \u00e1p d\u1ee5ng!"
        })

    $bClearPool.Add_Click({
            $uiState.InternalSync = $true
            try {
                $tbPool.Text = ""
                $emptyMap = @($boxNames | ForEach-Object { "${_}|" })
                $tbBoxMap.Text = ($emptyMap -join "`r`n")
            } finally {
                $uiState.InternalSync = $false
            }
            $uiState.PoolDirty = $true
            & $updateStatsBannerFn 0 0 $boxNames.Count
            $tbResult.ForeColor = [System.Drawing.Color]::FromArgb(250, 204, 21)
            $tbResult.Text = U "\u0110\u00e3 x\u00f3a tr\u1eafng danh s\u00e1ch! B\u1ea5m [T\u1ef1 Chia & L\u01b0u Proxy] n\u1ebfu mu\u1ed1n l\u01b0u tr\u1ea1ng th\u00e1i kh\u00f4ng d\u00f9ng Proxy."
        })

    $bSaveAll.Add_Click({
            $shouldForceSplit = ($uiState.PoolDirty -or (($tbPool.Text.Trim() -ne "") -and ($tbBoxMap.Text -notmatch 'Acc_\d+\|\S+')))
            & $runSaveAndSyncUiFn $shouldForceSplit
        })

    $bTestAll.Add_Click({
            $shouldSyncTest = (Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)
            $r = $null
            if ($uiState.PoolDirty -or $uiState.MapDirty) {
                $r = & $applyLinesFn $false (-not $shouldSyncTest)
                if ($r.Errors.Count -gt 0) {
                    $tbResult.ForeColor = [System.Drawing.Color]::FromArgb(248, 113, 113)
                    $tbResult.Text = (U "D\u00f2ng sai \u0111\u1ecbnh d\u1ea1ng Proxy:`r`n") + ($r.Errors -join "`r`n")
                    return
                }
            }
            $tbResult.ForeColor = [System.Drawing.Color]::FromArgb(250, 204, 21)
            $tbResult.Text = U "\u0110ang chu\u1ea9n b\u1ecb ki\u1ec3m tra song song IP ra Internet..."

            $bTestAll.Enabled    = $false
            $bSaveAll.Enabled    = $false
            $bExpPpx.Enabled     = $false
            $bPasteSplit.Enabled = $false
            $bReSplit.Enabled    = $false
            $bClearPool.Enabled  = $false
            $bCancelTest.Enabled = $true

            $progCb = {
                param($doneN, $totalN)
                $bc = $script:ActiveBulkProxyDlgCtx
                if ($bc -and $bc.Dlg -and (-not $bc.Dlg.IsDisposed) -and $bc.TbResult) {
                    $bc.TbResult.Text = (U "\u0110ang ki\u1ec3m tra song song IP ra Internet c\u1ee7a t\u1eebng Box... (") + "$doneN/$totalN)"
                }
            }
            $onTestDone = {
                param($allRes)
                $bc = $script:ActiveBulkProxyDlgCtx
                if ($bc -and $bc.Dlg -and (-not $bc.Dlg.IsDisposed)) {
                    $bc.TestPending         = $false
                    $bc.BTestAll.Enabled    = $true
                    $bc.BSaveAll.Enabled    = $true
                    $bc.BExpPpx.Enabled     = $true
                    $bc.BPasteSplit.Enabled = $true
                    $bc.BReSplit.Enabled    = $true
                    $bc.BClearPool.Enabled  = $true
                    $bc.BCancelTest.Enabled = $false
                    $repLines = @()
                    $seenIps = @{}
                    $okCnt = 0
                    $failCnt = 0
                    foreach ($res in @($allRes)) {
                        if ($null -eq $res) { continue }
                        if ($res.Ok) {
                            $okCnt++
                            $dupWarn = if ($seenIps.ContainsKey($res.ExitIp)) { (U "  [TR\u00d9NG IP v\u1edbi ") + $seenIps[$res.ExitIp] + "]" } else { $seenIps[$res.ExitIp] = $res.AccName; "" }
                            $repLines += ("{0,-7} : {1}{2}" -f $res.AccName, $res.Message, $dupWarn)
                        }
                        else {
                            $failCnt++
                            $repLines += ("{0,-7} : FAIL - {1}" -f $res.AccName, $res.Message)
                        }
                    }
                    $hdrSummary = (U "=== K\u1ebeT QU\u1ea2 CHECK IP: ") + "$okCnt OK / $failCnt FAIL ==="
                    $bc.TbResult.ForeColor = if ($failCnt -eq 0) { [System.Drawing.Color]::FromArgb(134, 239, 172) } else { [System.Drawing.Color]::FromArgb(250, 204, 21) }
                    $bc.TbResult.Text = (@($hdrSummary) + $repLines) -join "`r`n"
                }
                Refresh-AllBoxesGrid
            }

            $dispatchProxyTestFn = {
                $bc = $script:ActiveBulkProxyDlgCtx
                if (-not $bc -or (-not $bc.Dlg) -or $bc.Dlg.IsDisposed -or (-not $bc.TestPending)) { return }
                $ta = $bc.TestArgs
                $boxNamesTest = @()
                if ($AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot)) {
                    $boxNamesTest = @([System.IO.Directory]::GetDirectories($AccountsRoot) | ForEach-Object { [System.IO.Path]::GetFileName($_) } | Sort-Object {
                            if ($_ -match '(\d+)$') { [int]$matches[1] } else { 9999 }
                        })
                }
                $bc.TbResult.Text = (U "\u0110ang ki\u1ec3m tra song song IP ra Internet c\u1ee7a ") + "$($boxNamesTest.Count) Box..."
                $m = Get-AccountMeta
                $probeItems = New-Object System.Collections.Generic.List[hashtable] ($boxNamesTest.Count)
                foreach ($bnT in $boxNamesTest) {
                    $pxT = if ($m.ContainsKey($bnT) -and $m[$bnT] -and $m[$bnT].Proxy) { [string]$m[$bnT].Proxy } else { "" }
                    [void]$probeItems.Add(@{ AccName = $bnT; Proxy = $pxT })
                }
                if ((-not $ta.ShouldSync) -and $ta.Touched -and @($ta.Touched).Count -gt 0 -and (Test-Path function:Start-ZigpUiBackgroundPsWork)) {
                    $bgTestSbieScript = @'
param($boxesArg, $ctxEnv)
foreach ($bx in @($boxesArg)) {
    if ($bx -and $bx.Name -and $bx.Dir) {
        if ($bx.Entry) { Update-AccountLauncherBat $bx.Name $bx.Entry }
        Ensure-SandboxieBox $bx.Name $bx.Dir $true
    }
}
Reload-SandboxieConfiguration
return @{ Ok = $true }
'@
                    Start-ZigpUiBackgroundPsWork -TaskKey "BulkProxyTestSbie" -ScriptBody $bgTestSbieScript -Argument @($ta.Touched) -Control $bc.Dlg -ReplacePending
                }
                [void](Test-AllBoxesProxyParallel -boxItems $probeItems.ToArray() -onProgress $ta.ProgCb -onComplete $ta.OnDone -control $bc.Dlg -Async -TaskKey "BulkProxyDialogCheck")
            }

            $touchedList = if ($r -and $r.TouchedBoxes) { @($r.TouchedBoxes) } else { @() }
            if ($script:ActiveBulkProxyDlgCtx) {
                $script:ActiveBulkProxyDlgCtx.TestPending = $true
                $script:ActiveBulkProxyDlgCtx.TestArgs = @{
                    ShouldSync = $shouldSyncTest
                    Touched    = $touchedList
                    ProgCb     = $progCb
                    OnDone     = $onTestDone
                }
            }
            if ((-not $shouldSyncTest) -and (Test-Path function:Schedule-ZigpUiTimerOnce)) {
                Schedule-ZigpUiTimerOnce "bulk_proxy_dispatch_test" 15 $dispatchProxyTestFn
            } else {
                & $dispatchProxyTestFn
            }
        })

    $bCancelTest.Add_Click({
            if ($script:ActiveBulkProxyDlgCtx) {
                $script:ActiveBulkProxyDlgCtx.TestPending = $false
            }
            if ("RoKAsyncEngine" -as [type]) {
                [RoKAsyncEngine]::CancelTask("BulkProxyDialogCheck")
            }
            $bc = $script:ActiveBulkProxyDlgCtx
            if ($bc -and $bc.Dlg -and (-not $bc.Dlg.IsDisposed)) {
                $bc.BTestAll.Enabled    = $true
                $bc.BSaveAll.Enabled    = $true
                $bc.BExpPpx.Enabled     = $true
                $bc.BPasteSplit.Enabled = $true
                $bc.BReSplit.Enabled    = $true
                $bc.BClearPool.Enabled  = $true
                $bc.BCancelTest.Enabled = $false
                $bc.TbResult.ForeColor  = [System.Drawing.Color]::FromArgb(250, 204, 21)
                $bc.TbResult.Text       = U "\u0110\u00e3 h\u1ee7y ki\u1ec3m tra IP."
            }
        })

    $bExpPpx.Add_Click({
            $shouldSyncPpx = (Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)
            $shouldForceSplit = ($uiState.PoolDirty -or (($tbPool.Text.Trim() -ne "") -and ($tbBoxMap.Text -notmatch 'Acc_\d+\|\S+')))
            $r = & $applyLinesFn $shouldForceSplit (-not $shouldSyncPpx)
            $tbResult.ForeColor = [System.Drawing.Color]::FromArgb(250, 204, 21)
            $tbResult.Text = U "\u0110ang c\u00e0i \u0111\u1eb7t / \u0111\u1ed3ng b\u1ed9 d\u1ecbch v\u1ee5 ProxiFyre (H\u00e3y b\u1ea5m Yes n\u1ebfu Windows h\u1ecfi quy\u1ec1n Admin)..."

            if ($shouldSyncPpx -or (-not (Test-Path function:Start-ZigpUiBackgroundPsWork))) {
                $actRes = Install-OrSyncProxiFyreService $false
                if (-not $dlg.IsDisposed) {
                    if ($actRes.Ok) {
                        Write-AppLog "PROXY" ("ProxiFyre OK -> " + $actRes.Message)
                        $tbResult.ForeColor = [System.Drawing.Color]::FromArgb(134, 239, 172)
                        $tbResult.Text = (U "\u2714 ") + $actRes.Message + "`r`n- Config: " + (Join-Path $ConfigRoot "app-config.json") + "`r`n- Proxifier (.ppx): " + (Join-Path $ConfigRoot "RoK_PerBox_Proxies.ppx")
                    }
                    else {
                        $tbResult.ForeColor = [System.Drawing.Color]::FromArgb(248, 113, 113)
                        $tbResult.Text = $actRes.Message
                    }
                }
                Refresh-AllBoxesGrid
            } else {
                $bgExpScript = @'
param($boxesArg, $ctxEnv)
foreach ($bx in @($boxesArg)) {
    if ($bx -and $bx.Name -and $bx.Dir) {
        if ($bx.Entry) { Update-AccountLauncherBat $bx.Name $bx.Entry }
        Ensure-SandboxieBox $bx.Name $bx.Dir $true
    }
}
if ($boxesArg -and @($boxesArg).Count -gt 0) {
    Reload-SandboxieConfiguration
}
return @{ Ok = $true }
'@
                Start-ZigpUiBackgroundPsWork -TaskKey "BulkProxyExpSbie" -ScriptBody $bgExpScript -Argument @($r.TouchedBoxes) -Control $dlg -ReplacePending -OnComplete {
                    param($bgRes)
                    $bc = $script:ActiveBulkProxyDlgCtx
                    $tCtrl = if ($bc -and $bc.Dlg -and (-not $bc.Dlg.IsDisposed)) { $bc.Dlg } else { $form }
                    if (Test-Path function:Install-OrSyncProxiFyreServiceAsync) {
                        [void](Install-OrSyncProxiFyreServiceAsync -PromptBeforeAdmin $false -ForceSync $false -SkipLiveProbe $false -Control $tCtrl -TaskKey "BulkProxyExpPfSync" -OnComplete {
                            param($actRes)
                            $bCtx = $script:ActiveBulkProxyDlgCtx
                            if ($bCtx -and $bCtx.Dlg -and (-not $bCtx.Dlg.IsDisposed) -and $bCtx.TbResult) {
                                if ($actRes -and $actRes.Ok) {
                                    Write-AppLog "PROXY" ("ProxiFyre OK -> " + $actRes.Message)
                                    $bCtx.TbResult.ForeColor = [System.Drawing.Color]::FromArgb(134, 239, 172)
                                    $bCtx.TbResult.Text = (U "\u2714 ") + $actRes.Message + "`r`n- Config: " + (Join-Path $ConfigRoot "app-config.json") + "`r`n- Proxifier (.ppx): " + (Join-Path $ConfigRoot "RoK_PerBox_Proxies.ppx")
                                }
                                else {
                                    $bCtx.TbResult.ForeColor = [System.Drawing.Color]::FromArgb(248, 113, 113)
                                    $bCtx.TbResult.Text = if ($actRes -and $actRes.Message) { [string]$actRes.Message } else { "" }
                                }
                            }
                            Refresh-AllBoxesGrid
                        })
                    }
                }
            }
        })

    $dlg.Add_FormClosing({
            if ("RoKAsyncEngine" -as [type]) {
                [RoKAsyncEngine]::CancelTask("BulkProxyDialogCheck")
            }
        })

    $dlg.Add_Shown({
            $tbPool.Focus()
            $tbPool.SelectAll()
        })

    $dlg.Controls.AddRange(@(
            $lblGuide,
            $lblLeftTitle, $bPasteSplit, $bReSplit, $bClearPool, $tbPool, $lblPoolStats,
            $lblRightTitle, $chkWrapPool, $tbBoxMap, $lblMapHint,
            $lblOut, $tbResult,
            $bSaveAll, $bTestAll, $bCancelTest, $bExpPpx
        ))
    [void]$dlg.ShowDialog($form)
    Refresh-AllBoxesGrid
}

function Show-SystemOptimizeDialog {
    Load-SystemOptConfigFromDisk

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "C\u00e0i \u0111\u1eb7t T\u1ed1i \u01afu H\u1ec7 Th\u1ed1ng & H\u1ea1 FPS") 520 468

    $chkDummyMaster = New-Object System.Windows.Forms.CheckBox
    $chkDummyMaster.Checked = [bool]$script:SysOptConfig.Enabled
    $banner = New-FeatureBanner $dlg 16 10 488 "" `
        (U "T\u1ed1i \u01afu H\u1ec7 Th\u1ed1ng, H\u1ea1 FPS & Treo \u0110a C\u1eeda S\u1ed5") `
        (U "Kh\u00f3a FPS si\u00eau th\u1ea5p (5-15 FPS), gi\u1ea3m t\u1ea3i CPU/GPU v\u00e0 t\u1ef1 n\u00e9n RAM khi treo nhi\u1ec1u Box.") `
        "cityhall" $null $chkDummyMaster

    [void](New-UiSectionHeader $dlg (U "CPU, \u0110\u1ed3 h\u1ecda, Kh\u00f3a FPS & Ti\u1ebfn tr\u00ecnh") 16 66 488)
    $cEcoCpu  = New-UiToggleCard $dlg 12 86  492 28 (U "H\u1ea1 \u01b0u ti\u00ean CPU & b\u1eadt ch\u1ebf \u0111\u1ed9 Ti\u1ebft ki\u1ec7m (EcoQoS) cho Game") "" $null ([bool]$script:SysOptConfig.EcoCpuMode)
    $cLowGpu  = New-UiToggleCard $dlg 12 114 492 28 (U "\u00c9p m\u1ee9c \u0110\u1ed3 h\u1ecda Th\u1ea5p & t\u1eaft B\u00f3ng \u0111\u1ed5 (gi\u1ea3m t\u1ea3i GPU / VRAM)") "" $null ([bool]$script:SysOptConfig.LowGpuPreset)
    $cKillCr  = New-UiToggleCard $dlg 12 142 492 28 (U "T\u1ef1 \u0111\u00f3ng ti\u1ebfn tr\u00ecnh r\u00e1c UnityCrashHandler ng\u1ea7m") "" $null ([bool]$script:SysOptConfig.KillCrashHelper)

    $lFps = New-Object System.Windows.Forms.Label
    $lFps.Text = U "Gi\u1edbi h\u1ea1n FPS / Box:"
    $lFps.ForeColor = $script:UiTextSub
    $lFps.Location = New-Object System.Drawing.Point(16, 177)
    $lFps.Size = New-Object System.Drawing.Size(132, 18)
    $dlg.Controls.Add($lFps)

    $initFps = if ($null -ne $script:SysOptConfig.TargetFps -and $script:SysOptConfig.TargetFps -ge 4) { [int]$script:SysOptConfig.TargetFps } else { 25 }
    $stepFps = New-UiStepper $dlg 150 173 112 26 4 120 1 $initFps "FPS"
    $fpsChips = @()
    $fx = 270
    foreach ($fv in @(10, 15, 25, 30)) {
        $ch = New-UiChip $dlg "${fv}fps" $fx 174 54 24
        $fvCap = $fv
        $ch.Add_Click({ $stepFps.Value = $fvCap }.GetNewClosure())
        $fpsChips += @{ Val = $fv; Chip = $ch }
        $fx += 59
    }

    [void](New-UiSectionHeader $dlg (U "T\u1ef1 \u0111\u1ed9ng thu h\u1ed3i RAM") 16 212 488)
    $cTrimRam = New-UiToggleCard $dlg 12 232 492 28 (U "T\u1ef1 \u0111\u1ed9ng n\u00e9n WorkingSet & gi\u1ea3i ph\u00f3ng RAM \u0111\u1ecbnh k\u1ef3") "" $null ([bool]$script:SysOptConfig.AutoTrimRam)

    $lIntv = New-Object System.Windows.Forms.Label
    $lIntv.Text = U "Chu k\u1ef3 d\u1ecdn RAM:"
    $lIntv.ForeColor = $script:UiTextSub
    $lIntv.Location = New-Object System.Drawing.Point(16, 266)
    $lIntv.Size = New-Object System.Drawing.Size(132, 18)
    $dlg.Controls.Add($lIntv)

    $stepIntv = New-UiStepper $dlg 150 262 112 26 10 600 5 ([int]$script:SysOptConfig.TrimIntervalSec) "s"
    $intvChips = @()
    $ix = 270
    foreach ($iv in @(15, 30, 60, 120)) {
        $ch = New-UiChip $dlg "${iv}s" $ix 263 54 24
        $ivCap = $iv
        $ch.Add_Click({ $stepIntv.Value = $ivCap }.GetNewClosure())
        $intvChips += @{ Val = $iv; Chip = $ch }
        $ix += 59
    }

    $lCeil = New-Object System.Windows.Forms.Label
    $lCeil.Text = U "Ng\u01b0\u1ee1ng RAM / Box:"
    $lCeil.ForeColor = $script:UiTextSub
    $lCeil.Location = New-Object System.Drawing.Point(16, 298)
    $lCeil.Size = New-Object System.Drawing.Size(132, 18)
    $dlg.Controls.Add($lCeil)

    $stepCeil = New-UiStepper $dlg 150 294 112 26 0 8192 100 ([int]$script:SysOptConfig.RamCeilingMB) "M"
    $ceilChips = @()
    $cx = 270
    foreach ($cv in @(
        @{ V = 0;    L = (U "T\u1eaft") },
        @{ V = 700;  L = "700M" },
        @{ V = 900;  L = "900M" },
        @{ V = 1200; L = "1200M" }
    )) {
        $ch = New-UiChip $dlg $cv.L $cx 295 54 24
        $cvCap = $cv.V
        $ch.Add_Click({ $stepCeil.Value = $cvCap }.GetNewClosure())
        $ceilChips += @{ Val = $cv.V; Chip = $ch }
        $cx += 59
    }

    [void](New-UiSectionHeader $dlg (U "B\u1ed1 c\u1ee5c c\u1eeda s\u1ed5 & V\u00f2ng xoay") 16 330 488)
    $cAutoArr = New-UiToggleCard $dlg 12 350 184 28 (U "T\u1ef1 x\u1ebfp Box m\u1edbi") "" $null ([bool]$script:SysOptConfig.AutoArrangeNew)

    $layItems = @(
        (U "X\u1ebfp Ngang"),
        (U "X\u1ebfp T\u1ea7ng")
    )
    $layIdx = if ($script:SysOptConfig.LayoutMode -eq "CASCADE") { 1 } else { 0 }
    $sbLayout = New-UiSelectBox $dlg 200 351 166 25 $layItems $layIdx

    $lRest = New-Object System.Windows.Forms.Label
    $lRest.Text = U "Ngh\u1ec9:"
    $lRest.ForeColor = $script:UiTextMuted
    $lRest.Location = New-Object System.Drawing.Point(374, 355)
    $lRest.Size = New-Object System.Drawing.Size(36, 18)
    $dlg.Controls.Add($lRest)

    $stepRest = New-UiStepper $dlg 412 351 92 25 0 3600 5 ([int]$script:SysOptConfig.CycleRestSec) "s"

    $syncOptChips = {
        foreach ($it in $fpsChips)  { $it.Chip.IsActive = ($stepFps.Value  -eq $it.Val) }
        foreach ($it in $intvChips) { $it.Chip.IsActive = ($stepIntv.Value -eq $it.Val) }
        foreach ($it in $ceilChips) { $it.Chip.IsActive = ($stepCeil.Value -eq $it.Val) }
    }
    $stepFps.Add_ValueChanged($syncOptChips)
    $stepIntv.Add_ValueChanged($syncOptChips)
    $stepCeil.Add_ValueChanged($syncOptChips)
    & $syncOptChips

    $lblStatus = New-QuietStatusBar $dlg 16 384 488
    $updateOptStatus = {
        $m = Get-LiveGameSystemMetrics $true
        if ($m.Count -eq 0) {
            $lblStatus.Text = (U "Tr\u1ea1ng th\u00e1i: Ch\u01b0a m\u1edf Game  \u2022  Kh\u00f3a ") + "$($stepFps.Value) FPS/Box & t\u1ed1i \u01b0u CPU/RAM ngay khi Box ch\u1ea1y."
        } else {
            $lblStatus.Text = (U "\u0110ang ch\u1ea1y: ") + "$($m.Count) " + (U "c\u1eeda s\u1ed5 (Kh\u00f3a ") + "$($stepFps.Value) FPS)  \u2022  CPU Game: $($m.CpuPct)%  \u2022  RAM: $($m.RamMB) MB"
        }
    }
    & $updateOptStatus
    [void](Attach-DialogAutoRefresh $dlg $updateOptStatus 1800)

    $applySysOpt = {
        $stepFps.CommitTypedText($false)
        $stepIntv.CommitTypedText($false)
        $stepCeil.CommitTypedText($false)
        $stepRest.CommitTypedText($false)
        $script:SysOptConfig.Enabled         = [bool]$banner.MasterChecked
        $script:SysOptConfig.EcoCpuMode      = [bool]$cEcoCpu.Checked
        $script:SysOptConfig.LowGpuPreset    = [bool]$cLowGpu.Checked
        $script:SysOptConfig.TargetFps       = [int]$stepFps.Value
        $script:SysOptConfig.KillCrashHelper = [bool]$cKillCr.Checked
        $script:SysOptConfig.AutoTrimRam     = [bool]$cTrimRam.Checked
        $script:SysOptConfig.TrimIntervalSec = [int]$stepIntv.Value
        $script:SysOptConfig.RamCeilingMB    = [int]$stepCeil.Value
        $script:SysOptConfig.AutoArrangeNew  = [bool]$cAutoArr.Checked
        $script:SysOptConfig.LayoutMode      = if ($sbLayout.SelectedIndex -eq 1) { "CASCADE" } else { "HORIZONTAL" }
        $script:AutoArrangeSig = ""
        $script:SysOptConfig.CycleRestSec    = [int]$stepRest.Value
        if ($null -ne $chkAutoTrimRam) { $chkAutoTrimRam.Checked = [bool]($script:SysOptConfig.Enabled -and $script:SysOptConfig.AutoTrimRam) }
        Save-SystemOptConfigToDisk
        [void](Invoke-SystemOptimizationPass $false $false)
    }

    $btnTrimNow = New-MinimalButton (U "D\u1ecdn RAM ngay") 16  422 112 32 $false
    $btnReset   = New-MinimalButton (U "M\u1eb7c \u0111\u1ecbnh") 134 422 94  32 $false
    $btnSave    = New-MinimalButton (U "L\u01b0u")          320 422 98  32 $true
    $btnClose   = New-MinimalButton (U "\u0110\u00f3ng")    424 422 80  32 $false
    $dlg.Controls.AddRange(@($btnTrimNow, $btnReset, $btnSave, $btnClose))

    $btnTrimNow.Add_Click({
        & $applySysOpt
        [void](Invoke-SystemOptimizationPass $true $true)
        & $updateOptStatus
    })
    $btnReset.Add_Click({
        $banner.SetMasterCheckedSilent($true)
        $cEcoCpu.SetCheckedSilent($true)
        $cLowGpu.SetCheckedSilent($true)
        $cKillCr.SetCheckedSilent($true)
        $stepFps.Value  = 10
        $cTrimRam.SetCheckedSilent($true)
        $stepIntv.Value = 30
        $stepCeil.Value = 900
        $cAutoArr.SetCheckedSilent($true)
        $sbLayout.SetSelectedIndexSilent(0)
        $stepRest.Value = 5
        & $syncOptChips
    })
    $btnSave.Add_Click({
        & $applySysOpt
        Write-AppLog "SYSTEM" ((U "\u0110\u00e3 l\u01b0u [T\u1ed1i \u01afu H\u1ec7 Th\u1ed1ng]: Kh\u00f3a ") + $script:SysOptConfig.TargetFps + " FPS/Box, EcoCPU=" + $script:SysOptConfig.EcoCpuMode + ", TrimRAM=" + $script:SysOptConfig.TrimIntervalSec + "s")
        $dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $dlg.Close()
    })
    $btnClose.Add_Click({ $dlg.Close() })
    [void]$dlg.ShowDialog($form)
}

function Update-GamePathsStatus([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $vVnRaw = $ctx.VnTextBox.Text.Trim()
    if (-not $vVnRaw) {
        $ctx.VnStatusLabel.ForeColor = $script:UiTextMuted
        $ctx.VnStatusLabel.Text = U "Ch\u01b0a c\u00f3"
    } elseif (Test-ValidRoKGameFolder $vVnRaw) {
        $ctx.VnStatusLabel.ForeColor = [System.Drawing.Color]::FromArgb(110, 231, 183)
        $ctx.VnStatusLabel.Text = "OK"
    } else {
        $ctx.VnStatusLabel.ForeColor = [System.Drawing.Color]::FromArgb(248, 113, 113)
        $ctx.VnStatusLabel.Text = U "L\u1ed7i"
    }

    $vInRaw = $ctx.IntlTextBox.Text.Trim()
    if (-not $vInRaw) {
        $ctx.IntlStatusLabel.ForeColor = $script:UiTextMuted
        $ctx.IntlStatusLabel.Text = U "Ch\u01b0a c\u00f3"
    } elseif (Test-ValidRoKGameFolder $vInRaw) {
        $ctx.IntlStatusLabel.ForeColor = [System.Drawing.Color]::FromArgb(110, 231, 183)
        $ctx.IntlStatusLabel.Text = "OK"
    } else {
        $ctx.IntlStatusLabel.ForeColor = [System.Drawing.Color]::FromArgb(248, 113, 113)
        $ctx.IntlStatusLabel.Text = U "L\u1ed7i"
    }
}

function Invoke-GamePathsFolderBrowse([hashtable]$ctx, [System.Windows.Forms.TextBox]$targetTb, [string]$verName) {
    if ($null -eq $ctx -or $null -eq $targetTb) { return }
    $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
    $fbd.Description = (U "Ch\u1ecdn th\u01b0 m\u1ee5c game ") + $verName + " (MASS.exe):"
    $fbd.ShowNewFolderButton = $false
    if ($targetTb.Text.Trim() -and (Test-Path -LiteralPath $targetTb.Text.Trim())) {
        $fbd.SelectedPath = $targetTb.Text.Trim()
    }
    if ($fbd.ShowDialog($ctx.Dialog) -eq [System.Windows.Forms.DialogResult]::OK) {
        $validDir = Test-ValidRoKGameFolder $fbd.SelectedPath
        if (-not $validDir) {
            [System.Windows.Forms.MessageBox]::Show(
                (U "Th\u01b0 m\u1ee5c ch\u01b0a h\u1ee3p l\u1ec7 (thi\u1ebfu MASS.exe, GameAssembly.dll ho\u1eb7c global-metadata.dat)."),
                (U "Th\u01b0 m\u1ee5c Game kh\u00f4ng h\u1ee3p l\u1ec7"),
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Warning
            ) | Out-Null
            return
        }
        $targetTb.Text = $validDir
    }
}

function Invoke-GamePathsSave([hashtable]$ctx) {
    if ($null -eq $ctx) { return $false }
    $ctx.State.LastError = ""
    $vnInput = $ctx.VnTextBox.Text.Trim()
    $intlInput = $ctx.IntlTextBox.Text.Trim()
    if ($vnInput) {
        $vVn = Test-ValidRoKGameFolder $vnInput
        if (-not $vVn) {
            $ctx.State.LastError = "INVALID_VN"
            if (-not $ctx.TestNoShow) {
                [System.Windows.Forms.MessageBox]::Show(
                    (U "Th\u01b0 m\u1ee5c b\u1ea3n Vi\u1ec7t Nam kh\u00f4ng h\u1ee3p l\u1ec7!"),
                    (U "L\u1ed7i \u0111\u01b0\u1eddng d\u1eabn"),
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Warning
                ) | Out-Null
            }
            return $false
        }
    }
    if ($intlInput) {
        $vIntl = Test-ValidRoKGameFolder $intlInput
        if (-not $vIntl) {
            $ctx.State.LastError = "INVALID_INTL"
            if (-not $ctx.TestNoShow) {
                [System.Windows.Forms.MessageBox]::Show(
                    (U "Th\u01b0 m\u1ee5c b\u1ea3n Qu\u1ed1c t\u1ebf kh\u00f4ng h\u1ee3p l\u1ec7!"),
                    (U "L\u1ed7i \u0111\u01b0\u1eddng d\u1eabn"),
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Warning
                ) | Out-Null
            }
            return $false
        }
    }
    if ($vnInput) {
        [void](Set-RoKGameDirForVersion "vn" $vnInput)
    } elseif ($Global:VnGameDir -and $intlInput) {
        $Global:VnGameDir = ""
        Sync-ComputedBaseGameDir
        Save-GamePathsConfigToDisk
    }
    if ($intlInput) {
        [void](Set-RoKGameDirForVersion "intl" $intlInput)
    } elseif ($Global:IntlGameDir -and $vnInput) {
        $Global:IntlGameDir = ""
        Sync-ComputedBaseGameDir
        Save-GamePathsConfigToDisk
    }
    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
        Write-AppLog "SYSTEM" ((U "\u0110\u00e3 l\u01b0u th\u01b0 m\u1ee5c Game: VN=[") + $Global:VnGameDir + "] | QT=[" + $Global:IntlGameDir + "].")
    }
    $ctx.Dialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ctx.Dialog.Close()
    return $true
}

function Show-GamePathsConfigDialog {
    param([switch]$TestNoShow)

    Load-GamePathsConfigFromDisk

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "Th\u01b0 m\u1ee5c Game") 560 156

    $pathState = @{ LastError = "" }
    $ctx = @{
        Dialog     = $dlg
        State      = $pathState
        TestNoShow = [bool]$TestNoShow
    }
    $dlg.Tag = $ctx

    $lblVn = New-Object System.Windows.Forms.Label
    $lblVn.Text = U "B\u1ea3n Vi\u1ec7t Nam:"
    $lblVn.UseMnemonic = $false
    $lblVn.ForeColor = $script:UiTextSub
    $lblVn.Location = New-Object System.Drawing.Point(16, 21)
    $lblVn.Size = New-Object System.Drawing.Size(102, 20)

    $tbVn = New-Object System.Windows.Forms.TextBox
    $tbVn.Location = New-Object System.Drawing.Point(122, 18)
    $tbVn.Size = New-Object System.Drawing.Size(292, 24)
    $tbVn.BackColor = $BgLog
    $tbVn.ForeColor = $script:UiTextPrimary
    $tbVn.BorderStyle = "FixedSingle"
    $tbVn.Text = if ($Global:VnGameDir) { [string]$Global:VnGameDir } else { "" }

    $btnBrowseVn = New-MinimalButton (U "Ch\u1ecdn...") 420 17 72 26 $false

    $lblVnStatus = New-Object System.Windows.Forms.Label
    $lblVnStatus.UseMnemonic = $false
    $lblVnStatus.Location = New-Object System.Drawing.Point(498, 21)
    $lblVnStatus.Size = New-Object System.Drawing.Size(50, 20)
    $lblVnStatus.Font = New-Object System.Drawing.Font("Segoe UI", 8.25, [System.Drawing.FontStyle]::Bold)

    $lblIntl = New-Object System.Windows.Forms.Label
    $lblIntl.Text = U "B\u1ea3n Qu\u1ed1c t\u1ebf:"
    $lblIntl.UseMnemonic = $false
    $lblIntl.ForeColor = $script:UiTextSub
    $lblIntl.Location = New-Object System.Drawing.Point(16, 59)
    $lblIntl.Size = New-Object System.Drawing.Size(102, 20)

    $tbIntl = New-Object System.Windows.Forms.TextBox
    $tbIntl.Location = New-Object System.Drawing.Point(122, 56)
    $tbIntl.Size = New-Object System.Drawing.Size(292, 24)
    $tbIntl.BackColor = $BgLog
    $tbIntl.ForeColor = $script:UiTextPrimary
    $tbIntl.BorderStyle = "FixedSingle"
    $tbIntl.Text = if ($Global:IntlGameDir) { [string]$Global:IntlGameDir } else { "" }

    $btnBrowseIntl = New-MinimalButton (U "Ch\u1ecdn...") 420 55 72 26 $false

    $lblIntlStatus = New-Object System.Windows.Forms.Label
    $lblIntlStatus.UseMnemonic = $false
    $lblIntlStatus.Location = New-Object System.Drawing.Point(498, 59)
    $lblIntlStatus.Size = New-Object System.Drawing.Size(50, 20)
    $lblIntlStatus.Font = New-Object System.Drawing.Font("Segoe UI", 8.25, [System.Drawing.FontStyle]::Bold)

    $ctx.VnTextBox = $tbVn
    $ctx.IntlTextBox = $tbIntl
    $ctx.VnStatusLabel = $lblVnStatus
    $ctx.IntlStatusLabel = $lblIntlStatus

    $onPathTextChanged = {
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) { Update-GamePathsStatus $c }
    }
    $tbVn.Add_TextChanged($onPathTextChanged)
    $tbIntl.Add_TextChanged($onPathTextChanged)
    Update-GamePathsStatus $ctx

    $btnBrowseVn.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) { Invoke-GamePathsFolderBrowse $c $c.VnTextBox (U "Vi\u1ec7t Nam") }
    })
    $btnBrowseIntl.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) { Invoke-GamePathsFolderBrowse $c $c.IntlTextBox (U "Qu\u1ed1c t\u1ebf") }
    })

    $btnSave = New-MinimalButton (U "L\u01b0u") 370 112 88 30 $true
    $btnClose = New-MinimalButton (U "\u0110\u00f3ng") 464 112 80 30 $false
    $dlg.Controls.AddRange(@($lblVn, $tbVn, $btnBrowseVn, $lblVnStatus, $lblIntl, $tbIntl, $btnBrowseIntl, $lblIntlStatus, $btnSave, $btnClose))
    $dlg.AcceptButton = $btnSave

    $savePathsAction = { Invoke-GamePathsSave $ctx }.GetNewClosure()
    $ctx.SaveAction = $savePathsAction
    $btnSave.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) { [void](Invoke-GamePathsSave $c) }
    })
    $btnClose.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) { $c.Dialog.Close() }
    })

    if ($TestNoShow) {
        $dlg.PerformLayout()
        return @{
            Dialog      = $dlg
            State       = $pathState
            SaveButton  = $btnSave
            CloseButton = $btnClose
            SaveAction  = $savePathsAction
            Controls    = @{
                VnTextBox       = $tbVn
                IntlTextBox     = $tbIntl
                VnBrowseButton  = $btnBrowseVn
                IntlBrowseButton = $btnBrowseIntl
                VnStatusLabel   = $lblVnStatus
                IntlStatusLabel = $lblIntlStatus
            }
        }
    }
    [void]$dlg.ShowDialog($form)
}

function Update-BulkPastePreview([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $dupPolicy = if ($ctx.DupUpdateCheck.Checked) { "UPDATE" } else { "SKIP" }
    $pxMode    = if ($ctx.WrapProxyCheck.Checked) { "ROUND_ROBIN" } else { "UNUSED_ONLY" }
    $usePool   = [bool]$ctx.AutoProxyCheck.Checked
    $ctx.WrapProxyCheck.Enabled = $usePool

    $rawTxt = [string]$ctx.PasteTextBox.Text
    $pvSig = "$dupPolicy|$pxMode|$usePool|$rawTxt"
    if ($ctx.State.Preview -and $ctx.State.LastPreviewSig -eq $pvSig) {
        return
    }

    $parsed  = Parse-BulkAccountLines $rawTxt
    $preview = Get-BulkImportPreview $parsed $dupPolicy $usePool $pxMode
    $ctx.State.Parsed  = $parsed
    $ctx.State.Preview = $preview
    $ctx.State.LastPreviewSig = $pvSig

    $validCnt = @($parsed.ValidItems).Count
    $dupInCnt = @($parsed.DuplicateInBatch).Count
    $existCnt = @($preview.SkippedExisting).Count + @($preview.ToUpdate).Count
    $invCnt   = @($parsed.InvalidLines).Count

    $ctx.SummaryLabel.Text = (U "H\u1ee3p l\u1ec7: ") + $validCnt + (U " | Tr\u00f9ng DS: ") + $dupInCnt + (U " | \u0110\u00e3 c\u00f3 Box: ") + $existCnt + (U " | L\u1ed7i: ") + $invCnt
    $ctx.SummaryLabel.ForeColor = if ($invCnt -gt 0 -and (@($preview.ToCreate).Count + @($preview.ToUpdate).Count) -eq 0) {
        [System.Drawing.Color]::FromArgb(248, 113, 113)
    } elseif ($invCnt -gt 0 -or $dupInCnt -gt 0) {
        [System.Drawing.Color]::FromArgb(250, 204, 21)
    } else {
        $script:UiTextSub
    }

    $detLines = New-Object System.Collections.ArrayList
    foreach ($bad in @($parsed.InvalidLines)) {
        [void]$detLines.Add((U "[L\u1ed7i] D\u00f2ng ") + "$($bad.LineNumber): $($bad.RawPreview) -> $($bad.Reason)")
    }
    foreach ($dIt in @($parsed.DuplicateInBatch)) {
        $mU = Get-MaskedUsernameDisplay ([string]$dIt.Username)
        [void]$detLines.Add((U "[Tr\u00f9ng DS] D\u00f2ng ") + "$($dIt.LineNumber): $mU" + (U " (d\u00f2ng ") + "$($dIt.FirstLineNumber))")
    }
    foreach ($sk in @($preview.SkippedExisting)) {
        $mU = Get-MaskedUsernameDisplay ([string]$sk.Username)
        [void]$detLines.Add((U "[B\u1ecf qua] D\u00f2ng ") + "$($sk.LineNumber): $mU -> $($sk.ExistingBox)")
    }
    foreach ($up in @($preview.ToUpdate)) {
        $mU = Get-MaskedUsernameDisplay ([string]$up.Username)
        [void]$detLines.Add((U "[C\u1eadp nh\u1eadt] D\u00f2ng ") + "$($up.LineNumber): $mU -> $($up.ExistingBox)")
    }
    if ($detLines.Count -eq 0) {
        if ($validCnt -gt 0) {
            $ctx.DetailTextBox.Text = (U "H\u1ee3p l\u1ec7 ") + $validCnt + (U " d\u00f2ng, s\u1eb5n s\u00e0ng t\u1ea1o Box.")
            $ctx.DetailTextBox.ForeColor = $script:UiTextPrimary
        } else {
            $ctx.DetailTextBox.Text = "user1@gmail.com MatKhau123"
            $ctx.DetailTextBox.ForeColor = $script:UiTextMuted
        }
    } else {
        $ctx.DetailTextBox.Text = ($detLines -join "`r`n")
        $ctx.DetailTextBox.ForeColor = [System.Drawing.Color]::FromArgb(253, 224, 71)
    }

    $toCreateCnt = @($preview.ToCreate).Count
    $toUpdateCnt = @($preview.ToUpdate).Count
    $ctx.StatusLabel.Text = (U "T\u1ea1o m\u1edbi: ") + $toCreateCnt + (U " | C\u1eadp nh\u1eadt: ") + $toUpdateCnt + (U " | Proxy r\u1ea3nh: ") + $preview.AvailablePoolProxies
}

function Invoke-BulkPasteSubmit([hashtable]$ctx) {
    if ($null -eq $ctx -or $ctx.State.Busy) { return $false }
    $ctx.State.LastGuardError = ""
    Update-BulkPastePreview $ctx
    $pv = $ctx.State.Preview
    if ((-not $pv) -or ((@($pv.ToCreate).Count + @($pv.ToUpdate).Count) -eq 0)) {
        $ctx.State.LastGuardError = "NO_VALID_ITEMS"
        if (-not $ctx.TestNoShow) {
            [System.Windows.Forms.MessageBox]::Show(
                (U "Ch\u01b0a c\u00f3 d\u00f2ng t\u00e0i kho\u1ea3n h\u1ee3p l\u1ec7 n\u00e0o \u0111\u1ec3 t\u1ea1o ho\u1eb7c c\u1eadp nh\u1eadt Box!"),
                (U "Ch\u01b0a c\u00f3 d\u1eef li\u1ec7u h\u1ee3p l\u1ec7"),
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Information
            ) | Out-Null
        }
        return $false
    }

    $selectedVer = if ($ctx.VerVnRadio.Checked) { "vn" } else { "intl" }
    $verGameDir = Get-RoKGameDirForVersion $selectedVer
    if (-not $verGameDir -or (-not (Test-Path -LiteralPath $verGameDir))) {
        $ctx.State.LastGuardError = "MISSING_GAME_DIR"
        if (-not $ctx.TestNoShow) {
            $askDir = [System.Windows.Forms.MessageBox]::Show(
                ((U "Ch\u01b0a c\u1ea5u h\u00ecnh th\u01b0 m\u1ee5c Game cho b\u1ea3n [") + (Get-RoKGameVersionLabel $selectedVer $false) + (U "].`nM\u1edf c\u1eeda s\u1ed5 ch\u1ecdn th\u01b0 m\u1ee5c ngay?")),
                (U "Thi\u1ebfu th\u01b0 m\u1ee5c Game"),
                [System.Windows.Forms.MessageBoxButtons]::YesNo,
                [System.Windows.Forms.MessageBoxIcon]::Warning
            )
            if ($askDir -eq [System.Windows.Forms.DialogResult]::Yes) {
                [void](Show-GamePathsConfigDialog)
                $verGameDir = Get-RoKGameDirForVersion $selectedVer
            }
        }
        if (-not $verGameDir -or (-not (Test-Path -LiteralPath $verGameDir))) {
            $ctx.StatusLabel.Text = (U "Thi\u1ebfu th\u01b0 m\u1ee5c b\u1ea3n ") + (Get-RoKGameVersionLabel $selectedVer $false)
            return $false
        }
    }

    $cfgChanged = ($script:CreateAccountConfig.GameVersion -ne $selectedVer) -or ([bool]$script:CreateAccountConfig.AutoAssignProxy -ne [bool]$ctx.AutoProxyCheck.Checked)
    if ($cfgChanged) {
        $script:CreateAccountConfig.GameVersion = $selectedVer
        $script:CreateAccountConfig.AutoAssignProxy = [bool]$ctx.AutoProxyCheck.Checked
        Save-CreateAccountConfigToDisk
    }

    $dupPolicy = if ($ctx.DupUpdateCheck.Checked) { "UPDATE" } else { "SKIP" }
    $pxMode    = if ($ctx.WrapProxyCheck.Checked) { "ROUND_ROBIN" } else { "UNUSED_ONLY" }
    $usePool   = [bool]$ctx.AutoProxyCheck.Checked
    $defLbl    = $ctx.NoteTextBox.Text.Trim()

    $ctx.State.Busy = $true
    $ctx.State.CancelSource = $null
    $ctx.SaveButton.Enabled = $false
    $ctx.CancelButton.Enabled = $true
    $ctx.CancelButton.Text = (U "H\u1ee7y")
    $ctx.StatusLabel.Text = (U "\u0110ang t\u1ea1o Box...")

    $rawTextCap = $ctx.PasteTextBox.Text
    $script:ActiveBulkPasteState = @{
        Ctx = $ctx
        Ver = $selectedVer
    }

    $onBulkProg = {
        param($doneCnt, $totCnt, $lastBoxName)
        $bpSt = $script:ActiveBulkPasteState
        if ($bpSt -and $bpSt.Ctx -and $bpSt.Ctx.Dialog -and (-not $bpSt.Ctx.Dialog.IsDisposed) -and $bpSt.Ctx.StatusLabel) {
            $bTag = if ($lastBoxName) { " ($lastBoxName)" } else { "" }
            $bpSt.Ctx.StatusLabel.Text = (U "\u0110ang t\u1ea1o Box ") + "$doneCnt/$totCnt$bTag..."
        }
    }

    $onBulkDone = {
        param($impRes)
        $bpSt = $script:ActiveBulkPasteState
        $script:ActiveBulkPasteState = $null
        if (-not $bpSt -or (-not $bpSt.Ctx)) { return }
        $ctxCap = $bpSt.Ctx
        $selVerCap = $bpSt.Ver
        $ctxCap.State.Busy = $false
        $ctxCap.State.CancelSource = $null
        if ($ctxCap.Dialog -and (-not $ctxCap.Dialog.IsDisposed)) {
            $ctxCap.SaveButton.Enabled = $true
            $ctxCap.CancelButton.Enabled = $true
            $ctxCap.CancelButton.Text = (U "\u0110\u00f3ng")
        }
        if (-not $impRes) { return }
        $createdArr = @($impRes.CreatedBoxes)
        $updatedArr = @($impRes.UpdatedBoxes)
        $targetBoxes = @($createdArr + $updatedArr | Select-Object -Unique)

        Refresh-AllBoxesGrid
        Update-LeftFuncCards

        if ($targetBoxes.Count -gt 0 -and $dgvBox) {
            $script:SelectedAccName = $targetBoxes[0]
            $script:SyncingSelectAll = $true
            try {
                if ($chkAutoSelectAll) { $chkAutoSelectAll.SetCheckedSilent($false) }
                $dgvBox.ClearSelection()
                $firstIdx = -1
                for ($ri = 0; $ri -lt $dgvBox.Rows.Count; $ri++) {
                    $rBox = [string]$dgvBox.Rows[$ri].Cells["BoxName"].Value
                    if ($targetBoxes -contains $rBox) {
                        $dgvBox.Rows[$ri].Selected = $true
                        if ($firstIdx -lt 0) { $firstIdx = $ri }
                    }
                }
                if ($firstIdx -ge 0) {
                    try { $dgvBox.FirstDisplayedScrollingRowIndex = $firstIdx } catch {}
                }
            }
            finally {
                $script:SyncingSelectAll = $false
            }
            if ($lblSelectedCount) {
                $lblSelectedCount.Text = (U "\u0110\u00e3 ch\u1ecdn: ") + "$($dgvBox.SelectedRows.Count)/$($dgvBox.Rows.Count)"
            }
        }

        $spanTxt = if ($createdArr.Count -eq 0) {
            "0"
        } elseif ($createdArr.Count -le 3) {
            $createdArr -join ", "
        } else {
            "$($createdArr[0])..$($createdArr[-1])"
        }
        $verShort = Get-RoKGameVersionLabel $selVerCap $true
        $cancelTag = if ($impRes.Cancelled) { (U " [\u0110\u00e3 h\u1ee7y]") } else { "" }
        Write-AppLog "BULK_IMPORT" ((U "\u0110\u00e3 t\u1ea1o ") + $createdArr.Count + " Box [$verShort] (" + $spanTxt + (U "), c\u1eadp nh\u1eadt ") + $updatedArr.Count + (U " | L\u1ed7i: ") + @($impRes.InvalidLines).Count + " | Proxy: $($impRes.AssignedProxies)$cancelTag")

        if ((-not $impRes.Cancelled) -and $ctxCap.AutoLaunchCheck.Checked -and $targetBoxes.Count -gt 0 -and (-not $ctxCap.TestNoShow)) {
            if ($ctxCap.Dialog -and (-not $ctxCap.Dialog.IsDisposed)) {
                $ctxCap.Dialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
                $ctxCap.Dialog.Close()
            }
            Start-TargetBoxesOnboarding $targetBoxes $true
            return
        }

        if ($ctxCap.Dialog -and (-not $ctxCap.Dialog.IsDisposed) -and $ctxCap.StatusLabel) {
            if ($impRes.Cancelled) {
                $ctxCap.StatusLabel.Text = (U "\u0110\u00e3 h\u1ee7y [$verShort]: T\u1ea1o ") + $createdArr.Count + (U ", c\u1eadp nh\u1eadt ") + $updatedArr.Count
            } else {
                $ctxCap.StatusLabel.Text = (U "Ho\u00e0n t\u1ea5t [$verShort]: T\u1ea1o ") + $createdArr.Count + (U ", c\u1eadp nh\u1eadt ") + $updatedArr.Count
            }
        }
    }

    $shouldSyncBulk = (Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)
    if ((-not $shouldSyncBulk) -and ($null -eq [System.Threading.SynchronizationContext]::Current)) {
        try {
            [System.Threading.SynchronizationContext]::SetSynchronizationContext((New-Object System.Windows.Forms.WindowsFormsSynchronizationContext))
        } catch {}
    }

    $impErrMsg = ""
    try {
        if (Test-Path function:Start-BulkAccountsImportAsync) {
            $retVal = Start-BulkAccountsImportAsync `
                -RawText $rawTextCap `
                -DuplicatePolicy $dupPolicy `
                -DefaultLabel $defLbl `
                -AutoAssignProxy $usePool `
                -ProxyAssignMode $pxMode `
                -GameVersion $selectedVer `
                -OnProgress $onBulkProg `
                -OnComplete $onBulkDone `
                -Control $ctx.Dialog
            if ($retVal -is [System.Threading.CancellationTokenSource]) {
                $ctx.State.CancelSource = $retVal
            }
        } else {
            $syncRes = Import-BulkAccountsAndCreateBoxes -RawText $rawTextCap -DuplicatePolicy $dupPolicy -DefaultLabel $defLbl -AutoAssignProxy $usePool -ProxyAssignMode $pxMode -GameVersion $selectedVer -OnProgress $onBulkProg
            & $onBulkDone $syncRes
        }
    }
    catch {
        $ctx.State.Busy = $false
        $ctx.State.CancelSource = $null
        $ctx.SaveButton.Enabled = $true
        $ctx.CancelButton.Enabled = $true
        $ctx.CancelButton.Text = (U "\u0110\u00f3ng")
        $impErrMsg = if ($_.Exception -and $_.Exception.Message) { [string]$_.Exception.Message } else { "Unknown error" }
        if ($ctx.State.Parsed -and $ctx.State.Parsed.ValidItems) {
            foreach ($vi in $ctx.State.Parsed.ValidItems) {
                $vp = [string]$vi.Password
                if ($vp -and $vp.Length -ge 2) {
                    $impErrMsg = $impErrMsg.Replace($vp, "***")
                }
            }
        }
        $impErrMsg = [regex]::Replace($impErrMsg, '(?i)(password|passwd|pwd)\s*[:=]\s*\S+', '$1=***')
        if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
            Write-AppLog "BULK_IMPORT" ((U "L\u1ed7i t\u1ea1o l\u00f4 Box: ") + $impErrMsg)
        }
        $ctx.StatusLabel.Text = (U "L\u1ed7i t\u1ea1o Box: ") + $impErrMsg
        try { Refresh-AllBoxesGrid } catch {}
        try { Update-LeftFuncCards } catch {}
        if (-not $ctx.TestNoShow) {
            [System.Windows.Forms.MessageBox]::Show(
                ((U "Qu\u00e1 tr\u00ecnh t\u1ea1o l\u00f4 Box g\u1eb7p l\u1ed7i:`n") + $impErrMsg),
                (U "L\u1ed7i t\u1ea1o l\u00f4 Box"),
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Error
            ) | Out-Null
        }
        return $false
    }
    return $true
}

function Show-BulkPasteAccountsDialog([string]$initialText = "", [switch]$TestNoShow) {
    Load-CreateAccountConfigFromDisk

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "Nh\u1eadp t\u00e0i kho\u1ea3n / m\u1eadt kh\u1ea9u (TK/MK)") 640 524

    $bulkState = @{
        Parsed         = $null
        Preview        = $null
        Busy           = $false
        LastGuardError = ""
    }
    $ctx = @{
        Dialog     = $dlg
        State      = $bulkState
        TestNoShow = [bool]$TestNoShow
    }
    $dlg.Tag = $ctx

    $lblPaste = New-Object System.Windows.Forms.Label
    $lblPaste.Text = U "Danh s\u00e1ch TK / MK:"
    $lblPaste.UseMnemonic = $false
    $lblPaste.ForeColor = $script:UiTextSub
    $lblPaste.Location = New-Object System.Drawing.Point(16, 15)
    $lblPaste.Size = New-Object System.Drawing.Size(220, 20)
    $dlg.Controls.Add($lblPaste)

    $bLoadFile  = New-MinimalButton (U "N\u1ea1p file...") 438 11 108 26 $false
    $bClearText = New-MinimalButton (U "X\u00f3a") 552 11 72 26 $false
    $dlg.Controls.AddRange(@($bLoadFile, $bClearText))

    $tbPaste = New-Object System.Windows.Forms.TextBox
    $tbPaste.Multiline = $true
    $tbPaste.WordWrap = $false
    $tbPaste.ScrollBars = "Both"
    $tbPaste.AcceptsReturn = $true
    $tbPaste.Location = New-Object System.Drawing.Point(16, 42)
    $tbPaste.Size = New-Object System.Drawing.Size(608, 152)
    $tbPaste.BackColor = $BgLog
    $tbPaste.ForeColor = $script:UiTextPrimary
    $tbPaste.BorderStyle = "FixedSingle"
    $tbPaste.Font = New-Object System.Drawing.Font("Consolas", 9)
    if ($initialText) { $tbPaste.Text = $initialText }
    $dlg.Controls.Add($tbPaste)

    $lblSummary = New-Object System.Windows.Forms.Label
    $lblSummary.Location = New-Object System.Drawing.Point(16, 198)
    $lblSummary.Size = New-Object System.Drawing.Size(608, 18)
    $lblSummary.UseMnemonic = $false
    $lblSummary.Font = New-Object System.Drawing.Font("Segoe UI", 8.25, [System.Drawing.FontStyle]::Bold)
    $lblSummary.ForeColor = $script:UiTextSub
    $dlg.Controls.Add($lblSummary)

    $tbDetail = New-Object System.Windows.Forms.TextBox
    $tbDetail.Multiline = $true
    $tbDetail.ReadOnly = $true
    $tbDetail.WordWrap = $false
    $tbDetail.ScrollBars = "Vertical"
    $tbDetail.Location = New-Object System.Drawing.Point(16, 218)
    $tbDetail.Size = New-Object System.Drawing.Size(608, 54)
    $tbDetail.BackColor = $script:UiSurface
    $tbDetail.ForeColor = $script:UiTextMuted
    $tbDetail.BorderStyle = "FixedSingle"
    $tbDetail.Font = New-Object System.Drawing.Font("Consolas", 8.25)
    $dlg.Controls.Add($tbDetail)

    $initBulkVer = if ($script:CreateAccountConfig -and $script:CreateAccountConfig.GameVersion) {
        Normalize-RoKGameVersion ([string]$script:CreateAccountConfig.GameVersion)
    } else {
        "intl"
    }

    $lblVer = New-Object System.Windows.Forms.Label
    $lblVer.Text = U "Phi\u00ean b\u1ea3n game:"
    $lblVer.UseMnemonic = $false
    $lblVer.ForeColor = $script:UiTextSub
    $lblVer.Location = New-Object System.Drawing.Point(16, 285)
    $lblVer.Size = New-Object System.Drawing.Size(106, 20)
    $dlg.Controls.Add($lblVer)

    $radVerVn = New-UiToggleCard $dlg 126 282 94 26 (U "Vi\u1ec7t Nam") "" $null ($initBulkVer -eq "vn") $null $true $false
    $radVerIntl = New-UiToggleCard $dlg 226 282 94 26 (U "Qu\u1ed1c t\u1ebf") "" $null ($initBulkVer -ne "vn") $null $true $false
    $ctx.VerVnRadio = $radVerVn
    $ctx.VerIntlRadio = $radVerIntl
    $radVerVn.Add_CheckedChanged({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c -and $c.VerVnRadio.Checked) { $c.VerIntlRadio.SetCheckedSilent($false) }
    })
    $radVerIntl.Add_CheckedChanged({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c -and $c.VerIntlRadio.Checked) { $c.VerVnRadio.SetCheckedSilent($false) }
    })

    $btnGamePaths = New-MinimalButton (U "Th\u01b0 m\u1ee5c game...") 492 282 132 26 $false
    $dlg.Controls.Add($btnGamePaths)

    $lLbl = New-Object System.Windows.Forms.Label
    $lLbl.Text = U "Ghi ch\u00fa:"
    $lLbl.UseMnemonic = $false
    $lLbl.ForeColor = $script:UiTextSub
    $lLbl.Location = New-Object System.Drawing.Point(16, 319)
    $lLbl.Size = New-Object System.Drawing.Size(72, 20)
    $dlg.Controls.Add($lLbl)

    $txtBatchLabel = New-Object System.Windows.Forms.TextBox
    $txtBatchLabel.Location = New-Object System.Drawing.Point(92, 316)
    $txtBatchLabel.Size = New-Object System.Drawing.Size(228, 24)
    $txtBatchLabel.BackColor = $BgLog
    $txtBatchLabel.ForeColor = $script:UiTextPrimary
    $txtBatchLabel.BorderStyle = "FixedSingle"
    $dlg.Controls.Add($txtBatchLabel)

    $chkDupUpdate = New-UiToggleCard $dlg 16 348 280 26 (U "C\u1eadp nh\u1eadt n\u1ebfu TK \u0111\u00e3 c\u00f3") "" $null $false $null $false $false
    $chkAutoProxy = New-UiToggleCard $dlg 16 376 220 26 (U "T\u1ef1 g\u00e1n Proxy t\u1eeb kho") "" $null ([bool]$script:CreateAccountConfig.AutoAssignProxy) $null $false $false
    $chkWrapProxy = New-UiToggleCard $dlg 244 376 180 26 (U "Xoay v\u00f2ng Proxy") "" $null $true $null $false $false
    $chkWrapProxy.Enabled = [bool]$chkAutoProxy.Checked
    $chkAutoLaunchLogin = New-UiToggleCard $dlg 16 404 280 26 (U "T\u1ef1 m\u1edf Box & \u0111\u0103ng nh\u1eadp") "" $null $true $null $false $false

    $lblStatus = New-QuietStatusBar $dlg 16 438 608

    $bCreateSave = New-MinimalButton (U "T\u1ea1o & L\u01b0u") 388 478 146 32 $true
    $bCloseBulk  = New-MinimalButton (U "\u0110\u00f3ng") 542 478 82 32 $false
    $dlg.Controls.AddRange(@($bCreateSave, $bCloseBulk))
    $dlg.AcceptButton = $bCreateSave

    $ctx.PasteTextBox = $tbPaste
    $ctx.DetailTextBox = $tbDetail
    $ctx.SummaryLabel = $lblSummary
    $ctx.StatusLabel = $lblStatus
    $ctx.NoteTextBox = $txtBatchLabel
    $ctx.DupUpdateCheck = $chkDupUpdate
    $ctx.AutoProxyCheck = $chkAutoProxy
    $ctx.WrapProxyCheck = $chkWrapProxy
    $ctx.AutoLaunchCheck = $chkAutoLaunchLogin
    $ctx.SaveButton = $bCreateSave
    $ctx.CancelButton = $bCloseBulk

    $onBulkPreviewTrigger = {
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) { Update-BulkPastePreview $c }
    }

    $tbPaste.Add_TextChanged($onBulkPreviewTrigger)
    $chkDupUpdate.Add_CheckedChanged($onBulkPreviewTrigger)
    $chkAutoProxy.Add_CheckedChanged($onBulkPreviewTrigger)
    $chkWrapProxy.Add_CheckedChanged($onBulkPreviewTrigger)
    $btnGamePaths.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        [void](Show-GamePathsConfigDialog)
        if ($c) { Update-BulkPastePreview $c }
    })

    $bLoadFile.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if (-not $c) { return }
        $ofd = New-Object System.Windows.Forms.OpenFileDialog
        $ofd.Title = U "Ch\u1ecdn file danh s\u00e1ch TK / MK (.txt / .csv)"
        $ofd.Filter = "Text / CSV (*.txt;*.csv)|*.txt;*.csv|All Files (*.*)|*.*"
        if ($ofd.ShowDialog($c.Dialog) -eq [System.Windows.Forms.DialogResult]::OK) {
            try {
                $c.PasteTextBox.Text = [System.IO.File]::ReadAllText($ofd.FileName, [System.Text.Encoding]::UTF8)
            } catch {
                [System.Windows.Forms.MessageBox]::Show((U "Kh\u00f4ng \u0111\u1ecdc \u0111\u01b0\u1ee3c file: ") + $_.Exception.Message, (U "L\u1ed7i \u0111\u1ecdc file")) | Out-Null
            }
        }
    })
    $bClearText.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) { $c.PasteTextBox.Clear() }
    })

    $bCloseBulk.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) {
            if ($c.State.Busy) {
                if ($c.State.CancelSource -is [System.Threading.CancellationTokenSource]) {
                    try { $c.State.CancelSource.Cancel() } catch {}
                }
                if ($c.StatusLabel) { $c.StatusLabel.Text = (U "\u0110ang h\u1ee7y...") }
                return
            }
            $c.Dialog.Close()
        }
    })
    $dlg.Add_FormClosing({
        $c = if ($this) { $this.Tag } else { $null }
        if ($c -and $c.State.Busy) {
            if ($c.State.CancelSource -is [System.Threading.CancellationTokenSource]) {
                try { $c.State.CancelSource.Cancel() } catch {}
            }
            $_.Cancel = $true
        }
    })

    $submitBulkAction = { Invoke-BulkPasteSubmit $ctx }.GetNewClosure()
    $ctx.SubmitAction = $submitBulkAction
    $bCreateSave.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) { [void](Invoke-BulkPasteSubmit $c) }
    })

    Update-BulkPastePreview $ctx
    if ($TestNoShow) {
        $dlg.PerformLayout()
        return @{
            Dialog       = $dlg
            State        = $bulkState
            SaveButton   = $bCreateSave
            CancelButton = $bCloseBulk
            SubmitAction = $submitBulkAction
            Controls     = @{
                PasteTextBox    = $tbPaste
                DetailTextBox   = $tbDetail
                SummaryLabel    = $lblSummary
                StatusLabel     = $lblStatus
                NoteTextBox     = $txtBatchLabel
                DupUpdateCheck  = $chkDupUpdate
                AutoProxyCheck  = $chkAutoProxy
                WrapProxyCheck  = $chkWrapProxy
                AutoLaunchCheck = $chkAutoLaunchLogin
                VerVnRadio      = $radVerVn
                VerIntlRadio    = $radVerIntl
                GamePathsButton = $btnGamePaths
                LoadFileButton  = $bLoadFile
                ClearButton     = $bClearText
            }
        }
    }
    $dlg.Add_Shown({
        $c = if ($this) { $this.Tag } else { $null }
        if ($c -and $c.PasteTextBox) { $c.PasteTextBox.Focus() }
    })
    [void]$dlg.ShowDialog($form)
}

function Invoke-BatchCreateContinue([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $selVer = if ($ctx.VerVnRadio.Checked) { "vn" } else { "intl" }
    $ctx.State.GameVersion = $selVer
    $script:CreateAccountConfig.GameVersion = $selVer
    Save-CreateAccountConfigToDisk
    $ctx.State.Val = if ($ctx.GuestModeRadio.Checked) { "GUEST" } else { "BULK" }
    $ctx.Dialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ctx.Dialog.Close()
}

function Show-BatchCreateBoxDialog {
    param([switch]$TestNoShow)

    Load-CreateAccountConfigFromDisk

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "T\u1ea1o Box m\u1edbi") 400 180

    $initVer = if ($script:CreateAccountConfig -and $script:CreateAccountConfig.GameVersion) {
        Normalize-RoKGameVersion ([string]$script:CreateAccountConfig.GameVersion)
    } else {
        "intl"
    }
    $chosenMode = @{ Val = ""; GameVersion = $initVer }
    $ctx = @{
        Dialog     = $dlg
        State      = $chosenMode
        TestNoShow = [bool]$TestNoShow
    }
    $dlg.Tag = $ctx

    $radModeBulk = New-UiToggleCard $dlg 16 16 368 26 (U "Nh\u1eadp t\u00e0i kho\u1ea3n / m\u1eadt kh\u1ea9u (TK/MK)") "" $null $true $null $true $false
    $radModeGuest = New-UiToggleCard $dlg 16 46 368 26 (U "T\u1ea1o l\u00f4 t\u00e0i kho\u1ea3n Kh\u00e1ch") "" $null $false $null $true $false
    $ctx.BulkModeRadio = $radModeBulk
    $ctx.GuestModeRadio = $radModeGuest
    $radModeBulk.Add_CheckedChanged({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c -and $c.BulkModeRadio.Checked) { $c.GuestModeRadio.SetCheckedSilent($false) }
    })
    $radModeGuest.Add_CheckedChanged({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c -and $c.GuestModeRadio.Checked) { $c.BulkModeRadio.SetCheckedSilent($false) }
    })

    $lblVer = New-Object System.Windows.Forms.Label
    $lblVer.Text = U "Phi\u00ean b\u1ea3n game:"
    $lblVer.UseMnemonic = $false
    $lblVer.ForeColor = $script:UiTextSub
    $lblVer.Location = New-Object System.Drawing.Point(16, 90)
    $lblVer.Size = New-Object System.Drawing.Size(104, 20)
    $dlg.Controls.Add($lblVer)

    $radVerVn = New-UiToggleCard $dlg 124 87 94 26 (U "Vi\u1ec7t Nam") "" $null ($initVer -eq "vn") $null $true $false
    $radVerIntl = New-UiToggleCard $dlg 222 87 94 26 (U "Qu\u1ed1c t\u1ebf") "" $null ($initVer -ne "vn") $null $true $false
    $ctx.VerVnRadio = $radVerVn
    $ctx.VerIntlRadio = $radVerIntl
    $radVerVn.Add_CheckedChanged({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c -and $c.VerVnRadio.Checked) { $c.VerIntlRadio.SetCheckedSilent($false) }
    })
    $radVerIntl.Add_CheckedChanged({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c -and $c.VerIntlRadio.Checked) { $c.VerVnRadio.SetCheckedSilent($false) }
    })

    $btnGamePaths = New-MinimalButton (U "Th\u01b0 m\u1ee5c game...") 16 134 132 30 $false
    $btnContinue = New-MinimalButton (U "Ti\u1ebfp t\u1ee5c") 206 134 96 30 $true
    $btnCloseChoose = New-MinimalButton (U "\u0110\u00f3ng") 308 134 76 30 $false
    $dlg.Controls.AddRange(@($btnGamePaths, $btnContinue, $btnCloseChoose))
    $dlg.AcceptButton = $btnContinue

    $btnGamePaths.Add_Click({ [void](Show-GamePathsConfigDialog) })
    $continueAction = { Invoke-BatchCreateContinue $ctx }.GetNewClosure()
    $ctx.ContinueAction = $continueAction
    $btnContinue.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) { Invoke-BatchCreateContinue $c }
    })
    $btnCloseChoose.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) { $c.Dialog.Close() }
    })

    if ($TestNoShow) {
        $dlg.PerformLayout()
        return @{
            Dialog         = $dlg
            State          = $chosenMode
            ContinueButton = $btnContinue
            CancelButton   = $btnCloseChoose
            ContinueAction = $continueAction
            Controls       = @{
                BulkModeRadio   = $radModeBulk
                GuestModeRadio  = $radModeGuest
                VerVnRadio      = $radVerVn
                VerIntlRadio    = $radVerIntl
                GamePathsButton = $btnGamePaths
            }
        }
    }

    [void]$dlg.ShowDialog($form)
    if ($chosenMode.Val -eq "BULK") {
        Show-BulkPasteAccountsDialog
    }
    elseif ($chosenMode.Val -eq "GUEST") {
        Show-CreateAccountPhoneDialog ""
    }
}

function Update-GuestBatchPreview([hashtable]$ctx) {
    if ($null -eq $ctx) { return }
    $ctx.CountStepper.CommitTypedText($false)
    $nWant = [Math]::Max(1, [Math]::Min(200, [int]$ctx.CountStepper.Value))
    $kdVal = ($ctx.KingdomTextBox.Text -replace '[^0-9]', '').Trim()
    $zoneVal = [Math]::Max(0, [Math]::Min(6, [int]$ctx.ZoneSelect.SelectedIndex))
    $ctx.ZoneSelect.Enabled = ($kdVal -ne "")
    $selVer = if ($ctx.VerVnRadio.Checked) { "vn" } else { "intl" }

    $script:CreateAccountConfig.Enabled            = [bool]$ctx.EnableBatchCheck.Checked
    $script:CreateAccountConfig.BatchCount         = $nWant
    $script:CreateAccountConfig.LoginEntryMode     = "GUEST"
    $script:CreateAccountConfig.GameVersion        = $selVer
    $selCivIdx = [Math]::Max(0, [Math]::Min($ctx.CivChoices.Count - 1, [int]$ctx.CivSelect.SelectedIndex))
    $script:CreateAccountConfig.StarterCivId       = [int]$ctx.CivChoices[$selCivIdx].Id
    $script:CreateAccountConfig.TargetKingdom      = $kdVal
    $script:CreateAccountConfig.TargetZone         = $zoneVal
    $script:CreateAccountConfig.AutoAssignProxy    = [bool]$ctx.AssignProxyCheck.Checked
    $script:CreateAccountConfig.AutoSelectNewBatch = [bool]$ctx.SelectNewCheck.Checked

    $verShort = Get-RoKGameVersionLabel $selVer $true
    $civShort = Get-RoKCivilizationName ([int]$script:CreateAccountConfig.StarterCivId)
    $srvPreview = if ($kdVal) {
        "#$kdVal" + $(if ($zoneVal -ge 1) { " (Khu $zoneVal)" } else { "" })
    } else {
        (U "SV m\u1edbi nh\u1ea5t")
    }
    $ctx.StatusLabel.Text = "$nWant Box [$verShort] | $srvPreview | $civShort"
}

function Invoke-GuestBatchExecute([hashtable]$ctx, [bool]$launchNow) {
    if ($null -eq $ctx) { return $false }
    if ($script:BatchCreateRunning -or ($ctx.State -and $ctx.State.Busy)) { return $false }
    $ctx.State.LastGuardError = ""
    Update-GuestBatchPreview $ctx
    $selectedVer = [string]$script:CreateAccountConfig.GameVersion
    $verGameDir = Get-RoKGameDirForVersion $selectedVer
    if (-not $verGameDir -or (-not (Test-Path -LiteralPath $verGameDir))) {
        $ctx.State.LastGuardError = "MISSING_GAME_DIR"
        if (-not $ctx.TestNoShow) {
            $askDir = [System.Windows.Forms.MessageBox]::Show(
                ((U "Ch\u01b0a c\u1ea5u h\u00ecnh th\u01b0 m\u1ee5c Game cho b\u1ea3n [") + (Get-RoKGameVersionLabel $selectedVer $false) + (U "].`nM\u1edf c\u1eeda s\u1ed5 ch\u1ecdn th\u01b0 m\u1ee5c ngay?")),
                (U "Thi\u1ebfu th\u01b0 m\u1ee5c Game"),
                [System.Windows.Forms.MessageBoxButtons]::YesNo,
                [System.Windows.Forms.MessageBoxIcon]::Warning
            )
            if ($askDir -eq [System.Windows.Forms.DialogResult]::Yes) {
                [void](Show-GamePathsConfigDialog)
                $verGameDir = Get-RoKGameDirForVersion $selectedVer
            }
        }
        if (-not $verGameDir -or (-not (Test-Path -LiteralPath $verGameDir))) {
            $ctx.StatusLabel.Text = (U "Thi\u1ebfu th\u01b0 m\u1ee5c b\u1ea3n ") + (Get-RoKGameVersionLabel $selectedVer $false)
            return $false
        }
    }

    $nNew = [Math]::Max(1, [Math]::Min(200, [int]$ctx.CountStepper.Value))
    $civId = [int]$script:CreateAccountConfig.StarterCivId
    $kdTarget = [string]$script:CreateAccountConfig.TargetKingdom
    $znTarget = [int]$script:CreateAccountConfig.TargetZone
    $noteLabel = if ($ctx.NoteTextBox.Text.Trim()) { $ctx.NoteTextBox.Text.Trim() } else { (U "TK Kh\u00e1ch") }

    $script:BatchCreateCancel = $false
    $script:BatchCreateRunning = $true
    $ctx.State.Busy = $true
    $ctx.State.CancelSource = $null
    $ctx.CreateOnlyButton.Enabled = $false
    $ctx.CreatePlayButton.Enabled = $false
    $ctx.CancelButton.Text = (U "H\u1ee7y")
    $ctx.StatusLabel.Text = (U "\u0110ang t\u1ea1o Box 1/") + $nNew + "..."

    $script:ActiveGuestBatchState = @{
        Ctx       = $ctx
        LaunchNow = $launchNow
        Ver       = $selectedVer
        CivId     = $civId
        Kd        = $kdTarget
        Zn        = $znTarget
    }

    $onGuestProg = {
        param($doneN, $totN, $lastBox)
        $gbSt = $script:ActiveGuestBatchState
        if ($gbSt -and $gbSt.Ctx -and $gbSt.Ctx.Dialog -and (-not $gbSt.Ctx.Dialog.IsDisposed) -and $gbSt.Ctx.StatusLabel) {
            $gbSt.Ctx.StatusLabel.Text = (U "\u0110ang t\u1ea1o Box ") + "$doneN/$totN..."
        }
    }

    $onGuestDone = {
        param($batchRes)
        $gbSt = $script:ActiveGuestBatchState
        $script:ActiveGuestBatchState = $null
        $script:BatchCreateRunning = $false
        if (-not $gbSt -or (-not $gbSt.Ctx)) { return }
        $ctxCap = $gbSt.Ctx
        $launchNowCap = [bool]$gbSt.LaunchNow
        $selectedVerCap = $gbSt.Ver
        $civIdCap = [int]$gbSt.CivId
        $kdTargetCap = $gbSt.Kd
        $znTargetCap = [int]$gbSt.Zn
        $ctxCap.State.Busy = $false
        $ctxCap.State.CancelSource = $null
        if ($ctxCap.Dialog -and (-not $ctxCap.Dialog.IsDisposed)) {
            $ctxCap.CreateOnlyButton.Enabled = $true
            $ctxCap.CreatePlayButton.Enabled = $true
            $ctxCap.CancelButton.Text = (U "\u0110\u00f3ng")
        }

        $createdList = if ($batchRes -and $batchRes.CreatedBoxes) { @($batchRes.CreatedBoxes) } else { @() }
        $wasCancelled = [bool]($script:BatchCreateCancel -or ($batchRes -and $batchRes.Cancelled))
        $script:BatchCreateCancel = $false
        $effLaunch = $launchNowCap
        if ($wasCancelled) {
            Write-AppLog "TAO_BOX" ((U "\u0110\u00e3 H\u1ee6Y t\u1ea1o l\u00f4 Box - gi\u1eef l\u1ea1i ") + $createdList.Count + (U " Box \u0111\u00e3 t\u1ea1o."))
            $effLaunch = $false
        }

        if ($null -ne $chkCreateAccPhone -and $chkCreateAccPhone.Checked -ne $ctxCap.EnableBatchCheck.Checked) {
            $script:SyncingChecks = $true
            try { $chkCreateAccPhone.Checked = $ctxCap.EnableBatchCheck.Checked } finally { $script:SyncingChecks = $false }
        }
        Save-CreateAccountConfigToDisk
        Update-LeftFuncCards

        if ($createdList.Count -gt 0) {
            $script:SelectedAccName = $createdList[0]
            Refresh-AllBoxesGrid
            if ($ctxCap.SelectNewCheck.Checked -and $dgvBox) {
                $script:SyncingSelectAll = $true
                try {
                    if ($chkAutoSelectAll) { $chkAutoSelectAll.SetCheckedSilent($false) }
                    $dgvBox.ClearSelection()
                    $firstRowIdx = -1
                    for ($ri = 0; $ri -lt $dgvBox.Rows.Count; $ri++) {
                        $rBox = [string]$dgvBox.Rows[$ri].Cells["BoxName"].Value
                        if ($createdList -contains $rBox) {
                            $dgvBox.Rows[$ri].Selected = $true
                            if ($firstRowIdx -lt 0) { $firstRowIdx = $ri }
                        }
                    }
                    if ($firstRowIdx -ge 0) {
                        try { $dgvBox.FirstDisplayedScrollingRowIndex = $firstRowIdx } catch {}
                    }
                }
                finally {
                    $script:SyncingSelectAll = $false
                }
                if ($lblSelectedCount) {
                    $lblSelectedCount.Text = (U "\u0110\u00e3 ch\u1ecdn: ") + "$($dgvBox.SelectedRows.Count)/$($dgvBox.Rows.Count)"
                }
            }

            $verShortLog = Get-RoKGameVersionLabel $selectedVerCap $true
            $spanTxt = if ($createdList.Count -le 3) { $createdList -join ", " } else { "$($createdList[0])..$($createdList[-1])" }
            $srvDescLog = if ($kdTargetCap) { "#$kdTargetCap" + $(if ($znTargetCap -ge 1) { " (Khu $znTargetCap)" } else { "" }) } else { (U "SV m\u1edbi nh\u1ea5t") }
            Write-AppLog "TAO_BOX" ((U "\u0110\u00e3 t\u1ea1o l\u00f4 ") + $createdList.Count + " Box [$verShortLog] (" + $spanTxt + ") -> $srvDescLog | " + (Get-RoKCivilizationName $civIdCap))

            if ($effLaunch -and (-not $ctxCap.TestNoShow)) {
                if ($ctxCap.Dialog -and (-not $ctxCap.Dialog.IsDisposed)) {
                    $ctxCap.Dialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
                    $ctxCap.Dialog.Close()
                }
                Start-TargetBoxesOnboarding $createdList
                return
            }
            elseif ($ctxCap.Dialog -and (-not $ctxCap.Dialog.IsDisposed)) {
                Update-GuestBatchPreview $ctxCap
                $ctxCap.StatusLabel.Text = (U "\u0110\u00e3 t\u1ea1o ") + $createdList.Count + " Box [$verShortLog] ($spanTxt)"
            }
        }
    }

    $shouldSyncGuest = (Get-Command Test-ZigpShouldRunSync -ErrorAction SilentlyContinue) -and (Test-ZigpShouldRunSync)
    if ((-not $shouldSyncGuest) -and ($null -eq [System.Threading.SynchronizationContext]::Current)) {
        try {
            [System.Threading.SynchronizationContext]::SetSynchronizationContext((New-Object System.Windows.Forms.WindowsFormsSynchronizationContext))
        } catch {}
    }

    try {
        if (Get-Command Start-GuestBatchAccountsAsync -ErrorAction SilentlyContinue) {
            $retG = Start-GuestBatchAccountsAsync `
                -Count $nNew `
                -BaseLabel $noteLabel `
                -StarterCivId $civId `
                -TargetKingdom $kdTarget `
                -TargetZone $znTarget `
                -AutoAssignProxy ([bool]$script:CreateAccountConfig.AutoAssignProxy) `
                -ProxyAssignMode "ROUND_ROBIN" `
                -GameVersion $selectedVer `
                -OnProgress $onGuestProg `
                -OnComplete $onGuestDone `
                -Control $ctx.Dialog
            if ($retG -is [System.Threading.CancellationTokenSource]) {
                $ctx.State.CancelSource = $retG
            }
        } else {
            $syncG = New-GuestBatchAccounts -Count $nNew -BaseLabel $noteLabel -StarterCivId $civId -TargetKingdom $kdTarget -TargetZone $znTarget -AutoAssignProxy ([bool]$script:CreateAccountConfig.AutoAssignProxy) -ProxyAssignMode "ROUND_ROBIN" -GameVersion $selectedVer -OnProgress $onGuestProg
            & $onGuestDone $syncG
        }
    } catch {
        $script:BatchCreateRunning = $false
        $ctx.State.Busy = $false
        $ctx.State.CancelSource = $null
        $ctx.CreateOnlyButton.Enabled = $true
        $ctx.CreatePlayButton.Enabled = $true
        $ctx.CancelButton.Text = (U "\u0110\u00f3ng")
        return $false
    }
    return $true
}

function Show-CreateAccountPhoneDialog([string]$initialBoxName = "", [switch]$TestNoShow) {
    Load-CreateAccountConfigFromDisk

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "T\u1ea1o l\u00f4 t\u00e0i kho\u1ea3n Kh\u00e1ch") 480 336

    $guestState = @{ LastGuardError = "" }
    $ctx = @{
        Dialog     = $dlg
        State      = $guestState
        TestNoShow = [bool]$TestNoShow
    }
    $dlg.Tag = $ctx

    $initMasterOn = if ($null -ne $chkCreateAccPhone) { [bool]$chkCreateAccPhone.Checked } else { [bool]$script:CreateAccountConfig.Enabled }
    $chkEnableBatch = New-UiToggleCard $dlg 16 14 260 26 (U "B\u1eadt t\u1ea1o l\u00f4 Box m\u1edbi") "" $null $initMasterOn $null $false $false
    $ctx.EnableBatchCheck = $chkEnableBatch
    $chkEnableBatch.Add_CheckedChanged({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if (-not $c) { return }
        $onVal = [bool]$c.EnableBatchCheck.Checked
        $script:CreateAccountConfig.Enabled = $onVal
        if ($null -ne $chkCreateAccPhone -and $chkCreateAccPhone.Checked -ne $onVal) {
            $script:SyncingChecks = $true
            try { $chkCreateAccPhone.Checked = $onVal } finally { $script:SyncingChecks = $false }
        }
        if (Get-Command Update-LeftFuncCards -ErrorAction SilentlyContinue) {
            Update-LeftFuncCards
        }
    })

    $initGuestVer = if ($script:CreateAccountConfig -and $script:CreateAccountConfig.GameVersion) {
        Normalize-RoKGameVersion ([string]$script:CreateAccountConfig.GameVersion)
    } else {
        "intl"
    }

    $lblVer = New-Object System.Windows.Forms.Label
    $lblVer.Text = U "Phi\u00ean b\u1ea3n game:"
    $lblVer.UseMnemonic = $false
    $lblVer.ForeColor = $script:UiTextSub
    $lblVer.Location = New-Object System.Drawing.Point(16, 49)
    $lblVer.Size = New-Object System.Drawing.Size(102, 20)
    $dlg.Controls.Add($lblVer)

    $radVerVn = New-UiToggleCard $dlg 122 46 94 26 (U "Vi\u1ec7t Nam") "" $null ($initGuestVer -eq "vn") $null $true $false
    $radVerIntl = New-UiToggleCard $dlg 222 46 94 26 (U "Qu\u1ed1c t\u1ebf") "" $null ($initGuestVer -ne "vn") $null $true $false
    $ctx.VerVnRadio = $radVerVn
    $ctx.VerIntlRadio = $radVerIntl
    $radVerVn.Add_CheckedChanged({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c -and $c.VerVnRadio.Checked) { $c.VerIntlRadio.SetCheckedSilent($false) }
    })
    $radVerIntl.Add_CheckedChanged({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c -and $c.VerIntlRadio.Checked) { $c.VerVnRadio.SetCheckedSilent($false) }
    })

    $btnGamePaths = New-MinimalButton (U "Th\u01b0 m\u1ee5c game...") 332 46 132 26 $false
    $dlg.Controls.Add($btnGamePaths)

    $lCnt = New-Object System.Windows.Forms.Label
    $lCnt.Text = U "S\u1ed1 l\u01b0\u1ee3ng:"
    $lCnt.UseMnemonic = $false
    $lCnt.ForeColor = $script:UiTextSub
    $lCnt.Location = New-Object System.Drawing.Point(16, 85)
    $lCnt.Size = New-Object System.Drawing.Size(74, 20)
    $dlg.Controls.Add($lCnt)

    $initBatchCnt = [Math]::Max(1, [Math]::Min(200, [int]$script:CreateAccountConfig.BatchCount))
    $stepBulkNew = New-UiStepper $dlg 96 82 92 26 1 200 1 $initBatchCnt ""

    $lBatchNote = New-Object System.Windows.Forms.Label
    $lBatchNote.Text = U "Ghi ch\u00fa:"
    $lBatchNote.UseMnemonic = $false
    $lBatchNote.ForeColor = $script:UiTextSub
    $lBatchNote.Location = New-Object System.Drawing.Point(204, 85)
    $lBatchNote.Size = New-Object System.Drawing.Size(64, 20)
    $dlg.Controls.Add($lBatchNote)

    $txtBatchNote = New-Object System.Windows.Forms.TextBox
    $txtBatchNote.Text = (U "TK Kh\u00e1ch")
    $txtBatchNote.BackColor = $BgLog
    $txtBatchNote.ForeColor = $script:UiTextPrimary
    $txtBatchNote.BorderStyle = "FixedSingle"
    $txtBatchNote.Location = New-Object System.Drawing.Point(272, 82)
    $txtBatchNote.Size = New-Object System.Drawing.Size(192, 24)
    $dlg.Controls.Add($txtBatchNote)

    $lCiv = New-Object System.Windows.Forms.Label
    $lCiv.Text = U "V\u0103n minh:"
    $lCiv.UseMnemonic = $false
    $lCiv.ForeColor = $script:UiTextSub
    $lCiv.Location = New-Object System.Drawing.Point(16, 119)
    $lCiv.Size = New-Object System.Drawing.Size(74, 20)
    $dlg.Controls.Add($lCiv)

    $civChoices = @(
        @{ Id = 6;  Label = (U "Trung Qu\u1ed1c") },
        @{ Id = 1;  Label = (U "La M\u00e3") },
        @{ Id = 2;  Label = (U "\u0110\u1ee9c") },
        @{ Id = 3;  Label = "Anh" },
        @{ Id = 4;  Label = (U "Ph\u00e1p") },
        @{ Id = 5;  Label = (U "T\u00e2y Ban Nha") },
        @{ Id = 7;  Label = (U "Nh\u1eadt B\u1ea3n") },
        @{ Id = 8;  Label = (U "H\u00e0n Qu\u1ed1c") },
        @{ Id = 9;  Label = (U "\u1ea2 R\u1eadp") },
        @{ Id = 10; Label = "Ottoman" },
        @{ Id = 11; Label = "Byzantium" },
        @{ Id = 12; Label = "Viking" },
        @{ Id = 13; Label = (U "Ai C\u1eadp") },
        @{ Id = 14; Label = (U "Hy L\u1ea1p") },
        @{ Id = 15; Label = "Maya" }
    )
    $civLabels = @($civChoices | ForEach-Object { $_.Label })
    $initCivIdx = 0
    for ($ci = 0; $ci -lt $civChoices.Count; $ci++) {
        if ([int]$civChoices[$ci].Id -eq [int]$script:CreateAccountConfig.StarterCivId) {
            $initCivIdx = $ci
            break
        }
    }
    $cmbStarterCiv = New-UiSelectBox $dlg 96 116 368 26 $civLabels $initCivIdx

    $lTargetSrv = New-Object System.Windows.Forms.Label
    $lTargetSrv.Text = "Server:"
    $lTargetSrv.UseMnemonic = $false
    $lTargetSrv.ForeColor = $script:UiTextSub
    $lTargetSrv.Location = New-Object System.Drawing.Point(16, 153)
    $lTargetSrv.Size = New-Object System.Drawing.Size(74, 20)
    $dlg.Controls.Add($lTargetSrv)

    $txtTargetKd = New-Object System.Windows.Forms.TextBox
    $txtTargetKd.Text = $(if ($script:CreateAccountConfig.TargetKingdom) { [string]$script:CreateAccountConfig.TargetKingdom } else { "" })
    $txtTargetKd.MaxLength = 8
    $txtTargetKd.BackColor = $BgLog
    $txtTargetKd.ForeColor = $script:UiTextPrimary
    $txtTargetKd.BorderStyle = "FixedSingle"
    $txtTargetKd.Font = New-Object System.Drawing.Font("Consolas", 9.5, [System.Drawing.FontStyle]::Bold)
    $txtTargetKd.TextAlign = [System.Windows.Forms.HorizontalAlignment]::Center
    $txtTargetKd.Location = New-Object System.Drawing.Point(96, 150)
    $txtTargetKd.Size = New-Object System.Drawing.Size(92, 24)
    $dlg.Controls.Add($txtTargetKd)

    $lZone = New-Object System.Windows.Forms.Label
    $lZone.Text = "Khu:"
    $lZone.UseMnemonic = $false
    $lZone.ForeColor = $script:UiTextSub
    $lZone.Location = New-Object System.Drawing.Point(204, 153)
    $lZone.Size = New-Object System.Drawing.Size(40, 20)
    $dlg.Controls.Add($lZone)

    $zoneLabels = @(
        (U "Khu ng\u1ea5u nhi\u00ean"),
        "Khu 1 (I)",
        "Khu 2 (II)",
        "Khu 3 (III)",
        "Khu 4 (IV)",
        "Khu 5 (V)",
        "Khu 6 (VI)"
    )
    $initZoneIdx = [Math]::Max(0, [Math]::Min(6, [int]$script:CreateAccountConfig.TargetZone))
    $cmbTargetZone = New-UiSelectBox $dlg 248 150 216 26 $zoneLabels $initZoneIdx

    $cAssignProxy   = New-UiToggleCard $dlg 16 184 448 26 (U "C\u1ea5p IDFA & g\u00e1n Proxy") "" $null ([bool]$script:CreateAccountConfig.AutoAssignProxy) $null $false $false
    $cSelectOnlyNew = New-UiToggleCard $dlg 16 212 448 26 (U "T\u1ef1 v\u00e0o game & ch\u1ecdn l\u00f4 m\u1edbi") "" $null ([bool]$script:CreateAccountConfig.AutoSelectNewBatch) $null $false $false

    $lblStatus = New-QuietStatusBar $dlg 16 246 448

    $btnCreateOnly = New-MinimalButton (U "T\u1ea1o Box") 138 290 104 32 $false
    $btnCreatePlay = New-MinimalButton (U "T\u1ea1o & Ch\u01a1i") 248 290 126 32 $true
    $btnCancel     = New-MinimalButton (U "\u0110\u00f3ng") 380 290 84 32 $false
    $dlg.Controls.AddRange(@($btnCreateOnly, $btnCreatePlay, $btnCancel))
    $dlg.AcceptButton = $btnCreatePlay

    $ctx.CountStepper = $stepBulkNew
    $ctx.NoteTextBox = $txtBatchNote
    $ctx.CivChoices = $civChoices
    $ctx.CivSelect = $cmbStarterCiv
    $ctx.KingdomTextBox = $txtTargetKd
    $ctx.ZoneSelect = $cmbTargetZone
    $ctx.AssignProxyCheck = $cAssignProxy
    $ctx.SelectNewCheck = $cSelectOnlyNew
    $ctx.StatusLabel = $lblStatus
    $ctx.CreateOnlyButton = $btnCreateOnly
    $ctx.CreatePlayButton = $btnCreatePlay
    $ctx.CancelButton = $btnCancel

    $onGuestPreviewTrigger = {
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) { Update-GuestBatchPreview $c }
    }

    $btnGamePaths.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        [void](Show-GamePathsConfigDialog)
        if ($c) { Update-GuestBatchPreview $c }
    })
    $radVerVn.Add_CheckedChanged($onGuestPreviewTrigger)
    $radVerIntl.Add_CheckedChanged($onGuestPreviewTrigger)
    $stepBulkNew.Add_ValueChanged($onGuestPreviewTrigger)
    $cmbStarterCiv.Add_SelectedIndexChanged($onGuestPreviewTrigger)
    $txtTargetKd.Add_TextChanged($onGuestPreviewTrigger)
    $cmbTargetZone.Add_SelectedIndexChanged($onGuestPreviewTrigger)
    $cAssignProxy.Add_CheckedChanged($onGuestPreviewTrigger)
    $cSelectOnlyNew.Add_CheckedChanged($onGuestPreviewTrigger)
    $txtBatchNote.Add_TextChanged($onGuestPreviewTrigger)

    $executeBatchCreate = { param([bool]$launchNow) Invoke-GuestBatchExecute $ctx $launchNow }.GetNewClosure()
    $ctx.ExecuteAction = $executeBatchCreate

    Update-GuestBatchPreview $ctx

    $btnCreateOnly.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) { [void](Invoke-GuestBatchExecute $c $false) }
    })
    $btnCreatePlay.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if ($c) { [void](Invoke-GuestBatchExecute $c $true) }
    })
    $btnCancel.Add_Click({
        $c = if ($this -and $this.FindForm()) { $this.FindForm().Tag } else { $null }
        if (-not $c) { return }
        if ($script:BatchCreateRunning) {
            $script:BatchCreateCancel = $true
            if ($c.State.CancelSource -is [System.Threading.CancellationTokenSource]) {
                try { $c.State.CancelSource.Cancel() } catch {}
            }
            $c.StatusLabel.Text = (U "\u0110ang h\u1ee7y...")
            return
        }
        Update-GuestBatchPreview $c
        Save-CreateAccountConfigToDisk
        Update-LeftFuncCards
        $c.Dialog.Close()
    })
    $dlg.Add_FormClosing({
        if ($script:BatchCreateRunning) {
            $script:BatchCreateCancel = $true
            $c = if ($this) { $this.Tag } else { $null }
            if ($c -and ($c.State.CancelSource -is [System.Threading.CancellationTokenSource])) {
                try { $c.State.CancelSource.Cancel() } catch {}
            }
            $_.Cancel = $true
        }
    })

    if ($TestNoShow) {
        $dlg.PerformLayout()
        return @{
            Dialog           = $dlg
            State            = $guestState
            CreateOnlyButton = $btnCreateOnly
            CreatePlayButton = $btnCreatePlay
            CancelButton     = $btnCancel
            ExecuteAction    = $executeBatchCreate
            Controls         = @{
                EnableBatchCheck = $chkEnableBatch
                VerVnRadio       = $radVerVn
                VerIntlRadio     = $radVerIntl
                GamePathsButton  = $btnGamePaths
                CountStepper     = $stepBulkNew
                NoteTextBox      = $txtBatchNote
                CivSelect        = $cmbStarterCiv
                KingdomTextBox   = $txtTargetKd
                ZoneSelect       = $cmbTargetZone
                AssignProxyCheck = $cAssignProxy
                SelectNewCheck   = $cSelectOnlyNew
                StatusLabel      = $lblStatus
            }
        }
    }
    [void]$dlg.ShowDialog($form)
}

function Show-AutoUpdateDialog {
    Load-UpdateConfigFromDisk
    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "C\u1eadp Nh\u1eadt & Build") 500 326

    $inpBg = [System.Drawing.Color]::FromArgb(20, 24, 34)
    $inpFg = [System.Drawing.Color]::FromArgb(230, 236, 250)

    # --- 1. Cap nhat (Delta Update) ---
    [void](New-UiSectionHeader $dlg (U "1. C\u1eadp nh\u1eadt (Gi\u1eef nguy\u00ean Accounts & Config)") 16 12 468)

    $lblSrc = New-Object System.Windows.Forms.Label
    $lblSrc.Text = U "Repo C\u1eadp nh\u1eadt:"
    $lblSrc.ForeColor = $script:UiTextSub
    $lblSrc.Location = New-Object System.Drawing.Point(16, 40)
    $lblSrc.Size = New-Object System.Drawing.Size(108, 20)
    $dlg.Controls.Add($lblSrc)

    $tbSrc = New-Object System.Windows.Forms.TextBox
    $tbSrc.Text = if ($script:UpdateConfig.SourceUrl) { [string]$script:UpdateConfig.SourceUrl } else { "zig0o0/zigp-updates" }
    $tbSrc.BackColor = $inpBg
    $tbSrc.ForeColor = $inpFg
    $tbSrc.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $tbSrc.Location = New-Object System.Drawing.Point(126, 37)
    $tbSrc.Size = New-Object System.Drawing.Size(358, 23)
    $dlg.Controls.Add($tbSrc)

    $btnCheckNow  = New-MinimalButton (U "Ki\u1ec3m tra") 16 68 120 30 $false
    $btnUpdateNow = New-MinimalButton (U "C\u1eadp nh\u1eadt ngay") 144 68 156 30 $true
    $cAutoChk = New-Object System.Windows.Forms.CheckBox
    $cAutoChk.Text = U "T\u1ef1 ki\u1ec3m tra khi m\u1edf App"
    $cAutoChk.Checked = [bool]$script:UpdateConfig.AutoCheckOnStart
    $cAutoChk.ForeColor = $script:UiTextPrimary
    $cAutoChk.BackColor = [System.Drawing.Color]::Transparent
    $cAutoChk.Location = New-Object System.Drawing.Point(312, 72)
    $cAutoChk.Size = New-Object System.Drawing.Size(172, 22)
    $dlg.Controls.AddRange(@($btnCheckNow, $btnUpdateNow, $cAutoChk))

    # --- 2. Build (Clean Full Rebuild) ---
    [void](New-UiSectionHeader $dlg (U "2. Build l\u1ea1i to\u00e0n b\u1ed9 (X\u00f3a b\u1ea3n c\u0169 & c\u00e0i m\u1edbi t\u1eeb \u0111\u1ea7u)") 16 114 468)

    $lblBld = New-Object System.Windows.Forms.Label
    $lblBld.Text = U "Repo Build:"
    $lblBld.ForeColor = $script:UiTextSub
    $lblBld.Location = New-Object System.Drawing.Point(16, 142)
    $lblBld.Size = New-Object System.Drawing.Size(108, 20)
    $dlg.Controls.Add($lblBld)

    $tbBld = New-Object System.Windows.Forms.TextBox
    $tbBld.Text = if ($script:UpdateConfig.BuildSourceUrl) { [string]$script:UpdateConfig.BuildSourceUrl } else { "zig0o0/zigp-builds" }
    $tbBld.BackColor = $inpBg
    $tbBld.ForeColor = $inpFg
    $tbBld.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $tbBld.Location = New-Object System.Drawing.Point(126, 139)
    $tbBld.Size = New-Object System.Drawing.Size(358, 23)
    $dlg.Controls.Add($tbBld)

    $btnBuildNow = New-MinimalButton (U "Build l\u1ea1i t\u1eeb \u0111\u1ea7u") 16 170 156 30 $false
    $btnBuildNow.BackColor = [System.Drawing.Color]::FromArgb(148, 42, 42)
    $btnBuildNow.ForeColor = [System.Drawing.Color]::White
    $cWipeUser = New-Object System.Windows.Forms.CheckBox
    $cWipeUser.Text = U "X\u00f3a c\u1ea3 Accounts & Config (c\u00e0i tr\u1eafng)"
    $cWipeUser.Checked = $false
    $cWipeUser.ForeColor = [System.Drawing.Color]::FromArgb(245, 190, 110)
    $cWipeUser.BackColor = [System.Drawing.Color]::Transparent
    $cWipeUser.Location = New-Object System.Drawing.Point(184, 174)
    $cWipeUser.Size = New-Object System.Drawing.Size(300, 22)
    $dlg.Controls.AddRange(@($btnBuildNow, $cWipeUser))

    # --- Status & Footer ---
    $lblStatus = New-QuietStatusBar $dlg 16 214 468
    $loc = Get-LocalInstalledBuildInfo
    $locStr = if ($loc.BuildId) { $loc.BuildId + " (" + $loc.BuildTime + ")" } else { "beta-0.0.1" }
    $lblStatus.Text = (U "B\u1ea3n hi\u1ec7n t\u1ea1i: ") + $locStr

    $saveUpdUi = {
        $script:UpdateConfig.SourceUrl        = $tbSrc.Text.Trim()
        $script:UpdateConfig.BuildSourceUrl   = $tbBld.Text.Trim()
        $script:UpdateConfig.AutoCheckOnStart = [bool]$cAutoChk.Checked
        Save-UpdateConfigToDisk
    }

    $script:ActiveAutoUpdateDlgState = @{
        Dlg       = $dlg
        LblStatus = $lblStatus
        BtnCheck  = $btnCheckNow
        BtnUpdate = $btnUpdateNow
        BtnBuild  = $btnBuildNow
    }

    $setUpdBusy = {
        param([bool]$isBusy)
        $uSt = $script:ActiveAutoUpdateDlgState
        if ($uSt -and $uSt.Dlg -and (-not $uSt.Dlg.IsDisposed)) {
            $uSt.BtnCheck.Enabled  = (-not $isBusy)
            $uSt.BtnUpdate.Enabled = (-not $isBusy)
            $uSt.BtnBuild.Enabled  = (-not $isBusy)
        }
    }

    $btnCheckNow.Add_Click({
        & $saveUpdUi
        $lblStatus.Text = U "\u0110ang ki\u1ec3m tra b\u1ea3n m\u1edbi..."
        $srcTxt = $tbSrc.Text.Trim()
        if ((Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync) -or (-not (Test-Path function:Start-ZigpUiBackgroundPsWork))) {
            $r = Test-RemoteUpdateAvailable $srcTxt
            if (-not $r.Ok) {
                $lblStatus.Text = (U "L\u1ed7i: ") + $r.Error
            } elseif ($r.HasUpdate) {
                $lblStatus.Text = (U "\u2714 C\u00f3 b\u1ea3n m\u1edbi: ") + $r.RemoteBuildId + " (" + $r.RemoteSizeKB + " KB)"
            } else {
                $lblStatus.Text = (U "\u2714 \u0110ang d\u00f9ng b\u1ea3n m\u1edbi nh\u1ea5t: ") + $r.RemoteBuildId
            }
            return
        }
        & $setUpdBusy $true
        $bgUpdChk = @'
param($srcArg, $ctxEnv)
return (Test-RemoteUpdateAvailable ([string]$srcArg))
'@
        Start-ZigpUiBackgroundPsWork -TaskKey "AutoUpdCheck" -ScriptBody $bgUpdChk -Argument $srcTxt -Control $dlg -ReplacePending -OnComplete {
            param($out)
            $uSt = $script:ActiveAutoUpdateDlgState
            if (-not $uSt -or (-not $uSt.Dlg) -or $uSt.Dlg.IsDisposed) { return }
            $uSt.BtnCheck.Enabled = $true; $uSt.BtnUpdate.Enabled = $true; $uSt.BtnBuild.Enabled = $true
            $r = if ($out -and $out.Ok) { $out.Result } else { $null }
            if (-not $r) {
                $uSt.LblStatus.Text = (U "L\u1ed7i: ") + $(if ($out -and $out.Error) { $out.Error } else { "Unknown" })
            } elseif (-not $r.Ok) {
                $uSt.LblStatus.Text = (U "L\u1ed7i: ") + $r.Error
            } elseif ($r.HasUpdate) {
                $uSt.LblStatus.Text = (U "\u2714 C\u00f3 b\u1ea3n m\u1edbi: ") + $r.RemoteBuildId + " (" + $r.RemoteSizeKB + " KB)"
            } else {
                $uSt.LblStatus.Text = (U "\u2714 \u0110ang d\u00f9ng b\u1ea3n m\u1edbi nh\u1ea5t: ") + $r.RemoteBuildId
            }
        }
    })

    $btnUpdateNow.Add_Click({
        & $saveUpdUi
        $lblStatus.Text = U "\u0110ang t\u1ea3i & c\u1eadp nh\u1eadt b\u1ea3n m\u1edbi..."
        $srcTxt = $tbSrc.Text.Trim()
        if ((Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync) -or (-not (Test-Path function:Start-ZigpUiBackgroundPsWork))) {
            $res = Invoke-ApplyLanUpdate $srcTxt $false
            if ($res.Ok) {
                Write-AppLog "SYSTEM" ("[UPDATE] " + $res.Message)
                $lblStatus.Text = $res.Message
                [System.Windows.Forms.MessageBox]::Show($res.Message + "`n" + (U "\u1ee8ng d\u1ee5ng s\u1ebd t\u1ef1 kh\u1edfi \u0111\u1ed9ng l\u1ea1i!"), (U "C\u1eadp nh\u1eadt OK"), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
                Start-DeferredAppRelaunch $PID
                $dlg.Close()
                if ($form -and (-not $form.IsDisposed)) { $form.Close() }
            } else {
                $lblStatus.Text = (U "Th\u1ea5t b\u1ea1i: ") + $res.Message
            }
            return
        }
        & $setUpdBusy $true
        $bgUpdApply = @'
param($srcArg, $ctxEnv)
return (Invoke-ApplyLanUpdate ([string]$srcArg) $false)
'@
        Start-ZigpUiBackgroundPsWork -TaskKey "AutoUpdApply" -ScriptBody $bgUpdApply -Argument $srcTxt -Control $dlg -ReplacePending -OnComplete {
            param($out)
            $uSt = $script:ActiveAutoUpdateDlgState
            $res = if ($out -and $out.Ok) { $out.Result } else { @{ Ok = $false; Message = $(if ($out -and $out.Error) { $out.Error } else { "Unknown error" }) } }
            if ($uSt -and $uSt.Dlg -and (-not $uSt.Dlg.IsDisposed)) {
                $uSt.BtnCheck.Enabled = $true; $uSt.BtnUpdate.Enabled = $true; $uSt.BtnBuild.Enabled = $true
            }
            if ($res -and $res.Ok) {
                Write-AppLog "SYSTEM" ("[UPDATE] " + $res.Message)
                if ($uSt -and $uSt.Dlg -and (-not $uSt.Dlg.IsDisposed)) {
                    $uSt.LblStatus.Text = $res.Message
                    [System.Windows.Forms.MessageBox]::Show($res.Message + "`n" + (U "\u1ee8ng d\u1ee5ng s\u1ebd t\u1ef1 kh\u1edfi \u0111\u1ed9ng l\u1ea1i!"), (U "C\u1eadp nh\u1eadt OK"), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
                    Start-DeferredAppRelaunch $PID
                    $uSt.Dlg.Close()
                    if ($form -and (-not $form.IsDisposed)) { $form.Close() }
                }
            } elseif ($uSt -and $uSt.Dlg -and (-not $uSt.Dlg.IsDisposed)) {
                $uSt.LblStatus.Text = (U "Th\u1ea5t b\u1ea1i: ") + $res.Message
            }
        }
    })

    $btnBuildNow.Add_Click({
        & $saveUpdUi
        $wipeAll = [bool]$cWipeUser.Checked
        $warnTxt = if ($wipeAll) {
            U "X\u00f3a TO\u00c0N B\u1ed8 th\u01b0 m\u1ee5c hi\u1ec7n t\u1ea1i (bao g\u1ed3m c\u1ea3 Accounts & Config) v\u00e0 t\u1ea3i b\u1ea3n Build m\u1edbi t\u1eeb \u0111\u1ea7u?"
        } else {
            U "X\u00f3a s\u1ea1ch src, assets, tools, .exe c\u0169 v\u00e0 Build l\u1ea1i b\u1ea3n m\u1edbi nh\u1ea5t t\u1eeb \u0111\u1ea7u? (V\u1eabn gi\u1eef Accounts & Config)"
        }
        $ans = [System.Windows.Forms.MessageBox]::Show($warnTxt, (U "X\u00e1c nh\u1eadn Build l\u1ea1i"), [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }

        $lblStatus.Text = U "\u0110ang t\u1ea3i g\u00f3i Build & x\u00f3a c\u00e0i l\u1ea1i to\u00e0n b\u1ed9..."
        $bldArg = @{ Src = $tbBld.Text.Trim(); Wipe = $wipeAll }
        if ((Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync) -or (-not (Test-Path function:Start-ZigpUiBackgroundPsWork))) {
            $res = Invoke-ApplyFullRebuild $bldArg.Src ([bool]$bldArg.Wipe) $false
            if ($res.Ok) {
                Write-AppLog "SYSTEM" ("[FULL_BUILD] " + $res.Message)
                $lblStatus.Text = $res.Message
                [System.Windows.Forms.MessageBox]::Show($res.Message + "`n" + (U "\u1ee8ng d\u1ee5ng s\u1ebd t\u1ef1 kh\u1edfi \u0111\u1ed9ng l\u1ea1i!"), (U "Build l\u1ea1i OK"), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
                Start-DeferredAppRelaunch $PID
                $dlg.Close()
                if ($form -and (-not $form.IsDisposed)) { $form.Close() }
            } else {
                $lblStatus.Text = (U "Build th\u1ea5t b\u1ea1i: ") + $res.Message
            }
            return
        }
        & $setUpdBusy $true
        $bgFullBld = @'
param($bArg, $ctxEnv)
return (Invoke-ApplyFullRebuild ([string]$bArg.Src) ([bool]$bArg.Wipe) $false)
'@
        Start-ZigpUiBackgroundPsWork -TaskKey "AutoFullBuild" -ScriptBody $bgFullBld -Argument $bldArg -Control $dlg -ReplacePending -OnComplete {
            param($out)
            $uSt = $script:ActiveAutoUpdateDlgState
            $res = if ($out -and $out.Ok) { $out.Result } else { @{ Ok = $false; Message = $(if ($out -and $out.Error) { $out.Error } else { "Unknown error" }) } }
            if ($uSt -and $uSt.Dlg -and (-not $uSt.Dlg.IsDisposed)) {
                $uSt.BtnCheck.Enabled = $true; $uSt.BtnUpdate.Enabled = $true; $uSt.BtnBuild.Enabled = $true
            }
            if ($res -and $res.Ok) {
                Write-AppLog "SYSTEM" ("[FULL_BUILD] " + $res.Message)
                if ($uSt -and $uSt.Dlg -and (-not $uSt.Dlg.IsDisposed)) {
                    $uSt.LblStatus.Text = $res.Message
                    [System.Windows.Forms.MessageBox]::Show($res.Message + "`n" + (U "\u1ee8ng d\u1ee5ng s\u1ebd t\u1ef1 kh\u1edfi \u0111\u1ed9ng l\u1ea1i!"), (U "Build l\u1ea1i OK"), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
                    Start-DeferredAppRelaunch $PID
                    $uSt.Dlg.Close()
                    if ($form -and (-not $form.IsDisposed)) { $form.Close() }
                }
            } elseif ($uSt -and $uSt.Dlg -and (-not $uSt.Dlg.IsDisposed)) {
                $uSt.LblStatus.Text = (U "Build th\u1ea5t b\u1ea1i: ") + $res.Message
            }
        }
    })

    $btnSaveU  = New-MinimalButton (U "L\u01b0u")    302 254 88 30 $true
    $btnCloseU = New-MinimalButton (U "\u0110\u00f3ng") 396 254 88 30 $false
    $dlg.Controls.AddRange(@($btnSaveU, $btnCloseU))
    $btnSaveU.Add_Click({ & $saveUpdUi; $dlg.Close() })
    $btnCloseU.Add_Click({ $dlg.Close() })
    [void]$dlg.ShowDialog($form)
}

$script:CachedCharRotationSummary = ""

function Get-CharRotationSummaryText {
    if ($script:CachedCharRotationSummary) {
        return $script:CachedCharRotationSummary
    }
    return (U "\u2605 A1->A2, B1->B2 ... Z1->Z2 (Theo \u0110\u00e1nh Sao)")
}

function Show-CharacterRotationDialog {
    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "Xoay Nh\u00e2n V\u1eadt Theo \u0110\u00e1nh Sao (\u2605 A1->A2, B1->B2 ... Z1->Z2)") 740 492
    $banner = New-FeatureBanner $dlg 16 10 708 "" `
        (U "Xoay Nh\u00e2n V\u1eadt Theo \u0110\u00e1nh Sao (\u2605 A1->A2 .. Z1->Z2)") `
        (U "Ch\u1ec9 m\u1edf c\u00e1c nh\u00e2n v\u1eadt \u0110\u00c1NH SAO (\u2605) l\u1ea7n l\u01b0\u1ee3t t\u1eebng Box. N\u1ebfu Box ch\u01b0a c\u00f3 sao: t\u1ef1 \u0111\u00e1nh sao t\u1ed1i \u0111a 2 NV cao nh\u1ea5t \u0111\u00e3 ch\u01a1i!") `
        "commander" $null $chkRotateChars

    [void](New-UiSectionHeader $dlg (U "Quy t\u1eafc \u0110\u00e1nh Sao (\u2605) & Danh s\u00e1ch Nh\u00e2n v\u1eadt xoay th\u1ef1c t\u1ebf tr\u00ean c\u00e1c Box") 16 68 708)

    $lblRule = New-Object System.Windows.Forms.Label
    $lblRule.Text = U "\u2022 \u0110\u00e3 c\u00f3 \u2605: Ch\u1ec9 m\u1edf \u0111\u00fang c\u00e1c NV \u0111\u00e1nh sao (k\u1ec3 c\u1ea3 kh\u00e1c Server)   \u2022 Ch\u01b0a c\u00f3 \u2605 (0 sao): T\u1ef1 g\u1eafn \u2605 2 NV cao nh\u1ea5t \u0111\u00e3 ch\u01a1i (b\u1ecf qua NV m\u1edbi t\u1ea1o)"
    $lblRule.ForeColor = [System.Drawing.Color]::FromArgb(110, 231, 183)
    $lblRule.Font = New-Object System.Drawing.Font("Segoe UI", 8.25, [System.Drawing.FontStyle]::Regular)
    $lblRule.Location = New-Object System.Drawing.Point(16, 92)
    $lblRule.Size = New-Object System.Drawing.Size(708, 20)
    $dlg.Controls.Add($lblRule)

    $dgvRot = New-Object System.Windows.Forms.DataGridView
    $dgvRot.Location = New-Object System.Drawing.Point(16, 116)
    $dgvRot.Size = New-Object System.Drawing.Size(708, 282)
    $dgvRot.ScrollBars = "Vertical"
    Style-DarkGrid $dgvRot $false
    Add-GridCol $dgvRot "Box"   "Box" 60 $true $true
    Add-GridCol $dgvRot "Srv"   "Server" 76 $true $true
    Add-GridCol $dgvRot "Nv1"   (U "NV1 (\u2605 Ch\u1ea1y tr\u01b0\u1edbc)") 198 $true $false
    Add-GridCol $dgvRot "Nv2"   (U "NV2+ (\u2605 Xoay k\u1ebf ti\u1ebfp)") 202 $true $false
    Add-GridCol $dgvRot "Mode"  (U "Tr\u1ea1ng th\u00e1i Sao (\u2605)") 150 $true $true
    $dgvRot.Columns["Mode"].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    $dlg.Controls.Add($dgvRot)

    $lblSummary = New-Object System.Windows.Forms.Label
    $lblSummary.ForeColor = $script:UiTextSub
    $lblSummary.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $lblSummary.Location = New-Object System.Drawing.Point(16, 408)
    $lblSummary.Size = New-Object System.Drawing.Size(486, 26)
    $dlg.Controls.Add($lblSummary)

    $populateGrid = {
        $dgvRot.Rows.Clear()
        $dirs = @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | Sort-Object {
            if ($_.Name -match '(\d+)$') { [int]$matches[1] } else { 9999 }
        })
        $multiCnt = 0
        $starredBoxCnt = 0
        $autoStarBoxCnt = 0
        foreach ($d in $dirs) {
            $pl = Get-BoxCharacterRotationPlan $d.Name
            $nv1Txt = if ($pl.HasAnyChar) { Format-RotationCharBrief $pl.PrimaryChar } else { U "Ch\u1edd v\u00e0o Game l\u1ea7n \u0111\u1ea7u" }
            $nv2Txt = "--"
            if ($pl.RotationCount -ge 3 -and $null -ne $pl.SecondaryChar) {
                $nv2Txt = (Format-RotationCharBrief $pl.SecondaryChar) + " (+" + ($pl.RotationCount - 2) + " NV)"
            } elseif ($pl.RotationCount -eq 2 -and $null -ne $pl.SecondaryChar) {
                $nv2Txt = Format-RotationCharBrief $pl.SecondaryChar
            }
            if ($pl.HasMultiRotation) { $multiCnt++ }
            $modeTxt = ""
            $modeColor = $FgMuted
            if ($pl.StarSource -eq "STARRED") {
                $starredBoxCnt++
                if ($pl.RotationCount -ge 2) {
                    $modeTxt = (U "\u2605 \u0110\u00e3 g\u1eafn sao (") + $pl.RotationCount + " NV)"
                    $modeColor = [System.Drawing.Color]::FromArgb(110, 231, 183)
                } else {
                    $modeTxt = U "\u2605 \u0110\u00e3 g\u1eafn sao (1 NV)"
                    $modeColor = [System.Drawing.Color]::FromArgb(147, 197, 253)
                }
            } elseif ($pl.StarSource -eq "AUTO_STAR") {
                $autoStarBoxCnt++
                if ($pl.RotationCount -ge 2) {
                    $modeTxt = U "T\u1ef1 g\u1eafn \u2605 (2 NV cao nh\u1ea5t)"
                    $modeColor = [System.Drawing.Color]::FromArgb(253, 224, 71)
                } elseif ($pl.NewCharSkipped -gt 0) {
                    $modeTxt = U "T\u1ef1 g\u1eafn \u2605 (1 NV, b\u1ecf NV m\u1edbi)"
                    $modeColor = [System.Drawing.Color]::FromArgb(253, 224, 71)
                } else {
                    $modeTxt = U "T\u1ef1 g\u1eafn \u2605 (1 NV \u0111\u00e3 ch\u01a1i)"
                    $modeColor = [System.Drawing.Color]::FromArgb(147, 197, 253)
                }
            } elseif ($pl.StarSource -eq "UNPLAYED_SINGLE") {
                $modeTxt = U "NV m\u1edbi t\u1ea1o (Ch\u01b0a g\u1eafn \u2605)"
                $modeColor = $FgMuted
            } else {
                $modeTxt = U "Ch\u01b0a qu\u00e9t NV"
            }
            $rIdx = $dgvRot.Rows.Add($d.Name, $pl.ServerDisplay, $nv1Txt, $nv2Txt, $modeTxt)
            $dgvRot.Rows[$rIdx].Cells["Mode"].Style.ForeColor = $modeColor
            $dgvRot.Rows[$rIdx].Cells["Mode"].Style.SelectionForeColor = $modeColor
        }
        $lblSummary.Text = (U "T\u1ed5ng: ") + $dirs.Count + (U " Box  \u2022  Xoay >=2 NV: ") + $multiCnt + (U "  \u2022  \u0110\u00e3 g\u1eafn \u2605: ") + $starredBoxCnt + (U "  \u2022  T\u1ef1 g\u1eafn \u2605: ") + $autoStarBoxCnt
    }
    & $populateGrid

    $btnRefreshRot = New-MinimalButton (U "L\u00e0m m\u1edbi") 514 404 98 32 $false
    $btnSaveRot    = New-MinimalButton (U "L\u01b0u & \u0110\u00f3ng") 620 404 104 32 $true
    $dlg.Controls.AddRange(@($btnRefreshRot, $btnSaveRot))

    $btnRefreshRot.Add_Click({
        if ($script:BoxReportCache) { $script:BoxReportCache.Clear() }
        & $populateGrid
    })
    $btnSaveRot.Add_Click({
        $wantOn = [bool]$banner.MasterChecked
        $script:SysOptConfig.RotateCharacters = $wantOn
        Save-SystemOptConfigToDisk
        Sync-AllBoxesAutoRotateSave $wantOn
        if ($chkRotateChars -and $chkRotateChars.Checked -ne $wantOn) {
            $chkRotateChars.Checked = $wantOn
        }
        if ($script:Orch) { $script:Orch.RotateChars = $wantOn }
        Update-LeftFuncCards
        $dlg.Close()
    })
    [void]$dlg.ShowDialog($form)
}
