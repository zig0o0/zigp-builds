# ==============================================================================
# AUTOMATED ACCEPTANCE & REGRESSION TESTS (PESTER 3.4.0 / POWERSHELL 5.1)
# Scope: Start ("Bat dau") vs Right-Click Box/Config ProxiFyre & Proxy Continuity
# Non-destructive: isolated under $env:TEMP\zigp_px_start_test_* with ZIGP_TEST_MODE=1
# ==============================================================================

$ErrorActionPreference = "Stop"

$script:TestsDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:BuildDir = Split-Path -Parent $script:TestsDir
$script:RepoRoot = Split-Path -Parent $script:BuildDir
$script:AppRoot  = Join-Path $script:RepoRoot "Zigp"

$script:PrevZigpTestMode   = $env:ZIGP_TEST_MODE
$script:PrevGlobalToolRoot = $Global:ToolRoot
$script:TestTempRoot       = Join-Path $env:TEMP ("zigp_px_start_test_" + [Guid]::NewGuid().ToString("N").Substring(0, 10))
$script:CapturedProxyLogs  = New-Object System.Collections.ArrayList

function Remove-ProxyStartTestTempTreeSafely([string]$rootPath) {
    if (-not $rootPath -or (-not (Test-Path -LiteralPath $rootPath))) { return }
    try {
        $reparseDirs = @(Get-ChildItem -LiteralPath $rootPath -Directory -Recurse -Force -ErrorAction SilentlyContinue | Where-Object {
            $_.Attributes -band [System.IO.FileAttributes]::ReparsePoint
        } | Sort-Object { $_.FullName.Length } -Descending)
        foreach ($rd in $reparseDirs) {
            try {
                if ("RoKWin32" -as [type]) {
                    [void][RoKWin32]::RemoveJunctionSilent($rd.FullName)
                }
                if (Test-Path -LiteralPath $rd.FullName) {
                    & cmd.exe /c ("rmdir `"" + $rd.FullName + "`"") 2>$null | Out-Null
                }
            } catch {}
        }
    } catch {}
    try {
        Remove-Item -LiteralPath $rootPath -Recurse -Force -ErrorAction SilentlyContinue
    } catch {}
}

function Invoke-ProxyTestCtxMenuOpening([System.Windows.Forms.ContextMenuStrip]$menu) {
    $flags = [System.Reflection.BindingFlags]::Instance -bor [System.Reflection.BindingFlags]::NonPublic
    $mOpen = $menu.GetType().GetMethod("OnOpening", $flags)
    $cea = New-Object System.ComponentModel.CancelEventArgs($false)
    [void]$mOpen.Invoke($menu, [object[]]@($cea.PSObject.BaseObject))
}

function Invoke-ProxyTestButtonClick([System.Windows.Forms.Control]$btn) {
    $flags = [System.Reflection.BindingFlags]::Instance -bor [System.Reflection.BindingFlags]::NonPublic
    $mClick = $btn.GetType().GetMethod("OnClick", $flags)
    [void]$mClick.Invoke($btn, [object[]]@([System.EventArgs]::Empty))
}

function Get-ProxyTestPureManualForbiddenFlags {
    return @(
        "autotut.on", "autorotate.on", "autoserver.cfg", "autociv.cfg",
        "autofarm.on", "autofarm_territory.on", "autofarm_r1.on",
        "autobuild.on", "autobuild_pre.on", "autobuild_new.on", "autobuild_help.on", "autospeedup.on",
        "automarket.on", "autouse.on", "autofog.on",
        "autocave.on", "autocave_r1.on",
        "autotrain.on", "autotrain_t1.on", "autotrain_b1.on", "autotrain_heal.on",
        "autoresearch.on", "autocommander.on", "autorift.on", "autorift_push.on",
        "autogift.on", "autogift_c1.on", "autoalliance.on", "autoclan.on",
        "autoharvest.on", "autoharvest_r1.on", "autobarb.on", "autoevent.on"
    )
}

function Seed-ProxyTestForbiddenFlags([string]$saveDir) {
    $enc = [System.Text.Encoding]::ASCII
    if (-not (Test-Path -LiteralPath $saveDir)) {
        New-Item -ItemType Directory -Path $saveDir -Force | Out-Null
    }
    foreach ($fn in (Get-ProxyTestPureManualForbiddenFlags)) {
        [System.IO.File]::WriteAllText((Join-Path $saveDir $fn), "1", $enc)
    }
}

function Assert-ProxyTestZeroForbiddenFlags([string]$saveDir) {
    foreach ($fn in (Get-ProxyTestPureManualForbiddenFlags)) {
        (Join-Path $saveDir $fn) | Should Not Exist
    }
}

function Set-ProxyTestServiceMocks {
    param(
        [bool]$NdisRunning = $true,
        [bool]$PfSvcRunning = $false
    )
    $ndisVal = if ($NdisRunning) { [PSCustomObject]@{ Name = "ndisrd"; Status = "Running" } } else { $null }
    $pfSvcVal = if ($PfSvcRunning) { [PSCustomObject]@{ Name = "ProxiFyreService"; Status = "Running" } } else { $null }
    $script:MockNdisServiceVal = $ndisVal
    $script:MockPfServiceVal   = $pfSvcVal

    if (Get-Command Get-NdisrdServiceObj -ErrorAction SilentlyContinue) {
        Mock Get-NdisrdServiceObj { return $script:MockNdisServiceVal }
    } else {
        Mock Get-Service -ParameterFilter { $Name -contains "ndisrd" } { return $script:MockNdisServiceVal }
    }
    if (Get-Command Get-ProxiFyreServiceObj -ErrorAction SilentlyContinue) {
        Mock Get-ProxiFyreServiceObj { return $script:MockPfServiceVal }
    } else {
        Mock Get-Service -ParameterFilter { $Name -contains "ProxiFyreService" } { return $script:MockPfServiceVal }
    }
    Mock Get-Process -ParameterFilter { $Name -contains "Proxifier" } { return $null }
}

function New-ProxyTestDaemonProcObj([int]$procId, [string]$exePath) {
    return [PSCustomObject]@{
        Id          = $procId
        ProcessName = "ProxiFyre"
        Path        = $exePath
        HasExited   = $false
    }
}

function Flatten-ProxyTestArgs($boundParams, $posArgs) {
    $out = @()
    if ($boundParams) {
        foreach ($pv in $boundParams.Values) {
            if ($pv -is [System.Collections.IEnumerable] -and -not ($pv -is [string])) {
                foreach ($sub in $pv) { $out += [string]$sub }
            } else {
                $out += [string]$pv
            }
        }
    }
    if ($posArgs) {
        foreach ($av in $posArgs) {
            if ($av -is [System.Collections.IEnumerable] -and -not ($av -is [string])) {
                foreach ($sub in $av) { $out += [string]$sub }
            } else {
                $out += [string]$av
            }
        }
    }
    return $out
}

try {
    # Snapshot real workspace Zigp\Accounts\, Zigp\config\, and Zigp\tools\proxifyre\app-config.json before tests
    $realAccountsDir = Join-Path $script:AppRoot "Accounts"
    $realConfigDir   = Join-Path $script:AppRoot "config"
    $realMetaPath    = Join-Path $realConfigDir "accounts_meta.json"
    $realPfCfgPath   = Join-Path $script:AppRoot "tools\proxifyre\app-config.json"

    $realAccountsBefore = if (Test-Path -LiteralPath $realAccountsDir) {
        @((Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object)) -join "|"
    } else { "__MISSING__" }
    $realMetaHashBefore = if (Test-Path -LiteralPath $realMetaPath) {
        (Get-FileHash -LiteralPath $realMetaPath -Algorithm SHA256).Hash
    } else { "__MISSING__" }
    $realConfigCountBefore = if (Test-Path -LiteralPath $realConfigDir) {
        @(Get-ChildItem -LiteralPath $realConfigDir -File -ErrorAction SilentlyContinue).Count
    } else { -1 }
    $realPfCfgHashBefore = if (Test-Path -LiteralPath $realPfCfgPath) {
        (Get-FileHash -LiteralPath $realPfCfgPath -Algorithm SHA256).Hash
    } else { "__MISSING__" }

    # Build isolated temp workspace
    New-Item -ItemType Directory -Path $script:TestTempRoot -Force | Out-Null
    $fakeGameDir   = Join-Path $script:TestTempRoot "game_1"
    $fakeCfgDir    = Join-Path $script:TestTempRoot "config"
    $fakeAccDir    = Join-Path $script:TestTempRoot "Accounts"
    $fakeLogsDir   = Join-Path $script:TestTempRoot "logs"
    $fakePxDir     = Join-Path $script:TestTempRoot "tools\proxifyre"
    $fakeBridgeDir = Join-Path $script:TestTempRoot "tools\socks_bridge"
    $fakeInstDir   = Join-Path $script:TestTempRoot "tools\installers"

    New-Item -ItemType Directory -Path (Join-Path $fakeGameDir "MASS_Data\il2cpp_data\Metadata") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $fakeGameDir "MASS_Data\StreamingAssets") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $fakeGameDir "save") -Force | Out-Null
    New-Item -ItemType Directory -Path $fakeCfgDir -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $fakeAccDir "Acc_1\save") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $fakeAccDir "Acc_2\save") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $fakeAccDir "Acc_3\save") -Force | Out-Null
    New-Item -ItemType Directory -Path $fakeLogsDir -Force | Out-Null
    New-Item -ItemType Directory -Path $fakePxDir -Force | Out-Null
    New-Item -ItemType Directory -Path $fakeBridgeDir -Force | Out-Null
    New-Item -ItemType Directory -Path $fakeInstDir -Force | Out-Null

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "MASS.exe"), "FAKE_EXE", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "GameAssembly.dll"), "FAKE_DLL", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "MASS_Data\il2cpp_data\Metadata\global-metadata.dat"), "FAKE_META", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "MASS_Data\StreamingAssets\ls.dat"), "FAKE_LS", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "game_path.txt"), $fakeGameDir, $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "accounts_meta.json"), "{}", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "proxy_pool.txt"), "", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakePxDir "ProxiFyre.exe"), "FAKE_PROXIFYRE_EXE", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeBridgeDir "RoKSocksBridgeDaemon.exe"), "FAKE_BRIDGE_EXE", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeBridgeDir "RoKSocksBridgeDaemon.ver"), "v4_isolated_bridge_csc5", [System.Text.Encoding]::ASCII)
    [System.IO.File]::WriteAllText((Join-Path $script:TestTempRoot "Sandboxie.ini"), "[GlobalSettings]`r`n", $utf8NoBom)

    $env:ZIGP_TEST_MODE = "1"
    $Global:ToolRoot = $script:TestTempRoot

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    # Dot-source layered modules directly (never src\Main.ps1)
    $layeredModules = @(
        "src\Core\01_Config.ps1",
        "src\Core\02_Win32Native.ps1",
        "src\Engine\01_SaveParser.ps1",
        "src\Engine\02_BoxFlagSync.ps1",
        "src\Engine\03_ProxyEngine.ps1",
        "src\Engine\04_SandboxManager.ps1",
        "src\Engine\07_BulkAccountEngine.ps1",
        "src\Engine\05_SystemOptimizer.ps1",
        "src\Engine\06_AutoUpdater.ps1",
        "src\Bots\01_TelemetryState.ps1",
        "src\Bots\02_WorldBot.ps1",
        "src\Bots\03_CityEconomyBot.ps1",
        "src\Bots\04_RewardAllianceBot.ps1",
        "src\Bots\05_CommanderRiftBot.ps1",
        "src\Bots\06_VisualTreesData.ps1",
        "src\Bots\07_AutoMarketBot.ps1",
        "src\Bots\08_AccountOpsBot.ps1",
        "src\UI\01_UiComponents.ps1",
        "src\UI\02_AccountDialogs.ps1",
        "src\UI\03_FeatureDialogs.ps1",
        "src\UI\04_StrategyDialogs.ps1",
        "src\UI\07_OrderDialogs.ps1",
        "src\UI\08_BoxContextDialogs.ps1",
        "src\UI\05_MainForm.ps1",
        "src\UI\06_Orchestrator.ps1"
    )
    foreach ($relMod in $layeredModules) {
        $modFull = Join-Path $script:AppRoot $relMod
        if (-not (Test-Path -LiteralPath $modFull)) {
            throw "Required module missing for tests: $modFull"
        }
        . $modFull
    }

    # Re-pin isolated paths defensively after dot-sourcing
    $ToolRoot = $script:TestTempRoot
    $ConfigRoot = $fakeCfgDir
    $AccountsRoot = $fakeAccDir
    $LogsRoot = $fakeLogsDir
    $InstallersRoot = $fakeInstDir
    $MetaFile = Join-Path $ConfigRoot "accounts_meta.json"
    $script:SandboxieIniPath = Join-Path $script:TestTempRoot "Sandboxie.ini"
    $script:BotLogFile = Join-Path $LogsRoot "bot_activity.log"
    if ("RoKAsyncEngine" -as [type]) { [RoKAsyncEngine]::StopBackgroundMonitor() }
    if ("RoKWin32" -as [type]) {
        try { [RoKWin32]::SyncAutoArranger($false, "HORIZONTAL", 0, 0, $true, "", $false) } catch {}
    }

    function Reset-ProxyStartTestEnvironment {
        if ($cycleTimer) { $cycleTimer.Stop() }
        if ($scoutTimer) { $scoutTimer.Stop() }
        if ($script:Orch) {
            $script:Orch.Active = $false
            $script:Orch.ActiveBoxes = @{}
            $script:Orch.KeepBoxes = @()
            $script:Orch.CurrentBatch = @()
            $script:Orch.Queue = @()
            $script:Orch.BaseQueue = @()
            $script:Orch.NextQueueIdx = 0
            $script:Orch.LaunchCursor = 0
        }
        $script:EnableProxyLogicInTestMode = $false
        $script:VerifiedProxiFyreLivePid = 0
        $script:LastProxiFyreExportSig = ""
        $script:LastProxiFyreSyncMsg = ""
        $script:LastProxiFyreSyncOkUtc = [DateTime]::MinValue
        $script:LastPfLaunchSyncUtc = [DateTime]::MinValue
        $script:LastBatchProxySyncUtc = [DateTime]::MinValue
        $script:PfBootSyncDone = $false
        if ($script:LastBatchProxySyncedBoxes) { $script:LastBatchProxySyncedBoxes.Clear() }
        if ($script:ProxyHealthCache) { $script:ProxyHealthCache.Clear() }
        if ($script:BadProxiesSession) { $script:BadProxiesSession.Clear() }
        if ($script:DisabledProxyBoxes) { $script:DisabledProxyBoxes.Clear() }
        if ($script:DisabledProxyRawByBox) { $script:DisabledProxyRawByBox.Clear() }
        if ($script:BoxProxySwapAlerts) { $script:BoxProxySwapAlerts.Clear() }
        if ($script:ProxyDetectedSchemeCache) { $script:ProxyDetectedSchemeCache.Clear() }
        if ($script:VerifiedProxiFyreFwPaths) { $script:VerifiedProxiFyreFwPaths.Clear() }
        if ($script:Err2HitCountByBox) { $script:Err2HitCountByBox.Clear() }
        if ($script:BoxNetErrorAlert) { $script:BoxNetErrorAlert.Clear() }
        $script:LastProxiFyreSwapUtc = [DateTime]::MinValue
        $script:CapturedProxyLogs.Clear()

        $script:AccountMetaCache = $null
        $script:AccountMetaJsonLast = ""
        $script:SelectedAccName = ""
        if (Get-Command Clear-AllBoxesPureManualMode -ErrorAction SilentlyContinue) {
            Clear-AllBoxesPureManualMode
        }

        foreach ($cleanPath in @(
            (Join-Path $fakePxDir "app-config.json"),
            (Join-Path $fakePxDir "apply_proxifyre_admin.ps1"),
            (Join-Path $fakePxDir "http_bridges.txt"),
            (Join-Path $fakeBridgeDir "http_bridges.txt"),
            (Join-Path $fakeCfgDir "app-config.json"),
            (Join-Path $fakeCfgDir "RoK_PerBox_Proxies.ppx")
        )) {
            if (Test-Path -LiteralPath $cleanPath) {
                Remove-Item -LiteralPath $cleanPath -Force -ErrorAction SilentlyContinue
            }
        }
        [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "proxy_pool.txt"), "", (New-Object System.Text.UTF8Encoding($false)))

        foreach ($bn in @("Acc_1", "Acc_2", "Acc_3")) {
            $boxRoot = Join-Path $AccountsRoot $bn
            $sv = Join-Path $boxRoot "save"
            if (-not (Test-Path -LiteralPath $sv)) {
                New-Item -ItemType Directory -Path $sv -Force | Out-Null
            }
            Get-ChildItem -LiteralPath $sv -File -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
            $batFile = Join-Path $boxRoot "Chay_$bn.bat"
            if (Test-Path -LiteralPath $batFile) {
                Remove-Item -LiteralPath $batFile -Force -ErrorAction SilentlyContinue
            }
        }

        $seedMeta = @{
            "Acc_1" = @{
                Label = "PxMain"
                Username = "alpha@example.com"
                Password = "PassAlpha#1"
                BoundUsername = "alpha@example.com"
                Proxy = "10.0.0.1:8001:u1:p1"
                Idfa = "idfa-1"
                Gid = "gid-1"
                InstallId = "inst-1"
                OnboardingMode = "EXISTING"
                LoginStatus = "LOGGED_IN"
                NoRun = $false
                TasksPaused = $false
            }
            "Acc_2" = @{
                Label = "PxTwo"
                Username = "beta@example.com"
                Password = "PassBeta#2"
                BoundUsername = ""
                Proxy = "10.0.0.2:8002:u2:p2"
                Idfa = "idfa-2"
                Gid = "gid-2"
                InstallId = "inst-2"
                OnboardingMode = "EXISTING"
                LoginStatus = "PENDING"
                NoRun = $false
                TasksPaused = $false
            }
            "Acc_3" = @{
                Label = "DirectBox"
                Username = ""
                Password = ""
                BoundUsername = ""
                Proxy = ""
                Idfa = "idfa-3"
                Gid = "gid-3"
                InstallId = "inst-3"
                OnboardingMode = "GUEST"
                LoginStatus = ""
                NoRun = $false
                TasksPaused = $false
            }
        }
        Save-AccountMeta $seedMeta

        $script:IsUpdatingGrids = $true
        try {
            $dgvBox.Rows.Clear()
            [void]$dgvBox.Rows.Add("Acc_1", (U "S\u1eb5n s\u00e0ng"), "alp***@example.com", "10.0.0.1:8001", "1", "PxMain")
            [void]$dgvBox.Rows.Add("Acc_2", (U "Ch\u1edd \u0110N TK/MK"), "bet***@example.com", "10.0.0.2:8002", "0", "PxTwo")
            [void]$dgvBox.Rows.Add("Acc_3", (U "Box m\u1edbi"), "Guest", "--", "0", "DirectBox")
            $dgvBox.ClearSelection()
        } finally {
            $script:IsUpdatingGrids = $false
        }
    }

    Describe "Suite 1: Start Mode 0/1/2 vs Right-Click ProxiFyre Sync Consistency" {
        BeforeEach {
            Reset-ProxyStartTestEnvironment
        }

        It "Skips live curl and keeps VerifiedProxiFyreLivePid=0 on startup skipLiveProbe=true, then completes Mode 0/1/2 Start cleanly without UAC or failure warning when ndisrd is running" {
            $script:EnableProxyLogicInTestMode = $true
            try {
                $pfExePath = Join-Path $fakePxDir "ProxiFyre.exe"
                $script:MockDaemonAlive = $false
                $script:MockDaemonPid   = 43210
                $script:MockCurlCalls   = 0
                $script:MockElevCalls   = 0

                Set-ProxyTestServiceMocks -NdisRunning $true -PfSvcRunning $false
                Mock Get-ProxiFyreProcessList {
                    if ($script:MockDaemonAlive) {
                        return @(New-ProxyTestDaemonProcObj $script:MockDaemonPid $pfExePath)
                    }
                    return @()
                }
                Mock Test-ProxiFyreProcessAliveById {
                    param($ProcessId)
                    return ($script:MockDaemonAlive -and ([int]$ProcessId -eq $script:MockDaemonPid))
                }
                Mock Start-ProxiFyreDaemonProcess {
                    $script:MockDaemonAlive = $true
                    return (New-ProxyTestDaemonProcObj $script:MockDaemonPid $pfExePath)
                }
                Mock Stop-ProxiFyreProcessList {
                    $script:MockDaemonAlive = $false
                    return $true
                }
                Mock Test-ProxiFyreFirewallAllowed { return $true }
                Mock Invoke-ProxiFyreCurlProbe {
                    $script:MockCurlCalls++
                    return @{ ExitCode = 0; HttpCode = "200"; Output = "200"; Ok = $true }
                }
                Mock Invoke-ProxiFyreAdminElevation {
                    $script:MockElevCalls++
                    return $true
                }
                Mock Write-AppLog {
                    param($boxName, $msg)
                    [void]$script:CapturedProxyLogs.Add("$boxName|$msg")
                }

                # 1. Startup $form.Add_Shown / $pfBootTimer equivalent ($skipLiveProbe = $true)
                $bootRes = Install-OrSyncProxiFyreService $false $false $true
                $bootRes.Ok | Should Be $true
                $script:MockCurlCalls | Should Be 0
                $script:MockElevCalls | Should Be 0
                $script:VerifiedProxiFyreLivePid | Should Be 0
                ($script:LastPfLaunchSyncUtc -gt [DateTime]::MinValue) | Should Be $true
                ($script:LastProxiFyreSyncOkUtc -gt [DateTime]::MinValue) | Should Be $true
                ($bootRes.Message -match (U "Ch\u01b0a th\u1ec3 kh\u1edfi \u0111\u1ed9ng ProxiFyre")) | Should Be $false

                # 2. Start Mode 0, Mode 1, and Mode 2 via $btnStartBox.Add_Click
                Mock Resolve-BoxProxySchemesParallel {}
                Mock Test-BoxProxyQuickCached {
                    param($rawProxy, $ttlSeconds)
                    return @{ Ok = $true; Mode = "PROXY"; Scheme = "socks5"; ExitIp = "10.0.0.1"; Message = "OK" }
                }
                Mock Get-RunningAccountProcesses { return @{} }
                Mock Sync-AllBoxesAutoRotateSave {}
                Mock Get-SafeMaxConcurrentBoxes { return 5 }
                if ($chkAutoSelectAll) { $chkAutoSelectAll.Checked = $false }

                foreach ($modeIdx in @(0, 1, 2)) {
                    $script:VerifiedProxiFyreLivePid = 0
                    $script:LastProxiFyreExportSig = ""
                    $script:LastPfLaunchSyncUtc = [DateTime]::MinValue
                    $script:MockCurlCalls = 0
                    $script:MockElevCalls = 0
                    $script:CapturedProxyLogs.Clear()

                    $dgvBox.ClearSelection()
                    $dgvBox.Rows[0].Selected = $true
                    $dgvBox.Rows[1].Selected = $true
                    $cmbRunMode.SelectedIndex = $modeIdx

                    try {
                        Invoke-ProxyTestButtonClick $btnStartBox
                        $script:Orch.Active | Should Be $true
                        $script:MockCurlCalls | Should BeGreaterThan 0
                        $script:MockElevCalls | Should Be 0
                        $script:VerifiedProxiFyreLivePid | Should Be $script:MockDaemonPid
                        ($script:LastPfLaunchSyncUtc -gt [DateTime]::MinValue) | Should Be $true
                        ($script:LastProxiFyreSyncMsg -match (U "Ch\u01b0a th\u1ec3 kh\u1edfi \u0111\u1ed9ng ProxiFyre")) | Should Be $false
                        (($script:CapturedProxyLogs | Where-Object { $_ -match (U "Ch\u01b0a th\u1ec3 kh\u1edfi \u0111\u1ed9ng ProxiFyre") }).Count) | Should Be 0
                    } finally {
                        if ($cycleTimer) { $cycleTimer.Stop() }
                        $script:Orch.Active = $false
                    }
                }

                # 3. Subsequent Launch-AccountBox reuses synced ProxiFyre state consistently with right-click
                Mock Sync-PendingLsDatPatch { return $false }
                Mock Get-RealBoxSaveReport { return @{ AppUid = ""; TargetRoleId = ""; ActiveRoleId = ""; Characters = @(); HasLoginToken = $false } }
                Mock Get-ConfiguredWindowSize { return @{ W = 800; H = 450; Label = "800x450"; KeepGame = $false } }
                Mock Find-SandboxieStart { return "C:\fake\Start.exe" }
                Mock Ensure-SandboxieBox {}
                Mock Reload-SandboxieConfiguration {}
                Mock Test-SandboxieBoxDefined { return $false }

                $prevSbie = $chkUseSandboxie
                try {
                    $chkUseSandboxie = @{ Checked = $true }
                    $script:CapturedProxyLogs.Clear()
                    Launch-AccountBox "Acc_1" $true
                } finally {
                    $chkUseSandboxie = $prevSbie
                }
                (($script:CapturedProxyLogs | Where-Object { $_ -match (U "Ch\u01b0a th\u1ec3 kh\u1edfi \u0111\u1ed9ng ProxiFyre") }).Count) | Should Be 0
                $script:MockElevCalls | Should Be 0
            } finally {
                $script:EnableProxyLogicInTestMode = $false
            }
        }
    }

    Describe "Suite 2: Non-Destructive Failure Handling (Config Preservation & Elevated Resilience)" {
        BeforeEach {
            Reset-ProxyStartTestEnvironment
        }

        It "Decouples ConfigFilesSynced from FirewallAllowed when no explicit Inbound Block exists and keeps ProxiFyre + app-config.json intact without UAC" {
            $script:EnableProxyLogicInTestMode = $true
            try {
                $pfExePath = Join-Path $fakePxDir "ProxiFyre.exe"
                $stagedCfg = Join-Path $fakeCfgDir "app-config.json"
                $localCfg  = Join-Path $fakePxDir "app-config.json"
                $script:MockElevCalls = 0
                $script:MockStopCalls = 0

                [void](Export-BoxesProxiFyreConfig $stagedCfg)
                Copy-Item -LiteralPath $stagedCfg -Destination $localCfg -Force

                Set-ProxyTestServiceMocks -NdisRunning $true -PfSvcRunning $false
                Mock Get-ProxiFyreProcessList { return @(New-ProxyTestDaemonProcObj 51001 $pfExePath) }
                Mock Test-ProxiFyreProcessAliveById { param($ProcessId) return ([int]$ProcessId -eq 51001) }
                Mock Stop-ProxiFyreProcessList { $script:MockStopCalls++; return $true }
                Mock Start-ProxiFyreDaemonProcess { return (New-ProxyTestDaemonProcObj 51002 $pfExePath) }
                Mock Test-ProxiFyreFirewallAllowed { return $false }
                Mock Test-BoxProxyQuickCached { return @{ Ok = $true; Mode = "PROXY"; Scheme = "socks5"; ExitIp = "10.0.0.1"; Message = "OK" } }
                Mock Invoke-ProxiFyreAdminElevation { $script:MockElevCalls++; return $false }
                Mock Invoke-ProxiFyreCurlProbe { return @{ ExitCode = 0; HttpCode = "200"; Output = "200"; Ok = $true } }

                $st = Get-ProxiFyreEngineState
                $st.ExplicitFirewallBlocked | Should Be $false
                $st.FirewallAllowed | Should Be $false
                $st.ConfigFilesSynced | Should Be $true

                $res = Install-OrSyncProxiFyreService $false $false $false
                $res.Ok | Should Be $true
                $localCfg | Should Exist
                $script:MockStopCalls | Should Be 0
                $script:MockElevCalls | Should Be 0
                $script:VerifiedProxiFyreLivePid | Should Be 51001
            } finally {
                $script:EnableProxyLogicInTestMode = $false
            }
        }

        It "Does NOT delete app-config.json, kill ProxiFyre, or invoke UAC on transient curl probe failure while daemon + ndisrd + matching config are healthy" {
            $script:EnableProxyLogicInTestMode = $true
            try {
                $pfExePath = Join-Path $fakePxDir "ProxiFyre.exe"
                $stagedCfg = Join-Path $fakeCfgDir "app-config.json"
                $localCfg  = Join-Path $fakePxDir "app-config.json"
                $script:MockElevCalls = 0
                $script:MockStopCalls = 0
                $script:MockCurlCalls = 0

                [void](Export-BoxesProxiFyreConfig $stagedCfg)
                Copy-Item -LiteralPath $stagedCfg -Destination $localCfg -Force

                Set-ProxyTestServiceMocks -NdisRunning $true -PfSvcRunning $false
                Mock Get-ProxiFyreProcessList { return @(New-ProxyTestDaemonProcObj 51011 $pfExePath) }
                Mock Test-ProxiFyreProcessAliveById { param($ProcessId) return ([int]$ProcessId -eq 51011) }
                Mock Stop-ProxiFyreProcessList { $script:MockStopCalls++; return $true }
                Mock Start-ProxiFyreDaemonProcess { return (New-ProxyTestDaemonProcObj 51012 $pfExePath) }
                Mock Test-ProxiFyreFirewallAllowed { return $true }
                Mock Test-BoxProxyQuickCached { return @{ Ok = $true; Mode = "PROXY"; Scheme = "socks5"; ExitIp = "10.0.0.1"; Message = "OK" } }
                Mock Invoke-ProxiFyreAdminElevation { $script:MockElevCalls++; return $false }
                Mock Invoke-ProxiFyreCurlProbe { $script:MockCurlCalls++; return @{ ExitCode = 28; HttpCode = "000"; Output = "000"; Ok = $false } }
                Mock Write-AppLog {}

                $res = Install-OrSyncProxiFyreService $false $false $false
                $res.Ok | Should Be $true
                $localCfg | Should Exist
                $script:MockCurlCalls | Should BeGreaterThan 0
                $script:MockStopCalls | Should Be 0
                $script:MockElevCalls | Should Be 0
                $script:VerifiedProxiFyreLivePid | Should Be 0
            } finally {
                $script:EnableProxyLogicInTestMode = $false
            }
        }

        It "Handles elevated ProxiFyre.exe without UAC or false startup error when Stop-ProxiFyreProcessList fails and LocalCfgPath matches" {
            $script:EnableProxyLogicInTestMode = $true
            try {
                $pfExePath = Join-Path $fakePxDir "ProxiFyre.exe"
                $stagedCfg = Join-Path $fakeCfgDir "app-config.json"
                $localCfg  = Join-Path $fakePxDir "app-config.json"
                $script:MockElevCalls = 0

                [void](Export-BoxesProxiFyreConfig $stagedCfg)
                Copy-Item -LiteralPath $stagedCfg -Destination $localCfg -Force

                Set-ProxyTestServiceMocks -NdisRunning $true -PfSvcRunning $false
                Mock Get-ProxiFyreProcessList { return @(New-ProxyTestDaemonProcObj 52002 $pfExePath) }
                Mock Test-ProxiFyreProcessAliveById { param($ProcessId) return ([int]$ProcessId -eq 52002) }
                Mock Stop-ProxiFyreProcessList { return $false }
                Mock Start-ProxiFyreDaemonProcess { throw "Should not spawn duplicate daemon while elevated process stays alive" }
                Mock Test-ProxiFyreFirewallAllowed { return $true }
                Mock Invoke-ProxiFyreAdminElevation { $script:MockElevCalls++; return $false }
                Mock Invoke-ProxiFyreCurlProbe { return @{ ExitCode = 0; HttpCode = "200"; Output = "200"; Ok = $true } }

                $stopped = Stop-ProxiFyreBackgroundDaemon $false
                $stopped | Should Be $false
                $script:MockElevCalls | Should Be 0

                # Force sync while elevated ProxiFyre cannot be killed non-elevated and config matches
                $res = Install-OrSyncProxiFyreService $false $true $true
                $res.Ok | Should Be $true
                ($res.Message -match (U "Ch\u01b0a th\u1ec3 kh\u1edfi \u0111\u1ed9ng ProxiFyre")) | Should Be $false
                $localCfg | Should Exist
                $script:MockElevCalls | Should Be 0
            } finally {
                $script:EnableProxyLogicInTestMode = $false
            }
        }

        It "Returns Ok=$false, NoProxyBoxes=$true, ActiveCount=0 on 0 active proxies while Ensure-BatchProxiesReadyAndSynced returns Ok=$true for direct-only batches" {
            $script:EnableProxyLogicInTestMode = $true
            try {
                $meta = Get-AccountMeta
                $meta["Acc_1"].Proxy = ""
                $meta["Acc_2"].Proxy = "Local"
                $meta["Acc_3"].Proxy = ""
                Save-AccountMeta $meta

                Set-ProxyTestServiceMocks -NdisRunning $true -PfSvcRunning $false
                Mock Get-ProxiFyreProcessList { return @() }
                Mock Stop-ProxiFyreProcessList { return $true }

                $syncZero = Install-OrSyncProxiFyreService $false $true $true
                $syncZero.Ok | Should Be $false
                [bool]$syncZero.NoProxyBoxes | Should Be $true
                [int]$syncZero.ActiveCount | Should Be 0

                $batchDirect = Ensure-BatchProxiesReadyAndSynced @("Acc_1", "Acc_2", "Acc_3")
                $batchDirect.Ok | Should Be $true
                [int]$batchDirect.ActiveCount | Should Be 0
            } finally {
                $script:EnableProxyLogicInTestMode = $false
            }
        }
    }

    Describe "Suite 3: Batch Proxy Pre-Check, Watchdog Error 2[-1] & Launch-AccountBox Continuity" {
        BeforeEach {
            Reset-ProxyStartTestEnvironment
        }

        It "Preserves batch dead-proxy bypass across Launch-AccountBox (>30s delay & Error 2[-1] restart), skips sync for direct/bypassed boxes, and resets on proxy edit" {
            $script:EnableProxyLogicInTestMode = $true
            try {
                $pfExePath = Join-Path $fakePxDir "ProxiFyre.exe"
                $meta = Get-AccountMeta
                $meta["Acc_1"].Proxy = "10.99.99.99:9999:dead:pass"
                $meta["Acc_2"].Proxy = "10.0.0.2:8002:u2:p2"
                $meta["Acc_3"].Proxy = ""
                Save-AccountMeta $meta

                $script:MockDaemonAlive = $false
                $script:MockProbeCallsByRaw = @{}
                $script:MockSyncServiceCalls = 0

                Set-ProxyTestServiceMocks -NdisRunning $true -PfSvcRunning $false
                Mock Get-ProxiFyreProcessList {
                    if ($script:MockDaemonAlive) { return @(New-ProxyTestDaemonProcObj 60001 $pfExePath) }
                    return @()
                }
                Mock Test-ProxiFyreProcessAliveById { param($ProcessId) return ($script:MockDaemonAlive -and ([int]$ProcessId -eq 60001)) }
                Mock Start-ProxiFyreDaemonProcess { $script:MockDaemonAlive = $true; return (New-ProxyTestDaemonProcObj 60001 $pfExePath) }
                Mock Stop-ProxiFyreProcessList { $script:MockDaemonAlive = $false; return $true }
                Mock Test-ProxiFyreFirewallAllowed { return $true }
                Mock Invoke-ProxiFyreCurlProbe { return @{ ExitCode = 0; HttpCode = "200"; Output = "200"; Ok = $true } }
                Mock Resolve-BoxProxySchemesParallel {}
                Mock Test-BoxProxyQuickCached {
                    param($rawProxy, $ttlSeconds)
                    if (-not $script:MockProbeCallsByRaw.ContainsKey($rawProxy)) { $script:MockProbeCallsByRaw[$rawProxy] = 0 }
                    $script:MockProbeCallsByRaw[$rawProxy]++
                    if ($rawProxy -match '10\.99\.99\.99') {
                        return @{ Ok = $false; Mode = "PROXY"; ExitIp = ""; Message = "TCP_TIMEOUT" }
                    }
                    return @{ Ok = $true; Mode = "PROXY"; Scheme = "socks5"; ExitIp = "10.0.0.2"; Message = "OK" }
                }
                Mock Write-AppLog {
                    param($boxName, $msg)
                    [void]$script:CapturedProxyLogs.Add("$boxName|$msg")
                }

                # 1. Batch pre-check bypasses dead Acc_1 and keeps valid Acc_2
                $batchRes = Ensure-BatchProxiesReadyAndSynced @("Acc_1", "Acc_2", "Acc_3")
                $batchRes.Ok | Should Be $true
                [int]$batchRes.ActiveCount | Should Be 1
                ($batchRes.BypassedBoxes -contains "Acc_1") | Should Be $true
                (Test-IsBoxProxyTemporarilyDisabled "Acc_1") | Should Be $true
                $script:DisabledProxyRawByBox["Acc_1"] | Should Be "10.99.99.99:9999:dead:pass"
                [bool]$script:LastBatchProxySyncedBoxes["Acc_1"] | Should Be $true
                ($script:LastBatchProxySyncUtc -gt [DateTime]::MinValue) | Should Be $true

                # 2. Age batch timestamp > 30s and launch Acc_1 + Acc_3 inside active orchestrator
                $script:Orch.Active = $true
                $script:LastBatchProxySyncUtc = [DateTime]::UtcNow.AddSeconds(-45)
                $probesBeforeLaunch1 = [int]$script:MockProbeCallsByRaw["10.99.99.99:9999:dead:pass"]

                Mock Sync-PendingLsDatPatch { return $false }
                Mock Get-RealBoxSaveReport { return @{ AppUid = ""; TargetRoleId = ""; ActiveRoleId = ""; Characters = @(); HasLoginToken = $false } }
                Mock Get-ConfiguredWindowSize { return @{ W = 800; H = 450; Label = "800x450"; KeepGame = $false } }
                Mock Find-SandboxieStart { return "C:\fake\Start.exe" }
                Mock Ensure-SandboxieBox {}
                Mock Reload-SandboxieConfiguration {}
                Mock Test-SandboxieBoxDefined { return $false }
                Mock Install-OrSyncProxiFyreService {
                    $script:MockSyncServiceCalls++
                    return @{ Ok = $true; Message = "OK"; ActiveCount = 1 }
                }

                $prevSbie = $chkUseSandboxie
                try {
                    $chkUseSandboxie = @{ Checked = $true }
                    Launch-AccountBox "Acc_1" $true
                    Launch-AccountBox "Acc_3" $true
                } finally {
                    $chkUseSandboxie = $prevSbie
                }

                # Bypass preserved, dead proxy NOT re-probed, and no unnecessary ProxiFyre sync on bypassed/direct boxes
                (Test-IsBoxProxyTemporarilyDisabled "Acc_1") | Should Be $true
                [int]$script:MockProbeCallsByRaw["10.99.99.99:9999:dead:pass"] | Should Be $probesBeforeLaunch1
                $script:MockSyncServiceCalls | Should Be 0
                (($script:CapturedProxyLogs | Where-Object { $_ -match (U "Ch\u01b0a c\u00f3 Box n\u00e0o") }).Count) | Should Be 0

                # 3. Simulate Error 2[-1] watchdog failover on Acc_2 (no spare -> disabled) + restart Launch-AccountBox
                $swErr2 = Switch-BoxToHealthySpareProxy "Acc_2" "Error 2[-1] x4" $true
                $swErr2.Swapped | Should Be $false
                (Test-IsBoxProxyTemporarilyDisabled "Acc_2") | Should Be $true

                $prevSbie2 = $chkUseSandboxie
                try {
                    $chkUseSandboxie = @{ Checked = $true }
                    Launch-AccountBox "Acc_2" $true
                } finally {
                    $chkUseSandboxie = $prevSbie2
                }
                (Test-IsBoxProxyTemporarilyDisabled "Acc_2") | Should Be $true

                # 4. Editing Acc_1 proxy string outside active orchestrator clears stale bypass
                $script:Orch.Active = $false
                $metaEdit = Get-AccountMeta
                $metaEdit["Acc_1"].Proxy = "10.0.0.5:8005:u5:p5"
                Save-AccountMeta $metaEdit
                $prevSbie3 = $chkUseSandboxie
                try {
                    $chkUseSandboxie = @{ Checked = $true }
                    Launch-AccountBox "Acc_1" $true
                } finally {
                    $chkUseSandboxie = $prevSbie3
                }
                (Test-IsBoxProxyTemporarilyDisabled "Acc_1") | Should Be $false
                [int]$script:MockProbeCallsByRaw["10.0.0.5:8005:u5:p5"] | Should Be 1
            } finally {
                $script:Orch.Active = $false
                $script:EnableProxyLogicInTestMode = $false
            }
        }

        It "Passes -4 to Invoke-ProxiFyreCurlProbe in Test-ProxiFyreEndToEndRouting and retries on curl exit code 7/28" {
            $script:EnableProxyLogicInTestMode = $true
            try {
                $pfExePath = Join-Path $fakePxDir "ProxiFyre.exe"
                $peRaw = [System.IO.File]::ReadAllText((Join-Path $script:AppRoot "src\Engine\03_ProxyEngine.ps1"), [System.Text.Encoding]::ASCII)
                $mCurlFn = [regex]::Match($peRaw, '(?s)function\s+Invoke-ProxiFyreCurlProbe\b.*?\n\}')
                $mCurlFn.Success | Should Be $true
                $mCurlFn.Value | Should Match '(?:^|\s)-4(?:\s|$)'

                $script:CurlCapturedCalls = New-Object System.Collections.ArrayList

                Mock Get-ProxiFyreProcessList { return @(New-ProxyTestDaemonProcObj 61001 $pfExePath) }
                Mock Test-BoxProxyQuickCached { return @{ Ok = $true; Mode = "PROXY"; Scheme = "socks5"; ExitIp = "10.0.0.1"; Message = "OK" } }
                Mock Invoke-ProxiFyreCurlProbe {
                    $flat = Flatten-ProxyTestArgs $PSBoundParameters $args
                    [void]$script:CurlCapturedCalls.Add(($flat -join " "))
                    if ($script:CurlCapturedCalls.Count -eq 1) {
                        return @{ ExitCode = 28; HttpCode = "000"; Output = "000"; Ok = $false }
                    }
                    return @{ ExitCode = 0; HttpCode = "200"; Output = "200"; Ok = $true }
                }
                Mock Write-AppLog {}

                $e2e = Test-ProxiFyreEndToEndRouting
                $e2e.Ok | Should Be $true
                $e2e.Code | Should Be "200"
                $script:CurlCapturedCalls.Count | Should Be 2
                $script:VerifiedProxiFyreLivePid | Should Be 61001
            } finally {
                $script:EnableProxyLogicInTestMode = $false
            }
        }

        It "Preserves default ZIGP_TEST_MODE=1 short-circuit (EnableProxyLogicInTestMode=$false) so BulkAccountAndLogin Launch-AccountBox sync behavior stays intact" {
            $script:EnableProxyLogicInTestMode | Should Be $false

            $script:LegacySyncCalled = $false
            Mock Get-RunningAccountProcesses { return @{} }
            Mock Test-BoxProxyQuickCached { return @{ Ok = $true; Mode = "PROXY"; Scheme = "socks5"; Message = "OK" } }
            Mock Export-BoxesProxifierProfile { param($outPath) return @{ Count = 1; Path = $outPath } }
            Mock Export-BoxesProxiFyreConfig { param($outPath) return @{ Count = 1; Path = $outPath } }
            Mock Install-OrSyncProxiFyreService { $script:LegacySyncCalled = $true; return @{ Ok = $true; Message = "OK" } }
            Mock Sync-PendingLsDatPatch { return $false }
            Mock Get-RealBoxSaveReport { return @{ AppUid = ""; TargetRoleId = ""; ActiveRoleId = ""; Characters = @(); HasLoginToken = $false } }
            Mock Get-ConfiguredWindowSize { return @{ W = 800; H = 450; Label = "800x450"; KeepGame = $false } }
            Mock Find-SandboxieStart { return "C:\fake\Start.exe" }
            Mock Ensure-SandboxieBox {}
            Mock Reload-SandboxieConfiguration {}
            Mock Test-SandboxieBoxDefined { return $false }

            Ensure-BatchProxiesReadyAndSynced @("Acc_1")
            $prevSbie = $chkUseSandboxie
            try {
                $chkUseSandboxie = @{ Checked = $true }
                Launch-AccountBox "Acc_1" $true
            } finally {
                $chkUseSandboxie = $prevSbie
            }

            $script:LegacySyncCalled | Should Be $true
        }

        It "Does not treat LastProxiFyreSyncOkUtc=[DateTime]::MinValue as a stale ProxiFyre rule when ConfigRoot\app-config.json does not exist" {
            $script:EnableProxyLogicInTestMode = $true
            try {
                $pfCfgPath = Join-Path $ConfigRoot "app-config.json"
                if (Test-Path -LiteralPath $pfCfgPath) { Remove-Item -LiteralPath $pfCfgPath -Force }
                $pfCfgPath | Should Not Exist

                $script:LastProxiFyreSyncOkUtc = [DateTime]::MinValue
                $script:LastBatchProxySyncedBoxes = @{}
                $script:DisabledProxyBoxes["Acc_1"] = [DateTime]::UtcNow
                if (-not $script:DisabledProxyRawByBox) { $script:DisabledProxyRawByBox = @{} }
                $script:DisabledProxyRawByBox["Acc_1"] = "10.0.0.1:8001:u1:p1"

                $script:MinValSyncCalls = 0
                Mock Sync-PendingLsDatPatch { return $false }
                Mock Get-RealBoxSaveReport { return @{ AppUid = ""; TargetRoleId = ""; ActiveRoleId = ""; Characters = @(); HasLoginToken = $false } }
                Mock Get-ConfiguredWindowSize { return @{ W = 800; H = 450; Label = "800x450"; KeepGame = $false } }
                Mock Find-SandboxieStart { return "C:\fake\Start.exe" }
                Mock Ensure-SandboxieBox {}
                Mock Reload-SandboxieConfiguration {}
                Mock Test-SandboxieBoxDefined { return $false }
                Mock Install-OrSyncProxiFyreService {
                    $script:MinValSyncCalls++
                    return @{ Ok = $true; Message = "OK" }
                }

                $prevSbie = $chkUseSandboxie
                try {
                    $chkUseSandboxie = @{ Checked = $true }
                    Launch-AccountBox "Acc_1" $true
                } finally {
                    $chkUseSandboxie = $prevSbie
                }

                $script:MinValSyncCalls | Should Be 0
            } finally {
                $script:EnableProxyLogicInTestMode = $false
            }
        }

        It "Triggers Install-OrSyncProxiFyreService after skipLiveProbe=true startup unless VerifiedProxiFyreLivePid>0 or LastBatchProxySyncedBoxes covers the box" {
            $script:EnableProxyLogicInTestMode = $true
            try {
                $script:PfRecentSyncCalls = 0
                Mock Test-BoxProxyQuickCached { return @{ Ok = $true; Mode = "PROXY"; Scheme = "socks5"; ExitIp = "10.0.0.1"; Message = "OK" } }
                Mock Sync-PendingLsDatPatch { return $false }
                Mock Get-RealBoxSaveReport { return @{ AppUid = ""; TargetRoleId = ""; ActiveRoleId = ""; Characters = @(); HasLoginToken = $false } }
                Mock Get-ConfiguredWindowSize { return @{ W = 800; H = 450; Label = "800x450"; KeepGame = $false } }
                Mock Find-SandboxieStart { return "C:\fake\Start.exe" }
                Mock Ensure-SandboxieBox {}
                Mock Reload-SandboxieConfiguration {}
                Mock Test-SandboxieBoxDefined { return $false }
                Mock Install-OrSyncProxiFyreService {
                    $script:PfRecentSyncCalls++
                    return @{ Ok = $true; Message = "OK"; ActiveCount = 1 }
                }

                $prevSbie = $chkUseSandboxie
                try {
                    $chkUseSandboxie = @{ Checked = $true }

                    # Case A: startup skipLiveProbe=true set LastPfLaunchSyncUtc within 15s, but VerifiedProxiFyreLivePid=0 and batch did not sync Acc_1 -> must call Install-OrSyncProxiFyreService
                    $script:PfRecentSyncCalls = 0
                    $script:LastPfLaunchSyncUtc = [DateTime]::UtcNow
                    $script:LastProxiFyreSyncMsg = "OK"
                    $script:VerifiedProxiFyreLivePid = 0
                    $script:LastBatchProxySyncedBoxes = @{}
                    Launch-AccountBox "Acc_1" $true
                    $script:PfRecentSyncCalls | Should Be 1

                    # Case B: LastBatchProxySyncedBoxes covers Acc_1 within 15s -> reuses sync
                    $script:PfRecentSyncCalls = 0
                    $script:LastPfLaunchSyncUtc = [DateTime]::UtcNow
                    $script:LastProxiFyreSyncMsg = "OK"
                    $script:VerifiedProxiFyreLivePid = 0
                    $script:LastBatchProxySyncedBoxes = @{ "Acc_1" = $true }
                    Launch-AccountBox "Acc_1" $true
                    $script:PfRecentSyncCalls | Should Be 0

                    # Case C: VerifiedProxiFyreLivePid > 0 within 15s -> reuses sync
                    $script:PfRecentSyncCalls = 0
                    $script:LastPfLaunchSyncUtc = [DateTime]::UtcNow
                    $script:LastProxiFyreSyncMsg = "OK"
                    $script:VerifiedProxiFyreLivePid = 62001
                    $script:LastBatchProxySyncedBoxes = @{}
                    Launch-AccountBox "Acc_1" $true
                    $script:PfRecentSyncCalls | Should Be 0
                } finally {
                    $chkUseSandboxie = $prevSbie
                }
            } finally {
                $script:EnableProxyLogicInTestMode = $false
            }
        }
    }

    Describe "Suite 4: HTTP Proxy Scheme Resolution & ToolRoot-Isolated Bridge Sync" {
        BeforeEach {
            Reset-ProxyStartTestEnvironment
        }

        It "Probes scheme even for a single-proxy box, detects HTTP CONNECT, writes tools\socks_bridge\http_bridges.txt, and routes ProxiFyre via 127.0.0.1:24801" {
            $script:EnableProxyLogicInTestMode = $true
            $listener = $null
            $stubPs = $null
            $stubAsync = $null
            try {
                # Start local loopback HTTP-only proxy stub (rejects SOCKS5 with 0x05 0xFF, accepts HTTP CONNECT 200)
                $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
                $listener.Start()
                $port = ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port

                $stubPs = [System.Management.Automation.PowerShell]::Create()
                [void]$stubPs.AddScript({
                    param($ln)
                    $deadline = [DateTime]::UtcNow.AddSeconds(8)
                    while ([DateTime]::UtcNow -lt $deadline) {
                        try {
                            if (-not $ln.Pending()) {
                                [System.Threading.Thread]::Sleep(15)
                                continue
                            }
                            $cli = $ln.AcceptTcpClient()
                            try {
                                $cli.ReceiveTimeout = 2000
                                $ns = $cli.GetStream()
                                $buf = New-Object byte[] 1024
                                $n = $ns.Read($buf, 0, $buf.Length)
                                if ($n -gt 0 -and $buf[0] -eq 0x05) {
                                    $ns.Write([byte[]]@(0x05, 0xFF), 0, 2)
                                } elseif ($n -gt 0) {
                                    $resp = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 Connection Established`r`n`r`n")
                                    $ns.Write($resp, 0, $resp.Length)
                                }
                            } finally {
                                $cli.Close()
                            }
                        } catch {
                            break
                        }
                    }
                }).AddArgument($listener)
                $stubAsync = $stubPs.BeginInvoke()

                # Configure ONLY Acc_1 with single schemeless proxy (Acc_2 & Acc_3 are direct)
                $meta = Get-AccountMeta
                $meta["Acc_1"].Proxy = "127.0.0.1:${port}:u1:p1"
                $meta["Acc_2"].Proxy = ""
                $meta["Acc_3"].Proxy = ""
                Save-AccountMeta $meta

                # Seed a legacy http_bridges.txt under tools\proxifyre to verify cleanup
                $legacyBridgeTxt = Join-Path $fakePxDir "http_bridges.txt"
                [System.IO.File]::WriteAllText($legacyBridgeTxt, "stale", $utf8NoBom)

                $outCfg = Join-Path $fakeCfgDir "app-config.json"
                $expRes = Export-BoxesProxiFyreConfig $outCfg
                $expRes.Count | Should Be 1

                $script:ProxyDetectedSchemeCache["127.0.0.1:$port"] | Should Be "http"
                $legacyBridgeTxt | Should Not Exist

                $brTxt = Join-Path $fakeBridgeDir "http_bridges.txt"
                $brTxt | Should Exist
                $brRaw = [System.IO.File]::ReadAllText($brTxt, $utf8NoBom)
                $brRaw | Should Match "24801\|127\.0\.0\.1\|$port\|u1\|p1"

                $cfgObj = [System.IO.File]::ReadAllText($outCfg, $utf8NoBom) | ConvertFrom-Json
                $cfgObj.proxies.Count | Should Be 1
                $cfgObj.proxies[0].socks5ProxyEndpoint | Should Be "127.0.0.1:24801"
            } finally {
                if ($listener) { try { $listener.Stop() } catch {} }
                if ($stubPs) {
                    try {
                        if ($stubAsync) { [void]$stubAsync.AsyncWaitHandle.WaitOne(1000) }
                        $stubPs.Stop()
                        $stubPs.Dispose()
                    } catch {}
                }
                $script:EnableProxyLogicInTestMode = $false
            }
        }

        It "Enforces path-scoped RoKSocksBridgeDaemon process checks, hash-scoped mutex name, and zero tools\proxifyre\http_bridges.txt in 03_CityEconomyBot.ps1" {
            $proxyEngineRaw = [System.IO.File]::ReadAllText((Join-Path $script:AppRoot "src\Engine\03_ProxyEngine.ps1"), [System.Text.Encoding]::ASCII)
            $proxyEngineRaw | Should Match 'Zigp_RoKSocksBridgeDaemon_'
            $proxyEngineRaw | Should Not Match '"Local\\\\Zigp_RoKSocksBridgeDaemon"'
            $proxyEngineRaw | Should Match 'GetFullPath\(\$_\.Path\)\s*-ieq\s*\$normBrExe'

            $cityBotRaw = [System.IO.File]::ReadAllText((Join-Path $script:AppRoot "src\Bots\03_CityEconomyBot.ps1"), [System.Text.Encoding]::ASCII)
            $cityBotRaw | Should Match 'tools\\socks_bridge\\http_bridges\.txt'
            $cityBotRaw | Should Match 'tools\\socks_bridge\\RoKSocksBridgeDaemon\.exe'
            $cityBotRaw | Should Not Match 'tools\\proxifyre\\http_bridges\.txt'
            $cityBotRaw | Should Not Match 'tools\\proxifyre\\RoKSocksBridgeDaemon\.exe'
        }
    }

    Describe "Suite 5: Right-Click Preservation & Null-Safe Batch Proxy Sync" {
        BeforeEach {
            Reset-ProxyStartTestEnvironment
        }

        It "Preserves pure-manual mode (PureManual=true, zero .on flags) for single/multi $miOpenBoxes and $miOpenLoginBoxes" {
            Seed-ProxyTestForbiddenFlags (Join-Path $AccountsRoot "Acc_1\save")
            Seed-ProxyTestForbiddenFlags (Join-Path $AccountsRoot "Acc_2\save")
            Seed-ProxyTestForbiddenFlags (Join-Path $AccountsRoot "Acc_3\save")

            $script:SingleLaunched = New-Object System.Collections.ArrayList
            $script:BatchEnsureHits = 0
            $script:StaggeredTargets = New-Object System.Collections.ArrayList

            Mock Get-RunningAccountProcesses { return @{} }
            Mock Ensure-BatchProxiesReadyAndSynced { param($targetBoxes) $script:BatchEnsureHits++; return $null }
            Mock Launch-AccountBox { param($accName, $NoClipboardCopy) [void]$script:SingleLaunched.Add($accName) }

            # 1. Single-box $miOpenBoxes -> direct Launch-AccountBox without Ensure-BatchProxiesReadyAndSynced
            $dgvBox.ClearSelection()
            $dgvBox.Rows[0].Selected = $true
            Invoke-ProxyTestCtxMenuOpening $ctxMenu
            $ctxMenu.Items[9].PerformClick()

            $script:SingleLaunched.Count | Should Be 1
            $script:SingleLaunched[0] | Should Be "Acc_1"
            $script:BatchEnsureHits | Should Be 0
            (Test-IsBoxPureManualMode "Acc_1") | Should Be $true
            (Test-IsBoxPureLoginOnlyMode "Acc_1") | Should Be $false
            Assert-ProxyTestZeroForbiddenFlags (Join-Path $AccountsRoot "Acc_1\save")

            # 2. Multi-box $miOpenBoxes -> Start-SelectedBoxesStaggered, PureManual=true, LoginOnly=false
            $script:SingleLaunched.Clear()
            $dgvBox.ClearSelection()
            $dgvBox.Rows[1].Selected = $true
            $dgvBox.Rows[2].Selected = $true
            Invoke-ProxyTestCtxMenuOpening $ctxMenu
            $ctxMenu.Items[9].PerformClick()

            ($script:SingleLaunched -contains "Acc_2") | Should Be $true
            ($script:SingleLaunched -contains "Acc_3") | Should Be $true
            $script:BatchEnsureHits | Should Be 1
            (Test-IsBoxPureManualMode "Acc_2") | Should Be $true
            (Test-IsBoxPureManualMode "Acc_3") | Should Be $true
            (Test-IsBoxPureLoginOnlyMode "Acc_2") | Should Be $false
            (Test-IsBoxPureLoginOnlyMode "Acc_3") | Should Be $false
            Assert-ProxyTestZeroForbiddenFlags (Join-Path $AccountsRoot "Acc_2\save")
            Assert-ProxyTestZeroForbiddenFlags (Join-Path $AccountsRoot "Acc_3\save")

            # 3. $miOpenLoginBoxes -> PureManual=true, LoginOnly=true, zero .on flags
            Clear-AllBoxesPureManualMode
            Seed-ProxyTestForbiddenFlags (Join-Path $AccountsRoot "Acc_1\save")
            Seed-ProxyTestForbiddenFlags (Join-Path $AccountsRoot "Acc_2\save")
            $script:SingleLaunched.Clear()
            $script:SentCredsBoxes = New-Object System.Collections.ArrayList

            Mock Get-RunningAccountProcesses { return @{ "Acc_1" = @{ PID = 101; Handle = [IntPtr]::Zero } } }
            Mock Send-CredentialsToGame { param($accName, $forceReenter) [void]$script:SentCredsBoxes.Add($accName); return $true }

            $dgvBox.ClearSelection()
            $dgvBox.Rows[0].Selected = $true
            $dgvBox.Rows[1].Selected = $true
            Invoke-ProxyTestCtxMenuOpening $ctxMenu
            $ctxMenu.Items[10].PerformClick()

            ($script:SentCredsBoxes -contains "Acc_1") | Should Be $true
            ($script:SingleLaunched -contains "Acc_2") | Should Be $true
            (Test-IsBoxPureManualMode "Acc_1") | Should Be $true
            (Test-IsBoxPureLoginOnlyMode "Acc_1") | Should Be $true
            (Test-IsBoxPureManualMode "Acc_2") | Should Be $true
            (Test-IsBoxPureLoginOnlyMode "Acc_2") | Should Be $true
            Assert-ProxyTestZeroForbiddenFlags (Join-Path $AccountsRoot "Acc_1\save")
            Assert-ProxyTestZeroForbiddenFlags (Join-Path $AccountsRoot "Acc_2\save")
        }

        It "Safely handles $null return from mocked Ensure-BatchProxiesReadyAndSynced across Start-SelectedBoxesStaggered, Start-Orchestrator, and Mode 2 Start" {
            Mock Ensure-BatchProxiesReadyAndSynced { param($targetBoxes) return $null }
            Mock Get-RunningAccountProcesses { return @{} }
            Mock Launch-AccountBox { param($accName, $NoClipboardCopy) }
            Mock Sync-AllBoxesAutoRotateSave {}
            Mock Get-SafeMaxConcurrentBoxes { return 5 }

            { Start-SelectedBoxesStaggered @("Acc_1", "Acc_2") } | Should Not Throw

            try {
                { Start-Orchestrator 0 } | Should Not Throw
                $script:Orch.Active | Should Be $true
            } finally {
                if ($cycleTimer) { $cycleTimer.Stop() }
                $script:Orch.Active = $false
            }

            try {
                $cmbRunMode.SelectedIndex = 2
                $dgvBox.ClearSelection()
                $dgvBox.Rows[0].Selected = $true
                { Invoke-ProxyTestButtonClick $btnStartBox } | Should Not Throw
                $script:Orch.Active | Should Be $true
            } finally {
                if ($cycleTimer) { $cycleTimer.Stop() }
                $script:Orch.Active = $false
            }
        }
    }

    Describe "Non-Destructive Workspace Integrity" {
        It "Passes AST & 7-bit ASCII compliance on StartVsRightClickProxy.Tests.ps1 and leaves host Accounts\ and config\ untouched" {
            $selfPath = Join-Path $script:TestsDir "StartVsRightClickProxy.Tests.ps1"
            $tokens = $null
            $errors = $null
            [void][System.Management.Automation.Language.Parser]::ParseFile($selfPath, [ref]$tokens, [ref]$errors)
            $errors.Count | Should Be 0
            $bytes = [System.IO.File]::ReadAllBytes($selfPath)
            (@($bytes | Where-Object { $_ -gt 127 }).Count) | Should Be 0

            $realAccountsAfter = if (Test-Path -LiteralPath $realAccountsDir) {
                @((Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object)) -join "|"
            } else { "__MISSING__" }
            $realMetaHashAfter = if (Test-Path -LiteralPath $realMetaPath) {
                (Get-FileHash -LiteralPath $realMetaPath -Algorithm SHA256).Hash
            } else { "__MISSING__" }
            $realConfigCountAfter = if (Test-Path -LiteralPath $realConfigDir) {
                @(Get-ChildItem -LiteralPath $realConfigDir -File -ErrorAction SilentlyContinue).Count
            } else { -1 }
            $realPfCfgHashAfter = if (Test-Path -LiteralPath $realPfCfgPath) {
                (Get-FileHash -LiteralPath $realPfCfgPath -Algorithm SHA256).Hash
            } else { "__MISSING__" }

            $realAccountsAfter    | Should Be $realAccountsBefore
            $realMetaHashAfter    | Should Be $realMetaHashBefore
            $realConfigCountAfter | Should Be $realConfigCountBefore
            $realPfCfgHashAfter   | Should Be $realPfCfgHashBefore
        }
    }
}
finally {
    try {
        if ("RoKWin32" -as [type]) {
            [RoKWin32]::SyncAutoArranger($false, "HORIZONTAL", 0, 0, $true, "", $false)
        }
    } catch {}
    try {
        if ("RoKAsyncEngine" -as [type]) {
            [RoKAsyncEngine]::StopBackgroundMonitor()
        }
    } catch {}
    try {
        if ($cycleTimer) { $cycleTimer.Stop(); $cycleTimer.Dispose() }
        if ($scoutTimer) { $scoutTimer.Stop(); $scoutTimer.Dispose() }
    } catch {}
    try {
        if ($form -is [System.Windows.Forms.Form]) {
            $form.Dispose()
        }
    } catch {}
    $env:ZIGP_TEST_MODE = $script:PrevZigpTestMode
    $Global:ToolRoot = $script:PrevGlobalToolRoot
    Remove-ProxyStartTestTempTreeSafely $script:TestTempRoot
}
