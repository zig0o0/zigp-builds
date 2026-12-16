# ==============================================================================
# UI 06: 3-MODE BATCH ORCHESTRATOR & REAL-TIME LOG POLLER
# ==============================================================================
# EXECUTION MODES:
#   Mode 0: Mo lan luot (Mo lo N Box -> chay trong T phut -> tat toan bo lo -> chuyen lo N Box tiep theo -> het danh sach quay lai Box 1)
#   Mode 1: Mo Toan bo  (Mo cung luc toan bo Box da chon -> chay trong T phut -> tat toan bo & lap vong moi)
#   Mode 2: Mo giu      (Mo cac Box da chon va giu nguyen cua so, khong tu dong tat)
# ==============================================================================
$script:Orch = @{
    Active               = $false
    Mode                 = 0
    BatchSize            = 10
    HoldSec              = 0
    Queue                = @()
    BaseQueue            = @()
    RotateChars          = $false
    CharPass             = 1
    CycleNum             = 1
    BatchStartIdx        = 0
    NextQueueIdx         = 0
    CompletedInCycle     = 0
    BatchNum             = 1
    TotalBatches         = 1
    Phase                = "IDLE"
    CurrentBatch         = @()
    LaunchCursor         = 0
    BatchRunStartUtc     = [DateTime]::MinValue
    ActiveBoxes          = @{}
    KeepBoxes            = @()
    NextLaunchAllowedUtc = [DateTime]::MinValue
    CooldownUntilUtc     = [DateTime]::MinValue
    BusyTick             = $false
    OnboardingOneShot    = $false
}

$script:PureManualLaunchingBox = ""
$script:PureManualReloadingBox = ""

function Test-AnyGameplayBotsChecked {
    return [bool](
        ($chkExploreFogCave -and $chkExploreFogCave.Checked) -or
        ($chkAutoFarm -and $chkAutoFarm.Checked) -or
        ($chkAutoBarb -and $chkAutoBarb.Checked) -or
        ($chkAutoTrain -and $chkAutoTrain.Checked) -or
        ($chkAutoBuild -and $chkAutoBuild.Checked) -or
        ($chkAutoResearch -and $chkAutoResearch.Checked) -or
        ($chkAutoAllianceBuild -and $chkAutoAllianceBuild.Checked) -or
        ($chkAutoCommander -and $chkAutoCommander.Checked) -or
        ($chkAutoRift -and $chkAutoRift.Checked) -or
        ($chkAutoAlliance -and $chkAutoAlliance.Checked) -or
        ($chkAutoClan -and $chkAutoClan.Checked) -or
        ($chkAutoMarket -and $chkAutoMarket.Checked) -or
        ($chkAutoUse -and $chkAutoUse.Checked) -or
        ($chkAutoEvent -and $chkAutoEvent.Checked)
    )
}

$script:AuthLifecycleCache = @{}

function Get-BoxAuthLifecycleState([string]$accName) {
    $nowAuthUtc = [DateTime]::UtcNow
    if ($accName -and $script:AuthLifecycleCache.ContainsKey($accName)) {
        $acHit = $script:AuthLifecycleCache[$accName]
        if (($nowAuthUtc - $acHit.At).TotalMilliseconds -lt 950) {
            return $acHit.Val
        }
    }
    $meta = Get-AccountMeta
    $entry = Ensure-AccountMetaEntry $meta $accName
    $isGuest = if (Get-Command Test-IsBoxGuestAutoAccount -ErrorAction SilentlyContinue) {
        Test-IsBoxGuestAutoAccount $entry
    } else {
        ([string]$entry.OnboardingMode -ne "EXISTING") -and ([string]::IsNullOrWhiteSpace([string]$entry.Username) -or [string]::IsNullOrWhiteSpace([string]$entry.Password))
    }
    $sdkSt = $null
    try { $sdkSt = Get-BoxCurrentLimpcState $accName } catch {}

    $loginSt = if ($entry.LoginStatus) { ([string]$entry.LoginStatus).Trim().ToUpperInvariant() } else { "" }
    $loginReason = if ($entry.LoginStatusReason) { ([string]$entry.LoginStatusReason).Trim() } else { "" }
    $hasMatchingTok = if ($isGuest) {
        [bool](Test-BoxHasSavedLimpcToken $accName)
    } else {
        [bool](Test-BoxHasSavedLimpcToken $accName ([string]$entry.Username))
    }
    $sdkClosedOrDone = ($null -ne $sdkSt) -and [bool]$sdkSt.LoginSucceeded

    if ((-not $isGuest) -and $null -ne $sdkSt) {
        if ($sdkSt.HasCaptcha) {
            if ($loginSt -ne "FAILED" -and (Get-Command Update-BoxLoginStatus -ErrorAction SilentlyContinue)) {
                [void](Update-BoxLoginStatus $accName "FAILED" "CAPTCHA" $true)
                $loginSt = "FAILED"
                $loginReason = "CAPTCHA"
            }
        }
        elseif ($sdkSt.AuthErrorCode) {
            $errC = [string]$sdkSt.AuthErrorCode
            if ($loginSt -ne "FAILED" -and (Get-Command Update-BoxLoginStatus -ErrorAction SilentlyContinue)) {
                [void](Update-BoxLoginStatus $accName "FAILED" $errC $true)
                $loginSt = "FAILED"
                $loginReason = $errC
            }
        }
        elseif ($sdkSt.NeedsManualAuth) {
            $manK = if ($sdkSt.ManualAuthKind) { [string]$sdkSt.ManualAuthKind } else { "2FA_CODE" }
            if ($loginSt -ne "FAILED" -and (Get-Command Update-BoxLoginStatus -ErrorAction SilentlyContinue)) {
                [void](Update-BoxLoginStatus $accName "FAILED" $manK $true)
                $loginSt = "FAILED"
                $loginReason = $manK
            }
        }
        elseif ($sdkClosedOrDone -and ($hasMatchingTok -or $sdkSt.LoginSucceeded) -and ($loginSt -notin @("LOGGED_IN", "FAILED") -or ($loginSt -eq "FAILED" -and $loginReason -match '^(CAPTCHA|11027|2FA|2FA_CODE|PHONE_VERIFY|MANUAL_VERIFY)$'))) {
            if ($entry.Username -and (-not $entry.BoundUsername)) {
                $entry.BoundUsername = [string]$entry.Username
                $meta[$accName] = $entry
                Save-AccountMeta $meta
            }
            if (Get-Command Update-BoxLoginStatus -ErrorAction SilentlyContinue) {
                [void](Update-BoxLoginStatus $accName "LOGGED_IN" "" $true)
                $loginSt = "LOGGED_IN"
                $loginReason = ""
            }
            try { [void](Lock-BoxImmediateSessionBackup $accName) } catch {}
        }
    }

    $isManualAuth = ($null -ne $sdkSt -and ($sdkSt.HasCaptcha -or $sdkSt.NeedsManualAuth)) -or ($loginSt -eq "FAILED" -and ($loginReason -match '^(CAPTCHA|11027|2FA|2FA_CODE|PHONE_VERIFY|MANUAL_VERIFY)$'))
    $isFailed     = (-not $isManualAuth) -and (($loginSt -eq "FAILED") -or ($null -ne $sdkSt -and (-not [string]::IsNullOrWhiteSpace([string]$sdkSt.AuthErrorCode))))
    $isLoginDone  = ($loginSt -eq "LOGGED_IN") -or ($sdkClosedOrDone -and (-not $isFailed) -and ($isGuest -or $hasMatchingTok))

    $authOut = @{
        Entry        = $entry
        IsGuest      = $isGuest
        SdkState     = $sdkSt
        LoginStatus  = $loginSt
        IsFailed     = $isFailed
        FailReason   = if ($sdkSt -and $sdkSt.AuthErrorCode) { [string]$sdkSt.AuthErrorCode } elseif ($sdkSt -and $sdkSt.HasCaptcha) { "CAPTCHA" } else { $loginReason }
        IsManualAuth = $isManualAuth
        ManualKind   = if ($sdkSt -and $sdkSt.ManualAuthKind) { [string]$sdkSt.ManualAuthKind } else { $loginReason }
        IsLoginDone  = $isLoginDone
        HasToken     = $hasMatchingTok
    }
    if ($accName) {
        $script:AuthLifecycleCache[$accName] = @{ At = $nowAuthUtc; Val = $authOut }
    }
    return $authOut
}

function Get-SelectedHoldSeconds {
    $idx = 0
    try { $idx = [int]$cmbHoldTime.SelectedIndex } catch { $idx = 0 }
    switch ($idx) {
        0 { return 0 }      # Xong NV tu tat (Smart Auto-Completion)
        1 { return 120 }    # 2 phut
        2 { return 180 }    # 3 phut
        3 { return 300 }    # 5 phut
        4 { return 600 }    # 10 phut
        5 { return 900 }    # 15 phut
        6 { return 1800 }   # 30 phut
        7 { return 3600 }   # 60 phut
        default { return 0 }
    }
}

function Get-SelectedBatchSize([int]$totalBoxes) {
    $val = 10
    try { $val = [int]$numBatchSize.Value } catch { $val = 10 }
    if ($val -lt 1) { $val = 1 }
    if ($val -gt 50) { $val = 50 }
    $safeCap = Get-SafeMaxConcurrentBoxes
    if ($val -gt $safeCap) { $val = $safeCap }
    if ($totalBoxes -gt 0) {
        return [Math]::Max(1, [Math]::Min($totalBoxes, $val))
    }
    return $val
}

function Format-CountdownMMSS([double]$sec) {
    $s = [Math]::Max(0, [int][Math]::Ceiling($sec))
    $m = [Math]::Floor($s / 60)
    $r = $s % 60
    return ("{0:00}:{1:00}" -f [int]$m, [int]$r)
}

function Get-TargetBoxQueueForAuto([bool]$preferAllBoxes = $true) {
    $meta = Get-AccountMeta
    $selList = @()
    foreach ($r in $dgvBox.SelectedRows) {
        $bn = [string]$r.Cells["BoxName"].Value
        if ($bn) { $selList += $bn }
    }
    if ((-not $preferAllBoxes) -and $selList.Count -gt 0) {
        $filteredSel = @($selList | Where-Object { (Ensure-AccountMetaEntry $meta $_).NoRun -ne $true })
        return @($filteredSel | Sort-Object { if ($_ -match '(\d+)$') { [int]$matches[1] } else { 9999 } })
    }
    if ($selList.Count -gt 1 -and (-not $chkAutoSelectAll.Checked)) {
        $filteredSel = @($selList | Where-Object { (Ensure-AccountMetaEntry $meta $_).NoRun -ne $true })
        return @($filteredSel | Sort-Object { if ($_ -match '(\d+)$') { [int]$matches[1] } else { 9999 } })
    }
    $allDirs = @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name } | Where-Object {
            (Ensure-AccountMetaEntry $meta $_).NoRun -ne $true
        } | Sort-Object {
            if ($_ -match '(\d+)$') { [int]$matches[1] } else { 9999 }
        })
    return $allDirs
}

function Stop-Orchestrator([bool]$silent = $false) {
    $wasActive = $script:Orch.Active
    $script:Orch.Active = $false
    $script:Orch.BusyTick = $false
    $script:Orch.OnboardingOneShot = $false
    $script:Orch.Phase = "IDLE"
    $script:Orch.CurrentBatch = @()
    $script:Orch.KeepBoxes = @()
    $script:Orch.ActiveBoxes = @{}
    if ($cycleTimer) { $cycleTimer.Stop() }
    $lblCycleStatus.ForeColor = $script:UiTextMuted
    $lblCycleStatus.Text = U "Tr\u1ea1ng th\u00e1i: \u0110ang ch\u1edd l\u1ec7nh"
    $running = Get-RunningAccountProcesses
    $btnStartBox.BackColor = $script:UiPrimaryBlue
    $btnStartBox.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(59, 130, 246)
    $btnStartBox.Text = (U "B\u1eaft \u0110\u1ea7u (") + $running.Count + (U " m\u1edf)")
    if ($wasActive -and (-not $silent)) {
        Write-AppLog "AUTO_MODE" (U "\u0110\u00e3 t\u1ea1m d\u1eebng b\u1ed9 \u0111i\u1ec1u ph\u1ed1i v\u1eadn h\u00e0nh.")
    }
}

function Enable-BoxActiveFeaturesOnAttach([string]$acc) {
    if (-not $acc) { return }
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $acc)) {
        return
    }
    Sync-BoxAllAutomationFlags $acc $null $false $false
}

function Invoke-BoxAutomationSteps([string]$acc, [bool]$forceImmediate = $false) {
    if (-not $acc) { return }
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $acc)) {
        return
    }
    $metaPauseChk = Get-AccountMeta
    $enPauseChk = Ensure-AccountMetaEntry $metaPauseChk $acc
    if ($enPauseChk.TasksPaused -eq $true -or [System.IO.File]::Exists((Join-Path $AccountsRoot "$acc\save\pause_tasks.on"))) {
        return
    }
    $st = Get-ActiveAutomationFeatureState
    if (-not $forceImmediate) {
        Invoke-AutoTutorialStepForBox $acc
    }
    if ($st.Fog -or $st.Cave) {
        if (Get-Command Invoke-ScoutFogCaveStepForBox -ErrorAction SilentlyContinue) {
            Invoke-ScoutFogCaveStepForBox $acc $forceImmediate
        } else {
            if ($st.Fog)  { Invoke-ScoutFogStepForBox $acc $forceImmediate }
            if ($st.Cave) { Invoke-ExploreCaveStepForBox $acc $forceImmediate }
        }
    }
    if ($st.Farm -or $st.Harvest) {
        if ($st.Farm -and (Get-Command Sync-AutoFarmPeerClaimsFiles -ErrorAction SilentlyContinue)) {
            Sync-AutoFarmPeerClaimsFiles
        }
        if (Get-Command Invoke-AutoFarmHarvestStepForBox -ErrorAction SilentlyContinue) {
            Invoke-AutoFarmHarvestStepForBox $acc $forceImmediate
        } else {
            if ($st.Farm)    { Invoke-AutoFarmStepForBox $acc $forceImmediate }
            if ($st.Harvest) { Invoke-AutoHarvestStepForBox $acc $forceImmediate }
        }
    }
    if ($st.Barb)      { Invoke-AutoBarbStepForBox $acc $forceImmediate }
    if ($st.Train)     { Invoke-AutoTrainStepForBox $acc $forceImmediate }
    if ($st.Build)     { Invoke-AutoBuildStepForBox $acc $forceImmediate }
    if ($st.Research)  { Invoke-AutoResearchStepForBox $acc $forceImmediate }
    if ($st.Commander) { Invoke-AutoCommanderStepForBox $acc $forceImmediate }
    if ($st.Rift)      { Invoke-AutoRiftStepForBox $acc $forceImmediate }
    if ($st.Gift -or $st.Use) {
        if (Get-Command Invoke-AutoGiftUseStepForBox -ErrorAction SilentlyContinue) {
            Invoke-AutoGiftUseStepForBox $acc $forceImmediate
        } else {
            if ($st.Gift) { Invoke-AutoGiftStepForBox $acc $forceImmediate }
            if ($st.Use)  { Invoke-AutoUseStepForBox $acc $forceImmediate }
        }
    }
    if ($st.Alliance)      { Invoke-AutoAllianceStepForBox $acc $forceImmediate }
    if ($st.AllianceBuild) { Invoke-AutoAllianceBuildStepForBox $acc $forceImmediate }
    if ($st.Clan)          { Invoke-AutoClanStepForBox $acc $forceImmediate }
    if ($st.Market)    { Invoke-AutoMarketStepForBox $acc $forceImmediate }
    if ($st.Event)     { Invoke-AutoEventStepForBox $acc $forceImmediate }
}

function Invoke-BoxInitialStepsOnEnter([string]$acc) {
    Invoke-BoxAutomationSteps $acc $true
}

function Get-Pass2EligibleRotationQueue([string[]]$baseBoxes) {
    $p2 = @()
    $skipped = @()
    foreach ($bn in @($baseBoxes)) {
        if (-not $bn) { continue }
        if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($bn) }
        $pl = Get-BoxCharacterRotationPlan $bn
        if ($pl -and $pl.HasMultiRotation -and $null -ne $pl.SecondaryChar) {
            $p2 += $bn
        } else {
            $skipped += $bn
        }
    }
    return @{ Queue = $p2; Skipped = $skipped }
}

function Select-NextOrchestratorBatch {
    $q = @($script:Orch.Queue)
    if ($q.Count -eq 0) { return }

    if ($script:Orch.BatchStartIdx -ge $q.Count) {
        $baseQ = if ($script:Orch.BaseQueue -and $script:Orch.BaseQueue.Count -gt 0) { @($script:Orch.BaseQueue) } else { $q }
        $script:Orch.CharPass = 1
        $script:Orch.Queue = $baseQ
        $q = $baseQ
        $script:Orch.BatchStartIdx = 0
        $script:Orch.CycleNum++
        $script:Orch.BatchNum = 1
        Write-AppLog "AUTO_MODE" ((U "Ho\u00e0n t\u1ea5t to\u00e0n b\u1ed9 danh s\u00e1ch -> B\u1eaft \u0111\u1ea7u l\u1ea1i V\u00f2ng #") + $script:Orch.CycleNum + (U " t\u1eeb ") + $q[0] + "!")
    }

    $effSz = if ($script:Orch.Mode -eq 1) { [Math]::Min($q.Count, (Get-SafeMaxConcurrentBoxes)) } else { Get-SelectedBatchSize $q.Count }
    $script:Orch.BatchSize = $effSz
    $script:Orch.TotalBatches = [Math]::Max(1, [int][Math]::Ceiling($q.Count / [double]$effSz))
    $script:Orch.BatchNum = [int][Math]::Floor($script:Orch.BatchStartIdx / [double]$effSz) + 1

    $endIdx = [Math]::Min($q.Count - 1, $script:Orch.BatchStartIdx + $effSz - 1)
    $slice = @()
    for ($i = $script:Orch.BatchStartIdx; $i -le $endIdx; $i++) {
        $slice += $q[$i]
    }
    $script:Orch.CurrentBatch = $slice
    $script:Orch.LaunchCursor = 0
    $script:Orch.ActiveBoxes = @{}
    $script:Orch.BatchRunStartUtc = [DateTime]::MinValue
    $script:Orch.NextLaunchAllowedUtc = [DateTime]::MinValue
    $script:Orch.Phase = "LAUNCHING"

    $modeTag = if ($script:Orch.Mode -eq 0) { U "M\u1edf l\u1ea7n l\u01b0\u1ee3t" } else { U "M\u1edf To\u00e0n b\u1ed9" }
    Write-AppLog "AUTO_MODE" ("[$modeTag - V#" + $script:Orch.CycleNum + (U " | L\u00f4 ") + $script:Orch.BatchNum + "/" + $script:Orch.TotalBatches + "] " + ($slice -join ", "))
}

$script:StaggerLaunchQueue   = $null
$script:StaggerLaunchTimer   = $null
$script:ReloadQueueTimer     = $null
$script:PendingPrecheckByToken = @{}

function Invoke-ZigpPrecheckCallbackByToken {
    param(
        [string]$TokenId,
        $AllRes
    )
    $pst = $null
    if ($TokenId -and $script:PendingPrecheckByToken.ContainsKey($TokenId)) {
        $pst = $script:PendingPrecheckByToken[$TokenId]
        [void]$script:PendingPrecheckByToken.Remove($TokenId)
    }
    if (-not $pst) { return }
    if ($AllRes) {
        if (-not $script:ProxyHealthCache) { $script:ProxyHealthCache = @{} }
        $tsNow = [DateTime]::UtcNow
        foreach ($r in @($AllRes)) {
            if ($null -eq $r -or (-not $r.AccName)) { continue }
            $rKey = if ($pst.RawByAcc.ContainsKey([string]$r.AccName)) { $pst.RawByAcc[[string]$r.AccName] } else { "" }
            if ($rKey) {
                $script:ProxyHealthCache[$rKey] = @{
                    At     = $tsNow
                    Result = @{
                        Ok      = [bool]$r.Ok
                        Mode    = "PROXY"
                        Scheme  = [string]$r.DetectedSc
                        ExitIp  = [string]$r.ExitIp
                        Message = [string]$r.Message
                    }
                }
            }
        }
    }
    if (Test-Path function:Ensure-BatchProxiesReadyAndSynced) {
        $batchPxRes = Ensure-BatchProxiesReadyAndSynced $pst.Boxes
        if ($batchPxRes -and $batchPxRes.ActiveCount -gt 0 -and (-not $batchPxRes.Ok)) {
            $pxWarnMsg = if ($batchPxRes.SyncMessage) { [string]$batchPxRes.SyncMessage } else { (U "Ch\u01b0a th\u1ec3 \u0111\u1ed3ng b\u1ed9 ProxiFyre cho l\u00f4 Box.") }
            Write-AppLog "PROXY" ((U "\u26a0 C\u1ea3nh b\u00e1o Proxy: ") + $pxWarnMsg)
        }
    }
    if ($null -ne $pst.OnReady) {
        if ($null -ne $pst.CallbackArg) { & $pst.OnReady $pst.CallbackArg } else { & $pst.OnReady }
    }
}

function Start-BatchProxiesPrecheckThenContinue {
    param(
        [string[]]$TargetBoxes,
        [scriptblock]$OnReady,
        [object]$CallbackArg = $null
    )
    if ($null -eq $OnReady) { return }
    $boxes = @($TargetBoxes | Where-Object { $_ -and $_.Trim() } | Select-Object -Unique)
    if ($boxes.Count -eq 0) {
        if ($null -ne $CallbackArg) { & $OnReady $CallbackArg } else { & $OnReady }
        return
    }
    $shouldSync = (Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)
    if ($shouldSync -or ($env:ZIGP_TEST_MODE -eq "1" -and (-not $script:EnableProxyLogicInTestMode)) -or (-not (Test-Path function:Test-AllBoxesProxyParallel))) {
        if (Test-Path function:Ensure-BatchProxiesReadyAndSynced) {
            $batchPxRes = Ensure-BatchProxiesReadyAndSynced $boxes
            if ($batchPxRes -and $batchPxRes.ActiveCount -gt 0 -and (-not $batchPxRes.Ok)) {
                $pxWarnMsg = if ($batchPxRes.SyncMessage) { [string]$batchPxRes.SyncMessage } else { (U "Ch\u01b0a th\u1ec3 \u0111\u1ed3ng b\u1ed9 ProxiFyre cho l\u00f4 Box.") }
                Write-AppLog "PROXY" ((U "\u26a0 C\u1ea3nh b\u00e1o Proxy: ") + $pxWarnMsg)
            }
        }
        if ($null -ne $CallbackArg) { & $OnReady $CallbackArg } else { & $OnReady }
        return
    }

    $meta = Get-AccountMeta
    $probeItems = @()
    $rawByAcc = @{}
    $nowP = [DateTime]::UtcNow
    foreach ($bn in $boxes) {
        $en = Ensure-AccountMetaEntry $meta $bn
        if (-not $en.Proxy) { continue }
        $sp = Parse-BoxProxySpec ([string]$en.Proxy)
        if ($sp.Mode -ne "PROXY") { continue }
        $hpKey = "$($sp.Host):$($sp.Port)"
        if ((Test-Path function:Test-IsProxyEndpointQuarantined) -and (Test-IsProxyEndpointQuarantined $hpKey)) { continue }
        $needProbe = $true
        if ($script:ProxyHealthCache -and $script:ProxyHealthCache.ContainsKey($sp.Raw)) {
            $ce = $script:ProxyHealthCache[$sp.Raw]
            $effTtl = if ($ce.Result -and (-not $ce.Result.Ok)) { 45 } else { 180 }
            if (($nowP - $ce.At).TotalSeconds -lt $effTtl) { $needProbe = $false }
        }
        if ($needProbe) {
            $probeItems += @{ AccName = $bn; Proxy = [string]$en.Proxy }
            $rawByAcc[$bn] = $sp.Raw
        }
    }

    if ($probeItems.Count -eq 0) {
        if (Test-Path function:Ensure-BatchProxiesReadyAndSynced) {
            $batchPxRes = Ensure-BatchProxiesReadyAndSynced $boxes
            if ($batchPxRes -and $batchPxRes.ActiveCount -gt 0 -and (-not $batchPxRes.Ok)) {
                $pxWarnMsg = if ($batchPxRes.SyncMessage) { [string]$batchPxRes.SyncMessage } else { (U "Ch\u01b0a th\u1ec3 \u0111\u1ed3ng b\u1ed9 ProxiFyre cho l\u00f4 Box.") }
                Write-AppLog "PROXY" ((U "\u26a0 C\u1ea3nh b\u00e1o Proxy: ") + $pxWarnMsg)
            }
        }
        if ($null -ne $CallbackArg) { & $OnReady $CallbackArg } else { & $OnReady }
        return
    }

    if ($script:PendingPrecheckByToken.Count -gt 32) {
        $cutoffPre = [DateTime]::UtcNow.AddMinutes(-5)
        foreach ($pk in @($script:PendingPrecheckByToken.Keys)) {
            $pe = $script:PendingPrecheckByToken[$pk]
            if (-not $pe -or (-not $pe.CreatedUtc) -or $pe.CreatedUtc -lt $cutoffPre) {
                [void]$script:PendingPrecheckByToken.Remove($pk)
            }
        }
    }
    $reqId = "PreLaunchProxyCheck_" + [Guid]::NewGuid().ToString("N")
    $script:PendingPrecheckByToken[$reqId] = @{
        Boxes       = $boxes
        RawByAcc    = $rawByAcc
        OnReady     = $OnReady
        CallbackArg = $CallbackArg
        CreatedUtc  = [DateTime]::UtcNow
    }
    $onProbeDone = [scriptblock]::Create("param(`$allRes) Invoke-ZigpPrecheckCallbackByToken '$reqId' `$allRes")

    [void](Test-AllBoxesProxyParallel -boxItems $probeItems -onComplete $onProbeDone -control $form -Async -TaskKey $reqId)
}

