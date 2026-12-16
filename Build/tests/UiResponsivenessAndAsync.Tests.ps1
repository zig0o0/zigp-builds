# ==============================================================================
# AUTOMATED ACCEPTANCE & BENCHMARK TESTS (PESTER 3.4.0 / POWERSHELL 5.1)
# Scope: R2 Static AST Hygiene (0 DoEvents / 0 Start-Sleep in UI & Bots),
#        25-Box Async UI Responsiveness (<100ms UI Return), Diff Grid Snapshot,
#        Async Bulk Account Creation & Mid-Batch Cancellation
# Non-destructive: isolated under $env:TEMP\zigp_uiasync_test_* with ZIGP_TEST_MODE=1
# ==============================================================================

$ErrorActionPreference = "Stop"

$script:TestsDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:BuildDir = Split-Path -Parent $script:TestsDir
$script:RepoRoot = Split-Path -Parent $script:BuildDir
$script:AppRoot  = Join-Path $script:RepoRoot "Zigp"

$script:PrevZigpTestMode   = $env:ZIGP_TEST_MODE
$script:PrevGlobalToolRoot = $Global:ToolRoot
$script:TestTempRoot       = Join-Path $env:TEMP ("zigp_uiasync_test_" + [Guid]::NewGuid().ToString("N").Substring(0, 10))

function Remove-UiAsyncTestTempTreeSafely([string]$rootPath) {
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

function New-Synthetic25BoxWorkspace([string]$accRoot, [string]$cfgRoot) {
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $metaMap = [ordered]@{}
    $expected = @{}
    $sumFood = 0L; $sumWood = 0L; $sumStone = 0L; $sumGold = 0L; $sumGem = 0L

    for ($i = 1; $i -le 25; $i++) {
        $accName = "Acc_$i"
        $accDir  = Join-Path $accRoot $accName
        $svDir   = Join-Path $accDir "save"
        New-Item -ItemType Directory -Path $svDir -Force | Out-Null

        $roleId = [string](100000 + $i)
        $chLv   = 5 + ($i % 18)
        $power  = [long](120000 + ($i * 15000))
        $food   = [long]($i * 100000)
        $wood   = [long]($i * 90000)
        $stone  = [long]($i * 50000)
        $gold   = [long]($i * 20000)
        $gem    = [long](100 + $i)

        $sumFood  += $food
        $sumWood  += $wood
        $sumStone += $stone
        $sumGold  += $gold
        $sumGem   += $gem

        $rolesTxt = "7770001`n$roleId|3100|1|$chLv|$power|Gov_$i|7770001|#3100|1733700000`n"
        $actTxt   = "$roleId|7770001|3100`n"
        $logLine  = '{"E":"AutoFogRss","1":"' + "$food|$wood|$stone|$gold|$gem" + '","2":"' + "$power|$chLv|6|900|1000|6" + '","3":"' + "$roleId|3100|Gov_$i|ALLY" + '"}' + "`n"

        [System.IO.File]::WriteAllText((Join-Path $svDir "account_roles.txt"), $rolesTxt, $utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $svDir "active_role.txt"), $actTxt, $utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $svDir "log.txt"), $logLine, $utf8NoBom)

        $metaMap[$accName] = @{
            Label             = "Gov_$i"
            OnboardingMode    = "GUEST"
            Idfa              = ("idfa-uiasync-" + $i)
            Gid               = ("gid-uiasync-" + $i)
            InstallId         = ("inst-uiasync-" + $i)
            GameVersion       = "intl"
            SelectedRoleId    = $roleId
            SelectedServerId  = "3100"
        }
        $expected[$accName] = @{
            RoleId = $roleId
            ChLv   = $chLv
            Power  = $power
            Food   = $food
            Wood   = $wood
            Stone  = $stone
            Gold   = $gold
            Gem    = $gem
        }
    }

    [System.IO.File]::WriteAllText((Join-Path $cfgRoot "accounts_meta.json"), ($metaMap | ConvertTo-Json -Depth 5), $utf8NoBom)
    return @{
        Expected = $expected
        SumFood  = $sumFood
        SumWood  = $sumWood
        SumStone = $sumStone
        SumGold  = $sumGold
        SumGem   = $sumGem
    }
}

