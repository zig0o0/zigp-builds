# ==============================================================================
# BOTS 08: ACCOUNT & IN-GAME OPS BOT (INCREMENTAL LOG READER + CEF ASSIST)
# ==============================================================================
if (-not $script:AccountOpLogOffsets) { $script:AccountOpLogOffsets = @{} }
if (-not $script:AccountOpLogStamps) { $script:AccountOpLogStamps = @{} }
if (-not $script:AccountOpCefAssistStamp) { $script:AccountOpCefAssistStamp = @{} }
if (-not $script:AccountOpCefFillTimers) { $script:AccountOpCefFillTimers = @{} }

function Read-IncrementalAccountLogLines([string]$accName, [string]$logPath) {
    if (-not $accName -or (-not $logPath) -or (-not [System.IO.File]::Exists($logPath))) {
        if ($accName) {
            if ($script:AccountOpLogOffsets.ContainsKey($accName)) {
                $script:AccountOpLogOffsets[$accName] = 0L
            }
            if ($script:AccountOpLogStamps.ContainsKey($accName)) {
                [void]$script:AccountOpLogStamps.Remove($accName)
            }
        }
        return @()
    }
    try {
        $curStamp = [RoKWin32]::GetFileStampFast($logPath)
        if ($script:AccountOpLogOffsets.ContainsKey($accName) -and $script:AccountOpLogStamps.ContainsKey($accName) -and $script:AccountOpLogStamps[$accName] -eq $curStamp) {
            return @()
        }
        $fs = New-Object System.IO.FileStream($logPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
        try {
            $len = [long]$fs.Length
            $prevOff = if ($script:AccountOpLogOffsets.ContainsKey($accName)) { [long]$script:AccountOpLogOffsets[$accName] } else { 0L }
            if ($len -lt $prevOff) {
                $prevOff = 0L
            }
            if ($len -le $prevOff) {
                $script:AccountOpLogStamps[$accName] = $curStamp
                return @()
            }
            [void]$fs.Seek($prevOff, [System.IO.SeekOrigin]::Begin)
            $remaining = $len - $prevOff
            $toRead = [int][Math]::Min(1048576L, $remaining)
            $buf = New-Object byte[] $toRead
            $readTot = 0
            while ($readTot -lt $toRead) {
                $n = $fs.Read($buf, $readTot, ($toRead - $readTot))
                if ($n -le 0) { break }
                $readTot += $n
            }
            $script:AccountOpLogOffsets[$accName] = $prevOff + [long]$readTot
            $script:AccountOpLogStamps[$accName] = $curStamp
            if ($readTot -le 0) { return @() }
            $chunk = [System.Text.Encoding]::UTF8.GetString($buf, 0, $readTot)
            $rawLines = $chunk -split "\r?\n"
            $outLines = New-Object System.Collections.Generic.List[string]
            foreach ($rl in $rawLines) {
                if ($rl -and $rl.Trim().Length -gt 0) {
                    [void]$outLines.Add($rl)
                }
            }
            return @($outLines.ToArray())
        }
        finally {
            $fs.Dispose()
        }
    } catch {
        return @()
    }
}

function Find-BoxLimpcBrowserCefHwnd([string]$accName, [IntPtr]$gameHwnd = [IntPtr]::Zero) {
    if (-not $accName -or (-not ("RoKWin32" -as [type]))) { return [IntPtr]::Zero }
    $sdkCef = [IntPtr]::Zero
    try {
        if (Get-Command Get-BoxCurrentLimpcState -ErrorAction SilentlyContinue) {
            $sdkSt = Get-BoxCurrentLimpcState $accName $false
            if ($sdkSt -and $sdkSt.CefHwnd -and $sdkSt.CefHwnd -ne [IntPtr]::Zero) {
                $sdkCef = [IntPtr]$sdkSt.CefHwnd
            }
        }
    } catch {}

    if ($gameHwnd -ne [IntPtr]::Zero -or $sdkCef -ne [IntPtr]::Zero) {
        try {
            $resolved = [RoKWin32]::ResolveCefInputWindow($gameHwnd, $sdkCef)
            if ($resolved -ne [IntPtr]::Zero -and $resolved -ne $gameHwnd -and [RoKWin32]::IsWindow($resolved) -and [RoKWin32]::IsWindowVisible($resolved)) {
                return $resolved
            }
        } catch {}
        try {
            if ($gameHwnd -ne [IntPtr]::Zero) {
                $ov = [RoKWin32]::FindCefOverlayWindow($gameHwnd)
                if ($ov -ne [IntPtr]::Zero -and $ov -ne $gameHwnd -and [RoKWin32]::IsWindow($ov) -and [RoKWin32]::IsWindowVisible($ov)) {
                    return $ov
                }
            }
        } catch {}
    }

    $boxClean = $accName -replace '[^a-zA-Z0-9_]', '_'
    $sbiePrefix = if ($gameHwnd -ne [IntPtr]::Zero) {
        try { [RoKWin32]::GetSandboxClassPrefix($gameHwnd) } catch { "" }
    } else {
        ""
    }
    $found = [IntPtr]::Zero
    try {
        [void][RoKWin32]::EnumWindows({
            param([IntPtr]$hTop, [IntPtr]$lParam)
            if ($hTop -eq $gameHwnd -or (-not [RoKWin32]::IsWindowVisible($hTop))) { return $true }
            $sbCls = New-Object System.Text.StringBuilder 256
            [void][RoKWin32]::GetClassName($hTop, $sbCls, 256)
            $cls = $sbCls.ToString()
            $matchesBox = $false
            if ($sbiePrefix -and $cls.StartsWith($sbiePrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                $matchesBox = $true
            } elseif ($boxClean -and $cls.IndexOf(":$boxClean`:".Replace("`:", ":"), [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                $matchesBox = $true
            }
            if ($matchesBox -and ($cls -match 'LIMPCBrowser|Chrome_WidgetWin_0|Client_OsrWindow|CefBrowserWindow')) {
                $sub = [RoKWin32]::FindOsrRenderChild($hTop)
                $script:__foundCefTmp = if ($sub -ne [IntPtr]::Zero) { $sub } else { $hTop }
                return $false
            }
            return $true
        }, [IntPtr]::Zero)
        if ($script:__foundCefTmp -and $script:__foundCefTmp -ne [IntPtr]::Zero) {
            $found = $script:__foundCefTmp
            $script:__foundCefTmp = [IntPtr]::Zero
        }
    } catch {
        $script:__foundCefTmp = [IntPtr]::Zero
    }
    return $found
}

function Invoke-AssistAccountCefWindowFill([string]$accName, [string]$opKind, [string]$detail = "") {
    if (-not $accName) { return $false }
    $accDir = Join-Path $AccountsRoot $accName
    $saveDir = Join-Path $accDir "save"
    if (-not (Test-Path $saveDir)) { return $false }

    $stampKey = "${accName}|${opKind}"
    $cfgPath = if ($opKind -eq "BIND_MAIL") {
        Join-Path $saveDir "autobind_mail_cfg.txt"
    } else {
        Join-Path $saveDir "autoset_pwd_cfg.txt"
    }
    $cfgStamp = if ([System.IO.File]::Exists($cfgPath)) {
        try { [RoKWin32]::GetFileStampFast($cfgPath) } catch { "1" }
    } else {
        "NONE"
    }
    if ($script:AccountOpCefAssistStamp[$stampKey] -eq $cfgStamp -and $cfgStamp -ne "NONE") {
        return $false
    }

    $field1 = ""
    $field2 = ""
    $pwdMode = ""
    if ([System.IO.File]::Exists($cfgPath)) {
        try {
            $rawCfg = ([System.IO.File]::ReadAllText($cfgPath, [System.Text.Encoding]::UTF8)).Trim()
            $parts = $rawCfg -split '\|'
            if ($opKind -eq "BIND_MAIL") {
                if ($parts.Count -ge 1) { $field1 = $parts[0].Trim() }
                if ($parts.Count -ge 2) { $field2 = $parts[1] }
            } else {
                if ($parts.Count -ge 1) { $pwdMode = $parts[0].Trim().ToUpperInvariant() }
                if ($parts.Count -ge 2) { $field1 = $parts[1] }
                if ($parts.Count -ge 3) { $field2 = $parts[2] }
            }
        } catch {}
    }
    if (-not $field1 -and $opKind -eq "BIND_MAIL" -and $detail) {
        $field1 = $detail.Trim()
    }
    if ($opKind -eq "SET_ACC_PWD" -and $pwdMode -eq "SECOND") {
        return $false
    }

    if ($env:ZIGP_TEST_MODE -ne "1") {
        try {
            $running = Get-RunningAccountProcesses $false
            if ($running -and $running.ContainsKey($accName)) {
                $gameHwnd = [IntPtr]$running[$accName].Handle
                $cefHwnd = Find-BoxLimpcBrowserCefHwnd $accName $gameHwnd
                if ($cefHwnd -ne [IntPtr]::Zero -and $field1) {
                    if ($script:AccountOpCefFillTimers.ContainsKey($stampKey)) {
                        return $false
                    }
                    $stepList = New-Object System.Collections.Generic.List[scriptblock]
                    if ([RoKWin32]::IsIconic($gameHwnd)) {
                        [void][RoKWin32]::ShowWindowAsync($gameHwnd, 4)
                    }
                    $gCap = $gameHwnd
                    $cCap = $cefHwnd
                    $f1Cap = $field1
                    $f2Cap = $field2
                    $opCap = $opKind
                    $skCap = $stampKey
                    $csCap = $cfgStamp
                    [void]$stepList.Add({ [void][RoKWin32]::ClickCefNormalizedPoint($gCap, $cCap, 0.50, 0.38) }.GetNewClosure())
                    [void]$stepList.Add({ [RoKWin32]::SendTextToWindow($gCap, $cCap, $f1Cap) }.GetNewClosure())
                    if ($opKind -eq "SET_ACC_PWD" -and $field2) {
                        [void]$stepList.Add({ [void][RoKWin32]::ClickCefNormalizedPoint($gCap, $cCap, 0.50, 0.48) }.GetNewClosure())
                        [void]$stepList.Add({ [RoKWin32]::SendTextToWindow($gCap, $cCap, $f2Cap) }.GetNewClosure())
                    }
                    $stateBox = @{
                        Idx    = 0
                        Steps  = $stepList
                        Key    = $skCap
                        Stamp  = $csCap
                    }
                    $fillTimer = New-Object System.Windows.Forms.Timer
                    $fillTimer.Interval = 120
                    $fillTimer.Tag = $stateBox
                    $fillTimer.Add_Tick({
                        param($sender, $e)
                        $st = if ($sender) { $sender.Tag } else { $null }
                        if ($null -eq $st) {
                            try { $sender.Stop(); $sender.Dispose() } catch {}
                            return
                        }
                        try {
                            if ($st.Idx -lt $st.Steps.Count) {
                                $act = $st.Steps[$st.Idx]
                                $st.Idx = [int]$st.Idx + 1
                                & $act
                            }
                            if ($st.Idx -ge $st.Steps.Count) {
                                $script:AccountOpCefAssistStamp[$st.Key] = $st.Stamp
                                if ($script:AccountOpCefFillTimers.ContainsKey($st.Key)) {
                                    [void]$script:AccountOpCefFillTimers.Remove($st.Key)
                                }
                                $sender.Stop()
                                $sender.Dispose()
                            }
                        } catch {
                            if ($st -and $st.Key -and $script:AccountOpCefFillTimers.ContainsKey($st.Key)) {
                                [void]$script:AccountOpCefFillTimers.Remove($st.Key)
                            }
                            try { $sender.Stop(); $sender.Dispose() } catch {}
                        }
                    })
                    $script:AccountOpCefFillTimers[$stampKey] = $fillTimer
                    $fillTimer.Start()
                }
            }
        } catch {}
    } else {
        $script:AccountOpCefAssistStamp[$stampKey] = $cfgStamp
    }

    $metaChanged = $false
    try {
        $meta = Get-AccountMeta
        $entry = Ensure-AccountMetaEntry $meta $accName
        if ($opKind -eq "BIND_MAIL" -and ($entry.LoginStatus -ne "MANUAL_AUTH" -or $entry.LoginStatusReason -ne "OTP_MAIL")) {
            $entry.LoginStatus = "MANUAL_AUTH"
            $entry.LoginStatusReason = "OTP_MAIL"
            $meta[$accName] = $entry
            Save-AccountMeta $meta
            $metaChanged = $true
        }
    } catch {}

    if ($opKind -eq "BIND_MAIL") {
        if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
            Write-AppLog $accName ((U "[Li\u00ean k\u1ebft mail] \u0110\u00e3 m\u1edf trang SDK") + $(if ($field1) { " ($field1)" } else { "" }) + (U " -> Ch\u1edd x\u00e1c th\u1ef1c (OTP Mail)."))
        }
    } else {
        if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
            Write-AppLog $accName (U "[C\u00e0i m\u1eadt kh\u1ea9u] \u0110\u00e3 m\u1edf trang \u0111\u1ed5i m\u1eadt kh\u1ea9u t\u00e0i kho\u1ea3n SDK (\u0111\u00e3 \u1ea9n m\u1eadt kh\u1ea9u).")
        }
    }
    return $metaChanged
}

function Remove-AccountOpFilesSafe([string]$saveDir, [string[]]$fileNames) {
    if (-not $saveDir) { return }
    foreach ($fn in $fileNames) {
        $fp = Join-Path $saveDir $fn
        try {
            if ([System.IO.File]::Exists($fp)) {
                Remove-Item -LiteralPath $fp -Force -ErrorAction SilentlyContinue
            }
        } catch {}
    }
}

function Invoke-AccountOpsLogPollStep {
    param(
        [string[]]$TargetBoxes = $null
    )

    $anyChanged = $false
    $candSet = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)

    $running = @{}
    try {
        if (Get-Command Get-RunningAccountProcesses -ErrorAction SilentlyContinue) {
            $rTmp = Get-RunningAccountProcesses $false
            if ($rTmp) { $running = $rTmp }
        }
    } catch {}

    if ($TargetBoxes -and $TargetBoxes.Count -gt 0) {
        foreach ($tb in $TargetBoxes) {
            if ($tb -and $tb.Trim()) { [void]$candSet.Add($tb.Trim()) }
        }
    } else {
        foreach ($rk in $running.Keys) {
            [void]$candSet.Add([string]$rk)
        }
        if ($AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot)) {
            try {
                foreach ($dirPath in [System.IO.Directory]::GetDirectories($AccountsRoot)) {
                    $bn = [System.IO.Path]::GetFileName($dirPath)
                    $sv = Join-Path $dirPath "save"
                    if ([System.IO.File]::Exists((Join-Path $sv "log.txt")) -or
                        [System.IO.File]::Exists((Join-Path $sv "autobind_mail.on")) -or
                        [System.IO.File]::Exists((Join-Path $sv "autoset_pwd.on"))) {
                        [void]$candSet.Add($bn)
                    }
                }
            } catch {}
        }
    }

    foreach ($acc in $candSet) {
        $accDir = Join-Path $AccountsRoot $acc
        $saveDir = Join-Path $accDir "save"
        if (-not [System.IO.Directory]::Exists($saveDir)) { continue }

        $logPath = Join-Path $saveDir "log.txt"
        $newLines = @(Read-IncrementalAccountLogLines $acc $logPath)

        foreach ($ln in $newLines) {
            if ($ln.IndexOf("AutoFog", [System.StringComparison]::Ordinal) -lt 0) { continue }

            if ($ln -match '"E"\s*:\s*"AutoFogBotControl"') {
                $ctrlCode = ""
                if ($ln -match '"1"\s*:\s*"([^"]*)"') { $ctrlCode = $matches[1] }
                if ($ctrlCode -in @("PAUSED", "RESUMED")) {
                    $wantPaused = ($ctrlCode -eq "PAUSED")
                    try {
                        $meta = Get-AccountMeta
                        $entry = Ensure-AccountMetaEntry $meta $acc
                        if ([bool]$entry.TasksPaused -ne $wantPaused) {
                            $entry.TasksPaused = $wantPaused
                            $meta[$acc] = $entry
                            Save-AccountMeta $meta
                            $anyChanged = $true
                        }
                    } catch {}
                    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                        $msgCtrl = if ($wantPaused) {
                            U "[T\u00e1c v\u1ee5] Game \u0111\u00e3 t\u1ea1m d\u1eebng to\u00e0n b\u1ed9 Auto."
                        } else {
                            U "[T\u00e1c v\u1ee5] Game \u0111\u00e3 ti\u1ebfp t\u1ee5c ch\u1ea1y Auto."
                        }
                        Write-AppLog $acc $msgCtrl
                    }
                }
                continue
            }

            if ($ln -notmatch '"E"\s*:\s*"AutoFogAccountOp"') { continue }

            $opCode = ""
            $opDetail = ""
            $opStatus = ""
            if ($ln -match '"1"\s*:\s*"([^"]*)"') { $opCode = $matches[1] }
            if ($ln -match '"2"\s*:\s*"([^"]*)"') { $opDetail = $matches[1] }
            if ($ln -match '"3"\s*:\s*"([^"]*)"') { $opStatus = $matches[1] }

            switch -Regex ($opCode) {
                '^BIND_MAIL_OPENED$' {
                    if (Invoke-AssistAccountCefWindowFill $acc "BIND_MAIL" $opDetail) {
                        $anyChanged = $true
                    }
                    break
                }
                '^SET_ACC_PWD_OPENED$' {
                    if (Invoke-AssistAccountCefWindowFill $acc "SET_ACC_PWD" $opDetail) {
                        $anyChanged = $true
                    }
                    break
                }
                '^BIND_MAIL_(OK|ALREADY)$' {
                    $bindEmail = if ($opDetail) { $opDetail.Trim() } else { "" }
                    $bindPwd = ""
                    $cfgBind = Join-Path $saveDir "autobind_mail_cfg.txt"
                    if ([System.IO.File]::Exists($cfgBind)) {
                        try {
                            $rawB = ([System.IO.File]::ReadAllText($cfgBind, [System.Text.Encoding]::UTF8)).Trim()
                            $bp = $rawB -split '\|'
                            if ($bp.Count -ge 1 -and (-not $bindEmail) -and $bp[0].Trim()) {
                                $bindEmail = $bp[0].Trim()
                            } elseif ($bp.Count -ge 1 -and $bp[0].Trim() -and ($bindEmail -eq "" -or $bindEmail -eq "1")) {
                                $bindEmail = $bp[0].Trim()
                            }
                            if ($bp.Count -ge 2 -and $bp[1]) {
                                $bindPwd = $bp[1]
                            }
                        } catch {}
                    }
                    try {
                        $meta = Get-AccountMeta
                        $entry = Ensure-AccountMetaEntry $meta $acc
                        if ($bindEmail) {
                            $entry.Username = $bindEmail
                            $entry.BoundUsername = $bindEmail
                        }
                        if ($bindPwd) {
                            $entry.Password = $bindPwd
                        }
                        $entry.OnboardingMode = "EXISTING"
                        $entry.LoginStatus = "LOGGED_IN"
                        $entry.LoginStatusReason = ""
                        $entry.LastLoginUtc = [DateTime]::UtcNow.ToString("o")
                        $meta[$acc] = $entry
                        Save-AccountMeta $meta
                    } catch {}
                    Remove-AccountOpFilesSafe $saveDir @("autobind_mail.on", "autobind_mail_cfg.txt")
                    if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($acc) }
                    if ($script:LimpcTokenCache) {
                        foreach ($tk in @($script:LimpcTokenCache.Keys)) {
                            if ($tk -eq $acc -or $tk.StartsWith("$acc|", [System.StringComparison]::OrdinalIgnoreCase)) {
                                [void]$script:LimpcTokenCache.Remove($tk)
                            }
                        }
                    }
                    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                        $bMsg = if ($opCode -eq "BIND_MAIL_ALREADY") {
                            (U "[Li\u00ean k\u1ebft mail] T\u00e0i kho\u1ea3n \u0111\u00e3 li\u00ean k\u1ebft email s\u1eb5n") + $(if ($bindEmail) { " ($bindEmail)" } else { "" }) + "."
                        } else {
                            (U "[Li\u00ean k\u1ebft mail] Li\u00ean k\u1ebft email th\u00e0nh c\u00f4ng") + $(if ($bindEmail) { ": $bindEmail" } else { "!" })
                        }
                        Write-AppLog $acc $bMsg
                    }
                    $anyChanged = $true
                    break
                }
                '^SET_SECOND_PWD_(OK|ALREADY)$' {
                    try {
                        $meta = Get-AccountMeta
                        $entry = Ensure-AccountMetaEntry $meta $acc
                        $entry.SecondPasswordSet = $true
                        $meta[$acc] = $entry
                        Save-AccountMeta $meta
                    } catch {}
                    Remove-AccountOpFilesSafe $saveDir @("autoset_pwd.on", "autoset_pwd_cfg.txt")
                    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                        $pMsg = if ($opCode -eq "SET_SECOND_PWD_ALREADY") {
                            U "[C\u00e0i m\u1eadt kh\u1ea9u] T\u00e0i kho\u1ea3n \u0111\u00e3 b\u1eadt M\u1eadt kh\u1ea9u c\u1ea5p 2 t\u1eeb tr\u01b0\u1edbc (nh\u1eadp MK c\u0169 \u0111\u1ec3 \u0111\u1ed5i)."
                        } else {
                            U "[C\u00e0i m\u1eadt kh\u1ea9u] \u0110\u00e3 c\u00e0i/c\u1eadp nh\u1eadt M\u1eadt kh\u1ea9u c\u1ea5p 2 th\u00e0nh c\u00f4ng!"
                        }
                        Write-AppLog $acc $pMsg
                    }
                    $anyChanged = $true
                    break
                }
                '^SET_SECOND_PWD_ERR$' {
                    Remove-AccountOpFilesSafe $saveDir @("autoset_pwd.on", "autoset_pwd_cfg.txt")
                    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                        Write-AppLog $acc ((U "[C\u00e0i m\u1eadt kh\u1ea9u] C\u00e0i M\u1eadt kh\u1ea9u c\u1ea5p 2 th\u1ea5t b\u1ea1i (") + $opDetail + ").")
                    }
                    $anyChanged = $true
                    break
                }
                '^SET_ACC_PWD_OK$' {
                    $newAccPwd = ""
                    $cfgPwd = Join-Path $saveDir "autoset_pwd_cfg.txt"
                    if ([System.IO.File]::Exists($cfgPwd)) {
                        try {
                            $rawP = ([System.IO.File]::ReadAllText($cfgPwd, [System.Text.Encoding]::UTF8)).Trim()
                            $pp = $rawP -split '\|'
                            if ($pp.Count -ge 2 -and $pp[1]) {
                                $newAccPwd = $pp[1]
                            }
                        } catch {}
                    }
                    try {
                        $meta = Get-AccountMeta
                        $entry = Ensure-AccountMetaEntry $meta $acc
                        if ($newAccPwd) {
                            $entry.Password = $newAccPwd
                        }
                        if ($entry.LoginStatus -eq "MANUAL_AUTH" -and $entry.LoginStatusReason -eq "OTP_MAIL") {
                            $entry.LoginStatus = "LOGGED_IN"
                            $entry.LoginStatusReason = ""
                        }
                        $meta[$acc] = $entry
                        Save-AccountMeta $meta
                    } catch {}
                    Remove-AccountOpFilesSafe $saveDir @("autoset_pwd.on", "autoset_pwd_cfg.txt")
                    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                        Write-AppLog $acc (U "[C\u00e0i m\u1eadt kh\u1ea9u] \u0110\u00e3 \u0111\u1ed5i M\u1eadt kh\u1ea9u t\u00e0i kho\u1ea3n Lilith th\u00e0nh c\u00f4ng!")
                    }
                    $anyChanged = $true
                    break
                }
                '^RENAME_OK$' {
                    Remove-AccountOpFilesSafe $saveDir @("autorename.on", "autorename_cfg.txt")
                    if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($acc) }
                    if ($script:BoxStaticCache) { [void]$script:BoxStaticCache.Remove($acc) }
                    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                        Write-AppLog $acc ((U "[\u0110\u1ed5i t\u00ean] \u0110\u00e3 \u0111\u1ed5i t\u00ean Th\u1ed1ng \u0110\u1ed1c th\u00e0nh: ") + $opDetail)
                    }
                    $anyChanged = $true
                    break
                }
                '^RENAME_(NO_CARD|ERR|SKIP_SAME)$' {
                    Remove-AccountOpFilesSafe $saveDir @("autorename.on", "autorename_cfg.txt")
                    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                        $rMsg = switch ($opCode) {
                            "RENAME_NO_CARD"  { (U "[\u0110\u1ed5i t\u00ean] H\u1ebft Th\u1ebb \u0110\u1ed5i T\u00ean (ID 133) v\u00e0 \u0111ang kh\u00f3a 0 Gem -> B\u1ecf qua (") + $opDetail + ")." }
                            "RENAME_SKIP_SAME"{ (U "[\u0110\u1ed5i t\u00ean] T\u00ean hi\u1ec7n t\u1ea1i \u0111\u00e3 tr\u00f9ng [") + $opDetail + "]." }
                            default           { (U "[\u0110\u1ed5i t\u00ean] L\u1ed7i \u0111\u1ed5i t\u00ean: ") + $opDetail }
                        }
                        Write-AppLog $acc $rMsg
                    }
                    $anyChanged = $true
                    break
                }
                '^CITY_EDIT_(OK|SLOT_EMPTY|UI_OPENED)$' {
                    Remove-AccountOpFilesSafe $saveDir @("autocity_edit.on", "autocity_edit_cfg.txt")
                    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                        $cMsg = switch ($opCode) {
                            "CITY_EDIT_SLOT_EMPTY" { (U "[Bi\u00ean t\u1eadp TP] Slot #") + $opDetail + (U " ch\u01b0a c\u00f3 b\u1ed1 c\u1ee5c h\u1ee3p l\u1ec7 \u0111\u01b0\u1ee3c l\u01b0u.") }
                            "CITY_EDIT_UI_OPENED"  { U "[Bi\u00ean t\u1eadp TP] \u0110\u00e3 m\u1edf giao di\u1ec7n Bi\u00ean t\u1eadp Th\u00e0nh ph\u1ed1 trong Game." }
                            default                { (U "[Bi\u00ean t\u1eadp TP] Ho\u00e0n t\u1ea5t [") + $opDetail + "] (" + $opStatus + (U " c\u00f4ng tr\u00ecnh).") }
                        }
                        Write-AppLog $acc $cMsg
                    }
                    $anyChanged = $true
                    break
                }
                '^BIRTHDAY_GIFT_OK$' {
                    Remove-AccountOpFilesSafe $saveDir @("autobirthday_gift.on", "autobirthday_gift_cfg.txt")
                    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                        Write-AppLog $acc ((U "[Qu\u00e0 sinh nh\u1eadt] \u0110\u00e3 nh\u1eadn qu\u00e0 mi\u1ec5n ph\u00ed [") + $opDetail + "] (SL: " + $opStatus + ").")
                    }
                    $anyChanged = $true
                    break
                }
                '^BIRTHDAY_CDKEY_(OK|ERR)$' {
                    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                        $kMsg = if ($opCode -eq "BIRTHDAY_CDKEY_OK") {
                            (U "[Qu\u00e0 sinh nh\u1eadt] \u0110\u1ed5i Giftcode th\u00e0nh c\u00f4ng: ") + $opDetail
                        } else {
                            (U "[Qu\u00e0 sinh nh\u1eadt] \u0110\u1ed5i Giftcode th\u1ea5t b\u1ea1i: ") + $opDetail
                        }
                        Write-AppLog $acc $kMsg
                    }
                    $anyChanged = $true
                    break
                }
            }
        }

        # Fallback CEF window detection while running with pending bind/password flags
        if ($running.ContainsKey($acc)) {
            $bindOnPath = Join-Path $saveDir "autobind_mail.on"
            $pwdOnPath = Join-Path $saveDir "autoset_pwd.on"
            if ([System.IO.File]::Exists($bindOnPath) -or [System.IO.File]::Exists($pwdOnPath)) {
                $cefHwndLive = Find-BoxLimpcBrowserCefHwnd $acc ([IntPtr]$running[$acc].Handle)
                if ($cefHwndLive -ne [IntPtr]::Zero) {
                    if ([System.IO.File]::Exists($bindOnPath)) {
                        if (Invoke-AssistAccountCefWindowFill $acc "BIND_MAIL" "") {
                            $anyChanged = $true
                        }
                    }
                    if ([System.IO.File]::Exists($pwdOnPath)) {
                        if (Invoke-AssistAccountCefWindowFill $acc "SET_ACC_PWD" "") {
                            $anyChanged = $true
                        }
                    }
                }
            }
        }
    }

    return [bool]$anyChanged
}