function Start-SelectedBoxesStaggered([string[]]$targetBoxes) {
    $targets = @($targetBoxes | Where-Object { $_ -and $_.Trim() } | Select-Object -Unique)
    if ($targets.Count -eq 0) { return }

    $runNow = Get-RunningAccountProcesses $true
    $toLaunch = @($targets | Where-Object { -not $runNow.ContainsKey($_) })
    if ($toLaunch.Count -eq 0) { return }

    $launchOneBox = {
        param([string]$bn, $metaMap)
        if (-not $bn) { return }
        $en = Ensure-AccountMetaEntry $metaMap $bn
        $isPureBox = (Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $bn)
        if ($isPureBox) {
            if (Get-Command Disable-BoxAllPureManualAutomationFlags -ErrorAction SilentlyContinue) {
                Disable-BoxAllPureManualAutomationFlags $bn
            }
        } else {
            if (Get-Command Sync-BoxAllAutomationFlags -ErrorAction SilentlyContinue) {
                Sync-BoxAllAutomationFlags $bn
            }
        }
        if ($en.TasksPaused -eq $true -and (Get-Command Sync-BoxTasksPausedFlag -ErrorAction SilentlyContinue)) {
            [void](Sync-BoxTasksPausedFlag $bn $true)
        }
        $script:PureManualLaunchingBox = $bn
        try {
            Launch-AccountBox $bn
        } finally {
            $script:PureManualLaunchingBox = ""
        }
    }

    $shouldSync = (Get-Command Test-ZigpShouldRunSync -ErrorAction SilentlyContinue) -and (Test-ZigpShouldRunSync)
    if ($shouldSync) {
        if (Get-Command Ensure-BatchProxiesReadyAndSynced -ErrorAction SilentlyContinue) {
            $batchPxRes = Ensure-BatchProxiesReadyAndSynced $toLaunch
            if ($batchPxRes -and $batchPxRes.ActiveCount -gt 0 -and (-not $batchPxRes.Ok)) {
                $pxWarnMsg = if ($batchPxRes.SyncMessage) { [string]$batchPxRes.SyncMessage } else { (U "Ch\u01b0a th\u1ec3 \u0111\u1ed3ng b\u1ed9 ProxiFyre cho l\u00f4 Box.") }
                Write-AppLog "PROXY" ((U "\u26a0 C\u1ea3nh b\u00e1o Proxy: ") + $pxWarnMsg)
            }
        }
        $meta = Get-AccountMeta
        foreach ($bn in $toLaunch) {
            & $launchOneBox $bn $meta
        }
        Write-AppLog "LAUNCH" ((U "\u0110\u00e3 m\u1edf tu\u1ea7n t\u1ef1 ") + $toLaunch.Count + " Box: " + ($toLaunch -join ", "))
        return
    }

    $staggerArg = @{ ToLaunch = $toLaunch; LaunchFn = $launchOneBox }
    Start-BatchProxiesPrecheckThenContinue -TargetBoxes $toLaunch -CallbackArg $staggerArg -OnReady {
        param($stArg)
        $toLaunchList = @($stArg.ToLaunch)
        $launchFn = $stArg.LaunchFn
        $meta = Get-AccountMeta
        if ($toLaunchList.Count -eq 1) {
            & $launchFn $toLaunchList[0] $meta
            Write-AppLog "LAUNCH" ((U "\u0110\u00e3 m\u1edf ") + $toLaunchList[0] + ".")
            Refresh-AllBoxesGrid
            return
        }

        if ($null -eq $script:StaggerLaunchQueue) {
            $script:StaggerLaunchQueue = New-Object System.Collections.Queue
        }
        $alreadyQueued = @{}
        foreach ($qExist in $script:StaggerLaunchQueue) {
            if ($qExist) { $alreadyQueued[[string]$qExist] = $true }
        }
        foreach ($bn in $toLaunchList) {
            if ($bn -and (-not $alreadyQueued.ContainsKey($bn))) {
                $script:StaggerLaunchQueue.Enqueue($bn)
                $alreadyQueued[$bn] = $true
            }
        }

        # Launch first box immediately, then drain remaining boxes via non-blocking 250ms timer
        if ($script:StaggerLaunchQueue.Count -gt 0) {
            $firstBn = [string]$script:StaggerLaunchQueue.Dequeue()
            & $launchFn $firstBn $meta
        }
        Write-AppLog "LAUNCH" ((U "\u0110ang m\u1edf tu\u1ea7n t\u1ef1 (non-blocking) ") + $toLaunchList.Count + " Box: " + ($toLaunchList -join ", "))
        Refresh-AllBoxesGrid

        if ($script:StaggerLaunchQueue.Count -gt 0) {
            if ($null -eq $script:StaggerLaunchTimer) {
                $script:StaggerLaunchTimer = New-Object System.Windows.Forms.Timer
                $script:StaggerLaunchTimer.Interval = 250
                $script:StaggerLaunchTimer.Add_Tick({
                    $nextBn = ""
                    try {
                        if ($null -eq $script:StaggerLaunchQueue -or $script:StaggerLaunchQueue.Count -eq 0) {
                            $script:StaggerLaunchTimer.Stop()
                            Refresh-AllBoxesGrid
                            return
                        }
                        $nextBn = [string]$script:StaggerLaunchQueue.Dequeue()
                        $mNow = Get-AccountMeta
                        $enNow = Ensure-AccountMetaEntry $mNow $nextBn
                        $isPureN = (Test-Path function:Test-IsBoxPureManualMode) -and (Test-IsBoxPureManualMode $nextBn)
                        if ($isPureN) {
                            if (Test-Path function:Disable-BoxAllPureManualAutomationFlags) {
                                Disable-BoxAllPureManualAutomationFlags $nextBn
                            }
                        } else {
                            if (Test-Path function:Sync-BoxAllAutomationFlags) {
                                Sync-BoxAllAutomationFlags $nextBn
                            }
                        }
                        if ($enNow.TasksPaused -eq $true -and (Test-Path function:Sync-BoxTasksPausedFlag)) {
                            [void](Sync-BoxTasksPausedFlag $nextBn $true)
                        }
                        $script:PureManualLaunchingBox = $nextBn
                        try { Launch-AccountBox $nextBn } finally { $script:PureManualLaunchingBox = "" }
                    } catch {
                        if ($nextBn) {
                            Write-AppLog "LAUNCH" ("[$nextBn] Error: " + $_.Exception.Message)
                        }
                    } finally {
                        if ($null -eq $script:StaggerLaunchQueue -or $script:StaggerLaunchQueue.Count -eq 0) {
                            try { $script:StaggerLaunchTimer.Stop() } catch {}
                            Refresh-AllBoxesGrid
                        }
                    }
                })
            }
            if (-not $script:StaggerLaunchTimer.Enabled) {
                $script:StaggerLaunchTimer.Start()
            }
        }
    }
}

function Start-TargetBoxesOnboarding([string[]]$targetBoxes, [bool]$oneShotOnboarding = $false) {
    $targets = @($targetBoxes | Where-Object { $_ -and $_.Trim() })
    if ($targets.Count -eq 0) { return }

    Stop-Orchestrator $true
    $onbArg = @{ Targets = $targets; OneShot = $oneShotOnboarding }
    Start-BatchProxiesPrecheckThenContinue -TargetBoxes $targets -CallbackArg $onbArg -OnReady {
        param($ob)
        $targetsCap = @($ob.Targets)
        $oneShotCap = [bool]$ob.OneShot
        $batchSz = Get-SelectedBatchSize $targetsCap.Count
        $holdSec = Get-SelectedHoldSeconds
        $hasBots = Test-AnyGameplayBotsChecked
        $isOneShot = [bool]($oneShotCap -or (-not $hasBots))
        Sync-AllBoxesAutoRotateSave ([bool]((-not $isOneShot) -and $chkRotateChars -and $chkRotateChars.Checked))

        if ($targetsCap.Count -le $batchSz) {
            $script:Orch.Active = $true
            $script:Orch.Mode = 2
            $script:Orch.OnboardingOneShot = $isOneShot
            $script:Orch.KeepBoxes = $targetsCap
            $script:Orch.BaseQueue = $targetsCap
            $script:Orch.CharPass = 1
            $script:Orch.CurrentBatch = @()
            $script:Orch.ActiveBoxes = @{}
            $script:Orch.LaunchCursor = 0
            $script:Orch.NextLaunchAllowedUtc = [DateTime]::MinValue
            $script:Orch.Phase = "KEEP_ALIVE"
            $script:Orch.BusyTick = $false

            $btnStartBox.BackColor = [System.Drawing.Color]::FromArgb(30, 58, 118)
            $btnStartBox.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
            $btnStartBox.Text = U "T\u1ea1m d\u1eebng"
            $lblCycleStatus.ForeColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
            $lblCycleStatus.Text = (U "T\u1ef1 \u0111\u1ed9ng A->Z: \u0110ang m\u1edf & v\u00e0o ch\u01a1i ") + $targetsCap.Count + " Box m\u1edbi..."
            Write-AppLog "AUTO_MODE" ((U "Kh\u1edfi ch\u1ea1y A->Z (T\u1ef1 \u0110N + Ch\u1ecdn V\u0103n minh + V\u01b0\u1ee3t T\u00e2n th\u1ee7) cho ") + $targetsCap.Count + " Box: " + ($targetsCap -join ", "))
            $cycleTimer.Interval = 500
            $cycleTimer.Start()
            return
        }

        # Large batch (> batchSz): close unrelated running boxes and run safe staggered batches
        $firstEnd = [Math]::Min($targetsCap.Count - 1, $batchSz - 1)
        $firstSlice = @()
        for ($fi = 0; $fi -le $firstEnd; $fi++) { $firstSlice += $targetsCap[$fi] }
        $running = Get-RunningAccountProcesses $true
        foreach ($rk in @($running.Keys)) {
            if ($firstSlice -notcontains $rk) {
                if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $rk)) {
                    continue
                }
                if ((Get-Command Test-IsBoxAssignedToActiveOrder -ErrorAction SilentlyContinue) -and (Test-IsBoxAssignedToActiveOrder $rk)) {
                    continue
                }
                Stop-SingleAccountBox $rk $true
            }
        }
        $script:Orch.Active = $true
        $script:Orch.Mode = 0
        $script:Orch.OnboardingOneShot = $isOneShot
        $script:Orch.BatchSize = $batchSz
        $script:Orch.HoldSec = $holdSec
        $script:Orch.Queue = $targetsCap
        $script:Orch.BaseQueue = $targetsCap
        $script:Orch.CharPass = 1
        $script:Orch.CycleNum = 1
        $script:Orch.BatchStartIdx = 0
        $script:Orch.NextQueueIdx = 0
        $script:Orch.CompletedInCycle = 0
        $script:Orch.CurrentBatch = @()
        $script:Orch.ActiveBoxes = @{}
        $script:Orch.NextLaunchAllowedUtc = [DateTime]::MinValue
        $script:Orch.CooldownUntilUtc = [DateTime]::MinValue
        $script:Orch.Phase = "SMART_POOL"
        $script:Orch.BusyTick = $false

        $btnStartBox.BackColor = [System.Drawing.Color]::FromArgb(30, 58, 118)
        $btnStartBox.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
        $btnStartBox.Text = U "T\u1ea1m d\u1eebng"
        $lblCycleStatus.ForeColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
        $lblCycleStatus.Text = (U "T\u1ef1 \u0111\u1ed9ng A->Z (Xong t\u1ef1 chuy\u1ec3n) \u2022 0/") + $targetsCap.Count + " Box (" + $batchSz + " slot)..."
        $cycleTimer.Interval = 500
        $cycleTimer.Start()
    }
}

function Start-Orchestrator([int]$modeIdx) {
    $selRawCnt = if ($dgvBox -and $dgvBox.SelectedRows) { $dgvBox.SelectedRows.Count } else { 0 }
    $queue = if ($modeIdx -eq 1) { @(Get-TargetBoxQueueForAuto $false) } else { @(Get-TargetBoxQueueForAuto $true) }
    if ($queue.Count -eq 0 -and $modeIdx -eq 1 -and $selRawCnt -eq 0) {
        $queue = @(Get-TargetBoxQueueForAuto $true)
    }
    if ($queue.Count -eq 0) {
        $allBoxDirs = @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue)
        if ($allBoxDirs.Count -eq 0) {
            [System.Windows.Forms.MessageBox]::Show((U "Ch\u01b0a c\u00f3 Box n\u00e0o trong th\u01b0 m\u1ee5c Accounts!"), (U "Th\u00f4ng b\u00e1o"))
        } else {
            [System.Windows.Forms.MessageBox]::Show((U "T\u1ea5t c\u1ea3 c\u00e1c Box \u0111\u01b0\u1ee3c ch\u1ecdn (ho\u1eb7c to\u00e0n b\u1ed9 Box) \u0111ang \u1edf tr\u1ea1ng th\u00e1i [Kh\u00f4ng ch\u1ea1y]!"), (U "Th\u00f4ng b\u00e1o"))
        }
        return
    }

    if ($modeIdx -eq 1 -and $queue.Count -ge 8) {
        $warnAns = [System.Windows.Forms.MessageBox]::Show(
            (U "B\u1ea1n \u0111ang ch\u1ecdn [M\u1edf To\u00e0n b\u1ed9] c\u00f9ng l\u00fac ") + $queue.Count + (U " Box.`nCh\u1ebf \u0111\u1ed9 n\u00e0y kh\u00f4ng khuy\u1ebfn ngh\u1ecb cho PC c\u1ea5u h\u00ecnh y\u1ebfu.`n`nB\u1ea1n v\u1eabn mu\u1ed1n ti\u1ebfp t\u1ee5c m\u1edf to\u00e0n b\u1ed9?"),
            (U "C\u1ea3nh b\u00e1o M\u1edf To\u00e0n B\u1ed9"),
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        )
        if ($warnAns -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    }

    if (Get-Command Clear-BoxPureManualMode -ErrorAction SilentlyContinue) {
        foreach ($qAcc in $queue) {
            Clear-BoxPureManualMode $qAcc
        }
    }

    $holdSec = Get-SelectedHoldSeconds
    $batchSz = if ($modeIdx -eq 1) { [Math]::Min($queue.Count, (Get-SafeMaxConcurrentBoxes)) } else { Get-SelectedBatchSize $queue.Count }

    # Close any currently running box that is NOT in the first batch so every batch runs cleanly
    $firstEnd = [Math]::Min($queue.Count - 1, $batchSz - 1)
    $firstSlice = @()
    for ($fi = 0; $fi -le $firstEnd; $fi++) { $firstSlice += $queue[$fi] }
    $running = Get-RunningAccountProcesses $true
    foreach ($rk in @($running.Keys)) {
        if ($firstSlice -notcontains $rk) {
            if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $rk)) {
                continue
            }
            if ((Get-Command Test-IsBoxAssignedToActiveOrder -ErrorAction SilentlyContinue) -and (Test-IsBoxAssignedToActiveOrder $rk)) {
                continue
            }
            Stop-SingleAccountBox $rk $true
        }
    }
    $orchArg = @{ Queue = $queue; ModeIdx = $modeIdx; HoldSec = $holdSec; BatchSz = $batchSz }
    Start-BatchProxiesPrecheckThenContinue -TargetBoxes $queue -CallbackArg $orchArg -OnReady {
        param($oa)
        $queueCap = @($oa.Queue)
        $modeIdxCap = [int]$oa.ModeIdx
        $holdSecCap = [int]$oa.HoldSec
        $batchSzCap = [int]$oa.BatchSz
        $script:Orch.Active = $true
        $script:Orch.Mode = $modeIdxCap
        $script:Orch.OnboardingOneShot = $false
        $script:Orch.BatchSize = $batchSzCap
        $script:Orch.HoldSec = $holdSecCap
        $script:Orch.Queue = $queueCap
        $script:Orch.BaseQueue = $queueCap
        $script:Orch.RotateChars = [bool]($chkRotateChars -and $chkRotateChars.Checked)
        Sync-AllBoxesAutoRotateSave $script:Orch.RotateChars
        $script:Orch.CharPass = 1
        $script:Orch.CycleNum = 1
        $script:Orch.BatchStartIdx = 0
        $script:Orch.NextQueueIdx = 0
        $script:Orch.CompletedInCycle = 0
        $script:Orch.CurrentBatch = @()
        $script:Orch.ActiveBoxes = @{}
        $script:Orch.NextLaunchAllowedUtc = [DateTime]::MinValue
        $script:Orch.CooldownUntilUtc = [DateTime]::MinValue
        $script:Orch.Phase = "SMART_POOL"
        $script:Orch.BusyTick = $false

        $holdDesc = if ($holdSecCap -le 0) { U "Xong NV t\u1ef1 t\u1eaft" } else { ([int][Math]::Round($holdSecCap / 60.0)).ToString() + (U " ph\u00fat/Box") }
        $lblCycleStatus.ForeColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
        if ($modeIdxCap -eq 0) {
            $lblCycleStatus.Text = (U "M\u1edf l\u1ea7n l\u01b0\u1ee3t (") + $holdDesc + (U ") \u2022 V#1 | 0/") + $queueCap.Count + " Box (" + $batchSzCap + " slot)..."
            Write-AppLog "AUTO_MODE" ((U "B\u1eaft \u0111\u1ea7u [M\u1edf l\u1ea7n l\u01b0\u1ee3t - ") + $holdDesc + (U "] cho ") + $queueCap.Count + (U " Box (t\u1ed1i \u0111a ") + $batchSzCap + (U " Box song song)."))
        }
        else {
            $lblCycleStatus.Text = (U "M\u1edf To\u00e0n b\u1ed9 (") + $holdDesc + (U ") \u2022 V#1 | 0/") + $queueCap.Count + " Box..."
            Write-AppLog "AUTO_MODE" ((U "B\u1eaft \u0111\u1ea7u [M\u1edf To\u00e0n b\u1ed9 - ") + $holdDesc + (U "] cho ") + $queueCap.Count + " Box.")
        }

        $btnStartBox.BackColor = [System.Drawing.Color]::FromArgb(30, 58, 118)
        $btnStartBox.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
        $btnStartBox.Text = U "T\u1ea1m d\u1eebng"
        $cycleTimer.Interval = 500
        $cycleTimer.Start()
    }
}

$persistTopBarPrefs = {
    $script:SysOptConfig.RunModeIdx = [int]$cmbRunMode.SelectedIndex
    $script:SysOptConfig.BatchSize = [Math]::Max(1, [Math]::Min(50, [int]$numBatchSize.Value))
    $script:SysOptConfig.HoldTimeIdx = [Math]::Max(0, [Math]::Min(7, [int]$cmbHoldTime.SelectedIndex))
    $script:SysOptConfig.WinSizeIdx = [int]$cmbRunCfg.SelectedIndex
    Save-SystemOptConfigToDisk
}

$cmbRunMode.Add_SelectedIndexChanged({
        $idx = [int]$cmbRunMode.SelectedIndex
        $numBatchSize.Enabled = ($idx -eq 0)
        if ($cmbHoldTime) { $cmbHoldTime.Enabled = ($idx -ne 2) }
        & $persistTopBarPrefs
        if ($script:Orch.Active) {
            Stop-Orchestrator $true
            Write-AppLog "AUTO_MODE" ((U "\u0110\u00e3 chuy\u1ec3n Ch\u1ebf \u0111\u1ed9 sang [") + $cmbRunMode.Text + (U "] -> T\u1ea1m d\u1eebng v\u00f2ng c\u0169 & gi\u1eef nguy\u00ean c\u1eeda s\u1ed5 \u0111ang m\u1edf."))
        }
    })
$cmbHoldTime.Add_SelectedIndexChanged({
        & $persistTopBarPrefs
        $newHold = Get-SelectedHoldSeconds
        $script:Orch.HoldSec = $newHold
        if ($script:Orch.Active -and $script:Orch.Mode -ne 2) {
            $hDesc = if ($newHold -le 0) { U "Xong NV t\u1ef1 t\u1eaft" } else { ([int][Math]::Round($newHold / 60.0)).ToString() + (U " ph\u00fat/Box") }
            Write-AppLog "AUTO_MODE" ((U "\u0110\u00e3 chuy\u1ec3n ch\u1ebf \u0111\u1ed9 t\u1eaft Box sang [") + $hDesc + "].")
        }
    })
$numBatchSize.Add_ValueChanged({
        & $persistTopBarPrefs
        if ($script:Orch.Active -and $script:Orch.Mode -eq 0) {
            $script:Orch.BatchSize = Get-SelectedBatchSize $script:Orch.Queue.Count
        }
    })
$cmbRunCfg.Add_SelectedIndexChanged({
        & $persistTopBarPrefs
        $script:AutoArrangeSig = ""
        $script:AutoArrangeSettleLeft = 10
        $runNow = Get-RunningAccountProcesses $true
        if ($runNow -and $runNow.Count -gt 0) {
            Arrange-AllWindows $script:SysOptConfig.LayoutMode $false
        }
    })