function Invoke-TestUiDrainPump {
    param(
        [scriptblock]$Until = $null,
        [int]$TimeoutMs = 15000
    )
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
        [System.Windows.Forms.Application]::DoEvents()
        if (Get-Command Invoke-ZigpUiDrain -ErrorAction SilentlyContinue) {
            [void](Invoke-ZigpUiDrain 512)
        }
        [void](Wait-ZigpBackgroundTasks -TimeoutMs 25)
        [System.Windows.Forms.Application]::DoEvents()
        if (Get-Command Invoke-ZigpUiDrain -ErrorAction SilentlyContinue) {
            [void](Invoke-ZigpUiDrain 512)
        }

        $bgIdle = $true
        if ("RoKAsyncEngine" -as [type]) {
            if ([RoKAsyncEngine]::PendingTaskCount -gt 0 -or
                [RoKAsyncEngine]::ActiveTaskCount -gt 0 -or
                [RoKAsyncEngine]::PendingUiCallbackCount -gt 0) {
                $bgIdle = $false
            }
        }
        $timersIdle = $true
        if ($script:ZigpOneShotTimers -and $script:ZigpOneShotTimers.Count -gt 0) {
            $timersIdle = $false
        }
        $condMet = if ($null -ne $Until) { [bool](& $Until) } else { $true }
        if ($bgIdle -and $timersIdle -and $condMet) {
            # One final drain pass to ensure all posted BeginInvoke callbacks ran
            [System.Windows.Forms.Application]::DoEvents()
            if (Get-Command Invoke-ZigpUiDrain -ErrorAction SilentlyContinue) {
                [void](Invoke-ZigpUiDrain 512)
            }
            return $true
        }
        Start-Sleep -Milliseconds 15
    }
    return $false
}