function Invoke-BoxWatchdogMonitor {
    param(
        [string[]]$TargetBoxes,
        $RunningMap,
        [DateTime]$NowUtc
    )

    $enteredCnt = 0
    $restartedAny = $false
    foreach ($acc in $TargetBoxes) {
        if (-not $script:Orch.ActiveBoxes.ContainsKey($acc)) { continue }
        $bst = $script:Orch.ActiveBoxes[$acc]
        $authSt = Get-BoxAuthLifecycleState $acc

        if ($authSt.IsFailed) {
            $bst.PendingRestart = $false
            $bst.Failed = $true
            continue
        }

        # Pending delayed retry after consecutive failures
        if ($bst.PendingRestart -eq $true) {
            if ($RunningMap.ContainsKey($acc)) {
                $bst.PendingRestart = $false
                $bst.MissingTicks = 0
                continue
            }
            if ($NowUtc -ge $bst.NextRetryUtc -and $NowUtc -ge $script:Orch.NextLaunchAllowedUtc) {
                Launch-AccountBox $acc
                [void](Invoke-SystemOptimizationPass $false $false)
                $afterRetryUtc = [DateTime]::UtcNow
                $bst.PendingRestart = $false
                $bst.MissingTicks = 0
                $bst.LaunchUtc = $afterRetryUtc
                $bst.Entered = $false
                $bst.EnteredUtc = [DateTime]::MinValue
                $bst.WasRunning = $false
                $bst.LastLogUtc = $afterRetryUtc
                $script:Orch.NextLaunchAllowedUtc = $afterRetryUtc.AddSeconds(4.0)
                $restartedAny = $true
            }
            continue
        }

        $bootSec = ($NowUtc - $bst.LaunchUtc).TotalSeconds
        $isAlive = $RunningMap.ContainsKey($acc)

        # 1. Crash / Unexpected Exit Check (60s boot grace; require 2 consecutive missing ticks + live RefreshNowSync verification)
        $crashGraceSec = if ($bst.Entered) { 35 } else { 60 }
        if ($isAlive) {
            $bst.MissingTicks = 0
        }
        elseif ($bootSec -ge $crashGraceSec) {
            $bst.MissingTicks = [int]$bst.MissingTicks + 1
            if ($bst.MissingTicks -lt 2) {
                continue
            }
            $liveVerify = Get-RunningAccountProcesses $true
            if ($liveVerify.ContainsKey($acc)) {
                $bst.MissingTicks = 0
                continue
            }
            $bst.MissingTicks = 0
            $metaCrash = if (Get-Command Get-AccountMeta -ErrorAction SilentlyContinue) { Get-AccountMeta } else { $null }
            $enCrash = if ($metaCrash -and $metaCrash.ContainsKey($acc)) { $metaCrash[$acc] } else { $null }
            if ($enCrash -and [string]$enCrash.LoginStatus -eq "FAILED") {
                $bst.PendingRestart = $false
                Write-AppLog $acc (U "Box \u0111\u00e3 b\u1ecb l\u1ed7i / kh\u00f3a t\u00e0i kho\u1ea3n (FAILED) -> D\u1eebng t\u1ef1 \u0111\u1ed9ng k\u1ebft n\u1ed1i l\u1ea1i \u0111\u1ec3 tr\u00e1nh v\u00f2ng l\u1eb7p v\u0103ng Game.")
                continue
            }
            $bst.RetryCount = [int]$bst.RetryCount + 1
            $backoff = if ($bst.RetryCount -ge 5) { 45 } else { 4 }
            $bst.PendingRestart = $true
            $bst.NextRetryUtc = $NowUtc.AddSeconds($backoff)
            Write-AppLog $acc ((U "Ph\u00e1t hi\u1ec7n Game b\u1ecb v\u0103ng / \u0111\u00f3ng \u0111\u1ed9t ng\u1ed9t -> T\u1ef1 \u0111\u1ed9ng k\u1ebft n\u1ed1i l\u1ea1i sau ") + "${backoff}" + (U "s (L\u1ea7n #") + "$($bst.RetryCount))...")
            continue
        }

        $lh = Get-BoxLogHealth $acc
        if ($lh.Changed) {
            $bst.LastLogUtc = $NowUtc
        }

        if (-not $bst.Entered) {
            $tel = Get-LiveSessionBoxTelemetry $acc $bst.LaunchUtc ([bool]$bst.WasRunning)
            if ($tel.EnteredGame) {
                $bst.Entered = $true
                $bst.EnteredUtc = $NowUtc
                $bst.LastLogUtc = $NowUtc
                $bst.RetryCount = 0
                if (-not $authSt.IsGuest) {
                    if ($authSt.LoginStatus -ne "LOGGED_IN" -and (Get-Command Update-BoxLoginStatus -ErrorAction SilentlyContinue)) {
                        [void](Update-BoxLoginStatus $acc "LOGGED_IN" "" $true)
                    }
                    try { [void](Lock-BoxImmediateSessionBackup $acc) } catch {}
                }
                $isPureWd = (Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $acc)
                if ($isPureWd) {
                    if ((Get-Command Test-IsBoxPureLoginOnlyMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureLoginOnlyMode $acc)) {
                        if (Get-Command Set-BoxPureLoginOnlyFlag -ErrorAction SilentlyContinue) {
                            [void](Set-BoxPureLoginOnlyFlag $acc $false)
                        }
                    }
                    [void](Invoke-SystemOptimizationPass $false $false)
                    $enteredCnt++
                    continue
                }
                Invoke-BoxInitialStepsOnEnter $acc
                [void](Invoke-SystemOptimizationPass $false $false)
                $enteredCnt++
                Write-AppLog $acc (U "\u0110\u00e3 v\u00e0o Game -> K\u00edch ho\u1ea1t to\u00e0n b\u1ed9 t\u00ednh n\u0103ng Auto \u0111ang b\u1eadt.")
                continue
            }

            # 2. Boot / Login / New Character Onboarding Timeout or Stuck Disconnect Check
            if ($lh.Disconnect -and (-not $authSt.IsManualAuth)) {
                if (-not $bst.DiscSinceUtc -or $bst.DiscSinceUtc -eq [DateTime]::MinValue) {
                    $bst.DiscSinceUtc = $NowUtc
                }
                elseif (($NowUtc - $bst.DiscSinceUtc).TotalSeconds -ge 40) {
                    $bst.DiscSinceUtc = [DateTime]::MinValue
                    $bst.RetryCount = [int]$bst.RetryCount + 1
                    $backoff = if ($bst.RetryCount -ge 5) { 45 } else { 4 }
                    Write-AppLog $acc ((U "M\u1ea5t k\u1ebft n\u1ed1i l\u00fac t\u1ea3i Game [") + $lh.Reason + (U "] -> T\u1ef1 \u0111\u1ed9ng k\u1ebft n\u1ed1i l\u1ea1i sau ") + "${backoff}s...")
                    Stop-SingleAccountBox $acc $true
                    $bst.PendingRestart = $true
                    $bst.NextRetryUtc = $NowUtc.AddSeconds($backoff)
                    $restartedAny = $true
                    continue
                }
            }
            else {
                $bst.DiscSinceUtc = [DateTime]::MinValue
            }
            $maxBootSec = if ($tel.CreatingChar) { 300 } elseif ($bst.HasToken) { 240 } else { 300 }
            $staleBootSec = ($NowUtc - $bst.LastLogUtc).TotalSeconds
            # Never kill a box that is still actively writing to log.txt (still loading normally on a multi-box PC!)
            if ($bootSec -ge $maxBootSec -and $staleBootSec -ge 45) {
                $bst.RetryCount = [int]$bst.RetryCount + 1
                $backoff = if ($bst.RetryCount -ge 5) { 45 } else { 4 }
                Write-AppLog $acc ((U "Qu\u00e1 th\u1eddi gian k\u1ebft n\u1ed1i (") + [int]$bootSec + (U "s) -> Kh\u1edfi \u0111\u1ed9ng l\u1ea1i Box sau ") + "${backoff}s...")
                Stop-SingleAccountBox $acc $true
                $bst.PendingRestart = $true
                $bst.NextRetryUtc = $NowUtc.AddSeconds($backoff)
                $restartedAny = $true
            }
            continue
        }

        # Already entered game: check disconnect or frozen state
        $enteredCnt++
        $inGameSec = ($NowUtc - $bst.EnteredUtc).TotalSeconds
        $staleSec  = ($NowUtc - $bst.LastLogUtc).TotalSeconds

        # 3. Disconnect / Network error in log.txt (after 15s in-game grace)
        if ($inGameSec -ge 15 -and $lh.Disconnect) {
            $bst.RetryCount = [int]$bst.RetryCount + 1
            $backoff = if ($bst.RetryCount -ge 5) { 45 } else { 4 }
            Write-AppLog $acc ((U "M\u1ea5t k\u1ebft n\u1ed1i Game [") + $lh.Reason + (U "] -> T\u1ef1 \u0111\u1ed9ng k\u1ebft n\u1ed1i l\u1ea1i sau ") + "${backoff}s...")
            Stop-SingleAccountBox $acc $true
            $bst.PendingRestart = $true
            $bst.NextRetryUtc = $NowUtc.AddSeconds($backoff)
            $restartedAny = $true
            continue
        }

        # 4. Frozen / Dead Heartbeat Check (> 130s with 0 log updates while in-game)
        if ($inGameSec -ge 45 -and $staleSec -ge 130) {
            $bst.RetryCount = [int]$bst.RetryCount + 1
            $backoff = if ($bst.RetryCount -ge 5) { 45 } else { 4 }
            Write-AppLog $acc ((U "Game treo / m\u1ea5t t\u00edn hi\u1ec7u ") + [int]$staleSec + (U "s -> T\u1ef1 \u0111\u1ed9ng k\u1ebft n\u1ed1i l\u1ea1i sau ") + "${backoff}s...")
            Stop-SingleAccountBox $acc $true
            $bst.PendingRestart = $true
            $bst.NextRetryUtc = $NowUtc.AddSeconds($backoff)
            $restartedAny = $true
            continue
        }
    }

    if ($restartedAny) { Refresh-AllBoxesGrid }
    return $enteredCnt
}

function Get-PendingFirstLoginWindowCount($runningMap) {
    if (-not $script:Orch -or (-not $script:Orch.ActiveBoxes)) { return 0 }
    $cnt = 0
    foreach ($kAcc in @($script:Orch.ActiveBoxes.Keys)) {
        if (-not $runningMap.ContainsKey($kAcc)) { continue }
        $bstK = $script:Orch.ActiveBoxes[$kAcc]
        if ($bstK.Entered -or $bstK.HasToken) { continue }
        if (Test-BoxHasSavedLimpcToken $kAcc) {
            $bstK.HasToken = $true
            [void](Lock-BoxImmediateSessionBackup $kAcc)
            continue
        }
        $cnt++
    }
    return $cnt
}

$cycleTimer = New-Object System.Windows.Forms.Timer
$cycleTimer.Interval = 1500
$cycleTimer.Add_Tick({
        Update-McpDiagnosticsBridge
        if ((-not $script:Orch.Active) -or $script:Orch.BusyTick) { return }
        $script:Orch.BusyTick = $true
        try {
            $nowUtc = [DateTime]::UtcNow
            $script:Orch.HoldSec = Get-SelectedHoldSeconds
            $modeLabel = switch ($script:Orch.Mode) {
                0 { U "M\u1edf l\u1ea7n l\u01b0\u1ee3t" }
                1 { U "M\u1edf To\u00e0n b\u1ed9" }
                default { U "M\u1edf gi\u1eef (T\u1ef1 k\u1ebft n\u1ed1i l\u1ea1i)" }
            }

            # PHASE 1: COOLDOWN BETWEEN BATCHES / CYCLES
            if ($script:Orch.Phase -eq "COOLDOWN") {
                if ($nowUtc -lt $script:Orch.CooldownUntilUtc) {
                    $remCd = [Math]::Max(1, [int][Math]::Ceiling(($script:Orch.CooldownUntilUtc - $nowUtc).TotalSeconds))
                    $lblCycleStatus.ForeColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
                    $lblCycleStatus.Text = $modeLabel + (U " \u2022 Chuy\u1ec3n l\u00f4 ti\u1ebfp theo sau ") + "${remCd}s..."
                    return
                }
                Select-NextOrchestratorBatch
                return
            }

            $running = Get-RunningAccountProcesses $false

            # Boot-Gate Pipeline helper: adaptive parallel boot concurrency & sub-second stagger
            $bootingNowCnt = 0
            if ($script:Orch.ActiveBoxes) {
                foreach ($bk in @($script:Orch.ActiveBoxes.Keys)) {
                    $bInfo = $script:Orch.ActiveBoxes[$bk]
                    if ($bInfo -and (-not $bInfo.Entered) -and (-not $bInfo.WasRunning)) {
                        $bAge = ($nowUtc - $bInfo.LaunchUtc).TotalSeconds
                        if ($bAge -ge 0 -and $bAge -lt 15) {
                            $bootingNowCnt++
                        }
                    }
                }
            }
            $safeBootCap = if (Get-Command Get-SafeMaxConcurrentBoxes -ErrorAction SilentlyContinue) { [int](Get-SafeMaxConcurrentBoxes) } else { 6 }
            $cpuCoreCnt = [Math]::Max(2, [Environment]::ProcessorCount)
            $cfgMaxBoot = if ($script:SysOptConfig -and $null -ne $script:SysOptConfig.MaxConcurrentBoot -and [int]$script:SysOptConfig.MaxConcurrentBoot -ge 1) {
                [int]$script:SysOptConfig.MaxConcurrentBoot
            } else {
                [Math]::Max(4, [Math]::Min(8, [Math]::Min($safeBootCap, [int][Math]::Ceiling($cpuCoreCnt / 2.0) + 2)))
            }
            $maxConcurrentBoot = if ($safeBootCap -ge 4) { [Math]::Max(4, [Math]::Min($safeBootCap, $cfgMaxBoot)) } else { [Math]::Max(2, $safeBootCap) }
            $cfgStaggerSec = if ($script:SysOptConfig -and $null -ne $script:SysOptConfig.BootStaggerSec -and [double]$script:SysOptConfig.BootStaggerSec -ge 0.05) {
                [Math]::Min(2.0, [double]$script:SysOptConfig.BootStaggerSec)
            } else { 0.35 }
            $wantFastTick = (($script:Orch.Phase -eq "KEEP_ALIVE" -and $script:Orch.LaunchCursor -lt @($script:Orch.KeepBoxes).Count) -or ($script:Orch.Phase -eq "SMART_POOL" -and $script:Orch.NextQueueIdx -lt @($script:Orch.Queue).Count) -or ($script:Orch.Phase -eq "LAUNCHING"))
            $wantCycleIntv = if ($wantFastTick) { 500 } else { 1500 }
            if ($cycleTimer -and $cycleTimer.Interval -ne $wantCycleIntv) { $cycleTimer.Interval = $wantCycleIntv }

            # PHASE KEEP_ALIVE (Mode 2: Mo giu + Watchdog auto-reconnect + Boot-Gate)
            if ($script:Orch.Phase -eq "KEEP_ALIVE") {
                $kList = @($script:Orch.KeepBoxes)
                if ($kList.Count -eq 0) {
                    Stop-Orchestrator $true
                    return
                }
                if ($script:Orch.LaunchCursor -lt $kList.Count -and $nowUtc -ge $script:Orch.NextLaunchAllowedUtc) {
                    $candAcc = $kList[$script:Orch.LaunchCursor]
                    $metaKeepChk = Get-AccountMeta
                    if ((Ensure-AccountMetaEntry $metaKeepChk $candAcc).NoRun -eq $true) {
                        $script:Orch.LaunchCursor++
                        Write-AppLog "AUTO_MODE" ("[$candAcc] " + (U "\u0110ang b\u1eadt [Kh\u00f4ng ch\u1ea1y] -> B\u1ecf qua l\u01b0\u1ee3t m\u1edf."))
                        return
                    }
                    $alreadyRunning = $running.ContainsKey($candAcc)
                    if ($alreadyRunning -or $bootingNowCnt -lt $maxConcurrentBoot) {
                        $acc = $candAcc
                        $script:Orch.LaunchCursor++
                        $rotKeepOn = [bool]((-not $script:Orch.OnboardingOneShot) -and $chkRotateChars -and $chkRotateChars.Checked)
                        $script:Orch.RotateChars = $rotKeepOn
                        if ($rotKeepOn) {
                            $rKeep = Apply-BoxCharacterForRotationPass $acc 1
                            if ($rKeep.CharObj) {
                                $chDescK = Format-RotationCharBrief $rKeep.CharObj
                                $totK = if ($rKeep.TotalPasses -gt 0) { [int]$rKeep.TotalPasses } else { 1 }
                                $pairLblK = if ($totK -ge 2) { "NV1 (1/$totK)" } else { "NV1 (1 NV)" }
                                Write-AppLog "XOAY_NV" ("[$acc] " + $pairLblK + " -> " + $chDescK + " (" + $rKeep.Plan.ServerDisplay + ")")
                            }
                        }
                        if (-not $alreadyRunning) {
                            Launch-AccountBox $acc
                            $running = Get-RunningAccountProcesses $false
                        } else {
                            Enable-BoxActiveFeaturesOnAttach $acc
                        }
                        [void](Invoke-SystemOptimizationPass $false $false)
                        $afterLaunchUtc = [DateTime]::UtcNow
                        $rep = $null
                        try { $rep = Get-RealBoxSaveReport $acc (Join-Path $AccountsRoot $acc) } catch {}
                        $script:Orch.ActiveBoxes[$acc] = @{
                            CharPass       = 1
                            LaunchUtc      = $afterLaunchUtc
                            WasRunning     = [bool]$alreadyRunning
                            Entered        = $false
                            EnteredUtc     = [DateTime]::MinValue
                            LastLogUtc     = $afterLaunchUtc
                            HasToken       = [bool](($rep -and $rep.HasLoginToken) -or (Test-BoxHasSavedLimpcToken $acc))
                            RetryCount     = 0
                            PendingRestart = $false
                            NextRetryUtc   = [DateTime]::MinValue
                        }
                        $staggerSec = if ($alreadyRunning) { 0.15 } else { $cfgStaggerSec }
                        $script:Orch.NextLaunchAllowedUtc = $afterLaunchUtc.AddSeconds($staggerSec)
                        if ((-not $script:LastLaunchGridRefreshUtc) -or (($afterLaunchUtc - $script:LastLaunchGridRefreshUtc).TotalSeconds -ge 2.0) -or ($script:Orch.LaunchCursor -ge $kList.Count)) {
                            $script:LastLaunchGridRefreshUtc = $afterLaunchUtc
                            Refresh-AllBoxesGrid
                        }
                    }
                }

                $enteredCnt = Invoke-BoxWatchdogMonitor -TargetBoxes $kList -RunningMap $running -NowUtc ([DateTime]::UtcNow)
                if ($script:Orch.OnboardingOneShot -and (-not (Test-AnyGameplayBotsChecked)) -and $script:Orch.LaunchCursor -ge $kList.Count) {
                    $allSettled = $true
                    $settledOk = 0
                    $settledFail = 0
                    $metaSettled = Get-AccountMeta
                    foreach ($ka in $kList) {
                        if ((Ensure-AccountMetaEntry $metaSettled $ka).NoRun -eq $true) { continue }
                        $akSt = Get-BoxAuthLifecycleState $ka
                        $kbSt = if ($script:Orch.ActiveBoxes.ContainsKey($ka)) { $script:Orch.ActiveBoxes[$ka] } else { $null }
                        if ($akSt.IsManualAuth -or ($kbSt -and $kbSt.PendingRestart)) {
                            $allSettled = $false
                            break
                        }
                        if ($akSt.IsFailed) {
                            $settledFail++
                        }
                        elseif ($akSt.IsLoginDone -or ($kbSt -and $kbSt.Entered)) {
                            $settledOk++
                        }
                        else {
                            $allSettled = $false
                            break
                        }
                    }
                    if ($allSettled) {
                        Write-AppLog "AUTO_MODE" ((U "Ho\u00e0n t\u1ea5t \u0111\u0103ng nh\u1eadp/kh\u1edfi t\u1ea1o (OK: ") + $settledOk + (U ", L\u1ed7i: ") + $settledFail + ") -> D\u1eebng h\u00e0ng \u0111\u1ee3i.")
                        Stop-Orchestrator $true
                        Refresh-AllBoxesGrid
                        return
                    }
                }
                $lblCycleStatus.ForeColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
                $rotKeepActive = [bool]((-not $script:Orch.OnboardingOneShot) -and $chkRotateChars -and $chkRotateChars.Checked)
                $script:Orch.RotateChars = $rotKeepActive
                if ($rotKeepActive -and ((Test-AnyGameplayBotsChecked) -or $script:Orch.HoldSec -gt 0)) {
                    $stK = Get-ActiveAutomationFeatureState
                    $switchedKeepAny = $false
                    foreach ($kaRot in $kList) {
                        $kbRot = if ($script:Orch.ActiveBoxes.ContainsKey($kaRot)) { $script:Orch.ActiveBoxes[$kaRot] } else { $null }
                        if ((-not $kbRot) -or (-not $kbRot.Entered)) { continue }
                        $akRot = Get-BoxAuthLifecycleState $kaRot
                        if ($akRot.IsFailed -or $akRot.IsManualAuth) { continue }
                        $igSecK = ($nowUtc - $kbRot.EnteredUtc).TotalSeconds
                        $boxDoneK = $false
                        $doneRsnK = ""
                        if ($script:Orch.HoldSec -gt 0) {
                            if ($igSecK -ge $script:Orch.HoldSec) {
                                $boxDoneK = $true
                                $doneRsnK = (U "\u0110\u1ee7 ") + ([int][Math]::Round($script:Orch.HoldSec / 60.0)) + (U " ph\u00fat")
                            }
                        } else {
                            $telK = Get-LiveSessionBoxTelemetry $kaRot $kbRot.LaunchUtc ([bool]$kbRot.WasRunning)
                            $chkK = Test-BoxSessionTasksDone $telK $igSecK ([bool]$stK.Fog) ([bool]$stK.Farm) 0 ([bool]$stK.Harvest) ([bool]$stK.Train) ([bool]$stK.Cave) 0 $kList.Count ([bool]$stK.Build) ([bool]$stK.Gift) ([bool]$stK.Research) ([bool]$stK.Commander) ([bool]$stK.Rift) ([bool]$stK.Alliance) ([bool]$stK.Market) ([bool]$stK.Clan) ([bool]$stK.Event) ([bool]$stK.Use) ([bool]$stK.Barb) ([bool]$stK.AllianceBuild)
                            if ($chkK -and $chkK.Done) {
                                $boxDoneK = $true
                                $doneRsnK = [string]$chkK.Reason
                            }
                        }
                        if (-not $boxDoneK) { continue }

                        $curPassK = if ($kbRot.CharPass -ge 1) { [int]$kbRot.CharPass } else { 1 }
                        if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($kaRot) }
                        try { [void](Get-RealBoxSaveReport $kaRot (Join-Path $AccountsRoot $kaRot) $true) } catch {}
                        $nextPassK = $curPassK + 1
                        $apSw = Apply-BoxCharacterForRotationPass $kaRot $nextPassK
                        $targetPassK = $nextPassK
                        $swUtc = [DateTime]::UtcNow
                        if ((-not $apSw.Ready) -or ($null -eq $apSw.CharObj)) {
                            if ($curPassK -le 1) {
                                # Single-starred or single-played character box: keep running NV1 seamlessly without switching
                                $kbRot.CharPass   = 1
                                $kbRot.LaunchUtc  = $swUtc
                                $kbRot.EnteredUtc = $swUtc
                                $kbRot.WasRunning = $true
                                continue
                            }
                            $targetPassK = 1
                            $apSw = Apply-BoxCharacterForRotationPass $kaRot 1
                            if ((-not $apSw.Ready) -or ($null -eq $apSw.CharObj)) {
                                $kbRot.CharPass   = 1
                                $kbRot.LaunchUtc  = $swUtc
                                $kbRot.EnteredUtc = $swUtc
                                $kbRot.WasRunning = $true
                                continue
                            }
                        }
                        $kbRot.CharPass     = $targetPassK
                        $kbRot.LaunchUtc    = $swUtc
                        $kbRot.WasRunning   = $false
                        $kbRot.Entered      = $false
                        $kbRot.EnteredUtc   = [DateTime]::MinValue
                        $kbRot.LastLogUtc   = $swUtc
                        $kbRot.DiscSinceUtc = [DateTime]::MinValue
                        if (-not $running.ContainsKey($kaRot)) {
                            Launch-AccountBox $kaRot
                            $running = Get-RunningAccountProcesses $false
                        } else {
                            Enable-BoxActiveFeaturesOnAttach $kaRot
                        }
                        $chDescSw = if ($apSw.CharObj) { Format-RotationCharBrief $apSw.CharObj } else { "NV$targetPassK" }
                        $srvSw    = if ($apSw.Plan) { $apSw.Plan.ServerDisplay } else { "--" }
                        $totSw    = if ($apSw.TotalPasses -ge $targetPassK) { [int]$apSw.TotalPasses } else { $targetPassK }
                        Write-AppLog "XOAY_NV" ("[$kaRot] " + (U "Xong NV") + $curPassK + " (" + $doneRsnK + (U ") -> Xoay ngay t\u1ea1i ch\u1ed7 sang NV") + $targetPassK + " (" + $targetPassK + "/" + $totSw + "): " + $chDescSw + " (" + $srvSw + ")!")
                        $switchedKeepAny = $true
                    }
                    if ($switchedKeepAny) {
                        Refresh-AllBoxesGrid
                    }
                }
                $keepPassTag = if ($rotKeepActive) { U " [Xoay \u2605]" } else { "" }
                if ($script:Orch.LaunchCursor -lt $kList.Count) {
                    $lblCycleStatus.Text = (U "M\u1edf gi\u1eef (Boot-Gate)") + $keepPassTag + (U ": \u0110ang m\u1edf ") + $script:Orch.LaunchCursor + "/" + $kList.Count + (U " Box (") + $bootingNowCnt + (U " \u0111ang t\u1ea3i)...")
                } else {
                    $openNowCnt = 0
                    foreach ($kaOpen in $kList) { if ($running.ContainsKey($kaOpen)) { $openNowCnt++ } }
                    $lblCycleStatus.Text = (U "M\u1edf gi\u1eef & Theo d\u00f5i") + $keepPassTag + ": " + $openNowCnt + "/" + $kList.Count + (U " Box \u0111ang m\u1edf (") + $enteredCnt + (U " \u0111\u00e3 v\u00e0o Th\u00e0nh)")
                }
                return
            }

            $enteredCnt = Invoke-BoxWatchdogMonitor -TargetBoxes @($script:Orch.CurrentBatch) -RunningMap $running -NowUtc $nowUtc

            # PHASE SMART_POOL: SLIDING-WINDOW AUTO-COMPLETION POOL (NO FIXED DURATION TIMER!)
            # Each Box closes the instant ALL checked features finish, immediately opening the next Box in queue!
            if ($script:Orch.Phase -eq "SMART_POOL") {
                $q = @($script:Orch.Queue)
                if ($q.Count -eq 0) {
                    Stop-Orchestrator $true
                    return
                }
                $maxSlots = if ($script:Orch.Mode -eq 1) { [Math]::Min($q.Count, (Get-SafeMaxConcurrentBoxes)) } else { Get-SelectedBatchSize $q.Count }
                $curPool = @($script:Orch.CurrentBatch)

                # 1. Fill any free slot from Queue (respecting Boot-Gate max 3 unpacking at once)
                if ($curPool.Count -lt $maxSlots -and $script:Orch.NextQueueIdx -lt $q.Count -and $nowUtc -ge $script:Orch.NextLaunchAllowedUtc) {
                    $candAcc = $q[$script:Orch.NextQueueIdx]
                    $metaPoolChk = Get-AccountMeta
                    if ((Ensure-AccountMetaEntry $metaPoolChk $candAcc).NoRun -eq $true) {
                        $script:Orch.NextQueueIdx++
                        $script:Orch.CompletedInCycle++
                        Write-AppLog "AUTO_MODE" ("[$candAcc] " + (U "\u0110ang b\u1eadt [Kh\u00f4ng ch\u1ea1y] -> B\u1ecf qua trong l\u00f4."))
                        return
                    }
                    $alreadyRunning = $running.ContainsKey($candAcc)
                    if ($alreadyRunning -or $bootingNowCnt -lt $maxConcurrentBoot) {
                        $script:Orch.NextQueueIdx++
                        if ($curPool -notcontains $candAcc) {
                            $curPool += $candAcc
                            $script:Orch.CurrentBatch = $curPool
                        }
                        $rotPoolOn = [bool]((-not $script:Orch.OnboardingOneShot) -and $chkRotateChars -and $chkRotateChars.Checked)
                        $script:Orch.RotateChars = $rotPoolOn
                        if ($rotPoolOn) {
                            $rotRes = Apply-BoxCharacterForRotationPass $candAcc 1
                            if ($rotRes.CharObj) {
                                $chDesc = Format-RotationCharBrief $rotRes.CharObj
                                $totP = if ($rotRes.TotalPasses -gt 0) { [int]$rotRes.TotalPasses } else { 1 }
                                $pairLbl = if ($totP -ge 2) { "NV1 (1/$totP)" } else { "NV1 (1 NV)" }
                                Write-AppLog "XOAY_NV" ("[$candAcc] " + $pairLbl + " -> " + $chDesc + " (" + $rotRes.Plan.ServerDisplay + ")")
                            }
                        }
                        if (-not $alreadyRunning) {
                            Launch-AccountBox $candAcc
                            $running = Get-RunningAccountProcesses $false
                        } else {
                            Enable-BoxActiveFeaturesOnAttach $candAcc
                        }
                        [void](Invoke-SystemOptimizationPass $false $false)
                        $afterLaunchUtc = [DateTime]::UtcNow
                        $rep = $null
                        try { $rep = Get-RealBoxSaveReport $candAcc (Join-Path $AccountsRoot $candAcc) } catch {}
                        $script:Orch.ActiveBoxes[$candAcc] = @{
                            CharPass       = 1
                            LaunchUtc      = $afterLaunchUtc
                            WasRunning     = [bool]$alreadyRunning
                            Entered        = $false
                            EnteredUtc     = [DateTime]::MinValue
                            LastLogUtc     = $afterLaunchUtc
                            HasToken       = [bool](($rep -and $rep.HasLoginToken) -or (Test-BoxHasSavedLimpcToken $candAcc))
                            RetryCount     = 0
                            PendingRestart = $false
                            NextRetryUtc   = [DateTime]::MinValue
                        }
                        $staggerSec = if ($alreadyRunning) { 0.15 } else { $cfgStaggerSec }
                        $script:Orch.NextLaunchAllowedUtc = $afterLaunchUtc.AddSeconds($staggerSec)
                        if ((-not $script:LastLaunchGridRefreshUtc) -or (($afterLaunchUtc - $script:LastLaunchGridRefreshUtc).TotalSeconds -ge 2.0) -or ($script:Orch.NextQueueIdx -ge $q.Count)) {
                            $script:LastLaunchGridRefreshUtc = $afterLaunchUtc
                            Refresh-AllBoxesGrid
                        }
                    }
                }

                # 2. Check per-Box task completion across ALL active features -> auto-close finished Box immediately!
                $stPool = Get-ActiveAutomationFeatureState

                $closedAny = $false
                $nextPool = @()
                $minRemSec = 999999.0
                $useFixedDur = ($script:Orch.HoldSec -gt 0)
                $hasAnyBot = Test-AnyGameplayBotsChecked
                foreach ($bAcc in $curPool) {
                    $bst = $script:Orch.ActiveBoxes[$bAcc]
                    $authB = Get-BoxAuthLifecycleState $bAcc
                    $shouldClose = $false
                    $isFailedEject = $false
                    $doneReason = ""

                    if ($authB.IsFailed) {
                        $shouldClose = $true
                        $isFailedEject = $true
                        $doneReason = if ($authB.FailReason) { [string]$authB.FailReason } else { "FAILED" }
                    }
                    elseif ($authB.IsManualAuth -and $bst -and (-not $bst.Entered)) {
                        $waitAuthSec = ($nowUtc - $bst.LaunchUtc).TotalSeconds
                        $manualLimitSec = if ($useFixedDur) { [Math]::Max(60.0, [double]$script:Orch.HoldSec) } else { 180.0 }
                        if ($waitAuthSec -ge $manualLimitSec) {
                            $shouldClose = $true
                            $isFailedEject = $true
                            $mk = if ($authB.ManualKind) { [string]$authB.ManualKind } else { "CAPTCHA" }
                            $doneReason = "$mk (" + (U "H\u1ebft ch\u1edd") + ")"
                        }
                    }
                    elseif ($script:Orch.OnboardingOneShot -and (-not $hasAnyBot) -and (-not $authB.IsGuest) -and $authB.IsLoginDone -and $authB.HasToken -and $bst -and (([DateTime]::UtcNow - $bst.LaunchUtc).TotalSeconds -ge 4.0)) {
                        try { [void](Lock-BoxImmediateSessionBackup $bAcc) } catch {}
                        $shouldClose = $true
                        $doneReason = U "\u0110\u0103ng nh\u1eadp TK/MK OK"
                    }
                    elseif ($bst -and $bst.Entered) {
                        $inGameSec = ($nowUtc - $bst.EnteredUtc).TotalSeconds
                        if ($useFixedDur) {
                            $remB = $script:Orch.HoldSec - $inGameSec
                            if ($remB -lt $minRemSec) { $minRemSec = $remB }
                            if ($inGameSec -ge $script:Orch.HoldSec) {
                                if (-not ((Get-Command Test-IsBoxAssignedToActiveOrder -ErrorAction SilentlyContinue) -and (Test-IsBoxAssignedToActiveOrder $bAcc))) {
                                    $shouldClose = $true
                                    $doneReason = (U "\u0110\u1ee7 ") + ([int][Math]::Round($script:Orch.HoldSec / 60.0)) + (U " ph\u00fat")
                                }
                            }
                        } else {
                            $telB = Get-LiveSessionBoxTelemetry $bAcc $bst.LaunchUtc ([bool]$bst.WasRunning)
                            $chkDone = Test-BoxSessionTasksDone $telB $inGameSec ([bool]$stPool.Fog) ([bool]$stPool.Farm) 0 ([bool]$stPool.Harvest) ([bool]$stPool.Train) ([bool]$stPool.Cave) $script:Orch.Mode $q.Count ([bool]$stPool.Build) ([bool]$stPool.Gift) ([bool]$stPool.Research) ([bool]$stPool.Commander) ([bool]$stPool.Rift) ([bool]$stPool.Alliance) ([bool]$stPool.Market) ([bool]$stPool.Clan) ([bool]$stPool.Event) ([bool]$stPool.Use) ([bool]$stPool.Barb) ([bool]$stPool.AllianceBuild)
                            if ($chkDone -and $chkDone.Done) {
                                $shouldClose = $true
                                $doneReason = [string]$chkDone.Reason
                            }
                        }
                    }
                    if ($shouldClose) {
                        $rotBoxOn = [bool]((-not $isFailedEject) -and (-not $script:Orch.OnboardingOneShot) -and $chkRotateChars -and $chkRotateChars.Checked)
                        $curBoxPass = if ($bst -and $bst.CharPass) { [int]$bst.CharPass } else { 1 }
                        if ($rotBoxOn) {
                            if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($bAcc) }
                            try { [void](Get-RealBoxSaveReport $bAcc (Join-Path $AccountsRoot $bAcc) $true) } catch {}
                            $nextBoxPass = $curBoxPass + 1
                            $apNext = Apply-BoxCharacterForRotationPass $bAcc $nextBoxPass
                            if ($apNext.Ready -and $null -ne $apNext.CharObj -and $bst) {
                                $swUtcB = [DateTime]::UtcNow
                                $bst.CharPass     = $nextBoxPass
                                $bst.LaunchUtc    = $swUtcB
                                $bst.WasRunning   = $false
                                $bst.Entered      = $false
                                $bst.EnteredUtc   = [DateTime]::MinValue
                                $bst.LastLogUtc   = $swUtcB
                                $bst.RetryCount   = 0
                                $bst.DiscSinceUtc = [DateTime]::MinValue
                                if (-not $running.ContainsKey($bAcc)) {
                                    Launch-AccountBox $bAcc
                                    $running = Get-RunningAccountProcesses $false
                                } else {
                                    Enable-BoxActiveFeaturesOnAttach $bAcc
                                }
                                $chDescNext = Format-RotationCharBrief $apNext.CharObj
                                $totNext = if ($apNext.TotalPasses -ge $nextBoxPass) { [int]$apNext.TotalPasses } else { $nextBoxPass }
                                Write-AppLog "XOAY_NV" ("[$bAcc] " + (U "Xong NV") + $curBoxPass + " (" + $doneReason + (U ") -> Xoay ngay sang NV") + $nextBoxPass + " (" + $nextBoxPass + "/" + $totNext + "): " + $chDescNext + " (" + $apNext.Plan.ServerDisplay + ")!")
                                $nextPool += $bAcc
                                Refresh-AllBoxesGrid
                                continue
                            }
                        }
                        if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($bAcc) }
                        try { [void](Get-RealBoxSaveReport $bAcc (Join-Path $AccountsRoot $bAcc) $true) } catch {}
                        Stop-SingleAccountBox $bAcc $true
                        [void]$script:Orch.ActiveBoxes.Remove($bAcc)
                        $script:Orch.CompletedInCycle++
                        $closedAny = $true
                        if ($isFailedEject) {
                            Write-AppLog "AUTO_MODE" ("[$bAcc] " + (U "\u0110\u0103ng nh\u1eadp th\u1ea5t b\u1ea1i (") + $doneReason + (U ") -> Lo\u1ea1i kh\u1ecfi slot batch \u0111\u1ec3 nh\u01b0\u1eddng Box kh\u00e1c! (") + $script:Orch.CompletedInCycle + "/" + $q.Count + ")")
                        } else {
                            $nvDoneTag = if ($rotBoxOn -and $curBoxPass -gt 2) { " [NV1..NV$curBoxPass]" } elseif ($rotBoxOn -and $curBoxPass -eq 2) { " [NV1+NV2]" } elseif ($rotBoxOn) { " [NV1]" } else { "" }
                            Write-AppLog "AUTO_MODE" ("[$bAcc]" + $nvDoneTag + " " + (U "Ho\u00e0n t\u1ea5t (") + $doneReason + (U ") -> T\u1ef1 \u0111\u00f3ng Box & chuy\u1ec3n ti\u1ebfp! (") + $script:Orch.CompletedInCycle + "/" + $q.Count + " V#" + $script:Orch.CycleNum + ")")
                        }
                    } else {
                        $nextPool += $bAcc
                    }
                }
                if ($closedAny) {
                    $script:Orch.CurrentBatch = $nextPool
                    $script:Orch.NextLaunchAllowedUtc = [DateTime]::MinValue
                    Refresh-AllBoxesGrid
                }

                # 3. If all boxes in Queue finished this cycle (each box already ran NV1 -> NV2 sequentially!) -> stop if OnboardingOneShot, else start next cycle!
                if ($script:Orch.NextQueueIdx -ge $q.Count -and $script:Orch.CurrentBatch.Count -eq 0) {
                    if ($script:Orch.OnboardingOneShot) {
                        Write-AppLog "AUTO_MODE" ((U "Ho\u00e0n t\u1ea5t 100% 1 l\u01b0\u1ee3t \u0111\u0103ng nh\u1eadp/kh\u1edfi t\u1ea1o (") + $q.Count + (U " Box) -> D\u1eebng h\u00e0ng \u0111\u1ee3i an to\u00e0n."))
                        Stop-Orchestrator $true
                        Refresh-AllBoxesGrid
                        return
                    }
                    $wantRotNow = [bool]($chkRotateChars -and $chkRotateChars.Checked)
                    $script:Orch.RotateChars = $wantRotNow
                    $baseQPool = if ($script:Orch.BaseQueue -and $script:Orch.BaseQueue.Count -gt 0) { @($script:Orch.BaseQueue) } else { $q }
                    $script:Orch.CharPass = 1
                    $script:Orch.Queue = $baseQPool
                    $script:Orch.CycleNum++
                    $script:Orch.NextQueueIdx = 0
                    $script:Orch.CompletedInCycle = 0
                    $script:Orch.CooldownUntilUtc = $nowUtc.AddSeconds([Math]::Max(3, [int]$script:SysOptConfig.CycleRestSec))
                    if ($wantRotNow) {
                        Write-AppLog "XOAY_NV" ((U "Ho\u00e0n t\u1ea5t 100% V\u00f2ng #") + ($script:Orch.CycleNum - 1) + (U " (a1->a2 .. z1->z2 cho ") + $baseQPool.Count + (U " Box) -> B\u1eaft \u0111\u1ea7u V\u00f2ng #") + $script:Orch.CycleNum + "!")
                    } else {
                        Write-AppLog "AUTO_MODE" ((U "Ho\u00e0n t\u1ea5t 100% V\u00f2ng #") + ($script:Orch.CycleNum - 1) + (U " (") + $q.Count + (U " Box) -> B\u1eaft \u0111\u1ea7u V\u00f2ng #") + $script:Orch.CycleNum + "!")
                    }
                    return
                }

                $rotBadgeOn = [bool]($chkRotateChars -and $chkRotateChars.Checked)
                $poolSpan = if ($script:Orch.CurrentBatch.Count -le 3) {
                    (@($script:Orch.CurrentBatch | ForEach-Object {
                        if ($rotBadgeOn -and $script:Orch.ActiveBoxes.ContainsKey($_)) {
                            $cp = if ($script:Orch.ActiveBoxes[$_].CharPass -ge 1) { [int]$script:Orch.ActiveBoxes[$_].CharPass } else { 1 }
                            "${_}(NV$cp)"
                        } else { $_ }
                    }) -join ", ")
                } else {
                    $script:Orch.CurrentBatch[0] + ".." + $script:Orch.CurrentBatch[-1]
                }
                $passBadge = if ($rotBadgeOn) { U "\u2022Xoay\u2605" } else { "" }
                $lblCycleStatus.ForeColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
                if ($useFixedDur) {
                    $durMinLbl = ([int][Math]::Round($script:Orch.HoldSec / 60.0)).ToString() + (U " ph\u00fat")
                    $remTxt = if ($minRemSec -lt 999990) { (U " | C\u00f2n ~") + (Format-CountdownMMSS $minRemSec) } else { U " | \u0110ang v\u00e0o Game..." }
                    $lblCycleStatus.Text = $modeLabel + " (" + $durMinLbl + (U ") \u2022 V#") + $script:Orch.CycleNum + $passBadge + (U " | Xong ") + $script:Orch.CompletedInCycle + "/" + $q.Count + (U " | \u0110ang ch\u1ea1y ") + $script:Orch.CurrentBatch.Count + "/" + $maxSlots + $remTxt
                } else {
                    $lblCycleStatus.Text = $modeLabel + (U " (Xong NV t\u1ef1 t\u1eaft) \u2022 V#") + $script:Orch.CycleNum + $passBadge + (U " | Xong ") + $script:Orch.CompletedInCycle + "/" + $q.Count + (U " | \u0110ang ch\u1ea1y ") + $script:Orch.CurrentBatch.Count + "/" + $maxSlots + " ($poolSpan)"
                }
                return
            }

            # PHASE 2: LAUNCHING CURRENT BATCH (LEGACY FALLBACK)
            if ($script:Orch.Phase -eq "LAUNCHING") {
                $batch = @($script:Orch.CurrentBatch)
                if ($script:Orch.LaunchCursor -lt $batch.Count) {
                    if ($nowUtc -ge $script:Orch.NextLaunchAllowedUtc) {
                        $candAcc = $batch[$script:Orch.LaunchCursor]
                        $metaLChk = Get-AccountMeta
                        if ((Ensure-AccountMetaEntry $metaLChk $candAcc).NoRun -eq $true) {
                            $script:Orch.LaunchCursor++
                            return
                        }
                        $alreadyRunning = $running.ContainsKey($candAcc)
                        if ($alreadyRunning -or $bootingNowCnt -lt $maxConcurrentBoot) {
                            $acc = $candAcc
                            $script:Orch.LaunchCursor++
                            if (-not $alreadyRunning) {
                                Launch-AccountBox $acc
                                $running = Get-RunningAccountProcesses $false
                            }
                            else {
                                Enable-BoxActiveFeaturesOnAttach $acc
                            }
                            [void](Invoke-SystemOptimizationPass $false $false)
                            $afterLaunchUtc = [DateTime]::UtcNow
                            $rep = $null
                            try { $rep = Get-RealBoxSaveReport $acc (Join-Path $AccountsRoot $acc) } catch {}
                            $script:Orch.ActiveBoxes[$acc] = @{
                                LaunchUtc      = $afterLaunchUtc
                                WasRunning     = [bool]$alreadyRunning
                                Entered        = $false
                                EnteredUtc     = [DateTime]::MinValue
                                LastLogUtc     = $afterLaunchUtc
                                HasToken       = [bool](($rep -and $rep.HasLoginToken) -or (Test-BoxHasSavedLimpcToken $acc))
                                RetryCount     = 0
                                PendingRestart = $false
                                NextRetryUtc   = [DateTime]::MinValue
                            }
                            $staggerSec = if ($alreadyRunning) { 0.15 } else { $cfgStaggerSec }
                            $script:Orch.NextLaunchAllowedUtc = $afterLaunchUtc.AddSeconds($staggerSec)
                            Refresh-AllBoxesGrid
                        }
                    }
                    $lblCycleStatus.ForeColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
                    $lblCycleStatus.Text = $modeLabel + (U " \u2022 V#") + $script:Orch.CycleNum + (U " | L\u00f4 ") + $script:Orch.BatchNum + "/" + $script:Orch.TotalBatches + (U " | \u0110ang m\u1edf ") + $script:Orch.LaunchCursor + "/" + $batch.Count + (U " Box (") + $bootingNowCnt + (U " \u0111ang t\u1ea3i)...")
                    return
                }

                # All boxes in current batch are launched -> start shared batch timer
                $script:Orch.Phase = "RUNNING"
                $script:Orch.BatchRunStartUtc = $nowUtc
                Write-AppLog "AUTO_MODE" ("[$modeLabel - V#" + $script:Orch.CycleNum + (U " | L\u00f4 ") + $script:Orch.BatchNum + "/" + $script:Orch.TotalBatches + (U "] \u0110\u00e3 m\u1edf \u0111\u1ee7 ") + $batch.Count + (U " Box -> B\u1eaft \u0111\u1ea7u t\u00ednh gi\u1edd ") + [Math]::Round($script:Orch.HoldSec / 60.0, 1) + (U " ph\u00fat."))
            }

            # PHASE 3: RUNNING CURRENT BATCH UNTIL HOLD DURATION EXPIRES
            if ($script:Orch.Phase -eq "RUNNING") {
                $batch = @($script:Orch.CurrentBatch)
                $aliveBatch = @()
                $ejectedAny = $false
                foreach ($bAcc in $batch) {
                    $authRun = Get-BoxAuthLifecycleState $bAcc
                    if ($authRun.IsFailed) {
                        Stop-SingleAccountBox $bAcc $true
                        if ($script:Orch.ActiveBoxes.ContainsKey($bAcc)) { [void]$script:Orch.ActiveBoxes.Remove($bAcc) }
                        $ejectedAny = $true
                        Write-AppLog "AUTO_MODE" ("[$bAcc] " + (U "\u0110\u0103ng nh\u1eadp th\u1ea5t b\u1ea1i (") + $authRun.FailReason + (U ") -> \u0110\u00e3 lo\u1ea1i kh\u1ecfi l\u00f4 \u0111ang ch\u1ea1y."))
                        continue
                    }
                    $aliveBatch += $bAcc
                }
                if ($ejectedAny) {
                    $script:Orch.CurrentBatch = $aliveBatch
                    $batch = $aliveBatch
                    Refresh-AllBoxesGrid
                }
                $elapsedSec = ($nowUtc - $script:Orch.BatchRunStartUtc).TotalSeconds
                $remSec = $script:Orch.HoldSec - $elapsedSec

                if ($remSec -le 0) {
                    foreach ($acc in $batch) {
                        if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($acc) }
                        try { [void](Get-RealBoxSaveReport $acc (Join-Path $AccountsRoot $acc)) } catch {}
                        if ((Get-Command Test-IsBoxAssignedToActiveOrder -ErrorAction SilentlyContinue) -and (Test-IsBoxAssignedToActiveOrder $acc)) {
                            continue
                        }
                        Stop-SingleAccountBox $acc $true
                    }
                    [void](Invoke-SystemOptimizationPass $true $false)
                    $script:Orch.ActiveBoxes = @{}
                    $script:Orch.BatchStartIdx += $batch.Count
                    $script:Orch.Phase = "COOLDOWN"
                    $restSec = [Math]::Max(3, [int]$script:SysOptConfig.CycleRestSec)
                    $script:Orch.CooldownUntilUtc = $nowUtc.AddSeconds($restSec)
                    Write-AppLog "AUTO_MODE" ("[$modeLabel - V#" + $script:Orch.CycleNum + (U " | L\u00f4 ") + $script:Orch.BatchNum + "/" + $script:Orch.TotalBatches + (U "] H\u1ebft gi\u1edd -> \u0110\u00e3 t\u1eaft to\u00e0n b\u1ed9 ") + $batch.Count + (U " Box & chuy\u1ec3n l\u00f4 ti\u1ebfp theo."))
                    Refresh-AllBoxesGrid
                    return
                }

                $batchSpan = if ($batch.Count -le 2) { $batch -join ", " } else { $batch[0] + ".." + $batch[$batch.Count - 1] }
                $lblCycleStatus.ForeColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
                $lblCycleStatus.Text = $modeLabel + (U " \u2022 V#") + $script:Orch.CycleNum + (U " | L\u00f4 ") + $script:Orch.BatchNum + "/" + $script:Orch.TotalBatches + " ($batchSpan" + (U " \u2022 ") + $enteredCnt + "/" + $batch.Count + (U " v\u00e0o Game) | C\u00f2n l\u1ea1i: ") + (Format-CountdownMMSS $remSec)
            }
        }
        finally {
            $script:Orch.BusyTick = $false
        }
    })