try {
    $realAccountsDir = Join-Path $script:AppRoot "Accounts"
    $realConfigDir   = Join-Path $script:AppRoot "config"
    $realMetaPath    = Join-Path $realConfigDir "accounts_meta.json"

    $realAccountsBefore = if (Test-Path -LiteralPath $realAccountsDir) {
        @((Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object)) -join "|"
    } else { "__MISSING__" }
    $realMetaHashBefore = if (Test-Path -LiteralPath $realMetaPath) {
        (Get-FileHash -LiteralPath $realMetaPath -Algorithm SHA256).Hash
    } else { "__MISSING__" }

    New-Item -ItemType Directory -Path $script:TestTempRoot -Force | Out-Null
    $fakeGameDir = Join-Path $script:TestTempRoot "game_intl"
    $fakeCfgDir  = Join-Path $script:TestTempRoot "config"
    $fakeAccDir  = Join-Path $script:TestTempRoot "Accounts"
    $fakeLogsDir = Join-Path $script:TestTempRoot "logs"
    New-Item -ItemType Directory -Path (Join-Path $fakeGameDir "MASS_Data\il2cpp_data\Metadata") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $fakeGameDir "MASS_Data\StreamingAssets") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $fakeGameDir "save\CHF") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $fakeGameDir "save\SU") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $fakeGameDir "save\optional_dlc") -Force | Out-Null
    New-Item -ItemType Directory -Path $fakeCfgDir  -Force | Out-Null
    New-Item -ItemType Directory -Path $fakeAccDir  -Force | Out-Null
    New-Item -ItemType Directory -Path $fakeLogsDir -Force | Out-Null

    $utf8NoBomInit = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "MASS.exe"), "FAKE_EXE", $utf8NoBomInit)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "GameAssembly.dll"), "FAKE_GA", $utf8NoBomInit)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "NEP2.dll"), "FAKE_NEP2", $utf8NoBomInit)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "version_map.txt"), '{"launch":{"token":"TEST_TOK"}}', $utf8NoBomInit)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "MASS_Data\il2cpp_data\Metadata\global-metadata.dat"), "FAKE_META", $utf8NoBomInit)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "MASS_Data\StreamingAssets\ls.dat"), "FAKE_LS", $utf8NoBomInit)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "MASS_Data\StreamingAssets\ConfigFile.json"), '{"TW":{"mycard":"","appstore":""}}', $utf8NoBomInit)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "game_path.txt"), $fakeGameDir, $utf8NoBomInit)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "game_paths.json"), (@{ intl = $fakeGameDir; vn = "" } | ConvertTo-Json), $utf8NoBomInit)
    [System.IO.File]::WriteAllText((Join-Path $script:TestTempRoot "Sandboxie.ini"), "[GlobalSettings]`r`n", $utf8NoBomInit)

    $seedInfo = New-Synthetic25BoxWorkspace -accRoot $fakeAccDir -cfgRoot $fakeCfgDir

    $env:ZIGP_TEST_MODE = "1"
    $Global:ToolRoot    = $script:TestTempRoot

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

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
        . (Join-Path $script:AppRoot $relMod)
    }

    $ToolRoot                = $script:TestTempRoot
    $ConfigRoot              = $fakeCfgDir
    $AccountsRoot            = $fakeAccDir
    $LogsRoot                = $fakeLogsDir
    $MetaFile                = Join-Path $ConfigRoot "accounts_meta.json"
    $script:SandboxieIniPath = Join-Path $script:TestTempRoot "Sandboxie.ini"
    $Global:IntlGameDir      = $fakeGameDir
    $Global:BaseGameDir      = $fakeGameDir

    if ("RoKAsyncEngine" -as [type]) { [RoKAsyncEngine]::StopBackgroundMonitor() }
    foreach ($tmr in @($timer, $scoutTimer, $cycleTimer, $winArrangeTimer, $uiDrainTimer)) {
        if ($null -ne $tmr) { try { $tmr.Stop() } catch {} }
    }

    # Ensure WinForms handle and SynchronizationContext exist for headless async marshal tests
    $prevSyncCtx = [System.Threading.SynchronizationContext]::Current
    $form.CreateControl()
    Register-ZigpUiControl $form
    if ($null -eq [System.Threading.SynchronizationContext]::Current) {
        $wfCtx = New-Object System.Windows.Forms.WindowsFormsSynchronizationContext
        [System.Threading.SynchronizationContext]::SetSynchronizationContext($wfCtx)
    }

    Describe "R2 Static AST & Non-Blocking Hygiene Audit" {
        It "Passes 0 AST errors, 0 UTF-8 BOMs, 0 non-ASCII bytes across all Zigp\src\ scripts and 0 DoEvents/Start-Sleep in Main.ps1, UI\*.ps1, and Bots\*.ps1" {
            $srcFiles = @((Get-Item -LiteralPath (Join-Path $script:AppRoot "src\Main.ps1"))) +
                @(Get-ChildItem -Path (Join-Path $script:AppRoot "src\Core\*.ps1")) +
                @(Get-ChildItem -Path (Join-Path $script:AppRoot "src\Engine\*.ps1")) +
                @(Get-ChildItem -Path (Join-Path $script:AppRoot "src\Bots\*.ps1")) +
                @(Get-ChildItem -Path (Join-Path $script:AppRoot "src\UI\*.ps1"))

            $srcFiles.Count | Should Not BeLessThan 25
            foreach ($sf in $srcFiles) {
                $bytes = [System.IO.File]::ReadAllBytes($sf.FullName)
                ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) | Should Be $false
                @($bytes | Where-Object { $_ -gt 127 }).Count | Should Be 0

                $raw = [System.Text.Encoding]::ASCII.GetString($bytes)
                $t = $null; $e = $null
                $ast = [System.Management.Automation.Language.Parser]::ParseInput($raw, [ref]$t, [ref]$e)
                $e.Count | Should Be 0

                if ($sf.FullName -match '\\src\\(Main\.ps1|(UI|Bots)\\)') {
                    $sleeps = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq "Start-Sleep" }, $true))
                    $doev   = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and $n.Member.Extent.Text -eq "DoEvents" }, $true))
                    $sleeps.Count | Should Be 0
                    $doev.Count | Should Be 0
                }
            }
        }
    }

    Describe "R2 25-Box Async UI Responsiveness & Diff-Grid Benchmark" {
        It "Toggles chkAutoFarm, chkAutoBuild, chkExploreFogCave, chkAutoResearch in <100ms on UI thread and syncs disk .on flags across 25 boxes" {
            $script:ForceAsyncInTest = $true
            try {
                $script:FarmConfig.Enabled = $true
                $script:HarvestConfig.Enabled = $true
                $script:ScoutConfig.Enabled = $true
                $script:CaveConfig.Enabled = $true
                $script:ResearchConfig.Schedule = @(@{ Type = 1001; TargetLv = 1 })

                # Warm up PowerShell 5.1 JIT for UI checkbox / feature sync handlers once before steady-state benchmark
                $chkAutoEvent.Checked = $true
                $chkAutoEvent.Checked = $false
                [void](Wait-ZigpBackgroundTasks -TimeoutMs 15000)
                [void](Invoke-ZigpUiDrain)

                $checks = @(
                    @{ Ctrl = $chkAutoFarm;       Flags = @("autofarm.on", "autoharvest.on") },
                    @{ Ctrl = $chkAutoBuild;      Flags = @("autobuild.on") },
                    @{ Ctrl = $chkExploreFogCave; Flags = @("autofog.on", "autocave.on") },
                    @{ Ctrl = $chkAutoResearch;   Flags = @("autoresearch.on") }
                )

                foreach ($item in $checks) {
                    $sw = [System.Diagnostics.Stopwatch]::StartNew()
                    $item.Ctrl.Checked = $true
                    $sw.Stop()
                    $sw.ElapsedMilliseconds | Should BeLessThan 100
                }

                $drained = Invoke-TestUiDrainPump -Until {
                    Test-Path -LiteralPath (Join-Path $fakeAccDir "Acc_25\save\autoresearch.on")
                } -TimeoutMs 15000
                $drained | Should Be $true

                for ($i = 1; $i -le 25; $i++) {
                    $sv = Join-Path $fakeAccDir "Acc_$i\save"
                    foreach ($item in $checks) {
                        foreach ($fn in $item.Flags) {
                            (Test-Path -LiteralPath (Join-Path $sv $fn)) | Should Be $true
                        }
                    }
                }

                foreach ($item in $checks) {
                    $swOff = [System.Diagnostics.Stopwatch]::StartNew()
                    $item.Ctrl.Checked = $false
                    $swOff.Stop()
                    $swOff.ElapsedMilliseconds | Should BeLessThan 100
                }

                $drainedOff = Invoke-TestUiDrainPump -Until {
                    -not (Test-Path -LiteralPath (Join-Path $fakeAccDir "Acc_25\save\autoresearch.on"))
                } -TimeoutMs 15000
                $drainedOff | Should Be $true

                for ($i = 1; $i -le 25; $i++) {
                    $sv = Join-Path $fakeAccDir "Acc_$i\save"
                    foreach ($item in $checks) {
                        foreach ($fn in $item.Flags) {
                            (Test-Path -LiteralPath (Join-Path $sv $fn)) | Should Be $false
                        }
                    }
                }

                # Challenger S2 #1: rapid chkAutoFarm true -> false before DrainUiCallbacks() MUST leave autofarm.on absent
                $chkAutoFarm.Checked = $true
                $chkAutoFarm.Checked = $false
                $rapidDrained = Invoke-TestUiDrainPump -TimeoutMs 15000
                $rapidDrained | Should Be $true
                for ($i = 1; $i -le 25; $i++) {
                    $sv = Join-Path $fakeAccDir "Acc_$i\save"
                    (Test-Path -LiteralPath (Join-Path $sv "autofarm.on")) | Should Be $false
                    (Test-Path -LiteralPath (Join-Path $sv "autoharvest.on")) | Should Be $false
                }
            } finally {
                Stop-AllZigpUiTimers
                $script:ForceAsyncInTest = $false
            }
        }

        It "Renders 25-box Refresh-AllBoxesGrid steady-state diff path (<100ms UI return), enables DoubleBuffered on all 4 DataGridViews, and populates all 4 grids accurately" {
            $dbProp = [System.Windows.Forms.DataGridView].GetProperty("DoubleBuffered", [System.Reflection.BindingFlags]"Instance,NonPublic,Public")
            foreach ($grid in @($dgvBox, $dgvRss, $dgvChar, $dgvInfo)) {
                [bool]($dbProp.GetValue($grid, $null)) | Should Be $true
            }

            $script:ForceAsyncInTest = $true
            try {
                # Warm up TelemetryBgRunspace & populate steady-state 25-row grid first (do NOT clear before timing)
                $script:SelectedAccName = "Acc_1"
                $script:LastGridRenderUtc = [DateTime]::MinValue
                $script:GridAsyncInFlight = $false
                Refresh-AllBoxesGrid -Force
                [void](Invoke-TestUiDrainPump -Until { (-not $script:GridAsyncInFlight) -and $dgvBox.Rows.Count -eq 25 } -TimeoutMs 15000)
                $dgvBox.Rows.Count | Should Be 25

                # Perturb existing row cells on steady-state grid to prove diff-update restores real values without Rows.Clear()
                $dgvBox.Rows[0].Cells["CharCnt"].Value = "STALE"
                $dgvBox.Rows[1].Cells["Note"].Value = "STALE_NOTE"
                $script:LastGridRenderUtc = [DateTime]::MinValue
                $script:GridAsyncInFlight = $false

                $swGrid = [System.Diagnostics.Stopwatch]::StartNew()
                Refresh-AllBoxesGrid -Force
                $swGrid.Stop()
                $swGrid.ElapsedMilliseconds | Should BeLessThan 100

                $gridDrained = Invoke-TestUiDrainPump -Until {
                    (-not $script:GridAsyncInFlight) -and ($dgvBox.Rows.Count -eq 25) -and ([string]$dgvBox.Rows[0].Cells["CharCnt"].Value -ne "STALE")
                } -TimeoutMs 15000
                if (-not $gridDrained) {
                    $dbgMsg = "GridDrainTimeout: Rows=$($dgvBox.Rows.Count) GridInFlight=$script:GridAsyncInFlight TelInFlight=$script:TelemetryPrefetchInFlight Timers=$($script:ZigpOneShotTimers.Count) Pending=$([RoKAsyncEngine]::PendingTaskCount) Active=$([RoKAsyncEngine]::ActiveTaskCount) UiQ=$([RoKAsyncEngine]::PendingUiCallbackCount)"
                    throw $dbgMsg
                }
                $gridDrained | Should Be $true
                $dgvBox.Rows.Count | Should Be 25

                $renderedNames = @{}
                for ($r = 0; $r -lt $dgvBox.Rows.Count; $r++) {
                    $bn = [string]$dgvBox.Rows[$r].Cells["BoxName"].Value
                    $renderedNames[$bn] = [string]$dgvBox.Rows[$r].Cells["CharCnt"].Value
                }
                for ($i = 1; $i -le 25; $i++) {
                    $an = "Acc_$i"
                    $renderedNames.ContainsKey($an) | Should Be $true
                    $renderedNames[$an] | Should Be "1"
                    $repReal = Get-RealBoxSaveReport $an (Join-Path $fakeAccDir $an) $false
                    $repReal.Power | Should Be $seedInfo.Expected[$an].Power
                    $repReal.Food  | Should Be $seedInfo.Expected[$an].Food
                }

                # Verify selected-box detail grids ($dgvChar, $dgvRss, $dgvInfo) also populated cleanly
                ($dgvChar.Rows.Count -ge 1) | Should Be $true
                ([string]$dgvChar.Rows[0].Cells["RoleId"].Value) | Should Not BeNullOrEmpty
                ($dgvRss.Rows.Count -ge 2) | Should Be $true
                ([string]$dgvRss.Rows[1].Cells[0].Value) | Should Be "Acc_1"
                ([string]$dgvRss.Rows[0].Cells[1].Value) | Should Not BeNullOrEmpty
                ($dgvInfo.Rows.Count -ge 5) | Should Be $true
                ([string]$dgvInfo.Rows[0].Cells[1].Value) | Should Not BeNullOrEmpty

                $script:TotalRssAllBoxes.Food  | Should Be $seedInfo.SumFood
                $script:TotalRssAllBoxes.Wood  | Should Be $seedInfo.SumWood
                $script:TotalRssAllBoxes.Stone | Should Be $seedInfo.SumStone
                $script:TotalRssAllBoxes.Gold  | Should Be $seedInfo.SumGold
                $script:TotalRssAllBoxes.Gem   | Should Be $seedInfo.SumGem
            } finally {
                Stop-AllZigpUiTimers
                $script:ForceAsyncInTest = $false
            }
        }

        It "Runs 25-account Start-BulkAccountsImportAsync in <100ms on UI thread, creates all 25 boxes + junctions + meta, and supports mid-batch cancellation cleanly" {
            $script:ForceAsyncInTest = $true
            try {
                # Warm up PowerShell JIT for Parse-BulkAccountLines / RoKBulkEngineNative once
                [void](Parse-BulkAccountLines "")
                [void](Get-RoKBatchGameRootInfo -GameVersion "intl")
                $warmEmptyDone = $false
                [void](Start-BulkAccountsImportAsync -RawText "" -GameVersion "intl" -Control $form -OnComplete { $warmEmptyDone = $true })
                [void](Invoke-TestUiDrainPump -Until { $warmEmptyDone } -TimeoutMs 5000)

                $lines25 = New-Object System.Collections.Generic.List[string]
                for ($i = 1; $i -le 25; $i++) {
                    [void]$lines25.Add("asyncuser_$i@example.com PassAsync_$i!")
                }
                $raw25 = ($lines25 -join "`n")

                $script:BulkDoneFlag = $false
                $script:BulkOutRes   = $null
                $script:BulkProgHits = 0

                $swImp = [System.Diagnostics.Stopwatch]::StartNew()
                $ctsImp = Start-BulkAccountsImportAsync `
                    -RawText $raw25 `
                    -DuplicatePolicy "SKIP" `
                    -AutoAssignProxy $false `
                    -GameVersion "intl" `
                    -Control $form `
                    -ChunkSize 5 `
                    -OnProgress { param($done, $tot, $last) $script:BulkProgHits++ } `
                    -OnComplete { param($res) $script:BulkOutRes = $res; $script:BulkDoneFlag = $true }
                $swImp.Stop()

                $swImp.ElapsedMilliseconds | Should BeLessThan 100
                ($ctsImp -is [System.Threading.CancellationTokenSource]) | Should Be $true

                $impDrained = Invoke-TestUiDrainPump -Until { $script:BulkDoneFlag } -TimeoutMs 20000
                $impDrained | Should Be $true
                $script:BulkOutRes | Should Not Be $null
                $script:BulkOutRes.Cancelled | Should Be $false
                $script:BulkOutRes.CreatedBoxes.Count | Should Be 25
                $script:BulkProgHits | Should Be 25

                # Verify new boxes Acc_26..Acc_50 exist with junctions and valid accounts_meta.json
                (Test-Path -LiteralPath (Join-Path $fakeAccDir "Acc_50\MASS_Data")) | Should Be $true
                $metaParsed = ([System.IO.File]::ReadAllText($MetaFile, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
                ($metaParsed.PSObject.Properties | Measure-Object).Count | Should Be 50

                # Mid-batch cancellation check using Start-GuestBatchAccountsAsync (25 boxes, cancel on first progress tick)
                $script:GuestDoneFlag = $false
                $script:GuestOutRes   = $null
                $script:GuestCancelRef = $null
                $script:GuestProgHits = 0

                $swGuest = [System.Diagnostics.Stopwatch]::StartNew()
                $script:GuestCancelRef = Start-GuestBatchAccountsAsync `
                    -Count 25 `
                    -BaseLabel "CancelGuest" `
                    -AutoAssignProxy $false `
                    -GameVersion "intl" `
                    -Control $form `
                    -ChunkSize 5 `
                    -OnProgress {
                        param($done, $tot, $last)
                        $script:GuestProgHits++
                        if ($done -ge 5 -and $script:GuestCancelRef) {
                            try { $script:GuestCancelRef.Cancel() } catch {}
                        }
                    } `
                    -OnComplete {
                        param($res)
                        $script:GuestOutRes = $res
                        $script:GuestDoneFlag = $true
                    }
                $swGuest.Stop()

                $swGuest.ElapsedMilliseconds | Should BeLessThan 100
                $guestDrained = Invoke-TestUiDrainPump -Until { $script:GuestDoneFlag } -TimeoutMs 15000
                $guestDrained | Should Be $true
                $script:GuestOutRes | Should Not Be $null
                $script:GuestOutRes.Cancelled | Should Be $true
                $script:GuestOutRes.CreatedBoxes.Count | Should BeLessThan 25

                # accounts_meta.json remains valid JSON after cancellation
                $metaAfterCancel = ([System.IO.File]::ReadAllText($MetaFile, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
                $null -ne $metaAfterCancel | Should Be $true
            } finally {
                Stop-AllZigpUiTimers
                $script:ForceAsyncInTest = $false
            }
        }

        It "Exercises UI dialog entrypoints (BulkPaste, CreateAccountPhone busy+cancel, BulkProxy async+cancel), Challenger S2 #2 closed-dialog timer safety, and off-thread Write-AppLog flush" {
            $script:ForceAsyncInTest = $true
            try {
                # 1. Show-BulkPasteAccountsDialog -TestNoShow + Invoke-BulkPasteSubmit
                $bpDlg = Show-BulkPasteAccountsDialog -initialText "" -TestNoShow
                try {
                    $bpCtx = $bpDlg.Dialog.Tag
                    (Invoke-BulkPasteSubmit $bpCtx) | Should Be $false
                    $bpDlg.State.LastGuardError | Should Be "NO_VALID_ITEMS"

                    $bpDlg.Controls.VerIntlRadio.Checked = $true
                    $bpDlg.Controls.VerVnRadio.Checked = $false
                    $bpDlg.Controls.AutoProxyCheck.Checked = $false
                    $bpDlg.Controls.PasteTextBox.Text = "dlguser1@example.com DlgPass1!`ndlguser2@example.com DlgPass2!"

                    $swBp = [System.Diagnostics.Stopwatch]::StartNew()
                    $bpOk = Invoke-BulkPasteSubmit $bpCtx
                    $swBp.Stop()
                    $bpOk | Should Be $true
                    $swBp.ElapsedMilliseconds | Should BeLessThan 100
                    # Busy reentrancy guard returns false while async batch is active
                    (Invoke-BulkPasteSubmit $bpCtx) | Should Be $false

                    $bpDrained = Invoke-TestUiDrainPump -Until { (-not $bpDlg.State.Busy) -and ($null -eq $script:ActiveBulkPasteState) } -TimeoutMs 15000
                    $bpDrained | Should Be $true
                    $bpDlg.State.Busy | Should Be $false
                } finally {
                    if ($bpDlg -and $bpDlg.Dialog -and (-not $bpDlg.Dialog.IsDisposed)) { $bpDlg.Dialog.Dispose() }
                }

                # 2. Show-CreateAccountPhoneDialog -TestNoShow + Invoke-GuestBatchExecute (busy reentrancy + Cancel)
                $gpDlg = Show-CreateAccountPhoneDialog -TestNoShow
                try {
                    $gpCtx = $gpDlg.Dialog.Tag
                    $gpDlg.Controls.VerIntlRadio.Checked = $true
                    $gpDlg.Controls.VerVnRadio.Checked = $false
                    $gpDlg.Controls.CountStepper.Value = 15
                    $gpDlg.Controls.AssignProxyCheck.Checked = $false

                    $swGp = [System.Diagnostics.Stopwatch]::StartNew()
                    $gpOk = Invoke-GuestBatchExecute $gpCtx $false
                    $swGp.Stop()
                    $gpOk | Should Be $true
                    $swGp.ElapsedMilliseconds | Should BeLessThan 100
                    # Reentrancy guard returns false while batch is running
                    (Invoke-GuestBatchExecute $gpCtx $false) | Should Be $false

                    $gpDlg.CancelButton.PerformClick()
                    $gpDrained = Invoke-TestUiDrainPump -Until { (-not $script:BatchCreateRunning) -and (-not $gpDlg.State.Busy) } -TimeoutMs 15000
                    $gpDrained | Should Be $true
                    $gpDlg.State.Busy | Should Be $false
                } finally {
                    if ($gpDlg -and $gpDlg.Dialog -and (-not $gpDlg.Dialog.IsDisposed)) { $gpDlg.Dialog.Dispose() }
                }

                # 3. Show-BulkProxyManagerDialog async $bTestAll + $bCancelTest + Close
                $script:ProxyTestStartClickMs = -1
                $script:ProxyCancelWasEnabled = $false
                $script:ProxyCancelDoneText = ""
                $pxTmr = New-Object System.Windows.Forms.Timer
                $pxTmr.Interval = 35
                $pxStep = 0
                $pxTmr.Add_Tick({
                    $bc = $script:ActiveBulkProxyDlgCtx
                    if (-not $bc -or -not $bc.Dlg -or $bc.Dlg.IsDisposed -or (-not $bc.Dlg.Visible)) { return }
                    if ($script:ProxyStep -eq 0) {
                        $script:ProxyStep = 1
                        $swPx = [System.Diagnostics.Stopwatch]::StartNew()
                        $bc.BTestAll.PerformClick()
                        $swPx.Stop()
                        $script:ProxyTestStartClickMs = $swPx.ElapsedMilliseconds
                        $script:ProxyCancelWasEnabled = [bool]$bc.BCancelTest.Enabled
                    } elseif ($script:ProxyStep -eq 1) {
                        $script:ProxyStep = 2
                        $bc.BCancelTest.PerformClick()
                        $script:ProxyCancelDoneText = [string]$bc.TbResult.Text
                        $bc.Dlg.Close()
                    }
                })
                $script:ProxyStep = 0
                $pxTmr.Start()
                try {
                    Show-BulkProxyManagerDialog
                } finally {
                    $pxTmr.Stop()
                    $pxTmr.Dispose()
                }
                $script:ProxyTestStartClickMs | Should Not BeLessThan 0
                $script:ProxyTestStartClickMs | Should BeLessThan 100
                $script:ProxyCancelWasEnabled | Should Be $true
                $script:ProxyCancelDoneText | Should Not BeNullOrEmpty
                [void](Invoke-TestUiDrainPump -TimeoutMs 10000)

                # 4. Challenger S2 #2: Show-AutoBarbConfigDialog RunNow -> close dialog BEFORE 40ms Schedule-ZigpUiTimerOnce fires -> Refresh-AllBoxesGrid still runs
                $script:BarbDialogTimerScheduled = $false
                $script:BarbRefreshInvokedAfterClose = $false
                Mock Invoke-AutoBarbStepForBox {}
                $origGridFn = (Get-Item function:Refresh-AllBoxesGrid).ScriptBlock
                $script:BarbRefreshCount = 0
                Set-Item -Path function:Refresh-AllBoxesGrid -Value {
                    param([switch]$Force)
                    $script:BarbRefreshCount++
                }
                try {
                    $barbTmr = New-Object System.Windows.Forms.Timer
                    $barbTmr.Interval = 15
                    $barbDoneClick = $false
                    $barbTmr.Add_Tick({
                        foreach ($of in @([System.Windows.Forms.Application]::OpenForms)) {
                            if ($of -ne $form -and (-not $of.IsDisposed) -and $of.Visible) {
                                $runBtn = $of.Controls | Where-Object { $_ -is [System.Windows.Forms.Button] -and $_.Text -eq (U "Ch\u1ea1y ngay") } | Select-Object -First 1
                                if ($runBtn) {
                                    $barbTmr.Stop()
                                    $runBtn.PerformClick()
                                    $script:BarbDialogTimerScheduled = $script:ZigpOneShotTimers.ContainsKey("dlg_run_barb")
                                    $of.Close()
                                    break
                                }
                            }
                        }
                    })
                    $barbTmr.Start()
                    try {
                        Show-AutoBarbConfigDialog
                    } finally {
                        $barbTmr.Stop()
                        $barbTmr.Dispose()
                    }
                    $script:BarbDialogTimerScheduled | Should Be $true
                    # Pump until dlg_run_barb fires after dialog was already closed/disposed
                    $barbTimerDrained = Invoke-TestUiDrainPump -Until {
                        (-not $script:ZigpOneShotTimers.ContainsKey("dlg_run_barb")) -and ($script:BarbRefreshCount -ge 1)
                    } -TimeoutMs 5000
                    $barbTimerDrained | Should Be $true
                    ($script:BarbRefreshCount -ge 1) | Should Be $true
                } finally {
                    Set-Item -Path function:Refresh-AllBoxesGrid -Value $origGridFn
                }

                # 5. Off-thread Write-AppLog enqueue + Flush-QueuedAppLogs drain (\r\n separation)
                $txtLog.Clear()
                $isUiDef = (Get-Item function:Test-ZigpIsUiThread).Definition
                $wrLogDef = (Get-Item function:Write-AppLog).Definition
                $psBgLog = [PowerShell]::Create()
                try {
                    [void]$psBgLog.AddScript("function Test-ZigpIsUiThread { $isUiDef }; function Write-AppLog { $wrLogDef }; `$onUi = Test-ZigpIsUiThread; Write-AppLog 'BG_1' 'OffThreadLineOne'; Write-AppLog 'BG_2' 'OffThreadLineTwo'; return `$onUi")
                    $arLog = $psBgLog.BeginInvoke()
                    $arLog.AsyncWaitHandle.WaitOne(5000) | Should Be $true
                    $bgResLog = $psBgLog.EndInvoke($arLog)
                    $psBgLog.HadErrors | Should Be $false
                    [bool]$bgResLog[0] | Should Be $false
                } finally {
                    $psBgLog.Dispose()
                }
                Flush-QueuedAppLogs
                $logTxt = [string]$txtLog.Text
                ($logTxt -match '\[BG_1\] OffThreadLineOne\r\n') | Should Be $true
                ($logTxt -match '\[BG_2\] OffThreadLineTwo\r\n') | Should Be $true
                ($logTxt -match 'OffThreadLineOne\[') | Should Be $false
            } finally {
                Stop-AllZigpUiTimers
                $script:ForceAsyncInTest = $false
            }
        }
    }

    Describe "AutoFarm Template Per-Box MY_BOX / FARM_STAGGER_MS / PEER_BOXES" {
        It "Writes distinct per-box MY_BOX, FARM_STAGGER_MS, and full PEER_BOXES for both full sync and single-box explicit subset sync" {
            $st = @{ Farm = $true; Harvest = $true }
            $normTpl = Build-RoKBoxFlagPlanForFeature -BoxName "__TPL__" -Feature "Farm" -Enabled $true -StateMap $st -MetaMap $null -ClanGroups $null -AssumeNormal $true -DeferWin32Bytes $true

            # 1. Full template sync across all 25 boxes
            $workAll = [RoKFlagSyncNative]::CreateApplyTemplatePlansWork($normTpl, $null, $null, $AccountsRoot, @(), "test-all")
            [void]$workAll.Invoke([System.Threading.CancellationToken]::None)

            $cfg1 = [System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_1\save\autofarm_cfg.txt"))
            $cfg3 = [System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_3\save\autofarm_cfg.txt"))
            ($cfg1 -match '(?m)^MY_BOX=Acc_1$') | Should Be $true
            ($cfg1 -match '(?m)^FARM_STAGGER_MS=0$') | Should Be $true
            ($cfg1 -match '(?m)^PEER_BOXES=.*Acc_3') | Should Be $true
            ($cfg1 -match '(?m)^PEER_BOXES=.*Acc_1(,|$)') | Should Be $false

            ($cfg3 -match '(?m)^MY_BOX=Acc_3$') | Should Be $true
            ($cfg3 -match '(?m)^FARM_STAGGER_MS=3000$') | Should Be $true
            ($cfg3 -match '(?m)^PEER_BOXES=.*Acc_1') | Should Be $true
            ($cfg3 -match '(?m)^PEER_BOXES=.*Acc_25') | Should Be $true
            ($cfg3 -match '(?m)^PEER_BOXES=.*Acc_3(,|$)') | Should Be $false

            # 2. Single-box explicit subset sync (Acc_3 only) must STILL preserve global stagger (3000ms) and full peer roster
            [System.IO.File]::Delete((Join-Path $AccountsRoot "Acc_3\save\autofarm_cfg.txt"))
            $workSub = [RoKFlagSyncNative]::CreateApplyTemplatePlansWork($normTpl, $null, [string[]]@("Acc_3"), $AccountsRoot, @(), "test-sub")
            [void]$workSub.Invoke([System.Threading.CancellationToken]::None)

            $cfg3Sub = [System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_3\save\autofarm_cfg.txt"))
            ($cfg3Sub -match '(?m)^MY_BOX=Acc_3$') | Should Be $true
            ($cfg3Sub -match '(?m)^FARM_STAGGER_MS=3000$') | Should Be $true
            ($cfg3Sub -match '(?m)^PEER_BOXES=.*Acc_1') | Should Be $true
            ($cfg3Sub -match '(?m)^PEER_BOXES=.*Acc_25') | Should Be $true

            # 3. autofarm.on must be written AFTER autofarm_cfg.txt and autofarm_r1..r4.on (atomic commit barrier for Lua fastWake)
            $idxOn = [Array]::IndexOf($normTpl.WriteRelPaths, "autofarm.on")
            $idxCfg = [Array]::IndexOf($normTpl.WriteRelPaths, "autofarm_cfg.txt")
            $idxR4 = [Array]::IndexOf($normTpl.WriteRelPaths, "autofarm_r4.on")
            ($idxOn -gt $idxCfg) | Should Be $true
            ($idxOn -gt $idxR4) | Should Be $true
        }
    }

    Describe "Non-Destructive Workspace Integrity" {
        It "Passes 7-bit ASCII & AST cleanliness on UiResponsivenessAndAsync.Tests.ps1 and leaves repo Accounts/ and config/ untouched" {
            $selfPath = Join-Path $script:TestsDir "UiResponsivenessAndAsync.Tests.ps1"
            $bytes = [System.IO.File]::ReadAllBytes($selfPath)
            ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) | Should Be $false
            @($bytes | Where-Object { $_ -gt 127 }).Count | Should Be 0

            $realAccountsAfter = if (Test-Path -LiteralPath $realAccountsDir) {
                @((Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object)) -join "|"
            } else { "__MISSING__" }
            $realMetaHashAfter = if (Test-Path -LiteralPath $realMetaPath) {
                (Get-FileHash -LiteralPath $realMetaPath -Algorithm SHA256).Hash
            } else { "__MISSING__" }

            $realAccountsAfter | Should Be $realAccountsBefore
            $realMetaHashAfter | Should Be $realMetaHashBefore
        }
    }
}
finally {
    if (Get-Command Stop-AllZigpUiTimers -ErrorAction SilentlyContinue) { try { Stop-AllZigpUiTimers } catch {} }
    $script:ForceAsyncInTest = $false
    if ("RoKAsyncEngine" -as [type]) { try { [RoKAsyncEngine]::Shutdown() } catch {} }
    try { [System.Threading.SynchronizationContext]::SetSynchronizationContext($prevSyncCtx) } catch {}
    if ($null -ne $form -and (-not $form.IsDisposed)) { try { $form.Dispose() } catch {} }
    if ($null -eq $script:PrevZigpTestMode) {
        Remove-Item Env:ZIGP_TEST_MODE -ErrorAction SilentlyContinue
    } else {
        $env:ZIGP_TEST_MODE = $script:PrevZigpTestMode
    }
    $Global:ToolRoot = $script:PrevGlobalToolRoot
    Remove-UiAsyncTestTempTreeSafely $script:TestTempRoot
}