$btnStartBox.Add_Click({
        if ($script:Orch.Active) {
            Stop-Orchestrator $false
            return
        }

        $modeIdx = [int]$cmbRunMode.SelectedIndex
        if ($modeIdx -eq 0 -or $modeIdx -eq 1) {
            Start-Orchestrator $modeIdx
            return
        }

        # Mode 2: Mo giu + Watchdog (Mo cac Box da chon va tu dong khoi dong/ket noi lai khi vang hoac mat ket noi)
        $selRawM2 = if ($dgvBox -and $dgvBox.SelectedRows) { $dgvBox.SelectedRows.Count } else { 0 }
        $targets = @(Get-TargetBoxQueueForAuto $false)
        if ($targets.Count -eq 0 -and $selRawM2 -eq 0 -and $script:SelectedAccName) {
            $metaM2 = Get-AccountMeta
            if ((Ensure-AccountMetaEntry $metaM2 $script:SelectedAccName).NoRun -ne $true) {
                $targets = @($script:SelectedAccName)
            }
        }
        if ($targets.Count -eq 0) {
            if ($selRawM2 -gt 0 -or $script:SelectedAccName) {
                [System.Windows.Forms.MessageBox]::Show((U "C\u00e1c Box \u0111ang ch\u1ecdn \u0111ang \u1edf tr\u1ea1ng th\u00e1i [Kh\u00f4ng ch\u1ea1y]!"), (U "Th\u00f4ng b\u00e1o"))
            } else {
                [System.Windows.Forms.MessageBox]::Show((U "Ch\u01b0a c\u00f3 Box n\u00e0o \u0111\u01b0\u1ee3c ch\u1ecdn!"), (U "Th\u00f4ng b\u00e1o"))
            }
            return
        }

        # Qua tai phan cung: so Box vuot nguong an toan (RAM/CPU) -> tu chuyen sang Xoay vong cuon chieu thay vi mo het 1 luc
        $safeCapM2 = Get-SafeMaxConcurrentBoxes
        if ($targets.Count -gt $safeCapM2) {
            Write-AppLog "AUTO_MODE" ((U "M\u00e1y ch\u1ec9 ch\u1ecbu t\u1ea3i an to\u00e0n t\u1ed1i \u0111a ") + $safeCapM2 + (U " Box c\u00f9ng l\u00fac (RAM/CPU). ") + $targets.Count + (U " Box -> T\u1ef1 chuy\u1ec3n sang Xoay v\u00f2ng cu\u1ed1n chi\u1ebfu ") + $safeCapM2 + (U " Box/l\u01b0\u1ee3t \u0111\u1ec3 ch\u1ed1ng gi\u1eadt lag."))
            try { $numBatchSize.Value = $safeCapM2 } catch {}
            Start-Orchestrator 0
            return
        }
        if (Get-Command Clear-BoxPureManualMode -ErrorAction SilentlyContinue) {
            foreach ($tAcc in $targets) {
                Clear-BoxPureManualMode $tAcc
            }
        }
        Start-BatchProxiesPrecheckThenContinue -TargetBoxes $targets -CallbackArg $targets -OnReady {
            param($targetsCapM2)
            $targetsCapM2 = @($targetsCapM2)
            $script:Orch.Active = $true
            $script:Orch.Mode = 2
            $script:Orch.OnboardingOneShot = $false
            $script:Orch.KeepBoxes = $targetsCapM2
            $script:Orch.BaseQueue = $targetsCapM2
            $script:Orch.RotateChars = [bool]($chkRotateChars -and $chkRotateChars.Checked)
            Sync-AllBoxesAutoRotateSave $script:Orch.RotateChars
            $script:Orch.CharPass = 1
            $script:Orch.CycleNum = 1
            $script:Orch.CurrentBatch = @()
            $script:Orch.ActiveBoxes = @{}
            $script:Orch.LaunchCursor = 0
            $script:Orch.NextLaunchAllowedUtc = [DateTime]::MinValue
            $script:Orch.Phase = "KEEP_ALIVE"
            $script:Orch.BusyTick = $false

            $btnStartBox.BackColor = [System.Drawing.Color]::FromArgb(30, 58, 118)
            $btnStartBox.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
            $btnStartBox.Text = U "T\u1ea1m d\u1eebng"
            $lblCycleStatus.ForeColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
            $lblCycleStatus.Text = (U "M\u1edf gi\u1eef & Theo d\u00f5i: B\u1eaft \u0111\u1ea7u m\u1edf ") + $targetsCapM2.Count + " Box..."
            Write-AppLog "AUTO_MODE" ((U "B\u1eaft \u0111\u1ea7u [M\u1edf gi\u1eef + T\u1ef1 k\u1ebft n\u1ed1i l\u1ea1i] cho ") + $targetsCapM2.Count + " Box: " + ($targetsCapM2 -join ", "))
            $cycleTimer.Interval = 500
            $cycleTimer.Start()
        }
    })

$btnStopSel.Add_Click({
        $targets = @()
        foreach ($r in $dgvBox.SelectedRows) {
            $targets += [string]$r.Cells["BoxName"].Value
        }
        if ($targets.Count -eq 0 -and $script:SelectedAccName) {
            $targets = @($script:SelectedAccName)
        }
        foreach ($accName in $targets) {
            Stop-SingleAccountBox $accName $false
            if (Get-Command Clear-BoxPureManualMode -ErrorAction SilentlyContinue) {
                Clear-BoxPureManualMode $accName
            }
            if ($script:Orch.ActiveBoxes -and $script:Orch.ActiveBoxes.ContainsKey($accName)) {
                [void]$script:Orch.ActiveBoxes.Remove($accName)
            }
            if ($script:Orch.KeepBoxes -and $script:Orch.KeepBoxes.Count -gt 0) {
                $script:Orch.KeepBoxes = @($script:Orch.KeepBoxes | Where-Object { $_ -ne $accName })
            }
            if ($script:Orch.CurrentBatch -and $script:Orch.CurrentBatch.Count -gt 0) {
                $script:Orch.CurrentBatch = @($script:Orch.CurrentBatch | Where-Object { $_ -ne $accName })
            }
            Write-AppLog $accName (U "\u0110\u00e3 d\u1eebng \u0111\u01a1n Box.")
        }
        Schedule-ZigpUiTimerOnce "grid_post_stopsel" 300 { Refresh-AllBoxesGrid -Force }
    })

$btnStopAll.Add_Click({
        Stop-Orchestrator $true
        if (Get-Command Clear-AllBoxesPureManualMode -ErrorAction SilentlyContinue) {
            Clear-AllBoxesPureManualMode
        }
        $shouldSyncStopAll = (Get-Command Test-ZigpShouldRunSync -ErrorAction SilentlyContinue) -and (Test-ZigpShouldRunSync)
        if ($shouldSyncStopAll) {
            Disable-AllBoxesAllAutomationFlags
        } else {
            Invoke-ZigpFeatureFlagSync -Feature "All" -Enabled $false -Control $form
        }
        Get-Process -Name "MASS", "limpcbrowser", "limpcbrowserex", "limpcsubexe" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        $sbieStart = Find-SandboxieStart
        if ($sbieStart) {
            $dirs = Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue
            foreach ($d in $dirs) {
                $boxName = $d.Name -replace '[^a-zA-Z0-9_]', '_'
                if (Test-SandboxieBoxDefined $boxName) {
                    if ("RoKAsyncEngine" -as [type]) {
                        [RoKAsyncEngine]::LaunchHiddenAsync($sbieStart, "/box:$boxName /terminate", "")
                    } else {
                        Start-Process -FilePath $sbieStart -ArgumentList "/box:$boxName /terminate" -WindowStyle Hidden -ErrorAction SilentlyContinue
                    }
                }
            }
        }
        $script:RunningProcsTime = [DateTime]::MinValue
        if ($shouldSyncStopAll) {
            [void](Sync-PendingLsDatPatch)
            Refresh-AllBoxesGrid
        } else {
            Schedule-ZigpUiTimerOnce "grid_post_stopall" 350 { Refresh-AllBoxesGrid -Force }
        }
        Write-AppLog "SYSTEM" (U "\u0110\u00e3 d\u1eebng ch\u1ebf \u0111\u1ed9 t\u1ef1 \u0111\u1ed9ng & \u0111\u00f3ng to\u00e0n b\u1ed9 c\u00e1c c\u1eeda s\u1ed5 Game.")
    })

$cmbFilterStatus.Add_SelectedIndexChanged({ Refresh-AllBoxesGrid })

$chkAutoSelectAll.Add_CheckedChanged({
        $script:SyncingSelectAll = $true
        try {
            if ($chkAutoSelectAll.Checked) {
                $dgvBox.SelectAll()
            }
            else {
                $dgvBox.ClearSelection()
                if ($dgvBox.Rows.Count -gt 0) { $dgvBox.Rows[0].Selected = $true }
            }
        }
        finally {
            $script:SyncingSelectAll = $false
        }
        $selCnt = $dgvBox.SelectedRows.Count
        $lblSelectedCount.Text = (U "\u0110\u00e3 ch\u1ecdn: ") + "$selCnt/$($dgvBox.Rows.Count)"
    })

$btnPauseLog.Add_Click({
        $script:LogPaused = -not $script:LogPaused
        $btnPauseLog.Text = if ($script:LogPaused) { (U "\u25b6 Ti\u1ebfp t\u1ee5c ghi log") } else { (U "\u23f8 T\u1ea1m d\u1eebng ghi log") }
    })
$btnClearLog.Add_Click({ $txtLog.Clear() })

# Context Menu Opening (Dynamic {N} + R4 State Machine) & 23 Click Handlers
$ctxMenu.Add_Opening({
    $targets = @(Get-SelectedBoxNamesFromGrid)
    $n = $targets.Count

    $miOpenBoxes.Text      = (U "M\u1edf ") + "$n Box"
    $miOpenLoginBoxes.Text = (U "M\u1edf v\u00e0 Login ") + "$n Box"
    $miCloseBoxes.Text     = (U "\u0110\u00f3ng ") + "$n Box"
    $miDeleteBoxes.Text    = (U "X\u00f3a ") + "$n box"
    $miWipeBoxData.Text    = (U "X\u00f3a d\u1eef li\u1ec7u ") + "$n box"

    if ($n -eq 0) {
        foreach ($mi in @(
            $miCopyEmail, $miCopyPass, $miCopyStatus, $miCopyProxy, $miCopyNote,
            $miEditProxy, $miEditNote, $miReadData, $miOpenBoxes, $miOpenLoginBoxes,
            $miBindMail, $miSetPassword, $miRenameGov, $miCityEditor, $miBirthdayGift,
            $miReloadGame, $miCloseBoxes, $miDeleteBoxes, $miWipeBoxData,
            $miPauseTasks, $miResumeTasks, $miDisableRun, $miAllowRun
        )) {
            if ($null -ne $mi) { $mi.Enabled = $false }
        }
        return
    }

    $runningMap = Get-RunningAccountProcesses $false
    $meta = Get-AccountMeta
    $anyRunning  = $false
    $anyStopped  = $false
    $anyPaused   = $false
    $anyUnpaused = $false
    $anyNoRun    = $false
    $anyAllowed  = $false

    foreach ($b in $targets) {
        if ($runningMap.ContainsKey($b)) { $anyRunning = $true } else { $anyStopped = $true }
        $en = Ensure-AccountMetaEntry $meta $b
        if ($en.TasksPaused -eq $true) { $anyPaused = $true } else { $anyUnpaused = $true }
        if ($en.NoRun -eq $true) { $anyNoRun = $true } else { $anyAllowed = $true }
    }

    $miCopyEmail.Enabled      = $true
    $miCopyPass.Enabled       = $true
    $miCopyStatus.Enabled     = $true
    $miCopyProxy.Enabled      = $true
    $miCopyNote.Enabled       = $true
    $miEditProxy.Enabled      = $true
    $miEditNote.Enabled       = $true
    $miReadData.Enabled       = $anyRunning
    $miOpenBoxes.Enabled      = $anyStopped
    $miOpenLoginBoxes.Enabled = $true
    $miBindMail.Enabled       = $true
    $miSetPassword.Enabled    = $true
    $miRenameGov.Enabled      = $true
    $miCityEditor.Enabled     = $true
    $miBirthdayGift.Enabled   = $true
    $miReloadGame.Enabled     = $anyRunning
    $miCloseBoxes.Enabled     = $anyRunning
    $miDeleteBoxes.Enabled    = $true
    $miWipeBoxData.Enabled    = $true
    $miPauseTasks.Enabled     = $anyUnpaused
    $miResumeTasks.Enabled    = $anyPaused
    $miDisableRun.Enabled     = $anyAllowed
    $miAllowRun.Enabled       = $anyNoRun
})

$miCopyEmail.Add_Click({ Copy-SelectedBoxesField "Email" })
$miCopyPass.Add_Click({ Copy-SelectedBoxesField "Pass" })
$miCopyStatus.Add_Click({ Copy-SelectedBoxesField "Status" })
$miCopyProxy.Add_Click({ Copy-SelectedBoxesField "Proxy" })
$miCopyNote.Add_Click({ Copy-SelectedBoxesField "Note" })

$miEditProxy.Add_Click({ [void](Show-BulkEditProxyDialog @(Get-SelectedBoxNamesFromGrid)) })
$miEditNote.Add_Click({ [void](Show-BulkEditNoteDialog @(Get-SelectedBoxNamesFromGrid)) })

$miReadData.Add_Click({
    $targets = @(Get-SelectedBoxNamesFromGrid)
    if ($targets.Count -eq 0) { return }
    $runningMap = Get-RunningAccountProcesses $true
    $runTargets = @($targets | Where-Object { $runningMap.ContainsKey($_) })
    if ($runTargets.Count -eq 0) {
        Write-AppLog "READ_DATA" (U "Kh\u00f4ng c\u00f3 Box n\u00e0o \u0111ang ch\u1ea1y \u0111\u1ec3 \u0111\u1ecdc d\u1eef li\u1ec7u.")
        return
    }

    $totChars = 0; $maxTh = 0
    $sumF = 0L; $sumW = 0L; $sumS = 0L; $sumG = 0L; $sumGem = 0L
    foreach ($acc in $runTargets) {
        if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($acc) }
        if ($script:BoxStaticCache) { [void]$script:BoxStaticCache.Remove($acc) }
        if ($script:ScoutStateFileCache) { [void]$script:ScoutStateFileCache.Remove($acc) }
        if ($script:ScoutMailReportCache) { [void]$script:ScoutMailReportCache.Remove($acc) }
        if ($script:LimpcTokenCache) {
            foreach ($tk in @($script:LimpcTokenCache.Keys)) {
                if ($tk -eq $acc -or $tk.StartsWith("$acc|", [System.StringComparison]::OrdinalIgnoreCase)) {
                    [void]$script:LimpcTokenCache.Remove($tk)
                }
            }
        }
        if ($script:LimpcStateCache) { [void]$script:LimpcStateCache.Remove($acc) }

        $accDir = Join-Path $AccountsRoot $acc
        $saveDir = Join-Path $accDir "save"
        if (Get-Command Sanitize-RoKSaveLogs -ErrorAction SilentlyContinue) {
            Sanitize-RoKSaveLogs $saveDir
        }
        $rep = Get-RealBoxSaveReport $acc $accDir $true
        [void](Get-BoxScoutSaveState $acc)
        if (Get-Command Get-BoxLogHealth -ErrorAction SilentlyContinue) {
            [void](Get-BoxLogHealth $acc)
        }
        if ($rep) {
            $totChars += @($rep.Characters).Count
            if ([int]$rep.MaxCityHall -gt $maxTh) { $maxTh = [int]$rep.MaxCityHall }
            $sumF += [long]$rep.Food
            $sumW += [long]$rep.Wood
            $sumS += [long]$rep.Stone
            $sumG += [long]$rep.Gold
            $sumGem += [long]$rep.Gem
        }
    }
    if ($script:SelectedAccName -and ($runTargets -contains $script:SelectedAccName)) {
        Load-CharactersForBox $script:SelectedAccName
    }
    Refresh-AllBoxesGrid
    Write-AppLog "READ_DATA" ((U "\u0110\u00e3 \u0111\u1ecdc d\u1eef li\u1ec7u ") + $runTargets.Count + " Box: " + $totChars + " NV, Max CH" + $maxTh + ", F=" + $sumF + " W=" + $sumW + " S=" + $sumS + " G=" + $sumG + " Gem=" + $sumGem)
})

$miOpenBoxes.Add_Click({
    $targets = @(Get-SelectedBoxNamesFromGrid)
    if ($targets.Count -eq 0) { return }
    $runningMap = Get-RunningAccountProcesses $true
    $stoppedTargets = @($targets | Where-Object { -not $runningMap.ContainsKey($_) })
    if ($stoppedTargets.Count -eq 0) { return }
    $meta = Get-AccountMeta
    foreach ($bn in $stoppedTargets) {
        if (Get-Command Set-BoxPureManualMode -ErrorAction SilentlyContinue) {
            [void](Set-BoxPureManualMode $bn $true $false)
        } elseif (Get-Command Disable-BoxAllPureManualAutomationFlags -ErrorAction SilentlyContinue) {
            Disable-BoxAllPureManualAutomationFlags $bn
        }
        $en = Ensure-AccountMetaEntry $meta $bn
        if ($en.TasksPaused -eq $true -and (Get-Command Sync-BoxTasksPausedFlag -ErrorAction SilentlyContinue)) {
            [void](Sync-BoxTasksPausedFlag $bn $true)
        }
    }
    if ($stoppedTargets.Count -eq 1) {
        $script:PureManualLaunchingBox = $stoppedTargets[0]
        try {
            Launch-AccountBox $stoppedTargets[0]
        } finally {
            $script:PureManualLaunchingBox = ""
        }
    } else {
        Start-SelectedBoxesStaggered @($stoppedTargets)
    }
    Refresh-AllBoxesGrid
})

$miOpenLoginBoxes.Add_Click({
    $targets = @(Get-SelectedBoxNamesFromGrid)
    if ($targets.Count -eq 0) { return }

    $metaLogSel = Get-AccountMeta
    $metaChanged = $false
    foreach ($bn in $targets) {
        $enSel = Ensure-AccountMetaEntry $metaLogSel $bn
        if ([string]$enSel.LoginStatus -eq "FAILED") {
            $enSel.LoginStatus = "PENDING"
            $enSel.LoginStatusReason = ""
            $metaLogSel[$bn] = $enSel
            $metaChanged = $true
        }
    }
    if ($metaChanged) { Save-AccountMeta $metaLogSel }

    $runMap = Get-RunningAccountProcesses $true
    $idleTargets = @()
    foreach ($bn in $targets) {
        if (Get-Command Set-BoxPureManualMode -ErrorAction SilentlyContinue) {
            [void](Set-BoxPureManualMode $bn $true $true)
        } elseif (Get-Command Disable-BoxAllPureManualAutomationFlags -ErrorAction SilentlyContinue) {
            Disable-BoxAllPureManualAutomationFlags $bn
        }
        if ($runMap.ContainsKey($bn)) {
            [void](Send-CredentialsToGame $bn)
        } else {
            $idleTargets += $bn
        }
    }
    if ($idleTargets.Count -gt 0) {
        Start-SelectedBoxesStaggered @($idleTargets)
    }
    Refresh-AllBoxesGrid
})

$miBindMail.Add_Click({ [void](Show-BindEmailDialog @(Get-SelectedBoxNamesFromGrid)) })
$miSetPassword.Add_Click({ [void](Show-SetPasswordDialog @(Get-SelectedBoxNamesFromGrid)) })
$miRenameGov.Add_Click({ [void](Show-RenameGovernorDialog @(Get-SelectedBoxNamesFromGrid)) })
$miCityEditor.Add_Click({ [void](Show-CityEditorDialog @(Get-SelectedBoxNamesFromGrid)) })
$miBirthdayGift.Add_Click({ [void](Show-BirthdayGiftDialog @(Get-SelectedBoxNamesFromGrid)) })

$miReloadGame.Add_Click({
    $targets = @(Get-SelectedBoxNamesFromGrid)
    if ($targets.Count -eq 0) { return }
    $runningMap = Get-RunningAccountProcesses $true
    $runTargets = @($targets | Where-Object { $runningMap.ContainsKey($_) })
    if ($runTargets.Count -eq 0) { return }

    $shouldSyncReload = (Get-Command Test-ZigpShouldRunSync -ErrorAction SilentlyContinue) -and (Test-ZigpShouldRunSync)
    if ($shouldSyncReload) {
        foreach ($acc in $runTargets) {
            Write-AppLog "RELOAD" ("[$acc] " + (U "\u0110ang load l\u1ea1i game (gi\u1eef nguy\u00ean c\u1edd Auto)..."))
            $script:PureManualReloadingBox = $acc
            try {
                [void](Invoke-ReloadGameBox $acc)
            } finally {
                $script:PureManualReloadingBox = ""
            }
            if ($script:Orch -and $script:Orch.Active -and $script:Orch.ActiveBoxes -and $script:Orch.ActiveBoxes.ContainsKey($acc)) {
                $nowRelUtc = [DateTime]::UtcNow
                $bstRel = $script:Orch.ActiveBoxes[$acc]
                $bstRel.LaunchUtc    = $nowRelUtc
                $bstRel.Entered      = $false
                $bstRel.EnteredUtc   = [DateTime]::MinValue
                $bstRel.WasRunning   = $false
                $bstRel.LastLogUtc   = $nowRelUtc
                $bstRel.MissingTicks = 0
                $bstRel.DiscSinceUtc = [DateTime]::MinValue
            }
        }
        Refresh-AllBoxesGrid
        return
    }

    foreach ($acc in $runTargets) {
        Write-AppLog "RELOAD" ("[$acc] " + (U "\u0110ang load l\u1ea1i game (gi\u1eef nguy\u00ean c\u1edd Auto)..."))
        Stop-SingleAccountBox $acc $true
    }
    $rldState = @{
        Queue   = New-Object System.Collections.Queue
        Current = ""
        Waits   = 0
    }
    foreach ($acc in $runTargets) { $rldState.Queue.Enqueue($acc) }
    if ($script:ReloadQueueTimer) {
        try { $script:ReloadQueueTimer.Stop(); $script:ReloadQueueTimer.Dispose() } catch {}
    }
    $script:ReloadQueueTimer = New-Object System.Windows.Forms.Timer
    $script:ReloadQueueTimer.Interval = 180
    $script:ReloadQueueTimer.Tag = $rldState
    $script:ReloadQueueTimer.Add_Tick({
        param($s, $e)
        $rs = $s.Tag
        try {
            if (-not $rs.Current) {
                if ($rs.Queue.Count -eq 0) {
                    $s.Stop(); $s.Dispose(); $script:ReloadQueueTimer = $null
                    Refresh-AllBoxesGrid -Force
                    return
                }
                $rs.Current = [string]$rs.Queue.Dequeue()
                $rs.Waits = 0
            }
            $acc = $rs.Current
            $runChk = Get-RunningAccountProcesses $true
            if ($runChk.ContainsKey($acc) -and $rs.Waits -lt 15) {
                $rs.Waits++
                return
            }
            $script:PureManualReloadingBox = $acc
            try {
                $isPureReload = (Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $acc)
                if ($isPureReload) {
                    if (Get-Command Disable-BoxAllPureManualAutomationFlags -ErrorAction SilentlyContinue) { Disable-BoxAllPureManualAutomationFlags $acc }
                    if (Get-Command Reset-BoxPureManualSeenState -ErrorAction SilentlyContinue) { Reset-BoxPureManualSeenState $acc }
                } elseif (Get-Command Sync-BoxAllAutomationFlags -ErrorAction SilentlyContinue) {
                    Sync-BoxAllAutomationFlags $acc
                }
                Launch-AccountBox $acc
            } finally {
                $script:PureManualReloadingBox = ""
            }
            if ($script:Orch -and $script:Orch.Active -and $script:Orch.ActiveBoxes -and $script:Orch.ActiveBoxes.ContainsKey($acc)) {
                $nowRelUtc = [DateTime]::UtcNow
                $bstRel = $script:Orch.ActiveBoxes[$acc]
                $bstRel.LaunchUtc    = $nowRelUtc
                $bstRel.Entered      = $false
                $bstRel.EnteredUtc   = [DateTime]::MinValue
                $bstRel.WasRunning   = $false
                $bstRel.LastLogUtc   = $nowRelUtc
                $bstRel.MissingTicks = 0
                $bstRel.DiscSinceUtc = [DateTime]::MinValue
            }
            $rs.Current = ""
            if ($rs.Queue.Count -eq 0) {
                $s.Stop(); $s.Dispose(); $script:ReloadQueueTimer = $null
                Refresh-AllBoxesGrid -Force
            }
        } catch {
            try { $s.Stop(); $s.Dispose() } catch {}
            $script:ReloadQueueTimer = $null
        }
    })
    $script:ReloadQueueTimer.Start()
})

$miCloseBoxes.Add_Click({
    $targets = @(Get-SelectedBoxNamesFromGrid)
    if ($targets.Count -eq 0) { return }
    foreach ($accName in $targets) {
        Stop-SingleAccountBox $accName $false
        if (Get-Command Clear-BoxPureManualMode -ErrorAction SilentlyContinue) {
            Clear-BoxPureManualMode $accName
        }
        if ($script:Orch.ActiveBoxes -and $script:Orch.ActiveBoxes.ContainsKey($accName)) {
            [void]$script:Orch.ActiveBoxes.Remove($accName)
        }
        if ($script:Orch.KeepBoxes -and $script:Orch.KeepBoxes.Count -gt 0) {
            $script:Orch.KeepBoxes = @($script:Orch.KeepBoxes | Where-Object { $_ -ne $accName })
        }
        if ($script:Orch.CurrentBatch -and $script:Orch.CurrentBatch.Count -gt 0) {
            $script:Orch.CurrentBatch = @($script:Orch.CurrentBatch | Where-Object { $_ -ne $accName })
        }
        Write-AppLog $accName (U "\u0110\u00e3 \u0111\u00f3ng \u0111\u01a1n Box.")
    }
    Schedule-ZigpUiTimerOnce "grid_post_close" 300 { Refresh-AllBoxesGrid -Force }
})

$miWipeBoxData.Add_Click({
    $targets = @(Get-SelectedBoxNamesFromGrid)
    if ($targets.Count -eq 0) { return }
    $promptTxt = if ($targets.Count -eq 1) {
        (U "X\u00f3a s\u1ea1ch d\u1eef li\u1ec7u c\u0169 & t\u1ea1o TK Kh\u00e1ch / IDFA m\u1edbi 100% cho [") + $targets[0] + "]?"
    } else {
        (U "X\u00f3a s\u1ea1ch d\u1eef li\u1ec7u c\u0169 & t\u1ea1o TK Kh\u00e1ch / IDFA m\u1edbi 100% cho ") + $targets.Count + (U " Box \u0111ang ch\u1ecdn?")
    }
    $ans = [System.Windows.Forms.MessageBox]::Show(
        $promptTxt,
        (U "X\u00e1c nh\u1eadn X\u00f3a d\u1eef li\u1ec7u Box"),
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Warning
    )
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }

    $shouldSyncWipe = (Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)
    if ($shouldSyncWipe -or (-not (Test-Path function:Start-ZigpUiBackgroundPsWork))) {
        foreach ($acc in $targets) {
            Stop-SingleAccountBox $acc $true
            $newEntry = Reset-BoxToFreshGuestIdentity $acc $true
            $newIdfa = if ($newEntry) { [string]$newEntry.Idfa } else { "" }
            Write-AppLog $acc ((U "\u0110\u00e3 x\u00f3a d\u1eef li\u1ec7u c\u0169 & c\u1ea5p IDFA TK Kh\u00e1ch m\u1edbi 100%: ") + $newIdfa)
        }
        Reload-SandboxieConfiguration
        Refresh-AllBoxesGrid
    } else {
        foreach ($acc in $targets) {
            Stop-SingleAccountBox $acc $true
        }
        $bgWipeScript = @'
param($accList, $ctxEnv)
$outList = @()
foreach ($acc in @($accList)) {
    if (-not $acc) { continue }
    $newEntry = Reset-BoxToFreshGuestIdentity $acc $true
    $newIdfa = if ($newEntry) { [string]$newEntry.Idfa } else { "" }
    $outList += @{ Acc = $acc; Idfa = $newIdfa }
}
Reload-SandboxieConfiguration
return $outList
'@
        Start-ZigpUiBackgroundPsWork -TaskKey "WipeBoxesBatch" -ScriptBody $bgWipeScript -Argument @($targets) -Control $form -ReplacePending -OnComplete {
            param($bgOut)
            $script:AccountMetaCache = $null
            $script:AccountMetaDiskTicks = 0
            $script:AccountMetaJsonLast = ""
            [void](Get-AccountMeta)
            $items = if ($bgOut -and $bgOut.Ok -and $bgOut.Result) { @($bgOut.Result) } else { @() }
            foreach ($it in $items) {
                if (-not $it -or (-not $it.Acc)) { continue }
                if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($it.Acc) }
                if ($script:BoxStaticCache) { [void]$script:BoxStaticCache.Remove($it.Acc) }
                Write-AppLog $it.Acc ((U "\u0110\u00e3 x\u00f3a d\u1eef li\u1ec7u c\u0169 & c\u1ea5p IDFA TK Kh\u00e1ch m\u1edbi 100%: ") + $it.Idfa)
            }
            Refresh-AllBoxesGrid -Force
        }
    }
})

$miPauseTasks.Add_Click({
    $targets = @(Get-SelectedBoxNamesFromGrid)
    if ($targets.Count -eq 0) { return }
    foreach ($acc in $targets) {
        [void](Sync-BoxTasksPausedFlag $acc $true)
    }
    Write-AppLog "TASKS" ((U "\u0110\u00e3 d\u1eebng t\u00e1c v\u1ee5 cho ") + $targets.Count + " Box.")
    Refresh-AllBoxesGrid
})

$miResumeTasks.Add_Click({
    $targets = @(Get-SelectedBoxNamesFromGrid)
    if ($targets.Count -eq 0) { return }
    foreach ($acc in $targets) {
        [void](Sync-BoxTasksPausedFlag $acc $false)
    }
    Write-AppLog "TASKS" ((U "\u0110\u00e3 ti\u1ebfp t\u1ee5c t\u00e1c v\u1ee5 cho ") + $targets.Count + " Box.")
    Refresh-AllBoxesGrid
})

$miDisableRun.Add_Click({
    $targets = @(Get-SelectedBoxNamesFromGrid)
    if ($targets.Count -eq 0) { return }
    $meta = Get-AccountMeta
    foreach ($acc in $targets) {
        $en = Ensure-AccountMetaEntry $meta $acc
        $en.NoRun = $true
        $meta[$acc] = $en
    }
    Save-AccountMeta $meta
    Write-AppLog "NORUN" ((U "\u0110\u00e3 \u0111\u00e1nh d\u1ea5u [Kh\u00f4ng ch\u1ea1y] cho ") + $targets.Count + " Box.")
    Refresh-AllBoxesGrid
})

$miAllowRun.Add_Click({
    $targets = @(Get-SelectedBoxNamesFromGrid)
    if ($targets.Count -eq 0) { return }
    $meta = Get-AccountMeta
    foreach ($acc in $targets) {
        $en = Ensure-AccountMetaEntry $meta $acc
        $en.NoRun = $false
        $meta[$acc] = $en
    }
    Save-AccountMeta $meta
    Write-AppLog "NORUN" ((U "\u0110\u00e3 [Cho ph\u00e9p ch\u1ea1y] cho ") + $targets.Count + " Box.")
    Refresh-AllBoxesGrid
})
function Invoke-DeleteSelectedBoxes {
    $targets = @()
    foreach ($r in $dgvBox.SelectedRows) {
        $bn = [string]$r.Cells["BoxName"].Value
        if ($bn) { $targets += $bn }
    }
    if ($targets.Count -eq 0 -and $script:SelectedAccName) {
        $targets = @($script:SelectedAccName)
    }
    if ($targets.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show((U "Ch\u01b0a c\u00f3 Box n\u00e0o \u0111\u01b0\u1ee3c ch\u1ecdn \u0111\u1ec3 x\u00f3a!"), (U "Th\u00f4ng b\u00e1o"))
        return
    }
    $targets = @($targets | Sort-Object { if ($_ -match '(\d+)$') { [int]$matches[1] } else { 9999 } })
    $msgTxt = if ($targets.Count -eq 1) {
        (U "B\u1ea1n c\u00f3 ch\u1eafc ch\u1eafn mu\u1ed1n X\u00d3A S\u1ea0CH Box [") + $targets[0] + (U "] (k\u00e8m Save, Sandboxie & IDFA c\u0169) kh\u1ecfi \u1ed5 c\u1ee9ng?")
    } else {
        (U "B\u1ea1n c\u00f3 ch\u1eafc ch\u1eafn mu\u1ed1n X\u00d3A S\u1ea0CH to\u00e0n b\u1ed9 ") + $targets.Count + (U " Box \u0111ang ch\u1ecdn (") + $targets[0] + ".." + $targets[$targets.Count - 1] + (U ") k\u00e8m d\u1eef li\u1ec7u c\u0169 kh\u1ecfi \u1ed5 c\u1ee9ng?")
    }
    $ans = [System.Windows.Forms.MessageBox]::Show(
        $msgTxt,
        (U "X\u00e1c nh\u1eadn X\u00f3a S\u1ea1ch Box"),
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Warning
    )
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }

    $shouldSyncDel = (Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)
    if ($shouldSyncDel -or (-not (Test-Path function:Start-ZigpUiBackgroundPsWork))) {
        foreach ($acc in $targets) {
            Stop-SingleAccountBox $acc $true
            if (Test-Path function:Clear-BoxPureManualMode) { Clear-BoxPureManualMode $acc }
            if ($script:Orch.ActiveBoxes -and $script:Orch.ActiveBoxes.ContainsKey($acc)) { [void]$script:Orch.ActiveBoxes.Remove($acc) }
            if ($script:Orch.KeepBoxes -and $script:Orch.KeepBoxes.Count -gt 0) { $script:Orch.KeepBoxes = @($script:Orch.KeepBoxes | Where-Object { $_ -ne $acc }) }
            if ($script:Orch.CurrentBatch -and $script:Orch.CurrentBatch.Count -gt 0) { $script:Orch.CurrentBatch = @($script:Orch.CurrentBatch | Where-Object { $_ -ne $acc }) }
            if ($script:Orch.Queue -and $script:Orch.Queue.Count -gt 0) { $script:Orch.Queue = @($script:Orch.Queue | Where-Object { $_ -ne $acc }) }
            Remove-AccountFolderSafely $acc
        }
        try {
            [void](Export-BoxesProxifierProfile (Join-Path $ConfigRoot "RoK_PerBox_Proxies.ppx"))
            [void](Export-BoxesProxiFyreConfig (Join-Path $ConfigRoot "app-config.json"))
            [void](Install-OrSyncProxiFyreService $false)
        } catch {}
        $script:SelectedAccName = ""
        if ($chkAutoSelectAll) { $chkAutoSelectAll.SetCheckedSilent($false) }
        Update-LeftFuncCards
        Refresh-AllBoxesGrid
        Write-AppLog "XOA_BOX" ((U "\u0110\u00e3 x\u00f3a s\u1ea1ch ") + $targets.Count + (U " Box & d\u1eef li\u1ec7u c\u0169 kh\u1ecfi \u1ed5 c\u1ee9ng."))
        return
    }

    foreach ($acc in $targets) {
        Stop-SingleAccountBox $acc $true
        if (Test-Path function:Clear-BoxPureManualMode) { Clear-BoxPureManualMode $acc }
        if ($script:Orch.ActiveBoxes -and $script:Orch.ActiveBoxes.ContainsKey($acc)) { [void]$script:Orch.ActiveBoxes.Remove($acc) }
        if ($script:Orch.KeepBoxes -and $script:Orch.KeepBoxes.Count -gt 0) { $script:Orch.KeepBoxes = @($script:Orch.KeepBoxes | Where-Object { $_ -ne $acc }) }
        if ($script:Orch.CurrentBatch -and $script:Orch.CurrentBatch.Count -gt 0) { $script:Orch.CurrentBatch = @($script:Orch.CurrentBatch | Where-Object { $_ -ne $acc }) }
        if ($script:Orch.Queue -and $script:Orch.Queue.Count -gt 0) { $script:Orch.Queue = @($script:Orch.Queue | Where-Object { $_ -ne $acc }) }
    }
    $script:SelectedAccName = ""
    if ($chkAutoSelectAll) { $chkAutoSelectAll.SetCheckedSilent($false) }

    $bgDelScript = @'
param($accList, $ctxEnv)
foreach ($acc in @($accList)) {
    if (-not $acc) { continue }
    Remove-AccountFolderSafely $acc
}
return @($accList).Count
'@
    Start-ZigpUiBackgroundPsWork -TaskKey "DeleteBoxesBatch" -ScriptBody $bgDelScript -Argument @($targets) -Control $form -ReplacePending -OnComplete {
        param($bgOut)
        $delCnt = if ($bgOut -and $bgOut.Ok -and $bgOut.Result) { [int]$bgOut.Result } else { 0 }
        $script:AccountMetaCache = $null
        $script:AccountMetaDiskTicks = 0
        $script:AccountMetaJsonLast = ""
        [void](Get-AccountMeta)
        if ($script:BoxReportCache) { $script:BoxReportCache.Clear() }
        if ($script:BoxStaticCache) { $script:BoxStaticCache.Clear() }
        if (Test-Path function:Install-OrSyncProxiFyreServiceAsync) {
            [void](Install-OrSyncProxiFyreServiceAsync -PromptBeforeAdmin $false -ForceSync $false -SkipLiveProbe $false -Control $form -TaskKey "DeleteBoxesPfSync")
        }
        Update-LeftFuncCards
        Refresh-AllBoxesGrid -Force
        Write-AppLog "XOA_BOX" ((U "\u0110\u00e3 x\u00f3a s\u1ea1ch ") + $delCnt + (U " Box & d\u1eef li\u1ec7u c\u0169 kh\u1ecfi \u1ed5 c\u1ee9ng."))
    }
}

if ($btnDeleteBox) { $btnDeleteBox.Add_Click({ Invoke-DeleteSelectedBoxes }) }
if ($miDeleteBoxes) { $miDeleteBoxes.Add_Click({ Invoke-DeleteSelectedBoxes }) }

$script:UiToggleCfgStamps = @{}
if ($ConfigRoot -and ("RoKWin32" -as [type])) {
    foreach ($pairCfg in @(
        @("Build", "build_config.json"),
        @("Research", "research_config.json"),
        @("Commander", "commander_config.json"),
        @("Rift", "rift_config.json"),
        @("Alliance", "alliance_config.json"),
        @("AllianceBuild", "alliance_build_config.json"),
        @("Clan", "clan_config.json"),
        @("Market", "market_config.json"),
        @("AutoUse", "autouse_config.json"),
        @("Gift", "gift_config.json")
    )) {
        $fpSeed = Join-Path $ConfigRoot $pairCfg[1]
        $stSeed = [RoKWin32]::GetFileStampFast($fpSeed)
        $script:UiToggleCfgStamps[$pairCfg[0]] = if ($stSeed) { $stSeed } else { "MISSING" }
    }
}
function Invoke-LoadFeatureConfigIfChanged([string]$cfgKey, [string]$fileName, [scriptblock]$loader) {
    if (-not $loader) { return }
    $fp = if ($ConfigRoot) { Join-Path $ConfigRoot $fileName } else { "" }
    $st = if ($fp -and ("RoKWin32" -as [type])) { [RoKWin32]::GetFileStampFast($fp) } else { "" }
    if ($st -and $script:UiToggleCfgStamps.ContainsKey($cfgKey) -and $script:UiToggleCfgStamps[$cfgKey] -eq $st) {
        return
    }
    if (-not $st -and $script:UiToggleCfgStamps.ContainsKey($cfgKey)) {
        return
    }
    & $loader
    $script:UiToggleCfgStamps[$cfgKey] = if ($st) { $st } else { "MISSING" }
}

# Merged Fog & Cave Explorer UI Events
$btnFogCaveGear.Add_Click({
        Show-ScoutCaveConfigDialog
        Update-LeftFuncCards
    })

$chkExploreFogCave.Add_CheckedChanged({
        Update-LeftFuncCards -StateOnly
        if ($script:SyncingChecks) { return }
        $isChecked = [bool]$chkExploreFogCave.Checked
        if ($isChecked) {
            $cfgSum = if (Test-Path function:Get-ScoutCaveConfigSummaryText) { Get-ScoutCaveConfigSummaryText } else { Get-CaveConfigSummaryText }
            Write-AppLog "DO_SUONG" ((U "\u0110\u00e3 B\u1eacT [D\u00f2 S\u01b0\u01a1ng & D\u00f2 Hang] [") + $cfgSum + (U "]: T\u1ef1 \u0111\u1ed9ng m\u1edf s\u01b0\u01a1ng, d\u00f2 hang, nh\u1eadn th\u01b0 r\u01b0\u01a1ng & qu\u00e0 L\u00e0ng b\u1ed9 l\u1ea1c ng\u1ea7m 100%."))
            Invoke-ZigpFeatureFlagSync -Feature "FogCave" -Enabled $true -Control $form -SyncFallback {
                Sync-AllBoxesAutoFogCaveSave $true
            } -OnComplete {
                if (-not $chkExploreFogCave -or (-not $chkExploreFogCave.Checked)) { return }
                $fogActive = [bool](Get-ActiveAutomationFeatureState).Fog
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    if ($fogActive) {
                        [void](Initialize-BoxScoutState $acc)
                    }
                    if (Test-Path function:Invoke-ScoutFogCaveStepForBox) {
                        Invoke-ScoutFogCaveStepForBox $acc $true
                    }
                }
            }
        }
        else {
            Write-AppLog "DO_SUONG" (U "\u0110\u00e3 T\u1eaeT [D\u00f2 S\u01b0\u01a1ng & D\u00f2 Hang] -> \u0110\u00e3 ng\u1eaft l\u1ec7nh d\u00f2 s\u01b0\u01a1ng, d\u00f2 hang & thu h\u1ed3i trinh s\u00e1t v\u1ec1 Tr\u1ea1i!")
            Invoke-ZigpFeatureFlagSync -Feature "FogCave" -Enabled $false -Control $form -SyncFallback {
                Sync-AllBoxesAutoFogCaveSave $false
            }
        }
    })

# Merged Auto-Farm & Auto-Harvest UI Events
$btnFarmGear.Add_Click({
        Show-FarmConfigDialog
        Update-LeftFuncCards
    })

$chkAutoFarm.Add_CheckedChanged({
        Update-LeftFuncCards -StateOnly
        if ($script:SyncingChecks) { return }
        if ($chkAutoFarm.Checked) {
            $cfgSum = if (Test-Path function:Get-FarmHarvestConfigSummaryText) { Get-FarmHarvestConfigSummaryText } else { Get-FarmConfigSummaryText }
            Write-AppLog "FARM_RSS" ((U "\u0110\u00e3 B\u1eacT [Auto \u0110i Farm & Thu Ho\u1ea1ch] [") + $cfgSum + (U "]: T\u1ef1 qu\u00e9t m\u1ecf t\u00e0i nguy\u00ean & thu ho\u1ea1ch s\u1ea3n xu\u1ea5t trong Th\u00e0nh ng\u1ea7m 100%."))
            Invoke-ZigpFeatureFlagSync -Feature "FarmHarvest" -Enabled $true -Control $form -SyncFallback {
                Sync-AllBoxesAutoFarmHarvestSave $true
            } -OnComplete {
                if (-not $chkAutoFarm -or (-not $chkAutoFarm.Checked)) { return }
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    if (Test-Path function:Invoke-AutoFarmHarvestStepForBox) {
                        Invoke-AutoFarmHarvestStepForBox $acc $true
                    }
                }
            }
        }
        else {
            Write-AppLog "FARM_RSS" (U "\u0110\u00e3 T\u1eaeT [Auto \u0110i Farm & Thu Ho\u1ea1ch] -> \u0110\u00e3 ng\u1eaft l\u1ec7nh \u0111i farm & thu ho\u1ea1ch trong Th\u00e0nh!")
            Invoke-ZigpFeatureFlagSync -Feature "FarmHarvest" -Enabled $false -Control $form -SyncFallback {
                Sync-AllBoxesAutoFarmHarvestSave $false
            }
        }
    })

# Auto-Barbarian ("Auto Danh Quai - Dieu Linh Vua Du & Nhan Qua") UI Events
$btnBarbGear.Add_Click({
        Show-AutoBarbConfigDialog
        Update-LeftFuncCards
    })

$chkAutoBarb.Add_CheckedChanged({
        Update-LeftFuncCards -StateOnly
        if ($script:SyncingChecks) { return }
        if ($chkAutoBarb.Checked) {
            $cfgSum = Get-BarbConfigSummaryText
            Write-AppLog "DANH_QUAI" ((U "\u0110\u00e3 B\u1eacT [Auto \u0110\u00e1nh Qu\u00e1i] [") + $cfgSum + (U "]: T\u1ef1 \u0111\u1ed9ng \u0111i\u1ec1u l\u00ednh v\u1eeba \u0111\u1ee7 \u0111\u00e1nh qu\u00e1i & nh\u1eadn qu\u00e0 ng\u1ea7m 100% (0 t\u1ed1n Gem)."))
            Invoke-ZigpFeatureFlagSync -Feature "Barb" -Enabled $true -Control $form -SyncFallback {
                Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    try { [void](Enable-BoxDirectAutoBarbSave $_.Name) } catch {}
                }
            } -OnComplete {
                if (-not $chkAutoBarb -or (-not $chkAutoBarb.Checked)) { return }
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    Invoke-AutoBarbStepForBox $acc $true
                }
            }
        }
        else {
            Write-AppLog "DANH_QUAI" (U "\u0110\u00e3 T\u1eaeT [Auto \u0110\u00e1nh Qu\u00e1i] -> \u0110\u00e3 ng\u1eaft l\u1ec7nh s\u0103n qu\u00e1i & thu qu\u00e2n \u0111ang \u0111\u1ee9ng ngo\u00e0i b\u1ea3n \u0111\u1ed3 v\u1ec1 Th\u00e0nh!")
            Invoke-ZigpFeatureFlagSync -Feature "Barb" -Enabled $false -Control $form -SyncFallback {
                Disable-AllBoxesAutoBarb
            }
        }
    })

# Auto-Train & Collect Troops UI Events
$btnTrainGear.Add_Click({
        Show-TrainConfigDialog
        Update-LeftFuncCards
    })

$chkAutoTrain.Add_CheckedChanged({
        Update-LeftFuncCards -StateOnly
        if ($script:SyncingChecks) { return }
        if ($chkAutoTrain.Checked) {
            $cfgSum = Get-TrainConfigSummaryText
            Write-AppLog "LUYEN_QUAN" ((U "\u0110\u00e3 B\u1eacT [T\u1ef1 Luy\u1ec7n & Nh\u1eadn L\u00ednh] [") + $cfgSum + (U "]: T\u1ef1 \u0111\u1ed9ng nh\u1eadn l\u00ednh xong & s\u1ea3n xu\u1ea5t l\u00ednh m\u1edbi ng\u1ea7m 100% (Kh\u00f4ng ti\u00eau Gem)."))
            Invoke-ZigpFeatureFlagSync -Feature "Train" -Enabled $true -Control $form -SyncFallback {
                Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    try { [void](Enable-BoxDirectAutoTrainSave $_.Name) } catch {}
                }
            } -OnComplete {
                if (-not $chkAutoTrain -or (-not $chkAutoTrain.Checked)) { return }
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    Invoke-AutoTrainStepForBox $acc $true
                }
            }
        }
        else {
            Write-AppLog "LUYEN_QUAN" (U "\u0110\u00e3 T\u1eaeT [T\u1ef1 Luy\u1ec7n & Nh\u1eadn L\u00ednh] -> \u0110\u00e3 ng\u1eaft l\u1ec7nh t\u1ef1 \u0111\u1ed9ng s\u1ea3n xu\u1ea5t v\u00e0 nh\u1eadn l\u00ednh!")
            Invoke-ZigpFeatureFlagSync -Feature "Train" -Enabled $false -Control $form -SyncFallback {
                Disable-AllBoxesAutoTrain
            }
        }
    })

# Auto-Build (Auto Xay) UI Events
$btnBuildGear.Add_Click({
        Show-BuildConfigDialog
        Update-LeftFuncCards
    })

$chkAutoBuild.Add_CheckedChanged({
        Update-LeftFuncCards -StateOnly
        if ($script:SyncingChecks) { return }
        if ($chkAutoBuild.Checked) {
            Invoke-LoadFeatureConfigIfChanged "Build" "build_config.json" { Load-BuildConfigFromDisk }
            $cfgSum = Get-BuildConfigSummaryText
            Write-AppLog "XAY_DUNG" ((U "\u0110\u00e3 B\u1eacT [Auto X\u00e2y] [") + $cfgSum + (U "]: Th\u1ee3 1 ch\u1ec9 x\u00e2y Nh\u00e0 Ch\u00ednh & \u0110K -> Th\u1ee3 2 \u01b0u ti\u00ean chu\u1ea9n b\u1ecb CT cho Nh\u00e0 Ch\u00ednh -> X\u00e2y \u0111\u1ec1u CT kh\u00e1c ng\u1ea7m 100% (0 Gem)."))
            Invoke-ZigpFeatureFlagSync -Feature "Build" -Enabled $true -Control $form -SyncFallback {
                Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    try { [void](Enable-BoxDirectAutoBuildSave $_.Name) } catch {}
                }
            } -OnComplete {
                if (-not $chkAutoBuild -or (-not $chkAutoBuild.Checked)) { return }
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    Invoke-AutoBuildStepForBox $acc $true
                }
            }
        }
        else {
            Write-AppLog "XAY_DUNG" (U "\u0110\u00e3 T\u1eaeT [Auto X\u00e2y] -> \u0110\u00e3 ng\u1eaft l\u1ec7nh t\u1ef1 \u0111\u1ed9ng x\u00e2y m\u1edbi v\u00e0 n\u00e2ng c\u1ea5p c\u00f4ng tr\u00ecnh!")
            Invoke-ZigpFeatureFlagSync -Feature "Build" -Enabled $false -Control $form -SyncFallback {
                Disable-AllBoxesAutoBuild
            }
        }
    })

# Auto-Research (Scheduled Academy Research) UI Events
$btnResearchGear.Add_Click({
        Show-ResearchConfigDialog
        Update-LeftFuncCards
    })

$chkAutoResearch.Add_CheckedChanged({
        Update-LeftFuncCards -StateOnly
        if ($script:SyncingChecks) { return }
        if ($chkAutoResearch.Checked) {
            Invoke-LoadFeatureConfigIfChanged "Research" "research_config.json" { Load-ResearchConfigFromDisk }
            $cfgSum = Get-ResearchConfigSummaryText
            Write-AppLog "NGHIEN_CUU" ((U "\u0110\u00e3 B\u1eacT [Nghi\u00ean C\u1ee9u Theo L\u1ecbch] [") + $cfgSum + (U "]: T\u1ef1 \u0111\u1ed9ng nghi\u00ean c\u1ee9u c\u00f4ng ngh\u1ec7 H\u1ecdc Vi\u1ec7n theo l\u1ecbch tr\u00ecnh, m\u1edf Pre-tech, nh\u1eadn nghi\u00ean c\u1ee9u xong & xin Tr\u1ee3 gi\u00fap Li\u00ean minh ng\u1ea7m 100% (0 t\u1ed1n Gem)."))
            Invoke-ZigpFeatureFlagSync -Feature "Research" -Enabled $true -Control $form -SyncFallback {
                Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    try { [void](Enable-BoxDirectAutoResearchSave $_.Name) } catch {}
                }
            } -OnComplete {
                if (-not $chkAutoResearch -or (-not $chkAutoResearch.Checked)) { return }
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    Invoke-AutoResearchStepForBox $acc $true
                }
            }
        }
        else {
            Write-AppLog "NGHIEN_CUU" (U "\u0110\u00e3 T\u1eaeT [Nghi\u00ean C\u1ee9u Theo L\u1ecbch] -> \u0110\u00e3 ng\u1eaft l\u1ec7nh t\u1ef1 \u0111\u1ed9ng nghi\u00ean c\u1ee9u theo l\u1ecbch tr\u00ecnh!")
            Invoke-ZigpFeatureFlagSync -Feature "Research" -Enabled $false -Control $form -SyncFallback {
                Disable-AllBoxesAutoResearch
            }
        }
    })

# Auto-AllianceBuild (<Xay Lien Minh>) UI Events
$btnAllianceBuildGear.Add_Click({
        Show-AllianceBuildConfigDialog
        Update-LeftFuncCards
    })

$chkAutoAllianceBuild.Add_CheckedChanged({
        Update-LeftFuncCards -StateOnly
        if ($script:SyncingChecks) { return }
        if ($chkAutoAllianceBuild.Checked) {
            Invoke-LoadFeatureConfigIfChanged "AllianceBuild" "alliance_build_config.json" { Load-AllianceBuildConfigFromDisk }
            $cfgSum = if (Get-Command Format-AllianceBuildConfigSummaryText -ErrorAction SilentlyContinue) { Format-AllianceBuildConfigSummaryText } else { "" }
            Write-AppLog "XAY_LM" ((U "\u0110\u00e3 B\u1eacT [X\u00e2y Li\u00ean Minh] [") + $cfgSum + (U "]: \u0110i\u1ec1u qu\u00e2n x\u00e2y c\u1edd, ph\u00e1o \u0111\u00e0i, b\u00e3i li\u00ean minh & Auto X\u00e2y B\u00e3i Li\u00ean Minh ng\u1ea7m 100% (0 Gem)."))
            Invoke-ZigpFeatureFlagSync -Feature "AllianceBuild" -Enabled $true -Control $form -SyncFallback {
                if (Get-Command Sync-AllBoxesAutoAllianceBuildSave -ErrorAction SilentlyContinue) {
                    Sync-AllBoxesAutoAllianceBuildSave $true
                }
            } -OnComplete {
                if (-not $chkAutoAllianceBuild -or (-not $chkAutoAllianceBuild.Checked)) { return }
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    Invoke-AutoAllianceBuildStepForBox $acc $true
                }
            }
        }
        else {
            Write-AppLog "XAY_LM" (U "\u0110\u00e3 T\u1eaeT [X\u00e2y Li\u00ean Minh] -> \u0110\u00e3 ng\u1eaft l\u1ec7nh x\u00e2y d\u1ef1ng c\u00f4ng tr\u00ecnh Li\u00ean minh!")
            Invoke-ZigpFeatureFlagSync -Feature "AllianceBuild" -Enabled $false -Control $form -SyncFallback {
                if (Get-Command Sync-AllBoxesAutoAllianceBuildSave -ErrorAction SilentlyContinue) {
                    Sync-AllBoxesAutoAllianceBuildSave $false
                }
            }
        }
    })

# Auto-Commander (Free Recruit, Upgrade & Talents) UI Events
$btnCommanderGear.Add_Click({
        Show-CommanderConfigDialog
        Update-LeftFuncCards
    })

$chkAutoCommander.Add_CheckedChanged({
        Update-LeftFuncCards -StateOnly
        if ($script:SyncingChecks) { return }
        if ($chkAutoCommander.Checked) {
            Invoke-LoadFeatureConfigIfChanged "Commander" "commander_config.json" { Load-CommanderConfigFromDisk }
            $cfgSum = Get-CommanderConfigSummaryText
            Write-AppLog "CHI_HUY" ((U "\u0110\u00e3 B\u1eacT [Tuy\u1ec3n & N\u00e2ng Ch\u1ec9 Huy] [") + $cfgSum + (U "]: Auto Tuy\u1ec3n d\u1ee5ng Mi\u1ec5n Ph\u00ed Qu\u00e1n R\u01b0\u1ee3u, n\u00e2ng C\u1ea5p/Sao/K\u1ef9 n\u0103ng & c\u1ed9ng Ti\u1ec1m n\u0103ng theo y\u00eau c\u1ea7u ng\u1ea7m 100% (0 t\u1ed1n Gem)."))
            Invoke-ZigpFeatureFlagSync -Feature "Commander" -Enabled $true -Control $form -SyncFallback {
                Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    try { [void](Enable-BoxDirectAutoCommanderSave $_.Name) } catch {}
                }
            } -OnComplete {
                if (-not $chkAutoCommander -or (-not $chkAutoCommander.Checked)) { return }
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    Invoke-AutoCommanderStepForBox $acc $true
                }
            }
        }
        else {
            Write-AppLog "CHI_HUY" (U "\u0110\u00e3 T\u1eaeT [Tuy\u1ec3n & N\u00e2ng Ch\u1ec9 Huy] -> \u0110\u00e3 ng\u1eaft l\u1ec7nh t\u1ef1 \u0111\u1ed9ng tuy\u1ec3n d\u1ee5ng v\u00e0 n\u00e2ng c\u1ea5p Ch\u1ec9 huy!")
            Invoke-ZigpFeatureFlagSync -Feature "Commander" -Enabled $false -Control $form -SyncFallback {
                Disable-AllBoxesAutoCommander
            }
        }
    })

# Auto-Rift (Con Duong Bao Thu / Path of Vengeance) UI Events
$btnRiftGear.Add_Click({
        Show-RiftConfigDialog
        Update-LeftFuncCards
    })

$chkAutoRift.Add_CheckedChanged({
        Update-LeftFuncCards -StateOnly
        if ($script:SyncingChecks) { return }
        if ($chkAutoRift.Checked) {
            Invoke-LoadFeatureConfigIfChanged "Rift" "rift_config.json" { Load-RiftConfigFromDisk }
            Write-AppLog "BAO_THU" ((U "\u0110\u00e3 B\u1eacT [PB Con \u0110\u01b0\u1eddng B\u00e1o Th\u00f9] (M\u1ee5c ti\u00eau M\u00e0n 1..") + $script:RiftConfig.MaxStage + (U "): Auto x\u1ebfp \u0111\u1ed9i m\u1ea1nh nh\u1ea5t + X2 + Auto Skill + T\u1ef1 qua m\u00e0n & nh\u1eadn qu\u00e0 AFK!"))
            Invoke-ZigpFeatureFlagSync -Feature "Rift" -Enabled $true -Control $form -SyncFallback {
                Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    try { [void](Enable-BoxDirectAutoRiftSave $_.Name) } catch {}
                }
            } -OnComplete {
                if (-not $chkAutoRift -or (-not $chkAutoRift.Checked)) { return }
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    Invoke-AutoRiftStepForBox $acc $true
                }
            }
        }
        else {
            Write-AppLog "BAO_THU" (U "\u0110\u00e3 T\u1eaeT [PB Con \u0110\u01b0\u1eddng B\u00e1o Th\u00f9] -> \u0110\u00e3 ng\u1eaft l\u1ec7nh t\u1ef1 \u0111\u1ed9ng \u0111i Ph\u00f3 B\u1ea3n v\u00e0 nh\u1eadn qu\u00e0 AFK!")
            Invoke-ZigpFeatureFlagSync -Feature "Rift" -Enabled $false -Control $form -SyncFallback {
                Disable-AllBoxesAutoRift
            }
        }
    })

# Auto-Alliance (Auto Help, Auto Donate Tech, Auto Claim Alliance Gifts) UI Events
$btnAllianceGear.Add_Click({
        Show-AllianceConfigDialog
        Update-LeftFuncCards
    })

$chkAutoAlliance.Add_CheckedChanged({
        Update-LeftFuncCards -StateOnly
        if ($script:SyncingChecks) { return }
        if ($chkAutoAlliance.Checked) {
            Invoke-LoadFeatureConfigIfChanged "Alliance" "alliance_config.json" { Load-AllianceConfigFromDisk }
            $cfgSum = Get-AllianceConfigSummaryText
            Write-AppLog "LIEN_MINH" ((U "\u0110\u00e3 B\u1eacT [Auto Li\u00ean Minh] [") + $cfgSum + (U "]: T\u1ef1 \u0111\u1ed9ng Tr\u1ee3 gi\u00fap \u0111\u1ed3ng \u0111\u1ed9i, T\u1eb7ng C\u00f4ng ngh\u1ec7 b\u1eb1ng T\u00e0i nguy\u00ean & Nh\u1eadn Qu\u00e0 t\u1eb7ng Li\u00ean minh ng\u1ea7m 100% (0 t\u1ed1n Gem)."))
            Invoke-ZigpFeatureFlagSync -Feature "Alliance" -Enabled $true -Control $form -SyncFallback {
                Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    try { [void](Enable-BoxDirectAutoAllianceSave $_.Name) } catch {}
                }
            } -OnComplete {
                if (-not $chkAutoAlliance -or (-not $chkAutoAlliance.Checked)) { return }
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    Invoke-AutoAllianceStepForBox $acc $true
                }
            }
        }
        else {
            Write-AppLog "LIEN_MINH" (U "\u0110\u00e3 T\u1eaeT [Auto Li\u00ean Minh] -> \u0110\u00e3 ng\u1eaft l\u1ec7nh t\u1ef1 \u0111\u1ed9ng Tr\u1ee3 gi\u00fap, T\u1eb7ng C\u00f4ng ngh\u1ec7 & Nh\u1eadn Qu\u00e0 Li\u00ean minh!")
            Invoke-ZigpFeatureFlagSync -Feature "Alliance" -Enabled $false -Control $form -SyncFallback {
                Disable-AllBoxesAutoAlliance
            }
        }
    })

# Clan Manager (Auto Create Alliance on Oldest Box per Server + Auto Invite + Auto Accept) UI Events
$btnClanGear.Add_Click({
        Show-ClanManagerDialog
        Update-LeftFuncCards
    })

$chkAutoClan.Add_CheckedChanged({
        Update-LeftFuncCards -StateOnly
        if ($script:SyncingChecks) { return }
        if ($chkAutoClan.Checked) {
            Invoke-LoadFeatureConfigIfChanged "Clan" "clan_config.json" { Load-ClanConfigFromDisk }
            $cfgSum = Get-ClanConfigSummaryText
            Write-AppLog "LIEN_MINH" ((U "\u0110\u00e3 B\u1eacT [Li\u00ean Minh] [") + $cfgSum + (U "]: Box t\u1ea1o l\u00e2u nh\u1ea5t m\u1ed7i Server t\u1ef1 t\u1ea1o LM & m\u1eddi c\u00e1c Box c\u00f9ng Server t\u1ef1 \u0111\u1ed3ng \u00fd gia nh\u1eadp."))
            Invoke-ZigpFeatureFlagSync -Feature "Clan" -Enabled $true -Control $form -SyncFallback {
                $grps = Get-ClanServerGroups $true
                foreach ($srv in $grps.Keys) {
                    $g = $grps[$srv]
                    foreach ($b in $g.Boxes) {
                        $rStr = if ($b.BoxName -eq $g.LeaderBox) { "LEADER" } else { "MEMBER" }
                        $inv  = if ($rStr -eq "LEADER") { $g.InvitePidsCsv } else { "" }
                        try { [void](Enable-BoxDirectAutoClanSave $b.BoxName $rStr $g.AllianceId $inv) } catch {}
                    }
                }
            } -OnComplete {
                if (-not $chkAutoClan -or (-not $chkAutoClan.Checked)) { return }
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    Invoke-AutoClanStepForBox $acc $true
                }
            }
        }
        else {
            Write-AppLog "LIEN_MINH" (U "\u0110\u00e3 T\u1eaeT [Li\u00ean Minh] -> \u0110\u00e3 ng\u1eaft l\u1ec7nh t\u1ef1 t\u1ea1o & m\u1eddi Li\u00ean minh c\u00f9ng Server!")
            Invoke-ZigpFeatureFlagSync -Feature "Clan" -Enabled $false -Control $form -SyncFallback {
                Disable-AllBoxesAutoClan
            }
        }
    })

# Auto-Market (Mysterious Merchant / Courier Station) UI Events
$btnMarketGear.Add_Click({
        Show-MarketConfigDialog
        Update-LeftFuncCards
    })

$chkAutoMarket.Add_CheckedChanged({
        Update-LeftFuncCards -StateOnly
        if ($script:SyncingChecks) { return }
        if ($chkAutoMarket.Checked) {
            Invoke-LoadFeatureConfigIfChanged "Market" "market_config.json" { Load-MarketConfigFromDisk }
            $cfgSum = Get-MarketConfigSummaryText
            Write-AppLog "AUTO_CHO" ((U "\u0110\u00e3 B\u1eacT [Auto Ch\u1ee3] [") + $cfgSum + (U "]: T\u1ef1 \u0111\u1ed9ng mua v\u1eadt ph\u1ea9m gi\u1ea3m gi\u00e1 t\u1ea1i C\u1eeda H\u00e0ng Th\u01b0\u01a1ng Nh\u00e2n B\u00ed \u1ea8n ng\u1ea7m 100%."))
            Invoke-ZigpFeatureFlagSync -Feature "Market" -Enabled $true -Control $form -SyncFallback {
                Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    try { [void](Enable-BoxDirectAutoMarketSave $_.Name) } catch {}
                }
            } -OnComplete {
                if (-not $chkAutoMarket -or (-not $chkAutoMarket.Checked)) { return }
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    Invoke-AutoMarketStepForBox $acc $true
                }
            }
        }
        else {
            Write-AppLog "AUTO_CHO" (U "\u0110\u00e3 T\u1eaeT [Auto Ch\u1ee3] -> \u0110\u00e3 ng\u1eaft l\u1ec7nh t\u1ef1 \u0111\u1ed9ng mua \u0111\u1ed3 Th\u01b0\u01a1ng Nh\u00e2n B\u00ed \u1ea8n!")
            Invoke-ZigpFeatureFlagSync -Feature "Market" -Enabled $false -Control $form -SyncFallback {
                Disable-AllBoxesAutoMarket
            }
        }
    })

$btnAutoUseGear.Add_Click({
        Show-AutoUseConfigDialog
        Update-LeftFuncCards
    })

$chkAutoUse.Add_CheckedChanged({
        Update-LeftFuncCards -StateOnly
        if ($script:SyncingChecks) { return }
        if ($chkAutoUse.Checked) {
            Invoke-LoadFeatureConfigIfChanged "AutoUse" "autouse_config.json" { Load-AutoUseConfigFromDisk }
            Invoke-LoadFeatureConfigIfChanged "Gift" "gift_config.json" { Load-GiftConfigFromDisk }
            $cfgSum = if (Test-Path function:Get-AutoUseGiftConfigSummaryText) { Get-AutoUseGiftConfigSummaryText } else { Get-AutoUseConfigSummaryText }
            Write-AppLog "AUTO_USE" ((U "\u0110\u00e3 B\u1eacT [Auto S\u1eed D\u1ee5ng & Nh\u1eadn Qu\u00e0] [") + $cfgSum + (U "] - 0 t\u1ed1n Gem."))
            Invoke-ZigpFeatureFlagSync -Feature "UseGift" -Enabled $true -Control $form -SyncFallback {
                Sync-AllBoxesAutoUseGiftSave $true
            } -OnComplete {
                if (-not $chkAutoUse -or (-not $chkAutoUse.Checked)) { return }
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    if (Test-Path function:Invoke-AutoGiftUseStepForBox) {
                        Invoke-AutoGiftUseStepForBox $acc $true
                    }
                }
            }
        }
        else {
            Write-AppLog "AUTO_USE" (U "\u0110\u00e3 T\u1eaeT [Auto S\u1eed D\u1ee5ng & Nh\u1eadn Qu\u00e0] -> \u0110\u00e3 ng\u1eaft l\u1ec7nh d\u00f9ng t\u00fai, b\u00f9a Buff & nh\u1eadn qu\u00e0 mi\u1ec5n ph\u00ed!")
            Invoke-ZigpFeatureFlagSync -Feature "UseGift" -Enabled $false -Control $form -SyncFallback {
                Sync-AllBoxesAutoUseGiftSave $false
            }
        }
    })

# Character Rotation (Nhom 5: Xoay Nhan Vat a1->a2, b1->b2 ... z1->z2) UI Events
$btnRotateCharGear.Add_Click({
        Show-CharacterRotationDialog
        Update-LeftFuncCards
    })

$chkRotateChars.Add_CheckedChanged({
        Update-LeftFuncCards -StateOnly
        if ($script:SyncingChecks) { return }
        $wantRot = [bool]$chkRotateChars.Checked
        $script:SysOptConfig.RotateCharacters = $wantRot
        if ($script:Orch) { $script:Orch.RotateChars = $wantRot }
        Save-SystemOptConfigToDisk
        Invoke-ZigpFeatureFlagSync -Feature "Rotate" -Enabled $wantRot -Control $form -SyncFallback {
            Sync-AllBoxesAutoRotateSave $wantRot
        }
        if ($wantRot) {
            $sumRot = Get-CharRotationSummaryText
            Write-AppLog "XOAY_NV" ((U "\u0110\u00e3 B\u1eacT [Xoay Nh\u00e2n V\u1eadt \u2605] [") + $sumRot + (U "]: Ch\u1ec9 m\u1edf nh\u00e2n v\u1eadt \u0110\u00c1NH SAO (\u2605) n\u1ed1i ti\u1ebfp t\u1eebng Box (a1->a2, b1->b2 ... z1->z2; n\u1ebfu Box ch\u01b0a c\u00f3 sao s\u1ebd t\u1ef1 g\u1eafn \u2605 t\u1ed1i \u0111a 2 NV cao nh\u1ea5t \u0111\u00e3 ch\u01a1i)!"))
        } else {
            Write-AppLog "XOAY_NV" (U "\u0110\u00e3 T\u1eaeT [Xoay Nh\u00e2n V\u1eadt].")
        }
    })

# Create Account & Phone Verification (Nhom 5: Tao) UI Events
$btnCreateAccGear.Add_Click({
        Show-CreateAccountPhoneDialog $script:SelectedAccName
        Update-LeftFuncCards
    })

$chkCreateAccPhone.Add_CheckedChanged({
        Update-LeftFuncCards -StateOnly
        if ($script:SyncingChecks) { return }
        $script:CreateAccountConfig.Enabled = [bool]$chkCreateAccPhone.Checked
        Save-CreateAccountConfigToDisk
        if ($chkCreateAccPhone.Checked) {
            $cfgSum = Get-CreateAccountConfigSummaryText
            Write-AppLog "TAO_TK" ((U "\u0110\u00e3 B\u1eacT [T\u1ea1o L\u00f4 Box & TK] [") + $cfgSum + (U "]: M\u1edf b\u1ea3ng t\u1ea1o h\u00e0ng lo\u1ea1t Box & TK m\u1edbi A->Z."))
            Show-CreateAccountPhoneDialog $script:SelectedAccName
            Update-LeftFuncCards
        }
        else {
            Write-AppLog "TAO_TK" (U "\u0110\u00e3 T\u1eaeT [T\u1ea1o L\u00f4 Box & TK].")
        }
    })

# Event Auto-Claim (Nhom 6: Event -> Nhan qua Regular Events / Claim Commanders) UI Events
$chkAutoEvent.Add_CheckedChanged({
        Update-LeftFuncCards -StateOnly
        if ($script:SyncingChecks) { return }
        if ($chkAutoEvent.Checked) {
            Write-AppLog "EVENT" (U "\u0110\u00e3 B\u1eacT [Event - Nh\u1eadn qu\u00e0]: T\u1ef1 \u0111\u1ed9ng qu\u00e9t L\u1ecbch S\u1ef1 Ki\u1ec7n & nh\u1eadn h\u1ebft qu\u00e0 trong Regular Events / Claim Commanders ng\u1ea7m 100% (0 t\u1ed1n Gem).")
            Invoke-ZigpFeatureFlagSync -Feature "Event" -Enabled $true -Control $form -SyncFallback {
                Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    try { [void](Enable-BoxDirectAutoEventSave $_.Name) } catch {}
                }
            } -OnComplete {
                if (-not $chkAutoEvent -or (-not $chkAutoEvent.Checked)) { return }
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    Invoke-AutoEventStepForBox $acc $true
                }
            }
        }
        else {
            Write-AppLog "EVENT" (U "\u0110\u00e3 T\u1eaeT [Event - Nh\u1eadn qu\u00e0] -> \u0110\u00e3 ng\u1eaft l\u1ec7nh t\u1ef1 \u0111\u1ed9ng nh\u1eadn qu\u00e0 Regular Events!")
            Invoke-ZigpFeatureFlagSync -Feature "Event" -Enabled $false -Control $form -SyncFallback {
                Disable-AllBoxesAutoEvent
            }
        }
    })

$script:ScoutTickBusy = $false
$script:ScoutSliceCursor = 0
$scoutTimer = New-Object System.Windows.Forms.Timer
$scoutTimer.Interval = 2500
$scoutTimer.Add_Tick({
        if ($script:ScoutTickBusy) { return }
        $script:ScoutTickBusy = $true
        try {
            if (Get-Command Invoke-AccountOpsLogPollStep -ErrorAction SilentlyContinue) {
                $opsChanged = Invoke-AccountOpsLogPollStep
                if ($opsChanged) {
                    Refresh-AllBoxesGrid
                }
            }
            if (Get-Command Invoke-OrderDeliveryLogPollStep -ErrorAction SilentlyContinue) {
                if (Invoke-OrderDeliveryLogPollStep) {
                    Refresh-AllBoxesGrid
                }
            }
            $running = Get-RunningAccountProcesses
            if ($null -eq $running) { $running = @{} }
            if (Get-Command Update-PureManualBoxProcessStates -ErrorAction SilentlyContinue) {
                Update-PureManualBoxProcessStates $running ([string]$script:PureManualLaunchingBox) ([string]$script:PureManualReloadingBox)
            }
            if ($running.Count -eq 0) { return }
            # Time-sliced round-robin (max 6 boxes per tick) so even 30-50 running boxes never freeze the UI thread
            $allRunKeys = @($running.Keys | Sort-Object)
            $maxPerTick = 6
            $takeCnt = [Math]::Min($maxPerTick, $allRunKeys.Count)
            if ($script:ScoutSliceCursor -ge $allRunKeys.Count) { $script:ScoutSliceCursor = 0 }
            $sliceAccs = @()
            for ($si = 0; $si -lt $takeCnt; $si++) {
                $sliceAccs += $allRunKeys[($script:ScoutSliceCursor + $si) % $allRunKeys.Count]
            }
            $script:ScoutSliceCursor = ($script:ScoutSliceCursor + $takeCnt) % $allRunKeys.Count
            if ((-not ((Get-Command Test-ZigpShouldRunSync -ErrorAction SilentlyContinue) -and (Test-ZigpShouldRunSync))) -and (Get-Command Update-TelemetrySnapshotCache -ErrorAction SilentlyContinue)) {
                [void](Update-TelemetrySnapshotCache -BoxNames $sliceAccs -Control $form)
            }
            foreach ($acc in $sliceAccs) {
                $isPureBox = (Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $acc)
                if ($isPureBox) {
                    $isPureLoginOnly = (Get-Command Test-IsBoxPureLoginOnlyMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureLoginOnlyMode $acc)
                    if ($isPureLoginOnly) {
                        $authPure = $null
                        if (Get-Command Get-BoxAuthLifecycleState -ErrorAction SilentlyContinue) {
                            try { $authPure = Get-BoxAuthLifecycleState $acc } catch {}
                        }
                        $hasLaunchStamp = ($script:BoxLastLaunchUtc -and $script:BoxLastLaunchUtc.ContainsKey($acc))
                        $pureLaunchUtc = if ($hasLaunchStamp) { [DateTime]$script:BoxLastLaunchUtc[$acc] } else { [DateTime]::UtcNow.AddMinutes(-5) }
                        $telPure = $null
                        if (Get-Command Get-LiveSessionBoxTelemetry -ErrorAction SilentlyContinue) {
                            try { $telPure = Get-LiveSessionBoxTelemetry $acc $pureLaunchUtc (-not $hasLaunchStamp) } catch {}
                        }
                        $enteredPure = [bool]($telPure -and $telPure.EnteredGame)
                        if ($enteredPure -or ($null -ne $authPure -and (($authPure.IsLoginDone -and (-not $authPure.IsGuest) -and $authPure.HasToken) -or $authPure.IsFailed))) {
                            if (Get-Command Set-BoxPureLoginOnlyFlag -ErrorAction SilentlyContinue) {
                                [void](Set-BoxPureLoginOnlyFlag $acc $false)
                            }
                        } else {
                            Invoke-AutoAcceptSdkEulaForBox $acc
                        }
                    }
                    continue
                }
                Invoke-BoxAutomationSteps $acc $false
            }
        }
        finally {
            $script:ScoutTickBusy = $false
        }
    })
if ($env:ZIGP_TEST_MODE -ne "1") {
    $scoutTimer.Start()
}

function Poll-RealGameLogs {
    if (-not $chkLiveLogTail.Checked) { return }
    $runMap = Get-RunningAccountProcesses $false
    if ($null -eq $runMap -or $runMap.Count -eq 0) { return }
    foreach ($acc in @($runMap.Keys)) {
        $accFull = Join-Path $AccountsRoot $acc
        $logPath = Join-Path $accFull "save\log.txt"
        if ([System.IO.File]::Exists($logPath)) {
            try {
                $rep = Get-RealBoxSaveReport $acc $accFull
                if ($rep.LastGameAction) {
                    $normAct = ($rep.LastGameAction -replace '\(1/\d+.*\)', '(AutoFog)')
                    $key = "$acc|$normAct|$($rep.TutorialState)"
                    if ($script:LastLogLineMap[$acc] -ne $key) {
                        $script:LastLogLineMap[$acc] = $key
                        $extra = ""
                        if ($rep.Characters.Count -gt 0) {
                            $cLog = $rep.Characters[0]
                            $prefLogRole = if ($rep.ActiveRoleId) { $rep.ActiveRoleId } elseif ($rep.TargetRoleId) { $rep.TargetRoleId } else { "" }
                            if ($prefLogRole) {
                                foreach ($cIt in $rep.Characters) {
                                    if ([string]$cIt.RoleId -eq [string]$prefLogRole) { $cLog = $cIt; break }
                                }
                            }
                            $extra = " | RoleID: $($cLog.RoleId) ($($cLog.Server), $($cLog.CityHallText))"
                        }
                        if ($rep.TutorialState) { $extra += " | $($rep.TutorialState)" }
                        Write-AppLog $acc ((U "Tr\u1ea1ng th\u00e1i th\u1ef1c t\u1ebf t\u1eeb save\\log.txt: ") + $rep.LastGameAction + $extra)
                    }
                }
            }
            catch {}
        }
    }
}

$script:McpCmdFile        = Join-Path $LogsRoot "mcp_cmd.json"
$script:McpStateFile      = Join-Path $LogsRoot "mcp_state.json"
$script:LastMcpExportUtc  = [DateTime]::MinValue

function Update-McpDiagnosticsBridge([bool]$forceExport = $false) {
    try {
        $executedCmd = $false
        # 1. Process incoming agent command if present (fast O(1) File.Exists check)
        if ([System.IO.File]::Exists($script:McpCmdFile)) {
            $executedCmd = $true
            $rawCmd = [System.IO.File]::ReadAllText($script:McpCmdFile, [System.Text.Encoding]::UTF8)
            Remove-Item -Path $script:McpCmdFile -Force -ErrorAction SilentlyContinue
            if ($rawCmd -and $rawCmd.Trim().Length -gt 2) {
                $cmdObj = $rawCmd | ConvertFrom-Json
                $act = if ($cmdObj.action) { [string]$cmdObj.action } else { "" }
                $targetBox = if ($cmdObj.box) { [string]$cmdObj.box } else { "" }
                switch ($act.ToUpperInvariant()) {
                    "LAUNCH_BOX" {
                        if ($targetBox) { Launch-AccountBox $targetBox }
                    }
                    "STOP_BOX" {
                        if ($targetBox) { Stop-SingleAccountBox $targetBox $true }
                    }
                    "START_AUTO" {
                        $mIdx = if ($null -ne $cmdObj.mode) { [int]$cmdObj.mode } else { [int]$cmbRunMode.SelectedIndex }
                        if (Get-Command Clear-BoxPureManualMode -ErrorAction SilentlyContinue) {
                            $selRawMcp = if ($dgvBox -and $dgvBox.SelectedRows) { $dgvBox.SelectedRows.Count } else { 0 }
                            $mcpQ = if ($mIdx -eq 1) { @(Get-TargetBoxQueueForAuto $false) } else { @(Get-TargetBoxQueueForAuto $true) }
                            if ($mcpQ.Count -eq 0 -and $mIdx -eq 1 -and $selRawMcp -eq 0) {
                                $mcpQ = @(Get-TargetBoxQueueForAuto $true)
                            }
                            foreach ($qAcc in $mcpQ) {
                                Clear-BoxPureManualMode $qAcc
                            }
                        }
                        Start-Orchestrator $mIdx
                    }
                    "STOP_AUTO" {
                        Stop-Orchestrator $false
                    }
                    "GUEST_LOGIN" {
                        if ($targetBox) {
                            $metaCmd = Get-AccountMeta
                            $enCmd = Ensure-AccountMetaEntry $metaCmd $targetBox
                            $isGuestCmd = if (Get-Command Test-IsBoxGuestAutoAccount -ErrorAction SilentlyContinue) {
                                Test-IsBoxGuestAutoAccount $enCmd
                            } else {
                                ([string]$enCmd.OnboardingMode -ne "EXISTING") -and ([string]::IsNullOrWhiteSpace([string]$enCmd.Username) -or [string]::IsNullOrWhiteSpace([string]$enCmd.Password))
                            }
                            if (-not $isGuestCmd) {
                                Write-AppLog $targetBox (U "[C\u1ea3nh b\u00e1o] T\u1eeb ch\u1ed1i l\u1ec7nh GUEST_LOGIN v\u00ec Box \u0111ang c\u1ea5u h\u00ecnh t\u00e0i kho\u1ea3n Email/M\u1eadt kh\u1ea9u!")
                            } else {
                                [void](Invoke-GuestQuickLoginForBox $targetBox)
                            }
                        }
                    }
                    "CREDENTIAL_LOGIN" {
                        if ($targetBox) { [void](Send-CredentialsToGame $targetBox "EXISTING") }
                    }
                    "RETRY_LOGIN" {
                        if ($targetBox) {
                            if (Get-Command Update-BoxLoginStatus -ErrorAction SilentlyContinue) {
                                [void](Update-BoxLoginStatus $targetBox "PENDING" "" $true)
                            }
                            $runRetry = Get-RunningAccountProcesses $true
                            if ($runRetry.ContainsKey($targetBox)) {
                                [void](Send-CredentialsToGame $targetBox)
                            } else {
                                Launch-AccountBox $targetBox
                            }
                        }
                    }
                    "CAPTURE_BOX" {
                        if ($targetBox) {
                            $runMap = Get-RunningAccountProcesses $true
                            if ($runMap.ContainsKey($targetBox)) {
                                $h = $runMap[$targetBox].Handle
                                $sdkSt = Get-BoxCurrentLimpcState $targetBox
                                $resCef = [RoKWin32]::ResolveCefInputWindow($h, $sdkSt.CefHwnd)
                                $sbCls = New-Object System.Text.StringBuilder 256
                                if ($resCef -ne [IntPtr]::Zero) { [void][RoKWin32]::GetClassName($resCef, $sbCls, 256) }
                                $capH = $h
                                $rcCap = New-Object RoKWin32+RECT
                                if ([RoKWin32]::GetClientRect($capH, [ref]$rcCap)) {
                                    $cw = [Math]::Max(100, $rcCap.Right - $rcCap.Left)
                                    $ch = [Math]::Max(100, $rcCap.Bottom - $rcCap.Top)
                                    Write-AppLog $targetBox "[MCP_CAPTURE] GameHwnd=$h CefLog=$($sdkSt.CefHwnd) Resolved=$resCef Class=$($sbCls.ToString()) Size=${cw}x${ch}"
                                    $ptScr = New-Object RoKWin32+POINT
                                    [void][RoKWin32]::ClientToScreen($capH, [ref]$ptScr)
                                    $bmp = New-Object System.Drawing.Bitmap($cw, $ch)
                                    $g = [System.Drawing.Graphics]::FromImage($bmp)
                                    try {
                                        $g.CopyFromScreen($ptScr.X, $ptScr.Y, 0, 0, (New-Object System.Drawing.Size($cw, $ch)))
                                    } finally {
                                        $g.Dispose()
                                    }
                                    $outShot = Join-Path $LogsRoot "mcp_shot_${targetBox}.png"
                                    $bmp.Save($outShot, [System.Drawing.Imaging.ImageFormat]::Png)
                                    $bmp.Dispose()
                                }
                            }
                        }
                    }
                }
            }
        }

        # 2. Export live telemetry snapshot ONLY when requested by an active MCP command (zero overhead on normal user PCs)
        if ((-not $forceExport) -and (-not $executedCmd)) {
            return
        }
        $script:LastMcpExportUtc = [DateTime]::UtcNow
        $runMap = Get-RunningAccountProcesses
        $boxesSnap = [ordered]@{}
        $allDirs = @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | Sort-Object {
                if ($_.Name -match '(\d+)$') { [int]$matches[1] } else { 9999 }
            })
        $metaSnap = Get-AccountMeta
        foreach ($d in $allDirs) {
            $bn = $d.Name
            $isRun = $runMap.ContainsKey($bn)
            $enSnap = Ensure-AccountMetaEntry $metaSnap $bn
            $sdkSt = if ($isRun) { Get-BoxCurrentLimpcState $bn } else { @{ Page = ""; MainReady = $false; NeedsManualAuth = $false; ManualAuthKind = ""; AuthErrorCode = ""; CefHwnd = [IntPtr]::Zero; GameHwnd = [IntPtr]::Zero } }
            $rep = Get-RealBoxSaveReport $bn $d.FullName
            $hwndVal = if ($isRun) { [int64]$runMap[$bn].Handle } else { 0 }
            $sbT = New-Object System.Text.StringBuilder 256
            if ($hwndVal -gt 0) { [void][RoKWin32]::GetWindowText([IntPtr]$hwndVal, $sbT, 256) }
            $boxesSnap[$bn] = [ordered]@{
                Running         = [bool]$isRun
                PID             = if ($isRun) { [int]$runMap[$bn].PID } else { 0 }
                Hwnd            = $hwndVal
                WinTitle        = $sbT.ToString()
                CefHwnd         = [int64]$sdkSt.CefHwnd
                GameHwndInLog   = [int64]$sdkSt.GameHwnd
                SdkPage         = [string]$sdkSt.Page
                SdkMainReady    = [bool]$sdkSt.MainReady
                OnboardingMode  = [string]$enSnap.OnboardingMode
                LoginStatus     = [string]$enSnap.LoginStatus
                NeedsManualAuth = [bool]$sdkSt.NeedsManualAuth
                ManualAuthKind  = [string]$sdkSt.ManualAuthKind
                AuthErrorCode   = [string]$sdkSt.AuthErrorCode
                HasToken        = [bool]$rep.HasLoginToken
                AppUid          = [string]$rep.AppUid
                ActiveRoleId    = [string]$rep.ActiveRoleId
                CharCount       = [int]$rep.Characters.Count
                LastAction      = [string]$rep.LastGameAction
            }
        }
        $snapObj = [ordered]@{
            Timestamp = [DateTime]::Now.ToString("yyyy-MM-dd HH:mm:ss")
            OrchPhase = [string]$script:Orch.Phase
            OrchActive = [bool]$script:Orch.Active
            RunningCount = [int]$runMap.Count
            Boxes = $boxesSnap
        }
        $jsonSnap = $snapObj | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText($script:McpStateFile, $jsonSnap, (New-Object System.Text.UTF8Encoding($false)))
    }
    catch {}
}

if ($env:ZIGP_TEST_MODE -ne "1") {
    Sync-NativeAutoArranger $true
}
$script:WinArrangeTickBusy = $false
$winArrangeTimer = New-Object System.Windows.Forms.Timer
$winArrangeTimer.Interval = 2500
$winArrangeTimer.Add_Tick({
        if ($script:WinArrangeTickBusy) { return }
        $script:WinArrangeTickBusy = $true
        try {
            Invoke-WindowAutoArrangeTick
        } finally {
            $script:WinArrangeTickBusy = $false
        }
    })
if ($env:ZIGP_TEST_MODE -ne "1") {
    $winArrangeTimer.Start()
}

$uiDrainTimer = New-Object System.Windows.Forms.Timer
$uiDrainTimer.Interval = 250
$uiDrainTimer.Add_Tick({
        try {
            if (Get-Command Flush-QueuedAppLogs -ErrorAction SilentlyContinue) { Flush-QueuedAppLogs }
            if (Get-Command Invoke-ZigpUiDrain -ErrorAction SilentlyContinue) { [void](Invoke-ZigpUiDrain 128) }
        } catch {}
    })
if ($env:ZIGP_TEST_MODE -ne "1") {
    $uiDrainTimer.Start()
}

$script:TickCount = 0
$script:MainTimerBusy = $false
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 8000
$timer.Add_Tick({
        if ($script:MainTimerBusy) { return }
        $script:MainTimerBusy = $true
        try {
            if (Get-Command Flush-QueuedAppLogs -ErrorAction SilentlyContinue) { Flush-QueuedAppLogs }
            $script:TickCount++
            [void](Invoke-SystemOptimizationPass $false $false)
            $runCntNow = if ($script:RunningProcsCache) { $script:RunningProcsCache.Count } else { 0 }
            $wantIntv = if ($runCntNow -ge 10) { 12000 } else { 8000 }
            if ($timer.Interval -ne $wantIntv) { $timer.Interval = $wantIntv }
            if ($null -ne $dgvBox -and (-not $dgvBox.IsCurrentCellInEditMode)) {
                Refresh-AllBoxesGrid
                Poll-RealGameLogs
            }
            Update-McpDiagnosticsBridge
        } catch {}
        finally {
            $script:MainTimerBusy = $false
        }
    })
if ($env:ZIGP_TEST_MODE -ne "1") {
    $timer.Start()
}

# Defer background ProxiFyre startup sync until AFTER MainForm renders so UI opens instantly (0 startup freeze)
$script:PfBootSyncDone = $false
$form.Add_Shown({
        if ($script:PfBootSyncDone) { return }
        $pfBootTimer = New-Object System.Windows.Forms.Timer
        $pfBootTimer.Interval = 300
        $pfBootTimer.Add_Tick({
                param($sender, $e)
                try {
                    if ($sender) {
                        $sender.Stop()
                        $sender.Dispose()
                    }
                } catch {}
                if ($script:PfBootSyncDone) { return }
                $script:PfBootSyncDone = $true
                try {
                    if ((Test-Path function:Install-OrSyncProxiFyreServiceAsync) -and (-not ((Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)))) {
                        [void](Install-OrSyncProxiFyreServiceAsync -PromptBeforeAdmin $false -ForceSync $false -SkipLiveProbe $true -Control $form -TaskKey "BootProxiFyreSync" -OnComplete {
                            param($pxStartup)
                            if ($pxStartup -and $pxStartup.Ok) {
                                Write-AppLog "PROXY" $pxStartup.Message
                            }
                        })
                    } else {
                        $pxStartup = Install-OrSyncProxiFyreService $false $false $true
                        if ($pxStartup.Ok) {
                            Write-AppLog "PROXY" $pxStartup.Message
                        }
                    }
                } catch {}
            })
        $pfBootTimer.Start()
    })

# Ensure all automation features are OFF by default on cold startup; if MASS.exe is already running with flags, sync checkboxes (single-pass O(N) scan)
try {
    $runOnBoot = Get-RunningAccountProcesses $true
    $restoredAnyFlag = $false
    if ($runOnBoot.Count -gt 0) {
        $script:SyncingChecks = $true
        foreach ($rAcc in $runOnBoot.Keys) {
            $svDir = Join-Path $AccountsRoot "$rAcc\save"
            if ([System.IO.File]::Exists((Join-Path $svDir "autofog.on")) -or [System.IO.File]::Exists((Join-Path $svDir "autocave.on"))) { $chkExploreFogCave.Checked = $true; $restoredAnyFlag = $true }
            if ([System.IO.File]::Exists((Join-Path $svDir "autofarm.on")) -or [System.IO.File]::Exists((Join-Path $svDir "autoharvest.on"))) { $chkAutoFarm.Checked = $true; $restoredAnyFlag = $true }
            if ([System.IO.File]::Exists((Join-Path $svDir "autobarb.on"))) { $chkAutoBarb.Checked = $true; $restoredAnyFlag = $true }
            if ([System.IO.File]::Exists((Join-Path $svDir "autotrain.on"))) { $chkAutoTrain.Checked = $true; $restoredAnyFlag = $true }
            if ([System.IO.File]::Exists((Join-Path $svDir "autobuild.on"))) { $chkAutoBuild.Checked = $true; $restoredAnyFlag = $true }
            if ([System.IO.File]::Exists((Join-Path $svDir "autoresearch.on"))) { $chkAutoResearch.Checked = $true; $restoredAnyFlag = $true }
            if ([System.IO.File]::Exists((Join-Path $svDir "autocommander.on"))) { $chkAutoCommander.Checked = $true; $restoredAnyFlag = $true }
            if ([System.IO.File]::Exists((Join-Path $svDir "autorift.on"))) { $chkAutoRift.Checked = $true; $restoredAnyFlag = $true }
            if ([System.IO.File]::Exists((Join-Path $svDir "autogift.on")) -or [System.IO.File]::Exists((Join-Path $svDir "autouse.on"))) { $chkAutoUse.Checked = $true; $restoredAnyFlag = $true }
            if ([System.IO.File]::Exists((Join-Path $svDir "autoalliance.on"))) { $chkAutoAlliance.Checked = $true; $restoredAnyFlag = $true }
            if ([System.IO.File]::Exists((Join-Path $svDir "autoalli_build.on"))) { $chkAutoAllianceBuild.Checked = $true; $restoredAnyFlag = $true }
            if ([System.IO.File]::Exists((Join-Path $svDir "autoclan.on"))) { $chkAutoClan.Checked = $true; $restoredAnyFlag = $true }
            if ([System.IO.File]::Exists((Join-Path $svDir "automarket.on"))) { $chkAutoMarket.Checked = $true; $restoredAnyFlag = $true }
            if ([System.IO.File]::Exists((Join-Path $svDir "autoevent.on"))) { $chkAutoEvent.Checked = $true; $restoredAnyFlag = $true }
        }
        $script:SyncingChecks = $false
        Update-LeftFuncCards
    }
    if (-not $restoredAnyFlag) {
        $flagNames = @("autofog.on","autocave.on","autofarm.on","autofarm_alliance.on","autofarm_territory.on","autofarm_cfg.txt","autobarb.on","autoharvest.on","autotrain.on","autobuild.on","autoresearch.on","autocommander.on","autorift.on","autogift.on","autoalliance.on","autoalli_build.on","autoalli_build_cfg.txt","autoclan.on","automarket.on","autouse.on","autoevent.on")
        foreach ($dBoot in @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue)) {
            $svDir = Join-Path $dBoot.FullName "save"
            if (-not [System.IO.Directory]::Exists($svDir)) { continue }
            foreach ($fn in $flagNames) {
                $fp = Join-Path $svDir $fn
                if ([System.IO.File]::Exists($fp)) {
                    try { [System.IO.File]::Delete($fp) } catch {}
                }
            }
        }
    }
    Sync-AllBoxesAutoRotateSave ([bool]($chkRotateChars -and $chkRotateChars.Checked))
}
catch { $script:SyncingChecks = $false }

Update-LeftFuncCards
Refresh-AllBoxesGrid
Poll-RealGameLogs
Update-McpDiagnosticsBridge
$bootBuildTag = ""
try {
    $bInfo = Get-LocalInstalledBuildInfo
    if ($bInfo -and $bInfo.BuildId) { $bootBuildTag = " [Build " + $bInfo.BuildId + "]" }
} catch {}
if (-not $restoredAnyFlag) {
    Write-AppLog "SYSTEM" ((U "6 nh\u00f3m ch\u1ee9c n\u0103ng [1. Khai Th\u00e1c] / [2. Qu\u00e2n \u0110\u1ed9i] / [3. X\u00e2y D\u1ef1ng] / [4. Li\u00ean Minh] / [5. T\u1ea1o] / [6. Event] \u0111\u00e3 s\u1eb5n s\u00e0ng") + $bootBuildTag + (U ". T\u00edch ch\u1ecdn t\u00ednh n\u0103ng c\u1ea7n ch\u1ea1y (b\u1ea5m ti\u00eau \u0111\u1ec1 nh\u00f3m \u0111\u1ec3 thu g\u1ecdn / m\u1edf r\u1ed9ng)."))
} elseif ($bootBuildTag) {
    Write-AppLog "SYSTEM" ((U "Tr\u1ee3 L\u00fd Zigp s\u1eb5n s\u00e0ng") + $bootBuildTag + ".")
}

$form.Add_FormClosing({
        try {
            [RoKWin32]::SyncAutoArranger($false, "HORIZONTAL", 0, 0, $true, "", $false)
            if ($winArrangeTimer) { $winArrangeTimer.Stop() }
            if ($uiDrainTimer) { $uiDrainTimer.Stop() }
            if ($timer) { $timer.Stop() }
            if ($scoutTimer) { $scoutTimer.Stop() }
            if ($script:StaggerLaunchTimer) { $script:StaggerLaunchTimer.Stop() }
            if ($script:ReloadQueueTimer) { $script:ReloadQueueTimer.Stop() }
            if (Get-Command Stop-AllZigpUiTimers -ErrorAction SilentlyContinue) { Stop-AllZigpUiTimers }
            Stop-Orchestrator $true
            Disable-AllBoxesAllAutomationFlags
            if ("RoKAsyncEngine" -as [type]) { [RoKAsyncEngine]::Shutdown() }
        }
        catch {}
    })

if ($env:ZIGP_TEST_MODE -ne "1") {
    [void]$form.ShowDialog()
    $timer.Stop()
    $scoutTimer.Stop()
    $cycleTimer.Stop()
    if ($uiDrainTimer) { $uiDrainTimer.Stop() }
    if ("RoKAsyncEngine" -as [type]) { [RoKAsyncEngine]::Shutdown() }
    try {
        Disable-AllBoxesAllAutomationFlags
    }
    catch {}
}
